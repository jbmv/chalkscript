import CoreGraphics
import Foundation

// Drags made on one step of a document's do it with me without a view, for the helper's `mark` tool
// (EXP-14, EXP-17; section 15.9 of the format's reference). A drag is made through the engine that
// plays one, `GuidedDocument.read(_: Drag, ...)`, so the account is of what a touch would do; the
// same step is also reached as a screen reader reaches it, by adjusting the handle a place of rest at
// a time and then activating it (`moveHandle` and `checkHandle`).

extension GuidedTrial {
    /// What a drag asks, as the step opens.
    public struct DragOpening: Sendable {
        /// The `vars` value the drag changes, and the range it may take.
        public var value: String
        public var lo: Double
        public var hi: Double
        public var wrap: Bool
        public var snap: Double
        /// The instances that may be taken hold of.
        public var handles: [String]
        /// The `to` of the step's `set` of the value, which is right unless the act's `right` says otherwise.
        public var to: Double?
        /// The value as the step opens.
        public var began: Double
        /// Whether the value as the step opens is already right.
        public var rightAtStart: Bool
        public var label: Line?
        public var reads: Line?
        /// The place of rest of the value as the step opens: the first handle's farthest point from its
        /// pivot, which a drag "on" the handle takes hold of.
        public var grab: CGPoint?
        /// How many places of rest there are.
        public var places: Int
        /// Whether the handle may be moved while the instruction is said (`early`).
        public var early: Bool
    }

    /// Where a drag is made: along a path, or from a start to an end.
    public struct DragAim: Sendable, Equatable {
        public enum Start: Sendable, Equatable {
            /// On the handle (the named instance, or the step's first), at its farthest point from its pivot.
            case handle(String?)
            case point(CGPoint)
        }

        public enum End: Sendable, Equatable {
            /// The value, which the drag reaches by the way the handle's own drawing goes there.
            case value(Double)
            case point(CGPoint)
        }

        public enum Route: Sendable, Equatable {
            case path([CGPoint])
            case between(Start, End)
        }

        public var route: Route
        /// For a wrapping range, go round the way of decreasing value.
        public var back: Bool
        /// Do not let go at the end: the touch stays down for the next drag to go on from.
        public var hold: Bool
        /// Let go part way, at this fraction of the path, and take hold again where the handle then is.
        public var lift: Double?

        public init(_ route: Route, back: Bool = false, hold: Bool = false, lift: Double? = nil) {
            self.route = route
            self.back = back
            self.hold = hold
            self.lift = lift
        }
    }

    /// What one drag, adjustment, activation or description did.
    public struct DragAttempt: Sendable {
        /// What took hold, as the touch began.
        public enum Took: Sendable, Equatable {
            /// An instance of the handle, the grabbed point, and how far the touch was from the drawn shape.
            case handle(String, at: CGPoint, away: Double)
            /// An instance of a `misses` selection, which does not move.
            case selection(String)
            /// Nothing; the nearest handle, how far the touch was from its drawn shape and how far outside `pad`.
            case nothing(nearest: String?, away: Double?, outsidePad: Double?)
            /// The touch was down already.
            case continued
        }

        /// What became of the finger leaving the drawing.
        public struct Letting: Sendable {
            public enum Outcome: Sendable, Equatable {
                case right
                /// A hint, which is not a miss.
                case hint(kind: String)
                case miss(kind: String)
                /// Let go where it was taken, so nothing changes.
                case unchanged
                /// A touch that took nothing and hardly moved.
                case ignored
                /// Let go of the handle while the instruction is said, where it rests until the line ends and is judged.
                case unjudged
                /// A touch made while the instruction is said that moved no handle: not read until the line ends.
                case ignoredWhileSaid
            }

            /// The value as the finger left it, taken into the range, and the place of rest it went to.
            public var raw: Double?
            public var snapped: Double?
            public var outcome: Outcome
            public var line: Line?
            public var said: [Line]
            public var plays: Double
            public var changed: [String]
        }

        public struct Touch: Sendable {
            public var took: Took
            /// The finger's moves after it took hold, and the first and last place it was at.
            public var moves: Int
            public var from: CGPoint
            public var to: CGPoint
            /// The value at some of the moves: the finger and the value the handle was taken to.
            public var along: [(at: CGPoint, value: Double)]
            /// The most the grabbed point was from where the finger holds it (the place the finger holds the handle by), in drawing units.
            public var largestGap: Double?
            /// The moves at which the finger was within the dead radius of the pivot, which holds the value.
            public var held: [Int]
            /// The value, as drawn, when the touch ended or paused.
            public var value: Double?
            /// Nil while the finger stays down.
            public var letting: Letting?
        }

        /// One place of rest of a handle: the value, where the grabbed point is then, and what `reads` says.
        public struct Place: Sendable {
            public var value: Double
            public var point: CGPoint
            public var reads: String?
        }

        /// A handle's mapping.
        public struct Map: Sendable {
            public var handle: String
            public var value: String
            public var lo: Double
            public var hi: Double
            public var wrap: Bool
            public var snap: Double
            public var pivot: CGPoint
            public var places: [Place]
            /// How many places of rest there are in all.
            public var of: Int
            /// The value the step holds now, and the right one where it is known.
            public var now: Double
            public var to: Double?
        }

        public enum Kind: Sendable, Equatable {
            case drag
            case release
            case adjust(Int)
            case activate
            case map
        }

        public var kind: Kind
        /// What was made, in a line.
        public var what: String
        public var touches: [Touch] = []
        /// After an adjustment: the handle as a screen reader says it, and the value.
        public var handle: (label: String, reads: String)?
        public var value: Double?
        /// After an activation: what became of the check.
        public var letting: Letting?
        public var map: Map?
        /// The step was done before it.
        public var closed = false
        /// Made while the instruction is said, on a step without `early`: not read.
        public var ignoredWhileSaid = false
        public var finished: Bool
    }

    /// What the end of the instruction did, for marks made while it was said.
    public struct LineEnd: Sendable {
        /// The step's act has `early`.
        public var early: Bool
        /// The handle is not where the step began.
        public var moved: Bool
        /// A touch still holds the handle, which is judged when it is let go.
        public var held: Bool
        /// The resting value as judged: the check that letting go would have made.
        public var letting: DragAttempt.Letting?
        public var value: Double?
        public var finished: Bool
    }

    // MARK: opening

    /// What the drag asks, for the account of how the step opens.
    func openingOfDrag(_ act: ResolvedAct) -> DragOpening? {
        guard let spec = act.drag, let context = context() else { return nil }
        var grab: CGPoint?
        if let first = spec.handles.first, let probe = context.e.probe(first, step: index, at: context.at, value: spec.value),
            let shape = probe.shape(at: spec.now)
        {
            grab = Self.farEnd(shape)?.point
        }
        let span = spec.hi - spec.lo
        let places = Int((span / spec.snap + 1e-9).rounded(.down)) + (spec.wrap ? 0 : 1)
        return DragOpening(
            value: spec.value, lo: spec.lo, hi: spec.hi, wrap: spec.wrap, snap: spec.snap, handles: spec.handles.map(\.description),
            to: spec.to, began: spec.began, rightAtStart: spec.right, label: spec.label, reads: spec.reads, grab: grab, places: max(1, places),
            early: spec.early)
    }

    struct DragContext {
        let e: DocumentExplainer
        let act: ResolvedAct
        let spec: ResolvedAct.Dragging
        /// The moment on the step's clock the drag is read at.
        let at: Double
    }

    func context() -> DragContext? {
        guard state.step == index else { return nil }
        let e = document.played(state.record)
        guard let act = e.resolved.steps[index].act, let spec = act.drag else { return nil }
        return DragContext(e: e, act: act, spec: spec, at: document.time(e, index, state.played ?? act.segments.count))
    }

    /// The point of a drawn handle farthest from where it turns, and the place on its outline.
    static func farEnd(_ shape: DrawnHandle) -> (place: DrawnHandle.Place, point: CGPoint)? {
        var best: (DrawnHandle.Place, CGPoint, Double)?
        for (i, part) in shape.parts.enumerated() {
            let edges = part.edges
            guard edges > 0 else { continue }
            for (j, p) in part.points.enumerated() {
                let place = j < edges ? DrawnHandle.Place(part: i, edge: j, along: 0) : DrawnHandle.Place(part: i, edge: edges - 1, along: 1)
                let d = hypot(p.x - shape.pivot.x, p.y - shape.pivot.y)
                if d > (best?.2 ?? -1) { best = (place, p, d) }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// The instance a drag is made on: the one named, or the step's first handle.
    func handleInstance(_ name: String?, _ spec: ResolvedAct.Dragging) throws(Refusal) -> DocumentInstance {
        guard let name else {
            guard let first = spec.handles.first else { throw Refusal(message: "The step \(opening.step) has no handle to take hold of.") }
            return first
        }
        let wanted = name.filter { !$0.isWhitespace }
        if let found = spec.handles.first(where: { $0.description == wanted }) { return found }
        let known = spec.handles.map(\.description)
        throw Refusal(
            message: "\(name) is not a handle of \(opening.step); its handle is \(known.prefix(12).joined(separator: ", "))"
                + (known.count > 12 ? ", and \(known.count - 12) more" : "") + ".")
    }

    static func number(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10 + 0) }
    static func at(_ p: CGPoint) -> String { "(\(number(Double(p.x))), \(number(Double(p.y))))" }

    /// What the touch that began at `p` took hold of, with `hold` the engine's answer.
    static func took(_ p: CGPoint, _ hold: GuidedDocument.Hold?, _ c: DragContext, step: Int) -> DragAttempt.Took {
        guard let hold else { return .nothing(nearest: nil, away: nil, outsidePad: nil) }
        switch hold.took {
        case let .handle(instance, place):
            let shape = c.e.probe(instance, step: step, at: c.at, value: c.spec.value)?.shape(at: c.spec.now)
            let grabbed = shape?.point(at: place) ?? p
            return .handle(instance.description, at: grabbed, away: shape?.nearest(to: p)?.distance ?? 0)
        case let .selection(key):
            return .selection(key)
        case .nothing:
            var best: (String, Double)?
            for instance in c.spec.handles {
                guard let d = c.e.probe(instance, step: step, at: c.at, value: c.spec.value)?.shape(at: c.spec.now)?.nearest(to: p)?.distance
                else { continue }
                if d < (best?.1 ?? .infinity) { best = (instance.description, d) }
            }
            return .nothing(nearest: best?.0, away: best?.1, outsidePad: best.map { $0.1 - c.act.pad })
        }
    }

    // MARK: making a drag

    /// How far apart the finger's moves are along a path an agent gives, in drawing units, as a finger on a screen reports them.
    static let moveEvery: CGFloat = 6
    /// The most moves a drag makes.
    static let moveLimit = 400

    /// `points` with a point at least every `moveEvery` units, and no more than `moveLimit` in all.
    static func resampled(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        var length: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) { length += hypot(b.x - a.x, b.y - a.y) }
        let every = max(moveEvery, length / CGFloat(moveLimit))
        var out = [points[0]]
        for (a, b) in zip(points, points.dropFirst()) {
            let n = max(1, Int((hypot(b.x - a.x, b.y - a.y) / every).rounded(.up)))
            for k in 1...n {
                let t = CGFloat(k) / CGFloat(n)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    /// The places the finger is at as the value goes from `from` to `x`, in steps small enough that a finger would
    /// move as they say; the first place, at `from`, is not included. The finger holds the grabbed point (`place` of
    /// `probe`'s handle) as `kept` says (section 15.9, 1).
    static func valuePath(
        _ probe: HandleProbe, place: DrawnHandle.Place, kept: DragRule.Kept? = nil, from: Double, to x: Double, _ spec: ResolvedAct.Dragging, back: Bool
    ) -> [CGPoint]? {
        let span = spec.hi - spec.lo
        let delta: Double
        if spec.wrap {
            let up = DragRule.ahead(x, of: from, lo: spec.lo, hi: spec.hi, wrap: true)
            delta = back ? (up == 0 ? 0 : up - span) : up
        } else {
            delta = x - from
        }
        guard delta != 0 else { return [] }
        // Sampled finely enough that no two places are far apart (a hand that turns many times over the range
        // needs more), then thinned to the moves a finger reports.
        func sample(_ n: Int) -> [CGPoint]? {
            var out: [CGPoint] = []
            for k in 1...n {
                let v = DragRule.reduce(from + delta * Double(k) / Double(n), lo: spec.lo, hi: spec.hi, wrap: spec.wrap)
                guard let p = probe.shape(at: v)?.point(at: place) else { return nil }
                out.append(kept?.finger(at: p) ?? p)
            }
            return out
        }
        guard let grabbedAtStart = probe.shape(at: DragRule.reduce(from, lo: spec.lo, hi: spec.hi, wrap: spec.wrap))?.point(at: place) else { return nil }
        let start = kept?.finger(at: grabbedAtStart) ?? grabbedAtStart
        var n = max(4, min(120, Int((abs(delta) / span * 96).rounded(.up))))
        guard var fine = sample(n) else { return nil }
        func widest(_ pts: [CGPoint]) -> CGFloat {
            var w: CGFloat = 0
            var last = start
            for p in pts {
                w = max(w, hypot(p.x - last.x, p.y - last.y))
                last = p
            }
            return w
        }
        while widest(fine) > 3, n < 4096 {
            n *= 2
            guard let finer = sample(n) else { return nil }
            fine = finer
        }
        var length: CGFloat = 0
        var last = start
        for p in fine {
            length += hypot(p.x - last.x, p.y - last.y)
            last = p
        }
        let every = max(moveEvery, length / CGFloat(moveLimit))
        var out: [CGPoint] = []
        last = start
        for (k, p) in fine.enumerated() where hypot(p.x - last.x, p.y - last.y) >= every || k == fine.count - 1 {
            out.append(p)
            last = p
        }
        return out
    }

    /// Makes a drag, which the step reads as it reads a viewer's.
    public mutating func drag(_ aim: DragAim) throws(Refusal) -> DragAttempt {
        let key = opening.step
        guard opening.input == "drag" else {
            throw Refusal(message: "The step \(key) asks for a \(opening.input), not a drag. Make {\"\(opening.input)\": ...}.")
        }
        guard let first = context() else { throw Refusal(message: "The step \(key) cannot be read for a drag.") }
        if finished || state.record.steps[key]?.done == true {
            return DragAttempt(kind: .drag, what: "drag", closed: true, finished: true)
        }
        if let f = aim.lift, !(f > 0 && f < 1) { throw Refusal(message: "lift is a fraction of the path, above 0 and below 1.") }
        if saying && !first.spec.early {
            // The step does not free its handle early, so the drag is not read until the line has ended.
            var ignored = DragAttempt(kind: .drag, what: Self.describe(aim), finished: false)
            ignored.ignoredWhileSaid = true
            return ignored
        }
        let continuing = state.hold != nil
        if aim.lift != nil && aim.hold { throw Refusal(message: "A drag that lifts lets go, so it cannot also hold.") }

        // Where a new touch goes down, and the places the finger then moves through; the last of them is where
        // it lets go.
        var down: CGPoint?
        var through: [CGPoint] = []
        var toValue: Double?
        var what = "drag"
        switch aim.route {
        case let .path(path):
            guard path.count >= 2 else { throw Refusal(message: "A path needs at least two points.") }
            what += " along a path of \(path.count) points from \(Self.at(path[0])) to \(Self.at(path[path.count - 1]))"
            if continuing, let f = finger {
                through = Array(Self.resampled([f] + path).dropFirst())
            } else {
                down = path[0]
                through = Array(Self.resampled(path).dropFirst())
            }
        case let .between(start, end):
            var begin: CGPoint?
            if !continuing {
                switch start {
                case let .point(p):
                    begin = p
                    what += " from \(Self.at(p))"
                case let .handle(name):
                    let instance = try handleInstance(name, first.spec)
                    guard let shape = first.e.probe(instance, step: index, at: first.at, value: first.spec.value)?.shape(at: first.spec.now),
                        let far = Self.farEnd(shape)
                    else {
                        throw Refusal(message: "\(instance) is not drawn at this moment of \(key), so a touch cannot take hold of it.")
                    }
                    begin = far.point
                    what += " on \(instance), where it is farthest from its pivot, at \(Self.at(far.point))"
                }
                down = begin
            }
            switch end {
            case let .point(p):
                what += " to \(Self.at(p))"
                if let from = begin ?? finger { through = Array(Self.resampled([from, p]).dropFirst()) } else { through = [p] }
            case let .value(x):
                guard x >= first.spec.lo, x <= first.spec.hi else {
                    throw Refusal(message: "\(Self.number(x)) is outside the range of \(first.spec.value), \(Self.number(first.spec.lo)) to \(Self.number(first.spec.hi)).")
                }
                toValue = x
                what += " to \(first.spec.value) \(Self.number(x))"
                if first.spec.wrap { what += aim.back ? ", the way of decreasing \(first.spec.value)" : ", the way of increasing \(first.spec.value)" }
            }
        }
        if aim.hold { what += ", without letting go" }
        if let f = aim.lift { what += ", lifted and taken hold of again \(Self.number(f * 100)) per cent of the way" }

        var attempt = DragAttempt(kind: .drag, what: what, finished: false)
        var took: DragAttempt.Took = .continued
        if let p = down { took = touchDown(at: p) }
        // A drag to a value is read from the place of the handle the touch took hold of.
        if let x = toValue {
            if let hold = state.hold, case let .handle(instance, place) = hold.took, let c = context(),
                let probe = c.e.probe(instance, step: index, at: c.at, value: c.spec.value)
            {
                guard let way = Self.valuePath(probe, place: place, kept: hold.kept, from: hold.value, to: x, c.spec, back: aim.back) else {
                    throw Refusal(message: "The handle cannot be drawn at every value from \(Self.number(hold.value)) to \(Self.number(x)).")
                }
                through = way
            } else if state.hold == nil {
                throw Refusal(message: "No touch is down to move.")
            }
        }

        // Lifting: the first touch goes part of the way and lets go, the second takes hold again and goes on.
        var head = through
        var rest: [CGPoint] = []
        if let f = aim.lift, through.count >= 2 {
            let cut = max(1, min(through.count - 1, Int((f * Double(through.count)).rounded())))
            head = Array(through[..<cut])
            rest = Array(through[cut...])
        }
        var grab: (DocumentInstance, DrawnHandle.Place)?
        if let hold = state.hold, case let .handle(instance, place) = hold.took { grab = (instance, place) }
        attempt.touches.append(try follow(head, took: took, down: down, letGo: !aim.hold))
        if aim.lift != nil, !finished, !rest.isEmpty, state.hold == nil {
            // Taken hold of again at the same place of the handle, where it now is.
            var again = attempt.touches[0].to
            if let (instance, place) = grab, let c = context(),
                let at = c.e.probe(instance, step: index, at: c.at, value: c.spec.value)?.shape(at: c.spec.now)?.point(at: place)
            {
                again = at
            }
            let second = touchDown(at: again)
            attempt.touches.append(try follow(rest, took: second, down: again, letGo: true))
        }
        attempt.finished = finished
        return attempt
    }

    /// What a drag is, in a line, before it is made.
    static func describe(_ aim: DragAim) -> String {
        switch aim.route {
        case let .path(path):
            return "drag along a path of \(path.count) points from \(at(path[0])) to \(at(path[path.count - 1]))"
        case let .between(start, end):
            var what = "drag"
            switch start {
            case let .point(p): what += " from \(at(p))"
            case let .handle(name): what += " on \(name ?? "the handle")"
            }
            switch end {
            case let .point(p): what += " to \(at(p))"
            case let .value(x): what += " to value \(number(x))"
            }
            return what
        }
    }

    /// A drag's reading of a touch, which while the instruction is said is the one that moves the handle and judges nothing.
    private func read(_ drag: Drag) -> Reaction<GuidedDocument.State> {
        saying ? document.read(early: drag, step: index, state) : document.read(drag, step: index, state)
    }

    /// A touch goes down at `p`.
    private mutating func touchDown(at p: CGPoint) -> DragAttempt.Took {
        guard let c = context() else { return .nothing(nearest: nil, away: nil, outsidePad: nil) }
        let r = read(.began(p))
        state = r.state
        finger = p
        // A touch that took no handle is not kept while the line is said; what it would have taken is still said.
        let hold = state.hold ?? (saying ? document.take(p, step: index, c.act, c.spec, c.e, at: c.at) : nil)
        return Self.took(p, hold, c, step: index)
    }

    /// The finger moves through `through` and, with `letGo`, lets go at the last of them.
    private mutating func follow(
        _ through: [CGPoint], took: DragAttempt.Took, down: CGPoint?, letGo: Bool
    ) throws(Refusal) -> DragAttempt.Touch {
        guard let c = context() else { throw Refusal(message: "The step \(opening.step) cannot be read for a drag.") }
        let from = down ?? finger ?? .zero
        var along: [(at: CGPoint, value: Double)] = []
        var gap: Double?
        var held: [Int] = []
        var moves = 0
        var grabbed: (probe: HandleProbe, place: DrawnHandle.Place, kept: DragRule.Kept?)?
        if let hold = state.hold, case let .handle(instance, place) = hold.took,
            let probe = c.e.probe(instance, step: index, at: c.at, value: c.spec.value)
        {
            grabbed = (probe, place, hold.kept)
        }
        let moving = letGo ? Array(through.dropLast()) : through
        for p in moving {
            let before = state.hold?.value
            let r = read(.moved(p))
            state = r.state
            finger = p
            moves += 1
            guard let hold = state.hold else { continue }
            let value = DragRule.reduce(hold.value, lo: c.spec.lo, hi: c.spec.hi, wrap: c.spec.wrap)
            if let g = grabbed, let at = g.probe.shape(at: value)?.point(at: g.place) {
                let holds = g.kept?.finger(at: at) ?? at
                gap = max(gap ?? 0, hypot(holds.x - p.x, holds.y - p.y))
            }
            if let pivot = hold.pivot, hypot(p.x - pivot.x, p.y - pivot.y) < DragRule.deadRadius, before == hold.value { held.append(moves) }
            along.append((p, value))
        }
        var touch = DragAttempt.Touch(
            took: took, moves: moves, from: from, to: finger ?? from, along: Self.sampled(along), largestGap: gap, held: held,
            value: state.hold.map { DragRule.reduce($0.value, lo: c.spec.lo, hi: c.spec.hi, wrap: c.spec.wrap) }, letting: nil)
        if letGo {
            let end = through.last ?? finger ?? from
            touch.to = end
            touch.letting = lift(at: end)
        }
        return touch
    }

    /// Eight of the values along the way, at most, evenly spread, with the last.
    static func sampled(_ along: [(at: CGPoint, value: Double)]) -> [(at: CGPoint, value: Double)] {
        guard along.count > 8 else { return along }
        var out = (0..<8).map { along[$0 * (along.count - 1) / 7] }
        out[7] = along[along.count - 1]
        return out
    }

    /// The finger leaves the drawing at `p`.
    private mutating func lift(at p: CGPoint) -> DragAttempt.Letting {
        guard let c = context(), var hold = state.hold else {
            let outcome: DragAttempt.Letting.Outcome = saying ? .ignoredWhileSaid : .ignored
            return DragAttempt.Letting(raw: nil, snapped: nil, outcome: outcome, line: nil, said: [], plays: 0, changed: [])
        }
        document.follow(&hold, to: p, step: index, c.spec, c.e, at: c.at)
        let raw = DragRule.reduce(hold.value, lo: c.spec.lo, hi: c.spec.hi, wrap: c.spec.wrap)
        let snapped = DragRule.snapped(hold.value, lo: c.spec.lo, hi: c.spec.hi, snap: c.spec.snap, wrap: c.spec.wrap)
        let before = state
        let r = read(.ended(p))
        state = r.state
        finger = nil
        if r.finished { finished = true }
        if saying {
            // Let go while the instruction is said: the handle rests where it was snapped to, and nothing is judged.
            let moved = !DragRule.isTap(
                travelled: hold.travelled, value: snapped, from: hold.from, lo: c.spec.lo, hi: c.spec.hi, snap: c.spec.snap, wrap: c.spec.wrap)
            return DragAttempt.Letting(
                raw: raw, snapped: snapped, outcome: moved ? .unjudged : .ignoredWhileSaid, line: nil, said: [],
                plays: r.motion?.script.duration ?? 0, changed: [])
        }
        return letting(r, hold: hold, raw: raw, snapped: snapped, before: before)
    }

    // MARK: the end of the instruction

    /// The instruction has been said: the step opens as it does, and a handle the viewer moved meanwhile, and does not
    /// hold, is checked once where it rests, as letting go of it would have checked it (section 15.9).
    public mutating func endLine() -> LineEnd {
        guard saying else { return LineEnd(early: false, moved: false, held: false, letting: nil, value: nil, finished: finished) }
        saying = false
        guard opening.drag?.early == true else {
            return LineEnd(early: false, moved: false, held: false, letting: nil, value: nil, finished: finished)
        }
        let g = document
        let moved = g.movedEarly(index, state)
        let begun = g.begin(index, afterEarly: state)
        state = begun.state
        if begun.finished { finished = true }
        let held = state.hold != nil
        let value = context()?.spec.now
        var letting: DragAttempt.Letting?
        if moved, !held, let c = context() {
            let before = state
            let r = g.checkHandle(index, state)
            state = r.state
            if r.finished { finished = true }
            letting = self.letting(r, hold: nil, raw: c.spec.now, snapped: c.spec.now, before: before)
        }
        return LineEnd(early: true, moved: moved, held: held, letting: letting, value: value, finished: finished)
    }

    /// What a reaction to letting go, or to checking a handle, was.
    private func letting(
        _ r: Reaction<GuidedDocument.State>, hold: GuidedDocument.Hold?, raw: Double?, snapped: Double?, before: GuidedDocument.State
    ) -> DragAttempt.Letting {
        var outcome: DragAttempt.Letting.Outcome
        var line: Line?
        switch r.note {
        case let .hint(l)?:
            outcome = .hint(kind: "short")
            line = l
        case let .miss(l)?:
            line = l
            var kind = "place"
            if let hold {
                switch hold.took {
                case let .selection(k): kind = k
                case .nothing: kind = "nothing"
                case .handle:
                    if let c = context(), let snapped,
                        DragRule.isTap(
                            travelled: hold.travelled, value: snapped, from: hold.from, lo: c.spec.lo, hi: c.spec.hi, snap: c.spec.snap,
                            wrap: c.spec.wrap)
                    {
                        kind = "tap"
                    }
                }
            }
            outcome = .miss(kind: kind)
        default:
            if r.finished {
                outcome = .right
            } else if let hold, case .handle = hold.took {
                outcome = .unchanged
            } else {
                outcome = .ignored
            }
        }
        var said = r.motion?.said ?? []
        if case .miss = outcome, let line { said = [line] }
        let changed: [String]
        if r.motion != nil {
            let was = Dictionary(document.picture(before, marking: nil).elements.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let now = document.picture(state, marking: nil).elements
            let kept = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            changed = Set(was.keys).union(now.map(\.id)).filter { was[$0] != kept[$0] }.sorted()
        } else {
            changed = []
        }
        return DragAttempt.Letting(
            raw: raw, snapped: snapped, outcome: outcome, line: line, said: said, plays: r.motion?.script.duration ?? 0, changed: changed)
    }

    /// The finger leaves where it was, for a drag that held.
    public mutating func release() throws(Refusal) -> DragAttempt {
        guard opening.input == "drag" else { throw Refusal(message: "The step \(opening.step) asks for a \(opening.input), not a drag.") }
        guard state.hold != nil, let p = finger else { throw Refusal(message: "No touch is down to let go of; a drag that does not hold lets go itself.") }
        guard let c = context() else { throw Refusal(message: "The step \(opening.step) cannot be read for a drag.") }
        var attempt = DragAttempt(kind: .release, what: "release at \(Self.at(p))", finished: false)
        let letting = lift(at: p)
        attempt.touches = [DragAttempt.Touch(
            took: .continued, moves: 0, from: p, to: p, along: [], largestGap: nil, held: [], value: nil, letting: letting)]
        _ = c
        attempt.finished = finished
        return attempt
    }

    // MARK: as VoiceOver does

    /// Moves the handle `places` places of rest on from where it is, and leaves it there unchecked.
    public mutating func adjust(by places: Int) throws(Refusal) -> DragAttempt {
        guard opening.input == "drag" else { throw Refusal(message: "The step \(opening.step) asks for a \(opening.input), which a screen reader does not adjust.") }
        var attempt = DragAttempt(kind: .adjust(places), what: "adjust by \(places) place\(abs(places) == 1 ? "" : "s")", finished: finished)
        if saying {
            attempt.ignoredWhileSaid = true
            return attempt
        }
        if finished || state.record.steps[opening.step]?.done == true {
            attempt.closed = true
            return attempt
        }
        guard state.hold == nil else { throw Refusal(message: "A touch is still down; let go of it before the handle is adjusted.") }
        let r = document.moveHandle(by: places, step: index, state)
        state = r.state
        attempt.handle = document.handle(index, state).map { ($0.label, $0.value) }
        attempt.value = context()?.spec.now
        return attempt
    }

    /// Checks the handle where it is, as a screen reader's activation does, which stands in for letting go.
    public mutating func activate() throws(Refusal) -> DragAttempt {
        guard opening.input == "drag" else { throw Refusal(message: "The step \(opening.step) asks for a \(opening.input), which a screen reader does not activate.") }
        var attempt = DragAttempt(kind: .activate, what: "activate the handle", finished: finished)
        if saying {
            attempt.ignoredWhileSaid = true
            return attempt
        }
        if finished || state.record.steps[opening.step]?.done == true {
            attempt.closed = true
            return attempt
        }
        guard state.hold == nil else { throw Refusal(message: "A touch is still down; let go of it before the handle is activated.") }
        guard let c = context() else { throw Refusal(message: "The step \(opening.step) cannot be read for a drag.") }
        let before = state
        let r = document.checkHandle(index, state)
        state = r.state
        if r.finished { finished = true }
        attempt.handle = document.handle(index, before).map { ($0.label, $0.value) }
        attempt.value = c.spec.now
        attempt.letting = letting(r, hold: nil, raw: c.spec.now, snapped: c.spec.now, before: before)
        attempt.finished = finished
        return attempt
    }

    // MARK: the handle's mapping

    /// The most places of rest a mapping lists.
    static let mapLimit = 24

    /// The value at each place of rest of a handle, and where its grabbed point (its farthest point from the
    /// pivot) is then, so that a drag can be aimed without seeing the drawing.
    /// - Parameters:
    ///   - values: nil lists the places of rest, evenly spread when there are many, with the right value and where the handle is.
    public func mapping(on name: String? = nil, at values: [Double]? = nil) throws(Refusal) -> DragAttempt {
        guard opening.input == "drag" else { throw Refusal(message: "The step \(opening.step) asks for a \(opening.input), which has no handle to map.") }
        guard let c = context() else { throw Refusal(message: "The step \(opening.step) cannot be read for a drag.") }
        let spec = c.spec
        let instance = try handleInstance(name, spec)
        guard let probe = c.e.probe(instance, step: index, at: c.at, value: spec.value), let shape = probe.shape(at: spec.now),
            let far = Self.farEnd(shape)
        else { throw Refusal(message: "\(instance) is not drawn at this moment of \(opening.step), so it has no mapping.") }

        let all = Int(((spec.hi - spec.lo) / spec.snap + 1e-9).rounded(.down)) + (spec.wrap ? 0 : 1)
        var wanted: [Double]
        if let values {
            wanted = values.filter { $0 >= spec.lo && $0 <= spec.hi }
            guard wanted.count == values.count else {
                throw Refusal(message: "Every value of a mapping lies in the range of \(spec.value), \(Self.number(spec.lo)) to \(Self.number(spec.hi)).")
            }
        } else {
            let every = max(1, Int((Double(all) / Double(Self.mapLimit)).rounded(.up)))
            wanted = stride(from: 0, to: max(1, all), by: every).map { spec.lo + Double($0) * spec.snap }
            for extra in [spec.to, spec.now].compactMap({ $0 }) where !wanted.contains(where: { abs($0 - extra) < 1e-9 }) { wanted.append(extra) }
            wanted.sort()
        }
        var places: [DragAttempt.Place] = []
        for v in wanted {
            guard let p = probe.shape(at: DragRule.reduce(v, lo: spec.lo, hi: spec.hi, wrap: spec.wrap))?.point(at: far.place) else { continue }
            places.append(DragAttempt.Place(value: v, point: p, reads: reads(at: v)))
        }
        var attempt = DragAttempt(kind: .map, what: "map of \(instance)", finished: finished)
        attempt.map = DragAttempt.Map(
            handle: instance.description, value: spec.value, lo: spec.lo, hi: spec.hi, wrap: spec.wrap, snap: spec.snap, pivot: shape.pivot,
            places: places, of: max(1, all), now: spec.now, to: spec.to)
        return attempt
    }

    /// What `reads` says with the value at `v`, as the step holds it.
    private func reads(at v: Double) -> String? {
        var record = state.record
        guard record.steps[opening.step] != nil else { return nil }
        record.steps[opening.step]?.value = v
        guard let line = document.played(record).resolved.steps[index].act?.drag?.reads else { return nil }
        return line.display
    }
}
