import CoreGraphics
import Foundation

/// What a reader judges a handle by: a drag act's (section 15.9) or What if?'s (section 15.6).
struct HandleJudging {
    /// How a finding names what it judges: "step hour", or "What if?".
    var label: String
    /// The JSON Pointer of the act or of `whatIf`.
    var path: String
    /// The `vars` value the handle follows.
    var value: String
    /// The act or What if?, for its `wrap`, `reads` and `misses`.
    var object: JSONObject
    var lo: Double
    var hi: Double
    var snap: Double
    var pad: Double
    var wraps: Bool
    /// The value the handle starts at, which it is judged as drawn at.
    var x0: Double
    var handles: [DocumentInstance]
    /// The changing values as they stand where the handle is taken hold of.
    var standing: [String: Double] = [:]
    /// Whether places of rest nearer than a finger's width are found (a drag's; in What if? a number shown tells the
    /// viewer where the handle is, and `near` widens a goal).
    var spacing = true
    /// Other changing values to draw the handle with, where the drawing is not as the document starts (What if?'s
    /// opening has set them).
    var drawnWith: [String: Double] = [:]
}

extension ExplainerDocument {
    /// The findings for one handle that a drag act and What if? share: the drawing at the ends of the range,
    /// the capsule a touch takes hold by, what `reads` says, and whether a drag could move it at all and whether
    /// what follows it can be shown at a place between two places of rest (sections 15.6 and 15.10).
    func judgeHandles(
        _ j: HandleJudging, g: Resolver, roles: DocumentRoles, scale: Double, area: CGSize?, values: [String: DocumentValue],
        film: DocumentFilm, into out: inout [DocumentFinding]
    ) {
        let (lo, hi, snap, pad, wraps, x0) = (j.lo, j.hi, j.snap, j.pad, j.wraps, j.x0)
        func report(_ severity: DocumentFinding.Severity, _ code: DocumentFinding.Code, _ path: String, _ message: String) {
            out.append(DocumentFinding(severity, code, path, values: values, message))
        }
        func points(_ n: Double) -> String { Canonical.number((n * 10).rounded() / 10) }
        let handles = j.handles

        /// The handle, as drawn with the value at `x`.
        func drawn(_ i: DocumentInstance, at x: Double) -> DrawnInstance? {
            let kept = (g.varValues, g.state)
            defer { (g.varValues, g.state) = kept }
            g.state = [:]
            for (n, held) in j.drawnWith { g.varValues[n] = .number(held) }
            g.varValues[j.value] = .number(x)
            return try? DocumentFilm.drawn(i, g, roles)
        }
        /// The elements' instances that follow the value, which wrap and fold judge.
        let followers: [DocumentInstance] = FollowAnalysis(root: root, expressions: expressions, only: [j.value]).following.sorted().flatMap { name -> [DocumentInstance] in
            guard let n = try? g.instanceCount(name) else { return [] }
            let repeated = root["elements"]?[name]?["repeat"] != nil
            return (0..<(repeated ? n : 1)).map { DocumentInstance(name, repeated ? $0 : nil) }
        }


        // What the handle is drawn from: a handle drawn from a rounded value stands still between its places of
        // rest, so the drag finds no direction in which it moves.
        steppedCheck: for h in handles {
            guard let at = drawn(h, at: x0) else { continue }
            for d in [snap / 4, -snap / 4] where x0 + d >= lo && x0 + d <= hi {
                guard let near = drawn(h, at: x0 + d), DragShape.difference(DragShape.outline(at), DragShape.outline(near)) <= 0.05 else { continue }
                report(.error, .eval, j.path + "/handle", "\(j.label): \(h) is drawn the same at \(j.value) \(Canonical.number(x0)) and at \(j.value) \(Canonical.number(x0 + d)), a quarter of a place of rest from it, so a drag cannot move it; draw it from \(j.value) and not from a rounded value")
                break steppedCheck
            }
        }

        // What follows the value is shown at a place between two places of rest, where the value is not whole.
        var between: [Double] = []
        for x in [lo + snap / 2, x0 + snap / 2, x0 - snap / 2] where x >= lo && x <= hi && !between.contains(where: { abs($0 - x) < 1e-9 }) { between.append(x) }
        if let follow = film.follow {
            var told = Set<String>()
            for x in between {
                var at = j.standing
                at[j.value] = x
                for (_, result) in follow.evaluate(at: at).sorted(by: { $0.key < $1.key }) {
                    guard case let .failure(e) = result, e.message.contains("cannot be shown"), told.insert(e.path).inserted else { continue }
                    report(.error, .eval, e.path, "\(j.label): \(e.message) at \(j.value) \(Canonical.number(x)), half way between two places of rest; show round(\(j.value)) or floor(\(j.value)), as section 14.3 says")
                }
            }
        }

        for h in handles {
            guard let at = drawn(h, at: x0) else { continue }
            let name = h.description

            // Wrap: the drawing is the same at both ends.
            if wraps {
                var worst: (Double, DocumentInstance)?
                for f in followers {
                    guard let a = drawn(f, at: lo), let b = drawn(f, at: hi) else { continue }
                    let d = DragShape.difference(DragShape.outline(a), DragShape.outline(b))
                    if d > 0.05, d > (worst?.0 ?? 0) { worst = (d, f) }
                }
                if let (d, f) = worst {
                    report(.error, .eval, j.path + "/wrap", "\(j.label): wrap is true, and \(f) is drawn \(d.isFinite ? Canonical.number((d * 10).rounded() / 10) + " units" : "differently") apart at \(j.value) \(Canonical.number(lo)) and at \(Canonical.number(hi)), so going round would jump")
                }
            }

            // The path of the handle's far end over the range: it must not double back on itself.
            let pivot = at.pivot
            let count = min(1440, max(360, Int(((hi - lo) / (snap / 4)).rounded(.up))))
            var path: [(x: Double, p: CGPoint)] = []
            for j in 0...count {
                let x = lo + (hi - lo) * Double(j) / Double(count)
                if let d = drawn(h, at: x) { path.append((x, DragShape.far(DragShape.outline(d), from: d.pivot))) }
            }
            var foldedAt: Double?
            var last: CGVector?
            for j in 1..<max(path.count, 1) {
                let d = CGVector(dx: path[j].p.x - path[j - 1].p.x, dy: path[j].p.y - path[j - 1].p.y)
                guard hypot(d.dx, d.dy) > 1e-6 else { continue }
                if let l = last, (l.dx * d.dx + l.dy * d.dy) / (hypot(l.dx, l.dy) * hypot(d.dx, d.dy)) < -0.5 {
                    foldedAt = path[j - 1].x
                    break
                }
                last = d
            }
            if let x = foldedAt {
                report(.warning, .eval, j.path + "/range", "\(j.label): the far end of \(name) doubles back on its own path near \(j.value) \(Canonical.number((x * 100).rounded() / 100)), where two values draw it at the same place, so a drag cannot tell them apart")
            }

            // Size: the handle's capsule, and the places the far end rests at.
            let width = max(DragShape.width(DragShape.outline(at)), 2)
            let capsule = (width + 2 * pad) * scale
            let areaText = "a drawing area \(Canonical.number(Self.dragReferenceSide)) points on its longer side" + (area == nil ? "" : " at the narrowest shape declared")
            if capsule < Self.touchTarget {
                let needed = ((Self.touchTarget / scale - width) / 2).rounded(.up)
                report(.warning, .touch, j.path + "/pad", "\(j.label): the capsule round \(name) is \(points(capsule)) points across in \(areaText), under \(Canonical.number(Self.touchTarget)); give it a pad of \(Canonical.number(needed)) or more")
            }
            let places = Int(((hi - lo) / snap).rounded())
            if places >= 2, places <= 2000 {
                let count = wraps ? places : places + 1
                var ends: [(x: Double, p: CGPoint, outline: [CGPoint])] = []
                for j in 0..<count {
                    let x = lo + snap * Double(j)
                    if let d = drawn(h, at: x) {
                        let o = DragShape.outline(d)
                        ends.append((x, DragShape.far(o, from: d.pivot), o))
                    }
                }
                var nearest: (Double, Double)?
                for j in ends.indices where j + 1 < ends.count || wraps {
                    let a = ends[j]
                    let b = ends[(j + 1) % ends.count]
                    let d = hypot(a.p.x - b.p.x, a.p.y - b.p.y) * scale
                    if d > 1e-9, d < (nearest?.0 ?? .infinity) { nearest = (d, a.x) }
                }
                if j.spacing, let (d, x) = nearest, d < Self.touchTarget {
                    report(.warning, .touch, j.path + "/snap", "\(j.label): the far end of \(name) rests \(points(d)) points from the next place of the snap at \(j.value) \(Canonical.number(x)), in \(areaText), under \(Canonical.number(Self.touchTarget)) points")
                }

                // The line that reads the value says something different where the handle is drawn differently.
                if let reads = j.object["reads"]?.string {
                    var first: [String: (x: Double, outline: [CGPoint])] = [:]
                    search: for e in ends {
                        let kept = (g.varValues, g.state)
                        g.state = [:]
                        g.varValues[j.value] = .number(e.x)
                        let text = try? g.fill(reads, at: j.path + "/reads").shown
                        (g.varValues, g.state) = kept
                        guard let text else { continue }
                        if let was = first[text] {
                            if DragShape.difference(was.outline, e.outline) > 0.05 {
                                report(.warning, .wording, j.path + "/reads", "\(j.label): reads says \"\(text)\" for \(name) at \(j.value) \(Canonical.number(was.x)) and at \(Canonical.number(e.x)), where it is drawn differently, so a person who hears it cannot tell the two places apart")
                                break search
                            }
                        } else {
                            first[text] = (e.x, e.outline)
                        }
                    }
                }
            }

            // A miss's selection must not select the handle, and what it selects must not lie under the handle's capsule.
            for (key, _) in j.object["misses"]?.object?.entries ?? [] where !["tap", "nothing", "short", "place"].contains(key) {
                let mp = DocumentPath.join(j.path, "misses", key)
                guard let others = try? g.selection(mp).instances.map(\.whole) else { continue }
                if others.contains(h) {
                    report(.error, .eval, mp, "\(j.label): the miss '\(key)' selects \(name), the handle, so a touch on it would be both a drag and a miss")
                    continue
                }
                let handleOutline = DragShape.outline(at)
                let hub = Self.dragDeadRadius + pad
                for other in others {
                    guard let o = drawn(other, at: x0) else { continue }
                    let polygon = DragShape.outline(o)
                    let overlaps = DragShape.along(handleOutline, spacing: 4).contains {
                        hypot($0.x - pivot.x, $0.y - pivot.y) > hub && DragShape.distance(from: $0, to: polygon) < 2 * pad
                    }
                    if overlaps {
                        report(.warning, .touch, mp, "\(j.label): the capsule round \(other) overlaps \(name)'s as the step begins, away from the hub, so a touch there takes hold of one by the rule that the handle wins, and the viewer may not mean it")
                        break
                    }
                }
            }
        }
    }
}
