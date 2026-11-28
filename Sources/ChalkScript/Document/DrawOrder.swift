import CoreGraphics
import Foundation
import SwiftUI

// The draw order of a document's instances and the `order` warnings (sections 9.1, 9.6 and 9.7 of the
// format's reference).

extension DocumentFilm {
    /// The `z` each group instance that gives none is drawn at (section 9.6): the highest of its members'.
    /// A group that gives a `z` is not in the result, and nor is one whose members cannot be found, which
    /// the film refuses where it reads them.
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

    /// One instance as drawn: its geometry and state, and the `z` it is ordered by.
    static func drawn(_ inst: DocumentInstance, _ r: Resolver, _ roles: DocumentRoles) throws(EvalFailure) -> DrawnInstance {
        let z = try r.number(DocumentPath.join("/elements", inst.element, "z"), locals: try r.instanceLocals(inst), default: 0, what: "z")
        var built = try instance(inst, r, roles)
        built.z = z
        built.layer = z
        built.givesZ = r.root["elements"]?[inst.element]?["z"] != nil
        return built
    }
}

extension DocumentExplainer {
    /// The `order` warnings: an instance outside a group that overlaps, as drawn, a member its own `z` would
    /// put on the other side of it, and two overlapping instances that change places between two checked
    /// values of a change. Overlap is judged on what is drawn, not on boxes, and only between instances on
    /// one plane.
    func checkOrder() -> [DocumentFinding] {
        let groups = film.painter.groups
        let ordered = film.painter.ordered
        guard !groups.isEmpty || ordered else { return [] }
        let base = film.painter.instances
        var groupOf: [Int: Int] = [:]
        for (g, members) in groups { for m in members { groupOf[m] = g } }
        let space = film.painter.space
        func n(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10) }

        struct Moment {
            var scene: Scene
            var instances: [DrawnInstance]
            /// Where each instance stands in the draw order.
            var position: [Int]
        }
        func moment(_ looks: [InstanceLook], _ values: [String: Double]) -> Moment {
            let instances = film.follow?.adjusted(looks, at: values).instances ?? base
            var position = Array(instances.indices)
            if ordered {
                for (rank, k) in film.painter.drawOrder(instances).all.enumerated() { position[k] = rank }
            }
            return Moment(scene: film.scene(looks, values: values, camera: nil), instances: instances, position: position)
        }
        func plane(_ m: Moment, _ k: Int) -> String? { space?.plane(ofElement: m.instances[k].instance.element) }

        /// The instances outside every group whose `z` puts them on one side of a group's member and whose
        /// draw order puts them on the other.
        func disputes(_ m: Moment) -> [(group: Int, member: Int, outside: Int)] {
            var out: [(group: Int, member: Int, outside: Int)] = []
            for (g, members) in groups.sorted(by: { $0.key < $1.key }) {
                for member in members {
                    for x in m.instances.indices where groupOf[x] == nil && x != g {
                        if case .group = m.instances[x].shape { continue }
                        guard plane(m, x) == plane(m, member), m.instances[x].z != m.instances[member].z else { continue }
                        if (m.instances[x].z < m.instances[member].z) != (m.position[x] < m.position[g]) { out.append((g, member, x)) }
                    }
                }
            }
            return out
        }

        var out: [DocumentFinding] = []
        var seen = Set<String>()
        let fixed = ordered ? nil : disputes(moment(film.carried[0], film.carriedValues[0]))
        if let fixed, fixed.isEmpty { return [] }
        func look(_ m: Moment, _ place: String, time: Double?) {
            for d in fixed ?? disputes(m) {
                let g = m.instances[d.group], member = m.instances[d.member], x = m.instances[d.outside]
                let key = "\(g.instance.element) \(member.instance.element) \(x.instance.element)"
                guard !seen.contains(key), DrawnArea.overlap(member.id, x.id, in: m.scene) else { continue }
                seen.insert(key)
                let below = x.z < member.z
                var f = DocumentFinding(
                    .warning, .order, DocumentPath.join("/elements", g.instance.element), values: problem,
                    "\(place), \(x.id) (z \(n(x.z))) overlaps \(member.id) (z \(n(member.z))), a member of \(g.instance.element), which is drawn as one layer at z \(n(g.layer)), so \(x.id) is drawn \(below ? "over" : "under") \(member.id) where its z puts it \(below ? "under" : "over") it; no z of \(g.instance.element) keeps both orders, so take \(member.id) or \(x.id) out of the group, or change their z")
                f.time = time
                out.append(f)
            }
        }

        /// Whether `a` and `b` are ordered against each other directly: both outside every group, or both
        /// members of one group.
        func peers(_ a: Int, _ b: Int) -> Bool { groupOf[a] == groupOf[b] }
        func swaps(_ before: Moment, _ after: Moment, step: String, values: [String: Double], time: Double) {
            guard ordered, before.position != after.position else { return }
            let at = values.keys.sorted().map { "\($0) \(Canonical.number(values[$0]!))" }.joined(separator: ", ")
            for a in before.instances.indices {
                for b in before.instances.indices where a < b && peers(a, b) {
                    guard (before.position[a] < before.position[b]) != (after.position[a] < after.position[b]) else { continue }
                    let first = before.instances[a], second = before.instances[b]
                    let key = "swap \(step) \(first.instance.element) \(second.instance.element)"
                    guard !seen.contains(key), plane(before, a) == plane(before, b) else { continue }
                    let ida = after.instances[a].id, idb = after.instances[b].id
                    guard DrawnArea.overlap(ida, idb, in: before.scene) || DrawnArea.overlap(ida, idb, in: after.scene) else { continue }
                    seen.insert(key)
                    let over = after.position[a] > after.position[b] ? first : second
                    let under = after.position[a] > after.position[b] ? second : first
                    let changed = before.instances[a].z == after.instances[a].z && before.instances[b].z != after.instances[b].z ? second : first
                    var f = DocumentFinding(
                        .warning, .order, DocumentPath.join("/elements", changed.instance.element) + (changed.givesZ ? "/z" : ""), values: problem,
                        "in step \(step), with \(at), \(first.id) and \(second.id) overlap as they change places in the draw order, so \(over.id) is drawn over \(under.id) from there and the picture jumps; change z where they do not overlap")
                    f.time = time
                    out.append(f)
                }
            }
        }

        look(moment(film.carried[0], film.carriedValues[0]), "before the first step", time: nil)
        for (k, step) in resolved.steps.enumerated() {
            look(moment(film.stills[k], film.stillValues[k]), "in step \(step.name)", time: step.duration)
            let spans = film.valueTracks[k].map(ChangeSpan.init)
            for run in ChangeSpan.runs(carried: film.carriedValues[k], spans) {
                var previous: Moment?
                for (values, time) in run {
                    let m = moment(film.stills[k], values)
                    let at = values.keys.sorted().map { "\($0) \(Canonical.number(values[$0]!))" }.joined(separator: ", ")
                    look(m, "in step \(step.name) with \(at)", time: time)
                    if let previous { swaps(previous, m, step: step.name, values: values, time: time) }
                    previous = m
                }
            }
        }
        return out
    }
}

/// What a scene element covers as drawn, in the drawing's units: the area a shape fills and its stroke, the
/// stroke of a line, arrow or outline, the rectangle of a piece, and the box a text is set in.
enum DrawnArea {
    /// The areas drawn for element `id` of `scene`, or for the members of the group `id`, moved by every
    /// transform they are drawn through; none where it is not drawn or fully transparent.
    static func of(_ id: String, in scene: Scene) -> [Path] {
        var out: [Path] = []
        func walk(_ elements: [SceneElement], _ parent: CGAffineTransform, _ opacity: Double, whole: Bool) {
            for e in elements {
                let t = e.transform.concatenating(parent)
                let o = opacity * e.opacity
                guard o > 0 else { continue }
                if case let .group(children) = e.kind {
                    walk(children, t, o, whole: whole || e.id == id)
                } else if whole || e.id == id, e.isVisible {
                    out += paths(e).map { $0.applying(t) }
                }
            }
        }
        walk(scene.elements, .identity, 1, whole: false)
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
