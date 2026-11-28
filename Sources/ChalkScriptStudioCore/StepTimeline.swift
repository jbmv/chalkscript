#if os(macOS)
import ChalkScript
import Foundation

/// The text `step.show` returns for the step it plays (section 6.6 of the helper protocol): when
/// each line is said and each action runs, in seconds from the step's start, as the studio plays
/// it with the stand-in voice. It is worked out from the step's script and `ReadingTime`, without
/// playing the step.
enum StepTimeline {
    /// The timeline's text and the step's length as played, in seconds.
    struct Result {
        var text: String
        var length: Double
    }

    /// What the voice does with a step's lines, as the player's runner queues them: a line is said
    /// once the lines before it have been heard, and the clock holds at each wait while the voice
    /// is busy.
    private struct Played {
        struct Said {
            var start: Double
            var end: Double
            var line: Line
            var caption: Bool
        }

        /// Each hold of the clock: where it is on the step's clock, how long, and the mark it waits for, if
        /// it is not for a line's end.
        var holds: [(at: Double, length: Double, mark: String?)] = []
        var said: [Said] = []
        var length = 0.0

        /// - Parameter still: Reduce Motion is on, so the clock runs straight to each wait and only
        ///   the lines take time (EXP-11).
        init(_ script: StepScript, still: Bool = false) {
            var offset = 0.0
            var free = 0.0
            for event in script.events {
                let at = still ? 0 : event.time
                let now = at + offset
                switch event.action {
                case let .say(line, caption):
                    let start = max(now, free)
                    free = start + ReadingTime.seconds(line)
                    said.append(Said(start: start, end: free, line: line, caption: caption))
                case .waitForVoice:
                    if free > now + 1e-9 {
                        holds.append((at, free - now, nil))
                        offset += free - now
                    }
                case let .waitForMark(name):
                    // The latest line begun with the mark: the voice reaches it once the lines before are done.
                    guard let s = said.last(where: { $0.line.marks.contains { $0.name == name } }),
                        let mark = s.line.marks.first(where: { $0.name == name })
                    else { continue }
                    let reached = s.start + ReadingTime.seconds(to: mark, in: s.line)
                    if reached > now + 1e-9 {
                        holds.append((at, reached - now, name))
                        offset += reached - now
                    }
                }
            }
            length = max((still ? 0 : script.duration) + offset, free)
        }

        /// The step-clock time whose picture is shown `moment` seconds into the step as played: inside a
        /// hold, the moment just before the wait.
        func clock(atPlayed moment: Double, before wait: Double) -> Double {
            var offset = 0.0
            for h in holds {
                let from = h.at + offset
                if moment < from { break }
                if moment < from + h.length { return max(0, h.at - wait) }
                offset += h.length
            }
            return moment - offset
        }

        /// The played time of step-clock time `t`. An action that starts at a wait begins after
        /// its hold; one that ends there ends before it.
        func played(_ t: Double, starting: Bool) -> Double {
            var shifted = t
            for h in holds where starting ? h.at <= t + 1e-9 : h.at < t - 1e-9 { shifted += h.length }
            return shifted
        }
    }

    /// The step-clock time that the picture `moment` seconds into step `k` as played shows, in the
    /// seconds `DocumentExplainer.values(step:at:)` takes.
    static func clock(_ explainer: DocumentExplainer, step k: Int, atPlayed moment: Double) -> Double {
        Played(explainer.script(for: k)).clock(atPlayed: moment, before: DocumentExplainer.heldBeforeWait)
    }

    /// With `reduceMotion`, the step as a player with Reduce Motion on plays it (EXP-11).
    static func make(_ explainer: DocumentExplainer, step k: Int, reduceMotion: Bool = false) -> Result {
        if reduceMotion { return still(explainer, step: k) }
        let step = explainer.resolved.steps[k]
        let played = Played(explainer.script(for: k))
        let changes = explainer.valueChanges(step: k)
        var rows: [(time: Double, text: String)] = []
        func add(_ time: Double, _ text: String) { rows.append((time, text)) }

        // The lines the script says, matched in order to the resolved lines that name their action.
        let lines = step.lines.filter { $0.spoken || $0.caption }
        var said: [(line: ResolvedLine, said: Played.Said)] = []
        for (line, s) in zip(lines, played.said) where line.entry.entry == s.line.key { said.append((line, s)) }
        var inIterations = Set<String>()
        func collectSays(_ actions: [ResolvedAction]) {
            for a in actions {
                for it in a.iterations {
                    for x in it.actions where x.verb == "say" { inIterations.insert(x.path) }
                    collectSays(it.actions)
                }
            }
        }
        collectSays(step.actions)
        var counted: [String: [Played.Said]] = [:]
        for (line, s) in said {
            guard let path = line.action else {
                add(s.start, lineText(s, who: "line"))
                continue
            }
            if inIterations.contains(path) {
                counted[path, default: []].append(s)
            } else {
                add(s.start, lineText(s, who: name(of: path)))
            }
        }
        // When the voice reaches each mark; a mark in two lines is the later line's, as a wait for it is.
        var markTimes: [String: Double] = [:]
        for (_, s) in said {
            for m in s.line.marks {
                let at = s.start + ReadingTime.seconds(to: m, in: s.line)
                markTimes[m.name] = at
                add(at, "\(f(at)) mark @\(m.name) (estimated)")
            }
        }

        // The actions whose wait for the voice is at each moment the clock holds: what the hold's row and the
        // rows after it name as its cause.
        var waiters: [(at: Double, action: String, mark: String?)] = []
        for a in step.actions where a.waitsForVoice || a.waitsForMark != nil {
            if a.verb == "each" {
                waiters += a.iterations.map { ($0.start, a.name, nil) }
            } else {
                waiters.append((a.start, a.name, a.waitsForVoice ? nil : a.waitsForMark))
            }
        }
        func causes(_ hold: (at: Double, length: Double, mark: String?)) -> [String] {
            var names: [String] = []
            for w in waiters where abs(w.at - hold.at) < 1e-6 && w.mark == hold.mark && !names.contains(w.action) { names.append(w.action) }
            return names
        }
        /// A row's note when holds for the voice have moved the start of action `a`: the time it was written
        /// for, and the actions whose waits moved it. An action that waits is moved by its own wait, which its
        /// row says; only the holds before that are the cause.
        func moved(_ a: ResolvedAction) -> String {
            let waits = a.waitsForVoice || a.waitsForMark != nil
            let own = waits && a.verb != "each"
            let holds = played.holds.filter { $0.at <= a.start + 1e-9 && !(own && abs($0.at - a.start) < 1e-6) }
            guard !holds.isEmpty, a.verb != "each" || !a.waitsForVoice else { return "" }
            var names: [String] = []
            for name in holds.flatMap(causes) where !names.contains(name) { names.append(name) }
            let after = (holds.count == 1 ? "after the hold" : "after the holds") + (names.isEmpty ? "" : " at " + names.joined(separator: " and "))
            return "; written for \(f(a.start)) s, \(after)"
        }

        let iterationStarts = Set(step.actions.filter { $0.verb == "each" }.flatMap { $0.iterations.map { millis($0.start) } })
        for (k, h) in played.holds.enumerated() where h.at == 0 || !iterationStarts.contains(millis(h.at)) {
            // Holds are in the order they happen, so each begins after those before it.
            let at = h.at + played.holds[..<k].reduce(0) { $0 + $1.length }
            let names = causes(h)
            let by = names.isEmpty ? "" : names.count == 1 ? ", at \(names[0])'s wait" : ", at the waits of " + names.joined(separator: " and ")
            add(at, "\(f(at))-\(f(at + h.length)) held for " + (h.mark.map { "@\($0)" } ?? "the voice") + by)
        }

        // The camera's lead, which moves the camera to the step's shot before the step's own timeline
        // (section 12.5), or the cut that replaces it, and where the shot follows a value, what it follows.
        let following = explainer.cameraFollowing(step: k)
        if step.lead > 0 || step.cuts {
            // A move that changes the tilt is a tilt, and one seen in space says where the camera stands (section 6.6).
            let space = spaceMove(explainer, step: k, from: step.lead > 0 ? explainer.cameraMoves(step: k).first?.lowerBound ?? 0 : 0, to: step.lead)
            let verb = space?.tilts == true ? "tilts to " : "moves to "
            var row = (step.cuts ? "0 camera cuts to " : "0-\(f(step.lead)) camera \(verb)") + (step.shot ?? "the whole drawing")
            if let following {
                row += ", framed at \(following.value) \(Canonical.number(following.from))"
            } else if explainer.resolved.camera, !changes.isEmpty {
                row += ", framed over " + changes.map { "\($0.name) \(Canonical.number($0.from)) to \(Canonical.number($0.to))" }.joined(separator: ", ")
            }
            add(0, row + (space?.text ?? ""))
        }

        for a in step.actions where a.verb != "say" {
            let start = played.played(a.start, starting: true)
            let end = played.played(a.end, starting: false)
            // A `frame` is a camera move within the step, given a row as the lead is.
            if a.verb == "frame" {
                add(start, frameText(a, start: start, end: end, camera: explainer.resolved.camera, changes, space: spaceMove(explainer, step: k, from: a.start, to: a.end))
                    + waitText(a, start: start, marks: markTimes) + moved(a))
                continue
            }
            guard a.verb == "each" else {
                add(start, actionText(a, played, changes, marks: markTimes) + moved(a))
                if let following, a.value == following.value, abs(a.start - following.start) < 1e-9 {
                    add(start, cameraText(following, start: start, end: end))
                }
                continue
            }
            var head = "\(f(start))-\(f(end)) \(a.name) each \(targets(a.targets)), \(a.iterations.count) times"
            if a.waitsForVoice { head += ", each waiting for the voice" }
            head += moved(a)
            add(start, head)
            var empty: [Int] = []
            func flush(until next: Double) {
                guard let first = empty.first, let last = empty.last else { return }
                let from = played.played(a.iterations[first].start, starting: true)
                let span = first == last ? "\(first)" : "\(first)-\(last)"
                add(start, "  \(f(from))-\(f(next)) [\(span)] nothing: every when is false")
                empty = []
            }
            for it in a.iterations {
                let said = it.actions.filter { $0.verb == "say" }.compactMap { x -> String? in
                    guard let s = counted[x.path]?.first else { return nil }
                    counted[x.path]?.removeFirst()
                    return countText(s, who: x.name)
                }
                let parts = it.actions.filter { $0.verb != "say" }.map { actionText($0, played, changes, marks: markTimes) }
                if it.actions.isEmpty {
                    empty.append(it.index)
                    continue
                }
                let at = played.played(it.start, starting: true)
                flush(until: at)
                let held = it.start > 0 ? played.holds.first { abs($0.at - it.start) < 1e-6 }?.length : nil
                let hold = held.map { "held \(f($0)) for the voice; " } ?? ""
                add(start, "  \(f(at)) [\(it.index)] " + hold + (said + parts).joined(separator: "; "))
            }
            flush(until: end)
        }

        // Rows at one moment keep the order they were added in; an `each`'s rows follow its own.
        let ordered = rows.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element.text)
        var head = "step \(step.name) (\(k + 1) of \(explainer.stepCount))"
        let problem = explainer.problem.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        if !problem.isEmpty { head += ", " + problem }
        head += ": \(f(played.length)) s as played"
        if abs(played.length - step.duration) > 0.05 {
            head += played.holds.isEmpty
                ? ", \(f(step.duration)) s on its own clock; the step ends when its last line has been said"
                : ", \(f(step.duration)) s on its own clock, which stops while held for the voice"
        }
        head += "; ends of lines estimated"
        return Result(text: ([head] + ordered).joined(separator: "\n"), length: played.length)
    }

    /// The step with Reduce Motion on: its finished picture is shown from the start, so the rows
    /// are the lines, which alone take time, then what the picture holds instead of each motion.
    private static func still(_ explainer: DocumentExplainer, step k: Int) -> Result {
        let step = explainer.resolved.steps[k]
        let played = Played(explainer.script(for: k), still: true)
        var rows: [String] = []
        let lines = step.lines.filter { $0.spoken || $0.caption }
        for (line, s) in zip(lines, played.said) where line.entry.entry == s.line.key {
            rows.append(lineText(s, who: line.action.map(name(of:)) ?? "line"))
        }
        let shown = step.actions.filter { $0.verb != "say" && $0.verb != "frame" && $0.value == nil }.map(\.name)
        if !shown.isEmpty { rows.append("0 shown finished: " + shown.joined(separator: ", ")) }
        // A value changed more than once is drawn at the end of its last change.
        var last: [ValueChange] = []
        for c in explainer.valueChanges(step: k) {
            last.removeAll { $0.name == c.name }
            last.append(c)
        }
        for c in last {
            rows.append("0 \(name(of: c.path)) set \(c.name) at \(Canonical.number(c.to)), the end of its change; "
                + (c.follows.isEmpty ? "follows nothing" : "follows: " + c.follows.joined(separator: ", ")))
        }
        // The camera cuts to where the step ends: its shot, or the shot of its last `frame`.
        let camera = explainer.cameraReport(step: k, at: .infinity, areaRatio: 1)
        if let view = camera.view {
            var row = "0 camera is on " + (camera.shot ?? "the whole drawing")
            if let value = camera.follows, let following = explainer.cameraFollowing(step: k) {
                row += ", framed at \(value) \(Canonical.number(following.to))"
            }
            row += ": view \(Int(view.width.rounded())) by \(Int(view.height.rounded())), with no move"
            if let s = camera.space {
                row += "; tilt \(g(s.tilt)), facing \(g(s.facing)), stands at \(place(s.eye))\(above(s))"
            }
            rows.append(row)
        }
        var head = "step \(step.name) (\(k + 1) of \(explainer.stepCount))"
        let problem = explainer.problem.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        if !problem.isEmpty { head += ", " + problem }
        head += ": with Reduce Motion, \(f(played.length)) s, the time its lines take; "
            + "the finished picture is shown from the start and nothing moves; ends of lines estimated"
        return Result(text: ([head] + rows).joined(separator: "\n"), length: played.length)
    }

    private static func actionText(_ a: ResolvedAction, _ played: Played, _ changes: [ValueChange], marks: [String: Double]) -> String {
        let start = played.played(a.start, starting: true)
        let end = played.played(a.end, starting: false)
        var row = "\(f(start))" + (end > start ? "-\(f(end))" : "") + " \(a.name) \(a.verb)"
        // A set of a value: the value, its range and curve, and the elements that follow it.
        if let name = a.value, let c = changes.first(where: { $0.path == a.path && abs($0.start - a.start) < 1e-9 }) {
            row += " \(name) \(Canonical.number(c.from)) to \(Canonical.number(c.to)), \(c.ease)"
            row += c.follows.isEmpty ? "; follows nothing" : "; follows: " + c.follows.joined(separator: ", ")
            return row
        }
        if !a.targets.isEmpty { row += " " + targets(a.targets) }
        if a.stagger > 0 { row += ", one every \(f(a.stagger))" }
        if let text = a.text, ["tag", "set", "appear"].contains(a.verb) { row += " " + quoted(text.shown) }
        return row + waitText(a, start: start, marks: marks)
    }

    /// The end of the row of an action that waits for a mark: the mark, and how long after the voice reaches it the
    /// action starts where that is a tenth of a second or more, since a wait for a mark does not shorten what the
    /// action is chained after. Empty for an action that waits for no mark.
    private static func waitText(_ a: ResolvedAction, start: Double, marks: [String: Double]) -> String {
        guard let mark = a.waitsForMark else { return "" }
        if a.waitsForVoice { return ", waits for the voice, as no line has @\(mark)" }
        var text = ", waits for @\(mark)"
        if let reached = marks[mark], start - reached >= 0.05 { text += ", \(f(start - reached)) s after it" }
        return text
    }

    /// The row of a `frame`: the camera moving, or cutting, to its shot, with the action's name, and the
    /// changes its shot is framed over, as the lead's row gives them.
    private static func frameText(
        _ a: ResolvedAction, start: Double, end: Double, camera: Bool, _ changes: [ValueChange], space: (tilts: Bool, text: String)?
    ) -> String {
        let shot = a.shot ?? "the whole drawing"
        guard camera else { return "\(f(start))" + (end > start ? "-\(f(end))" : "") + " \(a.name) frame \(shot); this layout has no camera, so nothing moves" }
        let verb = space?.tilts == true ? "tilts to" : "moves to"
        var row = end > start ? "\(f(start))-\(f(end)) camera \(verb) \(shot)" : "\(f(start)) camera cuts to \(shot)"
        if !changes.isEmpty {
            row += ", framed over " + changes.map { "\($0.name) \(Canonical.number($0.from)) to \(Canonical.number($0.to))" }.joined(separator: ", ")
        }
        return row + (space?.text ?? "") + " (\(a.name))"
    }

    /// For a camera move seen in space, from the step's clock `from` to `to`: whether it changes the tilt,
    /// and the text that gives the tilt, the way the camera faces and where it stands at each end (section
    /// 6.6 of the helper protocol). Nil where neither end is tilted or on a plane.
    private static func spaceMove(_ explainer: DocumentExplainer, step: Int, from: Double, to: Double) -> (tilts: Bool, text: String)? {
        guard let a = explainer.spaceCamera(step: step, at: from), let b = explainer.spaceCamera(step: step, at: to),
              a.tilt != 0 || b.tilt != 0 || a.plane != nil || b.plane != nil else { return nil }
        let tilts = abs(a.tilt - b.tilt) > 1e-9
        let tilt = tilts ? "tilt \(g(a.tilt)) to \(g(b.tilt))" : "tilt \(g(b.tilt))"
        let stands = a.eye == b.eye ? "stands at \(place(b.eye))" : "stands at \(place(a.eye)) to \(place(b.eye))"
        return (tilts, " (\(tilt), facing \(g(b.facing))); \(stands)\(above(b))")
    }

    /// Where a shot that says where its camera stands (`from`) puts it, on the ground, after the eye's place; empty where it does not.
    private static func above(_ c: SpaceCamera) -> String {
        guard let from = c.from else { return "" }
        return ", above its from \(g(Double(from.x))), \(g(Double(from.y)))"
    }

    private static func g(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10) }

    /// A point of space as the timeline writes it: its place on the ground and its height.
    static func place(_ v: Vec3) -> String { "\(g(v.x)), \(g(v.y)), \(g(v.z)) high" }

    /// The row of a camera that follows a value: the span of the change, and how far the view goes.
    private static func cameraText(_ c: DocumentExplainer.CameraFollowing, start: Double, end: Double) -> String {
        func size(_ r: CGRect) -> String { "\(Int(r.width.rounded())) by \(Int(r.height.rounded()))" }
        let ratio = c.lastView.width / max(c.firstView.width, 1e-9)
        let zoom = ratio >= 1 ? "zooming out \(f(ratio)) times" : "zooming in \(f(1 / ratio)) times"
        return "\(f(start))-\(f(end)) camera follows \(c.value) in \(c.shot): view \(size(c.firstView)) to \(size(c.lastView)) at the end, \(zoom)"
    }

    private static func lineText(_ s: Played.Said, who: String) -> String {
        guard let spoken = s.line.spoken else { return "\(f(s.start)) \(who) shows \(quoted(s.line.display)), not said" }
        return "\(f(s.start))-\(f(s.end)) \(who) says \(quoted(spoken))" + (s.caption ? "" : ", not captioned")
    }

    /// A line said in an `each`'s iteration, whose row already gives its start.
    private static func countText(_ s: Played.Said, who: String) -> String {
        guard let spoken = s.line.spoken else { return "\(who) shows \(quoted(s.line.display)), not said" }
        return "\(who) says \(quoted(spoken)) \(f(s.start))-\(f(s.end))"
    }

    /// The action's name: the last part of its pointer.
    private static func name(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// The targets as names with their runs of indices: `nums[0-11]`, `dot[1,4]`.
    private static func targets(_ instances: [DocumentInstance]) -> String {
        var groups: [(name: String, indices: [Int])] = []
        for t in instances {
            var key = t.element
            switch t.part {
            case let .run(r)?: key += "." + r
            case .cross?: key += ".cross"
            case nil: break
            }
            if groups.last?.name == key, let i = t.index {
                groups[groups.count - 1].indices.append(i)
            } else {
                groups.append((key, t.index.map { [$0] } ?? []))
            }
        }
        return groups.map { g -> String in
            switch g.indices.count {
            case 0: return g.name
            case 1: return "\(g.name)[\(g.indices[0])]"
            default:
                let run = zip(g.indices, g.indices.dropFirst()).allSatisfy { $1 == $0 + 1 }
                return run ? "\(g.name)[\(g.indices[0])-\(g.indices[g.indices.count - 1])]" : "\(g.name)[" + g.indices.map(String.init).joined(separator: ",") + "]"
            }
        }.joined(separator: " + ")
    }

    private static func quoted(_ text: String) -> String { "\"" + text + "\"" }

    private static func millis(_ t: Double) -> Int { Int((t * 1000).rounded()) }

    /// Seconds to a tenth, without a trailing zero.
    private static func f(_ t: Double) -> String {
        let r = (t * 10).rounded() / 10
        return r == r.rounded() ? String(format: "%.0f", r) : String(format: "%.1f", r)
    }
}
#endif
