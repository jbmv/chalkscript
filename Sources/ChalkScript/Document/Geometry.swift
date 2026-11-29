import CoreGraphics
import CoreText
import Foundation

// Where instances are and what the camera frames (sections 8, 9 and 10 of the format's
// reference), as far as a step's timing needs it: a step's camera lead depends on whether its
// shot frames differently from the one the camera holds.

/// One entry of a shape's `points` at its place (section 9.3): a point, or an arc.
enum OutlineEntry: Equatable, Sendable {
    case point(CGPoint)
    case arc(Arc)

    var start: CGPoint {
        switch self {
        case let .point(p): p
        case let .arc(a): a.start
        }
    }

    /// The outline of `entries`: straight lines when every entry is a point, and otherwise a path
    /// in which each arc is joined to what comes before it by a straight line to its start. A closed
    /// outline closes from its last entry to its first, straight.
    static func outline(_ entries: [OutlineEntry], closed: Bool) -> Outline {
        var points: [CGPoint] = []
        for case let .point(p) in entries { points.append(p) }
        if points.count == entries.count { return .lines(points, closed: closed) }
        var segments: [Outline.Segment] = []
        for entry in entries {
            switch entry {
            case let .point(p): segments.append(segments.isEmpty ? .move(p) : .line(p))
            case let .arc(a):
                segments.append(segments.isEmpty ? .move(a.start) : .line(a.start))
                segments.append(.arc(a))
            }
        }
        if closed { segments.append(.close) }
        return .path(segments)
    }

    /// The entries of a path of moves, lines and arcs; nil when it has any other segment.
    static func entries(of segments: [Outline.Segment]) -> [OutlineEntry]? {
        var out: [OutlineEntry] = []
        for s in segments {
            switch s {
            case let .move(p), let .line(p):
                out.append(.point(p))
            case let .arc(a):
                // The move or line to the arc's start is part of the arc, not a point of its own.
                if case let .point(q)? = out.last, q == a.start { out.removeLast() }
                out.append(.arc(a))
            case .close: break
            case .quad, .curve: return nil
            }
        }
        return out
    }
}

extension Resolver {
    /// The plane element `name` lies on (`drawing.planes`); nil for the ground.
    func plane(ofElement name: String) -> String? {
        guard let plane = root["elements"]?[name]?["plane"]?.string, plane != PlaneSpace.ground else { return nil }
        return plane
    }

    /// An error where `other`, which an element of `name` is drawn to or round, lies on another
    /// plane than that element: a drawing's points are in its own plane's units (EXP-18).
    func requireSamePlane(_ other: DocumentInstance, as name: String, path: String) throws(EvalFailure) {
        let (mine, theirs) = (plane(ofElement: name), plane(ofElement: other.element))
        guard mine != theirs else { return }
        func say(_ p: String?) -> String { p.map { "the plane \($0)" } ?? "the ground" }
        throw EvalFailure(
            path: path,
            message: "\(name) lies on \(say(mine)) and \(other) on \(say(theirs)); an element is drawn to or round elements of its own plane, so put them on one plane")
    }

    /// The entries of shape instance `instance`'s `points` (section 9.3): `[x, y]` points, and arcs
    /// `{"arc": [cx, cy, r], "from", "to"}` or `[cx, cy, rx, ry]`.
    func outlineEntries(_ instance: DocumentInstance, locals l: [String: DocumentValue]) throws(EvalFailure) -> [OutlineEntry] {
        let p = DocumentPath.join("/elements", instance.element)
        var out: [OutlineEntry] = []
        for (k, entry) in (root["elements"]?[instance.element]?["points"]?.array ?? []).enumerated() {
            let pk = p + "/points/\(k)"
            guard entry.object != nil else {
                out.append(.point(CGPoint(x: try number(pk + "/0", locals: l, what: "x"), y: try number(pk + "/1", locals: l, what: "y"))))
                continue
            }
            let rx = try number(pk + "/arc/2", locals: l, what: "radius")
            let arc = Arc(
                centre: CGPoint(x: try number(pk + "/arc/0", locals: l, what: "x"), y: try number(pk + "/arc/1", locals: l, what: "y")),
                rx: rx, ry: doc.expressions[pk + "/arc/3"] != nil ? try number(pk + "/arc/3", locals: l, what: "radius") : rx,
                from: try number(pk + "/from", locals: l, what: "from"), to: try number(pk + "/to", locals: l, what: "to"))
            guard abs(arc.to - arc.from) <= 360 + 1e-9 else {
                throw EvalFailure(path: pk, message: "an arc from \(Canonical.number(arc.from)) to \(Canonical.number(arc.to)) sweeps more than 360 degrees")
            }
            out.append(.arc(arc))
        }
        return out
    }

    /// The bounds of `instance` at its place (section 9.1): its `rect`; the box round the points
    /// of a line, arrow or shape; and, for a text element, the box its line of text fills as drawn.
    ///
    /// With `up`, the box is in the frame of a picture turned to show the direction `up` at its top
    /// (section 10.3, `Camera.intoFrame`): round the geometry as that picture shows it, and, for a
    /// text element, which the picture keeps upright, its own box about its turned `at`.
    func bounds(_ instance: DocumentInstance, up: Double = 0) throws(EvalFailure) -> CGRect {
        let name = instance.element
        let p = DocumentPath.join("/elements", name)
        guard let el = root["elements"]?[name]?.object, let kind = el["kind"]?.string else {
            throw EvalFailure(path: p, message: "there is no element '\(name)'")
        }
        guard !boundsPending.contains(instance), boundsPending.count < Self.maxChain else {
            throw EvalFailure(path: p, message: "\(instance)'s bounds depend on themselves")
        }
        boundsPending.insert(instance)
        defer { boundsPending.remove(instance) }
        let l = try instanceLocals(instance)
        func point(_ key: String) throws(EvalFailure) -> CGPoint {
            CGPoint(x: try number(p + "/\(key)/0", locals: l, what: "x"), y: try number(p + "/\(key)/1", locals: l, what: "y"))
        }
        func rect(_ key: String) throws(EvalFailure) -> CGRect {
            CGRect(x: try number(p + "/\(key)/0", locals: l, what: "x"), y: try number(p + "/\(key)/1", locals: l, what: "y"),
                   width: try number(p + "/\(key)/2", locals: l, what: "width"), height: try number(p + "/\(key)/3", locals: l, what: "height"))
        }
        func box(_ points: [CGPoint]) -> CGRect {
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
        /// An arrow's end: a point, or 8 units above the middle of the top edge of one instance.
        func end(_ key: String) throws(EvalFailure) -> CGPoint {
            if doc.expressions[p + "/" + key] != nil {
                let s = try selection(p + "/" + key, locals: l)
                guard s.count == 1, let one = s.instances.first else {
                    throw EvalFailure(path: p + "/" + key, message: "an arrow's \(key) selects \(s.count) instances, not one")
                }
                try requireSamePlane(one, as: name, path: p + "/" + key)
                let b = try bounds(one)
                return CGPoint(x: b.midX, y: b.minY - 8)
            }
            return try point(key)
        }
        var b: CGRect
        let reference: CGPoint
        // A group's members, whose boxes in a turned frame make the group's there.
        var groupMembers: [DocumentInstance] = []
        // What a turned instance's box is taken round, before it is turned (section 9.5).
        var turning: Turning.Geometry?
        switch kind {
        case "text":
            let at = try point("at")
            b = try textBox(el, name, at: at, locals: l)
            reference = at
        case "line":
            let from = try point("from")
            let to = try point("to")
            b = box([from, to])
            turning = .points([from, to])
            reference = from
        case "arrow":
            let from = try end("from")
            let to = try end("to")
            var pts = [from, to]
            if doc.expressions[p + "/y"] != nil {
                let y = try number(p + "/y", locals: l, what: "y")
                pts += [CGPoint(x: from.x, y: y), CGPoint(x: to.x, y: y)]
            }
            b = box(pts)
            turning = .points(pts)
            reference = from
        case "outline":
            if doc.expressions[p + "/around"] != nil {
                let s = try selection(p + "/around", locals: l)
                var u: CGRect?
                for inst in s.instances {
                    try requireSamePlane(inst, as: name, path: p + "/around")
                    let r = try bounds(inst.whole)
                    u = u.map { $0.union(r) } ?? r
                }
                let pad = try number(p + "/pad", locals: l, default: el["style"]?.string == "hint" ? 12 : 0, what: "pad")
                let r = (u ?? .zero).insetBy(dx: -pad, dy: -pad)
                b = r
                reference = r.origin
            } else {
                b = try rect("rect")
                reference = b.origin
            }
        case "shape":
            if el["points"] != nil {
                let entries = try outlineEntries(instance, locals: l)
                b = entries.isEmpty ? .zero : Turning.box(of: .entries(entries), turned: 0, about: .zero)
                turning = .entries(entries)
                reference = entries.first?.start ?? .zero
            } else {
                b = try rect(el["rect"] != nil ? "rect" : "ellipse")
                turning = el["rect"] != nil ? .rect(b) : .ellipse(b)
                reference = b.origin
            }
        case "group":
            // A group has no geometry of its own: its bounds are the box round its members' bounds, and
            // its reference point is the middle of that box.
            var u: CGRect?
            groupMembers = try members(of: instance)
            for member in groupMembers {
                let r = try bounds(member)
                u = u.map { $0.union(r) } ?? r
            }
            b = u ?? .zero
            turning = .rect(b)
            reference = CGPoint(x: b.midX, y: b.midY)
        default:
            b = try rect("rect")
            reference = b.origin
        }
        // A turned instance's bounds are the box round its geometry turned about its pivot, at
        // its place: the angle a `turn` has left, or else its `turn` key.
        let unturned = b
        var turned = 0.0
        var pivot = reference
        if let turning {
            var angle = state[instance.whole]?.angle
            if angle == nil { angle = try number(p + "/turn", locals: l, default: 0, what: "turn") }
            if let angle, angle != 0 {
                pivot = doc.expressions[p + "/pivot/0"] != nil ? try point("pivot") : reference
                b = Turning.box(of: turning, turned: angle, about: pivot)
                turned = angle
            }
        }
        let place = state[instance.whole]?.place
        if up == 0 {
            guard let place else { return b }
            return b.offsetBy(dx: place.x - reference.x, dy: place.y - reference.y)
        }
        // In a turned frame. What the instance's place moves it by, in the drawing.
        let shift = place.map { CGVector(dx: $0.x - reference.x, dy: $0.y - reference.y) } ?? CGVector(dx: 0, dy: 0)
        if kind == "text" {
            // Kept upright about its `at`, which the frame turns.
            let at = CGPoint(x: reference.x + shift.dx, y: reference.y + shift.dy)
            let q = Camera.intoFrame(at, up: up)
            return b.offsetBy(dx: shift.dx + q.x - at.x, dy: shift.dy + q.y - at.y)
        }
        if kind == "group", turned == 0 {
            var u: CGRect?
            for member in groupMembers {
                let r = try bounds(member, up: up)
                u = u.map { $0.union(r) } ?? r
            }
            // The group's own place moves its members with it.
            let moved = Camera.intoFrame(CGPoint(x: shift.dx, y: shift.dy), up: up)
            return u.map { $0.offsetBy(dx: moved.x, dy: moved.y) } ?? Camera.box(b.offsetBy(dx: shift.dx, dy: shift.dy), up: up)
        }
        // The geometry turned by its own angle less the frame's, about its pivot, and then moved to
        // where the frame shows the pivot at its place.
        let box = Turning.box(of: turning ?? .rect(unturned), turned: turned - up, about: pivot)
        let q = Camera.intoFrame(CGPoint(x: pivot.x + shift.dx, y: pivot.y + shift.dy), up: up)
        return box.offsetBy(dx: q.x - pivot.x, dy: q.y - pivot.y)
    }

    /// The box text element `name` fills as drawn, at `at` before any verb has moved it: the line of
    /// the entry it shows before the first step, set with its bottom edge or its middle at `at` and
    /// its left, middle or right edge there by its anchor.
    func textBox(_ el: JSONObject, _ name: String, at: CGPoint, locals l: [String: DocumentValue]) throws(EvalFailure) -> CGRect {
        let p = DocumentPath.join("/elements", name)
        let style = el["style"]?.string ?? "body"
        let (size0, anchor0, _) = DocumentFilm.textDefaults[style] ?? DocumentFilm.textDefaults["body"]!
        let size = style == "total" ? Components.totalSize : try number(p + "/size", locals: l, default: size0, what: "size")
        let anchor = el["anchor"]?.string ?? anchor0
        let vanchor = el["vanchor"]?.string ?? "baseline"
        var text = ""
        if let entry = el["text"]?.string { text = try DocumentFilm.runs(of: name, entry: entry, el: el, locals: l, self).map(\.text).joined() }
        return TextExtent.box(text, at: at, size: size, display: style != "label", anchor: anchor, vanchor: vanchor)
    }

    /// The region of part `name` (section 10.1): the box round the bounds of its instances at
    /// their places; nil when it selects nothing. With `up`, in the frame of a picture turned to
    /// show `up` at its top.
    ///
    /// With `samples`, the box round the bounds at each of them: the values of the `vars` that a
    /// step's `set`s change, at every checked value of each change (section 10.1).
    func region(ofPart name: String, up: Double = 0, over samples: [[String: Double]] = []) throws(EvalFailure) -> CGRect? {
        var u: CGRect?
        try forEachSample(samples) { () throws(EvalFailure) in
            let s = try selection(DocumentPath.join("/parts", name))
            for inst in s.instances {
                let r = try bounds(inst.whole, up: up)
                u = u.map { $0.union(r) } ?? r
            }
        }
        return u
    }

    /// Calls `body` with the `vars` at the values they have now, or with each of `samples` laid over
    /// them in turn; they are as they were afterwards. A failure at a sample names its values.
    func forEachSample(_ samples: [[String: Double]], _ body: () throws(EvalFailure) -> Void) throws(EvalFailure) {
        guard !samples.isEmpty else { return try body() }
        let saved = varValues
        defer { varValues = saved }
        for sample in samples {
            for (n, v) in sample { varValues[n] = .number(v) }
            do { try body() } catch {
                var e = error
                e.message += " (with " + sample.sorted { $0.key < $1.key }.map { "\($0.key) at \(Canonical.number($0.value))" }.joined(separator: ", ") + ")"
                throw e
            }
        }
    }

    /// Calls `body` as `forEachSample` does, with the index of the sample, or 0 for the values now.
    func atEachSample(_ samples: [[String: Double]], _ body: (Int) -> Void) {
        guard !samples.isEmpty else { return body(0) }
        let saved = varValues
        defer { varValues = saved }
        for (k, sample) in samples.enumerated() {
            for (n, v) in sample { varValues[n] = .number(v) }
            body(k)
        }
    }
}

/// How the camera frames each shot in a layout with `camera: true` (section 10.3).
struct CameraFraming {
    /// What a shot shows: the view of the drawing, and the region outside which elements are
    /// dimmed (nil when nothing is), and the direction shown at the top, from 0 to 360. Turned, the
    /// view and the region are boxes in the turned picture's frame, held as `Camera` holds them.
    struct Frame: Equatable {
        var view: CGRect
        var region: CGRect?
        var up: Double = 0
        /// The shot's region before its margin, and after it (the box the view was grown from), in the
        /// frame of the picture; nil for a shot that frames the whole drawing. They say what a frame
        /// was made round, and do not make two frames differ.
        var core: CGRect?
        var grown: CGRect?
        /// How far the camera is raised from looking straight down, and the plane the view and the
        /// region lie on, in that plane's own drawing; nil for the ground (`drawing.planes`).
        var tilt: Double = 0
        var plane: String?
        /// The ground point a tilted shot stands above, and the colour role that fills the whole drawing area behind
        /// its planes (`drawing.planes`).
        var from: CGPoint?
        var backdrop: String?

        static func == (a: Frame, b: Frame) -> Bool {
            a.view == b.view && a.region == b.region && a.up == b.up && a.tilt == b.tilt && a.plane == b.plane && a.from == b.from
                && a.backdrop == b.backdrop
        }
    }

    let resolver: Resolver
    let size: CGSize
    let viewport: CGRect
    /// The drawing's extent: the box round every instance seen through the camera, at its place.
    /// With the camera on, the layout's size is the shape of the picture shown, and the drawing
    /// may reach past it.
    let drawing: CGRect
    /// The values of the `vars` that a step's `set`s change, at every checked value of each change,
    /// which a shot is framed over (sections 10.1 and 10.3); empty frames at the values now.
    let samples: [[String: Double]]
    /// The values the drawing's extent is taken over; the same as `samples` unless a shot is framed
    /// at one value with the extent of a whole change (a shot that follows a value, section 10.4).
    let extentSamples: [[String: Double]]

    /// - Parameters:
    ///   - samples: the values the shot's region is taken at; empty takes the values now.
    ///   - extentSamples: the values the drawing's extent is taken at; nil takes `samples`.
    ///   - drawing: the extent, where it has been taken already.
    init(_ r: Resolver, size: CGSize, samples: [[String: Double]] = [], extentSamples: [[String: Double]]? = nil, drawing: CGRect? = nil) {
        resolver = r
        self.size = size
        self.samples = samples
        self.extentSamples = extentSamples ?? samples
        let band = (try? r.number(DocumentPath.join("/layouts", r.layout, "band"), default: 0, what: "band")) ?? 0
        viewport = CGRect(x: 0, y: band, width: size.width, height: max(size.height - band, 1))
        self.drawing = drawing ?? Self.extent(r, samples: extentSamples ?? samples, up: 0) ?? CGRect(origin: .zero, size: size)
    }

    /// The box round the bounds of every instance that is not fixed, at its place and, with `up`, as a
    /// picture turned to show `up` at its top shows them; over `samples`, round the boxes at each.
    /// Only an instance that follows a changing value has other bounds at another sample.
    ///
    /// Only the instances on `plane` count: the ground, for nil (`drawing.planes`).
    static func extent(_ r: Resolver, samples: [[String: Double]], up: Double, plane: String? = nil) -> CGRect? {
        var extent: CGRect?
        let following = r.following.following
        r.atEachSample(samples) { k in
            for (name, el) in r.root["elements"]?.object?.entries ?? [] where el["fixed"] != .bool(true) && r.plane(ofElement: name) == plane {
                if k > 0, !following.contains(name) { continue }
                let n = (try? r.instanceCount(name)) ?? 0
                let repeated = el["repeat"] != nil
                for i in 0..<n {
                    guard let b = try? r.bounds(DocumentInstance(name, repeated ? i : nil), up: up) else { continue }
                    extent = extent.map { $0.union(b) } ?? b
                }
            }
        }
        return extent
    }

    /// `frame(shot)` over `samples`: the shot framed round its region and the drawing's extent at
    /// every one of them, as a step in which a `set` changes a value is framed (section 10.3).
    func frame(_ shot: String?, over samples: [[String: Double]]) throws(EvalFailure) -> Frame {
        samples.isEmpty ? try frame(shot) : try CameraFraming(resolver, size: size, samples: samples).frame(shot)
    }

    func frame(_ shot: String?) throws(EvalFailure) -> Frame {
        guard let shot, let spec = resolver.root["shots"]?[shot]?.object else { return whole(margin: resolver.cameraMargin) }
        let p = DocumentPath.join("/shots", shot)
        guard resolver.doc.requires.contains("drawing.planes") else { return try flatFrame(spec, p) }
        let plane = spec["plane"]?.string.flatMap { $0 == PlaneSpace.ground ? nil : $0 }
        let tilt = try resolver.number(p + "/tilt", default: 0, what: "tilt")
        guard (0...90).contains(tilt) else {
            throw EvalFailure(path: p + "/tilt", message: "shot \(shot)'s tilt is \(Canonical.number(tilt)), and a tilt is from 0 (looking down) to 90 (looking level)")
        }
        try checkPlane(of: shot, spec, plane: plane)
        var f: Frame
        if let plane { f = try planeFrame(spec, p, plane: plane) } else { f = try flatFrame(spec, p) }
        f.tilt = tilt
        f.plane = plane
        f.backdrop = spec["backdrop"]?.string
        if resolver.doc.expressions[p + "/from/0"] != nil {
            let from = CGPoint(x: try resolver.number(p + "/from/0", what: "x"), y: try resolver.number(p + "/from/1", what: "y"))
            try checkStand(of: shot, at: from, f, path: p + "/from")
            f.from = from
        }
        return f
    }

    /// An error where a shot that says where its camera stands looks straight down, or does not face
    /// what it frames: the middle of its view must lie ahead of `from` along `up` (EXP-18).
    func checkStand(of shot: String, at from: CGPoint, _ f: Frame, path: String) throws(EvalFailure) {
        let n = { (x: Double) in Canonical.number((x * 10).rounded() / 10) }
        guard f.tilt > 0 else {
            throw EvalFailure(
                path: path,
                message: "shot \(shot) says where its camera stands, and looks straight down (tilt 0), so it has no line of sight to what it frames; give it a tilt above 0, or remove from")
        }
        let placement = resolver.doc.planeSpace?.placement(f.plane) ?? .ground
        let middle = placement.world(CGPoint(x: f.view.midX, y: f.view.midY))
        guard Camera.standing(above: from, looking: middle, heading: f.up, tilt: f.tilt) == nil else { return }
        var toward = atan2(middle.x - Double(from.x), Double(from.y) - middle.y) * 180 / .pi
        if toward < 0 { toward += 360 }
        throw EvalFailure(
            path: path,
            message: "shot \(shot) stands above \(n(Double(from.x))), \(n(Double(from.y))) facing \(n(f.up)), and the middle of what it frames, at \(n(middle.x)), \(n(middle.y)), is not ahead of it; give the shot an up of \(n(toward)), the direction from where it stands to what it frames, or move what it frames ahead of the camera")
    }

    /// An error where the parts a shot frames do not all lie on the plane the shot is on (EXP-18).
    func checkPlane(of shot: String, _ spec: JSONObject, plane: String?) throws(EvalFailure) {
        let name = plane ?? PlaneSpace.ground
        var found: [(part: String, plane: String)] = []
        for part in spec["frame"]?.array?.compactMap(\.string) ?? [] {
            var seen = Set<String>()
            try resolver.forEachSample(samples) { () throws(EvalFailure) in
                for inst in try resolver.selection(DocumentPath.join("/parts", part)).instances {
                    seen.insert(resolver.plane(ofElement: inst.element) ?? PlaneSpace.ground)
                }
            }
            for s in seen.sorted() { found.append((part, s)) }
        }
        let planes = Set(found.map(\.plane))
        let path = DocumentPath.join("/shots", shot, "frame")
        if planes.count > 1 {
            let list = found.map { "\($0.part) lies on \($0.plane == PlaneSpace.ground ? "the ground" : "the plane \($0.plane)")" }.joined(separator: ", ")
            throw EvalFailure(
                path: path,
                message: "shot \(shot) frames parts on more than one plane (\(list)); a shot frames parts of one plane and may still show the others, so frame the parts of one plane in each shot")
        }
        if let only = planes.first, only != name {
            let there = only == PlaneSpace.ground ? "the ground" : "the plane \(only)"
            let part = found[0].part
            let fix = only == PlaneSpace.ground ? "remove its \"plane\"" : "give it \"plane\": \"\(only)\""
            throw EvalFailure(
                path: path,
                message: "shot \(shot) is on \(name == PlaneSpace.ground ? "the ground" : "the plane \(name)"), and the part \(part) it frames lies on \(there); \(fix), or frame parts of its plane")
        }
    }

    /// A shot on a plane: framed in that plane's own drawing, round its parts and region and the
    /// plane's extent, and not slid against the ground's; `up` gives only the way the camera faces.
    func planeFrame(_ spec: JSONObject, _ p: String, plane: String) throws(EvalFailure) -> Frame {
        var region: CGRect?
        for part in spec["frame"]?.array?.compactMap(\.string) ?? [] {
            if let r = try resolver.region(ofPart: part, over: samples) { region = region.map { $0.union(r) } ?? r }
        }
        if resolver.doc.expressions[p + "/region/0"] != nil {
            let r = CGRect(
                x: try resolver.number(p + "/region/0", what: "x"), y: try resolver.number(p + "/region/1", what: "y"),
                width: try resolver.number(p + "/region/2", what: "width"), height: try resolver.number(p + "/region/3", what: "height"))
            region = region.map { $0.union(r) } ?? r
        }
        let margin = try resolver.number(p + "/margin", default: resolver.cameraMargin, what: "margin")
        let extent = Self.extent(resolver, samples: extentSamples, up: 0, plane: plane) ?? drawing
        let grown = (region ?? extent).insetBy(dx: -margin, dy: -margin)
        var f = framing(grown, within: grown, focused: true)
        f.core = region
        f.grown = grown
        var up = try resolver.number(p + "/up", default: 0, what: "up").truncatingRemainder(dividingBy: 360)
        if up < 0 { up += 360 }
        f.up = up
        return f
    }

    /// A shot on the ground, framed in the drawing.
    func flatFrame(_ spec: JSONObject, _ p: String) throws(EvalFailure) -> Frame {
        var up = try resolver.number(p + "/up", default: 0, what: "up").truncatingRemainder(dividingBy: 360)
        if up < 0 { up += 360 }
        if up != 0 { return try turnedFrame(spec, p, up: up) }
        var region: CGRect?
        for part in spec["frame"]?.array?.compactMap(\.string) ?? [] {
            if let r = try resolver.region(ofPart: part, over: samples) { region = region.map { $0.union(r) } ?? r }
        }
        if resolver.doc.expressions[p + "/region/0"] != nil {
            let r = CGRect(
                x: try resolver.number(p + "/region/0", what: "x"), y: try resolver.number(p + "/region/1", what: "y"),
                width: try resolver.number(p + "/region/2", what: "width"), height: try resolver.number(p + "/region/3", what: "height"))
            region = region.map { $0.union(r) } ?? r
        }
        let margin = try resolver.number(p + "/margin", default: resolver.cameraMargin, what: "margin")
        guard let r = region else { return whole(margin: margin) }
        let grown = r.insetBy(dx: -margin, dy: -margin)
        // A shot whose region contains the drawing's extent dims nothing.
        var f = framing(grown, focused: !grown.contains(drawing))
        f.core = r
        f.grown = grown
        return f
    }

    /// A shot that turns the picture to show `up` at its top (section 10.3): framed as an unturned
    /// shot is, with its region and the drawing's extent taken as boxes in the turned picture's
    /// frame, so the view slides along the picture's own edges.
    func turnedFrame(_ spec: JSONObject, _ p: String, up: Double) throws(EvalFailure) -> Frame {
        var region: CGRect?
        for part in spec["frame"]?.array?.compactMap(\.string) ?? [] {
            if let r = try resolver.region(ofPart: part, up: up, over: samples) { region = region.map { $0.union(r) } ?? r }
        }
        if resolver.doc.expressions[p + "/region/0"] != nil {
            let r = CGRect(
                x: try resolver.number(p + "/region/0", what: "x"), y: try resolver.number(p + "/region/1", what: "y"),
                width: try resolver.number(p + "/region/2", what: "width"), height: try resolver.number(p + "/region/3", what: "height"))
            let turned = Camera.box(r, up: up)
            region = region.map { $0.union(turned) } ?? turned
        }
        let extent = turnedExtent(up)
        let f: Frame
        var grown: CGRect?
        let margin = try resolver.number(p + "/margin", default: resolver.cameraMargin, what: "margin")
        if let r = region {
            grown = r.insetBy(dx: -margin, dy: -margin)
            f = framing(grown!, within: extent, focused: !grown!.contains(extent))
        } else {
            f = framing(extent.insetBy(dx: -margin, dy: -margin), within: extent, focused: false)
        }
        return Frame(view: Camera.held(f.view, up: up), region: f.region.map { Camera.held($0, up: up) }, up: up, core: region, grown: grown)
    }

    /// The drawing's extent in the frame of a picture turned to show `up` at its top: the box round
    /// the bounds of every instance that is not fixed, at its place, as that picture shows them.
    func turnedExtent(_ up: Double) -> CGRect {
        Self.extent(resolver, samples: extentSamples, up: up) ?? Camera.box(drawing, up: up)
    }

    /// The drawing's extent grown by `margin`, which a shot with no region and a step with no shot frame, so
    /// that nothing lies on the edge of the picture (section 10.3).
    func whole(margin: Double) -> Frame { framing(drawing.insetBy(dx: -margin, dy: -margin), focused: false) }

    /// The region grown about its middle to the viewport's shape and, where it fits, slid to lie
    /// inside the box round the drawing's extent and the region; centred on that box where it
    /// does not fit.
    func framing(_ region: CGRect, focused: Bool) -> Frame { framing(region, within: drawing, focused: focused) }

    /// `framing(_:focused:)` with `extent` for the drawing's extent: the box round it in a turned
    /// picture's frame, where every box here is in that frame.
    func framing(_ region: CGRect, within extent: CGRect, focused: Bool) -> Frame {
        var view = region
        let aspect = viewport.width / viewport.height
        if view.width / max(view.height, 1e-9) < aspect {
            let w = view.height * aspect
            view = CGRect(x: view.midX - w / 2, y: view.minY, width: w, height: view.height)
        } else {
            let h = view.width / aspect
            view = CGRect(x: view.minX, y: view.midY - h / 2, width: view.width, height: h)
        }
        let bounds = extent.union(region)
        func slide(_ lo: CGFloat, _ len: CGFloat, _ bLo: CGFloat, _ bLen: CGFloat) -> CGFloat {
            if len >= bLen { return bLo + (bLen - len) / 2 }
            return min(max(lo, bLo), bLo + bLen - len)
        }
        view.origin.x = slide(view.minX, view.width, bounds.minX, bounds.width)
        view.origin.y = slide(view.minY, view.height, bounds.minY, bounds.height)
        return Frame(view: view, region: focused ? region : nil)
    }
}

/// Turning geometry about a point (section 9.5): the angle is in degrees, clockwise on the
/// drawing, whose y grows downward.
enum Turning {
    /// What a box is taken round: the points of a line, arrow or shape, or the rectangle or the
    /// ellipse of a shape.
    enum Geometry {
        case points([CGPoint])
        /// The points and arcs of a shape's outline.
        case entries([OutlineEntry])
        case rect(CGRect)
        case ellipse(CGRect)
    }

    /// `p` turned by `degrees` about `pivot`. A multiple of 30 turns by the exact sine and cosine
    /// of section 6.4, so that a quarter turn lands on whole numbers.
    static func turn(_ p: CGPoint, by degrees: Double, about pivot: CGPoint) -> CGPoint {
        let s = Evaluator.trigonometric(true, degrees: degrees)
        let c = Evaluator.trigonometric(false, degrees: degrees)
        let dx = p.x - pivot.x
        let dy = p.y - pivot.y
        return CGPoint(x: pivot.x + dx * c - dy * s, y: pivot.y + dx * s + dy * c)
    }

    /// The turn as a transform about `pivot`; the identity when it turns nothing.
    static func transform(by degrees: Double, about pivot: CGPoint) -> CGAffineTransform {
        if degrees == 0 { return .identity }
        let s = Evaluator.trigonometric(true, degrees: degrees)
        let c = Evaluator.trigonometric(false, degrees: degrees)
        return CGAffineTransform(a: c, b: s, c: -s, d: c, tx: pivot.x - pivot.x * c + pivot.y * s, ty: pivot.y - pivot.x * s - pivot.y * c)
    }

    /// The box round `geometry` turned by `degrees` about `pivot`: round the turned points, round
    /// the turned corners of a rectangle, and, for an ellipse, round the turned ellipse itself.
    static func box(of geometry: Geometry, turned degrees: Double, about pivot: CGPoint) -> CGRect {
        func round(_ points: [CGPoint]) -> CGRect {
            let turned = points.map { turn($0, by: degrees, about: pivot) }
            let xs = turned.map(\.x)
            let ys = turned.map(\.y)
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return .zero }
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        switch geometry {
        case let .points(points):
            return round(points)
        case let .entries(entries):
            var u: CGRect?
            for entry in entries {
                let r: CGRect =
                    switch entry {
                    case let .point(p): CGRect(origin: degrees == 0 ? p : turn(p, by: degrees, about: pivot), size: .zero)
                    case let .arc(a): a.box(turned: degrees, about: pivot)
                    }
                u = u.map { $0.union(r) } ?? r
            }
            return u ?? .zero
        case let .rect(r):
            return round([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
        case let .ellipse(r):
            // The ellipse's centre turns about the pivot; its own half-extents turn with it.
            let centre = turn(CGPoint(x: r.midX, y: r.midY), by: degrees, about: pivot)
            let s = Evaluator.trigonometric(true, degrees: degrees)
            let c = Evaluator.trigonometric(false, degrees: degrees)
            let a = r.width / 2
            let b = r.height / 2
            let hx = (a * a * c * c + b * b * s * s).squareRoot()
            let hy = (a * a * s * s + b * b * c * c).squareRoot()
            return CGRect(x: centre.x - hx, y: centre.y - hy, width: 2 * hx, height: 2 * hy)
        }
    }
}

/// The size of a line of text in the faces the stage sets it in when it is given none of its own:
/// the system's bold face for a display line and its regular face for a small one. A stage given
/// other faces draws a line a little wider or narrower than this.
enum TextExtent {
    /// The box a line of `text` fills when set with its bottom edge (`vanchor` `baseline`) or its
    /// middle (`middle`) at `at.y` and its left, middle or right edge at `at.x`, for the anchor
    /// `start`, `middle` or `end`.
    static func box(_ text: String, at: CGPoint, size: Double, display: Bool, anchor: String, vanchor: String = "baseline") -> CGRect {
        let (width, height) = measure(text, size: size, display: display)
        let x = anchor == "start" ? at.x : anchor == "end" ? at.x - width : at.x - width / 2
        return CGRect(x: x, y: at.y - (vanchor == "middle" ? height / 2 : height), width: width, height: height)
    }

    static func measure(_ text: String, size: Double, display: Bool) -> (width: CGFloat, height: CGFloat) {
        guard !text.isEmpty else { return (0, 0) }
        let face = CTFontCreateUIFontForLanguage(display ? .emphasizedSystem : .system, CGFloat(size), nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): face])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return (width, ascent + descent + leading)
    }
}

// MARK: what lies at the edge of the picture

/// An instance the picture shows at, or a sliver past, one of its edges, undimmed (EXP-18).
public struct PictureEdge: Equatable, Sendable {
    public enum Side: String, Sendable { case left, right, top, bottom }

    /// The instance as a document names it, such as `moonLit[6]`.
    public var id: String
    public var side: Side
    /// How far inside the edge the instance's box lies, in the drawing's units; negative where the edge cuts it.
    public var distance: Double
}

/// Where each instance a scene draws lies against the edges of its picture, taken from the boxes the
/// stage draws and not from the document's own bounds, so that a stroke's width, a text's size and a
/// turned shape count as they are seen.
enum PictureEdges {
    /// An instance within this share of the picture's shorter side of an edge, on the inside, is at it.
    static let touching = 0.01
    /// An instance an edge cuts by a share of its own size between these is a cut that was probably not meant: a
    /// smaller cut is a stroke running off the picture, and a larger one an instance entering or leaving it.
    static let cut = 0.02...0.5

    struct Item {
        var id: String
        /// The box the instance covers in the picture, in the scene's units; nil without a camera.
        var box: CGRect?
        /// The box it covers in the drawing's units, before the camera.
        var drawn: CGRect
        var opacity: Double
        var dimming: Double
    }

    /// The instance `id` of a scene element as a document writes it: `moon.6` is `moon[6]`.
    static func name(_ id: String) -> String {
        var out = ""
        for part in id.split(separator: ".", omittingEmptySubsequences: false) {
            if !out.isEmpty, Int(part) != nil { out += "[\(part)]" } else { out += (out.isEmpty ? "" : ".") + part }
        }
        return out
    }

    /// Every visible instance of `scene` that is not fixed, a group's members one by one, other than the
    /// ones of the elements in `excluding`.
    static func items(_ scene: Scene, excluding: Set<String> = []) -> [Item] {
        let camera = scene.camera
        var out: [Item] = []
        func visit(_ e: SceneElement, _ outer: CGAffineTransform, _ opacity: Double, _ dimming: Double, fixed: Bool) {
            guard e.isVisible, !fixed, !e.fixed, !excluding.contains(String(e.id.split(separator: ".").first ?? "")) else { return }
            let t = e.transform.concatenating(outer)
            let o = opacity * e.opacity
            if case let .group(children) = e.kind {
                for c in children { visit(c, t, o, dimming, fixed: fixed) }
                return
            }
            guard let drawn = box(e, through: t, camera: nil) else { return }
            out.append(Item(id: e.id, box: camera.flatMap { box(e, through: t.concatenating($0.transform), camera: $0) }, drawn: drawn, opacity: o, dimming: dimming))
        }
        for e in scene.elements { visit(e, .identity, 1, camera?.dimming(of: e) ?? 0, fixed: false) }
        return out
    }

    /// The box `e` covers where `m` takes its drawing: the box round its outline and half its stroke, its text as
    /// set, or its arrow with its head. With `camera`, `m` ends in its transform, and a text in a turned picture
    /// stays level about its anchor, as the stage turns it back.
    private static func box(_ e: SceneElement, through m: CGAffineTransform, camera: Camera?) -> CGRect? {
        func around(_ points: [CGPoint]) -> CGRect? {
            guard let f = points.first else { return nil }
            return points.dropFirst().reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        let k = hypot(m.a, m.b)
        switch e.kind {
        case let .shape(outline, paint):
            let half = paint.stroke != nil && paint.progress > 0 ? paint.width / 2 : 0
            return StageDrawing.path(outline).applying(m).boundingRect.insetBy(dx: -half * k, dy: -half * k)
        case let .words(text, set):
            let anchor = set.anchor == .leading ? "start" : set.anchor == .trailing ? "end" : "middle"
            let local = TextExtent.box(text, at: set.at, size: set.size, display: set.display, anchor: anchor)
            guard let camera, camera.up != 0 else { return local.applying(m) }
            let at = set.at.applying(m)
            return CGRect(x: at.x + (local.minX - set.at.x) * k, y: at.y + (local.minY - set.at.y) * k, width: local.width * k, height: local.height * k)
        case let .arrow(points, _, _):
            let width = e.strokeWidth ?? Components.tradeWidth
            let head = Components.arrowHead(endingPath: points, scale: Components.arrowHeadScale(forWidth: width))
            return around(points + head)?.insetBy(dx: -width / 2, dy: -width / 2).applying(m)
        default:
            var plain = e
            plain.transform = .identity
            return plain.bounds?.applying(m)
        }
    }

    /// The box each visible instance of `scene` that is not fixed is drawn in, in the drawing's units.
    static func bounds(in scene: Scene) -> [(id: String, box: CGRect)] {
        items(scene).map { (name($0.id), $0.drawn) }
    }

    /// The instances of `scene` at an edge of its picture, nearest first, and nil where the picture is not
    /// judged: no camera, or a shot seen in space, which a tilted picture's own checks cover.
    static func edges(in scene: Scene, excluding: Set<String> = []) -> [PictureEdge]? {
        guard let camera = scene.camera, !PlaneStage.draws(scene) else { return nil }
        let picture = camera.viewport
        let scale = Double(camera.scale)
        let near = touching * Double(min(picture.width, picture.height))
        var found: [(edge: PictureEdge, gap: Double)] = []
        for item in items(scene, excluding: excluding) where item.opacity >= 0.05 && item.dimming < 0.01 {
            guard let b = item.box else { continue }
            var sides: [(PictureEdge.Side, Double)] = []
            if b.width < picture.width { sides += [(.left, Double(b.minX - picture.minX)), (.right, Double(picture.maxX - b.maxX))] }
            if b.height < picture.height { sides += [(.top, Double(b.minY - picture.minY)), (.bottom, Double(picture.maxY - b.maxY))] }
            guard let (side, gap) = sides.min(by: { $0.1 < $1.1 }) else { continue }
            let along = Double(side == .left || side == .right ? b.width : b.height)
            let share = max(0, -gap) / max(along, 1e-9)
            guard (gap >= -0.005 && gap < near) || cut.contains(share) else { continue }
            found.append((PictureEdge(id: name(item.id), side: side, distance: gap / max(scale, 1e-9)), gap))
        }
        return found.sorted { $0.gap < $1.gap }.map(\.edge)
    }
}
