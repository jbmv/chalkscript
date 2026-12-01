import CoreGraphics
import Foundation

// A `vars` value that a `set` with `value` changes during a step (capability `drawing.follow`,
// section 9.7 of the format's reference), and the instances whose keys name it, drawn again at each
// moment with the value then.

/// One `set` of a value in one step: from the value it holds as the set starts to `to`, over
/// `duration` from `start`, by `easing`. Times are on the step's clock.
struct ValueTrack: Sendable {
    var name: String
    var from: Double
    var to: Double
    var start: Double
    var duration: Double
    var easing: Easing
    var easingName: String
    var mark: Bool
    var path: String
    /// The names of the elements that follow the value.
    var follows: [String] = []

    func apply(at t: Double, holdingAt wait: Double? = nil, to values: inout [String: Double]) {
        guard t >= start else { return }
        let p = progress(duration > 0 ? Motion.settled(t, toEnd: start + duration, heldAt: wait) : t, start: start, duration: duration, easing)
        values[name] = mix(from, to, p)
    }
}

/// One change of a value in a step as framing needs it: the value it changes, the number it holds as
/// the change starts and the one it ends at, and when. Times are on the step's clock.
struct ChangeSpan: Equatable, Sendable {
    var name: String
    var from: Double
    var to: Double
    var start: Double
    var duration: Double

    init(name: String, from: Double, to: Double, start: Double, duration: Double) {
        self.name = name
        self.from = from
        self.to = to
        self.start = start
        self.duration = duration
    }

    init(_ track: ValueTrack) { self.init(name: track.name, from: track.from, to: track.to, start: track.start, duration: track.duration) }

    /// The `set`s of values among `actions` and the actions of their `each`s, in the order they
    /// start (those that start together in the order given), each from the number it finds there
    /// (section 13.9): `carried`, or where an earlier `set` of the value left it.
    static func of(_ actions: [ResolvedAction], from carried: [String: Double]) -> [(action: ResolvedAction, span: ChangeSpan)] {
        var sets: [ResolvedAction] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list {
                if a.value != nil { sets.append(a) }
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        var now = carried
        var out: [(action: ResolvedAction, span: ChangeSpan)] = []
        let order = sets.indices.sorted { sets[$0].start != sets[$1].start ? sets[$0].start < sets[$1].start : $0 < $1 }
        for k in order {
            let a = sets[k]
            guard let name = a.value, let to = a.valueTo, let from = now[name] else { continue }
            out.append((a, ChangeSpan(name: name, from: from, to: to, start: a.start, duration: a.duration)))
            now[name] = to
        }
        return out
    }

    /// The values a step's shot is framed at (sections 10.1 and 10.3): for each change, every checked
    /// value of it, with the other values as they are then (those of the changes that start earlier at
    /// their ends, the rest as the step begins). A change that takes no time has only its two ends. A
    /// step with no change has none, unless its values are not the ones the document starts with:
    /// then the values it begins with. Empty when the step is framed at the values it starts with
    /// and these are the document's own, as a document without a changing value is.
    static func samples(carried: [String: Double], initial: [String: Double], _ spans: [ChangeSpan]) -> [[String: Double]] {
        guard !spans.isEmpty else { return carried == initial ? [] : [carried] }
        return runs(carried: carried, spans).flatMap { $0.map(\.values) }
    }

    /// For each change, its checked values in order, each with the time on the step's clock at which the
    /// change reaches it.
    static func runs(carried: [String: Double], _ spans: [ChangeSpan]) -> [[(values: [String: Double], time: Double)]] {
        spans.map { span in
            var base = carried
            for earlier in spans where earlier.start < span.start { base[earlier.name] = earlier.to }
            let n = span.duration > 0 ? DocumentFilm.checkedValues : 2
            return (0..<n).map { k in
                var v = base
                v[span.name] = k == n - 1 ? span.to : mix(span.from, span.to, Double(k) / Double(n - 1))
                return (v, span.start + span.duration * Double(k) / Double(n - 1))
            }
        }
    }
}

/// One `set` of a value in a step, as a player plays it (section 13.9): what a timeline and a tool that
/// reads the step report. Times are on the step's clock.
public struct ValueChange: Equatable, Sendable {
    public var name: String
    /// The value as the change starts, and the one it ends at.
    public var from: Double
    public var to: Double
    public var start: Double
    public var end: Double
    /// The name of the curve.
    public var ease: String
    public var mark: Bool
    /// The JSON Pointer of the action.
    public var path: String
    /// The elements that follow the value, in draw order.
    public var follows: [String]
}

/// Evaluates the instances that follow a changing value again, for the values given. It holds the
/// resolver the film was built with, so a picture at a moment evaluates the document for them.
///
/// It may be called from more than one thread; calls are serialised.
final class FollowEvaluator: @unchecked Sendable {
    private let resolver: Resolver
    private let roles: DocumentRoles
    /// The instances as they stand before the first step, at the values' starting numbers.
    let base: [DrawnInstance]
    /// The indices of `base` that follow a changing value.
    let followers: [Int]
    let initial: [String: Double]
    private let lock = NSLock()
    private var kept: (values: [String: Double], instances: [Int: DrawnInstance])?
    /// Each follower as it was at the last values it could be evaluated at.
    private var lastGood: [Int: DrawnInstance] = [:]

    init(resolver: Resolver, roles: DocumentRoles, base: [DrawnInstance], followers: [Int], initial: [String: Double]) {
        self.resolver = resolver
        self.roles = roles
        self.base = base
        self.followers = followers
        self.initial = initial
    }

    /// Each follower evaluated at `values`, or what failed for it.
    func evaluate(at values: [String: Double]) -> [Int: Result<DrawnInstance, EvalFailure>] {
        lock.lock()
        defer { lock.unlock() }
        return build(values)
    }

    /// The followers at `values`. One that cannot be evaluated there is as it was at the last values
    /// that it could be, or as it is before the first step if there were none (section 6.6).
    func instances(at values: [String: Double]) -> [Int: DrawnInstance] {
        lock.lock()
        defer { lock.unlock() }
        if let kept, kept.values == values { return kept.instances }
        var out: [Int: DrawnInstance] = [:]
        for (k, result) in build(values) {
            if case let .success(inst) = result { lastGood[k] = inst }
            out[k] = lastGood[k] ?? base[k]
        }
        kept = (values, out)
        return out
    }

    // The followers are evaluated as the film built them: before any step has moved or turned them,
    // so what a verb has done to one stays an offset in its look.
    private func build(_ values: [String: Double], only: [Int]? = nil) -> [Int: Result<DrawnInstance, EvalFailure>] {
        let savedValues = resolver.varValues
        let savedState = resolver.state
        defer {
            resolver.varValues = savedValues
            resolver.state = savedState
        }
        resolver.state = [:]
        for (name, v) in values { resolver.varValues[name] = .number(v) }
        var out: [Int: Result<DrawnInstance, EvalFailure>] = [:]
        for k in only ?? followers {
            do {
                out[k] = .success(try DocumentFilm.drawn(base[k].instance, resolver, roles))
            } catch {
                out[k] = .failure(error)
            }
        }
        return out
    }

    /// One instance as `adjusted(_:at:)` draws it with `look` at `values`, evaluating nothing else: what a
    /// drag does for each place the finger takes the handle to (section 15.9). An instance that follows
    /// no value is as it is before the first step. Nil where it cannot be evaluated at `values`.
    func adjusted(_ look: InstanceLook, of k: Int, at values: [String: Double]) -> (instance: DrawnInstance, look: InstanceLook)? {
        guard followers.contains(k) else { return (base[k], look) }
        lock.lock()
        defer { lock.unlock() }
        guard case let .success(inst)? = build(values, only: [k])[k] else { return nil }
        let was = base[k]
        var out = look
        let dx = inst.reference.x - was.reference.x
        let dy = inst.reference.y - was.reference.y
        out.position.x += dx
        out.position.y += dy
        out.place.x += dx
        out.place.y += dy
        if inst.start.turn != was.start.turn { out.turn = inst.start.turn }
        return (inst, out)
    }

    /// The painter's instances and the looks at `values`: each follower's geometry evaluated again,
    /// and its position and place moved with its reference point, so that what verbs have done to it
    /// (an offset, a scale, an opacity) is kept.
    func adjusted(_ looks: [InstanceLook], at values: [String: Double]) -> (instances: [DrawnInstance], looks: [InstanceLook]) {
        guard !followers.isEmpty, values != initial else { return (base, looks) }
        var instances = base
        var out = looks
        for (k, inst) in self.instances(at: values) {
            let was = base[k]
            let dx = inst.reference.x - was.reference.x
            let dy = inst.reference.y - was.reference.y
            out[k].position.x += dx
            out[k].position.y += dy
            out[k].place.x += dx
            out[k].place.y += dy
            if inst.start.turn != was.start.turn { out[k].turn = inst.start.turn }
            if case .text = inst.shape, inst.start.text != was.start.text { out[k].text = inst.start.text }
            instances[k] = inst
        }
        return (instances, out)
    }
}

/// What a document's `set` with `value` changes, and which elements follow it (section 9.7): found
/// from the document's text, with no problem's values.
struct FollowAnalysis: Sendable {
    /// The `vars` values a `set` changes.
    let changing: Set<String>
    /// The elements that follow a changing value: those with a key that names one, directly or
    /// through the document's `let` or the element's own, and groups, arrows and outlines that hold or select one.
    let following: Set<String>
    /// The elements whose reference point follows a value, which a `move` or a `gather` could not
    /// also place. A group's does, too, but a group is moved as a whole: its reference follows
    /// what it holds, and the move is kept as an offset from there.
    let placed: Set<String>
    /// The elements whose angle or pivot follows a value, which a `turn` could not also set.
    let turned: Set<String>
    /// For each changing value, the elements that follow it.
    let byValue: [String: Set<String>]
    /// The elements whose `z` follows a changing value, so that the draw order is found at each moment.
    let ordering: Set<String>

    /// The keys of an element that are fixed for a problem or evaluated once, so that they do not follow.
    static let steady: Set<String> = ["repeat", "when", "members", "start"]

    /// The names an expression takes as values, and the values of another element's `let` it takes
    /// as `s.m` or `s[k].m`, written `s.m` (section 6.3).
    static func references(_ e: DocumentExpression?, elements: [String: Set<String>]) -> (names: Set<String>, lets: Set<String>) {
        var names = Set<String>()
        var lets = Set<String>()
        e?.root.walk { node in
            if case let .name(n) = node.kind { names.insert(n) }
            if let (s, m) = node.memberOfName, elements[s]?.contains(m) == true { lets.insert(s + "." + m) }
        }
        return (names, lets)
    }

    /// The values of elements' `let` that follow a changing value, written `element.name`: those
    /// that name `steady` (the changing values and the document's `let` names that name one), a
    /// name of their own `let` that follows, or the value of another element's `let` that follows.
    static func followingElementLets(root: JSONObject, expression: (String) -> DocumentExpression?, steady: Set<String>) -> Set<String> {
        guard !steady.isEmpty else { return [] }
        var keys: [String: Set<String>] = [:]
        for (name, el) in root["elements"]?.object?.entries ?? [] { keys[name] = Set(el["let"]?.object?.keys ?? []) }
        var uses: [String: (names: Set<String>, lets: Set<String>)] = [:]
        for (name, own) in keys {
            for key in own { uses[name + "." + key] = references(expression(DocumentPath.join("/elements", name, "let", key)), elements: keys) }
        }
        var out = Set<String>()
        var grew = true
        while grew {
            grew = false
            for (node, use) in uses where !out.contains(node) {
                let element = String(node.split(separator: ".")[0])
                let own = Set(use.names.filter { keys[element]?.contains($0) == true }.map { element + "." + $0 })
                if !use.names.isDisjoint(with: steady) || !own.isDisjoint(with: out) || !use.lets.isDisjoint(with: out) {
                    out.insert(node)
                    grew = true
                }
            }
        }
        return out
    }

    /// The vars values named by the `set` actions with `value` in the steps of the watched part and in What if?'s
    /// actions, by a drag act, and by What if?'s `bind`.
    static func changing(in root: JSONObject) -> Set<String> {
        var out = Set<String>()
        func visit(_ actions: JSONValue?) {
            for (_, action) in actions?.object?.entries ?? [] {
                if action["do"] == .string("set"), case let .string(name)? = action["value"] { out.insert(name) }
                visit(action["then"])
            }
        }
        for (_, step) in root["steps"]?.object?.entries ?? [] {
            visit(step["actions"])
            // A drag in do it with me changes the value it names (section 15.2).
            if step["act"]?["input"] == .string("drag"), case let .string(name)? = step["act"]?["value"] { out.insert(name) }
        }
        // What if? changes the value it binds by its drag, and what its opening sets (section 15.6).
        visit(root["whatIf"]?["actions"])
        if case let .string(name)? = root["whatIf"]?["bind"] { out.insert(name) }
        return out
    }

    /// - Parameter only: the changing values to consider; nil takes every one a `set` changes.
    init(root: JSONObject, expressions: [String: DocumentExpression], only: Set<String>? = nil) {
        let changing = only ?? Self.changing(in: root)
        self.changing = changing
        guard !changing.isEmpty else {
            following = []
            placed = []
            turned = []
            byValue = [:]
            ordering = []
            return
        }
        var elementLets: [String: Set<String>] = [:]
        for (name, el) in root["elements"]?.object?.entries ?? [] { elementLets[name] = Set(el["let"]?.object?.keys ?? []) }
        // Every expression's names, and the values of other elements' `let` it takes, by element and then by its place in the element.
        var names: [String: [String: Set<String>]] = [:]
        for (path, e) in expressions where path.hasPrefix("/elements/") {
            let parts = path.dropFirst("/elements/".count).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let found = Self.references(e, elements: elementLets)
            names[String(parts[0]), default: [:]][String(parts[1])] = found.names.union(found.lets)
        }
        let elements = root["elements"]?.object?.entries ?? []
        // The document's `let` names that name a changing value, directly or through another `let`.
        var shared = changing
        var grewShared = true
        while grewShared {
            grewShared = false
            for key in root["let"]?.object?.keys ?? [] where !shared.contains(key) {
                var found = Set<String>()
                expressions[DocumentPath.join("/let", key)]?.root.walk { if case let .name(n) = $0.kind { found.insert(n) } }
                if !found.isDisjoint(with: shared) {
                    shared.insert(key)
                    grewShared = true
                }
            }
        }
        let followingLets = Self.followingElementLets(root: root, expression: { expressions[$0] }, steady: shared)
        // Per element, the names that follow: the changing values and the document's and its own `let` names that name one,
        // and the values of other elements' `let` that follow.
        var tainted: [String: Set<String>] = [:]
        for (name, el) in elements {
            var t = shared.union(followingLets)
            var grew = true
            while grew {
                grew = false
                for key in el["let"]?.object?.keys ?? [] where !t.contains(key) {
                    if !(names[name]?["let/" + key] ?? []).isDisjoint(with: t) {
                        t.insert(key)
                        grew = true
                    }
                }
            }
            tainted[name] = t
        }
        func follows(_ name: String, keys: (String) -> Bool) -> Bool {
            let t = tainted[name] ?? shared
            return (names[name] ?? [:]).contains { keys($0.key) && !$0.value.isDisjoint(with: t) }
        }
        var following = Set<String>()
        for (name, el) in elements {
            if follows(name, keys: { !Self.steady.contains(String($0.split(separator: "/").first ?? "")) }) { following.insert(name) }
            if el["kind"] == .string("text"), Self.entriesName(of: el.object ?? JSONObject(), in: root, tainted[name] ?? shared) { following.insert(name) }
        }
        // Groups, arrows and outlines that hold or select one that follows.
        var grew = true
        while grew {
            grew = false
            for (name, el) in elements where !following.contains(name) {
                let selects: [String]
                switch el["kind"]?.string {
                case "group": selects = ["members"]
                case "arrow": selects = ["from", "to"]
                case "outline": selects = ["around"]
                default: continue
                }
                let hit = (names[name] ?? [:]).contains { entry in
                    selects.contains(String(entry.key.split(separator: "/").first ?? "")) && !entry.value.isDisjoint(with: following)
                }
                if hit {
                    following.insert(name)
                    grew = true
                }
            }
        }
        self.following = following
        ordering = Set(elements.map(\.key).filter { follows($0, keys: { $0 == "z" }) })
        var placed = Set<String>()
        var turned = Set<String>()
        for (name, el) in elements where following.contains(name) {
            func key(_ k: String) -> Bool { follows(name, keys: { $0 == k || $0.hasPrefix(k + "/") }) }
            func selects(_ k: String) -> Bool {
                (names[name] ?? [:]).contains { $0.key.hasPrefix(k) && !$0.value.isDisjoint(with: following) }
            }
            func origin(_ k: String) -> Bool { key(k + "/0") || key(k + "/1") }
            let moves: Bool
            switch el["kind"]?.string {
            case "text": moves = key("at")
            case "line": moves = key("from")
            case "arrow": moves = key("from") || selects("from")
            case "outline": moves = el["around"] != nil ? key("around") || key("pad") || selects("around") : key("rect")
            case "shape":
                if el["points"] != nil { moves = key("points/0") } else { moves = origin(el["rect"] != nil ? "rect" : "ellipse") }
            case "group": moves = false
            default: moves = origin("rect")
            }
            if moves { placed.insert(name) }
            if DocumentChecker.turnableKinds.contains(el["kind"]?.string ?? ""), key("turn") || key("pivot") { turned.insert(name) }
        }
        self.placed = placed
        self.turned = turned
        if only != nil {
            byValue = [:]
        } else if changing.count == 1 {
            byValue = [changing.first!: following]
        } else {
            byValue = Dictionary(uniqueKeysWithValues: changing.map { ($0, FollowAnalysis(root: root, expressions: expressions, only: [$0]).following) })
        }
    }

    /// Whether any entry a text element shows, or one of its runs, has a placeholder that names one
    /// of `names`, in any locale and wording.
    private static func entriesName(of el: JSONObject, in root: JSONObject, _ names: Set<String>) -> Bool {
        var entries: [String] = el["text"]?.string.map { [$0] } ?? []
        for (_, run) in el["runs"]?.object?.entries ?? [] { if let t = run["text"]?.string { entries.append(t) } }
        guard !entries.isEmpty else { return false }
        for (_, locale) in root["wording"]?.object?.entries ?? [] {
            for (_, section) in locale.object?.entries ?? [] {
                for entry in entries {
                    guard let value = section[entry] else { continue }
                    for text in DocumentChecker.entryTexts(value) where PlaceholderText(text).placeholders.contains(where: { names.contains($0.name) }) {
                        return true
                    }
                }
            }
        }
        return false
    }
}

// MARK: reading a drag from the drawing (section 15.9)

/// How a handle is drawn at one value, in the drawing's units: what a touch takes hold of, and what
/// the grabbed point is a place on. A handle is read from how it is drawn and not from the keys that
/// draw it, so a hand turned about a pivot, a bar's end moved along a line and a point moved along a
/// curve are all read by it.
struct DrawnHandle: Sendable {
    /// One outline of the handle: a polygon, closed or not, that the drawing fills or strokes.
    struct Part: Sendable {
        var points: [CGPoint]
        var closed: Bool
        var filled: Bool

        /// The number of straight edges. A single point has one that has no length.
        var edges: Int {
            if points.count < 2 { return points.count }
            return closed && points.count > 2 ? points.count : points.count - 1
        }

        func edge(_ k: Int) -> (CGPoint, CGPoint) { (points[k], points[(k + 1) % points.count]) }

        /// Whether `p` is inside the polygon.
        func contains(_ p: CGPoint) -> Bool {
            guard filled, points.count > 2 else { return false }
            var inside = false
            for k in points.indices {
                let (a, b) = edge(k)
                if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            }
            return inside
        }
    }

    /// A place on an outline, kept as the edge it is on and how far along it, so that it moves with the
    /// handle however the document draws it.
    struct Place: Equatable, Sendable {
        var part: Int
        var edge: Int
        var along: Double
    }

    var parts: [Part]
    /// The point the handle turns about, grows and pulses about, as it is drawn.
    var pivot: CGPoint

    var isEmpty: Bool { parts.allSatisfy { $0.points.isEmpty } }

    /// The outline's nearest point to `p`, and how far `p` is from the drawn shape: nothing inside what it
    /// fills, and else the distance to the outline.
    func nearest(to p: CGPoint) -> (distance: Double, place: Place)? {
        var best: (outline: Double, place: Place)?
        var inside = false
        for (i, part) in parts.enumerated() where !part.points.isEmpty {
            if part.contains(p) { inside = true }
            for k in 0..<part.edges {
                let (a, b) = part.edge(k)
                let dx = b.x - a.x
                let dy = b.y - a.y
                let l2 = dx * dx + dy * dy
                let u = l2 > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0
                let d = hypot(p.x - (a.x + u * dx), p.y - (a.y + u * dy))
                if d < (best?.outline ?? .infinity) { best = (d, Place(part: i, edge: k, along: u)) }
            }
        }
        guard let best else { return nil }
        return (inside ? 0 : best.outline, best.place)
    }

    /// The point at `place`; nil where this drawing of the handle has no such place.
    func point(at place: Place) -> CGPoint? {
        guard parts.indices.contains(place.part), place.edge < parts[place.part].edges else { return nil }
        let (a, b) = parts[place.part].edge(place.edge)
        return CGPoint(x: a.x + place.along * (b.x - a.x), y: a.y + place.along * (b.y - a.y))
    }

    /// The polygons a scene element draws, turned and moved as it is, in the drawing's units. What a touch
    /// cannot take hold of (text, a cross-out) has none.
    static func parts(of e: SceneElement, within outer: CGAffineTransform = .identity) -> [Part] {
        let t = e.transform.concatenating(outer)
        func at(_ points: [CGPoint]) -> [CGPoint] { points.map { $0.applying(t) } }
        func box(_ r: CGRect) -> [CGPoint] {
            [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        }
        switch e.kind {
        case let .shape(outline, paint):
            switch outline {
            case let .lines(points, closed): return [Part(points: at(points), closed: closed, filled: closed && paint.fill != nil)]
            case let .rect(r, _): return [Part(points: at(box(r)), closed: true, filled: paint.fill != nil)]
            case let .ellipse(r):
                let ring = (0..<32).map { k -> CGPoint in
                    let a = Double(k) * .pi / 16
                    return CGPoint(x: r.midX + r.width / 2 * cos(a), y: r.midY + r.height / 2 * sin(a))
                }
                return [Part(points: at(ring), closed: true, filled: paint.fill != nil)]
            case let .path(segments):
                guard let entries = OutlineEntry.entries(of: segments) else { return [] }
                let closed = segments.contains(.close)
                return [Part(points: at(entries.map(\.start)), closed: closed, filled: closed && paint.fill != nil)]
            }
        case let .arrow(points, _, _): return [Part(points: at(points), closed: false, filled: false)]
        case let .ten(r, _), let .one(r, _), let .stick(r, _), let .circle(r, _): return [Part(points: at(box(r)), closed: true, filled: true)]
        case let .group(children): return children.flatMap { parts(of: $0, within: t) }
        default: return []
        }
    }
}

/// One instance ready to be drawn at any value of the one a drag changes, with the look it has at the moment
/// the drag is read at and the other values then. Evaluating it for a value draws that one instance only.
struct HandleProbe: Sendable {
    let film: DocumentFilm
    let index: Int
    let look: InstanceLook
    let values: [String: Double]
    /// The `vars` value the drag changes.
    let name: String

    /// The least opacity at which an instance can be taken hold of.
    static let visible = 0.05

    /// The instance drawn with the value at `x`; nil where it cannot be evaluated there.
    func shape(at x: Double) -> DrawnHandle? {
        var v = values
        v[name] = x
        var inst = film.painter.instances[index]
        var l = look
        if let follow = film.follow {
            guard let adjusted = follow.adjusted(look, of: index, at: v) else { return nil }
            (inst, l) = adjusted
        }
        let d = CGVector(dx: l.position.x - inst.reference.x, dy: l.position.y - inst.reference.y + l.rise)
        let pivot = CGPoint(x: inst.pivot.x + d.dx, y: inst.pivot.y + d.dy)
        guard l.opacity * inst.opacity >= Self.visible else { return DrawnHandle(parts: [], pivot: pivot) }
        return DrawnHandle(parts: film.painter.elements(inst, l).flatMap { DrawnHandle.parts(of: $0) }, pivot: pivot)
    }
}

/// How a drag changes its value, as sections 15.9 say: taking hold, following the finger, the dead radius,
/// the ends of the range, and letting go.
enum DragRule {
    /// How far a touch must be from a pivot to turn what turns about it, in drawing units.
    static let deadRadius = 40.0
    /// How far a touch may move and still be a tap, in drawing units.
    static let tapExtent = 14.0
    /// What a drag's `pad` is without one, in drawing units.
    static let defaultPad = 24.0

    /// `x` taken into the range: round the cycle with `wrap`, and held at the ends without.
    static func reduce(_ x: Double, lo: Double, hi: Double, wrap: Bool) -> Double {
        guard wrap else { return min(hi, max(lo, x)) }
        let span = hi - lo
        var r = (x - lo).truncatingRemainder(dividingBy: span)
        if r < 0 { r += span }
        return lo + r
    }

    /// `x` rounded to `lo` plus a multiple of `snap`, and taken into the range: the place at 3.9 turns of
    /// a range that wraps is the one it began at.
    static func snapped(_ x: Double, lo: Double, hi: Double, snap: Double, wrap: Bool) -> Double {
        let r = lo + ((reduce(x, lo: lo, hi: hi, wrap: wrap) - lo) / snap).rounded() * snap
        return reduce(r, lo: lo, hi: hi, wrap: wrap)
    }

    /// How far on from `from` the value `x` is in the direction of increasing value: round the cycle with
    /// `wrap`, and otherwise the difference, which is negative for a value before it.
    static func ahead(_ x: Double, of from: Double, lo: Double, hi: Double, wrap: Bool) -> Double {
        guard wrap else { return x - from }
        let span = hi - lo
        var d = (x - from).truncatingRemainder(dividingBy: span)
        if d < 0 { d += span }
        return d
    }

    /// Whether `a` and `b` are the same place of the range.
    static func same(_ a: Double, _ b: Double, lo: Double, hi: Double, wrap: Bool) -> Bool {
        abs(reduce(a, lo: lo, hi: hi, wrap: wrap) - reduce(b, lo: lo, hi: hi, wrap: wrap)) < 1e-9
    }

    /// Where a touch took hold of a handle, kept as a place relative to the handle so that it moves with it
    /// (section 15.9, 1).
    struct Kept: Equatable, Sendable {
        /// From the grabbed point to the touch, as the handle was taken.
        var offset: CGVector
        /// The point the handle turns about, where it turns about one fixed point. The offset then turns with the handle.
        var pivot: CGPoint?
        /// The grabbed point as the handle was taken.
        var taken: CGPoint

        init(touch: CGPoint, grabbed: CGPoint, pivot: CGPoint?) {
            offset = CGVector(dx: touch.x - grabbed.x, dy: touch.y - grabbed.y)
            self.pivot = pivot
            taken = grabbed
        }

        /// Where the finger is when the grabbed point is at `p`. A handle that turns about a pivot carries the offset
        /// round with it by the angle the grabbed point has turned; any other handle carries it unturned.
        func finger(at p: CGPoint) -> CGPoint {
            guard let pivot else { return CGPoint(x: p.x + offset.dx, y: p.y + offset.dy) }
            let turned = atan2(p.y - pivot.y, p.x - pivot.x) - atan2(taken.y - pivot.y, taken.x - pivot.x)
            let (c, s) = (cos(turned), sin(turned))
            return CGPoint(x: p.x + offset.dx * c - offset.dy * s, y: p.y + offset.dx * s + offset.dy * c)
        }
    }

    /// The value nearest `value` at which the point `at(_:)` is where `kept` puts it for `finger`, found by walking
    /// from `value` downhill in distance, the step doubling while the distance falls and halving to refine
    /// (section 15.9, 2). Walking from where the handle is, and not taking the best value anywhere, keeps the
    /// reading continuous: a hand drawn the same at two values is followed from the one it is at. With
    /// `wrap` the value goes on past the ends of the range (take it into the range with `reduce`). Without `kept`
    /// the point is brought to the finger itself.
    static func follow(
        from value: Double, to finger: CGPoint, holding kept: Kept? = nil, lo: Double, hi: Double, wrap: Bool, point: (Double) -> CGPoint?
    ) -> Double {
        let span = hi - lo
        func clamp(_ v: Double) -> Double { wrap ? v : min(hi, max(lo, v)) }
        func cost(_ v: Double) -> Double {
            guard let p = point(reduce(v, lo: lo, hi: hi, wrap: wrap)) else { return .infinity }
            let held = kept?.finger(at: p) ?? p
            return hypot(held.x - finger.x, held.y - finger.y)
        }
        var v = clamp(value)
        var c = cost(v)
        guard c.isFinite else { return v }
        var step = span / 4000
        var rounds = 0
        while step > span / 1_000_000, rounds < 400 {
            rounds += 1
            let up = clamp(v + step)
            let down = clamp(v - step)
            let (cu, cd) = (cost(up), cost(down))
            if cu < c && cu <= cd {
                (v, c) = (up, cu)
                step *= 2
            } else if cd < c {
                (v, c) = (down, cd)
                step *= 2
            } else {
                step /= 2
            }
            // A walk never covers more than half the range in one move.
            if abs(v - value) > span / 2 { break }
        }
        return v
    }

    /// The point `grabbed` turns about, when it turns about one fixed point: the handle's pivot is where it
    /// is, and the grabbed point is as far from it, at every value the range has (section 15.9, 3). Nil where
    /// it moves in some other way.
    static func turnedAbout(_ place: DrawnHandle.Place, lo: Double, hi: Double, wrap: Bool, at value: Double, point shape: (Double) -> DrawnHandle?) -> CGPoint? {
        guard let first = shape(value), let p0 = first.point(at: place) else { return nil }
        let radius = hypot(p0.x - first.pivot.x, p0.y - first.pivot.y)
        guard radius > 1 else { return nil }
        var moved = false
        for k in 1...7 {
            let x = reduce(value + (hi - lo) * Double(k) / 8, lo: lo, hi: hi, wrap: wrap)
            guard let other = shape(x), let p = other.point(at: place) else { return nil }
            guard hypot(other.pivot.x - first.pivot.x, other.pivot.y - first.pivot.y) < 0.5,
                abs(hypot(p.x - first.pivot.x, p.y - first.pivot.y) - radius) < 0.5
            else { return nil }
            if hypot(p.x - p0.x, p.y - p0.y) > 1 { moved = true }
        }
        return moved ? first.pivot : nil
    }
}
