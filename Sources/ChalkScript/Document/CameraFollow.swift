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
        var camera = Camera(viewport: viewport, view: frame.view, focus: frame.region, dim: dim, shot: shot, up: frame.up)
        camera.tilt = frame.tilt
        camera.plane = frame.plane
        camera.from = frame.from
        if let name = frame.backdrop, let ink = DocumentRoles(colours: resolver.doc.colours).ink(name, fill: true) {
            camera.backdrops = [CameraBackdrop(ink: ink)]
        }
        return camera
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
    /// error where the camera would have no one place to be, and a `motion` finding where what the shot
    /// follows would not read as one change at a time: section 10.4.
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
            try motionRule(
                path: first.action.path,
                found: "step \(step): the camera follows \(value) in shot \(shot), and this change lasts \(seconds(span.duration)) s, less than the camera's move of \(seconds(cameraDuration)) s",
                reason: "a zoom faster than the camera's ordinary move may be hard to follow",
                rule: "a followed change is not faster than the camera can move")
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
        var running: [ResolvedAction] = []
        for a in every where a.path != first.action.path && a.verb != "say" {
            let instant = a.end <= a.start + 1e-9
            let overlaps = instant ? (a.start >= span.start - 1e-9 && a.start < end - 1e-9) : (a.start < end - 1e-9 && a.end > span.start + 1e-9)
            if overlaps, a.verb == "frame" {
                // Two sources for the camera at once: a player has no one place to put it.
                throw EvalFailure(
                    path: a.path,
                    message: "step \(step): \(a.path) moves the camera while \(first.action.path) changes \(value), which the camera follows in shot \(shot); the camera follows or moves, not both")
            }
            if overlaps { running.append(a) }
        }
        if let other = running.first {
            try motionRule(
                path: other.path, warningPath: first.action.path,
                found: "step \(step): \(Self.running(running)) while \(first.action.path) changes \(value), which the camera follows in shot \(shot)",
                reason: "a learner watching the camera follow a change may not also follow what else moves",
                rule: "nothing else runs while the camera follows")
        }
        let frames = try followFrames(shot: shot, change: span, spans: spans, carried: carried, initial: initial, size: size)
        try checkFollowed(step: step, shot: shot, value: value, change: span, frames)
        return (span, frames)
    }

    /// The limits that keep a followed camera followable (section 10.4): the region it frames grows or
    /// shrinks, steadily and by at least a quarter, and its share of the picture changes the same way
    /// by at least a quarter, so that the change stays visible. A breach is a `motion` finding, and the
    /// share is judged only where the region's size has passed.
    func checkFollowed(step: String, shot: String, value: String, change: ChangeSpan, _ frames: [CameraFraming.Frame]) throws(EvalFailure) -> Void {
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
        let turn = Self.firstTurn(sides: sides, growing: growing)
        if turn != nil || low <= 0 || max(first, last) / low < 1.25 {
            let why = Self.unfollowable(
                value: value, shot: shot, sides: sides, values: Self.checkedValues(of: change), tolerance: tolerance, turn: turn)
            try motionRule(
                path: path, found: "step \(step): the camera follows \(value) in shot \(shot), but " + why.found, reason: why.reason, rule: why.remedy)
            return
        }
        func share(_ f: CameraFraming.Frame) -> Double {
            guard let core = f.core, f.view.width > 0, f.view.height > 0 else { return 0 }
            return Double(max(core.width / f.view.width, core.height / f.view.height))
        }
        let a = share(frames[0])
        let b = share(frames[frames.count - 1])
        let seen = growing ? b >= a * 1.25 : b <= a / 1.25
        guard seen else {
            try motionRule(
                path: path,
                found: "step \(step): the camera follows \(value) in shot \(shot), and what it frames fills \(Canonical.number((a * 100).rounded())) percent of the picture's larger side at the start and \(Canonical.number((b * 100).rounded())) percent at the end, so the change would not show",
                reason: "a learner sees the size of what the camera follows only against the picture",
                rule: "give the shot a margin")
            return
        }
    }

    /// The fall a region's larger side makes against its way: a region grows or shrinks steadily if
    /// it never turns back by more than 2 percent of the largest size reached, so that a stem's hook
    /// straightening is followed. `peak` is the checked value of the last extreme before the turn and
    /// `at` the first value after it that is more than that back.
    static func firstTurn(sides: [Double], growing: Bool) -> (peak: Int, at: Int)? {
        var extreme = 0
        var largest = sides[0]
        for k in 1..<sides.count {
            largest = max(largest, sides[k])
            let allowed = 0.02 * largest
            if growing {
                if sides[k] < sides[extreme] - allowed { return (extreme, k) }
                if sides[k] > sides[extreme] { extreme = k }
            } else {
                if sides[k] > sides[extreme] + allowed { return (extreme, k) }
                if sides[k] < sides[extreme] { extreme = k }
            }
        }
        return nil
    }

    /// The values of the followed number at which the shot is framed, in order.
    static func checkedValues(of change: ChangeSpan) -> [Double] {
        let n = DocumentFilm.checkedValues
        return (0..<n).map { k in k == n - 1 ? change.to : change.from + (change.to - change.from) * Double(k) / Double(n - 1) }
    }

    /// Why the region framed at each of `values` does not give a camera to follow (the larger side of
    /// the region with its margin is `sides` there): what was found, with the values at which it fails;
    /// why a learner may not follow it; and what works instead. The causes are that the region keeps its
    /// size over the whole change (a thing that travels), that it turns back by more than the tolerance
    /// of `firstTurn`, or that it grows steadily, with a stretch in which it does not, by less than a
    /// quarter.
    static func unfollowable(
        value: String, shot: String, sides: [Double], values: [Double], tolerance: Double, turn: (peak: Int, at: Int)?
    ) -> (found: String, reason: String, remedy: String) {
        func n(_ x: Double) -> String { Canonical.number(x.rounded()) }
        func v(_ x: Double) -> String { Canonical.number((x * 1000).rounded() / 1000) }
        let first = sides[0]
        let last = sides[sides.count - 1]
        let remove = "frame the whole path instead, by removing follow from shot \(shot)"
        let forms = "\(remove), or draw the view from the traveller, with what it travels past turning round it"
        guard let low = sides.min(), let high = sides.max(), high - low > tolerance else {
            return (
                "the region it frames keeps its size over the whole change (its larger side stays at \(n(first)); it does not grow or shrink), so the camera would track something that keeps its size and move the change onto everything else",
                "a camera that holds what it follows still moves everything else past it, and a learner may read the rest of the picture as what moves",
                forms)
        }
        if let t = turn {
            let growing = last >= first
            let way = growing
                ? (t.peak > 0 ? "grows from \(n(first)) at \(value) = \(v(values[0])) to \(n(sides[t.peak])) at \(value) = \(v(values[t.peak])) and then falls" : "falls from \(n(sides[t.peak])) at \(value) = \(v(values[t.peak]))")
                : (t.peak > 0 ? "shrinks from \(n(first)) at \(value) = \(v(values[0])) to \(n(sides[t.peak])) at \(value) = \(v(values[t.peak])) and then rises" : "rises from \(n(sides[t.peak])) at \(value) = \(v(values[t.peak]))")
            return (
                "the region it frames grows and shrinks while \(value) changes: its larger side \(way) to \(n(sides[t.at])) at \(value) = \(v(values[t.at])), more than the 2 percent of the largest size reached that a steady zoom allows, so no steady zoom follows it",
                "a zoom that turns back is two changes of scale, and a learner may not follow either",
                "\(forms), or frame only parts that \(growing ? "grow" : "shrink"), throughout the change")
        }
        let smaller = min(first, last)
        let by = smaller > 0 ? ", a change of \(Canonical.number(((max(first, last) / smaller - 1) * 100).rounded())) percent" : ""
        let total = "its larger side goes from \(n(first)) to \(n(last))\(by), where a quarter of the smaller is needed"
        let reason = "a zoom of less than a quarter hardly shows the change the camera follows"
        // The longest stretch of checked values over which the larger side does not change.
        var best: (from: Int, to: Int)?
        var start = 0
        for k in 1...sides.count {
            if k == sides.count || abs(sides[k] - sides[k - 1]) > tolerance {
                if k - 1 > start, k - 1 - start > (best.map { $0.to - $0.from } ?? 1) { best = (start, k - 1) }
                start = k
            }
        }
        guard let stretch = best else {
            return ("the region it frames grows steadily, but not enough (\(total))", reason, "\(remove), or frame a part that changes more")
        }
        return (
            "the region it frames keeps its larger side at \(n(sides[stretch.from])) from \(value) = \(v(values[stretch.from])) to \(v(values[stretch.to])), so the camera would not move over that stretch of the change, and over the whole change it grows by too little (\(total))",
            reason,
            "frame a part that grows from the start of the change, for instance one that \(value) also draws from its first value, or \(remove)")
    }
}
