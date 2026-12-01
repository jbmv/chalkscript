import CoreGraphics
import Foundation

// A document's What if? played without a view, for the helper's `mark` and `show` tools (EXP-15, EXP-19;
// section 15.6 of the format's reference). It opens the part as `GuidedPlayer` does, at one goal, and makes
// each drag, adjustment, check and Show me through the engine `GuidedDocument` plays, so the account is of what
// a viewer's touch would do.

/// What if?, opened at one goal for the marks an author's tool makes.
public struct WhatIfTrial: Sendable {
    /// A goal before the one opened, which the trial met by Show me.
    public struct Earlier: Sendable {
        public var goal: Int
        public var asks: Line
        public var was: Double
        /// Where Show me left the value, and the line said as the goal was met.
        public var shown: Double
        public var met: Line?
        /// Show me met the goal; it does not where the goal's `show` cannot be evaluated.
        public var reached: Bool
    }

    /// The goal opened, as it opens.
    public struct Goal: Sendable {
        public var index: Int
        public var asks: Line
        /// The bound value as the goal opens, which is `was`.
        public var was: Double
        public var near: Double?
        /// The place of rest Show me goes to, and whether the goal's `when` holds there.
        public var show: Double?
        public var showMeets: Bool?
        /// The goal's `when` holds at the value it opens at.
        public var metAsOpened: Bool
        /// The handle's grabbed point, its farthest point from its pivot, as the goal opens.
        public var grab: CGPoint?
        public var label: Line?
        public var reads: Line?
    }

    /// How What if? meets the viewer, once its opening has played.
    public struct Opening: Sendable {
        public var problem: [String: DocumentValue]
        /// The `vars` value the drag changes, and the range it may take.
        public var value: String
        public var lo: Double
        public var hi: Double
        public var wrap: Bool
        public var snap: Double
        public var places: Int
        public var pad: Double
        public var handles: [String]
        /// The value the part's opening leaves.
        public var began: Double
        /// What the opening says of its own, how long it plays, and the elements its actions draw differently.
        public var said: [Line]
        public var duration: Double
        public var changed: [String]
        public var goals: Int
        public var earlier: [Earlier]
        public var goal: Goal
    }

    /// What follows a goal being met.
    public enum Next: Sendable, Equatable {
        /// After a beat the next goal opens, saying its line, with the value as `was`.
        case opens(goal: Int, line: Line, was: Double, after: Double)
        /// The last goal: Try one is offered.
        case last
    }

    /// What became of the finger leaving the drawing, or of a check.
    public struct Release: Sendable {
        public enum Outcome: Sendable, Equatable {
            /// The goal is met.
            case met
            /// The goal stays open; nothing is said and no miss is counted.
            case open
            /// Let go where the touch took hold, so nothing is judged.
            case unchanged
            /// A touch that took nothing, or barely moved.
            case ignored
            /// Let go while the goal's line is said: the handle rests there. `judged` says whether it is judged when the line ends
            /// (the value is not the one the goal opened at).
            case rested(judged: Bool)
        }

        /// The value as the finger left it, taken into the range, and the place of rest it went to.
        public var raw: Double?
        public var snapped: Double?
        public var outcome: Outcome
        /// Where `near` took a release that did not meet the goal, when it did.
        public var caught: Double?
        public var said: [Line]
        public var plays: Double
        public var changed: [String]
        public var next: Next?
    }

    public struct Touch: Sendable {
        public var took: GuidedTrial.DragAttempt.Took
        public var moves: Int
        public var from: CGPoint
        public var to: CGPoint
        public var along: [(at: CGPoint, value: Double)]
        /// The most the grabbed point was from where the finger holds the handle, in drawing units.
        public var largestGap: Double?
        public var held: [Int]
        public var value: Double?
        /// Nil while the finger stays down.
        public var release: Release?
    }

    /// Show me: where the value went from and to, and how long it took.
    public struct ShowMe: Sendable {
        public var from: Double
        public var to: Double?
        public var plays: Double
        public var said: [Line]
        /// The goal's `when` holds at `to`.
        public var meets: Bool
        /// The goal's line was being said, and is silenced.
        public var silenced: Bool
        public var next: Next?
    }

    public struct Attempt: Sendable {
        public enum Kind: Sendable, Equatable {
            case drag
            case release
            case adjust(Int)
            case activate
            case map
            case showMe
        }

        public var kind: Kind
        public var what: String
        public var touches: [Touch] = []
        public var handle: (label: String, reads: String)?
        public var value: Double?
        /// After an activation.
        public var release: Release?
        public var map: GuidedTrial.DragAttempt.Map?
        public var showMe: ShowMe?
        /// The goal was met already.
        public var closed = false
        /// Made while the goal's line is said, which a screen reader's handle is not offered during.
        public var ignoredWhileSaid = false
        public var met: Bool
    }

    /// What the end of the goal's line did, for marks made while it was said.
    public struct LineEnd: Sendable {
        /// A touch still holds the handle, which is judged when it is let go.
        public var held: Bool
        /// A release made while the line was said is judged now.
        public var release: Release?
        public var value: Double
        public var met: Bool
    }

    /// The pause between a goal being met and the next opening, in seconds: `GuidedPlayer.beat`.
    public static let beat = 1.0

    public let guided: GuidedDocument
    let play: WhatIfPlay
    let goal: Int
    var state: GuidedDocument.Tinkering
    public private(set) var opening: Opening
    public private(set) var met = false
    /// The marks are being made while the goal's line is said, which `endLine` ends.
    public private(set) var saying: Bool
    var finger: CGPoint?
    /// A release made while the line was said rests away from where the goal opened, and is judged when the line ends.
    var heldRelease = false

    /// Opens What if? of `document` on `problem`, with the goals before `goal` met by Show me and `goal` open. With `whileSaying` the
    /// goal's line is being said, and `endLine` ends it.
    /// - Parameter area: the drawing area, in points; nil is the stage.
    public static func open(
        document: ExplainerDocument, problem: [String: DocumentValue], goal: Int, wording: String? = nil, locale: String? = nil,
        area: CGSize? = nil, whileSaying: Bool = false
    ) throws(GuidedTrial.Refusal) -> WhatIfTrial {
        let g: GuidedDocument
        do {
            g = try GuidedDocument(document: document, problem: problem, wording: wording, locale: locale, area: area)
        } catch {
            throw GuidedTrial.Refusal(message: "do it with me cannot be played on this problem: " + error.findings.map(\.description).joined(separator: "; "))
        }
        guard document.root["whatIf"] != nil else {
            throw GuidedTrial.Refusal(message: "The document has no whatIf, so there is no What if? to make marks on. Read the guide's topic whatIf to write one.")
        }
        guard let w = g.whatIfPlay, let start = g.whatIf else {
            let errors = document.findings.filter { $0.severity == .error }.prefix(3).map(\.description)
            throw GuidedTrial.Refusal(
                message: "What if? cannot be played on this problem" + (errors.isEmpty
                    ? ": it needs at least one goal, the bound value as a `vars` number that the drawing starts from, and a range, a snap, a pad and a handle that evaluate."
                    : ": " + errors.joined(separator: "; ") + "."))
        }
        guard goal >= 0, goal < start.goals else {
            throw GuidedTrial.Refusal(
                message: "The document's What if? has \(start.goals) goal\(start.goals == 1 ? "" : "s"), numbered from 0; there is no goal \(goal).", noStep: true)
        }
        var t = start.start
        var earlier: [Earlier] = []
        for j in 0..<goal {
            let (asks, opened) = g.goal(j, t)
            let shown = g.settle(goal: j, opened, showMe: true)
            earlier.append(Earlier(goal: j, asks: asks, was: opened.was, shown: shown.state.value, met: shown.met, reached: shown.met != nil))
            t = shown.state
        }
        let (asks, opened) = g.goal(goal, t)
        t = opened
        let first = w.handles.first.flatMap { w.e.probe($0, step: w.step, at: w.end, value: w.bind) }
        let grab = first?.shape(at: t.value).flatMap { GuidedTrial.farEnd($0)?.point }
        let g0 = w.resolver(at: t.value)
        let locals: [String: DocumentValue] = ["was": .number(t.was)]
        var near: Double?
        if w.goal(goal)["near"] != nil { near = try? g0.number("/whatIf/goals/\(goal)/near", locals: locals, what: "near") }
        let show = (try? g0.number("/whatIf/goals/\(goal)/show", locals: locals, what: "show")).map { w.rested($0) }
        let meets = show.map { v in g.whenHolds(goal, at: v, was: t.was) }
        let span = w.hi - w.lo
        let places = Int((span / w.snap + 1e-9).rounded(.down)) + (w.wrap ? 0 : 1)
        let motion = g.opening(whatIf: t)
        let before = Dictionary(w.e.scene(step: w.step, at: 0).elements.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let after = w.e.scene(step: w.step, at: w.end).elements
        let drawn = Set(before.keys).union(after.map(\.id))
        let kept = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let o = Opening(
            problem: g.problem, value: w.bind, lo: w.lo, hi: w.hi, wrap: w.wrap, snap: w.snap, places: max(1, places), pad: w.pad,
            handles: w.handles.map(\.description), began: w.start, said: motion?.said ?? [], duration: motion?.script.duration ?? 0,
            changed: drawn.filter { before[$0] != kept[$0] }.sorted(), goals: start.goals, earlier: earlier,
            goal: Goal(
                index: goal, asks: asks, was: t.was, near: near, show: show, showMeets: meets, metAsOpened: g.whenHolds(goal, at: t.value, was: t.was),
                grab: grab, label: w.line("label", at: t.value), reads: w.line("reads", at: t.value)))
        return WhatIfTrial(guided: g, play: w, goal: goal, state: t, opening: o, saying: whileSaying)
    }

    // MARK: the picture

    /// The picture with the bound value held at `value`, taken into the range.
    public func scene(at value: Double) -> Scene? {
        guided.whatIfState(at: value).map { guided.picture(whatIf: $0) }
    }

    /// The text of each text a scene shows, in the order drawn, with its element's id.
    public struct Shown: Sendable, Equatable {
        public var id: String
        public var text: String
    }

    public static func texts(in scene: Scene) -> [Shown] {
        func collect(_ elements: [SceneElement]) -> [Shown] {
            elements.filter(\.isVisible).flatMap { e -> [Shown] in
                switch e.kind {
                case let .words(text, _): return text.isEmpty ? [] : [Shown(id: e.id, text: text)]
                case let .group(children): return collect(children)
                default: return []
                }
            }
        }
        return collect(scene.elements)
    }

    // MARK: making marks

    private var spec: ResolvedAct.Dragging { play.dragging(now: state.value) }

    private func probe(_ instance: DocumentInstance) -> HandleProbe? {
        play.e.probe(instance, step: play.step, at: play.end, value: play.bind)
    }

    private func handleInstance(_ name: String?) throws(GuidedTrial.Refusal) -> DocumentInstance {
        guard let name else {
            guard let first = play.handles.first else { throw GuidedTrial.Refusal(message: "What if? has no handle to take hold of.") }
            return first
        }
        let wanted = name.filter { !$0.isWhitespace }
        if let found = play.handles.first(where: { $0.description == wanted }) { return found }
        let known = play.handles.map(\.description)
        throw GuidedTrial.Refusal(
            message: "\(name) is not a handle of What if?; its handle is \(known.prefix(12).joined(separator: ", "))" + (known.count > 12 ? ", and \(known.count - 12) more" : "") + ".")
    }

    private func took(_ p: CGPoint, _ hold: GuidedDocument.Hold?) -> GuidedTrial.DragAttempt.Took {
        guard let hold else { return .nothing(nearest: nil, away: nil, outsidePad: nil) }
        switch hold.took {
        case let .handle(instance, place):
            let shape = probe(instance)?.shape(at: spec.now)
            return .handle(instance.description, at: shape?.point(at: place) ?? p, away: shape?.nearest(to: p)?.distance ?? 0)
        case let .selection(key):
            return .selection(key)
        case .nothing:
            var best: (String, Double)?
            for instance in play.handles {
                guard let d = probe(instance)?.shape(at: spec.now)?.nearest(to: p)?.distance else { continue }
                if d < (best?.1 ?? .infinity) { best = (instance.description, d) }
            }
            return .nothing(nearest: best?.0, away: best?.1, outsidePad: best.map { $0.1 - play.pad })
        }
    }

    /// Makes a drag, which What if? reads as it reads a viewer's.
    public mutating func drag(_ aim: GuidedTrial.DragAim) throws(GuidedTrial.Refusal) -> Attempt {
        if met { return Attempt(kind: .drag, what: "drag", closed: true, met: true) }
        if let f = aim.lift, !(f > 0 && f < 1) { throw GuidedTrial.Refusal(message: "lift is a fraction of the path, above 0 and below 1.") }
        if aim.lift != nil && aim.hold { throw GuidedTrial.Refusal(message: "A drag that lifts lets go, so it cannot also hold.") }
        let continuing = state.hold != nil
        var down: CGPoint?
        var through: [CGPoint] = []
        var toValue: Double?
        var what = "drag"
        switch aim.route {
        case let .path(path):
            guard path.count >= 2 else { throw GuidedTrial.Refusal(message: "A path needs at least two points.") }
            what += " along a path of \(path.count) points from \(GuidedTrial.at(path[0])) to \(GuidedTrial.at(path[path.count - 1]))"
            if continuing, let f = finger {
                through = Array(GuidedTrial.resampled([f] + path).dropFirst())
            } else {
                down = path[0]
                through = Array(GuidedTrial.resampled(path).dropFirst())
            }
        case let .between(start, end):
            var begin: CGPoint?
            if !continuing {
                switch start {
                case let .point(p):
                    begin = p
                    what += " from \(GuidedTrial.at(p))"
                case let .handle(name):
                    let instance = try handleInstance(name)
                    guard let shape = probe(instance)?.shape(at: spec.now), let far = GuidedTrial.farEnd(shape) else {
                        throw GuidedTrial.Refusal(message: "\(instance) is not drawn at this moment of What if?, so a touch cannot take hold of it.")
                    }
                    begin = far.point
                    what += " on \(instance), where it is farthest from its pivot, at \(GuidedTrial.at(far.point))"
                }
                down = begin
            }
            switch end {
            case let .point(p):
                what += " to \(GuidedTrial.at(p))"
                if let from = begin ?? finger { through = Array(GuidedTrial.resampled([from, p]).dropFirst()) } else { through = [p] }
            case let .value(x):
                guard x >= play.lo, x <= play.hi else {
                    throw GuidedTrial.Refusal(message: "\(GuidedTrial.number(x)) is outside the range of \(play.bind), \(GuidedTrial.number(play.lo)) to \(GuidedTrial.number(play.hi)).")
                }
                toValue = x
                what += " to \(play.bind) \(GuidedTrial.number(x))"
                if play.wrap { what += aim.back ? ", the way of decreasing \(play.bind)" : ", the way of increasing \(play.bind)" }
            }
        }
        if aim.hold { what += ", without letting go" }
        if let f = aim.lift { what += ", lifted and taken hold of again \(GuidedTrial.number(f * 100)) per cent of the way" }

        var attempt = Attempt(kind: .drag, what: what, met: false)
        let pictureBefore = state
        var took: GuidedTrial.DragAttempt.Took = .continued
        if let p = down { took = touchDown(at: p) }
        if let x = toValue {
            if let hold = state.hold, case let .handle(instance, place) = hold.took, let probe = probe(instance) {
                guard let way = GuidedTrial.valuePath(probe, place: place, kept: hold.kept, from: hold.value, to: x, spec, back: aim.back) else {
                    throw GuidedTrial.Refusal(message: "The handle cannot be drawn at every value from \(GuidedTrial.number(hold.value)) to \(GuidedTrial.number(x)).")
                }
                through = way
            } else if state.hold == nil {
                throw GuidedTrial.Refusal(message: "No touch is down to move.")
            }
        }
        var head = through
        var rest: [CGPoint] = []
        if let f = aim.lift, through.count >= 2 {
            let cut = max(1, min(through.count - 1, Int((f * Double(through.count)).rounded())))
            head = Array(through[..<cut])
            rest = Array(through[cut...])
        }
        var grab: (DocumentInstance, DrawnHandle.Place)?
        if let hold = state.hold, case let .handle(instance, place) = hold.took { grab = (instance, place) }
        attempt.touches.append(try follow(head, took: took, down: down, letGo: !aim.hold, before: pictureBefore))
        if aim.lift != nil, !met, !rest.isEmpty, state.hold == nil {
            var again = attempt.touches[0].to
            if let (instance, place) = grab, let at = probe(instance)?.shape(at: spec.now)?.point(at: place) { again = at }
            let second = touchDown(at: again)
            attempt.touches.append(try follow(rest, took: second, down: again, letGo: true, before: state))
        }
        attempt.met = met
        return attempt
    }

    /// The finger leaves where it was, for a drag that held.
    public mutating func release() throws(GuidedTrial.Refusal) -> Attempt {
        if met { return Attempt(kind: .release, what: "release", closed: true, met: true) }
        guard state.hold != nil, let p = finger else {
            throw GuidedTrial.Refusal(message: "No touch is down to let go of; a drag that does not hold lets go itself.")
        }
        var attempt = Attempt(kind: .release, what: "release at \(GuidedTrial.at(p))", met: false)
        let letting = lift(at: p, before: state)
        attempt.touches = [Touch(took: .continued, moves: 0, from: p, to: p, along: [], largestGap: nil, held: [], value: nil, release: letting)]
        attempt.met = met
        return attempt
    }

    private mutating func touchDown(at p: CGPoint) -> GuidedTrial.DragAttempt.Took {
        state = guided.drag(.began(p), goal: goal, state)
        finger = p
        return took(p, state.hold)
    }

    private mutating func follow(
        _ through: [CGPoint], took: GuidedTrial.DragAttempt.Took, down: CGPoint?, letGo: Bool, before: GuidedDocument.Tinkering
    ) throws(GuidedTrial.Refusal) -> Touch {
        let from = down ?? finger ?? .zero
        var along: [(at: CGPoint, value: Double)] = []
        var gap: Double?
        var held: [Int] = []
        var moves = 0
        var grabbed: (probe: HandleProbe, place: DrawnHandle.Place, kept: DragRule.Kept?)?
        if let hold = state.hold, case let .handle(instance, place) = hold.took, let probe = probe(instance) { grabbed = (probe, place, hold.kept) }
        let moving = letGo ? Array(through.dropLast()) : through
        for p in moving {
            let was = state.hold?.value
            state = guided.drag(.moved(p), goal: goal, state)
            finger = p
            moves += 1
            guard let hold = state.hold else { continue }
            let value = DragRule.reduce(hold.value, lo: play.lo, hi: play.hi, wrap: play.wrap)
            if let g = grabbed, let at = g.probe.shape(at: value)?.point(at: g.place) {
                let holds = g.kept?.finger(at: at) ?? at
                gap = max(gap ?? 0, hypot(holds.x - p.x, holds.y - p.y))
            }
            if let pivot = hold.pivot, hypot(p.x - pivot.x, p.y - pivot.y) < DragRule.deadRadius, was == hold.value { held.append(moves) }
            along.append((p, value))
        }
        var touch = Touch(
            took: took, moves: moves, from: from, to: finger ?? from, along: GuidedTrial.sampled(along), largestGap: gap, held: held,
            value: state.hold.map { DragRule.reduce($0.value, lo: play.lo, hi: play.hi, wrap: play.wrap) }, release: nil)
        if letGo {
            let end = through.last ?? finger ?? from
            touch.to = end
            touch.release = lift(at: end, before: before)
        }
        return touch
    }

    /// The finger leaves the drawing at `p`.
    private mutating func lift(at p: CGPoint, before: GuidedDocument.Tinkering) -> Release {
        guard var hold = state.hold else {
            return Release(raw: nil, snapped: nil, outcome: .ignored, said: [], plays: 0, changed: [])
        }
        guided.follow(&hold, to: p, step: play.step, spec, play.e, at: play.end)
        let raw = DragRule.reduce(hold.value, lo: play.lo, hi: play.hi, wrap: play.wrap)
        let snapped = play.rested(hold.value)
        state = guided.drag(.ended(p), goal: goal, state)
        finger = nil
        guard case .handle = hold.took,
            !DragRule.isTap(travelled: hold.travelled, value: snapped, from: hold.from, lo: play.lo, hi: play.hi, snap: play.snap, wrap: play.wrap)
        else {
            return Release(raw: nil, snapped: nil, outcome: .ignored, said: [], plays: 0, changed: [])
        }
        if saying {
            // Let go while the goal's line is said: the handle rests, and is judged when the line ends.
            let r = guided.rest(goal: goal, state)
            state = r.state
            heldRelease = r.moved
            return Release(
                raw: raw, snapped: snapped, outcome: .rested(judged: r.moved), said: [], plays: r.motion?.script.duration ?? 0,
                changed: differences(before, state))
        }
        return judge(raw: raw, snapped: snapped, before: before)
    }

    /// Judges where the value rests as a release outside the goal's line does: snapped, caught by `near`, and checked against `when`.
    private mutating func judge(raw: Double?, snapped: Double?, before: GuidedDocument.Tinkering) -> Release {
        heldRelease = false
        let rested = state.released?.value ?? state.value
        let judges = state.released?.judges ?? state.pending
        let r = guided.settle(goal: goal, state, showMe: false)
        state = r.state
        var out = Release(
            raw: raw, snapped: snapped ?? rested, outcome: judges ? .open : .unchanged, said: [], plays: r.motion?.script.duration ?? 0, changed: [])
        if r.met != nil {
            met = true
            out.outcome = .met
            out.said = Self.saidLines(r.met)
            if abs(state.value - rested) > 1e-9 { out.caught = state.value }
            out.next = next()
        }
        out.changed = differences(before, state)
        return out
    }

    /// The line said when a goal is met, or none where the goal has no line of its own.
    public static func saidLines(_ line: Line?) -> [Line] {
        guard let line, !line.display.isEmpty || line.spoken != nil else { return [] }
        return [line]
    }

    private func next() -> Next {
        guard goal < opening.goals - 1 else { return .last }
        return .opens(goal: goal + 1, line: guided.goal(goal + 1, state).line, was: state.value, after: Self.beat)
    }

    /// The ids of the elements the picture draws differently in `after` than in `before`.
    private func differences(_ before: GuidedDocument.Tinkering, _ after: GuidedDocument.Tinkering) -> [String] {
        let was = Dictionary(guided.picture(whatIf: before).elements.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let now = guided.picture(whatIf: after).elements
        let kept = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Set(was.keys).union(now.map(\.id)).filter { was[$0] != kept[$0] }.sorted()
    }

    // MARK: Show me

    /// Show me: the value glides to the goal's `show`, which meets the goal.
    public mutating func showMe() -> Attempt {
        if met { return Attempt(kind: .showMe, what: "Show me", closed: true, met: true) }
        let silenced = saying
        saying = false
        heldRelease = false
        finger = nil
        let before = state
        let from = state.value
        let r = guided.settle(goal: goal, state, showMe: true)
        state = r.state
        var attempt = Attempt(kind: .showMe, what: "Show me", met: false)
        var shown = ShowMe(from: from, to: nil, plays: r.motion?.script.duration ?? 0, said: [], meets: false, silenced: silenced, next: nil)
        // Show me meets the goal whatever `when` says; it leaves the goal open only where `show` cannot be evaluated.
        if r.met != nil {
            met = true
            shown.to = r.state.value
            shown.said = Self.saidLines(r.met)
            shown.meets = guided.whenHolds(goal, at: r.state.value, was: before.was)
            shown.next = next()
        }
        attempt.showMe = shown
        attempt.value = state.value
        attempt.met = met
        return attempt
    }

    // MARK: as VoiceOver does

    /// Moves the handle `places` places of rest on from where it is, and leaves it there unchecked.
    public mutating func adjust(by places: Int) throws(GuidedTrial.Refusal) -> Attempt {
        var attempt = Attempt(kind: .adjust(places), what: "adjust by \(places) place\(abs(places) == 1 ? "" : "s")", met: met)
        if met { attempt.closed = true; return attempt }
        if saying { attempt.ignoredWhileSaid = true; return attempt }
        guard state.hold == nil else { throw GuidedTrial.Refusal(message: "A touch is still down; let go of it before the handle is adjusted.") }
        state = guided.moveHandle(by: places, goal: goal, state)
        attempt.handle = guided.handle(goal: goal, state).map { ($0.label, $0.value) }
        attempt.value = state.value
        return attempt
    }

    /// Checks the handle where it is, as a screen reader's activation does.
    public mutating func activate() throws(GuidedTrial.Refusal) -> Attempt {
        var attempt = Attempt(kind: .activate, what: "activate the handle", met: met)
        if met { attempt.closed = true; return attempt }
        if saying { attempt.ignoredWhileSaid = true; return attempt }
        guard state.hold == nil else { throw GuidedTrial.Refusal(message: "A touch is still down; let go of it before the handle is activated.") }
        let before = state
        state = guided.checkHandle(goal: goal, state)
        attempt.handle = guided.handle(goal: goal, state).map { ($0.label, $0.value) }
        attempt.value = state.value
        attempt.release = judge(raw: state.value, snapped: state.value, before: before)
        attempt.met = met
        return attempt
    }

    // MARK: the end of the goal's line

    /// The goal's line has been said: a release made meanwhile, and not held, is judged once where it rests.
    public mutating func endLine() -> LineEnd {
        guard saying else { return LineEnd(held: false, release: nil, value: state.value, met: met) }
        saying = false
        let held = state.hold != nil
        var release: Release?
        if heldRelease, !held, !met {
            let before = state
            release = judge(raw: state.value, snapped: state.value, before: before)
        }
        return LineEnd(held: held, release: release, value: state.value, met: met)
    }

    // MARK: the handle's mapping

    /// The value at each place of rest of the handle, and where its grabbed point is then, so that a drag can be aimed without
    /// seeing the drawing.
    /// - Parameter values: nil lists the places of rest, evenly spread when there are many, with the goal's `show` and the value now.
    public func mapping(on name: String? = nil, at values: [Double]? = nil) throws(GuidedTrial.Refusal) -> Attempt {
        let instance = try handleInstance(name)
        guard let probe = probe(instance), let shape = probe.shape(at: state.value), let far = GuidedTrial.farEnd(shape) else {
            throw GuidedTrial.Refusal(message: "\(instance) is not drawn at this moment of What if?, so it has no mapping.")
        }
        let all = opening.places
        var wanted: [Double]
        if let values {
            wanted = values.filter { $0 >= play.lo && $0 <= play.hi }
            guard wanted.count == values.count else {
                throw GuidedTrial.Refusal(message: "Every value of a mapping lies in the range of \(play.bind), \(GuidedTrial.number(play.lo)) to \(GuidedTrial.number(play.hi)).")
            }
        } else {
            let every = max(1, Int((Double(all) / Double(GuidedTrial.mapLimit)).rounded(.up)))
            wanted = stride(from: 0, to: max(1, all), by: every).map { play.lo + Double($0) * play.snap }
            for extra in [opening.goal.show, state.value].compactMap({ $0 }) where !wanted.contains(where: { abs($0 - extra) < 1e-9 }) { wanted.append(extra) }
            wanted.sort()
        }
        var places: [GuidedTrial.DragAttempt.Place] = []
        for v in wanted {
            guard let p = probe.shape(at: DragRule.reduce(v, lo: play.lo, hi: play.hi, wrap: play.wrap))?.point(at: far.place) else { continue }
            places.append(GuidedTrial.DragAttempt.Place(value: v, point: p, reads: play.line("reads", at: v)?.display))
        }
        var attempt = Attempt(kind: .map, what: "map of \(instance)", met: met)
        attempt.map = GuidedTrial.DragAttempt.Map(
            handle: instance.description, value: play.bind, lo: play.lo, hi: play.hi, wrap: play.wrap, snap: play.snap, pivot: shape.pivot,
            places: places, of: max(1, all), now: state.value, to: opening.goal.show)
        return attempt
    }
}

extension WhatIfTrial.Attempt {
    init(kind: Kind, what: String, closed: Bool = false, met: Bool) {
        self.kind = kind
        self.what = what
        self.closed = closed
        self.met = met
    }
}

extension GuidedDocument {
    /// What if?'s state with the bound value at `value`, taken into the range; nil where the document has no What if? that plays.
    public func whatIfState(at value: Double) -> Tinkering? {
        guard let w = whatIfPlay else { return nil }
        let v = DragRule.reduce(value, lo: w.lo, hi: w.hi, wrap: w.wrap)
        return Tinkering(value: v, hold: nil, was: v)
    }

    /// Whether goal `j`'s `when` holds with the bound value at `value` and `was` as the goal opened.
    func whenHolds(_ j: Int, at value: Double, was: Double) -> Bool {
        guard let w = whatIfPlay else { return false }
        return (try? w.resolver(at: value).truth("/whatIf/goals/\(j)/when", locals: ["was": .number(was)])) == true
    }
}
