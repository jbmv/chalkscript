import CoreGraphics
import Foundation

// A document's do it with me (EXP-14, section 15 of the format's reference), played by
// `GuidedPlayer` through `GuidedDocument`, which conforms to `GuidedExplainer` as the explainers
// written in Swift do.
//
// A step the viewer does is resolved, like any step, from the document: what its `act` takes is
// evaluated as the step opens, and the step's timeline is made of what the viewer's marks play,
// one part after another (`ResolvedAct.segments`): its opening (the step's marks and `begin`, and
// the camera's move to `doShot`), then what each right mark plays, then what `done` plays. The
// document is resolved again after each right mark, with the instances the marks took, so that
// later steps select and draw what the viewer chose.

// MARK: what the viewer has done

/// What the viewer has done in do it with me on one document and problem: for each step they do,
/// by name, the instances their right marks took and whether the step is done.
struct GuidedRecord: Hashable, Sendable {
    var steps: [String: StepRecord] = [:]

    /// The `vars` values that the steps' `bind` set, by name.
    var binds: [String: Double] {
        var out: [String: Double] = [:]
        for s in steps.values { if let b = s.bind { out[b.name] = b.value } }
        return out
    }
}

/// One step the viewer does.
struct StepRecord: Hashable, Sendable {
    struct Bind: Hashable, Sendable {
        var name: String
        var value: Double
    }

    /// The instances each right mark took, in the order the marks were made.
    var marks: [[DocumentInstance]] = []
    var bind: Bind?
    var done = false
    /// On a drag (section 15.9): the value of the handle as the viewer let go of it last, which the step is
    /// resolved from.
    var value: Double?
    /// The step is played as watched from `value`, which is what Show me does on a drag.
    var shown = false

    var taken: [DocumentInstance] { marks.flatMap { $0 } }
}

/// A step's `act` evaluated as the step opens (section 15.2), and, on a step the viewer does, the
/// moments on the step's clock at which each part of what it plays ends.
struct ResolvedAct: Sendable {
    enum Input: String, Sendable { case stroke, tap, drag }

    enum Then: Equatable, Sendable {
        case watch
        /// An action of the step, or an `each` of it.
        case action(String)
        /// The action object at `then`.
        case object
        case nothing
    }

    enum Done: Equatable, Sendable {
        case line(String)
        case actions([String])
        case nothing
    }

    /// What a drag asks of the viewer, evaluated as the step opens (section 15.9).
    struct Dragging: Sendable {
        /// The `vars` value the drag changes.
        var value: String
        var lo: Double
        var hi: Double
        var wrap: Bool
        var snap: Double
        /// The instances the viewer may take hold of.
        var handles: [DocumentInstance]
        /// The `to` of the step's `set` of the value, which is right unless `right` says otherwise.
        var to: Double?
        /// The value as the step opens, before the viewer has moved anything.
        var began: Double
        /// The value the step holds now: where the viewer last let go of the handle, or else `began`.
        var now: Double
        /// Whether `now` is right.
        var right: Bool
        /// The handle's name and its value at `now`, as said to a person using a screen reader;
        /// nil where the entry cannot be filled.
        var label: Line?
        var reads: Line?
        /// Whether the viewer may move the handle while the instruction is said (section 15.9).
        var early = false
    }

    struct Miss: Sendable {
        var key: String
        var line: Line?
        /// The instances a selection key selects; nil for the other kinds.
        var instances: [DocumentInstance]?
    }

    /// The JSON Pointer of the `act`.
    var path: String
    var input: Input
    var instruction: Line
    var targets: [DocumentInstance]
    /// The bounds of the targets and of the instances of the selection keys, in the drawing's units.
    var bounds: [DocumentInstance: CGRect]
    var need: Int
    var many: Bool
    var order: [[DocumentInstance]]
    var bind: String?
    var keep: Bool
    var ink: String
    var tally: String?
    var pad: Double
    var interrupts: Bool
    var begin: String?
    var then: Then
    var done: Done
    var misses: [Miss]
    /// The `tooMany` line for each number of right marks still needed (`left`).
    var tooMany: [Int: Line]
    /// The `slip` line for each number of targets a stroke takes once its slip is left out (`taken`).
    var slip: [Int: Line] = [:]
    /// The camera's lead, which the player plays while it says the instruction.
    var lead: Double = 0
    /// What a drag asks; nil for the other inputs.
    var drag: Dragging?
    /// On a step the viewer does: when its opening ends, then when what each right mark plays ends,
    /// then, once the step is done, when what `done` plays ends.
    var segments: [Double] = []

    /// The kinds of miss that are not selections (section 15.4).
    static let missKinds: Set<String> = ["tap", "stroke", "nothing", "tooMany", "order", "slip"]
    /// The kinds of miss of a drag that are not selections (section 15.9).
    static let dragMissKinds: Set<String> = ["tap", "nothing", "short", "place"]

    /// The time between one part of a step the viewer does and the next, so that what a part says
    /// at its end is never taken for what the next says as it begins.
    static let partGap = 0.0001
}

/// A step the viewer does, resolved: its actions, the lines its `done` says, the ends of its
/// parts on the step's own timeline, and the shot it opens in.
struct DoingStep {
    var actions: [ResolvedAction]
    var lines: [ResolvedLine]
    var segments: [Double]
    var shot: String?
}

extension Resolver {
    /// The step's `act` at `path`, evaluated with what the steps before it have left.
    ///
    /// - Parameter began: for a drag, the value it changes as the step opens.
    func resolveAct(_ o: JSONObject, path ap: String, stepLine: String, sayPath: String, began: Double? = nil) throws(EvalFailure) -> ResolvedAct {
        let input: ResolvedAct.Input =
            switch o["input"]?.string {
            case "tap": .tap
            case "drag": .drag
            default: .stroke
            }
        let instruction: FilledEntry
        if let say = o["say"]?.string { instruction = try fill(say, at: ap + "/say") } else { instruction = try fill(stepLine, at: sayPath) }
        var drag: ResolvedAct.Dragging?
        if input == .drag { drag = try resolveDrag(o, path: ap, began: began) }
        let targets = input == .drag ? [] : try selection(ap + "/targets").instances.map(\.whole)
        // A drag is done once, when it is right.
        var need = input == .drag ? 1 : input == .stroke ? 1 : targets.count
        if input != .drag, doc.expressions[ap + "/need"] != nil {
            let n = try number(ap + "/need", what: "need")
            // A number too large for an Int would trap in the conversion below.
            guard n >= 0, n < 1e9, n == n.rounded() else { throw EvalFailure(path: ap + "/need", message: "need is \(Canonical.number(n)), not a whole number of at least 0") }
            need = Int(n)
        }
        // A step can never take more marks than it has targets.
        if input != .drag { need = min(need, targets.count) }
        var order: [[DocumentInstance]] = []
        for k in 0..<(o["order"]?.array?.count ?? 0) { order.append(try selection(ap + "/order/\(k)").instances.map(\.whole)) }
        var bounds: [DocumentInstance: CGRect] = [:]
        for t in targets { bounds[t] = try self.bounds(t) }
        var misses: [ResolvedAct.Miss] = []
        var tooMany: [Int: Line] = [:]
        var slip: [Int: Line] = [:]
        for (key, v) in o["misses"]?.object?.entries ?? [] {
            let mp = DocumentPath.join(ap, "misses", key)
            guard let name = v.string else { continue }
            var miss = ResolvedAct.Miss(key: key, line: nil, instances: nil)
            if key == "tooMany" && input != .drag {
                for left in 1...max(1, need) {
                    locals.append(["left": .number(Double(left))])
                    defer { locals.removeLast() }
                    tooMany[left] = try fill(name, at: mp).line
                }
            } else if key == "slip" && input != .drag {
                for taken in 1...max(1, need) {
                    locals.append(["taken": .number(Double(taken))])
                    defer { locals.removeLast() }
                    slip[taken] = try fill(name, at: mp).line
                }
            } else {
                miss.line = try fill(name, at: mp).line
            }
            if !(input == .drag ? ResolvedAct.dragMissKinds : ResolvedAct.missKinds).contains(key) {
                let selected = try selection(mp).instances.map(\.whole)
                if input != .drag { for i in selected where bounds[i] == nil { bounds[i] = try self.bounds(i) } }
                miss.instances = selected
            }
            misses.append(miss)
        }
        let then: ResolvedAct.Then =
            switch o["then"] {
            case .string("watch")?: .watch
            case let .string(name)?: .action(name)
            case .object?: .object
            default: .nothing
            }
        // The player's tally is drawn in an operation's colour (`Tally.op`), and it draws no other.
        if let role = o["tally"]?.string, ExplainerOperation(rawValue: role) == nil {
            throw EvalFailure(
                path: ap + "/tally", message: "this player shows a tally in an operation's role only, and '\(role)' is not one", code: .capability)
        }
        var done = ResolvedAct.Done.nothing
        if let line = o["done"]?.string {
            done = .line(line)
        } else if let list = o["done"]?.array {
            done = .actions(list.compactMap(\.string))
        }
        var act = ResolvedAct(
            path: ap, input: input, instruction: instruction.line, targets: targets, bounds: bounds, need: need, many: o["many"] == .bool(true),
            order: order, bind: o["bind"]?.string, keep: o["keep"] == .bool(true), ink: o["ink"]?.string ?? "pencil", tally: o["tally"]?.string,
            pad: try number(ap + "/pad", default: input == .drag ? DragRule.defaultPad : 8, what: "pad"), interrupts: o["interrupts"] == .bool(true),
            begin: o["begin"]?.string, then: then, done: done, misses: misses, tooMany: tooMany)
        act.drag = drag
        act.slip = slip
        return act
    }

    /// What a drag asks (section 15.9), evaluated with the value as the viewer last left it.
    func resolveDrag(_ o: JSONObject, path ap: String, began: Double?) throws(EvalFailure) -> ResolvedAct.Dragging {
        guard let name = o["value"]?.string else { throw EvalFailure(path: ap + "/value", message: "a drag names no value") }
        let lo = try number(ap + "/range/0", what: "range")
        let hi = try number(ap + "/range/1", what: "range")
        guard hi > lo else { throw EvalFailure(path: ap + "/range", message: "range [\(Canonical.number(lo)), \(Canonical.number(hi))] has no length") }
        let snap = try number(ap + "/snap", default: 1, what: "snap")
        guard snap > 0 else { throw EvalFailure(path: ap + "/snap", message: "snap is \(Canonical.number(snap)), not above 0") }
        let wrap = o["wrap"] == .bool(true)
        let handles = try selection(ap + "/handle").instances.map(\.whole)
        // The value right by default: where the step's own `set` of it goes.
        var to: Double?
        for (action, path) in stepActions.values where action["do"] == .string("set") && action["value"] == .string(name) {
            to = try number(path + "/to", what: "to")
            break
        }
        let now: Double
        if case let .number(n)? = try? value(of: name) { now = n } else { throw EvalFailure(path: ap + "/value", message: "\(name) is not a number") }
        let right: Bool
        if doc.expressions[ap + "/right"] != nil {
            right = try truth(ap + "/right")
        } else if let to {
            right = DragRule.same(now, to, lo: lo, hi: hi, wrap: wrap)
        } else {
            right = false
        }
        func entry(_ key: String) -> Line? {
            guard let name = o[key]?.string else { return nil }
            return (try? fill(name, at: ap + "/" + key))?.line
        }
        return ResolvedAct.Dragging(
            value: name, lo: lo, hi: hi, wrap: wrap, snap: snap, handles: handles, to: to, began: began ?? now, now: now, right: right,
            label: entry("label"), reads: entry("reads"), early: o["early"] == .bool(true))
    }

    /// The step the viewer does, as far as `record` holds (section 15.3): its opening, what each right
    /// mark plays, and what `done` plays once the step is done, one after another, on the step's own
    /// timeline. `names` are the step's actions in the document's order, already in `stepActions`.
    func resolveDoing(
        _ act: ResolvedAct, record: StepRecord, names: [String], stepPath: String, shot: String?, doShot: String?
    ) throws(EvalFailure) -> DoingStep {
        var out: [ResolvedAction] = []
        var lines: [ResolvedLine] = []
        var segments: [Double] = []
        var shot = shot
        let gap = ResolvedAct.partGap

        // The opening: the step's marks, so the digit it acts on is marked (EXP-5), and its `begin`.
        let opening = names.filter { stepActions[$0]?.action["mark"] == .bool(true) || $0 == act.begin }
        for k in timingOrder(opening) { _ = try resolveTopLevel(k) }
        let opened = opening.compactMap { resolvedActions[$0] }
        out += opened
        var t = opened.map(\.end).max() ?? 0
        if let doShot, doShot != shot {
            if opened.isEmpty {
                // Nothing to play first: the camera's lead goes to the shot the viewer acts in.
                shot = doShot
            } else {
                out.append(ResolvedAction(
                    name: "doShot", path: stepPath + "/doShot", verb: "frame", targets: [], start: t, duration: cameraDuration, stagger: 0,
                    reverse: false, fade: 0, end: t + cameraDuration, ease: cameraEasing, mark: false, waitsForVoice: false, starts: [], text: nil,
                    iterations: [], shot: doShot))
                t += cameraDuration
            }
        }
        segments.append(t)

        // Each right mark (section 15.3); `i` is the number of instances taken before.
        var count = 0
        for taken in record.marks {
            t += gap
            switch act.then {
            case .watch:
                resolvedActions = [:]
                notRunning = []
                for k in timingOrder(names) { _ = try resolveTopLevel(k) }
                let begun = t
                for a in names.compactMap({ resolvedActions[$0] }) {
                    let x = Self.retime(a, pace: 1, lead: begun)
                    out.append(x)
                    t = max(t, x.end)
                }
                count += taken.count
            case let .action(name):
                guard let (o, p) = stepActions[name] else { break }
                if o["do"]?.string == "each" {
                    guard try truth(p + "/when") else {
                        count += taken.count
                        break
                    }
                    for h in taken {
                        // `i` counts the targets taken before; `index` names the one just taken (section 13.13).
                        var l: [String: DocumentValue] = ["i": .number(Double(count)), "index": .number(Double(h.index ?? 0))]
                        let lets = o["let"]?.object ?? JSONObject()
                        for key in letOrder(lets, p) { l[key] = try eval(DocumentPath.join(p, "let", key), locals: l) }
                        var inner: [ResolvedAction] = []
                        var end = t
                        for (key, v) in o["then"]?.object?.entries ?? [] {
                            let ip = DocumentPath.join(p, "then", key)
                            if let a = try resolveAction(key, v.object ?? JSONObject(), ip, iterationStart: t, current: h, locals: l) {
                                inner.append(a)
                                end = max(end, a.end)
                            }
                        }
                        out.append(ResolvedAction(
                            name: name, path: p, verb: "each", targets: [h], start: t, duration: 0, stagger: 0, reverse: false, fade: 0, end: end,
                            ease: nil, mark: false, waitsForVoice: false, starts: [t], text: nil,
                            iterations: [ResolvedIteration(index: count, instance: h, start: t, locals: l, actions: inner)]))
                        t = end
                        count += 1
                    }
                } else {
                    if let a = try resolveAction(name, o, p, iterationStart: nil, current: nil, locals: [:], taken: taken, startsAt: t) {
                        out.append(a)
                        t = max(t, a.end)
                    }
                    count += taken.count
                }
            case .object:
                let o = doc.json.value(at: act.path + "/then")?.object ?? JSONObject()
                let l: [String: DocumentValue] = ["i": .number(Double(count))]
                if let a = try resolveAction("then", o, act.path + "/then", iterationStart: t, current: nil, locals: l, taken: taken) {
                    out.append(a)
                    t = max(t, a.end)
                }
                count += taken.count
            case .nothing:
                count += taken.count
            }
            segments.append(t)
        }

        // Done: a line said once what the last mark began has ended, or actions in their own timing,
        // with start() and end() of every other action of the step taken as the moment it was done.
        if record.done {
            t += gap
            let doneAt = t
            switch act.done {
            case let .line(name):
                let e = try fill(name, at: act.path + "/done")
                lines.append(ResolvedLine(time: doneAt, entry: e, caption: true, spoken: e.spoken != nil, count: false, action: act.path + "/done"))
            case let .actions(list):
                resolvedActions = [:]
                notRunning = []
                for n in names where !list.contains(n) {
                    resolvedActions[n] = ResolvedAction(
                        name: n, path: stepActions[n]?.path ?? "", verb: "", targets: [], start: doneAt, duration: 0, stagger: 0, reverse: false,
                        fade: 0, end: doneAt, ease: nil, mark: false, waitsForVoice: false, starts: [], text: nil, iterations: [])
                }
                for k in timingOrder(list) { _ = try resolveTopLevel(k) }
                for n in list {
                    guard let a = resolvedActions[n] else { continue }
                    out.append(a)
                    t = max(t, a.end)
                }
            case .nothing:
                break
            }
            segments.append(t)
        }
        return DoingStep(actions: out, lines: lines, segments: segments, shot: shot)
    }
}

// MARK: the problems of a kind

extension ExplainerDocument {
    /// The problems of the same kind as `problem` that do it with me and try one are played on
    /// (EXP-3, section 5.5): both are `problem` itself when the document has no `kind` or no other
    /// problem is of its kind.
    public func problemsOfKind(_ problem: [String: DocumentValue]) -> (doWithMe: [String: DocumentValue], tryOne: [String: DocumentValue]) {
        guard let kind = root["kind"]?.object else { return (problem, problem) }
        let order = parameterOrder
        let params = root["params"]?.object ?? JSONObject()
        let same = (kind["same"]?.array ?? []).indices.map { "/kind/same/\($0)" }
        let differ = (kind["differ"]?.array ?? []).indices.map { "/kind/differ/\($0)" }
        let near = (kind["near"]?.object?.entries ?? []).compactMap { e -> (String, Double)? in
            if case let .number(n) = e.value { return (e.key, n) }
            return nil
        }
        let wording = wordings.first ?? ""
        func scope(_ p: [String: DocumentValue]) -> Resolver {
            Resolver(self, problem: p, layout: "stage", area: nil, wording: wording, locale: sourceLocale, playback: DocumentPlayback())
        }
        func values(_ r: Resolver, _ paths: [String]) -> [DocumentValue?] { paths.map { try? r.evalIsolated($0) } }
        func number(_ r: Resolver, _ name: String) -> Double? {
            if case let .number(n)? = try? r.value(of: name) { return n }
            return nil
        }
        let own = scope(problem)
        let ownSame = values(own, same)
        let ownDiffer = values(own, differ)
        let ownNear = near.map { number(own, $0.0) }

        // The search space, in parameter order (section 5.1), each parameter over its `search` range.
        var candidates: [[String: DocumentValue]] = []
        var current: [String: DocumentValue] = [:]
        var tooMany = false
        func range(_ name: String) -> [DocumentValue] {
            guard let p = params[name]?.object else { return [] }
            switch p["type"]?.string {
            case "bool": return [.truth(false), .truth(true)]
            case "choice": return p["values"]?.array?.compactMap { DocumentValue(json: $0) } ?? []
            default:
                let eval = Evaluator(scope: ProblemCheck.BoundsScope(values: current))
                let base = kind["search"]?[name] != nil ? DocumentPath.join("/kind/search", name) : DocumentPath.join("/params", name)
                let (lo, hi) = kind["search"]?[name] != nil ? (base + "/0", base + "/1") : (base + "/min", base + "/max")
                guard let a = expressions[lo].flatMap({ try? eval.evaluate($0) }), let b = expressions[hi].flatMap({ try? eval.evaluate($0) }),
                    case let .number(x) = a, case let .number(y) = b
                else { return [] }
                let from = Int(x.rounded(.up))
                let to = Int(y.rounded(.down))
                return from <= to ? (from...to).map { .number(Double($0)) } : []
            }
        }
        func visit(_ k: Int) {
            guard !tooMany else { return }
            if k == order.count {
                guard check(problem: current).isEmpty else { return }
                let r = scope(current)
                guard values(r, same) == ownSame else { return }
                let theirs = values(r, differ)
                guard zip(theirs, ownDiffer).allSatisfy({ $0 != $1 }) else { return }
                for ((name, distance), mine) in zip(near, ownNear) {
                    guard let mine, let n = number(r, name), abs(n - mine) <= distance else { return }
                }
                candidates.append(current)
                if candidates.count > 100_000 { tooMany = true }
                return
            }
            for v in range(order[k]) {
                current[order[k]] = v
                visit(k + 1)
            }
            current[order[k]] = nil
        }
        visit(0)
        guard !candidates.isEmpty, !tooMany else { return (problem, problem) }

        // The pick (section 5.5): h from the problem's values and the weights, taken cyclically.
        let weights = [31, 17, 13, 11, 7, 5, 3, 2]
        var h = 0
        for (j, name) in order.enumerated() {
            let v: Int
            switch problem[name] {
            case let .truth(b)?: v = b ? 1 : 0
            case let .number(n)?: v = Int(n)
            case let x?:
                let choices = params[name]?["values"]?.array?.compactMap { DocumentValue(json: $0) } ?? []
                v = choices.firstIndex(of: x) ?? 0
            case nil: v = 0
            }
            h += v * weights[j % weights.count]
        }
        func pick(_ k: Int) -> [String: DocumentValue] {
            let n = candidates.count
            return candidates[((h + 97 * k) % n + n) % n]
        }
        let first = pick(1)
        let firstDiffer = values(scope(first), differ)
        for k in 2...39 {
            let c = pick(k)
            if zip(values(scope(c), differ), firstDiffer).allSatisfy({ $0 != $1 }) { return (first, c) }
        }
        return (first, first)
    }
}

// MARK: the guided explainer

/// A document's child version (EXP-8, EXP-14, EXP-15): its watched part, do it with me played from the
/// steps that have `act` (section 15), and What if? played from `whatIf` (section 15.6), for `GuidedPlayer`.
/// Why? is not played, and try one shows the document's `try` (section 15.5).
///
/// Each mark is read against the bounds of the step's targets as the step opens (section 15.3).
/// The document is resolved again for each new record of right marks, so that the instances the
/// viewer took are those later steps select and draw; the resolutions are kept, so a picture is
/// drawn without resolving again.
public struct GuidedDocument: GuidedExplainer {
    public typealias Tinker = Tinkering

    /// Where the child version is: the viewer's record, and the step it is before or in.
    public struct State: Equatable, Sendable {
        var record = GuidedRecord()
        var step = 0
        /// How much of step `step` has been played while the viewer does it: 0 once the camera has
        /// framed it, and n once its first n parts have played (`ResolvedAct.segments`); nil before it.
        var played: Int?
        /// The viewer's strokes kept in the drawing (`keep`).
        var strokes: [Kept] = []
        /// The touch that is on the drawing on a step with a drag, from taking hold to letting go.
        var hold: Hold?
    }

    /// A touch on the drawing on a step with a drag (section 15.9): what it took hold of, and, where that
    /// is the handle, the value it has taken it to.
    struct Hold: Equatable, Sendable {
        enum Took: Equatable, Sendable {
            /// An instance of the handle, at a place of its outline.
            case handle(DocumentInstance, DrawnHandle.Place)
            /// An instance of the selection a `misses` key names, which does not move.
            case selection(String)
            case nothing
        }

        var took: Took
        var origin: CGPoint
        /// The furthest the touch has been from where it began.
        var travelled = 0.0
        /// The value when the touch began, and as the finger has taken it, which goes on past the ends of the
        /// range with `wrap` and is taken into it where it is drawn and let go.
        var from: Double
        var value: Double
        /// Where the handle turns about one fixed point, which a touch near does not turn.
        var pivot: CGPoint?
        /// Where the touch took hold, kept as a place relative to the handle while the finger moves, so that nothing jumps as
        /// the handle is taken (section 15.9, 1).
        var kept: DragRule.Kept?
    }

    /// A stroke of the viewer's kept in the drawing, in the drawing's units, with the step it was
    /// made on and its role.
    struct Kept: Equatable, Sendable {
        var step: Int
        var points: [CGPoint]
        var ink: String
    }

    /// The document resolved for the guided parts, before the viewer has done anything: its
    /// watched part is the one `DocumentExplainer` plays.
    public let explainer: DocumentExplainer
    public let tryOne: (line: Line, scene: Scene)
    let document: ExplainerDocument
    let playback: DocumentPlayback
    let area: CGSize?
    let resolutions: Resolutions
    let tinkering: TinkeringPlays
    /// The input capabilities this player offers (section 2.3).
    public let offered: Set<String>

    /// - Parameters:
    ///   - wording: nil takes the wording the document suggests for paced playback, or else its first.
    ///   - area: the drawing area, in points; nil is the stage.
    ///   - offering: the capabilities of `ExplainerDocument.inputCapabilities` the player offers. Without
    ///     `input.drag`, a step that asks for a drag is played as watched and What if? is left out (`lacks`).
    /// - Throws: `DocumentRefusal` as `DocumentExplainer` does, and when the playback is skippable,
    ///   which plays only the watched part, or the wording lacks entries that do it with me says.
    public init(
        document: ExplainerDocument, problem: [String: DocumentValue], wording: String? = nil, locale: String? = nil,
        playback: DocumentPlayback = DocumentPlayback(), area: CGSize? = nil, offering: Set<String> = ExplainerDocument.inputCapabilities
    ) throws(DocumentRefusal) {
        if playback.control == .skippable {
            throw DocumentRefusal(findings: [.error(.capability, "", "the skippable playback plays only the watched part (section 17)")])
        }
        let w = wording ?? document.suggestedWording(for: playback.control) ?? document.wordings.first ?? ""
        if let coverage = document.coverage.first(where: { $0.locale == document.sourceLocale && $0.wording == w }),
            let missing = coverage.missing[.guided]
        {
            throw DocumentRefusal(findings: [
                .error(.wording, DocumentPath.join("/wording", document.sourceLocale, w), "wording \(w) cannot play do it with me: it has no entry " + missing.joined(separator: ", "))
            ])
        }
        let base = try DocumentExplainer(
            document: document, problem: problem, wording: w, locale: locale, playback: playback, area: area, guided: GuidedRecord())
        self.explainer = base
        self.document = document
        self.playback = playback
        self.area = area
        self.resolutions = Resolutions(base)
        self.tinkering = TinkeringPlays()
        self.offered = offering
        self.tryOne = try Self.tryOne(base)
        try checkRightPath()
    }

    /// Resolves the document with every step the viewer can do done right, each as it opens after
    /// the ones before, so that a document that cannot be played that way is refused here and not
    /// part way through do it with me.
    func checkRightPath() throws(DocumentRefusal) {
        var record = GuidedRecord()
        for (k, step) in explainer.resolved.steps.enumerated() where step.act != nil {
            record.steps[step.name] = StepRecord()
            let opened = try resolution(record)
            guard let act = opened.resolved.steps[k].act else { continue }
            record.steps[step.name] = Self.rightMarks(act)
            _ = try resolution(record)
        }
    }

    /// The document resolved with `record`, kept for later, or the refusal that resolving it gives.
    func resolution(_ record: GuidedRecord) throws(DocumentRefusal) -> DocumentExplainer {
        let e = try DocumentExplainer(
            document: document, problem: explainer.problem, wording: explainer.resolved.wording, locale: explainer.resolved.locale,
            playback: playback, area: area, guided: record)
        resolutions.keep(e, for: record)
        return e
    }

    /// The child version of `document` on `problem` and two other problems of its kind (EXP-3,
    /// section 5.5): `problem` is watched, the first other is done with the viewer, the second
    /// tried alone.
    public static func lesson(
        document: ExplainerDocument, watching problem: [String: DocumentValue], wording: String? = nil, locale: String? = nil,
        playback: DocumentPlayback = DocumentPlayback(), area: CGSize? = nil, offering: Set<String> = ExplainerDocument.inputCapabilities
    ) throws(DocumentRefusal) -> GuidedLesson<GuidedDocument> {
        let others = document.problemsOfKind(problem)
        func make(_ p: [String: DocumentValue]) throws(DocumentRefusal) -> GuidedDocument {
            try GuidedDocument(document: document, problem: p, wording: wording, locale: locale, playback: playback, area: area, offering: offering)
        }
        return GuidedLesson(watch: try make(problem), doWithMe: try make(others.doWithMe), tryOne: try make(others.tryOne))
    }

    public var problem: [String: DocumentValue] { explainer.problem }

    /// The capabilities the document requires that this player reads and does not offer, in the document's order
    /// (section 2.3): what a viewer is told is left out, which is What if? and the drags of do it with me.
    public var lacks: [String] { document.requiredInputs.filter { !offered.contains($0) } }

    /// Whether a step that asks for a drag is one the viewer does: the player offers the input.
    private var offersDrag: Bool { offered.contains("input.drag") }

    /// The document resolved with `record`, made once for each record.
    func played(_ record: GuidedRecord) -> DocumentExplainer { resolutions.explainer(for: record, document: document, playback: playback, area: area) }

    func name(_ step: Int) -> String { explainer.resolved.steps[step].name }

    // MARK: GuidedExplainer

    public var guidedSteps: [GuidedStep] {
        // A step marked `counts` holds for its line by itself (section 17), so the player need not.
        explainer.resolved.steps.map {
            GuidedStep(
                $0.name, doable: $0.act != nil && ($0.act?.input != .drag || offersDrag), input: $0.act?.input == .drag ? .drag : .marks,
                early: $0.act?.drag?.early ?? false)
        }
    }

    public var start: State { State() }

    public func intro(_ part: GuidedPart) -> Line {
        part == .doWithMe ? explainer.resolved.guidedIntro?.line ?? explainer.intro : explainer.intro
    }

    public func picture(_ state: State, marking step: Int?) -> Scene {
        let e = played(state.record)
        let k = state.step
        let scene: Scene
        if let n = state.played, k < e.resolved.steps.count {
            // A handle the viewer's finger has hold of is drawn at the value the finger has taken it to.
            if let hold = state.hold, case .handle = hold.took, let drag = e.resolved.steps[k].act?.drag {
                let at = DragRule.reduce(hold.value, lo: drag.lo, hi: drag.hi, wrap: drag.wrap)
                scene = e.scene(step: k, at: time(e, k, n), setting: [drag.value: at])
            } else {
                scene = e.scene(step: k, at: time(e, k, n))
            }
        } else if let step, step == k - 1 {
            scene = e.still(after: step)
        } else {
            scene = before(e, k)
        }
        return kept(scene, state.strokes, e)
    }

    public func watch(_ step: Int, from state: State) -> (state: State, motion: Motion) {
        // Show me on a step the viewer was doing: the step as watched, from the camera's framing.
        let framed = state.step == step && state.played != nil
        var s = settled(state, at: step)
        // A drag is shown from where the viewer left the handle, which is not where the step began
        // (section 15.9); a stroke or a tap is shown from the state before it.
        let left = framed ? s.record.steps[name(step)]?.value : nil
        s.record.steps[name(step)] = nil
        s.strokes.removeAll { $0.step == step }
        s.hold = nil
        var shown = s.record
        if let left { shown.steps[name(step)] = StepRecord(value: left, shown: true) }
        let e = played(shown)
        let from = framed ? e.resolved.steps[step].lead : 0
        let motion = segment(e, step, from: from, to: e.resolved.steps[step].duration, said: .all, strokes: s.strokes)
        s.step = step + 1
        s.played = nil
        return (s, motion)
    }

    public func instruction(_ step: Int, _ state: State) -> Line {
        let e = played(settled(state, at: step).record)
        return e.resolved.steps[step].act?.instruction ?? e.resolved.steps[step].line.line
    }

    public func approach(_ step: Int, _ state: State) -> (state: State, motion: Motion)? {
        if state.step == step && state.played != nil { return nil }
        let s = opened(state, at: step)
        let e = played(s.record)
        guard let act = e.resolved.steps[step].act, act.lead > 0 else { return nil }
        var framed = s
        framed.played = 0
        return (framed, segment(e, step, from: 0, to: act.lead, said: .none, strokes: s.strokes))
    }

    public func begin(_ step: Int, _ state: State) -> Reaction<State> { opening(step, opened(state, at: step)) }

    /// The step's opening, as `begin` plays it, for a step the viewer moved the handle of while the instruction was
    /// said (section 15.9): the record is kept as the viewer left it.
    public func begin(_ step: Int, afterEarly state: State) -> Reaction<State> {
        guard state.step == step, state.played != nil, state.record.steps[name(step)] != nil else { return begin(step, state) }
        return opening(step, state)
    }

    /// `s`, which has step `step` open, begins: what the step plays as it opens, the viewer's marks waiting for it.
    private func opening(_ step: Int, _ opened: State) -> Reaction<State> {
        var s = opened
        var e = played(s.record)
        guard let act0 = e.resolved.steps[step].act else { return .ignored(s) }
        let from = s.played.map { time(e, step, $0) } ?? 0
        let finished = act0.need == 0
        if finished {
            // Nothing to take: the step is done as it opens.
            s.record.steps[name(step)]?.done = true
            e = played(s.record)
        }
        guard let act = e.resolved.steps[step].act else { return .ignored(s) }
        s.played = act.segments.count
        let opening = segment(e, step, from: from, to: act.segments.last ?? from, said: .fromStart, strokes: s.strokes)
        let plays = opening.script.duration > 1e-9 || !opening.script.events.isEmpty
        return Reaction(s, motion: plays ? opening : nil, note: .clear, tally: tally(act, 0), finished: finished)
    }

    public func read(_ mark: Mark, step: Int, _ state: State) -> Reaction<State> {
        let key = name(step)
        guard state.step == step, let n = state.played, var record = state.record.steps[key], !record.done else { return .ignored(state) }
        let e = played(state.record)
        guard let act = e.resolved.steps[step].act, act.input != .drag else { return .ignored(state) }
        switch Self.reading(mark, act, taken: record.taken) {
        case .ignored:
            return .ignored(state)
        case let .miss(line):
            return Reaction(state, note: .miss(line))
        case let .hint(line):
            return Reaction(state, note: .hint(line))
        case let .took(hit, trimmed):
            if record.marks.isEmpty, let bind = act.bind, let first = hit.first {
                record.bind = StepRecord.Bind(name: bind, value: Double(first.index ?? 0))
            }
            record.marks.append(hit)
            record.done = act.then == .watch || record.taken.count >= act.need
            var s = state
            s.record.steps[key] = record
            var kept = false
            if act.keep, case let .stroke(points) = mark {
                s.strokes.append(Kept(step: step, points: trimmed ?? points, ink: act.ink))
                kept = true
            }
            let e1 = played(s.record)
            guard let act1 = e1.resolved.steps[step].act else { return .ignored(state) }
            let from = time(e1, step, n)
            s.played = act1.segments.count
            var motion = segment(e1, step, from: from, to: act1.segments.last ?? from, said: .afterStart, strokes: s.strokes)
            var note = Note.clear
            // A stroke read with its slip left out says, where the document gives the line, how many it took.
            if trimmed != nil, let line = act.slip[hit.count] {
                motion = Self.saying(line, in: motion)
                note = .hint(line)
            }
            return Reaction(
                s, motion: motion, interrupts: act.interrupts, note: note, tally: tally(act1, record.taken.count), keepsStroke: kept,
                finished: record.done)
        }
    }

    public func read(_ drag: Drag, step: Int, _ state: State) -> Reaction<State> { read(drag, step: step, state, early: false) }

    public func read(early drag: Drag, step: Int, _ state: State) -> Reaction<State> { read(drag, step: step, state, early: true) }

    /// A drag, read as the viewer makes it. With `early`, while the instruction is said: only a touch that takes
    /// hold of the handle is followed, and letting go moves the handle and judges nothing (section 15.9).
    private func read(_ drag: Drag, step: Int, _ state: State, early: Bool) -> Reaction<State> {
        let key = name(step)
        guard state.step == step, let n = state.played, let record = state.record.steps[key], !record.done else { return .ignored(state) }
        let e = played(state.record)
        guard let act = e.resolved.steps[step].act, let spec = act.drag else { return .ignored(state) }
        let at = time(e, step, n)
        switch drag {
        case let .began(p):
            var s = state
            let hold = take(p, step: step, act, spec, e, at: at)
            if early {
                guard case .handle = hold.took else { return .ignored(state) }
            }
            s.hold = hold
            // The line said for the last miss is put away once the viewer has hold of the handle again; where the
            // handle is free early, it also cuts short a line that is being said.
            if case .handle = hold.took { return Reaction(s, interrupts: spec.early, note: .clear) }
            return Reaction(s)
        case let .moved(p):
            guard var hold = state.hold else { return .ignored(state) }
            follow(&hold, to: p, step: step, spec, e, at: at)
            var s = state
            s.hold = hold
            return Reaction(s)
        case let .ended(p):
            guard var hold = state.hold else { return .ignored(state) }
            follow(&hold, to: p, step: step, spec, e, at: at)
            var s = state
            s.hold = nil
            if early { return restAtEnd(hold, state: s, step: step, e, spec, at: at) }
            return release(hold, state: s, step: step, e, act, spec, at: at, played: n)
        }
    }

    // MARK: a drag without a touch (section 15.9)

    /// The step's act and drag while the viewer may move its handle, and how much of the step has played.
    private func open(_ step: Int, _ state: State) -> (e: DocumentExplainer, act: ResolvedAct, spec: ResolvedAct.Dragging, played: Int)? {
        guard state.step == step, let n = state.played, let record = state.record.steps[name(step)], !record.done else { return nil }
        let e = played(state.record)
        guard let act = e.resolved.steps[step].act, let spec = act.drag else { return nil }
        return (e, act, spec, n)
    }

    public func handle(_ step: Int, _ state: State) -> GuidedHandle? {
        guard let (_, _, spec, _) = open(step, state), let label = spec.label, let reads = spec.reads else { return nil }
        return GuidedHandle(label: label.spoken ?? label.display, value: reads.spoken ?? reads.display)
    }

    /// The handle goes to the place of rest `places` on from where it is, and stays there unchecked, so
    /// that the places passed on the way to the right one are not misses.
    public func moveHandle(by places: Int, step: Int, _ state: State) -> Reaction<State> {
        guard state.hold == nil, let (_, _, spec, _) = open(step, state) else { return .ignored(state) }
        var s = state
        s.record.steps[name(step)]?.value = DragRule.snapped(
            spec.now + Double(places) * spec.snap, lo: spec.lo, hi: spec.hi, snap: spec.snap, wrap: spec.wrap)
        return Reaction(s, note: .clear)
    }

    public func checkHandle(_ step: Int, _ state: State) -> Reaction<State> {
        guard state.hold == nil, let (e, _, spec, n) = open(step, state) else { return .ignored(state) }
        let stay = glide(e, step, at: time(e, step, n), spec.value, from: spec.now, to: spec.now)
        return judge(spec.now, after: stay, state: state, step: step, e, spec, played: n)
    }

    // MARK: a drag while the instruction is said (section 15.9)

    /// Step `step` opened for a drag while its instruction is said: the camera has framed it, the viewer has done nothing
    /// yet, and what the step plays as it opens is not played.
    public func openEarly(_ step: Int, _ state: State) -> State {
        var s = opened(state, at: step)
        if s.played == nil { s.played = 0 }
        return s
    }

    /// Whether the handle is not where the step began.
    public func movedEarly(_ step: Int, _ state: State) -> Bool {
        guard let (_, _, spec, _) = open(step, state) else { return false }
        return !DragRule.same(spec.now, spec.began, lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
    }

    /// The viewer lets go of the handle while the instruction is said: the value is snapped and the handle glides there,
    /// and nothing is checked, so that no line is said. A touch that did not move is ignored.
    func restAtEnd(
        _ hold: Hold, state s: State, step: Int, _ e: DocumentExplainer, _ spec: ResolvedAct.Dragging, at: Double
    ) -> Reaction<State> {
        guard case .handle = hold.took else { return Reaction(s) }
        let raw = DragRule.reduce(hold.value, lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
        let value = DragRule.snapped(hold.value, lo: spec.lo, hi: spec.hi, snap: spec.snap, wrap: spec.wrap)
        if DragRule.isTap(travelled: hold.travelled, value: value, from: hold.from, lo: spec.lo, hi: spec.hi, snap: spec.snap, wrap: spec.wrap) {
            return Reaction(s)
        }
        let glide = glide(e, step, at: at, spec.value, from: raw, to: value)
        guard !DragRule.same(value, hold.from, lo: spec.lo, hi: spec.hi, wrap: spec.wrap) else { return Reaction(s, motion: glide) }
        var r = s
        r.record.steps[name(step)]?.value = value
        return Reaction(r, motion: glide)
    }

    // MARK: a drag (section 15.9)

    /// What a touch at `p` takes hold of: the instance of the handle nearest it within `pad` of what is
    /// drawn, or else an instance of a selection a `misses` key names, and the handle wins where both are
    /// within `pad`.
    func take(_ p: CGPoint, step: Int, _ act: ResolvedAct, _ spec: ResolvedAct.Dragging, _ e: DocumentExplainer, at: Double) -> Hold {
        take(p, step: step, pad: act.pad, misses: act.misses, spec, e, at: at)
    }

    /// `take` for a drag that is not an act's: What if?'s has `pad` and no `misses`.
    func take(
        _ p: CGPoint, step: Int, pad: Double, misses: [ResolvedAct.Miss], _ spec: ResolvedAct.Dragging, _ e: DocumentExplainer, at: Double
    ) -> Hold {
        func nearest(_ instances: [DocumentInstance]) -> (instance: DocumentInstance, distance: Double, place: DrawnHandle.Place, probe: HandleProbe)? {
            var best: (DocumentInstance, Double, DrawnHandle.Place, HandleProbe)?
            for i in instances {
                guard let probe = e.probe(i, step: step, at: at, value: spec.value), let shape = probe.shape(at: spec.now),
                    let hit = shape.nearest(to: p)
                else { continue }
                if hit.distance < (best?.1 ?? .infinity) { best = (i, hit.distance, hit.place, probe) }
            }
            return best
        }
        var hold = Hold(took: .nothing, origin: p, from: spec.now, value: spec.now)
        if let handle = nearest(spec.handles), handle.distance <= pad {
            hold.took = .handle(handle.instance, handle.place)
            hold.pivot = DragRule.turnedAbout(handle.place, lo: spec.lo, hi: spec.hi, wrap: spec.wrap, at: spec.now) { handle.probe.shape(at: $0) }
            if let grabbed = handle.probe.shape(at: spec.now)?.point(at: handle.place) {
                hold.kept = DragRule.Kept(touch: p, grabbed: grabbed, pivot: hold.pivot)
            }
            return hold
        }
        var closest: (key: String, distance: Double)?
        for miss in misses {
            guard let instances = miss.instances, let hit = nearest(instances), hit.distance <= pad else { continue }
            if hit.distance < (closest?.distance ?? .infinity) { closest = (miss.key, hit.distance) }
        }
        if let closest { hold.took = .selection(closest.key) }
        return hold
    }

    /// The touch moves to `p`: the value becomes the one nearest where it is at which the grabbed point is
    /// nearest the finger, unless the finger is near the point the handle turns about.
    func follow(_ hold: inout Hold, to p: CGPoint, step: Int, _ spec: ResolvedAct.Dragging, _ e: DocumentExplainer, at: Double) {
        hold.travelled = max(hold.travelled, hypot(p.x - hold.origin.x, p.y - hold.origin.y))
        guard case let .handle(instance, place) = hold.took else { return }
        if let pivot = hold.pivot, hypot(p.x - pivot.x, p.y - pivot.y) < DragRule.deadRadius { return }
        guard let probe = e.probe(instance, step: step, at: at, value: spec.value) else { return }
        hold.value = DragRule.follow(from: hold.value, to: p, holding: hold.kept, lo: spec.lo, hi: spec.hi, wrap: spec.wrap) {
            probe.shape(at: $0)?.point(at: place)
        }
    }

    /// The viewer lets go (section 15.9): the value is snapped and the handle glides there, then `right` is
    /// checked once. A right value ends the step; any other is a miss, said kindly, or a hint where the
    /// handle is let go well short of it, and the handle stays where it was let go.
    func release(
        _ hold: Hold, state s: State, step: Int, _ e: DocumentExplainer, _ act: ResolvedAct, _ spec: ResolvedAct.Dragging, at: Double, played n: Int
    ) -> Reaction<State> {
        func line(_ key: String) -> Line { act.misses.first { $0.key == key }?.line ?? act.instruction }
        switch hold.took {
        case let .selection(key): return Reaction(s, note: .miss(line(key)))
        case .nothing: return hold.travelled > DragRule.tapExtent ? Reaction(s, note: .miss(line("nothing"))) : .ignored(s)
        case .handle: break
        }
        let raw = DragRule.reduce(hold.value, lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
        let value = DragRule.snapped(hold.value, lo: spec.lo, hi: spec.hi, snap: spec.snap, wrap: spec.wrap)
        // A touch that is let go where it began, having moved under 14 units, is a tap; one let go at another place of
        // rest moved the handle, however short its travel.
        if DragRule.isTap(travelled: hold.travelled, value: value, from: hold.from, lo: spec.lo, hi: spec.hi, snap: spec.snap, wrap: spec.wrap) {
            return Reaction(s, note: .miss(line("tap")))
        }
        // The handle goes to the place it is let go at, where it was before if that is where it was taken.
        let glide = glide(e, step, at: at, spec.value, from: raw, to: value)
        if DragRule.same(value, hold.from, lo: spec.lo, hi: spec.hi, wrap: spec.wrap) { return Reaction(s, motion: glide) }
        return judge(value, after: glide, state: s, step: step, e, spec, played: n)
    }

    /// The handle is left at `value`, a place of rest, once `glide` has taken it there: `right` is checked,
    /// and the step ends, or a hint or a miss is said.
    func judge(
        _ value: Double, after glide: Motion, state s: State, step: Int, _ e: DocumentExplainer, _ spec: ResolvedAct.Dragging, played n: Int
    ) -> Reaction<State> {
        let key = name(step)
        var r = s
        r.record.steps[key]?.value = value
        let e1 = played(r.record)
        guard let act1 = e1.resolved.steps[step].act, let spec1 = act1.drag else { return .ignored(s) }
        if spec1.right {
            var done = r.record.steps[key] ?? StepRecord()
            done.value = value
            if let handle = spec.handles.first { done.marks.append([handle]) }
            done.done = true
            r.record.steps[key] = done
            let e2 = played(r.record)
            guard let act2 = e2.resolved.steps[step].act else { return .ignored(s) }
            r.played = act2.segments.count
            let from = time(e2, step, n)
            let rest = segment(e2, step, from: from, to: act2.segments.last ?? from, said: .afterStart, strokes: r.strokes)
            return Reaction(r, motion: Self.joined(glide, rest), note: .clear, finished: true)
        }
        // Let go well short of the right value, in the direction of increasing value, is a hint and no miss:
        // a lift part way round is not an answer. The place next to the right one is named, as any other is.
        if let short = act1.misses.first(where: { $0.key == "short" })?.line, let to = spec.to {
            let went = DragRule.ahead(value, of: spec.began, lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
            let goes = DragRule.ahead(to, of: spec.began, lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
            if went > 0, went + 2 * spec.snap <= goes + 1e-9 {
                return Reaction(r, motion: Self.saying(short, in: glide), note: .hint(short))
            }
        }
        // Every other value is a miss, said with the values as the viewer let go (the new resolution has them).
        return Reaction(r, motion: glide, note: .miss(act1.misses.first { $0.key == "place" }?.line ?? act1.instruction))
    }

    /// The handle gliding from `from` to `to` over a moment, in the picture the step shows as the viewer acts.
    func glide(_ e: DocumentExplainer, _ step: Int, at: Double, _ name: String, from: Double, to: Double) -> Motion {
        let span = 0.15
        let me = self
        return Motion(script: StepScript(duration: span, events: [])) { t in
            let x = from == to ? to : mix(from, to, min(1, max(0, t / span)))
            return me.kept(e.scene(step: step, at: at, setting: [name: x]), [], e)
        }
    }

    /// `motion` saying `line` aloud as it begins; the line is shown by the viewer's note, and not as a caption.
    static func saying(_ line: Line, in motion: Motion) -> Motion {
        Motion(
            script: StepScript(duration: motion.script.duration, events: [StepEvent(0, .say(line, caption: false))] + motion.script.events),
            cameraMoves: motion.cameraMoves, picture: motion.picture)
    }

    /// `first` and then `second`, one clock after another.
    static func joined(_ first: Motion, _ second: Motion) -> Motion {
        let d = first.script.duration
        return Motion(
            script: StepScript(duration: d + second.script.duration, events: first.script.events + second.script.events.map { StepEvent($0.time + d, $0.action) }),
            cameraMoves: first.cameraMoves + second.cameraMoves.map { ($0.lowerBound + d)...($0.upperBound + d) }
        ) { t in t < d ? first.picture(t) : second.picture(t - d) }
    }

    /// What the step says, after its instruction and its opening, when the viewer's marks are
    /// right: the targets taken one at a time, in the order the step asks for.
    public func doneLines(_ step: Int, _ state: State) -> [Line] {
        var s = opened(state, at: step)
        let key = name(step)
        guard let act = played(s.record).resolved.steps[step].act else { return [] }
        s.record.steps[key] = Self.rightMarks(act)
        let e = played(s.record)
        guard let done = e.resolved.steps[step].act, let from = done.segments.first, let to = done.segments.last else { return [] }
        return segment(e, step, from: from, to: to, said: .afterStart, strokes: []).said
    }

    public func laidOut(for area: CGSize) -> GuidedDocument {
        (try? GuidedDocument(
            document: document, problem: explainer.problem, wording: explainer.resolved.wording, locale: explainer.resolved.locale,
            playback: playback, area: area, offering: offered)) ?? self
    }

    // MARK: reading a mark

    enum Reading: Equatable {
        case ignored
        case miss(Line)
        /// Shown and not said, and not counted as a miss (section 15.4).
        case hint(Line)
        /// The instances taken, and for a stroke that slipped into one more (`slip`), the stroke without it.
        case took([DocumentInstance], trimmed: [CGPoint]? = nil)
    }

    /// What `mark` does on a step whose targets in `taken` have been taken (sections 15.3 and 15.4).
    static func reading(_ mark: Mark, _ act: ResolvedAct, taken: [DocumentInstance]) -> Reading {
        func line(_ key: String) -> Line { act.misses.first { $0.key == key }?.line ?? act.instruction }
        // A mark that is not an answer: its line is a hint, and with no line the mark is ignored.
        func hint(_ line: Line?) -> Reading { line.map(Reading.hint) ?? .ignored }
        func own(_ key: String) -> Line? { act.misses.first { $0.key == key }?.line }
        switch (mark, act.input) {
        case (.tap, .stroke): return .miss(line("tap"))
        case (.stroke, .tap): return hint(own("stroke"))
        default: break
        }
        // The instances of `among` the mark takes: for a stroke, the one it runs through furthest
        // first, and with `many` the others it runs through far enough.
        func takes(_ among: [DocumentInstance]) -> [DocumentInstance] {
            let known = among.filter { act.bounds[$0] != nil }
            let rects = known.map { act.bounds[$0]! }
            switch mark {
            case let .tap(p):
                let hit = known.indices.filter { MarkGeometry.inside(p, rects[$0], pad: CGFloat(act.pad)) }
                let nearest = hit.min { hypot(rects[$0].midX - p.x, rects[$0].midY - p.y) < hypot(rects[$1].midX - p.x, rects[$1].midY - p.y) }
                return nearest.map { [known[$0]] } ?? []
            case let .stroke(points):
                let crossed = MarkGeometry.crossed(points, among: rects).map { known[$0] }
                return act.many ? crossed : Array(crossed.prefix(1))
            }
        }
        var hit = takes(act.targets.filter { !taken.contains($0) })
        var trimmed: [CGPoint]?
        if case let .stroke(points) = mark, hit.count == act.need - taken.count + 1, let s = slip(points, hit, act) {
            hit.removeAll { $0 == s.extra }
            trimmed = s.trimmed
        }
        if !hit.isEmpty {
            var have = Set(taken)
            for h in hit {
                if let j = act.order.firstIndex(where: { $0.contains(h) }) {
                    let before = act.order[..<j].joined().filter { act.targets.contains($0) }
                    if !before.allSatisfy(have.contains) { return .miss(line("order")) }
                }
                have.insert(h)
            }
            let left = act.need - taken.count
            if hit.count > left { return hint(act.tooMany[left] ?? own("tooMany")) }
            return .took(hit, trimmed: trimmed)
        }
        if !takes(taken).isEmpty { return .ignored }
        for miss in act.misses {
            guard let instances = miss.instances, !takes(instances).isEmpty else { continue }
            return .miss(miss.line ?? act.instruction)
        }
        return act.input == .tap ? hint(own("nothing")) : .miss(line("nothing"))
    }

    // MARK: a slip of the hand (section 15.3)

    /// How far a stroke may run inside the one target too many, as a share of how far it runs inside the
    /// one of the others it runs through least, for the target to be a slip of the hand. A stroke that
    /// stops inside a piece runs at most about 0.8 as far in it as through a piece it crosses, with the
    /// margin of 4 round each; one that leaves the piece runs 1 as far.
    static let slipShare: CGFloat = 0.75

    /// The target a stroke that takes one more than the step still needs ran into by a slip of the hand,
    /// and the stroke drawn up to where it entered that target's bounds grown by 4 (or from where it left
    /// them): the first or the last target along the stroke, which it runs through least of those two,
    /// and less than `slipShare` as far as through the least of the others. Nil where it is not a slip.
    static func slip(_ points: [CGPoint], _ hit: [DocumentInstance], _ act: ResolvedAct) -> (extra: DocumentInstance, trimmed: [CGPoint])? {
        guard let c = slipCandidate(points, hit, act), c.inside < slipShare * c.least, c.trimmed.count >= 2 else { return nil }
        return (c.extra, c.trimmed)
    }

    /// The end target of `hit` that a stroke runs through least, how far it runs inside it and inside the
    /// least of the others, and the stroke without it, whether or not that is a slip.
    static func slipCandidate(_ points: [CGPoint], _ hit: [DocumentInstance], _ act: ResolvedAct)
        -> (extra: DocumentInstance, inside: CGFloat, least: CGFloat, trimmed: [CGPoint])?
    {
        let rects = hit.compactMap { act.bounds[$0]?.insetBy(dx: -4, dy: -4) }
        guard rects.count == hit.count, hit.count >= 2 else { return nil }
        let inside = rects.map { r in zip(points, points.dropFirst()).reduce(CGFloat(0)) { $0 + MarkGeometry.lengthInside($1.0, $1.1, r) } }
        let along = rects.map { middleAlong(points, $0) }
        let order = hit.indices.sorted { along[$0] < along[$1] }
        guard let first = order.first, let last = order.last else { return nil }
        let e = inside[last] <= inside[first] ? last : first
        guard let least = hit.indices.filter({ $0 != e }).map({ inside[$0] }).min() else { return nil }
        let trimmed = e == last ? cut(points, before: rects[e]) : Array(cut(points.reversed(), before: rects[e]).reversed())
        return (hit[e], inside[e], least, trimmed)
    }

    /// The parameters along the segment from `a` to `b` between which it lies inside `r`.
    static func clip(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> (CGFloat, CGFloat)? {
        var t0: CGFloat = 0
        var t1: CGFloat = 1
        let dx = b.x - a.x, dy = b.y - a.y
        for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
                continue
            }
            let t = q / p
            if p < 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
        }
        return t0 < t1 ? (t0, t1) : nil
    }

    /// How far along the stroke, on average, the part of it inside `r` lies.
    static func middleAlong(_ points: [CGPoint], _ r: CGRect) -> CGFloat {
        var s: CGFloat = 0
        var weighted: CGFloat = 0
        var total: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            if let (t0, t1) = clip(a, b, r) {
                let l = (t1 - t0) * length
                weighted += (s + (t0 + t1) / 2 * length) * l
                total += l
            }
            s += length
        }
        return total > 0 ? weighted / total : s
    }

    /// The stroke up to where it first enters `r`.
    static func cut(_ points: [CGPoint], before r: CGRect) -> [CGPoint] {
        for (i, (a, b)) in zip(points, points.dropFirst()).enumerated() {
            guard let (t0, _) = clip(a, b, r) else { continue }
            return Array(points[...i]) + [CGPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0)]
        }
        return points
    }

    /// The marks of a viewer whose marks are all right, one target each: in the order `order` asks
    /// for, then the rest, up to `need`; one mark when a right mark plays the step as watched.
    static func rightMarks(_ act: ResolvedAct) -> StepRecord {
        if let drag = act.drag {
            // The handle let go at the value that is right.
            var record = StepRecord()
            record.value = drag.to ?? drag.now
            if let handle = drag.handles.first { record.marks = [[handle]] }
            record.done = true
            return record
        }
        var path: [DocumentInstance] = []
        for t in act.order.joined() + act.targets where act.targets.contains(t) && !path.contains(t) { path.append(t) }
        var record = StepRecord()
        for t in path.prefix(act.then == .watch ? min(1, act.need) : act.need) {
            if record.marks.isEmpty, let bind = act.bind { record.bind = StepRecord.Bind(name: bind, value: Double(t.index ?? 0)) }
            record.marks.append([t])
        }
        record.done = true
        return record
    }

    // MARK: the timeline of a step the viewer does

    /// `state` as it is before step `step`: after a step the viewer did, or with the steps the
    /// record holds from `step` on forgotten when it is from later.
    func settled(_ state: State, at step: Int) -> State {
        var s = state
        if s.step == step { return s }
        if s.step > step {
            for k in step..<min(s.step + 1, explainer.resolved.steps.count) { s.record.steps[name(k)] = nil }
            s.strokes.removeAll { $0.step >= step }
        }
        s.step = step
        s.played = nil
        s.hold = nil
        return s
    }

    /// `state` with step `step` opened for the viewer and no marks on it yet.
    func opened(_ state: State, at step: Int) -> State {
        var s = settled(state, at: step)
        s.record.steps[name(step)] = StepRecord()
        s.strokes.removeAll { $0.step == step }
        return s
    }

    /// The moment on step `k`'s clock that `n` parts played (`State.played`) reach.
    func time(_ e: DocumentExplainer, _ k: Int, _ n: Int) -> Double {
        guard let act = e.resolved.steps[k].act else { return e.resolved.steps[k].duration }
        if n <= 0 || act.segments.isEmpty { return act.lead }
        return act.segments[min(n, act.segments.count) - 1]
    }

    /// The picture before step `k`: the state the step before left, less its marks (section 18).
    func before(_ e: DocumentExplainer, _ k: Int) -> Scene {
        let steps = e.resolved.steps
        guard k > 0 else { return e.still(after: -1) }
        guard k < steps.count else { return e.still(after: steps.count - 1) }
        let film = e.film
        return film.scene(film.carried[k], values: film.carriedValues[k], camera: film.endCamera(step: k - 1, shot: steps[k - 1].shot))
    }

    /// Which of a step's lines and waits a part of it plays.
    enum Said {
        /// Every one up to the part's end: a step played whole, the lines before its start at once.
        case all
        /// Those from the part's start: the first part of a step.
        case fromStart
        /// Those after the part's start, which belong to the part before it.
        case afterStart
        case none
    }

    /// Step `k` of `e` from `from` to `to` on its clock, as a motion, with the viewer's kept strokes.
    func segment(_ e: DocumentExplainer, _ k: Int, from: Double, to: Double, said: Said, strokes: [Kept]) -> Motion {
        let a = from
        let b = max(from, to)
        let events = e.script(for: k).events.filter { event in
            guard event.time <= b + 1e-9 else { return false }
            switch said {
            case .all: return true
            case .fromStart: return event.time >= a - 1e-9
            case .afterStart: return event.time > a + 1e-9
            case .none: return false
            }
        }.map { event in
            // What a part says as it begins, a gap after the part before ends, is said at once.
            let t = event.time - a
            return StepEvent(t < 10 * ResolvedAct.partGap ? 0 : t, event.action)
        }
        let moves = e.cameraMoves(step: k).compactMap { r -> ClosedRange<Double>? in
            let lo = max(r.lowerBound, a)
            let hi = min(r.upperBound, b)
            return hi > lo ? (lo - a)...(hi - a) : nil
        }
        let me = self
        return Motion(script: StepScript(duration: b - a, events: events), cameraMoves: moves) { t in
            me.kept(e.scene(step: k, at: a + t), strokes, e)
        }
    }

    /// `scene` with the viewer's kept strokes drawn over it, each in its role (section 15.2).
    func kept(_ scene: Scene, _ strokes: [Kept], _ e: DocumentExplainer) -> Scene {
        guard !strokes.isEmpty else { return scene }
        var s = scene
        for (n, stroke) in strokes.enumerated() {
            let kind: SceneElement.Kind
            if stroke.ink == "pencil" {
                kind = .ink(stroke.points, op: nil)
            } else if let op = ExplainerOperation(rawValue: stroke.ink) {
                kind = .ink(stroke.points, op: op)
            } else {
                kind = .shape(.lines(stroke.points), Paint(stroke: e.film.painter.roles.ink(stroke.ink, fill: false) ?? .pencil))
            }
            s.elements.append(SceneElement("act.ink.\(n)", kind))
        }
        return s
    }

    func tally(_ act: ResolvedAct, _ done: Int) -> Tally? {
        act.tally.flatMap(ExplainerOperation.init(rawValue:)).map { Tally(done, of: act.need, op: $0) }
    }

    // MARK: try one

    /// Try one (section 15.5): the question, a box for the answer and the note, with the line said.
    static func tryOne(_ e: DocumentExplainer) throws(DocumentRefusal) -> (line: Line, scene: Scene) {
        let doc = e.document
        guard let t = doc.root["try"]?.object else { return (Line(key: "", display: "", spoken: nil), Scene(size: e.resolved.size)) }
        let r = Resolver(
            doc, problem: e.problem, layout: e.resolved.layout, area: e.area, wording: e.resolved.wording, locale: e.resolved.locale,
            playback: e.resolved.playback)
        func fill(_ key: String) throws(DocumentRefusal) -> FilledEntry? {
            guard let name = t[key]?.string else { return nil }
            do { return try r.fill(name, at: "/try/" + key) } catch { throw DocumentRefusal(findings: error.findings(values: e.problem)) }
        }
        let say = try fill("say")?.line ?? Line(key: "", display: "", spoken: nil)
        let size = e.resolved.size
        let x = size.width / 2
        let y = size.height * 0.42
        var elements: [SceneElement] = []
        if let q = try fill("question") { elements.append(SceneElement("try.question", .text(q.shown, at: CGPoint(x: x, y: y), style: .problem))) }
        elements.append(SceneElement("try.answer", .target(CGRect(x: x - 60, y: y + 36, width: 120, height: 92))))
        if let note = try fill("note") { elements.append(SceneElement("try.note", .text(note.shown, at: CGPoint(x: x, y: y + 190), style: .note))) }
        return (say, Scene(elements: elements, size: size))
    }
}

/// The resolutions of one guided document, one for each record of the viewer's marks.
final class Resolutions: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [GuidedRecord: DocumentExplainer]
    private let base: DocumentExplainer

    init(_ base: DocumentExplainer) {
        self.base = base
        kept = [GuidedRecord(): base]
    }

    /// The document resolved with `record`. A record the document cannot be resolved with, which a
    /// viewer's marks should never make, gives the resolution before any marks.
    func explainer(for record: GuidedRecord, document: ExplainerDocument, playback: DocumentPlayback, area: CGSize?) -> DocumentExplainer {
        lock.lock()
        defer { lock.unlock() }
        if let e = kept[record] { return e }
        let e =
            (try? DocumentExplainer(
                document: document, problem: base.problem, wording: base.resolved.wording, locale: base.resolved.locale, playback: playback,
                area: area, guided: record)) ?? base
        kept[record] = e
        return e
    }

    func keep(_ e: DocumentExplainer, for record: GuidedRecord) {
        lock.lock()
        defer { lock.unlock() }
        kept[record] = e
    }
}

// MARK: What if? (EXP-15, section 15.6)

/// What if? of one guided document, made once when it is first asked for.
final class TinkeringPlays: @unchecked Sendable {
    private let lock = NSLock()
    private var tried = false
    private var made: WhatIfPlay?

    func play(_ make: () -> WhatIfPlay?) -> WhatIfPlay? {
        lock.lock()
        defer { lock.unlock() }
        if !tried {
            tried = true
            made = make()
        }
        return made
    }
}

/// What the player needs to play a document's What if?: the document with What if?'s opening appended as a step,
/// resolved with the steps the viewer does done right, so that the picture What if? opens on is a still of its film,
/// and the drag the part reads from the drawing as section 15.9 does.
struct WhatIfPlay: Sendable {
    let document: ExplainerDocument
    let problem: [String: DocumentValue]
    let playback: DocumentPlayback
    let e: DocumentExplainer
    /// The opening's step, and when it ends on its own clock.
    let step: Int
    let end: Double
    let record: GuidedRecord
    /// The `vars` values as the opening leaves them.
    let standing: [String: Double]
    let bind: String
    let lo: Double
    let hi: Double
    let snap: Double
    let pad: Double
    let wrap: Bool
    let handles: [DocumentInstance]
    let goals: Int

    var start: Double { standing[bind] ?? lo }
    var object: JSONObject { document.root["whatIf"]?.object ?? JSONObject() }

    /// Nil where the document has no What if?, or cannot be read with its opening or played with the steps done right.
    static func make(
        document base: ExplainerDocument, problem: [String: DocumentValue], wording: String, locale: String, playback: DocumentPlayback, area: CGSize?
    ) -> WhatIfPlay? {
        guard let w = base.root["whatIf"]?.object, case let .string(bind)? = w["bind"], !base.findings.hasErrors, let opening = base.openingDocument()
        else { return nil }
        func resolution(_ record: GuidedRecord) -> DocumentExplainer? {
            try? DocumentExplainer(document: opening, problem: problem, wording: wording, locale: locale, playback: playback, area: area, guided: record)
        }
        var record = GuidedRecord()
        guard let first = resolution(record) else { return nil }
        for (k, step) in first.resolved.steps.enumerated() where step.act != nil {
            record.steps[step.name] = StepRecord()
            guard let opened = resolution(record), let act = opened.resolved.steps[k].act else { return nil }
            record.steps[step.name] = GuidedDocument.rightMarks(act)
        }
        guard let e = resolution(record), let k = e.resolved.steps.indices.last else { return nil }
        let standing = e.film.stillValues[k]
        guard standing[bind] != nil else { return nil }
        let g = Self.resolver(opening, problem, e, playback, record, standing)
        func number(_ key: String, default d: Double? = nil) -> Double? { try? g.number("/whatIf/" + key, default: d, what: key) }
        guard let lo = number("range/0"), let hi = number("range/1"), hi > lo, let snap = number("snap", default: 1), snap > 0,
            let pad = number("pad", default: ExplainerDocument.dragDefaultPad), let handles = try? g.selection("/whatIf/handle").instances.map(\.whole),
            !handles.isEmpty
        else { return nil }
        return WhatIfPlay(
            document: opening, problem: problem, playback: playback, e: e, step: k, end: e.resolved.steps[k].duration, record: record,
            standing: standing, bind: bind, lo: lo, hi: hi, snap: snap, pad: pad, wrap: w["wrap"] == .bool(true), handles: handles,
            goals: w["goals"]?.array?.count ?? 0)
    }

    private static func resolver(
        _ document: ExplainerDocument, _ problem: [String: DocumentValue], _ e: DocumentExplainer, _ playback: DocumentPlayback,
        _ record: GuidedRecord, _ standing: [String: Double]
    ) -> Resolver {
        let g = Resolver(
            document, problem: problem, layout: e.resolved.layout, area: e.area, wording: e.resolved.wording, locale: e.resolved.locale, playback: playback)
        g.guided = record
        for (name, x) in standing { g.varValues[name] = .number(x) }
        return g
    }

    /// The document's values with the bound value at `value`.
    func resolver(at value: Double) -> Resolver {
        let g = Self.resolver(document, problem, e, playback, record, standing)
        g.varValues[bind] = .number(value)
        return g
    }

    /// The drag as a drag act's is read, with the bound value at `now`.
    func dragging(now: Double) -> ResolvedAct.Dragging {
        ResolvedAct.Dragging(
            value: bind, lo: lo, hi: hi, wrap: wrap, snap: snap, handles: handles, to: nil, began: start, now: now, right: false, label: nil, reads: nil,
            early: false)
    }

    func goal(_ j: Int) -> JSONObject { object["goals"]?.array?[j].object ?? JSONObject() }

    /// The entry named at `key` of `object` (or of goal `j`), filled with the bound value at `value` and `was` as the goal opened.
    func line(_ key: String, goal j: Int? = nil, at value: Double, was: Double? = nil) -> Line? {
        let source = j.map { goal($0) } ?? object
        guard let entry = source[key]?.string else { return nil }
        let g = resolver(at: value)
        if let was { g.locals.append(["was": .number(was)]) }
        let path = j.map { "/whatIf/goals/\($0)/" + key } ?? "/whatIf/" + key
        return (try? g.fill(entry, at: path))?.line
    }

    /// The value as the viewer's finger or a catch leaves it, taken into the range and to a place of rest.
    func rested(_ x: Double) -> Double { DragRule.snapped(x, lo: lo, hi: hi, snap: snap, wrap: wrap) }

    /// How long a catch or Show me takes to glide `distance` units of the value: more for a longer way, to a limit.
    func glideTime(_ distance: Double) -> Double { min(1.5, 0.3 + 0.02 * abs(distance) / snap) }

    /// The curve of a `set` of a value in this document's style.
    var travel: Easing {
        let style = DocumentStyle(document)
        return style.easing(style.kindEasing("travel"))
    }
}

extension DragRule {
    /// Whether a touch that took hold of a handle was a tap: it travelled less than `tapExtent` and was let go at the place of
    /// rest it began at (section 15.9). A touch let go at another place of rest moved the handle, however short its travel.
    /// `value` is the place of rest it was let go at, and `from` the value when it began.
    static func isTap(travelled: Double, value: Double, from: Double, lo: Double, hi: Double, snap: Double, wrap: Bool) -> Bool {
        travelled < tapExtent && same(value, snapped(from, lo: lo, hi: hi, snap: snap, wrap: wrap), lo: lo, hi: hi, wrap: wrap)
    }
}

extension GuidedDocument {
    /// Where What if? is: the value as it is drawn, the touch that holds the handle, the value as the open goal began
    /// it, and what the last release left to be judged.
    public struct Tinkering: Equatable, Sendable {
        /// What the viewer let go of at a place of rest, and whether it is judged: not where the touch took hold.
        struct Release: Equatable, Sendable {
            var value: Double
            var judges: Bool
        }

        var value: Double
        var hold: Hold?
        /// The bound value as the open goal opened (`was`).
        var was: Double
        var released: Release?
        /// A release made while the goal's line was said has rested at a value other than `was`, and is judged when the line ends.
        var pending = false
    }

    /// What if? as the document gives it, or nil where the player does not offer `input.drag`, or the wording lacks an entry
    /// What if? says (section 14.5).
    var whatIfPlay: WhatIfPlay? {
        guard offersDrag else { return nil }
        let wording = explainer.resolved.wording
        if let coverage = document.coverage.first(where: { $0.locale == document.sourceLocale && $0.wording == wording }),
            coverage.missing[.whatIf] != nil
        {
            return nil
        }
        return tinkering.play {
            WhatIfPlay.make(
                document: document, problem: explainer.problem, wording: explainer.resolved.wording, locale: explainer.resolved.locale,
                playback: playback, area: area)
        }
    }

    public var whatIf: (start: Tinkering, goals: Int)? {
        guard let w = whatIfPlay, w.goals > 0 else { return nil }
        return (Tinkering(value: w.start, was: w.start), w.goals)
    }

    public func goal(_ goal: Int, _ state: Tinkering) -> (line: Line, state: Tinkering) {
        var s = state
        s.was = state.value
        s.hold = nil
        s.released = nil
        s.pending = false
        let line = whatIfPlay?.line("say", goal: goal, at: s.value, was: s.was) ?? Line(key: "", display: "", spoken: nil)
        return (line, s)
    }

    public func picture(whatIf state: Tinkering) -> Scene {
        guard let w = whatIfPlay else { return Scene(size: explainer.resolved.size) }
        var at = state.value
        // A handle the viewer's finger has hold of is drawn where the finger has taken it.
        if let hold = state.hold, case .handle = hold.took { at = DragRule.reduce(hold.value, lo: w.lo, hi: w.hi, wrap: w.wrap) }
        return w.e.scene(step: w.step, at: w.end, setting: [w.bind: at])
    }

    public func opening(whatIf state: Tinkering) -> Motion? {
        guard let w = whatIfPlay else { return nil }
        let e = w.e
        let k = w.step
        var events = e.script(for: k).events
        // The step the opening is made as must have a line, and What if? does not say it.
        if let key = e.resolved.steps[k].lines.first?.entry.line.key,
            let i = events.firstIndex(where: { if case let .say(l, _) = $0.action { l.key == key } else { false } })
        {
            events.remove(at: i)
        }
        if let say = w.line("say", at: state.value) { events.insert(StepEvent(0, .say(say, caption: true)), at: 0) }
        let duration = e.resolved.steps[k].duration
        guard duration > 1e-9 || !events.isEmpty else { return nil }
        return Motion(script: StepScript(duration: duration, events: events)) { t in e.scene(step: k, at: t) }
    }

    public func drag(_ drag: Drag, goal: Int, _ state: Tinkering) -> Tinkering {
        guard let w = whatIfPlay else { return state }
        var s = state
        switch drag {
        case let .began(p):
            s.hold = take(p, step: w.step, pad: w.pad, misses: [], w.dragging(now: s.value), w.e, at: w.end)
            s.released = nil
        case let .moved(p):
            guard var hold = s.hold else { return state }
            follow(&hold, to: p, step: w.step, w.dragging(now: s.value), w.e, at: w.end)
            s.hold = hold
        case let .ended(p):
            guard var hold = s.hold else { return state }
            follow(&hold, to: p, step: w.step, w.dragging(now: s.value), w.e, at: w.end)
            s.hold = nil
            // A tap, or a touch that took nothing, leaves the picture as it was.
            guard case .handle = hold.took else { return s }
            let value = w.rested(hold.value)
            guard !DragRule.isTap(travelled: hold.travelled, value: value, from: hold.from, lo: w.lo, hi: w.hi, snap: w.snap, wrap: w.wrap) else { return s }
            s.value = DragRule.reduce(hold.value, lo: w.lo, hi: w.hi, wrap: w.wrap)
            // A touch let go where it took hold, with no change of value, judges nothing.
            s.released = Tinkering.Release(value: value, judges: !DragRule.same(value, hold.from, lo: w.lo, hi: w.hi, wrap: w.wrap))
        }
        return s
    }

    public func rest(goal: Int, _ state: Tinkering) -> Settle<Tinkering> {
        guard let w = whatIfPlay else { return Settle(state) }
        var s = state
        guard let r = state.released else { return Settle(s, moved: state.pending) }
        let glide = tinkerGlide(w, from: state.value, to: r.value, span: 0.15)
        s.value = r.value
        s.released = nil
        s.pending = !DragRule.same(r.value, s.was, lo: w.lo, hi: w.hi, wrap: w.wrap)
        return Settle(s, motion: glide, moved: s.pending)
    }

    public func settle(goal j: Int, _ state: Tinkering, showMe: Bool) -> Settle<Tinkering> {
        guard let w = whatIfPlay else { return Settle(state) }
        var s = state
        s.hold = nil
        let released = s.released
        let pending = s.pending
        s.released = nil
        s.pending = false

        if showMe {
            let g = w.resolver(at: state.value)
            guard let shown = try? g.number("/whatIf/goals/\(j)/show", locals: ["was": .number(state.was)], what: "show") else { return Settle(s) }
            let to = w.rested(shown)
            s.value = to
            let glide = tinkerGlide(w, from: state.value, to: to, span: w.glideTime(to - state.value), easing: w.travel)
            return Settle(s, motion: glide, met: metLine(w, j, at: to, was: state.was))
        }

        // The place the viewer lets go at: a release is snapped there, and one that rested while the line was said is already there.
        var glide: Motion?
        let value: Double
        if let released {
            value = released.value
            glide = tinkerGlide(w, from: state.value, to: value, span: 0.15)
            guard released.judges else {
                s.value = value
                return Settle(s, motion: glide)
            }
        } else if pending {
            value = state.value
        } else {
            return Settle(s)
        }
        s.value = value
        let g = w.resolver(at: value)
        let locals: [String: DocumentValue] = ["was": .number(state.was)]
        var at = value
        var met = (try? g.truth("/whatIf/goals/\(j)/when", locals: locals)) == true
        // A release near the goal's `show` is taken there (`near`).
        if !met, w.goal(j)["near"] != nil, let near = try? g.number("/whatIf/goals/\(j)/near", locals: locals, what: "near"),
            let shown = try? g.number("/whatIf/goals/\(j)/show", locals: locals, what: "show"), near > 0, abs(w.rested(shown) - value) <= near + 1e-9
        {
            let to = w.rested(shown)
            g.varValues[w.bind] = .number(to)
            if (try? g.truth("/whatIf/goals/\(j)/when", locals: locals)) == true {
                met = true
                at = to
                let catching = tinkerGlide(w, from: value, to: to, span: w.glideTime(to - value))
                if let catching { glide = glide.map { Self.joined($0, catching) } ?? catching }
            }
        }
        s.value = at
        return Settle(s, motion: glide, met: met ? metLine(w, j, at: at, was: state.was) : nil)
    }

    /// The line said when goal `j` is met with the value at `x`: its `done`, and, for the last goal, the part's `done` after it.
    /// An empty line where there is none, which the player does not say.
    private func metLine(_ w: WhatIfPlay, _ j: Int, at x: Double, was: Double) -> Line {
        let lines = [w.line("done", goal: j, at: x, was: was), j == w.goals - 1 ? w.line("done", at: x, was: was) : nil].compactMap { $0 }
        guard var out = lines.first else { return Line(key: "", display: "", spoken: nil) }
        for l in lines.dropFirst() {
            out.display += " " + l.display
            out.spoken = [out.spoken, l.spoken].compactMap { $0 }.joined(separator: " ")
            out.marks = []
        }
        return out
    }

    /// The bound value gliding from `from` to `to` in the picture What if? shows; nil where it does not move.
    private func tinkerGlide(_ w: WhatIfPlay, from: Double, to: Double, span: Double, easing: Easing = .linear) -> Motion? {
        guard from != to else { return nil }
        let e = w.e
        let step = w.step
        let end = w.end
        let name = w.bind
        return Motion(script: StepScript(duration: span, events: [])) { t in
            e.scene(step: step, at: end, setting: [name: mix(from, to, easing(min(1, max(0, t / span))))])
        }
    }

    public func handle(goal: Int, _ state: Tinkering) -> GuidedHandle? {
        guard let w = whatIfPlay, let label = w.line("label", at: state.value), let reads = w.line("reads", at: state.value) else { return nil }
        return GuidedHandle(label: label.spoken ?? label.display, value: reads.spoken ?? reads.display)
    }

    public func moveHandle(by places: Int, goal: Int, _ state: Tinkering) -> Tinkering {
        guard let w = whatIfPlay else { return state }
        var s = state
        s.value = DragRule.snapped(state.value + Double(places) * w.snap, lo: w.lo, hi: w.hi, snap: w.snap, wrap: w.wrap)
        s.hold = nil
        s.released = nil
        return s
    }

    public func checkHandle(goal: Int, _ state: Tinkering) -> Tinkering {
        guard let w = whatIfPlay else { return state }
        var s = state
        s.value = w.rested(state.value)
        s.released = Tinkering.Release(value: s.value, judges: true)
        return s
    }
}
