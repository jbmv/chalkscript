import CoreGraphics
import Foundation
import SwiftUI

// Flat drawings placed on planes in space, and a camera that tilts and sees them with perspective
// (`drawing.planes`, EXP-18). Each plane's drawing is the drawing as it is, in the drawing's units;
// the painter maps every point of it through the plane's placement and the camera's pose, keeps
// text level and facing the picture, and draws the planes back to front.

/// A point or direction in space: `x` and `y` as in the drawing (to the right, and down the page),
/// and `z` the height above the ground, on which the drawing itself lies.
public struct Vec3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (k: Double, a: Vec3) -> Vec3 { Vec3(k * a.x, k * a.y, k * a.z) }
    func dot(_ b: Vec3) -> Double { x * b.x + y * b.y + z * b.z }
    func cross(_ b: Vec3) -> Vec3 { Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    var length: Double { sqrt(dot(self)) }
    static let up = Vec3(0, 0, 1)

    /// The direction on the ground at `degrees` clockwise from twelve, as `up` and `turn` count.
    static func compass(_ degrees: Double) -> Vec3 {
        let r = degrees * .pi / 180
        return Vec3(sin(r), -cos(r), 0)
    }

    static func mix(_ a: Vec3, _ b: Vec3, _ p: Double) -> Vec3 { a + p * (b - a) }
}

/// Where a plane is in space. Its own drawing is in the drawing's units; the point `origin` of it
/// is placed at the ground point `at`, `height` above the ground. Lying flat (`tilt` 0), the top of
/// its drawing points toward the compass direction `toward`; `tilt` raises it about the line through
/// `origin` across it, so that at 90 it stands upright, read the right way up by someone who looks
/// toward `toward`. `scale` is how many units of the ground one unit of its drawing spans.
public struct PlanePlacement: Equatable, Sendable {
    public var origin: CGPoint
    public var at: CGPoint
    public var height: Double
    public var toward: Double
    public var tilt: Double
    public var scale: Double

    public init(origin: CGPoint = .zero, at: CGPoint = .zero, height: Double = 0, toward: Double = 0, tilt: Double = 0, scale: Double = 1) {
        self.origin = origin
        self.at = at
        self.height = height
        self.toward = toward
        self.tilt = tilt
        self.scale = scale
    }

    /// The ground: the drawing as it is, lying flat.
    public static let ground = PlanePlacement()

    var right: Vec3 { Vec3.compass(toward + 90) }
    /// The direction in space of the top of the plane's drawing.
    var top: Vec3 {
        let t = tilt * .pi / 180
        return cos(t) * Vec3.compass(toward) + sin(t) * Vec3.up
    }
    /// The direction out of the side its drawing is drawn on.
    var normal: Vec3 {
        let t = tilt * .pi / 180
        return cos(t) * Vec3.up - sin(t) * Vec3.compass(toward)
    }
    var base: Vec3 { Vec3(Double(at.x), Double(at.y), height) }

    /// The point of space where the point `p` of the plane's drawing is.
    public func world(_ p: CGPoint) -> Vec3 {
        let dx = Double(p.x - origin.x) * scale
        let dy = Double(origin.y - p.y) * scale
        return base + dx * right + dy * top
    }

    /// The corners of `rect`, a box of the plane's drawing, in space.
    func corners(of rect: CGRect) -> [Vec3] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
         CGPoint(x: rect.minX, y: rect.maxY)].map(world)
    }
}

/// The planes a document places, the plane of each element, and the lens every shot is seen through.
/// An element on no plane lies on the ground.
public struct PlaneSpace: Equatable, Sendable {
    /// The name that stands for the ground where a plane is named.
    public static let ground = "ground"
    /// The vertical angle the camera sees, in degrees, when the document's style gives none.
    public static let defaultLens = 40.0

    public var planes: [String: PlanePlacement]
    /// Element name to plane name.
    public var planeOf: [String: String]
    /// The vertical field of view, in degrees.
    public var lens: Double

    public init(planes: [String: PlanePlacement] = [:], planeOf: [String: String] = [:], lens: Double = PlaneSpace.defaultLens) {
        self.planes = planes
        self.planeOf = planeOf
        self.lens = lens
    }

    public func placement(_ plane: String?) -> PlanePlacement { plane.flatMap { planes[$0] } ?? .ground }

    /// The plane of the scene element `id`: its element's, by the name before the first dot.
    public func plane(ofElement id: String) -> String? {
        let name = id.split(separator: ".", maxSplits: 1).first.map(String.init) ?? id
        return planeOf[name]
    }

    /// Whether the drawn extents `a` on plane `pa` and `b` on plane `pb` cross: each plane has
    /// points of the other's extent on both sides of it, and the extents meet along a line for more
    /// than a point. Extents that touch along an edge, as a panel standing on the ground does, or
    /// lie on one side, do not cross.
    public func cross(_ pa: String?, _ a: CGRect, _ pb: String?, _ b: CGRect) -> Bool {
        let (qa, qb) = (placement(pa), placement(pb))
        let (ca, cb) = (qa.corners(of: a), qb.corners(of: b))
        let tolerance = 1e-6 * max(1, (ca + cb).map { max(abs($0.x), abs($0.y), abs($0.z)) }.max() ?? 1)
        let sidesOfA = cb.map { qa.normal.dot($0 - qa.base) }
        let sidesOfB = ca.map { qb.normal.dot($0 - qb.base) }
        guard sidesOfA.contains(where: { $0 > tolerance }), sidesOfA.contains(where: { $0 < -tolerance }),
              sidesOfB.contains(where: { $0 > tolerance }), sidesOfB.contains(where: { $0 < -tolerance })
        else { return false }
        let along = qa.normal.cross(qb.normal)
        guard along.length > 1e-9 else { return false }
        /// Where the boundary of the polygon `corners` meets the plane of `other`, as distances along the line.
        func span(_ corners: [Vec3], _ sides: [Double]) -> ClosedRange<Double>? {
            var found: [Double] = []
            for k in corners.indices {
                let (p, q) = (corners[k], corners[(k + 1) % corners.count])
                let (sp, sq) = (sides[k], sides[(k + 1) % corners.count])
                if abs(sp) <= tolerance { found.append(p.dot(along)) }
                if (sp > tolerance && sq < -tolerance) || (sp < -tolerance && sq > tolerance) { found.append(Vec3.mix(p, q, sp / (sp - sq)).dot(along)) }
            }
            guard let lo = found.min(), let hi = found.max() else { return nil }
            return lo...hi
        }
        // `sidesOfA` is for the corners of `b`, and `sidesOfB` for those of `a`.
        guard let inB = span(cb, sidesOfA), let inA = span(ca, sidesOfB) else { return false }
        return min(inA.upperBound, inB.upperBound) - max(inA.lowerBound, inB.lowerBound) > tolerance * along.length
    }
}

/// Where the camera is in space and which way it looks: at `look`, from `distance` away, facing the
/// compass direction `heading` along the ground and tilted up from looking straight down by `tilt`.
/// `k` is scene units per unit of space at `look`, so that a tilt of 0 shows the ground exactly as
/// the flat camera does; `centre` is the point of the viewport the picture's middle falls on.
public struct CameraPose: Equatable, Sendable {
    public var look: Vec3
    public var distance: Double
    public var heading: Double
    public var tilt: Double
    public var k: Double
    public var centre: CGPoint

    var forward: Vec3 {
        let t = tilt * .pi / 180
        return cos(t) * Vec3(0, 0, -1) + sin(t) * Vec3.compass(heading)
    }
    var upward: Vec3 {
        let t = tilt * .pi / 180
        return cos(t) * Vec3.compass(heading) + sin(t) * Vec3.up
    }
    var right: Vec3 { Vec3.compass(heading + 90) }
    public var eye: Vec3 { look - distance * forward }
    var focal: Double { distance * k }

    /// The pose `p` of the way from `a` to `b`. The point looked at moves in a straight line and the
    /// distance changes geometrically, which is the flat camera's move on the ground; with `tilting`
    /// the eye moves in a straight line instead, so that a tilt from looking down to looking level
    /// turns the camera where it stands.
    static func between(_ a: CameraPose, _ b: CameraPose, _ p: Double, tilting: Bool) -> CameraPose {
        let distance = a.distance * pow(b.distance / a.distance, p)
        let heading = a.heading == b.heading ? b.heading : a.heading + Camera.turn(from: a.heading, to: b.heading) * p
        let tilt = a.tilt + (b.tilt - a.tilt) * p
        let k = a.k * pow(b.k / a.k, p)
        var pose = CameraPose(look: Vec3.mix(a.look, b.look, p), distance: distance, heading: heading, tilt: tilt, k: k,
            centre: CGPoint(x: a.centre.x + (b.centre.x - a.centre.x) * p, y: a.centre.y + (b.centre.y - a.centre.y) * p))
        if tilting {
            let eye = Vec3.mix(a.eye, b.eye, p)
            pose.look = eye + distance * pose.forward
        }
        return pose
    }

    /// `w` in the camera's own frame: across the picture, up it, and its depth in front of the eye.
    public func camera(_ w: Vec3) -> Vec3 {
        let d = w - eye
        return Vec3(d.dot(right), d.dot(upward), d.dot(forward))
    }

    /// A point in the camera's frame, in front of the eye, where the picture shows it.
    public func screen(_ c: Vec3) -> CGPoint {
        CGPoint(x: Double(centre.x) + focal * c.x / c.z, y: Double(centre.y) - focal * c.y / c.z)
    }

    public func project(_ w: Vec3) -> CGPoint? {
        let c = camera(w)
        guard c.z > near else { return nil }
        return screen(c)
    }

    /// Scene units per unit of space at depth `z`.
    public func scale(atDepth z: Double) -> Double { focal / z }

    /// How near the eye a point must be in front of it to be drawn.
    public var near: Double { distance * 0.02 }
}

/// Two cameras and how far the camera has moved from the one to the other, kept so that a camera
/// between two shots on different planes, or tilted differently, is moved in space and not across
/// the drawing.
public final class CameraBlend: Equatable, Sendable {
    public let a: Camera
    public let b: Camera
    public let p: Double

    init(_ a: Camera, _ b: Camera, _ p: Double) {
        self.a = a
        self.b = b
        self.p = p
    }

    public static func == (x: CameraBlend, y: CameraBlend) -> Bool { x.a == y.a && x.b == y.b && x.p == y.p }
}

extension Camera {
    /// The camera with its viewport moved by `dx`, `dy` in the scene's units, for a scene widened round its
    /// picture. During a move in space the picture is placed by the two shots' viewports, so theirs move too,
    /// and the picture stays where it is as the move begins and ends (EXP-17, EXP-18).
    public func viewportMoved(dx: CGFloat, dy: CGFloat) -> Camera {
        var moved = self
        moved.viewport = viewport.offsetBy(dx: dx, dy: dy)
        if let blend {
            moved.blend = CameraBlend(blend.a.viewportMoved(dx: dx, dy: dy), blend.b.viewportMoved(dx: dx, dy: dy), blend.p)
        }
        return moved
    }
}

extension Camera {
    /// Whether the camera must be seen in space: it is tilted, on a plane other than the ground, or
    /// between two such.
    public var isSpatial: Bool { tilt != 0 || plane != nil || blend != nil }

    /// The corners, in the drawing of the camera's plane, of `box`, a box of the camera's own frame:
    /// turned about its middle by `up` where the camera is turned on the ground (see `Camera`).
    func corners(of box: CGRect) -> [CGPoint] {
        let turned = plane == nil ? up : 0
        return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { sx, sy in
            let q = Self.outOfFrame(CGPoint(x: sx * box.width / 2, y: sy * box.height / 2), up: turned)
            return CGPoint(x: box.midX + q.x, y: box.midY + q.y)
        }
    }

    /// The camera's pose among `space`'s planes.
    public func pose(in space: PlaneSpace) -> CameraPose { fitted(in: space).pose }

    /// The point looked at, and its distance, for a camera standing above the ground point `from`,
    /// facing `heading` at `tilt`, whose line of sight passes `middle`'s distance ahead at `middle`'s
    /// height: so its eye is above `from` at `middle`'s height plus that distance over tan `tilt`. Nil
    /// where `middle` is not ahead along `heading`, or the camera looks straight down (EXP-18).
    public static func standing(above from: CGPoint, looking middle: Vec3, heading: Double, tilt: Double) -> (look: Vec3, distance: Double)? {
        let t = tilt * .pi / 180
        let ahead = (middle - Vec3(Double(from.x), Double(from.y), 0)).dot(Vec3.compass(heading))
        guard sin(t) > 1e-9, ahead > 1e-9 else { return nil }
        let eye = Vec3(Double(from.x), Double(from.y), middle.z + ahead * cos(t) / sin(t))
        let distance = ahead / sin(t)
        let forward = cos(t) * Vec3(0, 0, -1) + sin(t) * Vec3.compass(heading)
        return (eye + distance * forward, distance)
    }

    /// The pose, the share of the viewport that what the camera frames covers once it is fitted
    /// through the perspective (1 for a flat shot, less where the region is foreshortened), and whether
    /// some of what it frames lies behind the eye, so that nothing could be fitted.
    public func fitted(in space: PlaneSpace) -> (pose: CameraPose, coverage: Double, behind: Bool) {
        if let blend {
            let tilting = blend.a.tilt != blend.b.tilt || blend.a.plane != blend.b.plane
            return (CameraPose.between(blend.a.pose(in: space), blend.b.pose(in: space), blend.p, tilting: tilting), 1, false)
        }
        let plane = space.placement(self.plane)
        let mid = CGPoint(x: view.midX, y: view.midY)
        let half = space.lens * .pi / 360
        let distance = max(Double(view.height) * plane.scale / 2 / tan(half), 1e-6)
        let k = Double(min(viewport.width / max(view.width, 1e-9), viewport.height / max(view.height, 1e-9))) / plane.scale
        var pose = CameraPose(look: plane.world(mid), distance: distance, heading: up, tilt: tilt, k: k,
            centre: CGPoint(x: viewport.midX, y: viewport.midY))
        if let from, let stand = Self.standing(above: from, looking: pose.look, heading: up, tilt: tilt) {
            // The camera stands where the shot says, with the lens's focal length; the fit below then
            // zooms until the region fits.
            pose.k *= distance / stand.distance
            pose.look = stand.look
            pose.distance = stand.distance
        }
        // Seen at an angle, what the camera frames is fitted to the picture through the perspective:
        // the camera zooms out until the box round it as the picture shows it fits the viewport as a
        // flat shot's region does, and the picture is moved so that box is centred. The move is a
        // shift of the lens, not a turn, so the perspective does not change.
        var coverage = 1.0
        var behind = false
        if tilt != 0 {
            let box = focus ?? view
            let fitted = corners(of: box) + [CGPoint(x: box.midX, y: box.midY)]
            let shown = fitted.compactMap { pose.project(plane.world($0)) }
            if shown.count == fitted.count {
                let xs = shown.map { Double($0.x) }
                let ys = shown.map { Double($0.y) }
                let (x0, x1, y0, y1) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
                let over = max((x1 - x0) / Double(viewport.width), (y1 - y0) / Double(viewport.height))
                // The area the region's four corners enclose in the picture, after the fit scales it by 1 / over.
                var area = 0.0
                for k in 0..<4 {
                    let (a, b) = (shown[k], shown[(k + 1) % 4])
                    area += Double(a.x * b.y - b.x * a.y)
                }
                coverage = abs(area) / 2 / (over * over) / Double(viewport.width * viewport.height)
                if over > 0 {
                    pose.k /= over
                    let c = pose.centre
                    let mx = Double(c.x) + ((x0 + x1) / 2 - Double(c.x)) / over
                    let my = Double(c.y) + ((y0 + y1) / 2 - Double(c.y)) / over
                    pose.centre = CGPoint(x: 2 * Double(c.x) - mx, y: 2 * Double(c.y) - my)
                }
            } else {
                behind = true
            }
        }
        return (pose, coverage, behind)
    }
}

/// Draws a scene seen through a camera in space: each plane's elements mapped through its placement
/// and the camera's pose, the planes back to front, and the text level.
struct PlaneStage {
    let pose: CameraPose
    let space: PlaneSpace
    let drawing: StageDrawing
    let camera: Camera

    /// Whether `scene` is drawn in space: its document places planes, or its camera is seen in space or
    /// has a backdrop.
    static func draws(_ scene: Scene) -> Bool {
        guard let space = scene.space, let camera = scene.camera else { return false }
        return camera.isSpatial || !space.planes.isEmpty || !camera.backdrops.isEmpty
    }

    static func draw(_ scene: Scene, camera: Camera, space: PlaneSpace, seen: GraphicsContext, fixed: GraphicsContext, with drawing: StageDrawing) {
        let stage = PlaneStage(pose: camera.pose(in: space), space: space, drawing: drawing, camera: camera)
        let moving = scene.elements.filter { $0.isVisible && !$0.fixed }
        for plane in stage.order(moving) {
            for element in moving where space.plane(ofElement: element.id) == plane {
                var layer = seen
                layer.opacity = element.opacity * (1 - stage.dimming(of: element))
                stage.draw(element, transform: element.transform, on: space.placement(plane), in: &layer)
            }
        }
        for element in scene.elements where element.isVisible && element.fixed {
            var layer = fixed
            layer.opacity = element.opacity
            if element.transform != .identity { layer.concatenate(element.transform) }
            drawing.draw(element.kind, strokeWidth: element.strokeWidth, in: &layer)
        }
    }

    /// The planes `elements` lie on, back to front: one plane is drawn before another when every
    /// corner of the other's extent lies on the eye's side of it, or on it. Planes that cannot be
    /// told apart that way are drawn farthest first.
    func order(_ elements: [SceneElement]) -> [String?] {
        var names: [String?] = []
        var extent: [String: CGRect] = [:]
        for e in elements {
            let p = space.plane(ofElement: e.id)
            if !names.contains(p) { names.append(p) }
            if let b = e.bounds { extent[p ?? "", default: b] = extent[p ?? "", default: b].union(b) }
        }
        guard names.count > 1 else { return names }
        let eye = pose.eye
        func corners(_ p: String?) -> [Vec3] { extent[p ?? ""].map { space.placement(p).corners(of: $0) } ?? [] }
        /// Whether `b` is wholly on the eye's side of `a`.
        func before(_ a: String?, _ b: String?) -> Bool {
            let pa = space.placement(a)
            let side = pa.normal.dot(eye - pa.base)
            let tolerance = 1e-6 * max(1, abs(side))
            return corners(b).allSatisfy { c in
                let s = pa.normal.dot(c - pa.base)
                return abs(s) < 1e-3 || (s > 0) == (side > 0) || abs(s) < tolerance
            }
        }
        func depth(_ p: String?) -> Double {
            let cs = corners(p)
            guard !cs.isEmpty else { return 0 }
            return cs.map { pose.camera($0).z }.reduce(0, +) / Double(cs.count)
        }
        return names.sorted { a, b in
            let ab = before(a, b)
            let ba = before(b, a)
            if ab != ba { return ab }
            return depth(a) > depth(b)
        }
    }

    // MARK: Dimming

    /// How strongly `element` is dimmed: by how far its middle lies, in the picture, outside the shot's
    /// region as the picture shows it, measured against the feather as the picture shows it there. A
    /// group is dimmed by its members.
    func dimming(of element: SceneElement) -> Double {
        element.dimmingByMembers { dimming(of: $0, by: camera) } ?? dimming(of: element, by: camera)
    }

    private func dimming(of element: SceneElement, by cam: Camera) -> Double {
        if let blend = cam.blend {
            let a = blend.a.focus == nil ? 0 : dimming(of: element, by: blend.a)
            let b = blend.b.focus == nil ? 0 : dimming(of: element, by: blend.b)
            return a + (b - a) * blend.p
        }
        guard cam.dim > 0, let focus = cam.focus, !element.fixed, let c = element.centre else { return 0 }
        let focusPlane = space.placement(cam.plane)
        let own = space.plane(ofElement: element.id)
        let region = cam.corners(of: focus)
        if own == cam.plane, let b = element.bounds, region.allSatisfy({ b.contains($0) }) { return 0 }
        let shown = region.compactMap { pose.project(focusPlane.world($0)) }
        guard shown.count == region.count else { return 0 }
        guard let s = pose.project(space.placement(own).world(c)) else { return cam.dim }
        let xs = shown.map(\.x), ys = shown.map(\.y)
        let dx = max(xs.min()! - s.x, 0, s.x - xs.max()!)
        let dy = max(ys.min()! - s.y, 0, s.y - ys.max()!)
        let mid = pose.camera(focusPlane.world(CGPoint(x: focus.midX, y: focus.midY)))
        let feather = Double(Camera.feather) * focusPlane.scale * pose.scale(atDepth: max(mid.z, pose.near))
        return cam.dim * min(1, Double(hypot(dx, dy)) / feather)
    }

    // MARK: Drawing

    /// Scene units per unit of the element's drawing at the local point `p`; nil behind the camera.
    func scale(at p: CGPoint, on plane: PlanePlacement) -> Double? {
        let c = pose.camera(plane.world(p))
        guard c.z > pose.near else { return nil }
        return plane.scale * pose.scale(atDepth: c.z)
    }

    func draw(_ element: SceneElement, transform t: CGAffineTransform, on plane: PlanePlacement, in context: inout GraphicsContext) {
        let kind = element.kind
        func colour(_ ink: Ink) -> Color { drawing.colour(ink).color }
        let middle = element.bounds.map { CGPoint(x: $0.midX, y: $0.midY) }
        // A stroke is painted on its plane: its outline is taken in the plane's drawing and that is
        // filled through the picture, so that it narrows as the plane recedes.
        func paint(_ path: Path, _ style: StrokeStyle, _ ink: Ink, opacity: Double = 1) {
            guard let shown = project(path.strokedPath(style), t, plane, closing: true) else { return }
            var layer = context
            layer.opacity *= opacity
            layer.fill(shown, with: .color(colour(ink)))
        }
        switch kind {
        case let .shape(outline, p):
            let path = StageDrawing.path(outline)
            if let fill = p.fill, let shown = project(path, t, plane, closing: true) {
                context.fill(shown, with: .color(colour(fill)))
            }
            if let stroke = p.stroke, p.progress > 0 {
                paint(path.trimmedPath(from: 0, to: min(1, p.progress)),
                    StrokeStyle(lineWidth: p.width, lineCap: .round, lineJoin: .round, dash: p.dash), stroke)
            }
        case let .arrow(points, p, op):
            let width = (element.strokeWidth ?? Components.tradeWidth)
            let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            paint(polyline(Components.partial(points, p)), style, .ink(op))
            if p >= 1 { paint(polyline(Components.arrowHead(endingPath: points, scale: Components.arrowHeadScale(forWidth: width))), style, .ink(op)) }
        case let .divider(from, to):
            paint(polyline([from, to]), StrokeStyle(lineWidth: Components.dividerWidth, dash: Components.dividerDash), .line)
        case let .rule(from, to):
            paint(polyline([from, to]), StrokeStyle(lineWidth: Components.ruleWidth, lineCap: .round), .pencil, opacity: Components.ruleOpacity)
        case let .group(children):
            context.drawLayer { layer in
                for child in children where child.isVisible {
                    var inner = layer
                    inner.opacity = child.opacity
                    draw(child, transform: child.transform.concatenating(t), on: plane, in: &inner)
                }
            }
        case let .words(_, set):
            level(kind, anchor: set.at, t, plane, element, in: &context)
        case let .text(_, at, _), let .label(_, at), let .count(_, at), let .total(_, at, _):
            level(kind, anchor: at, t, plane, element, in: &context)
        case let .numberTag(_, card, _), let .hueTag(_, card, _, _):
            level(kind, anchor: CGPoint(x: card.midX, y: card.midY), t, plane, element, in: &context)
        default:
            // Anything else is drawn through the picture's map at its middle, flattened to a turn, a
            // scale and a shear there.
            guard let m = middle?.applying(t), let s0 = pose.project(plane.world(m)),
                  let sx = pose.project(plane.world(CGPoint(x: m.x + 1, y: m.y))),
                  let sy = pose.project(plane.world(CGPoint(x: m.x, y: m.y + 1))) else { return }
            let a = sx.x - s0.x, b = sx.y - s0.y, c = sy.x - s0.x, d = sy.y - s0.y
            let local = CGAffineTransform(a: a, b: b, c: c, d: d, tx: s0.x - a * m.x - c * m.y, ty: s0.y - b * m.x - d * m.y)
            var layer = context
            layer.concatenate(t.concatenating(local))
            drawing.draw(kind, strokeWidth: element.strokeWidth, in: &layer)
        }
    }

    /// Text or a tag drawn level, facing the picture, at its anchor's place in it, at the size the
    /// picture shows its plane there (EXP-18).
    private func level(_ kind: SceneElement.Kind, anchor: CGPoint, _ t: CGAffineTransform, _ plane: PlanePlacement, _ element: SceneElement, in context: inout GraphicsContext) {
        guard let (s0, k) = levelPlace(anchor, t, plane) else { return }
        let map = CGAffineTransform(translationX: -anchor.x, y: -anchor.y)
            .concatenating(CGAffineTransform(scaleX: k, y: k))
            .concatenating(CGAffineTransform(translationX: s0.x, y: s0.y))
        var layer = context
        layer.concatenate(map)
        drawing.draw(kind, strokeWidth: element.strokeWidth, in: &layer)
    }

    /// Where text anchored at `anchor` stands in the picture, and by how much it is scaled there: the
    /// scale of its plane at that point and of the element's own transform.
    func levelPlace(_ anchor: CGPoint, _ t: CGAffineTransform, _ plane: PlanePlacement) -> (CGPoint, CGFloat)? {
        let at = anchor.applying(t)
        guard let s0 = pose.project(plane.world(at)), let s = scale(at: at, on: plane) else { return nil }
        let grown = Double(sqrt(abs(t.a * t.d - t.b * t.c)))
        return (s0, CGFloat(s * (grown > 0 ? grown : 1)))
    }

    private func polyline(_ points: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(points)
        return p
    }

    /// `path`, a path of an element's drawing moved by `t`, as the picture shows it: curves divided
    /// into short lines, each point carried into space and onto the picture, and whatever lies behind
    /// the camera cut away. `closing` closes each part, for a fill.
    func project(_ path: Path, _ t: CGAffineTransform, _ plane: PlanePlacement, closing: Bool) -> Path? {
        var parts: [[Vec3]] = []
        var current: [Vec3] = []
        var last = CGPoint.zero
        var first = CGPoint.zero
        func cam(_ p: CGPoint) -> Vec3 { pose.camera(plane.world(p.applying(t))) }
        func finish(closed: Bool) {
            if closed, let f = current.first { current.append(f) }
            if current.count > 1 { parts.append(current) }
            current = []
        }
        let n = 16
        path.forEach { element in
            switch element {
            case let .move(to):
                finish(closed: closing)
                current = [cam(to)]
                last = to
                first = to
            case let .line(to):
                if current.isEmpty { current = [cam(last)] }
                current.append(cam(to))
                last = to
            case let .quadCurve(to, c):
                if current.isEmpty { current = [cam(last)] }
                for k in 1...n {
                    let u = CGFloat(k) / CGFloat(n), v = 1 - u
                    current.append(cam(CGPoint(x: v * v * last.x + 2 * v * u * c.x + u * u * to.x, y: v * v * last.y + 2 * v * u * c.y + u * u * to.y)))
                }
                last = to
            case let .curve(to, c1, c2):
                if current.isEmpty { current = [cam(last)] }
                for k in 1...n {
                    let u = CGFloat(k) / CGFloat(n), v = 1 - u
                    let x = v * v * v * last.x + 3 * v * v * u * c1.x + 3 * v * u * u * c2.x + u * u * u * to.x
                    let y = v * v * v * last.y + 3 * v * v * u * c1.y + 3 * v * u * u * c2.y + u * u * u * to.y
                    current.append(cam(CGPoint(x: x, y: y)))
                }
                last = to
            case .closeSubpath:
                if !current.isEmpty, last != first { current.append(cam(first)) }
                finish(closed: closing)
                last = first
            }
        }
        finish(closed: closing)
        let near = pose.near
        var out = Path()
        for part in parts {
            if closing {
                // A fill: the polygon cut by the plane just in front of the eye.
                var clipped: [Vec3] = []
                for (a, b) in zip(part, part.dropFirst() + [part[0]]) {
                    let ina = a.z > near, inb = b.z > near
                    if ina { clipped.append(a) }
                    if ina != inb {
                        let u = (near - a.z) / (b.z - a.z)
                        clipped.append(Vec3.mix(a, b, u))
                    }
                }
                guard clipped.count > 2 else { continue }
                out.addLines(clipped.map { pose.screen($0) })
                out.closeSubpath()
            } else {
                var run: [CGPoint] = []
                for (a, b) in zip(part, part.dropFirst()) {
                    let ina = a.z > near, inb = b.z > near
                    if ina && run.isEmpty { run.append(pose.screen(a)) }
                    if ina && inb {
                        run.append(pose.screen(b))
                    } else if ina != inb {
                        let m = Vec3.mix(a, b, (near - a.z) / (b.z - a.z))
                        if ina {
                            run.append(pose.screen(m))
                            out.addLines(run)
                            run = []
                        } else {
                            run = [pose.screen(m), pose.screen(b)]
                        }
                    }
                }
                if run.count > 1 { out.addLines(run) }
            }
        }
        return out.isEmpty ? nil : out
    }
}

// MARK: What a camera in space shows

/// Where a camera in space stands and what it sees, in the drawing's units (EXP-18).
public struct SpaceCamera: Equatable, Sendable {
    public var tilt: Double
    /// The direction it faces, in degrees clockwise from twelve.
    public var facing: Double
    /// The plane the shot is on; nil for the ground.
    public var plane: String?
    public var eye: Vec3
    public var looksAt: Vec3
    /// The vertical angle of view, in degrees.
    public var lens: Double
    /// The ground point the shot stands above, where it says (`from`); nil where it stands at the distance its lens gives.
    public var from: CGPoint?
}

extension Camera {
    /// Where the camera stands, and what it looks at, among `space`'s planes.
    public func spaceCamera(in space: PlaneSpace) -> SpaceCamera {
        let pose = pose(in: space)
        return SpaceCamera(tilt: pose.tilt, facing: pose.heading, plane: plane, eye: pose.eye, looksAt: pose.look, lens: space.lens, from: from)
    }
}

/// What a still of a scene seen in space shows: the size each text is drawn at, and each element
/// that cannot be seen, with why.
public struct SpaceReport: Equatable, Sendable {
    public struct Text: Equatable, Sendable {
        public var id: String
        /// The size it is drawn at, in the scene's units, at its anchor.
        public var size: Double
        /// How strongly it is dimmed, 0 to 1.
        public var dimming: Double
    }

    public struct Hidden: Equatable, Sendable {
        public enum Why: Equatable, Sendable {
            /// Its middle lies inside the filled shape `by`, of the plane `plane` (nil for the ground), which is drawn after its own.
            case behindPlane(plane: String?, by: String)
            case outsideThePicture
            case behindTheCamera
        }

        public var id: String
        public var why: Why
        /// How strongly it is dimmed, 0 to 1: an element out of shot is not meant to be seen.
        public var dimming: Double
        /// Whether it is only a line, which may run behind a plane without a fault, as a grid does.
        public var isLine: Bool
    }

    public var texts: [Text] = []
    public var hidden: [Hidden] = []
}

extension SpaceReport {
    /// The smallest a text is drawn at before a document is warned of it: two thirds of the body size.
    public static var smallestText: Double { (DocumentFilm.textDefaults["body"]?.0 ?? 26) * 2 / 3 }
}

extension PlaneStage {
    /// What `scene`, drawn through this stage's camera, shows of each text and each element.
    func report(_ scene: Scene) -> SpaceReport {
        var report = SpaceReport()
        let moving = scene.elements.filter { $0.isVisible && !$0.fixed }
        let planes = order(moving)
        let viewport = camera.viewport
        for element in moving {
            let own = space.plane(ofElement: element.id)
            let placement = space.placement(own)
            for (text, anchor, size, transform) in texts(of: element, transform: element.transform) {
                guard let (_, k) = levelPlace(anchor, transform, placement) else { continue }
                report.texts.append(.init(id: text, size: size * Double(k), dimming: dimming(of: element)))
            }
            guard let c = element.centre else { continue }
            let dimming = dimming(of: element)
            let depth = pose.camera(placement.world(c)).z
            let why: SpaceReport.Hidden.Why?
            if depth <= pose.near {
                why = .behindTheCamera
            } else if let s = pose.project(placement.world(c)), !viewport.contains(s) {
                why = .outsideThePicture
            } else if let s = pose.project(placement.world(c)), let covered = covering(s, after: own, in: planes, moving) {
                why = covered
            } else {
                why = nil
            }
            if let why {
                var line = false
                switch element.kind {
                case .rule, .divider: line = true
                case let .shape(_, paint): line = paint.fill == nil
                default: break
                }
                report.hidden.append(.init(id: element.id, why: why, dimming: dimming, isLine: line))
            }
        }
        return report
    }

    /// The filled shape, on a plane drawn after `own`, that the picture point `s` lies inside.
    private func covering(_ s: CGPoint, after own: String?, in planes: [String?], _ elements: [SceneElement]) -> SpaceReport.Hidden.Why? {
        guard let k = planes.firstIndex(where: { $0 == own }) else { return nil }
        for later in planes[(k + 1)...] {
            let placement = space.placement(later)
            for element in elements where space.plane(ofElement: element.id) == later {
                for (id, path, transform, opacity) in fills(of: element, transform: element.transform) where opacity >= 0.5 {
                    if let shown = project(path, transform, placement, closing: true), shown.contains(s) {
                        return .behindPlane(plane: later, by: id)
                    }
                }
            }
        }
        return nil
    }

    /// The filled shapes of `element`, or of its group's members, with their paths and transforms.
    private func fills(of element: SceneElement, transform t: CGAffineTransform) -> [(String, Path, CGAffineTransform, Double)] {
        switch element.kind {
        case let .shape(outline, paint) where paint.fill != nil:
            return [(element.id, StageDrawing.path(outline), t, element.opacity)]
        case let .group(children):
            return children.filter(\.isVisible).flatMap { fills(of: $0, transform: $0.transform.concatenating(t)).map { ($0.0, $0.1, $0.2, $0.3 * element.opacity) } }
        default:
            return []
        }
    }

    /// The text of `element`, or of its group's members: the id, the anchor, the size it is set at
    /// and the transform it is drawn through.
    private func texts(of element: SceneElement, transform t: CGAffineTransform) -> [(String, CGPoint, Double, CGAffineTransform)] {
        switch element.kind {
        case let .words(text, set) where !text.isEmpty: return [(element.id, set.at, set.size, t)]
        case let .label(text, at) where !text.isEmpty: return [(element.id, at, Components.labelSize, t)]
        case let .text(text, at, style) where !text.isEmpty:
            let size: Double =
                switch style {
                case .label: Components.labelSize
                case .heading: Components.headingSize
                case .worked: Components.workedSize
                case .problem: Components.problemSize
                case .note: Components.noteSize
                }
            return [(element.id, at, size, t)]
        case let .group(children):
            return children.filter(\.isVisible).flatMap { texts(of: $0, transform: $0.transform.concatenating(t)) }
        default:
            return []
        }
    }
}

extension Scene {
    /// The colours drawn behind everything over the whole drawing area, not only the picture: the backdrops
    /// of a scene seen in space, whose camera has them (EXP-18).
    var backdrops: [CameraBackdrop] {
        PlaneStage.draws(self) ? camera?.backdrops ?? [] : []
    }

    /// Where the planes are drawn, in the scene's units, in a drawing area of `area` points: the camera's viewport,
    /// and, while a backdrop fills the whole area, out to the area's edges on each side where the viewport reaches the
    /// scene's edge. The backdrop makes the bands beside or above and below the scene part of the picture, so a plane
    /// that runs past the viewport's edge, as the panel does while the camera tilts up to it, is seen in them and not
    /// cut along a line in the middle of the backdrop. A side of the viewport short of the scene's edge, below the band
    /// kept for fixed elements, keeps its edge (EXP-18).
    func picture(in area: CGSize) -> CGRect? {
        guard let viewport = camera?.viewport else { return nil }
        let (s, origin) = fit(in: area)
        guard !backdrops.isEmpty, s > 0 else { return viewport }
        let whole = CGRect(x: -origin.x / s, y: -origin.y / s, width: area.width / s, height: area.height / s)
        let tolerance = 1e-6 * max(size.width, size.height, 1)
        let x0 = viewport.minX <= tolerance ? whole.minX : viewport.minX
        let y0 = viewport.minY <= tolerance ? whole.minY : viewport.minY
        let x1 = viewport.maxX >= size.width - tolerance ? whole.maxX : viewport.maxX
        let y1 = viewport.maxY >= size.height - tolerance ? whole.maxY : viewport.maxY
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// What this scene shows of its texts and elements, when it is seen in space; nil otherwise.
    public var spaceReport: SpaceReport? {
        guard PlaneStage.draws(self), let space, let camera else { return nil }
        let stage = PlaneStage(
            pose: camera.pose(in: space), space: space, drawing: StageDrawing(colour: { _ in RGB(red: 0, green: 0, blue: 0) }, fonts: .system), camera: camera)
        return stage.report(self)
    }
}
