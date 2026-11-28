import CoreGraphics
import Foundation
import SwiftUI

// The draw order of a document's instances, and the warning where no layer can keep it (sections 9.1 and 9.6
// of the format's reference).


extension DocumentFilm {
    /// The `z` each group instance that gives none is drawn at (section 9.6): the highest of its
    /// members' own `z`, so that an instance outside the group whose `z` is below a member's is drawn
    /// below the group, and the members' order holds against everything outside. A group that gives
    /// a `z` is not in the result, and nor is one whose members cannot be found, which the film
    /// refuses where it reads them.
    static func groupLayers(_ drawn: [DrawnInstance], resolver r: Resolver) -> [DocumentInstance: Double] {
        var z: [DocumentInstance: Double] = [:]
        for d in drawn { z[d.instance] = d.z }
        var out: [DocumentInstance: Double] = [:]
        for d in drawn {
            guard case .group = d.shape, r.root["elements"]?[d.instance.element]?["z"] == nil,
                  let members = try? r.members(of: d.instance) else { continue }
            let highest = members.compactMap { z[$0] }.max()
            if let highest { out[d.instance] = highest }
        }
        return out
    }
}

extension DocumentExplainer {
    /// An `order` warning for each instance outside a group that overlaps, as drawn, a member of it that
    /// its own `z` would put on the other side of it (section 9.6): a group is one layer, so no `z` of
    /// the group keeps both orders. Judged at the picture before the first step, at each step's still and
    /// at the checked values of each change (section 9.7), on what is filled and stroked and not on the
    /// boxes round it, for the instances on one plane.
    func checkOrder() -> [DocumentFinding] {
        let instances = film.painter.instances
        let groups = film.painter.groups
        guard !groups.isEmpty else { return [] }
        var groupOf: [Int: Int] = [:]
        for (g, members) in groups { for m in members { groupOf[m] = g } }
        let space = film.painter.space
        func plane(_ k: Int) -> String? { space?.plane(ofElement: instances[k].instance.element) }
        // Each instance outside every group, against each member of a group whose order it
        // disagrees with: the `z` puts it on one side of the member, and the draw order on the other.
        var disputes: [(group: Int, member: Int, outside: Int)] = []
        for (g, members) in groups.sorted(by: { $0.key < $1.key }) {
            for m in members {
                for x in instances.indices where groupOf[x] == nil && x != g && !members.contains(x) {
                    if case .group = instances[x].shape { continue }
                    guard plane(x) == plane(m), instances[x].z != instances[m].z else { continue }
                    if (instances[x].z < instances[m].z) != (x < g) { disputes.append((g, m, x)) }
                }
            }
        }
        guard !disputes.isEmpty else { return [] }
        func n(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10) }
        var out: [DocumentFinding] = []
        var seen = Set<String>()
        func look(_ scene: Scene, _ moment: String, time: Double?) {
            for d in disputes {
                let g = instances[d.group], m = instances[d.member], x = instances[d.outside]
                let key = "\(g.instance.element) \(m.instance.element) \(x.instance.element)"
                guard !seen.contains(key), DrawnArea.overlap(m.id, x.id, in: scene) else { continue }
                seen.insert(key)
                let below = x.z < m.z
                var f = DocumentFinding(
                    .warning, .order, DocumentPath.join("/elements", g.instance.element), values: problem,
                    "\(moment), \(x.id) (z \(n(x.z))) overlaps \(m.id) (z \(n(m.z))), a member of \(g.instance.element), which is drawn as one layer at z \(n(g.layer)), so \(x.id) is drawn \(below ? "over" : "under") \(m.id) where its z puts it \(below ? "under" : "over") it; no z of \(g.instance.element) keeps both orders, so take \(m.id) or \(x.id) out of the group, or change their z")
                f.time = time
                out.append(f)
            }
        }
        look(still(after: -1), "before the first step", time: nil)
        for (k, step) in resolved.steps.enumerated() {
            look(still(after: k), "in step \(step.name)", time: step.duration)
            let spans = film.valueTracks[k].map(ChangeSpan.init)
            for values in ChangeSpan.samples(carried: film.carriedValues[k], initial: film.carriedValues[0], spans) {
                let at = values.keys.sorted().map { "\($0) \(Canonical.number(values[$0]!))" }.joined(separator: ", ")
                look(film.scene(film.stills[k], values: values, camera: nil), "in step \(step.name) with \(at)", time: nil)
            }
        }
        return out
    }
}

/// What a scene element covers as drawn, in the drawing's units: the area a shape fills and the stroke
/// it is drawn with, the stroke of a line, arrow or outline, the rectangle of a piece, and the box a text
/// is set in. Used to tell whether two instances overlap where they are drawn and not only where their
/// boxes do.
enum DrawnArea {
    /// The areas drawn for element `id` of `scene`, moved by every transform it is drawn through; none
    /// where it is not drawn or fully transparent.
    static func of(_ id: String, in scene: Scene) -> [Path] {
        var out: [Path] = []
        func walk(_ elements: [SceneElement], _ parent: CGAffineTransform, _ opacity: Double) {
            for e in elements {
                let t = e.transform.concatenating(parent)
                let o = opacity * e.opacity
                guard o > 0 else { continue }
                if case let .group(children) = e.kind {
                    walk(children, t, o)
                } else if e.id == id, e.isVisible {
                    out += paths(e).map { $0.applying(t) }
                }
            }
        }
        walk(scene.elements, .identity, 1)
        return out
    }

    /// Whether anything drawn for `a` and for `b` covers the same area, by more than half a unit each way.
    static func overlap(_ a: String, _ b: String, in scene: Scene) -> Bool {
        let first = of(a, in: scene)
        let second = of(b, in: scene)
        for p in first {
            for q in second where p.boundingRect.intersects(q.boundingRect) {
                let shared = p.intersection(q).boundingRect
                if !shared.isNull && shared.width >= 0.5 && shared.height >= 0.5 { return true }
            }
        }
        return false
    }

    /// The areas of `e` in its own units.
    static func paths(_ e: SceneElement) -> [Path] {
        func stroked(_ path: Path, _ width: CGFloat, dash: [CGFloat] = []) -> Path {
            path.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
        }
        func line(_ points: [CGPoint]) -> Path {
            var p = Path()
            p.addLines(points)
            return p
        }
        func box(_ text: String, at: CGPoint, size: Double, display: Bool, anchor: String) -> [Path] {
            let r = TextExtent.box(text, at: at, size: size, display: display, anchor: anchor)
            return r.isEmpty ? [] : [Path(r)]
        }
        switch e.kind {
        case let .shape(outline, paint):
            let path = StageDrawing.path(outline)
            var out: [Path] = []
            if paint.fill != nil { out.append(path) }
            if paint.stroke != nil, paint.progress > 0 {
                out.append(stroked(path.trimmedPath(from: 0, to: min(1, paint.progress)), paint.width, dash: paint.dash))
            }
            return out
        case let .arrow(points, progress, _):
            let width = e.strokeWidth ?? Components.tradeWidth
            var out = [stroked(line(Components.partial(points, progress)), width)]
            if progress >= 1 {
                out.append(stroked(line(Components.arrowHead(endingPath: points, scale: Components.arrowHeadScale(forWidth: width))), width))
            }
            return out
        case let .divider(from, to): return [stroked(line([from, to]), Components.dividerWidth, dash: Components.dividerDash)]
        case let .rule(from, to): return [stroked(line([from, to]), Components.ruleWidth)]
        case let .crossOut(from, to, progress):
            return [stroked(line(Components.partial([from, to], progress)), e.strokeWidth ?? Components.pencilWidth)]
        case let .ten(r, _), let .one(r, _), let .stick(r, _), let .circle(r, _): return [Path(roundedRect: r, cornerRadius: Components.pieceCorner)]
        case let .numberTag(_, r, _), let .hueTag(_, r, _, _): return [Path(r)]
        case let .box(r, progress, _), let .hint(r, progress):
            return progress > 0 ? [stroked(Path(r).trimmedPath(from: 0, to: min(1, progress)), e.strokeWidth ?? Components.pencilWidth)] : []
        case let .target(r): return [stroked(Path(r), e.strokeWidth ?? Components.targetWidth)]
        case let .words(text, set):
            let anchor = set.anchor == .leading ? "start" : set.anchor == .trailing ? "end" : "middle"
            return box(text, at: set.at, size: set.size, display: set.display, anchor: anchor)
        case let .label(text, at): return box(text, at: at, size: Components.labelSize, display: false, anchor: "start")
        case let .total(text, at, _): return box(text, at: at, size: Components.totalSize, display: true, anchor: "middle")
        case let .equation(equation): return box(equation.text, at: equation.center, size: equation.size, display: true, anchor: "middle")
        default: return []
        }
    }
}
