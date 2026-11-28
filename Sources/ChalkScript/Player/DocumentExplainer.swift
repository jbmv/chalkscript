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
    /// The document resolved for the problem and the layout it is drawn in.
    public let resolved: ResolvedExplainer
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
        let use = area.map { document.areaUse(for: $0) }
        let laidOutFor = use?.used
        let resolved = try document.resolve(problem: problem, wording: wording, locale: locale, playback: playback, area: laidOutFor)
        let r = Resolver(
            document, problem: problem, layout: resolved.layout, area: laidOutFor, wording: resolved.wording, locale: resolved.locale, playback: playback)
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
        return CameraReport(
            shot: frame?.shot ?? s.shot, follows: frame == nil ? film.followCameras[step]?.value : nil, view: c?.view, scale: c.map { Double($0.scale) },
            up: c?.up ?? 0, fills: fills)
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
