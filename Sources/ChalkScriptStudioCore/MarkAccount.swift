#if os(macOS)
import ChalkScript
import CoreGraphics

/// The text the `mark` tool answers with: how the step meets the viewer, then, for each mark made,
/// what the step did with it (`docs/studio/helper-protocol.md`, section 6.9).
enum MarkAccount {
    /// The most ids of changed elements named for a mark; the rest are counted.
    static let changedNamed = 6

    static func number(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10) }
    static func number(_ x: CGFloat) -> String { number(Double(x)) }

    static func at(_ p: CGPoint) -> String { "(\(number(p.x)), \(number(p.y)))" }

    static func box(_ r: CGRect) -> String {
        [r.minX, r.minY, r.width, r.height].map { number($0) }.joined(separator: " ")
    }

    static func problem(_ values: [String: DocumentValue]) -> String {
        values.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }.joined(separator: ", ")
    }

    /// What the opening lines are a function of: the document and its hash, the step, the problem and the visit.
    /// The helper prints them once while this is the same from one mark call to the next.
    static func headerKey(document: String, hash: String, step: String, problem values: [String: DocumentValue],
                          learnerSteps: LearnerSteps) -> String {
        let visit: String
        switch learnerSteps {
        case .every: visit = "every"
        case let .fading(n): visit = "fading \(n)"
        }
        return [document, hash, step, problem(values), visit].joined(separator: "\u{1F}")
    }

    static func line(_ line: Line) -> String { "\"" + line.display + "\"" }

    static func opening(_ o: GuidedTrial.Opening, in document: String) -> [String] {
        let does: String
        switch o.learnerSteps {
        case .every: does = "the viewer doing every step with an act"
        case let .fading(visit):
            does = "with fading at visit \(visit)" + (visit > o.firstVisit ? " (the viewer first does it at visit \(o.firstVisit))" : "")
        }
        var out = ["step \(o.step) of \(document), on \(problem(o.problem)), \(does)"
            + (o.earlier.isEmpty ? "" : "; steps done right before it: \(o.earlier.joined(separator: ", "))")]
        if let drag = o.drag { return out + dragOpening(o, drag) }
        var asks = "asks for a \(o.input) saying \(line(o.instruction)); needs \(o.need) of \(o.targets.count) target\(o.targets.count == 1 ? "" : "s")"
        if o.many { asks += ", several to a stroke" }
        if o.input == "tap" { asks += ", a tap within a pad of \(number(o.pad))" }
        if !o.order.isEmpty { asks += "; in the order " + o.order.map { "(" + $0.prefix(3).joined(separator: ", ") + ($0.count > 3 ? ", ..." : "") + ")" }.joined(separator: " then ") }
        if let tally = o.tally { asks += "; a tally in \(tally)" }
        out.append(asks)
        if !o.opens.isEmpty { out.append("as it opens it says " + o.opens.map(line).joined(separator: ", ")) }
        let shown = o.targets.prefix(24).map { "\($0.id) \(box($0.box))" }
        out.append("targets, x y width height in the drawing's units: " + shown.joined(separator: "; ")
            + (o.targets.count > shown.count ? "; and \(o.targets.count - shown.count) more" : ""))
        if !o.misses.isEmpty {
            out.append("misses: " + o.misses.map { m in
                var text = m.key
                if let instances = m.instances { text += " (" + instances.prefix(3).joined(separator: ", ") + (instances.count > 3 ? ", ..." : "") + ")" }
                return text + (m.line.map { " says \(line($0))" } ?? " repeats the instruction")
            }.joined(separator: "; "))
        }
        return out
    }

    // MARK: a drag

    static func values(_ d: GuidedTrial.DragOpening) -> String { "\(d.value) \(number(d.lo)) to \(number(d.hi))" }

    /// How a step with a drag meets the viewer, after its first line.
    static func dragOpening(_ o: GuidedTrial.Opening, _ d: GuidedTrial.DragOpening) -> [String] {
        var out: [String] = []
        let handles = d.handles.prefix(6).joined(separator: ", ") + (d.handles.count > 6 ? ", and \(d.handles.count - 6) more" : "")
        out.append("asks for a drag saying \(line(o.instruction)); the handle is \(handles), which it moves by changing \(values(d))"
            + (d.wrap ? ", a range that wraps round" : "") + ", snapping to \(number(d.snap)) (\(d.places) places of rest)"
            + "; a touch takes hold within a pad of \(number(o.pad)) of the drawn handle")
        var right = d.to.map { "right is \(d.value) \(number($0)), where the step's set goes" } ?? "right is what the act's `right` says"
        right += "; the step opens at \(d.value) \(number(d.began))" + (d.rightAtStart ? ", which is already right" : "")
        out.append(right)
        if d.early {
            out.append("early: the handle may be taken hold of and moved while the instruction is said (once the camera has landed), "
                + "nothing is judged then and no line is said, and when the line ends the value it rests at is judged once, as letting go there would be")
        }
        if let label = d.label { out.append("the handle is named \(line(label))" + (d.reads.map { ", and reads \(line($0)) as the step opens" } ?? "")) }
        if !o.opens.isEmpty { out.append("as it opens it says " + o.opens.map(line).joined(separator: ", ")) }
        if let grab = d.grab { out.append("a drag on the handle takes hold of it at its farthest point from its pivot, \(at(grab)) as the step opens (a map lists the handle's places of rest)") }
        if !o.misses.isEmpty {
            out.append("misses: " + o.misses.map { m in
                var text = m.key
                if let instances = m.instances { text += " (" + instances.prefix(3).joined(separator: ", ") + (instances.count > 3 ? ", ..." : "") + ")" }
                return text + (m.line.map { " says \(line($0))" } ?? " repeats the instruction")
            }.joined(separator: "; "))
        }
        return out
    }

    /// How the marks of a call that makes them while the instruction is said meet the step.
    static func saying(_ o: GuidedTrial.Opening) -> String {
        let early = o.drag?.early == true
        if early {
            return "the marks below are made while the instruction \(line(o.instruction)) is being said: a drag moves the handle and is held unjudged, "
                + "and the line ends after the last mark (or at a {\"lineEnds\": true} mark)"
        }
        return "the marks below are made while the instruction \(line(o.instruction)) is being said, which \(o.input == "drag" ? "this drag act does not free its handle for (it has no `early`)" : "a mark is ignored in")"
            + ", so each is ignored; the line ends after the last mark (or at a {\"lineEnds\": true} mark)"
    }

    static func letting(_ l: GuidedTrial.DragAttempt.Letting, value name: String) -> [String] {
        var out: [String] = []
        var said = ""
        if let raw = l.raw, let snapped = l.snapped {
            said = abs(raw - snapped) < 0.05 ? "let go at \(name) \(number(snapped))" : "let go at \(name) \(number(raw)), which snaps to \(number(snapped))"
        }
        switch l.outcome {
        case .right:
            out.append("  \(said): right")
        case let .hint(kind):
            out.append("  \(said): short of the right value, a hint '\(kind)' and not a miss; the note says \(l.line.map(line) ?? "nothing")")
        case let .miss(kind):
            out.append("  \(said): missed as '\(kind)'; the note says \(l.line.map(line) ?? "nothing")")
        case .unchanged:
            out.append("  \(said): where the touch took hold, so nothing changes")
        case .ignored:
            out.append("  the touch took nothing and barely moved, so it is ignored")
        case .unjudged:
            out.append("  \(said): the handle rests there, held unjudged while the instruction is said; nothing is checked and no line is said")
        case .ignoredWhileSaid:
            out.append("  the touch took no handle or did not move, so it is ignored while the instruction is said")
        }
        if case .right = l.outcome {
            var plays = "  plays \(number(l.plays)) s"
            if !l.said.isEmpty { plays += ", saying " + l.said.map(line).joined(separator: ", ") }
            out.append(plays)
        }
        if !l.changed.isEmpty {
            let named = l.changed.prefix(changedNamed).joined(separator: ", ")
            out.append("  the picture then differs in \(l.changed.count) element\(l.changed.count == 1 ? "" : "s"): " + named
                + (l.changed.count > changedNamed ? ", and \(l.changed.count - changedNamed) more" : ""))
        }
        return out
    }

    static func drag(_ n: Int, _ a: GuidedTrial.DragAttempt, value name: String, lo: Double, hi: Double) -> [String] {
        var out = ["mark \(n): " + a.what]
        if a.closed {
            out.append("  not read: the step is done already")
            return out
        }
        if a.ignoredWhileSaid {
            out.append("  ignored: the instruction is being said and this act has no `early`, so a drag made now is not read")
            return out
        }
        if let m = a.map { return out + map(m) }
        let each = a.touches.count > 1
        for (k, t) in a.touches.enumerated() {
            let lead = each ? "  touch \(k + 1): " : "  "
            switch t.took {
            case let .handle(id, grabbed, away):
                out.append(lead + "took \(id), the grabbed point at \(at(grabbed))" + (away > 0 ? "; the touch was \(number(away)) units from its drawn shape" : "; the touch was on its drawn shape"))
            case let .selection(key):
                out.append(lead + "took an instance of the selection '\(key)', which does not move")
            case let .nothing(nearest, away, outside):
                if let nearest, let away, let outside {
                    out.append(lead + "took nothing; nearest handle \(nearest) is \(number(away)) units from the touch, "
                        + (outside > 0 ? "\(number(outside)) outside its pad" : "inside its pad but not on a drawn part of it"))
                } else {
                    out.append(lead + "took nothing; no handle is drawn at this moment to take hold of")
                }
            case .continued:
                out.append(lead + "went on from where the finger was held, at \(at(t.from))")
            }
            if t.moves > 0 {
                let path = t.along.map { "\(number($0.value))" }.joined(separator: ", ")
                out.append("  \(t.moves) moves from \(at(t.from)); \(name) along the way: " + (path.isEmpty ? "unchanged" : path)
                    + (t.along.count < t.moves ? " (\(t.along.count) of the \(t.moves))" : ""))
                if let gap = t.largestGap { out.append("  the grabbed point was never more than \(number(gap)) units from where the finger holds the handle") }
                if !t.held.isEmpty {
                    out.append("  the finger was within 40 units of the pivot at \(t.held.count) move\(t.held.count == 1 ? "" : "s") (\(t.held.prefix(4).map(String.init).joined(separator: ", "))\(t.held.count > 4 ? ", ..." : "")), which holds the value")
                }
            }
            if let l = t.letting {
                out += letting(l, value: name)
            } else {
                out.append("  the finger stays down at \(at(t.to)), the handle at \(name) \(t.value.map { (v: Double) in number(v) } ?? "?"); nothing is checked until it lets go")
            }
        }
        out.append(a.finished ? "  the step is done" : "  the step is not done")
        return out
    }

    static func voiceOver(_ n: Int, _ a: GuidedTrial.DragAttempt, value name: String) -> [String] {
        var out = ["mark \(n): " + a.what]
        if a.closed {
            out.append("  not read: the step is done already")
            return out
        }
        if a.ignoredWhileSaid {
            out.append("  ignored: the handle is offered to a screen reader once the instruction has been said, so it is not adjusted or activated now")
            return out
        }
        if let h = a.handle { out.append("  the handle is \"\(h.label)\" and reads \"\(h.reads)\"") }
        if let v = a.value { out.append("  \(name) is \(number(v))") }
        if let l = a.letting { out += letting(l, value: name) } else { out.append("  nothing is checked until the handle is activated") }
        out.append(a.finished ? "  the step is done" : "  the step is not done")
        return out
    }

    static func map(_ m: GuidedTrial.DragAttempt.Map) -> [String] {
        var out = ["  \(m.handle) follows \(m.value) from \(number(m.lo)) to \(number(m.hi))" + (m.wrap ? ", wrapping" : "") + ", snapping to \(number(m.snap)) (\(m.of) places of rest); "
            + "its grabbed point is its farthest point from the pivot at \(at(m.pivot)); the step holds \(m.value) \(number(m.now))"
            + (m.to.map { ", and the right value is \(number($0))" } ?? "")]
        if m.places.count < m.of { out.append("  \(m.places.count) of the \(m.of) places are listed; ask for values to see others") }
        for p in m.places {
            out.append("  \(m.value) \(number(p.value)): the grabbed point at \(at(p.point))" + (p.reads.map { "; reads \"\($0)\"" } ?? ""))
        }
        return out
    }

    static func mark(_ mark: Mark) -> String {
        switch mark {
        case let .tap(p): return "tap at \(number(p.x)), \(number(p.y))"
        case let .stroke(points):
            let path = points.prefix(8).map { "\(number($0.x)),\(number($0.y))" }.joined(separator: " ")
            return "stroke through " + path + (points.count > 8 ? " and \(points.count - 8) more points" : "")
        }
    }

    static func attempt(_ n: Int, _ a: GuidedTrial.Attempt, of need: Int) -> [String] {
        var out = ["mark \(n): " + mark(a.mark)]
        if a.whileSaying {
            out.append("  ignored: the instruction is being said, and a mark made while it is said is not read")
            return out
        }
        switch a.outcome {
        case let .took(ids):
            out.append("  took \(ids.joined(separator: ", ")); \(a.takenInAll) of \(need) taken")
        case let .missed(kind, said):
            out.append("  missed as '\(kind)'; the note says \(line(said)); \(a.takenInAll) of \(need) taken")
        case let .hint(kind, shown):
            out.append("  a hint '\(kind)', not counted as a miss (\(notAnswer(kind))); the note shows \(line(shown)), which is not said; \(a.takenInAll) of \(need) taken")
        case let .passedOver(kind):
            out.append("  ignored as '\(kind)', not counted as a miss (\(notAnswer(kind))); the act gives no '\(kind)' line, so nothing is shown and the instruction is not repeated; \(a.takenInAll) of \(need) taken")
        case .ignored:
            out.append("  ignored: a mark on a target already taken; \(a.takenInAll) of \(need) taken")
        case .closed:
            out.append("  not read: the step is done already")
        }
        for why in a.because { out.append("  " + why) }
        if case .took = a.outcome {
            var plays = "  plays \(number(a.plays)) s"
            if !a.said.isEmpty { plays += ", saying " + a.said.map(line).joined(separator: ", ") }
            out.append(plays)
            if !a.changed.isEmpty {
                let named = a.changed.prefix(changedNamed).joined(separator: ", ")
                out.append("  the picture then differs in \(a.changed.count) element\(a.changed.count == 1 ? "" : "s"): " + named
                    + (a.changed.count > changedNamed ? ", and \(a.changed.count - changedNamed) more" : ""))
            }
        }
        if let tally = a.tally { out.append("  tally \(tally.done) of \(tally.of)") }
        if case .closed = a.outcome {} else { out.append(a.finished ? "  the step is done" : "  the step is not done") }
        return out
    }

    /// Why a mark of `kind` is not counted as a miss (section 15.4 of the format's reference).
    static func notAnswer(_ kind: String) -> String {
        switch kind {
        case "tooMany": "the stroke takes more targets than the step still needs, and takes none"
        case "stroke": "a stroke where a tap is asked for"
        default: "a tap that takes nothing where a tap is asked for"
        }
    }

    /// What the end of the instruction did, for marks made while it was said.
    static func lineEnd(_ e: GuidedTrial.LineEnd, value name: String, began: Double?) -> [String] {
        var out = ["the instruction ends"]
        guard e.early else {
            out.append("  the step opens as described above; nothing made while the line was said was read, so nothing is judged and the step waits for the viewer")
            return out
        }
        if e.held {
            out.append("  a touch still holds the handle, so nothing is judged now; it is judged when it is let go (make {\"release\": true})")
        } else if !e.moved {
            out.append("  the handle is where the step began" + (began.map { " (\(name) \(number($0)))" } ?? "") + ", so nothing is judged and the step waits for the viewer")
        } else if let l = e.letting {
            out.append("  the value the handle rests at, \(name) \(e.value.map(number) ?? "?"), is judged once, as letting go there would be:")
            out += letting(l, value: name).map { "  " + $0 }
        }
        out.append(e.finished ? "  the step is done" : "  the step is not done")
        return out
    }

    // MARK: What if?

    static func whatIfOpening(_ o: WhatIfTrial.Opening, in document: String) -> [String] {
        let g = o.goal
        var out = ["What if? of \(document), on \(problem(o.problem)), at goal \(g.index) of \(o.goals) (goals count from 0)"
            + (o.earlier.isEmpty ? "" : "; the \(o.earlier.count) goal\(o.earlier.count == 1 ? "" : "s") before it met by Show me")]
        var opens = "the part opens by playing \(number(o.duration)) s"
        if !o.said.isEmpty { opens += ", saying " + o.said.map(line).joined(separator: ", ") }
        if o.changed.isEmpty {
            opens += "; its actions draw nothing differently"
        } else {
            opens += "; its actions draw \(o.changed.count) element\(o.changed.count == 1 ? "" : "s") differently: " + o.changed.prefix(changedNamed).joined(separator: ", ")
                + (o.changed.count > changedNamed ? ", and \(o.changed.count - changedNamed) more" : "")
        }
        out.append(opens)
        let handles = o.handles.prefix(6).joined(separator: ", ") + (o.handles.count > 6 ? ", and \(o.handles.count - 6) more" : "")
        out.append("the handle is \(handles), which a drag moves by changing \(o.value) \(number(o.lo)) to \(number(o.hi))" + (o.wrap ? ", a range that wraps round" : "")
            + ", snapping to \(number(o.snap)) (\(o.places) places of rest); a touch takes hold within a pad of \(number(o.pad)) of the drawn handle; "
            + "\(o.value) is \(number(o.began)) as the part opens")
        if let label = g.label { out.append("the handle is named \(line(label))" + (g.reads.map { ", and reads \(line($0)) as the goal opens" } ?? "")) }
        if let grab = g.grab { out.append("a drag on the handle takes hold of it at its farthest point from its pivot, \(at(grab)) as the goal opens (a map lists the handle's places of rest)") }
        for e in o.earlier {
            if e.reached {
                out.append("goal \(e.goal) asked \(line(e.asks)) and was met by Show me, which went to \(o.value) \(number(e.shown))"
                    + (WhatIfTrial.saidLines(e.met).isEmpty ? "" : ", saying " + WhatIfTrial.saidLines(e.met).map(line).joined(separator: ", ")))
            } else {
                out.append("goal \(e.goal) asked \(line(e.asks)), and Show me could not meet it because its `show` does not evaluate, so \(o.value) stays at \(number(e.shown))")
            }
        }
        var goal = "goal \(g.index) opens saying \(line(g.asks)); \(o.value) was \(number(g.was)) as it opens"
        if let near = g.near { goal += "; near \(number(near)): a release within \(number(near)) of `show` goes on to it when that meets the goal" }
        if let show = g.show {
            goal += "; Show me goes to \(o.value) \(number(show)), where its `when` " + (g.showMeets == true ? "holds" : "does not hold, so a viewer who got there by hand would not meet it")
        }
        out.append(goal)
        if g.metAsOpened {
            out.append("the goal is met as it opens: its `when` holds at \(o.value) \(number(g.was)). Nothing is said at that moment, and letting go where a touch took hold judges nothing, "
                + "so the viewer meets it by letting go at \(number(g.was)) after taking hold elsewhere")
        }
        return out
    }

    static func whatIfSaying(_ o: WhatIfTrial.Opening) -> String {
        "the marks below are made while the goal's line \(line(o.goal.asks)) is being said: a drag moves the handle, a release is held unjudged until the line ends, "
            + "and an adjust or an activate is ignored; the line ends after the last mark (or at a {\"lineEnds\": true} mark)"
    }

    static func whatIfNext(_ next: WhatIfTrial.Next?) -> [String] {
        switch next {
        case let .opens(goal, asks, was, after)?:
            ["  after a beat of \(number(after)) s goal \(goal) opens, saying \(line(asks)), with its value at \(number(was))"]
        case .last?:
            ["  this was the last goal: once its line is said, Try one is offered"]
        case nil:
            []
        }
    }

    static func whatIfRelease(_ r: WhatIfTrial.Release, _ o: WhatIfTrial.Opening) -> [String] {
        let name = o.value
        var said = ""
        if let raw = r.raw, let snapped = r.snapped {
            said = abs(raw - snapped) < 0.05 ? "let go at \(name) \(number(snapped))" : "let go at \(name) \(number(raw)), which snaps to \(number(snapped))"
        }
        var out: [String] = []
        switch r.outcome {
        case .met:
            if let caught = r.caught {
                out.append("  \(said); within near of `show`, so it glides on to \(name) \(number(caught)), which meets the goal")
            } else {
                out.append("  \(said): the goal is met")
            }
        case .open:
            var text = "  \(said): the goal stays open; nothing is said and no miss is counted"
            if let near = o.goal.near, let show = o.goal.show, let snapped = r.snapped {
                let away = abs(snapped - show)
                text += "; \(number(away)) from `show` \(number(show)), and near is \(number(near))"
            }
            out.append(text)
        case .unchanged:
            out.append("  \(said): where the touch took hold, so nothing is judged")
        case .ignored:
            out.append("  the touch took nothing or barely moved, so it is ignored and the picture is as it was")
        case let .rested(judged):
            out.append("  \(said): the handle rests there, held unjudged while the goal's line is said; "
                + (judged ? "it is judged once when the line ends" : "it is where the goal opened, so nothing will be judged"))
        }
        if case .met = r.outcome {
            let said = r.said.map(line).joined(separator: ", ")
            if r.plays > 0 { out.append("  plays \(number(r.plays)) s" + (said.isEmpty ? "" : ", saying " + said)) } else if !said.isEmpty { out.append("  says " + said) }
        }
        if !r.changed.isEmpty {
            out.append("  the picture then differs in \(r.changed.count) element\(r.changed.count == 1 ? "" : "s"): " + r.changed.prefix(changedNamed).joined(separator: ", ")
                + (r.changed.count > changedNamed ? ", and \(r.changed.count - changedNamed) more" : ""))
        }
        return out + whatIfNext(r.next)
    }

    static func whatIf(_ n: Int, _ a: WhatIfTrial.Attempt, _ o: WhatIfTrial.Opening) -> [String] {
        var out = ["mark \(n): " + a.what]
        let name = o.value
        if a.closed {
            out.append("  not read: the goal is met already"
                + (o.goal.index + 1 < o.goals ? "; the next goal is goal \(o.goal.index + 1), which a call with goal: \(o.goal.index + 1) opens" : " and it was the last"))
            return out
        }
        switch a.kind {
        case .map:
            if let m = a.map { return out + whatIfMap(m, o) }
        case .showMe:
            guard let s = a.showMe else { break }
            if s.silenced { out.append("  the goal's line was being said, and Show me silences it") }
            if let to = s.to {
                out.append("  \(name) glides from \(number(s.from)) to \(number(to)) in \(number(s.plays)) s"
                    + (s.said.isEmpty ? "" : ", and the line said is " + s.said.map(line).joined(separator: ", ")))
                out.append(s.meets ? "  the goal's `when` holds there, so a viewer who got there by hand would meet it too"
                    : "  the goal's `when` does not hold there: Show me meets the goal, but no release at \(number(to)) would; change `show` or `when`")
                out += whatIfNext(s.next)
            } else {
                out.append("  `show` does not evaluate for this goal, so Show me did nothing; check names the failure")
            }
        case .adjust, .activate:
            if a.ignoredWhileSaid {
                out.append("  ignored: the handle is offered to a screen reader once the goal's line has been said, so it is not adjusted or activated now")
                return out
            }
            if let h = a.handle { out.append("  the handle is \"\(h.label)\" and reads \"\(h.reads)\"") }
            if let v = a.value { out.append("  \(name) is \(number(v))") }
            if let r = a.release { out += whatIfRelease(r, o) } else { out.append("  nothing is checked until the handle is activated") }
        case .drag, .release:
            let each = a.touches.count > 1
            for (k, t) in a.touches.enumerated() {
                let lead = each ? "  touch \(k + 1): " : "  "
                switch t.took {
                case let .handle(id, grabbed, away):
                    out.append(lead + "took \(id), the grabbed point at \(at(grabbed))" + (away > 0 ? "; the touch was \(number(away)) units from its drawn shape" : "; the touch was on its drawn shape"))
                case let .selection(key):
                    out.append(lead + "took an instance of the selection '\(key)', which does not move")
                case let .nothing(nearest, away, outside):
                    if let nearest, let away, let outside {
                        out.append(lead + "took nothing; nearest handle \(nearest) is \(number(away)) units from the touch, "
                            + (outside > 0 ? "\(number(outside)) outside its pad" : "inside its pad but not on a drawn part of it"))
                    } else {
                        out.append(lead + "took nothing; no handle is drawn at this moment to take hold of")
                    }
                case .continued:
                    out.append(lead + "went on from where the finger was held, at \(at(t.from))")
                }
                if t.moves > 0 {
                    let path = t.along.map { "\(number($0.value))" }.joined(separator: ", ")
                    out.append("  \(t.moves) moves from \(at(t.from)); \(name) along the way: " + (path.isEmpty ? "unchanged" : path)
                        + (t.along.count < t.moves ? " (\(t.along.count) of the \(t.moves))" : ""))
                    if let gap = t.largestGap { out.append("  the grabbed point was never more than \(number(gap)) units from where the finger holds the handle") }
                    if !t.held.isEmpty {
                        out.append("  the finger was within 40 units of the pivot at \(t.held.count) move\(t.held.count == 1 ? "" : "s") (\(t.held.prefix(4).map(String.init).joined(separator: ", "))\(t.held.count > 4 ? ", ..." : "")), which holds the value")
                    }
                }
                if let r = t.release {
                    out += whatIfRelease(r, o)
                } else {
                    out.append("  the finger stays down at \(at(t.to)), the handle at \(name) \(t.value.map { (v: Double) in number(v) } ?? "?"); nothing is judged until it lets go")
                }
            }
        }
        out.append(a.met ? "  the goal is met" : "  the goal is not met")
        return out
    }

    static func whatIfMap(_ m: GuidedTrial.DragAttempt.Map, _ o: WhatIfTrial.Opening) -> [String] {
        var out = ["  \(m.handle) follows \(m.value) from \(number(m.lo)) to \(number(m.hi))" + (m.wrap ? ", wrapping" : "") + ", snapping to \(number(m.snap)) (\(m.of) places of rest); "
            + "its grabbed point is its farthest point from the pivot at \(at(m.pivot)); \(m.value) is \(number(m.now))"
            + (m.to.map { ", and Show me goes to \(number($0))" } ?? "")]
        if m.places.count < m.of { out.append("  \(m.places.count) of the \(m.of) places are listed; ask for values to see others") }
        for p in m.places {
            out.append("  \(m.value) \(number(p.value)): the grabbed point at \(at(p.point))" + (p.reads.map { "; reads \"\($0)\"" } ?? ""))
        }
        return out
    }

    static func whatIfLineEnd(_ e: WhatIfTrial.LineEnd, _ o: WhatIfTrial.Opening) -> [String] {
        var out = ["the goal's line ends"]
        if e.held {
            out.append("  a touch still holds the handle, so nothing is judged now; it is judged when it is let go (make {\"release\": true})")
        } else if let r = e.release {
            out.append("  the release held while the line was said is judged once now, as letting go there would be:")
            out += whatIfRelease(r, o).map { "  " + $0 }
        } else {
            out.append("  nothing was let go away from where the goal opened (\(o.value) \(number(o.goal.was))) while the line was said, so nothing is judged and the goal waits for the viewer")
        }
        out.append(e.met ? "  the goal is met" : "  the goal is not met")
        return out
    }

    /// A tap or a stroke, which What if? has nothing to read.
    static func whatIfIgnored(_ n: Int, _ aim: GuidedTrial.Aim) -> [String] {
        let what: String
        switch aim {
        case let .tap(p): what = "tap at \(number(p.x)), \(number(p.y))"
        case let .tapOn(name): what = "tap on \(name)"
        case let .stroke(points): what = "stroke through \(points.count) points"
        case let .strokeOn(names): what = "stroke on " + names.joined(separator: ", ")
        }
        return ["mark \(n): \(what)", "  ignored: What if? has nothing to tap or stroke; a touch that takes the handle is a drag"]
    }
}
#endif
