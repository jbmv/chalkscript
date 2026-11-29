import CoreGraphics
import Foundation

/// A resolved document's watched part as pictures (EXP-11, EXP-19): every instance it draws, each
/// step's tracks, the state each step starts from and its still, and the camera's frames. Plain
/// values, built once, so a picture at any moment is computed without evaluating the document.
struct DocumentFilm: Sendable {
    let painter: DocumentPainter
    /// Per step, its tracks, in the order their actions start.
    let tracks: [[Track]]
    /// The state before each step: index 0 is the state before the first. A step starts from
    /// the one before it, less its marks (section 12.7).
    let carried: [[InstanceLook]]
    /// Each step's still: every action at its end, marks included (section 18).
    let stills: [[InstanceLook]]
    let cameraOn: Bool
    let cameras: [String: Camera]
    let wholeCamera: Camera?
    let opening: String?
    let cameraMove: CameraMove
    /// Per step, the changes of `vars` values its `set`s make, in the order they start.
    let valueTracks: [[ValueTrack]]
    /// The values before each step: index 0 is before the first.
    let carriedValues: [[String: Double]]
    /// The values at the end of each step, marks included.
    let stillValues: [[String: Double]]
    /// Evaluates the instances that follow a changing value; nil when none does.
    let follow: FollowEvaluator?
    /// Per step, the camera it holds where its shot is framed round what its changes cover, or at
    /// values other than the document's starting ones (section 10.3); nil where the shot's own camera is.
    let stepCameras: [Camera?]
    /// Per step, the camera that follows a value the step changes, where its shot says so.
    let followCameras: [Int: FollowCamera]
    /// Per step, its `frame`s, in the order they start (section 13.15).
    let frameMoves: [[FrameMove]]

    func camera(_ shot: String?) -> Camera? {
        guard cameraOn else { return nil }
        return shot.flatMap { cameras[$0] } ?? wholeCamera
    }

    /// The camera step `step` holds once its lead is over: its shot framed for the step (section
    /// 10.3), which is the shot's own camera when the step changes no value.
    func camera(step: Int, shot: String?) -> Camera? {
        guard cameraOn else { return nil }
        return stepCameras[step] ?? camera(shot)
    }

    /// The camera step `step` ends on: its last `frame`'s shot, or else its own shot as `camera(step:shot:)`
    /// frames it. The step's still is framed on it, and the next step's lead begins from it.
    func endCamera(step: Int, shot: String?) -> Camera? {
        guard cameraOn else { return nil }
        return frameMoves[step].last?.camera ?? camera(step: step, shot: shot)
    }

    func scene(_ looks: [InstanceLook], camera: Camera?) -> Scene { painter.scene(looks, camera: camera) }

    /// The scene of `looks` with the changing values at `values`: the instances that follow them
    /// evaluated again.
    func scene(_ looks: [InstanceLook], values: [String: Double], camera: Camera?) -> Scene {
        guard let follow else { return painter.scene(looks, camera: camera) }
        let (instances, adjusted) = follow.adjusted(looks, at: values)
        var p = DocumentPainter(roles: painter.roles, instances: instances, size: painter.size, camera: painter.camera)
        p.groups = painter.groups
        p.space = painter.space
        p.ordered = painter.ordered
        return p.scene(adjusted, camera: camera)
    }

    /// The changing values `t` seconds into step `step`.
    func values(_ step: Int, at t: Double, holdingAt wait: Double? = nil) -> [String: Double] {
        var v = carriedValues[step]
        for track in valueTracks[step] { track.apply(at: t, holdingAt: wait, to: &v) }
        return v
    }
}

extension DocumentFilm {
    /// Builds the film of `resolved`, with `r` evaluating the document for the same problem,
    /// layout, wording, locale and playback. What this player does not draw yet is refused with
    /// a `capability` failure that names it (section 2.3: it must not draw an approximation).
    init(_ resolved: ResolvedExplainer, resolver r: Resolver) throws(EvalFailure) {
        let doc = r.doc
        let style = DocumentStyle(doc)
        let roles = DocumentRoles(colours: doc.colours, overrides: doc.overridingColours)
        // Every instance, in draw order (section 9.1): by z (a group without one, by the highest of its
        // members', section 9.6), then by element name in code point order, then by index.
        var drawn: [(z: Double, name: [UInt32], index: Int, inst: DrawnInstance)] = []
        // What fails for one instance does not stop the others being built, so a refusal names
        // every fault the problem shows, one for each place (EXP-19).
        var failures: [EvalFailure] = []
        for name in r.root["elements"]?.object?.keys ?? [] {
            let n: Int
            do { n = try r.instanceCount(name) } catch {
                failures.append(error)
                continue
            }
            let repeated = r.root["elements"]?[name]?["repeat"] != nil
            for k in 0..<n {
                do {
                    let instance = DocumentInstance(name, repeated ? k : nil)
                    let built = try Self.drawn(instance, r, roles)
                    drawn.append((built.z, Array(name.unicodeScalars.map(\.value)), k, built))
                } catch { failures.append(error) }
            }
        }
        if let all = EvalFailure(collecting: failures) { throw all }
        let layers = Self.groupLayers(drawn.map(\.inst), resolver: r)
        for k in drawn.indices {
            guard let layer = layers[drawn[k].inst.instance] else { continue }
            drawn[k].z = layer
            drawn[k].inst.layer = layer
        }
        drawn.sort { a, b in
            if a.z != b.z { return a.z < b.z }
            if a.name != b.name { return a.name.lexicographicallyPrecedes(b.name) }
            return a.index < b.index
        }
        let instances = drawn.map(\.inst)
        var index: [DocumentInstance: Int] = [:]
        for (k, i) in instances.enumerated() { index[i.instance] = k }

        // The camera's frames (section 10.3).
        cameraOn = resolved.camera
        opening = r.root["opening"]?.string
        var cams: [String: Camera] = [:]
        let framing = resolved.camera ? CameraFraming(r, size: resolved.size) : nil
        if let framing {
            func camera(_ f: CameraFraming.Frame, _ name: String?) -> Camera { framing.camera(f, shot: name, dim: style.camera.dim) }
            for name in r.root["shots"]?.object?.keys ?? [] {
                do { cams[name] = camera(try framing.frame(name), name) } catch { failures.append(error) }
            }
            var whole: Camera?
            do { whole = camera(try framing.frame(nil), nil) } catch { failures.append(error) }
            wholeCamera = whole
        } else {
            wholeCamera = nil
        }
        cameras = cams
        cameraMove = CameraMove(at: style.camera.at, duration: style.camera.duration, easingName: style.camera.easing,
            easing: style.easing(style.camera.easing))
        // The members of each group, in draw order, which the group draws inside its own layer.
        var groups: [Int: [Int]] = [:]
        var groupOf: [DocumentInstance: DocumentInstance] = [:]
        for (k, drawn) in instances.enumerated() {
            guard case .group = drawn.shape else { continue }
            do {
                for m in try r.members(of: drawn.instance) {
                    if let other = groupOf[m] {
                        failures.append(EvalFailure(
                            path: DocumentPath.join("/elements", drawn.instance.element, "members"),
                            message: "\(m) is a member of both \(other) and \(drawn.instance); an instance is in at most one group"))
                        continue
                    }
                    groupOf[m] = drawn.instance
                    if let at = index[m] { groups[k, default: []].append(at) }
                }
                groups[k]?.sort()
            } catch { failures.append(error) }
        }
        var painter = DocumentPainter(roles: roles, instances: instances, size: resolved.size, camera: resolved.camera)
        painter.groups = groups
        painter.space = doc.planeSpace
        painter.ordered = !r.following.ordering.isEmpty
        if let space = painter.space { failures += Self.crossingPlanes(space, instances: instances) }
        self.painter = painter

        // The values a `set` changes, as they are before the first step, and the instances that
        // follow them.
        let analysis = r.following
        var initial: [String: Double] = [:]
        for name in analysis.changing.sorted() {
            if case let .number(n)? = try? r.value(of: name) { initial[name] = n }
        }
        let followers = instances.indices.filter { analysis.following.contains(instances[$0].instance.element) }
        let follow = followers.isEmpty ? nil : FollowEvaluator(resolver: r, roles: roles, base: instances, followers: followers, initial: initial)
        var carriedValues = [initial]
        var stillValues: [[String: Double]] = []
        var valueTracks: [[ValueTrack]] = []
        var stepCameras: [Camera?] = []
        var followCameras: [Int: FollowCamera] = [:]
        var frameMoves: [[FrameMove]] = []

        var carried = [instances.map(\.start)]
        var stills: [[InstanceLook]] = []
        var tracks: [[Track]] = []
        for step in resolved.steps {
            let before = carried.last!
            // A drag leaves its value where the viewer let go of the handle, and the step goes on from there.
            for (name, value) in step.startValues { carriedValues[carriedValues.count - 1][name] = value }
            let changes = Self.valueTracks(step, from: carriedValues.last!, style: style, followers: analysis, instances: instances)
            if let follow { Self.check(changes, from: carriedValues.last!, follow, instances: instances, failures: &failures) }
            valueTracks.append(changes)
            // The step's shot framed round what its changes cover: the resolver frames it the same way
            // to decide the lead, at the values and places the step begins with.
            let (stepCamera, followCamera) = Self.stepCamera(
                step, framing: framing, changes: changes, carried: carriedValues.last!, initial: initial, dim: style.camera.dim, r, failures: &failures)
            stepCameras.append(stepCamera)
            if let followCamera { followCameras[valueTracks.count - 1] = followCamera }
            frameMoves.append(Self.frameMoves(
                step, framing: framing, cameras: cams, changes: changes, carried: carriedValues.last!, initial: initial, style: style, failures: &failures))
            var stillV = carriedValues.last!
            var nextV = carriedValues.last!
            for t in changes { t.apply(at: .infinity, to: &stillV) }
            for t in changes where !t.mark { t.apply(at: .infinity, to: &nextV) }
            stillValues.append(stillV)
            carriedValues.append(nextV)
            let built = Self.tracks(step, from: before, instances: instances, index: index, style: style, roles: roles, r, failures: &failures)
            var still = before
            var next = before
            for t in built { t.apply(at: .infinity, to: &still) }
            for t in built where !t.mark { t.apply(at: .infinity, to: &next) }
            tracks.append(built)
            stills.append(still)
            carried.append(next)
            // What the step leaves for the next step's selections (section 7).
            r.applyEffects(step.actions)
        }
        if let all = EvalFailure(collecting: failures) { throw all }
        self.tracks = tracks
        self.carried = carried
        self.stills = stills
        self.valueTracks = valueTracks
        self.carriedValues = carriedValues
        self.stillValues = stillValues
        self.follow = follow
        self.stepCameras = stepCameras
        self.followCameras = followCameras
        self.frameMoves = frameMoves
    }

    /// The failures for each pair of planes whose drawn extents cross (EXP-18): the box round the
    /// bounds of the instances on each plane, which are not fixed, as the film begins.
    static func crossingPlanes(_ space: PlaneSpace, instances: [DrawnInstance]) -> [EvalFailure] {
        var extent: [String: CGRect] = [:]
        for inst in instances where !inst.fixed {
            guard let plane = space.planeOf[inst.instance.element], !inst.bounds.isNull else { continue }
            extent[plane] = extent[plane].map { $0.union(inst.bounds) } ?? inst.bounds
        }
        let ground = instances.filter { !$0.fixed && space.planeOf[$0.instance.element] == nil && !$0.bounds.isNull }
            .map(\.bounds).reduce(nil) { (u: CGRect?, b: CGRect) in u.map { $0.union(b) } ?? b }
        var named = extent.map { (plane: String?($0.key), box: $0.value) }.sorted { ($0.plane ?? "") < ($1.plane ?? "") }
        if let ground { named.insert((nil, ground), at: 0) }
        var out: [EvalFailure] = []
        for (k, a) in named.enumerated() {
            for b in named[(k + 1)...] where space.cross(a.plane, a.box, b.plane, b.box) {
                let (x, y) = (a.plane ?? PlaneSpace.ground, b.plane ?? PlaneSpace.ground)
                let on = b.plane ?? a.plane ?? ""
                out.append(EvalFailure(
                    path: DocumentPath.join("/planes", on),
                    message: "the drawings on the planes \(x) and \(y) cross each other, and a plane is drawn whole, in front of or behind another; move or tilt one of them so that they touch along an edge at most"))
            }
        }
        return out
    }

    /// A step's `frame`s, each landing on its shot framed as the step's own shot is framed for the step
    /// (section 13.15): over the checked values of its changes, or at the values it begins with.
    static func frameMoves(
        _ step: ResolvedStep, framing: CameraFraming?, cameras: [String: Camera], changes: [ValueTrack], carried: [String: Double],
        initial: [String: Double], style: DocumentStyle, failures: inout [EvalFailure]
    ) -> [FrameMove] {
        let samples = ChangeSpan.samples(carried: carried, initial: initial, changes.map(ChangeSpan.init))
        var out: [FrameMove] = []
        for a in step.frames {
            guard let shot = a.shot else { continue }
            var camera: Camera?
            if let framing {
                do throws(EvalFailure) {
                    camera = samples.isEmpty ? cameras[shot] : framing.camera(try framing.frame(shot, over: samples), shot: shot, dim: style.camera.dim)
                } catch { failures.append(error) }
            }
            let ease = a.ease ?? style.camera.easing
            out.append(FrameMove(shot: shot, start: a.start, duration: a.duration, easing: style.easing(ease), easingName: ease, camera: camera, path: a.path))
        }
        return out
    }

    /// The camera a step holds when its shot is framed over the checked values of its changes, or at
    /// the values it begins with where they are not the document's starting ones; nil when its shot's
    /// own camera is the step's. For a shot that follows a value the step changes, the camera it holds
    /// once the change is over, and the camera that follows the value.
    static func stepCamera(
        _ step: ResolvedStep, framing: CameraFraming?, changes: [ValueTrack], carried: [String: Double], initial: [String: Double], dim: Double,
        _ r: Resolver, failures: inout [EvalFailure]
    ) -> (camera: Camera?, follow: FollowCamera?) {
        guard let framing else { return (nil, nil) }
        let spans = changes.map(ChangeSpan.init)
        do {
            if let shot = step.shot, let value = Resolver.followedValue(of: shot, in: r.root),
                let change = spans.first(where: { $0.name == value })
            {
                let frames = try r.followFrames(shot: shot, change: change, spans: spans, carried: carried, initial: initial, size: framing.size)
                let cameras = frames.map { framing.camera($0, shot: shot, dim: dim) }
                return (cameras.last, FollowCamera(value: value, from: change.from, to: change.to, frames: cameras))
            }
            let samples = ChangeSpan.samples(carried: carried, initial: initial, spans)
            guard !samples.isEmpty else { return (nil, nil) }
            return (framing.camera(try framing.frame(step.shot, over: samples), shot: step.shot, dim: dim), nil)
        } catch {
            failures.append(error)
            return (nil, nil)
        }
    }

    /// A step's changes of values, in the order they start, each from the value it finds.
    static func valueTracks(
        _ step: ResolvedStep, from carried: [String: Double], style: DocumentStyle, followers: FollowAnalysis, instances: [DrawnInstance]
    ) -> [ValueTrack] {
        ChangeSpan.of(step.actions, from: carried).map { a, span in
            let ease = a.ease ?? "linear"
            return ValueTrack(
                name: span.name, from: span.from, to: span.to, start: span.start, duration: span.duration, easing: style.easing(ease), easingName: ease,
                mark: a.mark, path: a.path, follows: Self.followed(by: span.name, followers: followers, instances: instances))
        }
    }

    /// The elements that follow `name`, in draw order.
    static func followed(by name: String, followers: FollowAnalysis, instances: [DrawnInstance]) -> [String] {
        var out: [String] = []
        for inst in instances where followers.following.contains(inst.instance.element) && !out.contains(inst.instance.element) {
            if followers.byValue[name]?.contains(inst.instance.element) == true { out.append(inst.instance.element) }
        }
        return out
    }

    /// The number of values each change is checked at, from its start to its end.
    static let checkedValues = 33

    /// Evaluates every follower at the values of each change in `changes` (section 6.6), and adds a
    /// failure, with the value it happened at, for each instance that fails.
    static func check(
        _ changes: [ValueTrack], from carried: [String: Double], _ follow: FollowEvaluator, instances: [DrawnInstance],
        failures: inout [EvalFailure]
    ) {
        for track in changes {
            for k in 0..<checkedValues {
                var values = carried
                for earlier in changes where earlier.start < track.start { values[earlier.name] = earlier.to }
                let at = k == checkedValues - 1 ? track.to : mix(track.from, track.to, Double(k) / Double(checkedValues - 1))
                values[track.name] = at
                for (_, result) in follow.evaluate(at: values).sorted(by: { $0.key < $1.key }) {
                    guard case var .failure(e) = result else { continue }
                    e.message += " (with \(track.name) at \(Canonical.number(at)))"
                    e.time = track.start + track.duration * Double(k) / Double(checkedValues - 1)
                    failures.append(e)
                }
            }
        }
    }

    /// The size, anchor and ink a text element has by style (section 9.2).
    static let textDefaults: [String: (Double, String, String)] = [
        "equation": (Components.equationSize, "middle", "text"), "total": (Components.totalSize, "middle", "result"),
        "label": (Components.labelSize, "start", "muted"), "note": (22, "middle", "muted"), "body": (26, "middle", "text"),
    ]

    /// One instance's geometry at its place and its state before the first step.
    static func instance(_ inst: DocumentInstance, _ r: Resolver, _ roles: DocumentRoles) throws(EvalFailure) -> DrawnInstance {
        let name = inst.element
        let p = DocumentPath.join("/elements", name)
        let el = r.root["elements"]?[name]?.object ?? JSONObject()
        let kind = el["kind"]?.string ?? ""
        let l = try r.instanceLocals(inst)
        func number(_ key: String, _ d: Double? = nil) throws(EvalFailure) -> Double { try r.number(p + "/" + key, locals: l, default: d, what: key) }
        func point(_ key: String) throws(EvalFailure) -> CGPoint { CGPoint(x: try number(key + "/0"), y: try number(key + "/1")) }
        func refuse(_ key: String, _ message: String) -> EvalFailure { EvalFailure(path: key.isEmpty ? p : p + "/" + key, message: message, code: .capability) }
        func role(_ key: String, fill: Bool = false) throws(EvalFailure) -> Ink? {
            guard let s = el[key]?.string else { return nil }
            guard let ink = roles.ink(s, fill: fill) else { throw refuse(key, PlayerRefusal.inkRole(s)) }
            return ink
        }
        func hue(_ key: String) throws(EvalFailure) -> Hue? {
            guard let s = el[key]?.string else { return nil }
            guard let hue = roles.hue(s) else { throw refuse(key, PlayerRefusal.hue(kind, s)) }
            return hue
        }
        let bounds = try r.bounds(inst)
        let shape: InstanceShape
        let reference: CGPoint
        var text: [TextRun] = []
        switch kind {
        case "text":
            let style = el["style"]?.string ?? "body"
            let (size0, anchor0, ink0) = Self.textDefaults[style] ?? Self.textDefaults["body"]!
            let at = try point("at")
            let size = try number("size", size0)
            let anchor = el["anchor"]?.string ?? anchor0
            let vanchor = el["vanchor"]?.string ?? "baseline"
            let ink = el["ink"]?.string ?? ink0
            if roles.ink(ink, fill: false) == nil { throw refuse("ink", PlayerRefusal.inkRole(ink)) }
            if style == "equation" && (anchor != "middle" || ink != "text") {
                throw refuse("", PlayerRefusal.equation)
            }
            if style == "total" && (anchor != "middle" || ink != "result") {
                throw refuse("", PlayerRefusal.total)
            }
            for (run, v) in el["runs"]?.object?.entries ?? [] {
                if let ri = v["ink"]?.string, style != "equation" || (ri != "result" && ri != "text" && roles.colours[ri] == nil) {
                    throw refuse("runs/\(run)/ink", PlayerRefusal.runInk)
                }
            }
            if let entry = el["text"]?.string { text = try runs(of: name, entry: entry, el: el, locals: l, r) }
            shape = .text(at: at, style: style, size: size, ink: ink, anchor: anchor, vanchor: vanchor)
            reference = at
        case "line":
            let divider = el["style"]?.string == "divider"
            let from = try point("from")
            shape = .line(from: from, to: try point("to"), divider: divider, ink: try role("ink") ?? (divider ? .line : .pencil))
            reference = from
        case "arrow":
            func end(_ key: String) throws(EvalFailure) -> CGPoint {
                if case .string = el[key] {
                    let s = try r.selection(p + "/" + key, locals: l)
                    guard s.count == 1, let one = s.instances.first else {
                        throw EvalFailure(path: p + "/" + key, message: "an arrow's \(key) selects \(s.count) instances, not one")
                    }
                    let b = try r.bounds(one.whole)
                    return CGPoint(x: b.midX, y: b.minY - 8)
                }
                return try point(key)
            }
            let from = try end("from")
            let to = try end("to")
            var points = [from, to]
            if el["y"] != nil {
                let y = try number("y")
                points = [from, CGPoint(x: from.x, y: y), CGPoint(x: to.x, y: y), to]
            }
            guard let op = try hue("ink") else { throw refuse("ink", "an arrow has no ink") }
            shape = .arrow(points, op)
            reference = from
        case "outline":
            let style = el["style"]?.string ?? "box"
            var op: Hue?
            switch style {
            case "box", "ring": op = try hue("ink")
            default:
                if el["ink"] != nil { throw refuse("ink", PlayerRefusal.outlineInk(style)) }
            }
            shape = .outline(bounds, style: style, op: op)
            reference = bounds.origin
        case "shape":
            let fill = try role("fill", fill: true)
            let stroke = try role("ink")
            let outline: Outline
            if el["points"] != nil {
                let entries = try r.outlineEntries(inst, locals: l)
                outline = OutlineEntry.outline(entries, closed: el["closed"] == .bool(true))
                reference = entries.first?.start ?? .zero
            } else if el["ellipse"] != nil {
                outline = .ellipse(bounds)
                reference = bounds.origin
            } else {
                outline = .rect(bounds, corner: CGFloat(try number("corner", 0)))
                reference = bounds.origin
            }
            shape = .shape(outline, fill: fill, stroke: stroke)
        case "group":
            var box: CGRect?
            for member in try r.members(of: inst) {
                let b = try r.bounds(member)
                box = box.map { $0.union(b) } ?? b
            }
            let members = box ?? .zero
            // A group turns only if all its members have geometry that turns.
            if el["turn"] != nil { try r.checkGroupTurns(inst, p + "/turn") }
            shape = .group(members)
            reference = CGPoint(x: members.midX, y: members.midY)
        default:
            shape = .piece(kind: kind, rect: bounds)
            reference = bounds.origin
        }
        var look = InstanceLook(
            opacity: try number("start/opacity", 1), progress: try number("start/progress", 1), position: reference, place: reference)
        look.text = text
        // The angle the instance is drawn at and the point it turns about (section 9.5).
        let turns = DocumentChecker.turnableKinds.contains(kind)
        if turns { look.turn = try number("turn", 0) }
        let pivoted = turns && el["pivot"] != nil
        let pivot = pivoted ? try point("pivot") : reference
        switch el["look"]?.string {
        case "traded": look.look = .traded
        case "counted": look.look = .counted
        default: look.look = .pencil
        }
        var drawn = DrawnInstance(
            instance: inst, shape: shape, reference: reference, bounds: bounds, fixed: el["fixed"] == .bool(true), start: look, pivot: pivot,
            pivoted: pivoted)
        if kind == "outline", el["around"] != nil { drawn.hollow = try r.selection(p + "/around", locals: l).isEmpty }
        if DocumentChecker.strokedKinds.contains(kind), el["width"] != nil {
            let width = try number("width")
            guard width > 0, width.isFinite else {
                throw EvalFailure(path: p + "/width", message: "width is \(Canonical.number(width)), not a positive number")
            }
            drawn.width = CGFloat(width)
        }
        // The element's own opacity, which may follow a changing value (section 9.7).
        if el["opacity"] != nil {
            let opacity = try number("opacity")
            guard opacity >= 0, opacity <= 1 else {
                throw EvalFailure(path: p + "/opacity", message: "opacity is \(Canonical.number(opacity)), not a number from 0 to 1")
            }
            // A piece is a quantity, which is never drawn below a ghost (section 13.2).
            if case .piece = shape, opacity < Components.ghostOpacity - 1e-12 {
                throw EvalFailure(path: p + "/opacity", message: "opacity is \(Canonical.number(opacity)), and \(inst) is a piece, which is never drawn below a ghost (0.28)")
            }
            drawn.opacity = opacity
        }
        return drawn
    }

    /// The runs of the entry a text element shows (section 9.2): each placeholder a run, named
    /// by the placeholder or by its phrase entry, and the literal text between them.
    static func runs(of element: String, entry name: String, el: JSONObject, locals: [String: DocumentValue], _ r: Resolver) throws(EvalFailure) -> [TextRun] {
        let p = DocumentPath.join("/elements", element)
        // The entry is filled with the instance's own locals: its `i` and its element's `let`.
        r.locals.append(locals)
        defer { r.locals.removeLast() }
        guard let (entry, _, _) = r.filler.lookup(name) else {
            throw EvalFailure(path: p + "/text", message: "there is no entry '\(name)'", code: .ref)
        }
        let source: String? = entry.string ?? entry["text"]?.string
        guard let source else {
            // A forms or select entry is shown whole, as one run.
            return [TextRun(name: nil, text: try r.fill(name, at: p + "/text").shown)]
        }
        let runs = el["runs"]?.object ?? JSONObject()
        var out: [TextRun] = []
        for piece in PlaceholderText(source).pieces {
            switch piece {
            case let .literal(s, _):
                out.append(TextRun(name: nil, text: s))
            case .mark:
                continue
            case let .placeholder(ph):
                let run = ph.run
                let ink = runs[run]?["ink"]?.string
                if let t = runs[run]?["text"]?.string {
                    out.append(TextRun(name: run, text: try r.fill(t, at: DocumentPath.join(p, "runs", run, "text")).shown, ink: ink))
                    continue
                }
                let shown: String
                do {
                    let v = try r.value(of: ph.name)
                    if let phrase = ph.entry {
                        let f = try r.filler.fill(
                            phrase, value: { (x: String) throws(ExpressionError) -> DocumentValue? in try r.value(of: x) },
                            evaluate: { (e: DocumentExpression) throws(ExpressionError) -> DocumentValue in try Evaluator(scope: r).evaluate(e) }, n: v)
                        shown = f.shown
                    } else {
                        guard let v, let s = EntryFiller.shown(v) else {
                            throw EvalFailure(path: p + "/text", message: "{\(ph.name)} cannot be shown in \(element)")
                        }
                        shown = s
                    }
                } catch let e as ExpressionError {
                    throw r.nested ?? EvalFailure(path: p + "/text", at: e.at, message: e.message)
                } catch let e as EntryFiller.Failure {
                    throw EvalFailure(path: e.path, at: e.at, message: e.message, code: e.code)
                } catch let e as EvalFailure {
                    throw e
                } catch {
                    throw EvalFailure(path: p + "/text", message: "\(error)")
                }
                out.append(TextRun(name: run, text: shown, ink: ink))
            }
        }
        return out
    }

    /// The point an `appear` comes from (section 13.1): its `from` as a point, or the middle of the
    /// bounds of the one instance it selects; nil without a `from`.
    static func origin(of a: ResolvedAction, _ p: String, locals: [String: DocumentValue], _ r: Resolver) throws(EvalFailure) -> CGPoint? {
        guard a.verb == "appear" else { return nil }
        if r.doc.expressions[p + "/from"] != nil {
            let s = try r.selection(p + "/from", locals: locals)
            guard s.count == 1, let one = s.instances.first else {
                throw EvalFailure(path: p + "/from", message: "from selects \(s.count) instances, not one")
            }
            let b = try r.bounds(one.whole)
            return CGPoint(x: b.midX, y: b.midY)
        }
        if r.doc.expressions[p + "/from/0"] != nil {
            return CGPoint(x: try r.number(p + "/from/0", locals: locals, what: "x"), y: try r.number(p + "/from/1", locals: locals, what: "y"))
        }
        return nil
    }

    /// A step's tracks, built in the order its actions start, each reading the state it starts
    /// from (the position a `move` sets out from, the opacity a `fade` starts at).
    static func tracks(
        _ step: ResolvedStep, from before: [InstanceLook], instances: [DrawnInstance], index: [DocumentInstance: Int], style: DocumentStyle,
        roles: DocumentRoles, _ r: Resolver, failures: inout [EvalFailure]
    ) -> [Track] {
        var flat: [(action: ResolvedAction, locals: [String: DocumentValue], inEach: Bool)] = []
        for a in step.actions {
            flat.append((a, [:], false))
            for it in a.iterations { for x in it.actions { flat.append((x, it.locals, true)) } }
        }
        let order = flat.indices.sorted { flat[$0].action.start != flat[$1].action.start ? flat[$0].action.start < flat[$1].action.start : $0 < $1 }
        var out: [Track] = []
        func state(at t: Double) -> [InstanceLook] {
            var s = before
            for track in out { track.apply(at: t, to: &s) }
            return s
        }
        // An action that fails leaves no track, and the others are still built.
        func build(_ k: Int) throws(EvalFailure) {
            let (a, locals, inEach) = flat[k]
            let p = a.path
            func refuse(_ message: String) -> EvalFailure { EvalFailure(path: p, message: message, code: .capability) }
            // A `frame` moves the camera, which the player computes from `frameMoves`, not a track.
            if a.verb == "say" || a.verb == "each" || a.verb == "frame" { return }
            let easing = style.easing(a.ease ?? "linear")
            let o = r.doc.json.value(at: p)?.object ?? JSONObject()
            var placement: [CGPoint]?
            if a.verb == "appear", r.doc.expressions[p + "/place"] != nil, case let .placement(pl) = try r.eval(p + "/place", locals: locals) {
                let rect = try r.bounds(pl.source.whole)
                placement = (0..<a.targets.count).map { CGPoint(x: rect.minX + 1, y: rect.minY + CGFloat($0) * rect.height / 10 + 1) }
            }
            var gatherFrom: [DocumentInstance] = []
            if a.verb == "gather" { gatherFrom = try r.selection(p + "/from", locals: locals).instances }
            for (j, target) in a.targets.enumerated() {
                guard let at = index[target.whole] else { continue }
                let l = Resolver.perInstance(locals, j, inEach: inEach)
                let start = a.starts[j]
                let effect: Track.Effect
                switch a.verb {
                case "appear":
                    let rise = try r.number(p + "/rise", locals: l, default: 0, what: "rise")
                    let grow = r.doc.expressions[p + "/grow"] != nil ? try r.number(p + "/grow", locals: l, what: "grow") : nil
                    var entrance: Track.Entrance?
                    if target.part == nil, let origin = try Self.origin(of: a, p, locals: l, r) {
                        // The instance starts with its pivot, or the middle of its bounds, at the point, and
                        // is carried to its place in a straight line as it grows.
                        let inst = instances[at]
                        let base = state(at: start)[at].position
                        let moved = CGVector(dx: base.x - inst.reference.x, dy: base.y - inst.reference.y)
                        let centre = inst.pivoted ? inst.pivot : CGPoint(x: inst.bounds.midX, y: inst.bounds.midY)
                        entrance = Track.Entrance(
                            base: base, offset: CGVector(dx: origin.x - (centre.x + moved.dx), dy: origin.y - (centre.y + moved.dy)))
                    }
                    effect = .appear(rise: rise, grow: grow, place: placement?[j], text: a.text?.shown, entrance: entrance)
                case "fade":
                    let to = o["to"] == .string("ghost") ? Components.ghostOpacity : try r.number(p + "/to", locals: l, what: "to")
                    let now = state(at: start)[at]
                    let from: Double =
                        switch target.part {
                        case let .run(name)?: now.runOpacity[name] ?? 1
                        case .cross?: now.crossOpacity
                        case nil: now.opacity
                        }
                    effect = .fade(from: from, to: to)
                case "draw":
                    effect = .draw
                case "cross":
                    let now = state(at: start)[at]
                    effect = .cross(fade: a.fade, easing: style.easing(style.kindEasing("fade")), from: now.opacity, crossFrom: now.crossOpacity)
                case "tint":
                    guard case .run? = target.part else { throw refuse(PlayerRefusal.tintNeedsRun + "\(target)") }
                    guard let role = o["ink"]?.string, let op = roles.hue(role) else {
                        throw refuse(PlayerRefusal.tintHue)
                    }
                    if case let .text(_, style, _, _, _, _) = instances[at].shape, style != "equation" {
                        throw refuse(PlayerRefusal.tintEquation)
                    }
                    effect = .tint(op)
                case "move":
                    let now = state(at: start)[at]
                    let x0 = now.position
                    var dest = now.place
                    if r.doc.expressions[p + "/to/0"] != nil {
                        dest = CGPoint(x: try r.number(p + "/to/0", locals: l, what: "x"), y: try r.number(p + "/to/1", locals: l, what: "y"))
                    }
                    var frames: [(Double, CGPoint)] = [(0, x0)]
                    let keys = l.merging(["x0": .number(Double(x0.x)), "y0": .number(Double(x0.y))]) { $1 }
                    for (f, v) in (o["via"]?.array ?? []).enumerated() {
                        let fp = p + "/via/\(f)"
                        guard case let .number(offset)? = v.array?.first else { continue }
                        frames.append((offset,
                            CGPoint(x: try r.number(fp + "/1", locals: keys, what: "x"), y: try r.number(fp + "/2", locals: keys, what: "y"))))
                    }
                    frames.append((1, dest))
                    effect = .move(frames)
                    if dest != now.place {
                        // `to` becomes the instance's place, for what selects and frames it later.
                        r.state[target.whole, default: InstanceState()].place = dest
                    }
                case "gather":
                    guard j < gatherFrom.count, let source = index[gatherFrom[j].whole] else { continue }
                    let now = state(at: a.start)
                    effect = .gather(from: now[source].position, to: now[at].place)
                case "look":
                    let value: PieceStyle =
                        switch o["value"]?.string {
                        case "traded": .traded
                        case "counted": .counted
                        default: .pencil
                        }
                    effect = .look(value)
                case "set":
                    effect = .set(a.text?.shown ?? "")
                case "tag":
                    guard let hue = o["ink"]?.string.map({ roles.hue($0) }) ?? .some(.result) else {
                        throw refuse(PlayerRefusal.tagHue)
                    }
                    effect = .tag(a.text?.shown ?? "", hue)
                case "pulse":
                    effect = .pulse
                case "turn":
                    let now = state(at: start)[at]
                    // Without `to`, back to the place's angle: the last `to` a step left, or the
                    // element's own `turn`.
                    var dest = r.state[target.whole]?.angle ?? instances[at].start.turn
                    if r.doc.expressions[p + "/to"] != nil {
                        dest = try r.number(p + "/to", locals: l, what: "to")
                        if !a.mark { r.newAngles.append((target.whole, dest, start)) }
                    }
                    effect = .turn(from: now.turn, to: dest)
                default:
                    throw refuse("this player does not draw the verb '\(a.verb)' yet")
                }
                out.append(Track(
                    target: at, part: target.part, begins: a.start, start: start, duration: a.duration, easing: easing, mark: a.mark, effect: effect))
            }
        }
        for k in order {
            do { try build(k) } catch { failures.append(error) }
        }
        return out
    }
}

/// A `frame` of a step as the player plays it (section 13.15): the camera's move, within the step, from
/// the shot it holds to `shot`. Times are on the step's clock.
struct FrameMove: Sendable {
    var shot: String
    var start: Double
    var duration: Double
    var easing: Easing
    var easingName: String
    /// The camera it lands on; nil in a layout without the camera.
    var camera: Camera?
    /// The JSON Pointer of the action.
    var path: String

    var end: Double { start + duration }

    /// How far the move has got at `t`, eased, 0 to 1; a move that ends at a wait for the voice is
    /// complete while the clock is held there. With no duration, it is a cut: 1 from its start.
    func fraction(at t: Double, holdingAt wait: Double? = nil) -> Double {
        progress(duration > 0 ? Motion.settled(t, toEnd: end, heldAt: wait) : t, start: start, duration: duration, easing)
    }
}

/// The style a document's timing and camera come from: the standard style with the document's
/// own `style` over it (section 16.3).
struct DocumentStyle {
    let root: JSONObject
    let camera: CameraDefaults

    init(_ doc: ExplainerDocument) {
        root = doc.root["style"]?.object ?? JSONObject()
        var c = ExplainerStyle.standard.camera
        let cam = root["motion"]?["camera"]
        if case let .number(n)? = cam?["at"] { c.at = n }
        if case let .number(n)? = cam?["duration"] { c.duration = n }
        if case let .string(s)? = cam?["easing"] { c.easing = s }
        if case let .number(n)? = cam?["margin"] { c.margin = n }
        if case let .number(n)? = cam?["dim"] { c.dim = n }
        camera = c
    }

    /// The curve called `name`: the document's, then the standard style's.
    func easing(_ name: String) -> Easing {
        if name == "linear" { return .linear }
        let a = (root["easings"]?[name]?.array ?? []).compactMap { v -> Double? in if case let .number(n) = v { n } else { nil } }
        if a.count == 4 { return .cubic(a[0], a[1], a[2], a[3]) }
        return ExplainerStyle.standard.easing(named: name) ?? .linear
    }

    /// The default curve's name for a kind of verb.
    func kindEasing(_ kind: String) -> String {
        root["motion"]?["easings"]?[kind]?.string ?? MotionKind(rawValue: kind).flatMap { ExplainerStyle.standard.kindEasings[$0] } ?? "linear"
    }
}
