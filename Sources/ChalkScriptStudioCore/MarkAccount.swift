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

    static func box(_ r: CGRect) -> String {
        [r.minX, r.minY, r.width, r.height].map { number($0) }.joined(separator: " ")
    }

    static func problem(_ values: [String: DocumentValue]) -> String {
        values.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }.joined(separator: ", ")
    }

    static func line(_ line: Line) -> String { "\"" + line.display + "\"" }

    static func opening(_ o: GuidedTrial.Opening, in document: String) -> [String] {
        var out = ["step \(o.step) of \(document), on \(problem(o.problem)), at visit \(o.visit)"
            + (o.visit > o.firstVisit ? " (the viewer first does it at visit \(o.firstVisit))" : "")
            + (o.earlier.isEmpty ? "" : "; steps done right before it: \(o.earlier.joined(separator: ", "))")]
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
        switch a.outcome {
        case let .took(ids):
            out.append("  took \(ids.joined(separator: ", ")); \(a.takenInAll) of \(need) taken")
        case let .missed(kind, said):
            out.append("  missed as '\(kind)'; the note says \(line(said)); \(a.takenInAll) of \(need) taken")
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
}
#endif
