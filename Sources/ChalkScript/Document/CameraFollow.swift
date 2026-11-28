import CoreGraphics
import Foundation

// A shot that follows a `vars` value (`follow`, section 10.4 of the format's reference): in a step that
// plays in the shot and changes the value with a `set`, the camera is the shot framed with the value as
// it is at each moment.

/// The camera of a step whose shot follows a value the step changes: the shot framed at the checked
/// values of the change, from its start to its end. The camera at a value is between the two framings
/// either side of it, as the camera moves between two shots.
struct FollowCamera: Sendable {
    /// The value followed.
    var value: String
    var from: Double
    var to: Double
    /// The shot framed at `from + (to - from) * k / 32`, for k from 0 to 32.
    var frames: [Camera]

    /// The camera as the step's lead ends and the change has not begun: the shot at the starting value.
    var first: Camera { frames[0] }
    /// The camera once the change is over, which is the step's still and what the next step begins from.
    var last: Camera { frames[frames.count - 1] }

    /// How far through the change the value `v` is, 0 to 1.
    func fraction(_ v: Double) -> Double {
        guard to != from else { return 1 }
        return min(1, max(0, (v - from) / (to - from)))
    }

    /// The camera with the followed value at `v`.
    func camera(at v: Double) -> Camera {
        let x = fraction(v) * Double(frames.count - 1)
        let k = min(frames.count - 2, Int(x.rounded(.down)))
        return Camera.between(frames[k], frames[k + 1], x - Double(k))
    }
}

extension CameraFraming {
    /// The camera that holds `frame`, for the shot `shot`.
    func camera(_ frame: Frame, shot: String?, dim: Double) -> Camera {
        Camera(viewport: viewport, view: frame.view, focus: frame.region, dim: dim, shot: shot, up: frame.up)
    }
}

extension Resolver {
    /// The value shot `shot` follows, if it follows one.
    static func followedValue(of shot: String?, in root: JSONObject) -> String? {
        shot.flatMap { root["shots"]?[$0]?["follow"]?.string }
    }

    /// Shot `shot` framed with the followed value at each of the checked values of `change`, and the
    /// other values as they are then; the drawing's extent in each is the box over every checked value
    /// of every change of the step, so that the picture only moves as the value does.
    func followFrames(
        shot: String, change: ChangeSpan, spans: [ChangeSpan], carried: [String: Double], initial: [String: Double], size: CGSize
    ) throws(EvalFailure) -> [CameraFraming.Frame] {
        let all = ChangeSpan.samples(carried: carried, initial: initial, spans)
        let extent = CameraFraming.extent(self, samples: all, up: 0) ?? CGRect(origin: .zero, size: size)
        var base = carried
        for earlier in spans where earlier.start < change.start { base[earlier.name] = earlier.to }
        let n = DocumentFilm.checkedValues
        var out: [CameraFraming.Frame] = []
        for k in 0..<n {
            var values = base
            values[change.name] = k == n - 1 ? change.to : mix(change.from, change.to, Double(k) / Double(n - 1))
            out.append(try CameraFraming(self, size: size, samples: [values], extentSamples: all, drawing: extent).frame(shot))
        }
        return out
    }

    /// The followed change of a step in `shot`: the one `set` of the value the shot follows, with the
    /// frames of the shot over it. Nil when the shot follows nothing or the step does not change it. An
    /// error where what the shot follows would not read as one change at a time: section 10.4.
    func followedChange(
        step: String, shot: String?, actions: [ResolvedAction], carried: [String: Double], initial: [String: Double], size: CGSize
    ) throws(EvalFailure) -> (change: ChangeSpan, frames: [CameraFraming.Frame])? {
        guard let shot, let value = Self.followedValue(of: shot, in: root) else { return nil }
        let pairs = ChangeSpan.of(actions, from: carried)
        let sets = pairs.filter { $0.span.name == value }
        guard let first = sets.first else { return nil }
        let spans = pairs.map(\.span)
        let seconds = Canonical.number

        if let second = sets.dropFirst().first {
            throw EvalFailure(
                path: second.action.path,
                message: "step \(step): \(value) is changed by \(first.action.path) and by this set, and the camera follows it in shot \(shot); a followed value changes once in a step")
        }
        let span = first.span
        if span.duration < cameraDuration - 1e-9 {
            throw EvalFailure(
                path: first.action.path,
                message: "step \(step): the camera follows \(value) in shot \(shot), and this change lasts \(seconds(span.duration)) s, less than the camera's move of \(seconds(cameraDuration)) s; a followed change is not faster than the camera can move")
        }
        // Nothing else runs while the camera follows (EXP-11): speech is not motion, so a `say` may.
        var every: [ResolvedAction] = []
        func collect(_ list: [ResolvedAction]) {
            for a in list {
                every.append(a)
                for it in a.iterations { collect(it.actions) }
            }
        }
        collect(actions)
        let end = span.start + span.duration
        for a in every where a.path != first.action.path && a.verb != "say" {
            let instant = a.end <= a.start + 1e-9
            let overlaps = instant ? (a.start >= span.start - 1e-9 && a.start < end - 1e-9) : (a.start < end - 1e-9 && a.end > span.start + 1e-9)
            if overlaps {
                throw EvalFailure(
                    path: a.path,
                    message: "step \(step): \(a.path) runs from \(seconds(a.start)) s to \(seconds(a.end)) s while \(first.action.path) changes \(value), which the camera follows in shot \(shot); nothing else runs while the camera follows")
            }
        }
        let frames = try followFrames(shot: shot, change: span, spans: spans, carried: carried, initial: initial, size: size)
        try checkFollowed(step: step, shot: shot, value: value, frames)
        return (span, frames)
    }

    /// The limits that keep a followed camera followable (section 10.4): the region it frames grows or
    /// shrinks, steadily and by at least a quarter, and its share of the picture changes the same way
    /// by at least a quarter, so that the change stays visible.
    func checkFollowed(step: String, shot: String, value: String, _ frames: [CameraFraming.Frame]) throws(EvalFailure) -> Void {
        let path = DocumentPath.join("/steps", step)
        guard let grown = frames.first?.grown, frames.allSatisfy({ $0.grown != nil }) else {
            throw EvalFailure(path: path, message: "step \(step): the camera follows \(value) in shot \(shot), which frames no part or region to follow; remove follow, or give the shot a part that \(value) changes")
        }
        _ = grown
        func side(_ r: CGRect) -> Double { Double(max(r.width, r.height)) }
        let sides = frames.map { side($0.grown!) }
        let first = sides[0]
        let last = sides[sides.count - 1]
        let low = min(first, last)
        let tolerance = 1e-6 * max(first, last, 1)
        let growing = last >= first
        let steady = zip(sides, sides.dropFirst()).allSatisfy { growing ? $1 >= $0 - tolerance : $1 <= $0 + tolerance }
        guard steady, low > 0, max(first, last) / low >= 1.25 else {
            throw EvalFailure(
                path: path,
                message: "step \(step): the camera follows \(value) in shot \(shot), but the region it frames does not grow or shrink steadily by a quarter or more (its larger side goes from \(Canonical.number(first.rounded())) to \(Canonical.number(last.rounded()))), so the camera would track something that keeps its size and move the change onto everything else; frame the whole path instead, by removing follow from shot \(shot)")
        }
        func share(_ f: CameraFraming.Frame) -> Double {
            guard let core = f.core, f.view.width > 0, f.view.height > 0 else { return 0 }
            return Double(max(core.width / f.view.width, core.height / f.view.height))
        }
        let a = share(frames[0])
        let b = share(frames[frames.count - 1])
        let seen = growing ? b >= a * 1.25 : b <= a / 1.25
        guard seen else {
            throw EvalFailure(
                path: path,
                message: "step \(step): the camera follows \(value) in shot \(shot), and what it frames fills \(Canonical.number((a * 100).rounded())) percent of the picture's larger side at the start and \(Canonical.number((b * 100).rounded())) percent at the end, so the change would not show; give the shot a margin")
        }
    }
}
