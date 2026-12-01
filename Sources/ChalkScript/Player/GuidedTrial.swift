import CoreGraphics
import Foundation

// Marks made on one step of a document's do it with me without a view, for the helper's `mark` tool
// (EXP-14, EXP-19; sections 15.3 and 15.4 of the format's reference). It opens the step as the player
// does and reads each mark with the engine `GuidedDocument` plays, so the account is of what a
// viewer's mark would do.

/// A step of a document's do it with me, opened for marks that an author's tool makes.
public struct GuidedTrial: Sendable {
    /// Why a trial cannot be made or a mark cannot be placed; the message is written for an agent.
    public struct Refusal: Error, Sendable, Equatable, CustomStringConvertible {
        public var message: String
        /// The step named is not one this problem has.
        public var noStep = false
        public var description: String { message }
    }

    /// An instance a mark may take, and its bounds in the drawing's units as the step opens.
    public struct Target: Sendable, Equatable {
        public var id: String
        public var box: CGRect
    }

    /// A key of the act's `misses`: a kind of miss, or a selection with the instances it selects.
    public struct Miss: Sendable, Equatable {
        public var key: String
        public var line: Line?
        public var instances: [String]?
    }

    /// How the step meets the viewer, once its instruction has been said.
    public struct Opening: Sendable {
        public var step: String
        public var problem: [String: DocumentValue]
        /// Which steps the viewer does.
        public var learnerSteps: LearnerSteps
        /// The first visit at which backward fading has the viewer do this step.
        public var firstVisit: Int
        /// The steps the viewer does that make marks before this one.
        public var earlier: [String]
        public var input: String
        public var instruction: Line
        /// The lines the step says as it opens.
        public var opens: [Line]
        public var targets: [Target]
        public var need: Int
        public var many: Bool
        public var order: [[String]]
        public var pad: Double
        public var tally: String?
        public var bind: String?
        public var misses: [Miss]
        /// What a drag asks, for a step whose input is `drag`.
        public var drag: DragOpening?
    }

    /// Where a mark is made: at points, or on instances whose bounds the step has.
    public enum Aim: Sendable, Equatable {
        case tap(CGPoint)
        case stroke([CGPoint])
        case tapOn(String)
        /// A line through the middle of each instance in turn, past the first and the last.
        case strokeOn([String])
    }

    /// What one mark did.
    public struct Attempt: Sendable {
        public enum Outcome: Sendable, Equatable {
            /// The instances it took.
            case took([String])
            /// A miss of the kind the act's `misses` names, and the line said for it.
            case missed(kind: String, line: Line)
            /// A mark that is not counted as a miss (`tooMany`, and on a tap act `stroke` and `nothing`), whose
            /// line the act gives: it is shown and not said.
            case hint(kind: String, line: Line)
            /// A mark of such a kind whose line the act does not give: nothing is shown and the instruction is
            /// not repeated.
            case passedOver(kind: String)
            /// A mark on a target already taken, and on no other: nothing happens.
            case ignored
            /// The step was already done.
            case closed
        }

        public var mark: Mark
        public var outcome: Outcome
        /// For a mark that took nothing, what the geometry says: the nearest target and what it lacked.
        public var because: [String]
        /// The lines that play, in order, and how long what plays lasts, in seconds.
        public var said: [Line]
        public var plays: Double
        /// The ids of the elements the picture draws differently afterwards.
        public var changed: [String]
        public var tally: Tally?
        public var takenInAll: Int
        public var finished: Bool
        /// Made while the instruction is said, when a mark is not read.
        public var whileSaying = false
    }

    let document: GuidedDocument
    let index: Int
    var state: GuidedDocument.State
    public private(set) var opening: Opening
    public internal(set) var finished: Bool
    /// Where the finger is while a drag is held, and nil when no touch is down.
    var finger: CGPoint?
    /// The marks are being made while the step's instruction is said, which `endLine` ends (EXP-14).
    public internal(set) var saying = false

    /// Opens step `name` for the viewer on `problem`, with the steps the viewer does before it done
    /// right. `learnerSteps` chooses the steps the viewer does from those that have an `act`, and a
    /// choice that leaves `name` to be watched is refused. With `whileSaying` the step is opened as it is while its
    /// instruction is said: the marks are made then, and `endLine` ends the line.
    public static func open(
        document: ExplainerDocument, problem: [String: DocumentValue], step name: String, learnerSteps: LearnerSteps = .every,
        wording: String? = nil, locale: String? = nil, whileSaying: Bool = false
    ) throws(Refusal) -> GuidedTrial {
        let g: GuidedDocument
        do {
            g = try GuidedDocument(document: document, problem: problem, wording: wording, locale: locale)
        } catch {
            throw Refusal(message: "do it with me cannot be played on this problem: " + error.findings.map(\.description).joined(separator: "; "))
        }
        let steps = g.explainer.resolved.steps
        let names = steps.map(\.name)
        guard let k = names.firstIndex(of: name) else {
            let known = document.sequence.contains(name) ? "This problem does not have the step \(name)" : "The document has no step \(name)"
            throw Refusal(message: "\(known); its steps for this problem are \(names.joined(separator: ", ")).", noStep: true)
        }
        let doable = steps.indices.filter { steps[$0].act != nil }
        guard doable.contains(k) else {
            let acts = doable.map { names[$0] }
            throw Refusal(message: "The step \(name) has no act. " + (acts.isEmpty ? "No step of this problem has one." : "The steps with an act are \(acts.joined(separator: ", ")).")
                + " Give it an act with input tap, stroke or drag to have the viewer mark it.")
        }
        let firstVisit = doable.filter { $0 >= k }.count
        let does = learnerSteps.chosen(from: doable)
        guard does.contains(k) else {
            let done = does.map { names[$0] }
            var at = ""
            if case let .fading(visit) = learnerSteps { at = " at visit \(visit)" }
            throw Refusal(message: "With fading\(at) the viewer does only \(done.joined(separator: ", ")); \(name) is watched until visit \(firstVisit), when the viewer does it and every step with an act after it. Without fading the viewer does every step with an act.")
        }
        // The steps the viewer does before this one are done right, as the right-path check does them.
        var record = GuidedRecord()
        var earlier: [String] = []
        do {
            for j in does where j < k {
                record.steps[names[j]] = StepRecord()
                guard let act = try g.resolution(record).resolved.steps[j].act else { continue }
                record.steps[names[j]] = GuidedDocument.rightMarks(act)
                earlier.append(names[j])
            }
        } catch {
            throw Refusal(message: "do it with me cannot be played on this problem: " + error.findings.map(\.description).joined(separator: "; "))
        }
        let begun = g.begin(k, GuidedDocument.State(record: record, step: k))
        guard let act = g.played(begun.state.record).resolved.steps[k].act else {
            throw Refusal(message: "The step \(name) cannot be opened for the viewer.")
        }
        let opening = Opening(
            step: name, problem: g.problem, learnerSteps: learnerSteps, firstVisit: firstVisit, earlier: earlier,
            input: act.input.rawValue, instruction: act.instruction, opens: begun.motion?.said ?? [],
            targets: act.targets.compactMap { t in act.bounds[t].map { Target(id: t.description, box: $0) } },
            need: act.need, many: act.many, order: act.order.map { $0.map(\.description) }, pad: act.pad, tally: act.tally,
            bind: act.bind,
            misses: act.misses.map {
                // A line filled with a count is shown as it reads with the step's whole `need`.
                let line = $0.line ?? ($0.key == "tooMany" ? act.tooMany[act.need] : $0.key == "slip" ? act.slip[act.need] : nil)
                return Miss(key: $0.key, line: line, instances: $0.instances?.map(\.description))
            })
        var trial = GuidedTrial(document: g, index: k, state: begun.state, opening: opening, finished: begun.finished)
        if act.input == .drag { trial.opening.drag = trial.openingOfDrag(act) }
        if whileSaying {
            trial.saying = true
            // A step that frees its handle early is open for the viewer's drag while the instruction is said, and what it
            // opens with (which `begun` has) is played when the line ends.
            if act.drag?.early == true { trial.state = g.openEarly(k, GuidedDocument.State(record: record, step: k)) }
        }
        return trial
    }

    /// Makes a mark, which the step reads as it reads the viewer's, and says what became of it.
    public mutating func make(_ aim: Aim) throws(Refusal) -> Attempt {
        let g = document
        let key = opening.step
        guard let act = g.played(state.record).resolved.steps[index].act, let record = state.record.steps[key] else {
            throw Refusal(message: "The step \(key) cannot be read for marks.")
        }
        if act.input == .drag {
            throw Refusal(message: "The step \(key) asks for a drag, which a tap or a stroke does not make. Make {\"drag\": ...}, or {\"adjust\": n} and {\"activate\": true} as VoiceOver does. "
                + "To reach the `tap` miss, make a drag that does not move: {\"drag\": [[x, y], [x, y]]} with both points on the handle (a map gives where the handle is).")
        }
        let mark = try place(aim, act)
        if saying {
            return Attempt(
                mark: mark, outcome: .ignored, because: [], said: [], plays: 0, changed: [], tally: nil,
                takenInAll: state.record.steps[key]?.taken.count ?? 0, finished: false, whileSaying: true)
        }
        let tallied = { (s: GuidedDocument.State) in s.record.steps[key]?.taken.count ?? 0 }
        if record.done || finished {
            return Attempt(
                mark: mark, outcome: .closed, because: ["the step is done, so it reads no more marks; open it again for a fresh start"],
                said: [], plays: 0, changed: [], tally: nil, takenInAll: tallied(state), finished: true)
        }
        let before = state
        let reaction = g.read(mark, step: index, state)
        var kind: String?
        switch GuidedDocument.reading(mark, Self.labelled(act), taken: record.taken) {
        case let .miss(line), let .hint(line): kind = String(line.key.dropFirst())
        default: break
        }
        let after = reaction.state.record.steps[key]
        state = reaction.state
        if reaction.finished { finished = true }

        var outcome = Attempt.Outcome.ignored
        var because: [String] = []
        var said = reaction.motion?.said ?? []
        if let now = after, now.marks.count > record.marks.count, let hit = now.marks.last {
            outcome = .took(hit.map(\.description))
            because = Self.slipLines(mark, act, taken: record.taken)
        } else if let kind {
            switch reaction.note {
            case let .miss(line)?:
                outcome = .missed(kind: kind, line: line)
                said = [line]
            case let .hint(line)?: outcome = .hint(kind: kind, line: line)
            default: outcome = .passedOver(kind: kind)
            }
            because = Self.because(mark, act, taken: record.taken, kind: kind)
            if kind == "tooMany" { because += Self.slipLines(mark, act, taken: record.taken) }
        }
        let changed: [String]
        if reaction.motion != nil {
            let was = Dictionary(g.picture(before, marking: nil).elements.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let now = g.picture(state, marking: nil).elements
            let ids = Set(was.keys).union(now.map(\.id))
            let kept = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            changed = ids.filter { was[$0] != kept[$0] }.sorted()
        } else {
            changed = []
        }
        return Attempt(
            mark: mark, outcome: outcome, because: because, said: said, plays: reaction.motion?.script.duration ?? 0, changed: changed,
            tally: reaction.tally, takenInAll: tallied(state), finished: finished)
    }

    // MARK: placing a mark

    /// How far a stroke on instances runs past the first and the last, in drawing units.
    static let overshoot: CGFloat = 6

    func place(_ aim: Aim, _ act: ResolvedAct) throws(Refusal) -> Mark {
        func box(_ name: String) throws(Refusal) -> CGRect {
            let wanted = name.filter { !$0.isWhitespace }
            if let (_, rect) = act.bounds.first(where: { $0.key.description == wanted }) { return rect }
            let known = act.bounds.keys.map(\.description).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            throw Refusal(
                message: "\(name) is not a target of \(opening.step) or an instance one of its misses selects, so the mark does not know where it is. "
                    + "Give a point instead (show with bounds gives the box of any instance). The instances it knows are \(known.prefix(30).joined(separator: ", "))"
                    + (known.count > 30 ? ", and \(known.count - 30) more." : "."))
        }
        switch aim {
        case let .tap(p): return .tap(p)
        case let .stroke(points):
            guard points.count >= 2 else { throw Refusal(message: "A stroke needs a path of at least two points.") }
            return .stroke(points)
        case let .tapOn(name):
            let r = try box(name)
            return .tap(CGPoint(x: r.midX, y: r.midY))
        case let .strokeOn(names):
            guard !names.isEmpty else { throw Refusal(message: "A stroke on instances names at least one.") }
            let rects = try names.map { (n: String) throws(Refusal) -> CGRect in try box(n) }
            let middles = rects.map { CGPoint(x: $0.midX, y: $0.midY) }
            // A lone instance is crossed along its longer side; several, through their middles.
            if middles.count == 1 {
                let r = rects[0]
                if r.height >= r.width {
                    return .stroke([CGPoint(x: r.midX, y: r.minY - Self.overshoot), CGPoint(x: r.midX, y: r.maxY + Self.overshoot)])
                }
                return .stroke([CGPoint(x: r.minX - Self.overshoot, y: r.midY), CGPoint(x: r.maxX + Self.overshoot, y: r.midY)])
            }
            var path = middles
            /// The point past `end`, away from `other`, far enough to leave the instance whose box is `r`.
            func past(_ end: CGPoint, from other: CGPoint, _ r: CGRect) -> CGPoint {
                let d = hypot(end.x - other.x, end.y - other.y)
                guard d > 0 else { return end }
                let u = CGPoint(x: (end.x - other.x) / d, y: (end.y - other.y) / d)
                let reach = abs(u.x) * r.width / 2 + abs(u.y) * r.height / 2 + Self.overshoot
                return CGPoint(x: end.x + u.x * reach, y: end.y + u.y * reach)
            }
            path[0] = past(middles[0], from: middles[1], rects[0])
            path[path.count - 1] = past(middles[middles.count - 1], from: middles[middles.count - 2], rects[rects.count - 1])
            path.insert(middles[0], at: 1)
            path.insert(middles[middles.count - 1], at: path.count - 1)
            return .stroke(path)
        }
    }

    // MARK: what a miss was

    /// The act with every line a miss can say replaced by one that names its kind, so that the engine
    /// that reads a mark says which kind of miss it made, and not only what line the document gives it.
    static func labelled(_ act: ResolvedAct) -> ResolvedAct {
        func named(_ key: String) -> Line { Line(key: "~" + key, display: key, spoken: nil) }
        var a = act
        a.instruction = named("instruction")
        a.tooMany = [:]
        a.slip = [:]
        a.misses = act.misses.map {
            var m = $0
            m.line = named($0.key)
            return m
        }
        for kind in ResolvedAct.missKinds where !a.misses.contains(where: { $0.key == kind }) {
            a.misses.append(ResolvedAct.Miss(key: kind, line: named(kind), instances: nil))
        }
        return a
    }

    /// What the mark's geometry says of a miss, in the units of the drawing.
    static func because(_ mark: Mark, _ act: ResolvedAct, taken: [DocumentInstance], kind: String) -> [String] {
        func n(_ x: CGFloat) -> String { Canonical.number((Double(x) * 10).rounded() / 10) }
        func box(_ r: CGRect) -> String { "[\(n(r.minX)) \(n(r.minY)) \(n(r.width)) \(n(r.height))]" }
        let open = act.targets.filter { !taken.contains($0) && act.bounds[$0] != nil }
        switch kind {
        case "tap": return ["this step asks for a stroke, and a mark that moves under \(Canonical.number(Double(MarkGeometry.tapExtent))) units is a tap"]
        case "stroke": return ["this step asks for a tap, and a mark that moves \(Canonical.number(Double(MarkGeometry.tapExtent))) units or more is a stroke"]
        case "order":
            let hit = open.filter { reaches(mark, act.bounds[$0]!, pad: act.pad) }
            let have = Set(taken)
            for h in hit {
                guard let j = act.order.firstIndex(where: { $0.contains(h) }) else { continue }
                let first = act.order[..<j].joined().filter { act.targets.contains($0) && !have.contains($0) && !hit.contains($0) }
                if !first.isEmpty { return ["the mark is on \(h), which `order` puts after \(first.map(\.description).prefix(4).joined(separator: ", "))"] }
            }
            return ["the mark is out of the order `order` asks for"]
        case "tooMany":
            let hit = open.filter { reaches(mark, act.bounds[$0]!, pad: act.pad) }
            let left = act.need - taken.count
            return ["the mark would take \(hit.count) targets (\(hit.map(\.description).prefix(6).joined(separator: ", "))) and the step needs \(left) more, so it takes none"]
        default: break
        }
        var out: [String] = []
        if !ResolvedAct.missKinds.contains(kind), let miss = act.misses.first(where: { $0.key == kind }) {
            let on = (miss.instances ?? []).filter { act.bounds[$0].map { reaches(mark, $0, pad: act.pad) } ?? false }
            out.append("the mark is on \(on.prefix(4).map(\.description).joined(separator: ", ")), which the miss '\(kind)' selects")
        }
        let tapped: Bool
        if case .tap = mark { tapped = true } else { tapped = false }
        guard !open.isEmpty else { return out + ["no target is left to take"] }
        if tapped {
            let p = mark.at
            let nearest = open.map { t -> (DocumentInstance, CGFloat) in
                let r = act.bounds[t]!
                return (t, hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)))
            }.min { $0.1 < $1.1 }!
            out.append("nearest target \(nearest.0) \(box(act.bounds[nearest.0]!)) is \(n(nearest.1)) units from the tap; outside its pad of \(Canonical.number(act.pad)) by \(n(nearest.1 - CGFloat(act.pad)))")
        } else if case let .stroke(points) = mark {
            let reach = open.map { ($0, MarkGeometry.lengthInside(points, act.bounds[$0]!)) }.max { $0.1 < $1.1 }!
            let t = reach.0
            let r = act.bounds[t]!
            if reach.1 <= 0 {
                let nearest = open.map { ($0, distance(points, to: act.bounds[$0]!)) }.min { $0.1 < $1.1 }!
                out.append("nearest target \(nearest.0) \(box(act.bounds[nearest.0]!)) is \(n(nearest.1)) units from the stroke; it must run inside the target's bounds grown by 4")
            } else {
                let grown = r.insetBy(dx: -4, dy: -4)
                let xs = points.map(\.x), ys = points.map(\.y)
                let across = min(xs.max()!, grown.maxX) - max(xs.min()!, grown.minX)
                let along = min(ys.max()!, grown.maxY) - max(ys.min()!, grown.minY)
                let need = min(r.width, r.height) * 0.6
                if reach.1 < need {
                    out.append("nearest target \(t) \(box(r)): the stroke runs \(n(reach.1)) units inside it, too short; it must run \(n(need)), 0.6 of the shorter side")
                } else {
                    out.append("nearest target \(t) \(box(r)): the stroke runs \(n(reach.1)) units inside it but reaches \(n(across)) across and \(n(along)) along, not far enough; it must reach \(n(r.width / 2)) across or \(n(r.height / 2)) along")
                }
            }
        }
        return out
    }

    /// What the geometry says of a stroke that runs through one target more than the step still needs: whether
    /// that target is a slip of the hand, and the lengths that decide it (section 15.3).
    static func slipLines(_ mark: Mark, _ act: ResolvedAct, taken: [DocumentInstance]) -> [String] {
        guard act.many, case let .stroke(points) = mark else { return [] }
        let open = act.targets.filter { !taken.contains($0) && act.bounds[$0] != nil }
        let all = MarkGeometry.crossed(points, among: open.map { act.bounds[$0]! }).map { open[$0] }
        guard all.count == act.need - taken.count + 1, let c = GuidedDocument.slipCandidate(points, all, act) else { return [] }
        func n(_ x: CGFloat) -> String { Canonical.number((Double(x) * 10).rounded() / 10) }
        let share = Canonical.number(Double(GuidedDocument.slipShare))
        let measured = "the stroke runs \(n(c.inside)) units inside \(c.extra), the target at an end of it that it runs through least, and \(n(c.least)) inside the least of the others (bounds grown by 4)"
        if GuidedDocument.slip(points, all, act) != nil {
            return [measured + "; under \(share) as far, so \(c.extra) is a slip of the hand: it is not taken, and the stroke is kept as drawn up to it"]
        }
        return [measured + "; not under \(share) as far, so it is not a slip of the hand"]
    }

    /// Whether a mark falls on a piece as the engine reads it: a tap within `pad`, or a stroke that crosses it.
    static func reaches(_ mark: Mark, _ rect: CGRect, pad: Double) -> Bool {
        switch mark {
        case let .tap(p): MarkGeometry.inside(p, rect, pad: CGFloat(pad))
        case let .stroke(points): MarkGeometry.crosses(points, rect)
        }
    }

    /// The least distance from the path to the rectangle, from points taken along it.
    static func distance(_ points: [CGPoint], to rect: CGRect) -> CGFloat {
        var least = CGFloat.infinity
        for (a, b) in zip(points, points.dropFirst()) {
            let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) / 2).rounded(.up)))
            for k in 0...steps {
                let t = CGFloat(k) / CGFloat(steps)
                let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                least = min(least, hypot(max(rect.minX - p.x, 0, p.x - rect.maxX), max(rect.minY - p.y, 0, p.y - rect.maxY)))
            }
        }
        return least
    }
}
