import CoreGraphics
import Foundation

/// An explainer played from a document (EXP-19): the watched part of an explainer document,
/// resolved for one problem's values, wording, language and playback options, and drawn with the
/// shared components (EXP-13), so that `ExplainerPlayer` and `ExplainerView` play it as they play
/// a Swift template.
///
/// The paced playback is the learner's version and the skippable one the parent's (EXP-8,
/// EXP-9). A document this player cannot draw in full is refused, naming what it does not draw
/// (section 2.3 of the format's reference: it must not draw an approximation).
public struct DocumentExplainer: Explainer {
    public let document: ExplainerDocument
    public let problem: [String: DocumentValue]
    /// The document resolved for the problem and the layout it is drawn in, with the warnings that
    /// the camera's tilted shots give (EXP-18).
    public private(set) var resolved: ResolvedExplainer
    let area: CGSize?
    /// The area the document was laid out for and the one it was given; nil when no area was given.
    public let areaUse: AreaUse?
    let film: DocumentFilm

    /// - Parameters:
    ///   - wording: nil takes the wording the document suggests for the playback's control, or
    ///     else its first.
    ///   - locale: nil is the document's source locale.
    ///   - area: the drawing area, in points; nil is the stage. A document that declares `areas` is
    ///     laid out for the nearest declared shape that fits in it, which `areaUse` reports.
    /// - Throws: `DocumentRefusal` when the document has an error, the problem is outside its
    ///   parameters, the document is not sound for it, or it uses something this player does not
    ///   draw yet.
    public init(
        document: ExplainerDocument, problem: [String: DocumentValue], wording: String? = nil, locale: String? = nil,
        playback: DocumentPlayback = DocumentPlayback(), area: CGSize? = nil
    ) throws(DocumentRefusal) {
        try self.init(document: document, problem: problem, wording: wording, locale: locale, playback: playback, area: area, guided: nil)
    }

    /// The document resolved as the public initialiser resolves it, and, with `guided`, for the
    /// guided parts with what the viewer has done in do it with me (`GuidedDocument`).
    init(
        document: ExplainerDocument, problem: [String: DocumentValue], wording: String?, locale: String?, playback: DocumentPlayback,
        area: CGSize?, guided: GuidedRecord?
    ) throws(DocumentRefusal) {
        let use = area.map { document.areaUse(for: $0) }
        let laidOutFor = use?.used
        let resolved = try document.resolve(
            problem: problem, wording: wording, locale: locale, playback: playback, area: laidOutFor, guided: guided)
        let r = Resolver(
            document, problem: problem, layout: resolved.layout, area: laidOutFor, wording: resolved.wording, locale: resolved.locale, playback: playback)
        r.guided = guided
        do {
            film = try DocumentFilm(resolved, resolver: r)
        } catch {
            throw DocumentRefusal(findings: error.findings(values: problem))
        }
        self.document = document
        self.problem = problem
        self.resolved = resolved
        self.area = laidOutFor
        self.areaUse = use
        if film.painter.space != nil, resolved.camera {
            let found = checkSpace()
            if !found.errors.isEmpty { throw DocumentRefusal(findings: found.errors) }
            self.resolved.findings += found.warnings
        }
        if !film.painter.groups.isEmpty || film.painter.ordered { self.resolved.findings += checkOrder() }
    }

    public var playback: DocumentPlayback { resolved.playback }

    public var appearances: Set<Appearance> { document.appearances }

    /// The skippable playback is played as the parent's version, the paced one as the learner's.
    public var version: ExplainerVersion { resolved.playback.control == .skippable ? .parent : .child }

    public var stepCount: Int { resolved.steps.count }

    public var intro: Line { resolved.intro?.line ?? Line(key: "", display: "", spoken: nil) }

    /// The step's line first, said as it begins; then, at each moment, the waits for the voice and
    /// for marks before the lines said there, since a wait holds for the lines begun before it
    /// (section 12.6).
    public func script(for step: Int) -> StepScript {
        let s = resolved.steps[step]
        var events: [(Double, Int, Int, StepEvent)] = []
        for (k, line) in s.lines.enumerated() where line.spoken || line.caption {
            var l = line.entry.line
            if !line.spoken { l.spoken = nil }
            let first = k == 0 && line.action == nil
            events.append((line.time, first ? 0 : 2, k, StepEvent(line.time, .say(l, caption: line.caption))))
        }
        for (k, t) in s.waits.enumerated() { events.append((t, 1, k, StepEvent(t, .waitForVoice))) }
        // A wait for a mark follows the lines said at its moment, since the line may be the one with the mark.
        for (k, w) in s.markWaits.enumerated() { events.append((w.time, 3, k, StepEvent(w.time, .waitForMark(w.mark)))) }
        events.sort { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }
        return StepScript(duration: s.duration, events: events.map(\.3))
    }

    public func scene(step: Int, at t: Double) -> Scene {
        let s = resolved.steps[step]
        if t >= s.duration { return still(after: step) }
        let wait = Motion.wait(heldAt: t, in: s.holds)
        var looks = film.carried[step]
        for track in film.tracks[step] { track.apply(at: t, holdingAt: wait, to: &looks) }
        return film.scene(looks, values: film.values(step, at: t, holdingAt: wait), camera: camera(step, at: t, holdingAt: wait))
    }

    /// The picture `t` seconds into step `step` with the `vars` values in `changed` held at the numbers it
    /// gives: a drag's handle where the viewer's finger has taken it (section 15.9).
    func scene(step: Int, at t: Double, setting changed: [String: Double]) -> Scene {
        guard !changed.isEmpty else { return scene(step: step, at: t) }
        let s = resolved.steps[step]
        if t >= s.duration {
            return film.scene(
                film.stills[step], values: film.stillValues[step].merging(changed) { $1 }, camera: film.endCamera(step: step, shot: s.shot))
        }
        let wait = Motion.wait(heldAt: t, in: s.holds)
        var looks = film.carried[step]
        for track in film.tracks[step] { track.apply(at: t, holdingAt: wait, to: &looks) }
        return film.scene(
            looks, values: film.values(step, at: t, holdingAt: wait).merging(changed) { $1 }, camera: camera(step, at: t, holdingAt: wait))
    }

    /// `instance`, ready to be drawn at any value of `value`, as it looks `t` seconds into step `step` on its
    /// own clock, for reading a drag (section 15.9). Nil for an instance the drawing has none of.
    func probe(_ instance: DocumentInstance, step: Int, at t: Double, value: String) -> HandleProbe? {
        guard let k = film.painter.instances.firstIndex(where: { $0.instance == instance }) else { return nil }
        let s = resolved.steps[step]
        if t >= s.duration {
            return HandleProbe(film: film, index: k, look: film.stills[step][k], values: film.stillValues[step], name: value)
        }
        let wait = Motion.wait(heldAt: t, in: s.holds)
        var looks = film.carried[step]
        for track in film.tracks[step] { track.apply(at: t, holdingAt: wait, to: &looks) }
        return HandleProbe(film: film, index: k, look: looks[k], values: film.values(step, at: t, holdingAt: wait), name: value)
    }

    public func still(after step: Int) -> Scene {
        guard step >= 0 else { return film.scene(film.carried[0], values: film.carriedValues[0], camera: film.camera(film.opening)) }
        return film.scene(film.stills[step], values: film.stillValues[step], camera: film.endCamera(step: step, shot: resolved.steps[step].shot))
    }

    /// The `vars` values that `set` changes, `t` seconds into step `step` on its own clock, by name
    /// (section 13.9); empty when the document changes none.
    public func values(step: Int, at t: Double) -> [String: Double] {
        guard step >= 0 else { return film.carriedValues[0] }
        let s = resolved.steps[step]
        if t >= s.duration { return film.stillValues[step] }
        return film.values(step, at: t, holdingAt: Motion.wait(heldAt: t, in: s.holds))
    }

    /// The changes of `vars` values that step `step`'s `set` actions make, in the order they start.
    public func valueChanges(step: Int) -> [ValueChange] {
        film.valueTracks[step].map {
            ValueChange(
                name: $0.name, from: $0.from, to: $0.to, start: $0.start, end: $0.start + $0.duration, ease: $0.easingName, mark: $0.mark, path: $0.path,
                follows: $0.follows)
        }
    }

    /// What the camera shows at a moment of a step, for a tool that reads the step rather than looking at
    /// its picture (section 6.6 of the helper protocol).
    public struct CameraReport: Equatable, Sendable {
        /// The shot the step plays in; nil for the whole drawing, and without the camera.
        public var shot: String?
        /// The `vars` value the camera follows in this step (section 10.4 of the format's reference), if it does.
        public var follows: String?
        /// The region of the drawing in the picture: `x`, `y`, `width`, `height` in the drawing's units. Nil
        /// when the layout has no camera, which shows the drawing whole. In a shot that turns the picture, the
        /// box in the turned picture's frame, whose middle is a point of the drawing (`Camera`).
        public var view: CGRect?
        /// How many times larger a drawing unit is drawn than with the whole layout in view; nil without the camera.
        public var scale: Double?
        /// The direction in the drawing shown at the top of the picture, in degrees; 0 unturned.
        public var up: Double
        /// The share of the drawing area that the layout's picture covers: 1 when the layout has the area's shape,
        /// and less where it is scaled to fit inside with margins, which is whenever the shapes differ.
        public var fills: Double
        /// For a shot seen in space (`drawing.planes`): where the camera stands and looks, the plane it is on, and its tilt.
        public var space: SpaceCamera?
        /// For a shot seen in space: what each text is drawn at and what cannot be seen, at that moment.
        public var seen: SpaceReport?
        /// How far the camera slid the view off the middle of the shot's region to keep the picture inside the
        /// drawing (section 10.3), in the drawing's units; nil where it did not, or the shot is seen in space.
        public var slid: CGVector?
        /// For a shot seen in space whose picture has a backdrop: the colour role the shot gives it (`backdrop`), which
        /// fades in during the move to the shot.
        public var backdrop: String?
    }

    /// The camera `t` seconds into step `step` on its own clock, or at its end for a `t` past it, as a
    /// player in a drawing area whose width over height is `areaRatio` shows it.
    public func cameraReport(step: Int, at t: Double, areaRatio: Double) -> CameraReport {
        let layout = Double(resolved.size.width / resolved.size.height)
        let fills = min(layout, areaRatio) / max(layout, areaRatio)
        guard film.cameraOn, step >= 0, step < resolved.steps.count else { return CameraReport(up: 0, fills: fills) }
        let s = resolved.steps[step]
        let c = t >= s.duration ? film.endCamera(step: step, shot: s.shot) : camera(step, at: t, holdingAt: Motion.wait(heldAt: t, in: s.holds))
        // Once a `frame` has begun, the shot is the one it moves to, which follows nothing.
        let frame = t >= s.duration ? film.frameMoves[step].last : film.frameMoves[step].last { $0.start <= t + 1e-9 }
        var report = CameraReport(
            shot: frame?.shot ?? s.shot, follows: frame == nil ? film.followCameras[step]?.value : nil, view: c?.view, scale: c.map { Double($0.scale) },
            up: c?.up ?? 0, fills: fills)
        if let c, c.isSpatial, let space = film.painter.space {
            report.space = c.spaceCamera(in: space)
            if !c.backdrops.isEmpty, let shot = report.shot { report.backdrop = document.json["shots"]?[shot]?["backdrop"]?.string }
            report.seen = (t >= s.duration ? still(after: step) : scene(step: step, at: t)).spaceReport
        } else if let c {
            if let focus = c.focus {
                let slid = CGVector(dx: c.view.midX - focus.midX, dy: c.view.midY - focus.midY)
                if abs(slid.dx) >= 0.05 || abs(slid.dy) >= 0.05 { report.slid = slid }
            }
        }
        return report
    }

    /// The instances at an edge of the picture `t` seconds into step `step` on its own clock, or at its end for a
    /// `t` past it, other than those an action of the step is moving then. Nil where the picture is not judged.
    public func pictureEdges(step: Int, at t: Double) -> [PictureEdge]? {
        guard film.cameraOn, step >= 0, step < resolved.steps.count else { return nil }
        let s = resolved.steps[step]
        if t >= s.duration { return PictureEdges.edges(in: still(after: step)) }
        return PictureEdges.edges(in: scene(step: step, at: t), excluding: Self.moving(s.actions, at: t))
    }

    /// The box an instance is drawn in, in the drawing's units.
    public struct DrawnBox: Equatable, Sendable {
        /// The instance as a document names it, such as `leaf[3]`.
        public var id: String
        public var box: CGRect
    }

    /// The box each visible instance that is not fixed is drawn in `t` seconds into step `step` on its own clock,
    /// or at its end for a `t` past it, before the camera; a group's members one by one. With `names`, only
    /// those of the parts, elements and instances (`leaf[3]`) it lists.
    public func drawnBoxes(step: Int, at t: Double, of names: [String]? = nil) -> [DrawnBox] {
        guard step >= 0, step < resolved.steps.count else { return [] }
        let scene = t >= resolved.steps[step].duration ? still(after: step) : self.scene(step: step, at: t)
        let boxes = PictureEdges.bounds(in: scene).map { DrawnBox(id: $0.id, box: $0.box) }
        guard let names else { return boxes }
        let keep = instances(named: names)
        return boxes.filter { keep($0.id) }
    }

    /// Whether `name` is a part, an element or an instance such as `leaf[3]` of the document.
    public func names(_ name: String) -> Bool {
        let element = name.split(separator: "[").first.map(String.init) ?? name
        return document.json["parts"]?[name] != nil || document.json["elements"]?[element] != nil
    }

    /// Whether an instance, as `drawnBoxes` names it, is one of `names`: a part's instances, an element's, or the
    /// instance itself, with its sub-parts.
    private func instances(named names: [String]) -> (String) -> Bool {
        var elements = Set<String>()
        var instances = Set<String>()
        var resolver: Resolver?
        for name in names {
            if document.json["parts"]?[name] != nil {
                let r = resolver ?? Resolver(
                    document, problem: problem, layout: resolved.layout, area: area, wording: resolved.wording, locale: resolved.locale,
                    playback: resolved.playback)
                resolver = r
                for i in (try? r.selection(DocumentPath.join("/parts", name)).instances) ?? [] {
                    if let index = i.index { instances.insert("\(i.element)[\(index)]") } else { elements.insert(i.element) }
                }
            } else if name.contains("[") {
                instances.insert(name)
            } else {
                elements.insert(name)
            }
        }
        return { id in
            let element = id.prefix { $0 != "[" && $0 != "." }
            let indexed = id.hasPrefix(element + "[") ? String(id.prefix { $0 != "]" }) + "]" : ""
            return elements.contains(String(element)) || instances.contains(indexed)
        }
    }

    /// The elements an action of `actions` is moving at `t`: one that draws, shows, hides, turns or moves
    /// what it targets, and not a `set` of a value, whose change is what the picture is checked over.
    static func moving(_ actions: [ResolvedAction], at t: Double) -> Set<String> {
        var out = Set<String>()
        for a in actions {
            if a.start <= t + 1e-9, a.end >= t - 1e-9, a.verb != "say", a.verb != "set" || a.value == nil {
                for i in a.targets { out.insert(i.element) }
            }
            for it in a.iterations { out.formUnion(moving(it.actions, at: t)) }
        }
        return out
    }

    /// Where the camera stands and looks `t` seconds into step `step` on its own clock, in a document that has planes.
    public func spaceCamera(step: Int, at t: Double) -> SpaceCamera? {
        guard film.cameraOn, step >= 0, step < resolved.steps.count, let space = film.painter.space,
              let c = camera(step, at: t, holdingAt: nil) else { return nil }
        return c.spaceCamera(in: space)
    }

    /// When, on step `step`'s own clock, the camera moves (EXP-18): its lead, where it has one, and each
    /// `frame` that takes time (section 13.15). A player holds these while a touch is on the drawing, and
    /// reads no mark until the camera has landed. Empty without the camera.
    public func cameraMoves(step: Int) -> [ClosedRange<Double>] {
        guard film.cameraOn, step >= 0, step < resolved.steps.count else { return [] }
        let s = resolved.steps[step]
        var out: [ClosedRange<Double>] = []
        if s.lead > 0 { out.append(film.cameraMove.at...film.cameraMove.end) }
        for f in film.frameMoves[step] where f.duration > 0 { out.append(f.start...f.end) }
        return out
    }

    /// A shot that follows a value that step `step` changes, as the camera follows it (section 10.4).
    public struct CameraFollowing: Equatable, Sendable {
        public var shot: String
        public var value: String
        /// The value as the change starts and as it ends.
        public var from: Double
        public var to: Double
        /// The span of the change on the step's clock.
        public var start: Double
        public var end: Double
        /// The view with the value at `from` and at `to`.
        public var firstView: CGRect
        public var lastView: CGRect
    }

    /// The following camera of step `step`, or nil where the step's camera does not follow a value.
    public func cameraFollowing(step: Int) -> CameraFollowing? {
        guard step >= 0, step < resolved.steps.count, let follow = film.followCameras[step], let shot = resolved.steps[step].shot,
            let change = film.valueTracks[step].first(where: { $0.name == follow.value })
        else { return nil }
        return CameraFollowing(
            shot: shot, value: follow.value, from: follow.from, to: follow.to, start: change.start, end: change.start + change.duration,
            firstView: follow.first.view, lastView: follow.last.view)
    }

    /// How long before a wait for the voice the clock's picture is held, in seconds: the `t` of
    /// `values(step:at:)` for a moment inside the hold is the wait's time less this.
    public static var heldBeforeWait: Double { Motion.beforeWait }

    public func laidOutExplainer(for area: CGSize) -> any Explainer {
        (try? DocumentExplainer(
            document: document, problem: problem, wording: resolved.wording, locale: resolved.locale, playback: resolved.playback, area: area))
            ?? self
    }

    /// The shot the camera holds as step `step` begins: the one the step before played in, or
    /// the opening shot. The step before may have framed it round what its changes cover.
    func shot(before step: Int) -> String? { step > 0 ? resolved.steps[step - 1].shot : film.opening }

    /// The camera `t` seconds into step `step`: moving from the shot it held to the step's own
    /// during the lead, then holding (sections 10.4 and 12.5), and from each `frame`'s start moving on
    /// to its shot (section 13.15).
    func camera(_ step: Int, at t: Double, holdingAt wait: Double? = nil) -> Camera? {
        guard film.cameraOn else { return nil }
        let frames = film.frameMoves[step]
        guard let k = frames.lastIndex(where: { t >= $0.start }) else { return shotCamera(step, at: t, holdingAt: wait) }
        let frame = frames[k]
        // From the shot the camera holds as the frame begins: the frame before, or the step's own shot.
        let from = k > 0 ? frames[k - 1].camera : shotCamera(step, at: frame.start, holdingAt: nil)
        guard let a = from, let b = frame.camera else { return frame.camera ?? from }
        return Camera.between(a, b, frame.fraction(at: t, holdingAt: wait))
    }

    /// The camera `t` seconds into step `step` from its shot alone: moving from the shot it held to the
    /// step's own during the lead, then holding, or following a value (sections 10.4 and 12.5).
    func shotCamera(_ step: Int, at t: Double, holdingAt wait: Double? = nil) -> Camera? {
        let s = resolved.steps[step]
        let follow = film.followCameras[step]
        // A shot that follows a value is moved to as framed at the value's start (section 10.4).
        let to = follow?.first ?? film.camera(step: step, shot: s.shot)
        // The step before may have ended in its last `frame`'s shot.
        let from = step > 0 ? film.endCamera(step: step - 1, shot: shot(before: step)) : film.camera(shot(before: step))
        let moving = s.lead > 0 && t < film.cameraMove.end
        if let follow, !moving {
            return follow.camera(at: film.values(step, at: t, holdingAt: wait)[follow.value] ?? follow.from)
        }
        guard s.lead > 0, let a = from, let b = to else { return to }
        return Camera.between(a, b, film.cameraMove.fraction(at: Motion.settled(t, toEnd: film.cameraMove.end, heldAt: wait)))
    }
}

// MARK: checking a tilted shot without watching it

extension DocumentExplainer {
    /// The least share of the picture that the region a tilted shot frames may cover, once fitted, before
    /// the document is warned that it frames something tiny.
    static let smallestCoverage = 0.3

    /// What is wrong with the shots seen in space, at each step's still and at the start, middle and end
    /// of each camera move: errors for a region behind the camera, an eye below the ground or behind the
    /// plane a shot frames, and warnings for a region foreshortened to a small part of the picture, the back of a plane,
    /// an element in shot that is hidden, and text drawn too small (EXP-18).
    func checkSpace() -> [DocumentFinding] {
        guard let space = film.painter.space else { return [] }
        var out: [DocumentFinding] = []
        var seen = Set<String>()
        func add(_ severity: DocumentFinding.Severity, _ path: String, _ message: String, time: Double? = nil) {
            guard seen.insert(path + message).inserted else { return }
            var f = DocumentFinding(severity, .eval, path, values: problem, message)
            f.time = time
            out.append(f)
        }
        func n(_ x: Double) -> String { Canonical.number((x * 10).rounded() / 10) }
        func place(_ v: Vec3) -> String { "\(n(v.x)), \(n(v.y)), \(n(v.z)) high" }
        func name(_ plane: String?) -> String { plane.map { "the plane \($0)" } ?? "the ground" }

        func checkCamera(_ c: Camera, step: String, t: Double) {
            guard c.isSpatial else { return }
            let (pose, coverage, behind) = c.fitted(in: space)
            let shot = c.shot ?? "the whole drawing"
            let path = c.shot.map { DocumentPath.join("/shots", $0) } ?? DocumentPath.join("/steps", step)
            if behind {
                add(.error, path, "step \(step): shot \(shot) frames a region that lies partly behind the camera, which stands at \(place(pose.eye)); lower its tilt, frame less of \(name(c.plane)), or move the plane further from the camera's side", time: t)
            }
            if coverage < Self.smallestCoverage {
                add(.warning, path, "step \(step): the region shot \(shot) frames covers \(Canonical.number((coverage * 100).rounded())) percent of the picture at tilt \(n(c.tilt)), because \(name(c.plane)) is foreshortened; lower the tilt or frame a smaller region", time: t)
            }
            if pose.eye.z < -1e-6 {
                add(.error, path, "step \(step): the camera's eye is below the ground, at \(place(pose.eye)), in shot \(shot), so it would look up through the ground; raise the plane it frames (its height) or frame a part of it that is above the ground", time: t)
            }
            if c.blend == nil, let plane = c.plane, let placement = space.planes[plane],
               placement.normal.dot(pose.eye - placement.base) < -1e-6 {
                add(.error, path, "step \(step): the camera is behind the plane \(plane) that shot \(shot) frames, at \(place(pose.eye)), so it would see its back; give \(plane) a toward of \(n(c.up)), the direction the shot faces, so that it is read the right way up", time: t)
            }
        }

        func checkStill(_ scene: Scene, step: String) {
            guard let c = scene.camera, c.isSpatial, let report = scene.spaceReport else { return }
            let eye = c.pose(in: space).eye
            for text in report.texts where text.dimming < 0.5 && text.size < SpaceReport.smallestText {
                let element = String(text.id.split(separator: ".", maxSplits: 1).first ?? "")
                add(.warning, DocumentPath.join("/elements", element), "step \(step): the text \(text.id) is drawn at \(n(text.size)) in the still, less than \(n(SpaceReport.smallestText)), two thirds of the body size, because its plane recedes; move it nearer the camera, give it a larger size, or frame less of the plane")
            }
            for h in report.hidden where h.dimming < 0.05 && !h.isLine {
                let element = String(h.id.split(separator: ".", maxSplits: 1).first ?? "")
                let why: String =
                    switch h.why {
                    case let .behindPlane(plane, by): "behind \(name(plane)), under \(by)"
                    case .outsideThePicture: "outside the picture"
                    case .behindTheCamera: "behind the camera"
                    }
                add(.warning, DocumentPath.join("/elements", element), "step \(step): \(element) is \(why) in the still and is not dimmed, so it cannot be seen; move it, put it on the plane that is drawn over it, or frame a region that leaves it out")
            }
            let shown = Set(scene.elements.filter { $0.isVisible && !$0.fixed }.compactMap { space.plane(ofElement: $0.id) })
            for plane in shown.sorted() where plane != c.plane {
                guard let placement = space.planes[plane], placement.normal.dot(eye - placement.base) < -1e-6 else { continue }
                add(.warning, DocumentPath.join("/planes", plane), "step \(step): the still shows the back of the plane \(plane), so its drawing reads mirrored; give it a toward that faces the camera, which looks toward \(n(c.up))")
            }
        }

        for (k, step) in resolved.steps.enumerated() {
            var moments: [Double] = []
            if step.lead > 0 {
                let move = film.cameraMove
                moments += [move.at, move.at + move.duration / 2, move.end]
            }
            for f in film.frameMoves[k] where f.duration > 0 { moments += [f.start, f.start + f.duration / 2, f.end] }
            for t in moments {
                if let c = camera(k, at: t, holdingAt: nil) { checkCamera(c, step: step.name, t: t) }
            }
            let still = self.still(after: k)
            if let c = still.camera { checkCamera(c, step: step.name, t: step.duration) }
            checkStill(still, step: step.name)
        }
        return out
    }
}

// MARK: checking the edge of the picture without watching it

extension DocumentExplainer {
    /// The moments at which the camera is at rest that are checked, in seconds of the step's clock.
    static let edgeSampleStep = 0.1

    /// A warning for each step in which an instance that the camera does not dim lies at an edge of the
    /// picture or is cut by it by a sliver (EXP-18): at the step's still, at each checked value of each
    /// change (section 6.6), and every tenth of a second at which the camera has landed, leaving out an
    /// instance while an action of the step moves it. A shot seen in space is left out, as its own checks
    /// cover what it hides.
    public func edgeFindings() -> [DocumentFinding] {
        guard film.cameraOn else { return [] }
        var out: [DocumentFinding] = []
        for (k, step) in resolved.steps.enumerated() {
            var found: [(edge: PictureEdge, time: Double?)] = []
            func judge(_ scene: Scene, time: Double?, excluding: Set<String> = []) {
                for e in PictureEdges.edges(in: scene, excluding: excluding) ?? [] {
                    if let i = found.firstIndex(where: { $0.edge.id == e.id }) {
                        if e.distance < found[i].edge.distance { found[i] = (e, time) }
                    } else {
                        found.append((e, time))
                    }
                }
            }
            let moves = cameraMoves(step: k)
            func landed(_ t: Double) -> Bool { !moves.contains { t >= $0.lowerBound - 1e-9 && t <= $0.upperBound + 1e-9 } }
            judge(still(after: k), time: nil)
            for change in valueChanges(step: k) {
                let n = DocumentFilm.checkedValues
                for j in 0..<n {
                    let t = change.start + (change.end - change.start) * Double(j) / Double(n - 1)
                    if landed(t) { judge(scene(step: k, at: min(t, step.duration - 1e-6)), time: t) }
                }
            }
            var t = 0.0
            while t < step.duration {
                if landed(t) { judge(scene(step: k, at: t), time: t, excluding: Self.moving(step.actions, at: t)) }
                t += Self.edgeSampleStep
            }
            guard !found.isEmpty else { continue }
            func n(_ x: Double) -> String { Canonical.number((abs(x) * 10).rounded() / 10) }
            let shown = found.sorted { $0.edge.distance < $1.edge.distance }.prefix(4).map { f -> String in
                let at = f.time.map { "at \(Canonical.number(($0 * 10).rounded() / 10)) s" } ?? "in the still"
                let side = "the \(f.edge.side.rawValue) of the picture"
                if f.edge.distance < -0.05 { return "\(f.edge.id) is cut by \(n(f.edge.distance)) units at \(side) \(at)" }
                if f.edge.distance < 0.05 { return "\(f.edge.id) touches \(side) \(at)" }
                return "\(f.edge.id) lies \(n(f.edge.distance)) units from \(side) \(at)"
            }
            let more = found.count > 4 ? "; and \(found.count - 4) more" : ""
            let worst = found.min { $0.edge.distance < $1.edge.distance }
            out.append(DocumentFinding(
                .warning, .camera, DocumentPath.join("/steps", step.name), values: problem, time: worst?.time,
                "step \(step.name): " + shown.joined(separator: "; ") + more
                    + "; the shot does not dim what is at the edge, so give it a margin or a region that leaves room, or move it"))
        }
        return out
    }
}
