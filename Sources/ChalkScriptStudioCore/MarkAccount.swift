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
                if let gap = t.largestGap { out.append("  the grabbed point was never more than \(number(gap)) units from the finger") }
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
}
#endif
