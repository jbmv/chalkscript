import CoreGraphics
import Foundation

extension ExplainerDocument {
    /// The layout a player uses for a drawing area of `area` points (section 8): the first
    /// layout other than `stage`, by name in code point order, whose `suits` is true, and
    /// otherwise `stage`. A `suits` that cannot be evaluated does not suit.
    public func layout(for area: CGSize, problem: [String: DocumentValue] = [:]) -> String {
        let names = (root["layouts"]?.object?.keys ?? []).filter { $0 != "stage" }
            .sorted { Array($0.unicodeScalars.map(\.value)).lexicographicallyPrecedes($1.unicodeScalars.map(\.value)) }
        for name in names where suits(name, area: area, problem: problem) { return name }
        return "stage"
    }

    /// Whether layout `name`'s `suits` is true for `area`. One that cannot be evaluated does not suit.
    func suits(_ name: String, area: CGSize, problem: [String: DocumentValue]) -> Bool {
        let r = Resolver(self, problem: problem, layout: name, area: area, wording: wordings.first ?? "", locale: sourceLocale, playback: DocumentPlayback())
        if case .truth(true)? = try? r.eval(DocumentPath.join("/layouts", name, "suits"), locals: r.areaLocals) { return true }
        return false
    }

    /// Resolves the watched part for one problem (EXP-19): the steps it has, each step's actions
    /// with their resolved targets, starts and durations, the step's duration, and every line
    /// filled in `wording` and `locale` with its shown and spoken forms.
    ///
    /// - Parameters:
    ///   - wording: the wording to fill lines from; nil takes the one `plays` suggests for the
    ///     playback's control, or else the first.
    ///   - locale: nil is the source locale. An entry the locale lacks is filled from the source
    ///     locale and listed in `fallbacks`.
    ///   - area: the drawing area, in points, from which the layout is chosen; nil is the stage.
    /// - Throws: `DocumentRefusal` when the document has an error, the problem is outside the
    ///   parameters, or the document is not sound for the problem.
    public func resolve(
        problem: [String: DocumentValue], wording: String? = nil, locale: String? = nil,
        playback: DocumentPlayback = DocumentPlayback(), area: CGSize? = nil
    ) throws(DocumentRefusal) -> ResolvedExplainer {
        try resolve(problem: problem, wording: wording, locale: locale, playback: playback, area: area, guided: nil)
    }

    /// Resolves the document as `resolve(problem:wording:locale:playback:area:)` does, and, with
    /// `guided`, for the guided parts with what the viewer has done in do it with me (section 15).
    func resolve(
        problem: [String: DocumentValue], wording: String?, locale: String?, playback: DocumentPlayback, area: CGSize?, guided: GuidedRecord?
    ) throws(DocumentRefusal) -> ResolvedExplainer {
        if findings.hasErrors { throw DocumentRefusal(findings: findings.errors) }
        let outside = check(problem: problem)
        if !outside.isEmpty { throw DocumentRefusal(findings: outside) }
        let w = wording ?? suggestedWording(for: playback.control) ?? wordings.first ?? ""
        guard wordings.contains(w) else {
            throw DocumentRefusal(findings: [.error(.ref, DocumentPath.join("/wording", sourceLocale), "there is no wording '\(w)'")])
        }
        let loc = locale ?? sourceLocale
        guard root["wording"]?[loc] != nil else {
            throw DocumentRefusal(findings: [.error(.ref, "/wording", "there is no locale '\(loc)'")])
        }
        let layout = area.map { self.layout(for: $0, problem: problem) } ?? "stage"
        let r = Resolver(self, problem: problem, layout: layout, area: area, wording: w, locale: loc, playback: playback)
        r.guided = guided
        do {
            return try r.resolve()
        } catch {
            var f = DocumentFinding(.error, error.code, error.path, at: error.at, values: problem, error.message)
            f.time = error.time
            throw DocumentRefusal(findings: [f])
        }
    }
}

/// A failure while resolving, at the JSON Pointer of what failed.
struct EvalFailure: Error {
    var path: String
    var at: Int?
    var message: String
    var code: DocumentFinding.Code = .eval
    var time: Double?
    /// Faults at other places found with this one, when what was being built could go on past it:
    /// the film's instances, camera frames and actions each fail alone.
    var also: [EvalFailure] = []

    /// Every failure in `failures`, the first as this one: one per place, in the order found.
    init?(collecting failures: [EvalFailure]) {
        guard var first = failures.first else { return nil }
        var seen: Set<String> = [first.path]
        first.also = []
        for f in failures.dropFirst() where seen.insert(f.path).inserted { first.also.append(f) }
        self = first
    }

    init(path: String, at: Int? = nil, message: String, code: DocumentFinding.Code = .eval, time: Double? = nil) {
        self.path = path
        self.at = at
        self.message = message
        self.code = code
        self.time = time
    }

    /// This failure and the others found with it, as findings for a problem's values.
    func findings(values: [String: DocumentValue]) -> [DocumentFinding] {
        ([self] + also).map {
            var f = DocumentFinding(.error, $0.code, $0.path, at: $0.at, values: values, $0.message)
            f.time = $0.time
            return f
        }
    }
}

/// What a step has done to an instance, as far as later selections and regions need to know.
struct InstanceState {
    var crossed = false
    var ghosted = false
    /// A new place for the instance's reference point, given by a `move` with `to`.
    var place: CGPoint?
    /// A new angle for the instance's place, given by a `turn` with `to` (section 13.14).
    var angle: Double?
}

/// Resolves one document for one problem, layout, wording, locale and playback.
final class Resolver: EvaluationScope {
    let doc: ExplainerDocument
    let root: JSONObject
    let problem: [String: DocumentValue]
    let layout: String
    let layoutLets: JSONObject
    let area: CGSize?
    let filler: EntryFiller
    let playback: DocumentPlayback
    let wordingName: String

    var cache: [String: DocumentValue] = [:]
    /// Values that failed while their dependents were being prepared; the failure is raised
    /// only where one is used.
    var failed: [String: EvalFailure] = [:]
    var evaluating: Set<String> = []
    static let maxChain = 16
    var boundsPending: Set<DocumentInstance> = []
    /// The `vars` at the values being evaluated for. The `let` values that name one are kept only for
    /// the values they were computed at (section 5.2).
    var varValues: [String: DocumentValue] = [:] {
        didSet {
            guard !followedLets.isEmpty, oldValue != varValues else { return }
            for k in followedLets {
                cache[k] = nil
                failed[k] = nil
            }
        }
    }
    /// The `let` names, in this layout, that name a `vars` value directly or through another `let`.
    lazy var followedLets: Set<String> = {
        let vars = Set(root["vars"]?.object?.keys ?? [])
        guard !vars.isEmpty else { return [] }
        var names: [String: Set<String>] = [:]
        for k in Set((root["let"]?.object?.keys ?? []) + layoutLets.keys) {
            guard let path = valuePath(k) else { continue }
            var found = Set<String>()
            doc.expressions[path]?.root.walk { if case let .name(n) = $0.kind { found.insert(n) } }
            names[k] = found
        }
        var out = Set<String>()
        var grew = true
        while grew {
            grew = false
            for (k, used) in names where !out.contains(k) && !used.isDisjoint(with: vars.union(out)) {
                out.insert(k)
                grew = true
            }
        }
        return out
    }()
    /// What the document's `set` actions with `value` change, and what follows it.
    lazy var following = FollowAnalysis(root: root, expressions: doc.expressions)
    var counts: [String: Int] = [:]
    var countsPending: Set<String> = []
    var locals: [[String: DocumentValue]] = []
    var state: [DocumentInstance: InstanceState] = [:]
    var nested: EvalFailure?
    var fallbacks: Set<String> = []
    /// Warnings found while resolving.
    var findings: [DocumentFinding] = []
    /// What the viewer has done in do it with me, where the document is resolved for the guided
    /// parts (section 15): every step with `act` is then resolved with it, and the steps the record
    /// holds are played as the viewer's marks make them. Nil for the watched part alone.
    var guided: GuidedRecord? {
        didSet {
            for (name, value) in guided?.binds ?? [:] { varValues[name] = .number(value) }
        }
    }
    /// The `vars` value a viewer's drag has left in the step being resolved (section 15.9), if one has.
    var dragHeld: String?

    /// The actions in `actions` and when each runs, as a clause: "a runs from 0 s to 1 s and b runs from ...".
    static func running(_ actions: [ResolvedAction]) -> String {
        let each = actions.map { "\($0.path) runs from \(Canonical.number($0.start)) s to \(Canonical.number($0.end)) s" }
        guard let last = each.last, each.count > 1 else { return each.first ?? "" }
        return each.dropLast().joined(separator: ", ") + " and " + last
    }

    /// Whether the document's profile takes the motion rules about what a learner can follow as
    /// advice. A profile that does not say, or is not known, takes them as rules (EXP-20).
    var motionIsAdvice: Bool { ExplainerStyle.profiles[doc.profileID]?.profile?.motion == .advice }

    /// A motion a learner may not follow (EXP-11, EXP-18): where the profile's motion is `rules`, the
    /// `motion` error `found; rule`; where it is `advice`, a `motion` warning at `warningPath` that
    /// gives `reason` and says the maths profile refuses it, and resolving goes on.
    func motionRule(path: String, warningPath: String? = nil, found: String, reason: String, rule: String) throws(EvalFailure) {
        guard motionIsAdvice else {
            throw EvalFailure(path: path, message: found + "; " + rule, code: .motion)
        }
        findings.append(DocumentFinding(
            .warning, .motion, warningPath ?? path, values: problem,
            found + "; " + reason + ", which is why the maths profile refuses this; " + rule))
    }

    // The step being resolved.
    var stepActions: [String: (action: JSONObject, path: String)] = [:]
    var resolvedActions: [String: ResolvedAction] = [:]
    var notRunning: Set<String> = []
    var timing: Set<String> = []
    /// Places given by `move` with `to` in the step being resolved, applied when it ends.
    var memberCache: [DocumentInstance: [DocumentInstance]] = [:]
    /// The `let` values being evaluated, outermost first.
    struct LetUse: Equatable {
        var instance: DocumentInstance
        var key: String
    }
    var lettingValues: [LetUse] = []
    var newPlaces: [(DocumentInstance, CGPoint)] = []
    /// Angles given by `turn` with `to` in the step being resolved, each with the moment it starts,
    /// applied when the step ends in the order of those moments.
    var newAngles: [(instance: DocumentInstance, angle: Double, start: Double)] = []

    // The style the document's timing defaults come from.
    var durations: [String: Double] = [:]
    var kindEasings: [String: String] = [:]
    var cameraAt = 0.0
    var cameraDuration = 0.0
    var cameraEasing = "easeInOut"
    var cameraMargin = 12.0

    init(_ doc: ExplainerDocument, problem: [String: DocumentValue], layout: String, area: CGSize?, wording: String, locale: String, playback: DocumentPlayback) {
        self.doc = doc
        self.root = doc.root
        self.problem = problem
        self.layout = layout
        self.layoutLets = root["layouts"]?[layout]?["let"]?.object ?? JSONObject()
        self.area = area
        self.filler = EntryFiller(document: doc, locale: locale, wording: wording)
        self.playback = playback
        self.wordingName = wording
        let standard = ExplainerStyle.standard
        let motion = root["style"]?["motion"]
        for kind in MotionKind.allCases {
            if case let .number(n)? = motion?["durations"]?[kind.rawValue] { durations[kind.rawValue] = n } else { durations[kind.rawValue] = standard.durations[kind] }
            if case let .string(s)? = motion?["easings"]?[kind.rawValue] { kindEasings[kind.rawValue] = s } else { kindEasings[kind.rawValue] = standard.kindEasings[kind] }
        }
        func camera(_ key: String, _ fallback: Double) -> Double {
            if case let .number(n)? = motion?["camera"]?[key] { return n }
            return fallback
        }
        cameraAt = camera("at", standard.camera.at)
        cameraDuration = camera("duration", standard.camera.duration)
        cameraMargin = camera("margin", standard.camera.margin)
        cameraEasing = motion?["camera"]?["easing"]?.string ?? standard.camera.easing
    }

    var areaLocals: [String: DocumentValue] {
        guard let area else { return [:] }
        return ["areaW": .number(Double(area.width)), "areaH": .number(Double(area.height))]
    }

    // MARK: evaluation

    /// Evaluates the expression at `path` with `extra` locals in scope.
    func eval(_ path: String, locals extra: [String: DocumentValue] = [:]) throws(EvalFailure) -> DocumentValue {
        guard let e = doc.expressions[path] else { throw EvalFailure(path: path, message: "there is no expression here") }
        locals.append(extra)
        defer { locals.removeLast() }
        do {
            return try Evaluator(scope: self).evaluate(e)
        } catch {
            if let n = nested {
                nested = nil
                throw n
            }
            throw EvalFailure(path: path, at: error.at, message: error.message)
        }
    }

    func number(_ path: String, locals: [String: DocumentValue] = [:], default d: Double? = nil, what: String) throws(EvalFailure) -> Double {
        if doc.expressions[path] == nil, let d { return d }
        let v = try eval(path, locals: locals)
        guard case let .number(n) = v else { throw EvalFailure(path: path, message: "\(what) is \(v.typeName), not a number") }
        return n
    }

    func truth(_ path: String, locals: [String: DocumentValue] = [:], default d: Bool = true) throws(EvalFailure) -> Bool {
        if doc.expressions[path] == nil { return d }
        let v = try eval(path, locals: locals)
        guard case let .truth(b) = v else { throw EvalFailure(path: path, message: "\(v) is \(v.typeName), not a truth value") }
        return b
    }

    func selection(_ path: String, locals: [String: DocumentValue] = [:]) throws(EvalFailure) -> DocumentSelection {
        let v = try eval(path, locals: locals)
        guard case let .selection(s) = v else { throw EvalFailure(path: path, message: "\(v) is \(v.typeName), not a selection") }
        return s
    }

    /// Runs `body`, turning a failure inside it into an `ExpressionError` that the evaluation in
    /// progress rethrows as the inner failure.
    func inner<T>(_ body: () throws(EvalFailure) -> T) throws(ExpressionError) -> T {
        do {
            return try body()
        } catch {
            if nested == nil { nested = error }
            throw ExpressionError(error.message, at: error.at ?? 0)
        }
    }

    func value(of name: String) throws(ExpressionError) -> DocumentValue? {
        for frame in locals.reversed() { if let v = frame[name] { return v } }
        if let v = problem[name] { return v }
        if let v = cache[name] ?? varValues[name] { return v }
        guard let path = valuePath(name) else { return nil }
        if let f = failed[name] {
            if nested == nil { nested = f }
            throw ExpressionError(f.message, at: f.at ?? 0)
        }
        guard !evaluating.contains(name) else { throw ExpressionError("'\(name)' depends on itself", at: 0) }
        // Values that name one another are evaluated in order of dependency (`prepare`); this
        // bounds what is left, such as a cycle in a document that does not conform.
        guard evaluating.count < Self.maxChain else {
            throw ExpressionError("'\(name)' is reached through more than \(Self.maxChain) values that name one another", at: 0)
        }
        prepare(name)
        evaluating.insert(name)
        defer { evaluating.remove(name) }
        let v = try inner { () throws(EvalFailure) in try self.evalIsolated(path) }
        if path.hasPrefix("/vars/") { varValues[name] = v } else { cache[name] = v }
        return v
    }

    /// The JSON Pointer of the `let` or `vars` value `name` in this layout, or nil.
    func valuePath(_ name: String) -> String? {
        if layoutLets[name] != nil { return DocumentPath.join("/layouts", layout, "let", name) }
        if root["let"]?[name] != nil { return DocumentPath.join("/let", name) }
        if root["vars"]?[name] != nil { return DocumentPath.join("/vars", name) }
        return nil
    }

    /// Evaluates the values `name` depends on, those it depends on first, so that evaluating
    /// `name` finds each already kept and a long chain of values never deepens the stack. A
    /// value that fails is kept as a failure, raised only if an evaluation actually uses it
    /// (section 5.2: values are evaluated on demand).
    func prepare(_ name: String) {
        var order: [String] = []
        var seen: Set<String> = [name]
        var stack: [(String, Bool)] = [(name, false)]
        while let (n, expanded) = stack.popLast() {
            if expanded {
                order.append(n)
                continue
            }
            stack.append((n, true))
            guard let path = valuePath(n), !evaluating.contains(n) || n == name else { continue }
            doc.expressions[path]?.root.walk { node in
                if case let .name(d) = node.kind, !seen.contains(d), cache[d] == nil, failed[d] == nil, problem[d] == nil, valuePath(d) != nil {
                    seen.insert(d)
                    stack.append((d, false))
                }
            }
        }
        for n in order where n != name && cache[n] == nil && varValues[n] == nil && failed[n] == nil && !evaluating.contains(n) {
            guard let path = valuePath(n) else { continue }
            evaluating.insert(n)
            do {
                let v = try evalIsolated(path)
                if path.hasPrefix("/vars/") { varValues[n] = v } else { cache[n] = v }
            } catch {
                failed[n] = error
            }
            evaluating.remove(n)
        }
    }

    /// Evaluates a document-level value with no locals in scope.
    func evalIsolated(_ path: String) throws(EvalFailure) -> DocumentValue {
        let saved = locals
        locals = []
        defer { locals = saved }
        return try eval(path)
    }

    func element(_ name: String) -> ScopeElement? {
        guard let el = root["elements"]?[name]?.object, let kind = el["kind"]?.string else { return nil }
        let count = (try? instanceCount(name)) ?? 0
        var runs = Set<String>()
        if kind == "text", let entry = el["text"]?.string, let (e, _, _) = filler.lookup(entry) {
            for t in DocumentChecker.entryTexts(e) { runs.formUnion(PlaceholderText(t).placeholders.map(\.run)) }
        }
        return ScopeElement(kind: kind, repeated: el["repeat"] != nil, count: count, runs: runs,
                            isPiece: DocumentChecker.pieceKinds.contains(kind), lets: Set(el["let"]?.object?.keys ?? []), name: name)
    }

    func isWhole(_ instance: DocumentInstance) -> Bool {
        let s = state[instance.whole] ?? InstanceState()
        return !s.crossed && !s.ghosted
    }

    func time(_ function: String, of action: String, at: Int) throws(ExpressionError) -> Double {
        let a = try inner { () throws(EvalFailure) in try self.resolveTopLevel(action) }
        guard let a else { throw ExpressionError("\(function)(\(action)): \(action) does not run for this problem", at: at) }
        return function == "start" ? a.start : a.end
    }

    /// How many instances element `name` has for this problem: its `repeat`, or one, or none
    /// when its `when` is false or an outline's `around` selects nothing (for any of its instances,
    /// when it repeats).
    func instanceCount(_ name: String) throws(EvalFailure) -> Int {
        if let c = counts[name] { return c }
        guard !countsPending.contains(name) else { throw EvalFailure(path: DocumentPath.join("/elements", name), message: "\(name)'s instances depend on themselves") }
        countsPending.insert(name)
        defer { countsPending.remove(name) }
        let p = DocumentPath.join("/elements", name)
        var n = 1
        if doc.expressions[p + "/repeat"] != nil {
            let v = try evalIsolated(p + "/repeat")
            guard let k = v.integer, (0...1000).contains(k) else { throw EvalFailure(path: p + "/repeat", message: "repeat is \(v), not an integer from 0 to 1000") }
            n = k
        }
        if doc.expressions[p + "/when"] != nil {
            let v = try evalIsolated(p + "/when")
            guard case let .truth(b) = v else { throw EvalFailure(path: p + "/when", message: "when is \(v.typeName), not a truth value") }
            if !b { n = 0 }
        }
        if n > 0, doc.expressions[p + "/around"] != nil {
            if doc.expressions[p + "/repeat"] != nil {
                // Each instance selects with its own `i`; the element has none when none of them selects anything.
                var selects = false
                for k in 0..<n where !selects { selects = !(try selection(p + "/around", locals: try instanceLocals(DocumentInstance(name, k)))).isEmpty }
                if !selects { n = 0 }
            } else if try selection(p + "/around").isEmpty {
                n = 0
            }
        }
        counts[name] = n
        return n
    }

    /// The locals one instance's keys and entries are evaluated with (section 6.5): `i` when its
    /// element repeats, and the values of the element's `let` for this instance, each after the
    /// values it names.
    func instanceLocals(_ instance: DocumentInstance) throws(EvalFailure) -> [String: DocumentValue] {
        var l: [String: DocumentValue] = instance.index.map { ["i": .number(Double($0))] } ?? [:]
        guard let lets = root["elements"]?[instance.element]?["let"]?.object else { return l }
        let p = DocumentPath.join("/elements", instance.element)
        for key in letOrder(lets, p) { l[key] = try evalLet(instance, key, locals: l) }
        return l
    }

    /// One name of an element's `let` for one instance, given the names before it in `locals`. The
    /// values being evaluated are kept, so that a value that names itself through another element's
    /// `let` (section 6.3, `s.m`) is an error and not a loop.
    private func evalLet(_ instance: DocumentInstance, _ key: String, locals l: [String: DocumentValue]) throws(EvalFailure) -> DocumentValue {
        let p = DocumentPath.join("/elements", instance.element, "let", key)
        let marker = LetUse(instance: instance, key: key)
        guard !lettingValues.contains(marker) else { throw EvalFailure(path: p, message: "\(instance)'s '\(key)' depends on itself") }
        lettingValues.append(marker)
        defer { lettingValues.removeLast() }
        return try eval(p, locals: l)
    }

    /// The value `key` of the `let` of `instance`: that name and the names of the same `let` it
    /// names, evaluated alone, with none of the locals of the expression that asked.
    func letValue(of instance: DocumentInstance, _ key: String) throws(EvalFailure) -> DocumentValue {
        let p = DocumentPath.join("/elements", instance.element)
        guard let lets = root["elements"]?[instance.element]?["let"]?.object, lets[key] != nil else {
            throw EvalFailure(path: p, message: "\(instance.element) has no let '\(key)'")
        }
        var needed: Set<String> = [key]
        var queue = [key]
        while let k = queue.popLast() {
            doc.expressions[DocumentPath.join(p, "let", k)]?.root.walk {
                if case let .name(x) = $0.kind, lets[x] != nil, needed.insert(x).inserted { queue.append(x) }
            }
        }
        let saved = locals
        locals = []
        defer { locals = saved }
        var l: [String: DocumentValue] = instance.index.map { ["i": .number(Double($0))] } ?? [:]
        for k in letOrder(lets, p) where needed.contains(k) { l[k] = try evalLet(instance, k, locals: l) }
        return l[key]!
    }

    func letValue(of instance: DocumentInstance, _ name: String, at: Int) throws(ExpressionError) -> DocumentValue {
        try inner { () throws(EvalFailure) in try self.letValue(of: instance, name) }
    }

    /// The members of group instance `group` (section 9.6): whole instances of other elements that
    /// are not groups and not fixed, evaluated once for the problem.
    func members(of group: DocumentInstance) throws(EvalFailure) -> [DocumentInstance] {
        if let kept = memberCache[group.whole] { return kept }
        let p = DocumentPath.join("/elements", group.element) + "/members"
        var out: [DocumentInstance] = []
        for m in try selection(p, locals: try instanceLocals(group)).instances {
            guard m.part == nil else { throw EvalFailure(path: p, message: "\(m) is a part of an instance, and a group's members are whole instances") }
            let el = root["elements"]?[m.element]?.object
            if el?["kind"] == .string("group") { throw EvalFailure(path: p, message: "\(m) is a group, and groups do not nest") }
            if el?["fixed"] == .bool(true) { throw EvalFailure(path: p, message: "\(m) is fixed, and a member of a group must not be") }
            if plane(ofElement: m.element) != plane(ofElement: group.element) {
                func say(_ name: String) -> String { plane(ofElement: name).map { "the plane \($0)" } ?? "the ground" }
                throw EvalFailure(
                    path: p,
                    message: "\(m) lies on \(say(m.element)) and its group \(group) on \(say(group.element)); a group's members lie on the group's plane (EXP-18), so put them on one plane")
            }
            out.append(m)
        }
        guard !out.isEmpty else { throw EvalFailure(path: p, message: "\(group) has no members: its members select nothing") }
        memberCache[group.whole] = out
        return out
    }

    // MARK: the watched part

    /// The numbers the `vars` that a `set` changes hold now.
    func currentValues() -> [String: Double] {
        var out: [String: Double] = [:]
        for name in following.changing {
            if case let .number(n)? = try? value(of: name) { out[name] = n }
        }
        return out
    }

    func resolve() throws(EvalFailure) -> ResolvedExplainer {
        let size = try drawingSize()
        let cameraOn = root["layouts"]?[layout]?["camera"] == .bool(true)
        for name in root["elements"]?.object?.keys ?? [] { _ = try instanceCount(name) }
        for name in following.changing.sorted() {
            let v = try evalIsolated(DocumentPath.join("/vars", name))
            guard case .number = v else {
                throw EvalFailure(path: DocumentPath.join("/vars", name), message: "\(name) is changed by a set, so it must start as a number, and it is \(v.typeName)")
            }
        }
        var steps: [ResolvedStep] = []
        var holding: String? = root["opening"]?.string
        let frames = cameraOn ? CameraFraming(self, size: size) : nil
        // The values the document starts with, and the frame the camera holds when the step before was
        // framed over its changes; nil where it holds its shot's frame at the values now.
        let initialValues = currentValues()
        var heldFrame: CameraFraming.Frame?
        for name in doc.sequence {
            let own = root["steps"]?[name]?.object ?? JSONObject()
            if !(try truth(DocumentPath.join("/steps", name, "when"))) { continue }
            let base = own["like"]?.string
            func source(_ key: String) -> String {
                own[key] == nil && base != nil && key != "when" ? DocumentPath.join("/steps", base!) : DocumentPath.join("/steps", name)
            }
            func value(_ key: String) -> JSONValue? {
                own[key] ?? (key == "when" ? nil : base.flatMap { root["steps"]?[$0]?[key] })
            }
            var shot = value("shot")?.string ?? holding

            // The actions, timed in their own order of dependency.
            stepActions = [:]
            resolvedActions = [:]
            notRunning = []
            newPlaces = []
            newAngles = []
            let actionsPath = source("actions") + "/actions"
            let actionObject = value("actions")?.object ?? JSONObject()
            for (k, v) in actionObject.entries { stepActions[k] = (v.object ?? JSONObject(), DocumentPath.join(actionsPath, k)) }
            var act: ResolvedAct?
            var doing: DoingStep?
            var startValues: [String: Double] = [:]
            dragHeld = nil
            if guided != nil, let actSpec = value("act")?.object {
                // A drag the viewer has let go of leaves its value where it was let go, and the step is
                // resolved from there (section 15.9).
                var began: Double?
                if actSpec["input"] == .string("drag"), let v = actSpec["value"]?.string {
                    if case let .number(n)? = try? self.value(of: v) { began = n }
                    if let held = guided?.steps[name]?.value {
                        varValues[v] = .number(held)
                        startValues[v] = held
                        dragHeld = v
                    }
                }
                // What the viewer may do is evaluated as the step opens (section 15.2).
                let a = try resolveAct(
                    actSpec, path: source("act") + "/act", stepLine: value("say")?.string ?? "", sayPath: source("say") + "/say", began: began)
                act = a
                if let record = guided?.steps[name], !record.shown {
                    let d = try resolveDoing(
                        a, record: record, names: actionObject.keys, stepPath: DocumentPath.join("/steps", name), shot: shot,
                        doShot: value("doShot")?.string)
                    doing = d
                    shot = d.shot
                }
            }
            let actions: [ResolvedAction]
            if let doing {
                actions = doing.actions
            } else {
                // Resolved in order of dependency, so that start() and end() find what they name
                // already timed; listed in the document's order.
                for k in timingOrder(actionObject.keys) { _ = try resolveTopLevel(k) }
                actions = actionObject.keys.compactMap { resolvedActions[$0] }
            }
            // In every layout, so that a document's findings do not depend on whether it has the camera.
            try checkFrames(step: name, shot: shot, actions)

            // The camera's lead: a move if the shot frames differently from the one the camera holds
            // (section 12.5). A step in which a `set` changes a value is framed over every checked
            // value of its changes, as the film frames it (section 10.3), and the camera holds that
            // frame when the next step begins. A shot that follows a value the step changes is framed
            // at the value as it begins, and the camera then holds it framed at the value as it ends
            // (section 10.4).
            var lead = 0.0
            var cuts = false
            if let frames {
                let carried = currentValues()
                let to: CameraFraming.Frame
                var next: CameraFraming.Frame?
                if let followed = try followedChange(step: name, shot: shot, actions: actions, carried: carried, initial: initialValues, size: size) {
                    to = followed.frames[0]
                    next = followed.frames[followed.frames.count - 1]
                } else {
                    let samples = ChangeSpan.samples(carried: carried, initial: initialValues, ChangeSpan.of(actions, from: carried).map(\.span))
                    to = try frames.frame(shot, over: samples)
                    next = samples.isEmpty ? nil : to
                }
                let held: CameraFraming.Frame
                if let heldFrame { held = heldFrame } else { held = try frames.frame(holding) }
                if held != to {
                    // A step that cuts goes to its shot at once, so its actions start at 0 (section 12.5).
                    if value("camera") == .string("cut") { cuts = true } else { lead = cameraAt + cameraDuration }
                }
                // A step with a `frame` ends in the last one's shot, framed for the step as its own shot is
                // (section 13.15).
                if let last = actions.filter({ $0.verb == "frame" }).max(by: { $0.start < $1.start }), let s = last.shot {
                    let samples = ChangeSpan.samples(carried: carried, initial: initialValues, ChangeSpan.of(actions, from: carried).map(\.span))
                    next = samples.isEmpty ? nil : try frames.frame(s, over: samples)
                }
                heldFrame = next
            }
            holding = actions.filter { $0.verb == "frame" }.max(by: { $0.start < $1.start })?.shot ?? shot

            let durationPath = source("duration") + "/duration"
            let latest = max(actions.map(\.end).max() ?? 0, doing?.segments.last ?? 0)
            // A step the viewer does lasts as long as what their marks have played; the player
            // adds its own beat after it.
            let timeline = doing != nil ? latest : try number(durationPath, default: latest, what: "duration")
            let hold = doing != nil ? 0 : try number(source("hold") + "/hold", default: 0, what: "hold")
            if timeline < 0 { throw EvalFailure(path: durationPath, message: "duration is \(Canonical.number(timeline)), which is negative") }
            if hold < 0 { throw EvalFailure(path: source("hold") + "/hold", message: "hold is \(Canonical.number(hold)), which is negative") }
            let counted = value("counts") == .bool(true)
            let pace = counted ? playback.countPace : 1

            let sayPath = source("say") + "/say"
            let line = try fill(value("say")?.string ?? "", at: sayPath)
            // A step the viewer does says its instruction instead, before the viewer can act.
            var lines = doing != nil ? [] : [ResolvedLine(time: 0, entry: line, caption: true, spoken: line.spoken != nil, count: false, action: nil)]
            var waits: [Double] = []
            if counted && playback.counts == .spoken && doing == nil { waits.append(0) }
            var markWaiters: [ResolvedAction] = []
            func collect(_ a: ResolvedAction, offset: Double) {
                if a.waitsForVoice && a.verb != "each" { waits.append(offset + a.start) }
                if a.waitsForMark != nil && a.verb != "each" { markWaiters.append(a) }
                if a.verb == "say", let text = a.text {
                    let isCount = countFlag(a.path)
                    let hidden = isCount && playback.counts == .shown
                    let caption = !hidden && captionFlag(a.path, count: isCount)
                    lines.append(ResolvedLine(time: offset + a.start, entry: text, caption: caption, spoken: !hidden && text.spoken != nil, count: isCount, action: a.path))
                }
                // An each that says a count waits so that each number is heard with its piece; a
                // count that is shown is not heard, so it does not wait (EXP-10).
                let shownCounts = playback.counts == .shown && saysCount(a.path)
                for it in a.iterations {
                    if a.waitsForVoice && !shownCounts { waits.append(offset + it.start) }
                    for x in it.actions { collect(x, offset: offset) }
                }
            }
            for a in actions { collect(a, offset: 0) }
            lines += doing?.lines ?? []
            // A wait for a mark holds until the voice reaches it in a line begun by then. Where no line
            // of the step has the mark, as in a wording or translation that lacks it, the action waits
            // for the lines begun, as a wait for the voice does (section 14.4).
            var markWaits: [MarkWait] = []
            var held: [(action: ResolvedAction, mark: String)] = []
            var lacking = Set<String>()
            for a in markWaiters {
                guard let mark = a.waitsForMark else { continue }
                let carrying = lines.filter { $0.spoken && $0.entry.marks.contains { $0.name == mark } }
                if carrying.isEmpty {
                    waits.append(a.start)
                    lacking.insert(a.path)
                } else if carrying.contains(where: { $0.time <= a.start + 1e-9 }) {
                    markWaits.append(MarkWait(time: a.start, mark: mark))
                    held.append((a, mark))
                } else {
                    let at = Canonical.number(carrying.map(\.time).min() ?? 0)
                    throw EvalFailure(
                        path: a.path + "/wait",
                        message: "step \(name): \(a.name) waits for @\(mark) at \(Canonical.number(a.start)) s, and the line with it begins at \(at) s, after it")
                }
            }
            findings += Self.sameMomentMarkWarnings(step: name, held: held, lines: lines, values: problem)
            try checkChanges(actions)
            applyEffects(actions)

            // Paced, then moved later by the camera's lead; the step's line stays at 0.
            func shift(_ t: Double) -> Double { lead + pace * t }
            let retimed = actions.map { a -> ResolvedAction in
                var x = Self.retime(a, pace: pace, lead: lead)
                if lacking.contains(a.path) { x.waitsForVoice = true }
                return x
            }
            // In time order; lines at the same moment keep the document's order.
            for k in lines.indices where k > 0 || doing != nil { lines[k].time = shift(lines[k].time) }
            let order = lines.indices.sorted { (a: Int, b: Int) -> Bool in
                lines[a].time != lines[b].time ? lines[a].time < lines[b].time : a < b
            }
            lines = order.map { lines[$0] }
            waits = waits.map(shift)
            markWaits = markWaits.map { MarkWait(time: shift($0.time), mark: $0.mark) }
            let t = pace * timeline
            let h = pace * hold
            if let doing { act?.segments = doing.segments.map(shift) }
            act?.lead = lead
            steps.append(ResolvedStep(
                name: name, shot: shot, lead: lead, timeline: t, hold: h, duration: lead + t + h, counts: counted, line: line,
                actions: retimed, lines: lines, waits: waits, cuts: cuts, markWaits: markWaits, act: act, startValues: startValues))
            // The steps after one the viewer is doing depend on what they have yet to mark.
            if let record = guided?.steps[name], !record.done { break }
        }
        let intro = try root["intro"]?["watch"]?.string.map { name throws(EvalFailure) in try fill(name, at: "/intro/watch") }
        // Do it with me's line may be absent from a wording that plays only the watched part.
        let guided = (root["intro"]?["guided"]?.string).flatMap { try? fill($0, at: "/intro/guided") }
        return ResolvedExplainer(
            problem: problem, layout: layout, size: size, camera: cameraOn, wording: wordingName, locale: filler.locale,
            playback: playback, intro: intro, guidedIntro: guided ?? intro, steps: steps, fallbacks: fallbacks.sorted(), findings: findings)
    }

    /// A warning for each action that waits for a mark at the moment of another that waits for a later
    /// one: the holds follow one another, so both start when the voice reaches the later mark (section 12.6).
    static func sameMomentMarkWarnings(
        step: String, held: [(action: ResolvedAction, mark: String)], lines: [ResolvedLine], values: [String: DocumentValue]
    ) -> [DocumentFinding] {
        // Where the voice reaches a mark: in the first line that has it, at the mark's place in the line.
        func reached(_ mark: String) -> (Double, Int, Int) {
            let carrying = lines.enumerated().filter { $0.element.spoken && $0.element.entry.marks.contains { $0.name == mark } }
            guard let first = carrying.min(by: { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }) else { return (0, 0, 0) }
            return (first.element.time, first.offset, first.element.entry.marks.first { $0.name == mark }?.offset ?? 0)
        }
        func earlier(_ a: String, _ b: String) -> Bool { reached(a) < reached(b) }
        var out: [DocumentFinding] = []
        var done = Set<Int>()
        for (k, first) in held.enumerated() where !done.contains(k) {
            let group = held.indices.filter { abs(held[$0].action.start - first.action.start) < 1e-9 }
            done.formUnion(group)
            let marks = Set(group.map { held[$0].mark })
            guard marks.count > 1, let later = marks.max(by: earlier) else { continue }
            let last = held[group.first { held[$0].mark == later }!]
            var seen = Set<String>()
            for i in group where held[i].mark != later && seen.insert(held[i].mark).inserted {
                let a = held[i]
                let moment = Canonical.number(a.action.start)
                var f = DocumentFinding(
                    .warning, .eval, last.action.path + "/wait", values: values,
                    "step \(step): \(a.action.name) waits for @\(a.mark) and \(last.action.name) waits for @\(last.mark), both at \(moment) s, so the holds follow one another and both start when the voice reaches @\(last.mark); start \(last.action.name) at end(\(a.action.name))")
                f.time = a.action.start
                out.append(f)
            }
        }
        return out
    }

    /// The mark a `wait` names, without its `@`: nil for a wait for the voice or none.
    static func mark(waitedFor wait: JSONValue?) -> String? {
        guard case let .string(s)? = wait, s.hasPrefix("@") else { return nil }
        return String(s.dropFirst())
    }

    func countFlag(_ path: String) -> Bool { doc.json.value(at: path + "/count") == .bool(true) }

    /// Whether the `each` at `path` says a count in its `then`.
    func saysCount(_ path: String) -> Bool {
        (doc.json.value(at: path + "/then")?.object?.entries ?? []).contains { $0.value["do"] == .string("say") && $0.value["count"] == .bool(true) }
    }

    func captionFlag(_ path: String, count: Bool) -> Bool {
        if case let .bool(b)? = doc.json.value(at: path + "/caption") { return b }
        return !count
    }

    func drawingSize() throws(EvalFailure) -> CGSize {
        let p = DocumentPath.join("/layouts", layout, "size")
        guard doc.expressions[p + "/0"] != nil else { return CGSize(width: 1000, height: 540) }
        let w = try number(p + "/0", locals: areaLocals, what: "the width")
        let h = try number(p + "/1", locals: areaLocals, what: "the height")
        guard w > 0, h > 0 else { throw EvalFailure(path: p, message: "the drawing's size is not positive") }
        return CGSize(width: w, height: h)
    }

    /// `a` with every time multiplied by `pace` and moved later by `lead`.
    static func retime(_ a: ResolvedAction, pace: Double, lead: Double) -> ResolvedAction {
        var x = a
        x.start = lead + pace * a.start
        x.end = lead + pace * a.end
        x.duration = pace * a.duration
        x.stagger = pace * a.stagger
        x.fade = pace * a.fade
        x.starts = a.starts.map { lead + pace * $0 }
        x.iterations = a.iterations.map { it in
            var y = it
            y.start = lead + pace * it.start
            y.actions = it.actions.map { retime($0, pace: pace, lead: lead) }
            return y
        }
        return x
    }

    /// Fills entry `name`, used at `path`, with the names now in scope.
    func fill(_ name: String, at path: String, runs: [String: String] = [:]) throws(EvalFailure) -> FilledEntry {
        do {
            let f = try filler.fill(name, value: { (x: String) throws(ExpressionError) -> DocumentValue? in try self.value(of: x) },
                                    evaluate: { (e: DocumentExpression) throws(ExpressionError) -> DocumentValue in try Evaluator(scope: self).evaluate(e) },
                                    runs: runs)
            if f.locale != filler.locale { fallbacks.insert(name) }
            return f
        } catch {
            if let n = nested {
                nested = nil
                throw n
            }
            throw EvalFailure(path: error.path, at: error.at, message: error.message + " (as \(path) uses it)", code: error.code)
        }
    }

    // MARK: actions

    static func kind(of verb: String) -> String? {
        switch verb {
        case "appear", "tag", "pulse": "appear"
        case "fade": "fade"
        case "draw", "cross", "tint": "draw"
        case "move", "gather", "turn": "travel"
        default: nil
        }
    }

    /// The top-level action `name` of the step being resolved, or nil when it does not run.
    func resolveTopLevel(_ name: String) throws(EvalFailure) -> ResolvedAction? {
        if let a = resolvedActions[name] { return a }
        if notRunning.contains(name) { return nil }
        guard let (o, path) = stepActions[name] else { throw EvalFailure(path: "", message: "there is no action '\(name)' in this step") }
        guard !timing.contains(name) else { throw EvalFailure(path: path + "/at", message: "\(name)'s start depends on itself") }
        guard timing.count < Self.maxChain else {
            throw EvalFailure(path: path + "/at", message: "\(name) is timed through more than \(Self.maxChain) actions that name one another")
        }
        timing.insert(name)
        defer { timing.remove(name) }
        guard let a = try resolveAction(name, o, path, iterationStart: nil, current: nil, locals: [:]) else {
            notRunning.insert(name)
            return nil
        }
        resolvedActions[name] = a
        return a
    }

    /// One action. Inside an `each`, `iterationStart` is the iteration's start, `current` its
    /// instance and `locals` its `i` and `let`. For a right mark in do it with me (section 15.3),
    /// `taken` replaces its targets with the instances the mark took, and `startsAt` its start.
    func resolveAction(
        _ name: String, _ o: JSONObject, _ path: String, iterationStart: Double?, current: DocumentInstance?, locals: [String: DocumentValue],
        taken: [DocumentInstance]? = nil, startsAt: Double? = nil
    ) throws(EvalFailure) -> ResolvedAction? {
        // The iteration's locals are in scope for the lines the action fills, too.
        self.locals.append(locals)
        defer { self.locals.removeLast() }
        guard try truth(path + "/when", locals: locals) else { return nil }
        let verb = o["do"]?.string ?? ""
        // A `set` that changes a `vars` value has no target (section 13.9).
        let setsValue = verb == "set" && o["value"] != nil
        let at = startsAt != nil ? 0 : try number(path + "/at", locals: locals, default: 0, what: "at")
        if at < 0 { throw EvalFailure(path: path + "/at", message: "at is \(Canonical.number(at)), which is negative") }
        let start = startsAt ?? (iterationStart ?? 0) + at
        var targets: [DocumentInstance] = []
        let hasTarget = doc.expressions[path + "/target"] != nil || taken != nil
        if let taken, verb != "say", !setsValue {
            targets = taken
        } else if hasTarget, taken == nil {
            targets = try selection(path + "/target", locals: locals).instances
        } else if let current, verb != "say", !setsValue {
            targets = [current]
        }
        try checkTargets(verb, targets, path)
        let kind = Self.kind(of: verb)
        // A `frame` is a camera move: by default the style's camera duration and curve (section 13.15).
        let frames = verb == "frame"
        var dur =
            frames
            ? try number(path + "/dur", locals: locals, default: cameraDuration, what: "dur")
            : kind == nil && !setsValue ? 0 : try number(path + "/dur", locals: locals, default: kind.flatMap { durations[$0] } ?? 0, what: "dur")
        // A value a drag has left where the step's own set takes it has nowhere to go, and takes no time.
        if setsValue, let held = dragHeld, o["value"] == .string(held), case let .number(now)? = varValues[held],
            abs(now - (try number(path + "/to", locals: locals, what: "to"))) < 1e-9
        {
            dur = 0
        }
        let each = try number(path + "/each", locals: locals, default: 0, what: "each")
        let fade = verb == "cross" ? try number(path + "/fade", locals: locals, default: 0, what: "fade") : 0
        for (v, k) in [(dur, "dur"), (each, "each"), (fade, "fade")] where v < 0 {
            throw EvalFailure(path: path + "/" + k, message: "\(k) is \(Canonical.number(v)), which is negative")
        }
        let reverse = o["reverse"] == .bool(true)
        let n = targets.count
        var end: Double
        if (hasTarget || current != nil) && verb != "say" && !setsValue {
            end = n == 0 ? start : start + Double(n - 1) * each + dur + fade
        } else {
            end = start + dur
        }
        let starts = (0..<n).map { k in start + Double(reverse ? n - 1 - k : k) * each }
        var text: FilledEntry?
        var iterations: [ResolvedIteration] = []
        var valueTo: Double?
        switch verb {
        case "set" where setsValue:
            valueTo = try number(path + "/to", locals: locals, what: "to")
        case "say":
            text = try fill(o["line"]?.string ?? "", at: path + "/line")
        case "set", "tag":
            text = try fill(o["text"]?.string ?? "", at: path + "/text")
        case "appear":
            if let t = o["text"]?.string { text = try fill(t, at: path + "/text") }
            if doc.expressions[path + "/place"] != nil {
                let v = try eval(path + "/place", locals: locals)
                guard case .placement = v else { throw EvalFailure(path: path + "/place", message: "place is \(v.typeName), not a placement") }
                if n != 10 || !targets.allSatisfy({ element($0.element)?.kind == "one" && $0.part == nil }) {
                    throw EvalFailure(path: path + "/place", message: "split() places ten ones, and the targets are \(n) instance\(n == 1 ? "" : "s")")
                }
            }
        case "fade":
            if o["to"] != .string("ghost") {
                for (k, t) in targets.enumerated() {
                    let to = try number(path + "/to", locals: Self.perInstance(locals, k, inEach: iterationStart != nil), what: "to")
                    if !(0...1).contains(to) { throw EvalFailure(path: path + "/to", message: "to is \(Canonical.number(to)), not from 0 to 1") }
                    if to < Components.ghostOpacity - 1e-12, t.part == nil, element(t.element)?.isPiece == true {
                        throw EvalFailure(path: path + "/to", message: "\(t) is a piece, which is never faded below a ghost")
                    }
                }
            }
        case "gather":
            let from = try selection(path + "/from", locals: locals)
            if from.count != n {
                throw EvalFailure(path: path + "/from", message: "gather moves \(n) target\(n == 1 ? "" : "s") from \(from.count) instance\(from.count == 1 ? "" : "s"); they must be as many")
            }
        case "move":
            if doc.expressions[path + "/to/0"] != nil {
                for (k, t) in targets.enumerated() {
                    let l = Self.perInstance(locals, k, inEach: iterationStart != nil)
                    let x = try number(path + "/to/0", locals: l, what: "x")
                    let y = try number(path + "/to/1", locals: l, what: "y")
                    newPlaces.append((t.whole, CGPoint(x: x, y: y)))
                }
            }
        case "turn":
            // A turn that is a mark leaves nothing, so it does not change the place's angle.
            if doc.expressions[path + "/to"] != nil && o["mark"] != .bool(true) {
                for (k, t) in targets.enumerated() {
                    let angle = try number(path + "/to", locals: Self.perInstance(locals, k, inEach: iterationStart != nil), what: "to")
                    newAngles.append((t.whole, angle, starts[k]))
                }
            }
        case "each":
            let saved = locals
            var t = start
            var latest = start
            let letObject = o["let"]?.object ?? JSONObject()
            for (k, inst) in targets.enumerated() {
                var l = saved
                l["i"] = .number(Double(k))
                l["index"] = .number(Double(inst.index ?? 0))
                for key in letOrder(letObject, path) {
                    l[key] = try eval(DocumentPath.join(path, "let", key), locals: l)
                }
                let gap = try number(path + "/gap", locals: l, what: "gap")
                if gap < 0 { throw EvalFailure(path: path + "/gap", message: "gap is \(Canonical.number(gap)), which is negative") }
                var inner: [ResolvedAction] = []
                for (key, v) in o["then"]?.object?.entries ?? [] {
                    let ip = DocumentPath.join(path, "then", key)
                    if let a = try resolveAction(key, v.object ?? JSONObject(), ip, iterationStart: t, current: inst, locals: l) {
                        inner.append(a)
                        latest = max(latest, a.end)
                    }
                }
                iterations.append(ResolvedIteration(index: k, instance: inst, start: t, locals: l, actions: inner))
                t += gap
            }
            end = max(t, latest)
        default:
            break
        }
        // A change of a value takes the curve of travel, by default (section 13.9).
        let ease: String? = frames ? (o["ease"]?.string ?? cameraEasing) : kind == nil && !setsValue ? nil : (o["ease"]?.string ?? kindEasings[kind ?? "travel"])
        var resolved = ResolvedAction(
            name: name, path: path, verb: verb, targets: targets, start: start, duration: dur, stagger: each, reverse: reverse, fade: fade,
            end: end, ease: ease, mark: o["mark"] == .bool(true), waitsForVoice: o["wait"] == .string("voice"), waitsForMark: iterationStart == nil ? Self.mark(waitedFor: o["wait"]) : nil, starts: starts,
            text: text, iterations: iterations)
        if setsValue {
            resolved.value = o["value"]?.string
            resolved.valueTo = valueTo
        }
        if frames { resolved.shot = o["shot"]?.string }
        return resolved
    }

    /// The locals a per-instance key of an action is evaluated with for the instance at position
    /// `k` of its selection: `i` is that position, except in an `each`'s `then`, where it is the
    /// iteration's own (section 13.13).
    static func perInstance(_ locals: [String: DocumentValue], _ k: Int, inEach: Bool) -> [String: DocumentValue] {
        inEach ? locals : locals.merging(["i": .number(Double(k))]) { $1 }
    }

    /// The step's actions, each after those its `at` names through `start()` and `end()`.
    func timingOrder(_ names: [String]) -> [String] {
        var order: [String] = []
        var seen = Set<String>()
        for root in names where !seen.contains(root) {
            seen.insert(root)
            var stack: [(String, Bool)] = [(root, false)]
            while let (n, expanded) = stack.popLast() {
                if expanded {
                    order.append(n)
                    continue
                }
                stack.append((n, true))
                guard let path = stepActions[n]?.path else { continue }
                doc.expressions[path + "/at"]?.root.walk { node in
                    if case let .call(f, args) = node.kind, f == "start" || f == "end", case let .name(d)? = args.first?.kind,
                        stepActions[d] != nil, !seen.contains(d)
                    {
                        seen.insert(d)
                        stack.append((d, false))
                    }
                }
            }
        }
        return order
    }

    /// An `each`'s `let` names in an order of dependency.
    func letOrder(_ lets: JSONObject, _ path: String) -> [String] {
        var out: [String] = []
        var left = lets.keys
        while !left.isEmpty {
            let before = left.count
            for k in left {
                var deps = Set<String>()
                doc.expressions[DocumentPath.join(path, "let", k)]?.root.walk { if case let .name(x) = $0.kind { deps.insert(x) } }
                if deps.intersection(Set(left)).subtracting([k]).isEmpty {
                    out.append(k)
                    left.removeAll { $0 == k }
                }
            }
            if left.count == before { return out + left }
        }
        return out
    }

    func checkTargets(_ verb: String, _ targets: [DocumentInstance], _ path: String) throws(EvalFailure) {
        for t in targets {
            guard let el = element(t.element) else { continue }
            let ok: Bool
            switch verb {
            case "cross", "look": ok = el.isPiece && t.part == nil
            case "draw": ok = DocumentChecker.strokedKinds.contains(el.kind) && t.part == nil
            case "tint", "set": ok = t.part == nil ? (verb == "tint" || el.kind == "text") : { if case .run = t.part { true } else { false } }()
            case "move", "gather", "tag", "pulse": ok = t.part == nil
            case "turn":
                ok = t.part == nil && DocumentChecker.turnableKinds.contains(el.kind)
                if ok && el.kind == "group" { try checkGroupTurns(t, path + "/target") }
            default: ok = true
            }
            if !ok { throw EvalFailure(path: path + "/target", message: "\(verb) cannot act on \(t)") }
            // One source of motion: where an instance's reference point or angle follows a value, a
            // verb does not also move or turn it (section 13.6). A group holding it may be moved.
            let verbs: [String: Set<String>] = following.changing.isEmpty ? [:] : ["move": following.placed, "gather": following.placed, "turn": following.turned]
            if let followed = verbs[verb], t.part == nil, followed.contains(t.element) {
                let what = verb == "turn" ? "angle" : "reference point"
                throw EvalFailure(
                    path: path + "/target",
                    message: "\(t.element) follows a value that a set changes, so its \(what) is set by that value and \(verb) cannot also set it; \(verb) a group that holds it instead")
            }
        }
    }

    /// What keeps a step's `frame`s one change at a time (section 13.15, EXP-11). Two `frame`s that start
    /// together or overlap, and one that starts before the change a following shot follows has ended, are
    /// errors in every profile. Another action running while one moves the camera, and a wait for the
    /// voice that stops one part way, are `motion` findings.
    func checkFrames(step: String, shot: String?, _ actions: [ResolvedAction]) throws(EvalFailure) {
        let frames = actions.filter { $0.verb == "frame" }.sorted { $0.start < $1.start }
        guard !frames.isEmpty else { return }
        var every: [ResolvedAction] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list {
                every.append(a)
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        let seconds = Canonical.number
        for f in frames {
            let what = "step \(step): \(f.path) moves the camera to \(f.shot ?? "") from \(seconds(f.start)) s to \(seconds(f.end)) s"
            var running: [ResolvedAction] = []
            for a in every where a.path != f.path {
                if a.verb == "frame", abs(a.start - f.start) < 1e-9 {
                    throw EvalFailure(path: a.path, message: "\(what), and this frame starts at the same moment; the camera moves to one shot at a time")
                }
                if a.verb == "say" {
                    // Speech is not motion, but a wait for the voice inside the move would stop the camera part way.
                    if a.waitsForVoice || a.waitsForMark != nil, a.start > f.start + 1e-9, a.start < f.end - 1e-9 {
                        try motionRule(
                            path: a.path + "/wait",
                            found: "\(what), and this say waits for the voice at \(seconds(a.start)) s, which would stop the camera part way",
                            reason: "a camera that stops and starts again may read as two moves",
                            rule: "wait before the frame or after it")
                    }
                    continue
                }
                let instant = a.end <= a.start + 1e-9
                let overlaps =
                    instant ? (a.start >= f.start - 1e-9 && a.start < f.end - 1e-9) : (a.start < f.end - 1e-9 && a.end > f.start + 1e-9)
                if overlaps, a.verb == "frame" {
                    // Two moves at once give the camera no one place to be.
                    throw EvalFailure(
                        path: a.path,
                        message: "\(what), and this frame moves the camera from \(seconds(a.start)) s to \(seconds(a.end)) s; the camera moves to one shot at a time")
                }
                if overlaps { running.append(a) }
            }
            if let first = running.first {
                try motionRule(
                    path: first.path, warningPath: f.path,
                    found: "\(what), and \(Self.running(running))",
                    reason: "a learner watching the camera move may not also follow what moves in the picture",
                    rule: "nothing else runs while the camera moves")
            }
        }
        // A frame before the change a following shot follows would leave that shot, and the camera would jump
        // back to it as the change began.
        if let value = Self.followedValue(of: shot, in: root), let change = every.first(where: { $0.value == value }),
            let early = frames.first(where: { $0.start < change.end - 1e-9 })
        {
            throw EvalFailure(
                path: early.path,
                message: "step \(step): the camera follows \(value) in shot \(shot ?? ""), and this frame starts at \(seconds(early.start)) s, before \(change.path) ends at \(seconds(change.end)) s; move the camera with frame only after the change it follows")
        }
    }

    /// An error where two `set`s of one value in the step's actions overlap in time (section 13.9).
    func checkChanges(_ actions: [ResolvedAction]) throws(EvalFailure) {
        var sets: [ResolvedAction] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list {
                if a.value != nil { sets.append(a) }
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        guard sets.count > 1 else { return }
        sets.sort { $0.start < $1.start }
        for (k, later) in sets.enumerated() {
            for earlier in sets[..<k] where earlier.value == later.value {
                if earlier.end > later.start + 1e-9 || abs(earlier.start - later.start) < 1e-9 {
                    throw EvalFailure(
                        path: later.path, message: "\(later.value ?? "") is changed by \(earlier.path) and by this set at once; a value is changed by one set at a time")
                }
            }
        }
    }

    /// An error unless every member of group instance `group` has geometry that turns (section 9.6).
    func checkGroupTurns(_ group: DocumentInstance, _ path: String) throws(EvalFailure) {
        for m in try members(of: group) {
            let kind = root["elements"]?[m.element]?["kind"]?.string ?? ""
            if !DocumentChecker.turningMembers.contains(kind) {
                throw EvalFailure(path: path, message: "\(group) cannot be turned: its member \(m) is a \(kind), which does not turn")
            }
        }
    }

    /// What the step's actions leave for the next step's selections: crossed-out and ghosted
    /// pieces, and new places. A mark is undone as the next step begins, so it leaves nothing.
    func applyEffects(_ actions: [ResolvedAction]) {
        applyValues(actions)
        applyPieces(actions)
    }

    /// A set of a value leaves it at its `to`, the one that ends last winning.
    private func applyValues(_ actions: [ResolvedAction]) {
        var sets: [(end: Double, name: String, to: Double)] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list where !a.mark {
                if let name = a.value, let to = a.valueTo { sets.append((a.end, name, to)) }
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        for (_, name, to) in sets.enumerated().sorted(by: { ($0.element.end, $0.offset) < ($1.element.end, $1.offset) }).map(\.element) {
            varValues[name] = .number(to)
        }
    }

    private func applyPieces(_ actions: [ResolvedAction]) {
        for a in actions where !a.mark {
            switch a.verb {
            case "cross":
                for t in a.targets where t.part == nil {
                    state[t, default: InstanceState()].crossed = true
                    if a.fade > 0 { state[t, default: InstanceState()].ghosted = true }
                }
            case "fade":
                let ghost = doc.json.value(at: a.path + "/to") == .string("ghost")
                for t in a.targets where t.part == nil { state[t, default: InstanceState()].ghosted = ghost }
            default:
                break
            }
            for it in a.iterations { applyPieces(it.actions) }
        }
        for (t, p) in newPlaces { state[t, default: InstanceState()].place = p }
        newPlaces = []
        // In the order of their moments, so that the last turn to start leaves its angle.
        for (t, angle, _) in newAngles.enumerated().sorted(by: { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }).map(\.element) {
            state[t, default: InstanceState()].angle = angle
        }
        newAngles = []
    }
}

extension DocumentChecker {
    static func entryTexts(_ entry: JSONValue) -> [String] {
        switch entry {
        case let .string(s): return [s]
        case let .object(o):
            var out = ["text", "spoken"].compactMap { o[$0]?.string }
            out += (o["forms"]?.object?.entries ?? []).compactMap { $0.value.string }
            out += (o["cases"]?.object?.entries ?? []).compactMap { $0.value.string }
            return out
        default: return []
        }
    }
}
