import CoreGraphics
import Foundation

// A `vars` value that a `set` with `value` changes during a step (capability `drawing.follow`,
// section 9.7 of the format's reference), and the instances whose keys name it, drawn again at each
// moment with the value then.

/// One `set` of a value in one step: from the value it holds as the set starts to `to`, over
/// `duration` from `start`, by `easing`. Times are on the step's clock.
struct ValueTrack: Sendable {
    var name: String
    var from: Double
    var to: Double
    var start: Double
    var duration: Double
    var easing: Easing
    var easingName: String
    var mark: Bool
    var path: String
    /// The names of the elements that follow the value.
    var follows: [String] = []

    func apply(at t: Double, holdingAt wait: Double? = nil, to values: inout [String: Double]) {
        guard t >= start else { return }
        let p = progress(duration > 0 ? Motion.settled(t, toEnd: start + duration, heldAt: wait) : t, start: start, duration: duration, easing)
        values[name] = mix(from, to, p)
    }
}

/// One change of a value in a step as framing needs it: the value it changes, the number it holds as
/// the change starts and the one it ends at, and when. Times are on the step's clock.
struct ChangeSpan: Equatable, Sendable {
    var name: String
    var from: Double
    var to: Double
    var start: Double
    var duration: Double

    init(name: String, from: Double, to: Double, start: Double, duration: Double) {
        self.name = name
        self.from = from
        self.to = to
        self.start = start
        self.duration = duration
    }

    init(_ track: ValueTrack) { self.init(name: track.name, from: track.from, to: track.to, start: track.start, duration: track.duration) }

    /// The `set`s of values among `actions` and the actions of their `each`s, in the order they
    /// start (those that start together in the order given), each from the number it finds there
    /// (section 13.9): `carried`, or where an earlier `set` of the value left it.
    static func of(_ actions: [ResolvedAction], from carried: [String: Double]) -> [(action: ResolvedAction, span: ChangeSpan)] {
        var sets: [ResolvedAction] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list {
                if a.value != nil { sets.append(a) }
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        var now = carried
        var out: [(action: ResolvedAction, span: ChangeSpan)] = []
        let order = sets.indices.sorted { sets[$0].start != sets[$1].start ? sets[$0].start < sets[$1].start : $0 < $1 }
        for k in order {
            let a = sets[k]
            guard let name = a.value, let to = a.valueTo, let from = now[name] else { continue }
            out.append((a, ChangeSpan(name: name, from: from, to: to, start: a.start, duration: a.duration)))
            now[name] = to
        }
        return out
    }

    /// The values a step's shot is framed at (sections 10.1 and 10.3): for each change, every checked
    /// value of it, with the other values as they are then (those of the changes that start earlier at
    /// their ends, the rest as the step begins). A change that takes no time has only its two ends. A
    /// step with no change has none, unless its values are not the ones the document starts with:
    /// then the values it begins with. Empty when the step is framed at the values it starts with
    /// and these are the document's own, as a document without a changing value is.
    static func samples(carried: [String: Double], initial: [String: Double], _ spans: [ChangeSpan]) -> [[String: Double]] {
        guard !spans.isEmpty else { return carried == initial ? [] : [carried] }
        return runs(carried: carried, spans).flatMap { $0.map(\.values) }
    }

    /// For each change, its checked values in order, each with the time on the step's clock at which the
    /// change reaches it.
    static func runs(carried: [String: Double], _ spans: [ChangeSpan]) -> [[(values: [String: Double], time: Double)]] {
        spans.map { span in
            var base = carried
            for earlier in spans where earlier.start < span.start { base[earlier.name] = earlier.to }
            let n = span.duration > 0 ? DocumentFilm.checkedValues : 2
            return (0..<n).map { k in
                var v = base
                v[span.name] = k == n - 1 ? span.to : mix(span.from, span.to, Double(k) / Double(n - 1))
                return (v, span.start + span.duration * Double(k) / Double(n - 1))
            }
        }
    }
}

/// One `set` of a value in a step, as a player plays it (section 13.9): what a timeline and a tool that
/// reads the step report. Times are on the step's clock.
public struct ValueChange: Equatable, Sendable {
    public var name: String
    /// The value as the change starts, and the one it ends at.
    public var from: Double
    public var to: Double
    public var start: Double
    public var end: Double
    /// The name of the curve.
    public var ease: String
    public var mark: Bool
    /// The JSON Pointer of the action.
    public var path: String
    /// The elements that follow the value, in draw order.
    public var follows: [String]
}

/// Evaluates the instances that follow a changing value again, for the values given. It holds the
/// resolver the film was built with, so a picture at a moment evaluates the document for them.
///
/// It may be called from more than one thread; calls are serialised.
final class FollowEvaluator: @unchecked Sendable {
    private let resolver: Resolver
    private let roles: DocumentRoles
    /// The instances as they stand before the first step, at the values' starting numbers.
    let base: [DrawnInstance]
    /// The indices of `base` that follow a changing value.
    let followers: [Int]
    let initial: [String: Double]
    private let lock = NSLock()
    private var kept: (values: [String: Double], instances: [Int: DrawnInstance])?
    /// Each follower as it was at the last values it could be evaluated at.
    private var lastGood: [Int: DrawnInstance] = [:]

    init(resolver: Resolver, roles: DocumentRoles, base: [DrawnInstance], followers: [Int], initial: [String: Double]) {
        self.resolver = resolver
        self.roles = roles
        self.base = base
        self.followers = followers
        self.initial = initial
    }

    /// Each follower evaluated at `values`, or what failed for it.
    func evaluate(at values: [String: Double]) -> [Int: Result<DrawnInstance, EvalFailure>] {
        lock.lock()
        defer { lock.unlock() }
        return build(values)
    }

    /// The followers at `values`. One that cannot be evaluated there is as it was at the last values
    /// that it could be, or as it is before the first step if there were none (section 6.6).
    func instances(at values: [String: Double]) -> [Int: DrawnInstance] {
        lock.lock()
        defer { lock.unlock() }
        if let kept, kept.values == values { return kept.instances }
        var out: [Int: DrawnInstance] = [:]
        for (k, result) in build(values) {
            if case let .success(inst) = result { lastGood[k] = inst }
            out[k] = lastGood[k] ?? base[k]
        }
        kept = (values, out)
        return out
    }

    // The followers are evaluated as the film built them: before any step has moved or turned them,
    // so what a verb has done to one stays an offset in its look.
    private func build(_ values: [String: Double]) -> [Int: Result<DrawnInstance, EvalFailure>] {
        let savedValues = resolver.varValues
        let savedState = resolver.state
        defer {
            resolver.varValues = savedValues
            resolver.state = savedState
        }
        resolver.state = [:]
        for (name, v) in values { resolver.varValues[name] = .number(v) }
        var out: [Int: Result<DrawnInstance, EvalFailure>] = [:]
        for k in followers {
            do {
                out[k] = .success(try DocumentFilm.drawn(base[k].instance, resolver, roles))
            } catch {
                out[k] = .failure(error)
            }
        }
        return out
    }

    /// The painter's instances and the looks at `values`: each follower's geometry evaluated again,
    /// and its position and place moved with its reference point, so that what verbs have done to it
    /// (an offset, a scale, an opacity) is kept.
    func adjusted(_ looks: [InstanceLook], at values: [String: Double]) -> (instances: [DrawnInstance], looks: [InstanceLook]) {
        guard !followers.isEmpty, values != initial else { return (base, looks) }
        var instances = base
        var out = looks
        for (k, inst) in self.instances(at: values) {
            let was = base[k]
            let dx = inst.reference.x - was.reference.x
            let dy = inst.reference.y - was.reference.y
            out[k].position.x += dx
            out[k].position.y += dy
            out[k].place.x += dx
            out[k].place.y += dy
            if inst.start.turn != was.start.turn { out[k].turn = inst.start.turn }
            if case .text = inst.shape, inst.start.text != was.start.text { out[k].text = inst.start.text }
            instances[k] = inst
        }
        return (instances, out)
    }
}

/// What a document's `set` with `value` changes, and which elements follow it (section 9.7): found
/// from the document's text, with no problem's values.
struct FollowAnalysis: Sendable {
    /// The `vars` values a `set` changes.
    let changing: Set<String>
    /// The elements that follow a changing value: those with a key that names one, directly or
    /// through the document's `let` or the element's own, and groups, arrows and outlines that hold or select one.
    let following: Set<String>
    /// The elements whose reference point follows a value, which a `move` or a `gather` could not
    /// also place. A group's does, too, but a group is moved as a whole: its reference follows
    /// what it holds, and the move is kept as an offset from there.
    let placed: Set<String>
    /// The elements whose angle or pivot follows a value, which a `turn` could not also set.
    let turned: Set<String>
    /// For each changing value, the elements that follow it.
    let byValue: [String: Set<String>]
    /// The elements whose `z` follows a changing value, so that the draw order is found at each moment.
    let ordering: Set<String>

    /// The keys of an element that are fixed for a problem or evaluated once, so that they do not follow.
    static let steady: Set<String> = ["repeat", "when", "members", "start"]

    /// The names an expression takes as values, and the values of another element's `let` it takes
    /// as `s.m` or `s[k].m`, written `s.m` (section 6.3).
    static func references(_ e: DocumentExpression?, elements: [String: Set<String>]) -> (names: Set<String>, lets: Set<String>) {
        var names = Set<String>()
        var lets = Set<String>()
        e?.root.walk { node in
            if case let .name(n) = node.kind { names.insert(n) }
            if let (s, m) = node.memberOfName, elements[s]?.contains(m) == true { lets.insert(s + "." + m) }
        }
        return (names, lets)
    }

    /// The values of elements' `let` that follow a changing value, written `element.name`: those
    /// that name `steady` (the changing values and the document's `let` names that name one), a
    /// name of their own `let` that follows, or the value of another element's `let` that follows.
    static func followingElementLets(root: JSONObject, expression: (String) -> DocumentExpression?, steady: Set<String>) -> Set<String> {
        guard !steady.isEmpty else { return [] }
        var keys: [String: Set<String>] = [:]
        for (name, el) in root["elements"]?.object?.entries ?? [] { keys[name] = Set(el["let"]?.object?.keys ?? []) }
        var uses: [String: (names: Set<String>, lets: Set<String>)] = [:]
        for (name, own) in keys {
            for key in own { uses[name + "." + key] = references(expression(DocumentPath.join("/elements", name, "let", key)), elements: keys) }
        }
        var out = Set<String>()
        var grew = true
        while grew {
            grew = false
            for (node, use) in uses where !out.contains(node) {
                let element = String(node.split(separator: ".")[0])
                let own = Set(use.names.filter { keys[element]?.contains($0) == true }.map { element + "." + $0 })
                if !use.names.isDisjoint(with: steady) || !own.isDisjoint(with: out) || !use.lets.isDisjoint(with: out) {
                    out.insert(node)
                    grew = true
                }
            }
        }
        return out
    }

    /// The vars values named by the `set` actions with `value` in the steps of the watched part.
    static func changing(in root: JSONObject) -> Set<String> {
        var out = Set<String>()
        func visit(_ actions: JSONValue?) {
            for (_, action) in actions?.object?.entries ?? [] {
                if action["do"] == .string("set"), case let .string(name)? = action["value"] { out.insert(name) }
                visit(action["then"])
            }
        }
        for (_, step) in root["steps"]?.object?.entries ?? [] {
            visit(step["actions"])
            // A drag in do it with me changes the value it names (section 15.2).
            if step["act"]?["input"] == .string("drag"), case let .string(name)? = step["act"]?["value"] { out.insert(name) }
        }
        return out
    }

    /// - Parameter only: the changing values to consider; nil takes every one a `set` changes.
    init(root: JSONObject, expressions: [String: DocumentExpression], only: Set<String>? = nil) {
        let changing = only ?? Self.changing(in: root)
        self.changing = changing
        guard !changing.isEmpty else {
            following = []
            placed = []
            turned = []
            byValue = [:]
            ordering = []
            return
        }
        var elementLets: [String: Set<String>] = [:]
        for (name, el) in root["elements"]?.object?.entries ?? [] { elementLets[name] = Set(el["let"]?.object?.keys ?? []) }
        // Every expression's names, and the values of other elements' `let` it takes, by element and then by its place in the element.
        var names: [String: [String: Set<String>]] = [:]
        for (path, e) in expressions where path.hasPrefix("/elements/") {
            let parts = path.dropFirst("/elements/".count).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let found = Self.references(e, elements: elementLets)
            names[String(parts[0]), default: [:]][String(parts[1])] = found.names.union(found.lets)
        }
        let elements = root["elements"]?.object?.entries ?? []
        // The document's `let` names that name a changing value, directly or through another `let`.
        var shared = changing
        var grewShared = true
        while grewShared {
            grewShared = false
            for key in root["let"]?.object?.keys ?? [] where !shared.contains(key) {
                var found = Set<String>()
                expressions[DocumentPath.join("/let", key)]?.root.walk { if case let .name(n) = $0.kind { found.insert(n) } }
                if !found.isDisjoint(with: shared) {
                    shared.insert(key)
                    grewShared = true
                }
            }
        }
        let followingLets = Self.followingElementLets(root: root, expression: { expressions[$0] }, steady: shared)
        // Per element, the names that follow: the changing values and the document's and its own `let` names that name one,
        // and the values of other elements' `let` that follow.
        var tainted: [String: Set<String>] = [:]
        for (name, el) in elements {
            var t = shared.union(followingLets)
            var grew = true
            while grew {
                grew = false
                for key in el["let"]?.object?.keys ?? [] where !t.contains(key) {
                    if !(names[name]?["let/" + key] ?? []).isDisjoint(with: t) {
                        t.insert(key)
                        grew = true
                    }
                }
            }
            tainted[name] = t
        }
        func follows(_ name: String, keys: (String) -> Bool) -> Bool {
            let t = tainted[name] ?? shared
            return (names[name] ?? [:]).contains { keys($0.key) && !$0.value.isDisjoint(with: t) }
        }
        var following = Set<String>()
        for (name, el) in elements {
            if follows(name, keys: { !Self.steady.contains(String($0.split(separator: "/").first ?? "")) }) { following.insert(name) }
            if el["kind"] == .string("text"), Self.entriesName(of: el.object ?? JSONObject(), in: root, tainted[name] ?? shared) { following.insert(name) }
        }
        // Groups, arrows and outlines that hold or select one that follows.
        var grew = true
        while grew {
            grew = false
            for (name, el) in elements where !following.contains(name) {
                let selects: [String]
                switch el["kind"]?.string {
                case "group": selects = ["members"]
                case "arrow": selects = ["from", "to"]
                case "outline": selects = ["around"]
                default: continue
                }
                let hit = (names[name] ?? [:]).contains { entry in
                    selects.contains(String(entry.key.split(separator: "/").first ?? "")) && !entry.value.isDisjoint(with: following)
                }
                if hit {
                    following.insert(name)
                    grew = true
                }
            }
        }
        self.following = following
        ordering = Set(elements.map(\.key).filter { follows($0, keys: { $0 == "z" }) })
        var placed = Set<String>()
        var turned = Set<String>()
        for (name, el) in elements where following.contains(name) {
            func key(_ k: String) -> Bool { follows(name, keys: { $0 == k || $0.hasPrefix(k + "/") }) }
            func selects(_ k: String) -> Bool {
                (names[name] ?? [:]).contains { $0.key.hasPrefix(k) && !$0.value.isDisjoint(with: following) }
            }
            func origin(_ k: String) -> Bool { key(k + "/0") || key(k + "/1") }
            let moves: Bool
            switch el["kind"]?.string {
            case "text": moves = key("at")
            case "line": moves = key("from")
            case "arrow": moves = key("from") || selects("from")
            case "outline": moves = el["around"] != nil ? key("around") || key("pad") || selects("around") : key("rect")
            case "shape":
                if el["points"] != nil { moves = key("points/0") } else { moves = origin(el["rect"] != nil ? "rect" : "ellipse") }
            case "group": moves = false
            default: moves = origin("rect")
            }
            if moves { placed.insert(name) }
            if DocumentChecker.turnableKinds.contains(el["kind"]?.string ?? ""), key("turn") || key("pivot") { turned.insert(name) }
        }
        self.placed = placed
        self.turned = turned
        if only != nil {
            byValue = [:]
        } else if changing.count == 1 {
            byValue = [changing.first!: following]
        } else {
            byValue = Dictionary(uniqueKeysWithValues: changing.map { ($0, FollowAnalysis(root: root, expressions: expressions, only: [$0]).following) })
        }
    }

    /// Whether any entry a text element shows, or one of its runs, has a placeholder that names one
    /// of `names`, in any locale and wording.
    private static func entriesName(of el: JSONObject, in root: JSONObject, _ names: Set<String>) -> Bool {
        var entries: [String] = el["text"]?.string.map { [$0] } ?? []
        for (_, run) in el["runs"]?.object?.entries ?? [] { if let t = run["text"]?.string { entries.append(t) } }
        guard !entries.isEmpty else { return false }
        for (_, locale) in root["wording"]?.object?.entries ?? [] {
            for (_, section) in locale.object?.entries ?? [] {
                for entry in entries {
                    guard let value = section[entry] else { continue }
                    for text in DocumentChecker.entryTexts(value) where PlaceholderText(text).placeholders.contains(where: { names.contains($0.name) }) {
                        return true
                    }
                }
            }
        }
        return false
    }
}
