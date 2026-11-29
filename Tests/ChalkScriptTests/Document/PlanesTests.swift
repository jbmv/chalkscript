import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ChalkScript
import struct ChalkScript.Scene

// Planes, and a shot that tilts (capability `drawing.planes`, EXP-18): a document places named planes
// in space, puts elements on them, and a shot may tilt and be on a plane. The reader and the film
// refuse what cannot be drawn, the painter draws each plane through the camera's projection, and the
// camera moves with the eye in a straight line when the tilt or the plane changes.

struct PlanesTests {
    /// The Earth, its orbit and a ground grid, as the diagram lies on the ground, and a panel
    /// that stands on it west of the Earth: what we see from the Earth. Four shots: the whole
    /// diagram from above, a turned look into the Earth, a level look at the panel, and an
    /// oblique look at the diagram with the panel standing beyond it.
    static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "sky", "title": "Sky", "sourceLocale": "en-US",
          "requires": ["drawing.planes"],
          "params": {}, "samples": [{}],
          "layouts": { "stage": { "size": [1420, 800], "camera": true } },
          "planes": { "sky": { "origin": [815, 815], "at": [295, 260], "toward": 270, "tilt": 90 } },
          "elements": {
            "grid": { "kind": "line", "repeat": 5, "from": [-400, "100 * i + 100"], "to": [1900, "100 * i + 100"], "ink": "line", "width": 2, "z": -5 },
            "earth": { "kind": "shape", "ellipse": [758, 228, 64, 64], "fill": "text" },
            "orbit": { "kind": "shape", "points": [{ "arc": [790, 260, 150], "from": 270, "to": -90 }], "ink": "muted", "width": 2 },
            "labelEarth": { "kind": "text", "at": [790, 330], "anchor": "middle", "style": "body", "text": "label" },
            "card": { "kind": "shape", "rect": [490, 450, 650, 365], "corner": 18, "fill": "sheet", "ink": "line", "width": 3, "plane": "sky", "z": -1 },
            "disc": { "kind": "shape", "ellipse": [615, 530, 190, 190], "fill": "muted", "ink": "line", "plane": "sky" },
            "seeLabel": { "kind": "text", "at": [710, 505], "anchor": "middle", "style": "note", "text": "label", "plane": "sky" }
          },
          "parts": { "home": "earth", "top": "earth + orbit + labelEarth", "sky": "card + disc + seeLabel" },
          "shots": {
            "system": { "frame": ["top"], "margin": 30 },
            "dive": { "frame": ["home"], "margin": 12, "up": 270 },
            "sky": { "frame": ["sky"], "margin": 15, "plane": "sky", "up": 270, "tilt": 90 },
            "overview": { "frame": ["top"], "margin": 20, "up": 270, "tilt": 55 }
          },
          "opening": "system",
          "sequence": ["meet", "dive", "look", "back"],
          "steps": {
            "meet": { "say": "line", "shot": "system" },
            "dive": { "say": "line", "shot": "dive" },
            "look": { "say": "line", "shot": "sky" },
            "back": { "say": "line", "shot": "overview" }
          },
          "wording": { "en-US": { "shared": { "label": { "text": "Earth", "visual": true } }, "plain": { "line": "Look." } } }
        }
        """#

    static let json = try! JSONValue.parse(source)

    func explainer(_ json: JSONValue = Self.json) throws -> DocumentExplainer {
        let reading = ExplainerDocument.read(json.data)
        let doc = try #require(reading.document)
        #expect(reading.findings.errors.isEmpty, "\(reading.findings)")
        return try DocumentExplainer(document: doc, problem: [:])
    }

    /// The findings of the reader for `json`.
    func reading(_ json: JSONValue) -> DocumentReading { ExplainerDocument.read(json.data) }

    /// The findings the film's construction refuses `json` with, when the reader accepts it.
    func refusal(_ json: JSONValue) throws -> [DocumentFinding] {
        let reading = reading(json)
        let doc = try #require(reading.document)
        #expect(reading.findings.errors.isEmpty, "\(reading.findings)")
        do { _ = try DocumentExplainer(document: doc, problem: [:]); return [] } catch { return error.findings }
    }

    func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 1e-6) -> Bool { abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance }

    func space(_ e: DocumentExplainer) throws -> PlaneSpace { try #require(e.film.painter.space) }

    func camera(_ e: DocumentExplainer, _ shot: String) throws -> Camera { try #require(e.film.camera(shot)) }

    // MARK: reading

    @Test func aDocumentThatRequiresPlanesPlacesThemAndHasTiltedShots() throws {
        let r = reading(Self.json)
        #expect(r.conforms, "\(r.findings)")
        let e = try explainer()
        let s = try space(e)
        #expect(s.planes["sky"] == PlanePlacement(origin: CGPoint(x: 815, y: 815), at: CGPoint(x: 295, y: 260), height: 0, toward: 270, tilt: 90, scale: 1))
        #expect(s.planeOf == ["card": "sky", "disc": "sky", "seeLabel": "sky"])
        #expect(s.lens == PlaneSpace.defaultLens)
        let sky = try camera(e, "sky")
        #expect(sky.tilt == 90 && sky.plane == "sky" && sky.up == 270)
        let overview = try camera(e, "overview")
        #expect(overview.tilt == 55 && overview.plane == nil && overview.up == 270)
        #expect(try camera(e, "system").isSpatial == false)
    }

    @Test func theCapabilityIsListedAndAnythingThatUsesItNeedsIt() throws {
        #expect(ExplainerDocument.capabilities.contains("drawing.planes"))
        let bare = Self.json.setting("/requires", nil)
        let r = reading(bare)
        // Reported once, at the first use.
        #expect(r.findings.errors.filter { $0.code == .capability }.count == 1, "\(r.findings)")
        has(r, .error, .capability, "/planes", "drawing.planes")
        has(reading(Self.json.setting("/planes", nil).setting("/elements/card/plane", nil).setting("/elements/disc/plane", nil)
            .setting("/elements/seeLabel/plane", nil).setting("/shots/sky/plane", nil).setting("/requires", nil)),
            .error, .capability, "/shots/overview/tilt", "drawing.planes")
        has(reading(Self.json.setting("/requires", nil).setting("/planes", nil)), .error, .capability, "/elements/card/plane", "drawing.planes")
        // A player without it refuses the document and names it.
        has(ExplainerDocument.read(Self.json.data, capabilities: []), .error, .capability, "/requires/0", "drawing.planes")
        // The style's lens is part of the capability.
        let lens = Self.json.setting("/requires", nil).setting("/style", try JSONValue.parse(#"{ "motion": { "camera": { "lens": 30 } } }"#))
        has(reading(lens), .error, .capability, "/planes", "drawing.planes")
    }

    @Test func aPlaneHasItsPlacementAndNoOtherKey() throws {
        func faulty(_ pointer: String, _ value: String) throws -> DocumentReading { reading(Self.json.setting("/planes/sky" + pointer, try JSONValue.parse(value))) }
        has(try faulty("/at", "[1]"), .error, .schema, "/planes/sky/at", "not a point")
        has(try faulty("/origin", #"["a", 2]"#), .error, .schema, "/planes/sky/origin", "not a point")
        has(try faulty("/tilt", "95"), .error, .schema, "/planes/sky/tilt", "0 (lying flat) to 90")
        has(try faulty("/tilt", "-1"), .error, .schema, "/planes/sky/tilt")
        has(try faulty("/scale", "0"), .error, .schema, "/planes/sky/scale", "above 0")
        has(try faulty("/height", #""high""#), .error, .schema, "/planes/sky/height", "not a number")
        has(try faulty("/toward", #""270""#), .error, .schema, "/planes/sky/toward", "not a number")
        has(try faulty("/roll", "3"), .warning, .unknown, "/planes/sky/roll")
        has(reading(Self.json.setting("/planes/sky/at", nil)), .error, .schema, "/planes/sky", "'at'")
        has(reading(Self.json.setting("/planes/ground", try JSONValue.parse(#"{ "at": [0, 0] }"#))), .error, .schema, "/planes/ground", "the ground")
        let fine = Self.json.setting("/planes/sky", try JSONValue.parse(#"{ "at": [0, 0], "height": 20, "toward": 450, "tilt": 0, "scale": 2.5 }"#))
        #expect(reading(fine).conforms, "\(reading(fine).findings)")
    }

    @Test func anElementIsOnAPlaneThatExistsAndNotFixed() throws {
        has(reading(Self.json.setting("/elements/card/plane", .string("roof"))), .error, .ref, "/elements/card/plane", "no plane 'roof'")
        has(reading(Self.json.setting("/elements/card/fixed", .bool(true))), .error, .schema, "/elements/card/plane", "fixed")
        has(reading(Self.json.setting("/elements/card/plane", .number(1))), .error, .schema, "/elements/card/plane", "not a string")
        // The ground is named `ground`.
        #expect(reading(Self.json.setting("/elements/earth/plane", .string("ground"))).conforms)
    }

    @Test func aShotsTiltIsFromLookingDownToLookingLevelAndItsPlaneExists() throws {
        has(reading(Self.json.setting("/shots/overview/tilt", .number(91))), .error, .schema, "/shots/overview/tilt", "0 (looking down) to 90")
        has(reading(Self.json.setting("/shots/overview/tilt", .number(-5))), .error, .schema, "/shots/overview/tilt")
        has(reading(Self.json.setting("/shots/overview/plane", .string("roof"))), .error, .ref, "/shots/overview/plane", "no plane 'roof'")
        // A tilt is a number or an expression, as `up` is, and a name it uses must be known.
        has(reading(Self.json.setting("/shots/overview/tilt", .string("nothing"))), .error, .expr, "/shots/overview/tilt")
        #expect(reading(Self.json.setting("/shots/overview/tilt", .string("40 + 15"))).conforms)
        // An expression that comes out of range is refused when the shot is framed.
        let found = try refusal(Self.json.setting("/shots/overview/tilt", .string("40 * 3")))
        #expect(found.map(\.path) == ["/shots/overview/tilt"] && found[0].message.contains("0 (looking down) to 90"), "\(found)")
    }

    @Test func aShotThatFollowsAValueIsNotTiltedAndNotOnAPlane() throws {
        let vars = Self.json.setting("/vars", try JSONValue.parse(#"{ "g": 0 }"#))
            .setting("/requires", try JSONValue.parse(#"["drawing.follow", "drawing.planes"]"#))
            .setting("/steps/dive/actions", try JSONValue.parse(#"{ "grow": { "do": "set", "value": "g", "to": 1, "dur": 3 } }"#))
        #expect(reading(vars.setting("/shots/dive/follow", .string("g"))).findings.errors.filter { $0.code == .capability }.isEmpty)
        let tilted = vars.setting("/shots/overview/follow", .string("g"))
        has(reading(tilted), .error, .capability, "/shots/overview/follow", "follows a value and is tilted")
        has(reading(vars.setting("/shots/sky/follow", .string("g"))), .error, .capability, "/shots/sky/follow", "is on the plane sky")
    }

    /// Step `s` with a tap act that targets the Earth, in the shot `shot`.
    func acting(in shot: String, _ extra: JSONValue = .null) throws -> JSONValue {
        var doc = Self.json.setting("/steps/dive/shot", .string(shot))
            .setting("/steps/dive/act", try JSONValue.parse(#"{ "input": "tap", "targets": "earth" }"#))
        if extra != .null { doc = doc.setting("/steps/dive/actions", extra) }
        return doc
    }

    @Test func aStepWithAnActIsNotInAShotThatIsTiltedOrOnAPlane() throws {
        let allowed = reading(try acting(in: "system"))
        #expect(allowed.findings.errors.isEmpty, "\(allowed.findings)")
        has(reading(try acting(in: "overview")), .error, .capability, "/steps/dive/act", "its shot overview is tilted")
        has(reading(try acting(in: "sky")), .error, .capability, "/steps/dive/act", "its shot sky is on the plane sky")
        // A step that names no shot is in the one the step before held.
        let holding = try acting(in: "system").setting("/steps/meet/shot", .string("overview")).setting("/steps/dive/shot", nil)
        has(reading(holding), .error, .capability, "/steps/dive/act", "overview")
        // And so is one that moves the camera to such a shot with a frame.
        let framed = try acting(in: "system", try JSONValue.parse(#"{ "look": { "do": "frame", "shot": "overview" } }"#))
        has(reading(framed), .error, .capability, "/steps/dive/act", "overview")
        // The message says what to change.
        let found = reading(try acting(in: "overview")).findings.filter { $0.path == "/steps/dive/act" }
        #expect(found.first?.message.contains("not tilted") == true && found.first?.message.contains("EXP-18") == true, "\(found)")
    }

    // MARK: the film's refusals

    @Test func twoPlanesWhoseDrawingsCrossAreRefusedAndOneThatTouchesTheGroundIsNot() throws {
        #expect(try refusal(Self.json).isEmpty, "the panel stands on the ground along an edge")
        // A second panel whose drawing reaches below the ground it stands on crosses it.
        let through = Self.json
            .setting("/planes/under", try JSONValue.parse(#"{ "origin": [0, 0], "at": [500, 300], "toward": 0, "tilt": 90 }"#))
            .setting("/elements/post", try JSONValue.parse(#"{ "kind": "shape", "rect": [0, -50, 40, 100], "fill": "text", "plane": "under" }"#))
        let found = try refusal(through)
        #expect(found.count == 1 && found[0].path == "/planes/under", "\(found)")
        #expect(found.first?.message.contains("planes ground and under cross each other") == true, "\(found)")
        // Two upright panels that cut through each other cross; two that stand clear do not.
        let panels = Self.json
            .setting("/planes/wall", try JSONValue.parse(#"{ "origin": [0, 0], "at": [300, 300], "toward": 0, "tilt": 90 }"#))
            .setting("/planes/fence", try JSONValue.parse(#"{ "origin": [0, 0], "at": [300, 300], "toward": 90, "tilt": 90 }"#))
            .setting("/elements/a", try JSONValue.parse(#"{ "kind": "shape", "rect": [-100, 0, 200, 80], "fill": "text", "plane": "wall" }"#))
            .setting("/elements/b", try JSONValue.parse(#"{ "kind": "shape", "rect": [-100, 0, 200, 80], "fill": "text", "plane": "fence" }"#))
        let crossing = try refusal(panels)
        #expect(crossing.count == 1 && crossing.first?.message.contains("planes fence and wall cross each other") == true, "\(crossing)")
        let clear = panels.setting("/planes/fence/at", try JSONValue.parse("[300, 700]"))
        #expect(try refusal(clear).isEmpty)
    }

    @Test func aGroupHasMembersOnOneplaneOnly() throws {
        let group = Self.json.setting("/elements/panel", try JSONValue.parse(#"{ "kind": "group", "members": "card + disc", "plane": "sky" }"#))
        #expect(try refusal(group).isEmpty)
        let across = Self.json.setting("/elements/panel", try JSONValue.parse(#"{ "kind": "group", "members": "card + earth", "plane": "sky" }"#))
        let found = try refusal(across)
        #expect(found.count == 1 && found[0].path == "/elements/panel/members", "\(found)")
        #expect(found[0].message.contains("earth lies on the ground and its group panel on the plane sky"), "\(found)")
        // A group on the ground with a member on a plane is across planes too.
        let other = Self.json.setting("/elements/panel", try JSONValue.parse(#"{ "kind": "group", "members": "earth + disc" }"#))
        #expect(try refusal(other).first?.message.contains("disc lies on the plane sky and its group panel on the ground") == true)
    }

    @Test func aShotFramesPartsOfOnePlaneAndIsOnThatPlane() throws {
        // Parts on two planes.
        let both = Self.json.setting("/shots/overview/frame", try JSONValue.parse(#"["top", "sky"]"#))
        let found = try refusal(both)
        #expect(found.count == 1 && found[0].path == "/shots/overview/frame", "\(found)")
        #expect(found[0].message.contains("more than one plane") && found[0].message.contains("top lies on the ground")
            && found[0].message.contains("sky lies on the plane sky"), "\(found)")
        // Parts on a plane, in a shot that is not.
        let ground = try refusal(Self.json.setting("/shots/sky/plane", nil))
        #expect(ground.count == 1 && ground[0].message.contains("is on the ground, and the part sky it frames lies on the plane sky")
            && ground[0].message.contains(#"give it "plane": "sky""#), "\(ground)")
        // Parts on the ground, in a shot on a plane.
        let wrong = try refusal(Self.json.setting("/shots/overview/plane", .string("sky")))
        #expect(wrong.first?.message.contains("is on the plane sky, and the part top it frames lies on the ground") == true
            && wrong.first?.message.contains(#"remove its "plane""#) == true, "\(wrong)")
        // A shot of a region alone is on whatever plane it names, and an arrow or outline reaches elements of its plane only.
        let region = Self.json.setting("/shots/sky", try JSONValue.parse(#"{ "region": [500, 460, 600, 340], "plane": "sky", "tilt": 90, "up": 270 }"#))
        #expect(try refusal(region).isEmpty)
        let arrow = Self.json.setting("/elements/pointer", try JSONValue.parse(#"{ "kind": "arrow", "from": "earth", "to": [700, 200], "ink": "result", "plane": "sky" }"#))
        #expect(try refusal(arrow).first?.message.contains("pointer lies on the plane sky and earth on the ground") == true)
    }

    // MARK: checking a tilted shot without watching it

    /// The warnings the player gives `json`, which it plays without an error.
    func warnings(_ json: JSONValue) throws -> [DocumentFinding] {
        let reading = reading(json)
        let doc = try #require(reading.document)
        #expect(reading.findings.errors.isEmpty, "\(reading.findings)")
        return try DocumentExplainer(document: doc, problem: [:]).resolved.findings
    }

    func matching(_ found: [DocumentFinding], _ path: String, _ text: String...) -> Bool {
        found.contains { $0.path == path && text.allSatisfy($0.message.contains) }
    }

    @Test func aDocumentWhoseTiltedShotsAreSoundGivesNoFinding() throws {
        #expect(try warnings(Self.json).isEmpty)
    }

    @Test func aRegionThatLiesPartlyBehindTheCameraIsRefused() throws {
        // A wide lens, looking level along the ground at a region that is deeper than the camera is far from it.
        let wide = Self.json.setting("/style", try JSONValue.parse(#"{ "motion": { "camera": { "lens": 120 } } }"#))
            .setting("/shots/level", try JSONValue.parse(#"{ "frame": ["top"], "margin": 20, "tilt": 90 }"#))
            .setting("/steps/back/shot", .string("level"))
        let found = try refusal(wide)
        #expect(matching(found, "/shots/level", "step back", "partly behind the camera", "lower its tilt"), "\(found)")
    }

    @Test func aRegionForeshortenedToASliverIsWarnedOf() throws {
        let steep = Self.json.setting("/shots/overview/tilt", .number(80))
        let found = try warnings(steep)
        #expect(matching(found, "/shots/overview", "covers 17 percent of the picture at tilt 80", "foreshortened", "lower the tilt"), "\(found)")
        #expect(try warnings(Self.json.setting("/shots/overview/tilt", .number(55))).isEmpty)
    }

    @Test func anEyeBelowTheGroundIsRefused() throws {
        // A panel stood in a pit: its region lies below the ground, and so does a camera that looks level at it.
        let pit = Self.json.setting("/planes/sky/height", .number(-400))
        let found = try refusal(pit)
        #expect(matching(found, "/shots/sky", "below the ground", "raise the plane"), "\(found)")
    }

    @Test func anEyeBehindThePlaneAShotFramesIsRefusedAndTheMessageSaysHowToTurnIt() throws {
        // Facing east, the camera stands west of a panel that faces west, and sees its back.
        let behind = Self.json.setting("/shots/sky/up", .number(90))
        let found = try refusal(behind)
        #expect(matching(found, "/shots/sky", "behind the plane sky", "would see its back", "a toward of 90"), "\(found)")
    }

    @Test func aStillThatShowsTheBackOfAPlaneIsWarnedOf() throws {
        // Facing east from beyond the Earth, the camera stands west of the panel, which faces west.
        let from = Self.json.setting("/shots/overview/up", .number(90)).setting("/planes/sky/at", try JSONValue.parse("[500, 260]"))
        let found = try warnings(from)
        #expect(matching(found, "/planes/sky", "step back", "the back of the plane sky", "toward"), "\(found)")
    }

    @Test func anElementInShotThatAPlaneHidesIsNamedAndOneOutOfShotIsNot() throws {
        // A label on the ground just beyond the panel, in the overview that frames it, is covered by the panel.
        let behind = Self.json
            .setting("/elements/labelFar", try JSONValue.parse(#"{ "kind": "text", "at": [210, 200], "anchor": "middle", "style": "body", "text": "label" }"#))
            .setting("/parts/top", .string("earth + orbit + labelEarth + labelFar"))
        let found = try warnings(behind)
        #expect(matching(found, "/elements/labelFar", "step back", "labelFar is behind the plane sky", "under card", "not dimmed"), "\(found)")
        // What the panel hides while the camera looks at it is out of shot and dimmed, and is not named.
        #expect(!found.contains { $0.path == "/elements/labelEarth" || $0.path == "/elements/earth" }, "\(found)")
        // The same label, seen in the shot, is on the picture's report of the step with what hides it.
        let e = try explainer(behind)
        let report = try #require(e.cameraReport(step: 3, at: .infinity, areaRatio: 1.775).seen)
        let hidden = try #require(report.hidden.first { $0.id == "labelFar" })
        #expect(hidden.why == .behindPlane(plane: "sky", by: "card") && hidden.dimming < 0.05)
    }

    @Test func textDrawnSmallOnARecedingPlaneIsWarnedOf() throws {
        let tiny = Self.json
            .setting("/elements/fine", try JSONValue.parse(#"{ "kind": "text", "at": [790, 150], "anchor": "middle", "style": "body", "size": 5, "text": "label" }"#))
            .setting("/parts/top", .string("earth + orbit + labelEarth + fine"))
        let found = try warnings(tiny)
        #expect(matching(found, "/elements/fine", "step back", "the text fine is drawn at 14.7", "two thirds of the body size", "larger size"), "\(found)")
        // A text of the body size at the sky panel's own scale is not warned of.
        #expect(!matching(try warnings(Self.json), "/elements/seeLabel", "the text"))
    }

    // MARK: the camera

    @Test func aFlatShotInADocumentWithPlanesIsSeenAsTheFlatCameraSeesIt() throws {
        let e = try explainer()
        let s = try space(e)
        for shot in ["system", "dive"] {
            let c = try camera(e, shot)
            let pose = c.pose(in: s)
            #expect(pose.tilt == 0 && pose.heading == c.up)
            for p in [CGPoint(x: 100, y: 100), CGPoint(x: 790, y: 260), CGPoint(x: 1500, y: -40), CGPoint(x: c.view.midX, y: c.view.midY)] {
                let flat = p.applying(c.transform)
                let seen = try #require(pose.project(PlanePlacement.ground.world(p)))
                #expect(near(flat, seen, 1e-6), "\(shot): \(p) is at \(flat) on the flat camera and \(seen) in space")
            }
        }
    }

    @Test func aTiltedShotRecedesAndItsRegionFitsThePicture() throws {
        let e = try explainer()
        let s = try space(e)
        let c = try camera(e, "overview")
        let pose = c.pose(in: s)
        // Facing west and raised by 55 degrees: the eye is east of what it looks at, and above the ground.
        #expect(pose.eye.x > pose.look.x && pose.eye.z > 0 && abs(pose.eye.y - pose.look.y) < 1e-9)
        // Two equal steps along the ground, one farther away than the other: the far one is drawn shorter.
        let nearStep = try #require(pose.project(Vec3(900, 300, 0))).distance(to: #require(pose.project(Vec3(900, 400, 0))))
        let farStep = try #require(pose.project(Vec3(300, 300, 0))).distance(to: #require(pose.project(Vec3(300, 400, 0))))
        #expect(farStep < nearStep * 0.9, "\(farStep) against \(nearStep)")
        // The region as the picture shows it fits the viewport, and fills it along one side.
        let focus = try #require(c.focus)
        let shown = c.corners(of: focus).map { pose.project(PlanePlacement.ground.world($0))! }
        let (x0, x1) = (shown.map(\.x).min()!, shown.map(\.x).max()!)
        let (y0, y1) = (shown.map(\.y).min()!, shown.map(\.y).max()!)
        #expect(x0 >= c.viewport.minX - 1e-6 && x1 <= c.viewport.maxX + 1e-6 && y0 >= c.viewport.minY - 1e-6 && y1 <= c.viewport.maxY + 1e-6)
        #expect(abs((x1 - x0) / c.viewport.width - 1) < 1e-6 || abs((y1 - y0) / c.viewport.height - 1) < 1e-6)
        // The picture is centred on that box.
        #expect(abs((x0 + x1) / 2 - c.viewport.midX) < 1e-6 && abs((y0 + y1) / 2 - c.viewport.midY) < 1e-6)
    }

    @Test func aShotOnAnUprightPlaneIsSeenFromTheEarthLookingLevel() throws {
        let e = try explainer()
        let s = try space(e)
        let c = try camera(e, "sky")
        let pose = c.pose(in: s)
        // Facing west, level: the panel, which faces west too, is read the right way up. The camera
        // stands east of the panel's foot by the distance at which the lens shows the view's height,
        // level with the panel's middle, and on the line across its middle.
        #expect(pose.tilt == 90 && pose.heading == 270)
        let distance = Double(c.view.height) / 2 / tan(s.lens * .pi / 360)
        #expect(abs(pose.eye.x - (295 + distance)) < 1e-6 && abs(pose.eye.y - 260) < 1e-6, "\(pose.eye)")
        #expect(abs(pose.eye.z - (815 - Double(c.view.midY))) < 1e-6, "\(pose.eye)")
        // Level, the panel is not foreshortened: its corners make the same rectangle the flat view of its region would.
        let focus = try #require(c.focus)
        let place = s.placement("sky")
        let shown = place.corners(of: focus).map { pose.project($0)! }
        #expect(abs(shown[0].x - shown[3].x) < 1e-6 && abs(shown[0].y - shown[1].y) < 1e-6, "an upright rectangle stays one")
        #expect(shown[0].x < shown[1].x && shown[0].y < shown[3].y, "and is the right way up")
    }

    // MARK: the move

    func straight(_ points: [Vec3], tolerance: Double = 1e-6) -> Bool {
        guard let a = points.first, let b = points.last else { return true }
        let line = b - a
        return points.allSatisfy { ($0 - a).cross(line).length < tolerance * max(1, line.length) }
    }

    @Test func theEyeMovesInAStraightLineWhenTheTiltChanges() throws {
        let e = try explainer()
        let s = try space(e)
        let from = try camera(e, "dive")
        let to = try camera(e, "sky")
        let eyes = (0...10).map { Camera.between(from, to, Double($0) / 10).pose(in: s).eye }
        #expect(straight(eyes), "\(eyes)")
        #expect(near(CGPoint(x: eyes[0].x, y: eyes[0].y), CGPoint(x: from.pose(in: s).eye.x, y: from.pose(in: s).eye.y), 1e-6))
        #expect(abs(eyes[10].z - to.pose(in: s).eye.z) < 1e-6 && abs(eyes[10].x - to.pose(in: s).eye.x) < 1e-6)
        // The point looked at does not: the tilt would lift the camera and swing it forward.
        let looks = (0...10).map { Camera.between(from, to, Double($0) / 10).pose(in: s).look }
        #expect(!straight(looks, tolerance: 1e-3), "the point looked at moves round the eye")
        // The tilt itself changes evenly.
        let tilts = (0...10).map { Camera.between(from, to, Double($0) / 10).tilt }
        #expect(zip(tilts, tilts.dropFirst()).allSatisfy { abs(($1 - $0) - 9) < 1e-9 })
        // A move that changes the plane and not the tilt moves the eye in a straight line too.
        let level = Self.json.setting("/shots/dive/tilt", .number(90)).setting("/shots/dive/plane", nil)
        let eLevel = try explainer(level)
        let a = try camera(eLevel, "dive"), b = try camera(eLevel, "sky")
        #expect(a.tilt == b.tilt && a.plane != b.plane)
        #expect(straight((0...10).map { Camera.between(a, b, Double($0) / 10).pose(in: try! space(eLevel)).eye }))
    }

    @Test func theMoveIsTodaysMoveWhenTheTiltAndThePlaneStay() throws {
        let e = try explainer()
        let s = try space(e)
        // On the ground at no tilt it is the flat camera's, as it was.
        let a = try camera(e, "system")
        let b = try camera(e, "dive")
        let mid = Camera.between(a, b, 0.5)
        #expect(mid.isSpatial == false && mid.blend == nil && mid.tilt == 0)
        let cx = (a.view.midX + b.view.midX) / 2, cy = (a.view.midY + b.view.midY) / 2
        #expect(abs(mid.view.midX - cx) < 1e-9 && abs(mid.view.midY - cy) < 1e-9)
        #expect(abs(mid.view.width - (a.view.width * b.view.width).squareRoot()) < 1e-9)
        // At one tilt the point looked at moves in a straight line, and the distance changes geometrically.
        let one = try camera(e, "overview")
        var other = one
        other.view = other.view.offsetBy(dx: 200, dy: 100).insetBy(dx: 60, dy: 30)
        other.focus = other.view
        let (pa, pb) = (one.pose(in: s), other.pose(in: s))
        let looks = (0...8).map { Camera.between(one, other, Double($0) / 8).pose(in: s).look }
        #expect(straight(looks) && abs(looks[8].x - pb.look.x) < 1e-6)
        let mid2 = Camera.between(one, other, 0.5).pose(in: s)
        #expect(abs(mid2.distance - (pa.distance * pb.distance).squareRoot()) < 1e-9)
        #expect(abs(mid2.look.x - (pa.look.x + pb.look.x) / 2) < 1e-9 && abs(mid2.look.y - (pa.look.y + pb.look.y) / 2) < 1e-9)
        // The step's own camera is the shot's at both ends, and between them in space.
        let step = try #require(e.resolved.steps.firstIndex { $0.name == "look" })
        let lead = e.resolved.steps[step].lead
        #expect(lead > 0)
        let start = try #require(e.camera(step, at: e.film.cameraMove.at))
        let end = try #require(e.camera(step, at: lead))
        #expect(abs(start.pose(in: s).eye.x - from(e, "dive", s).eye.x) < 1e-6)
        #expect(abs(end.pose(in: s).eye.z - from(e, "sky", s).eye.z) < 1e-6)
        let halfway = try #require(e.camera(step, at: e.film.cameraMove.at + e.film.cameraMove.duration / 2))
        #expect(halfway.blend != nil && halfway.tilt > 0 && halfway.tilt < 90)
    }

    /// A scene widened round its picture moves the camera's viewport (EXP-17). On a shot that moves the
    /// viewport and nothing else; during a move in space, which is placed by the two shots' viewports, it
    /// moves those too, so the picture is where it is on the shots at either end of the move.
    @Test func movingACamerasViewportMovesThePictureDuringAMoveInSpaceAsOnAShot() throws {
        let e = try explainer()
        let s = try space(e)
        let (dx, dy): (CGFloat, CGFloat) = (272, -40)
        // On a shot, flat or tilted, only the viewport moves.
        for shot in ["system", "overview", "sky"] {
            let c = try camera(e, shot)
            var expected = c
            expected.viewport = c.viewport.offsetBy(dx: dx, dy: dy)
            #expect(c.viewportMoved(dx: dx, dy: dy) == expected, "\(shot)")
        }
        // During a move from a flat shot into a tilted one and between two tilts, the picture moves by as much.
        for (from, to) in [("dive", "sky"), ("sky", "overview")] {
            for p in [0.01, 0.5, 0.99] {
                let c = Camera.between(try camera(e, from), try camera(e, to), p)
                #expect(c.blend != nil)
                let (before, after) = (c.pose(in: s), c.viewportMoved(dx: dx, dy: dy).pose(in: s))
                #expect(abs(after.centre.x - before.centre.x - dx) < 1e-9 && abs(after.centre.y - before.centre.y - dy) < 1e-9,
                        "\(from) to \(to) at \(p): \(before.centre) then \(after.centre)")
                #expect(after.look == before.look && after.distance == before.distance && after.k == before.k)
            }
        }
    }

    func from(_ e: DocumentExplainer, _ shot: String, _ s: PlaneSpace) -> CameraPose { (try? camera(e, shot).pose(in: s)) ?? CameraPose(look: Vec3(0, 0, 0), distance: 1, heading: 0, tilt: 0, k: 1, centre: .zero) }

    // MARK: the painter

    @Test func aDocumentWithoutPlanesIsDrawnAsBeforeAndNeverInSpace() throws {
        for doc in [DocumentFixture.subtraction, DocumentFixture.equalGroups] {
            #expect(doc.planeSpace == nil)
        }
        let e = try DocumentExplainer(document: DocumentFixture.subtraction, problem: DocumentFixture.values(("a", 52), ("b", 17)))
        for k in 0..<e.stepCount { #expect(e.still(after: k).space == nil && !PlaneStage.draws(e.still(after: k))) }
        // A document that requires the capability is drawn in space where it places planes or tilts.
        let planes = try explainer()
        #expect(PlaneStage.draws(planes.still(after: 0)))
        // One that requires it and places none is drawn in space only where a shot tilts.
        let flat = Self.json.setting("/planes", nil).setting("/shots/sky", nil).setting("/steps/look", nil)
            .setting("/sequence", try JSONValue.parse(#"["meet", "dive", "back"]"#))
            .setting("/elements/card/plane", nil).setting("/elements/disc/plane", nil).setting("/elements/seeLabel/plane", nil)
        let f = try explainer(flat)
        #expect(!PlaneStage.draws(f.still(after: 1)) && PlaneStage.draws(f.still(after: 2)))
    }

    @Test func textStaysLevelAtTheSizeThePictureShowsItsPlaneAndStrokesNarrowWithDistance() throws {
        let e = try explainer()
        let s = try space(e)
        let scene = e.still(after: 3)
        #expect(scene.camera?.up == 270 && scene.camera?.tilt == 55)
        // Text is not turned about its anchor to read upright, since it is drawn level where it is shown.
        let label = try #require(scene.element("labelEarth"))
        #expect(label.transform == .identity)
        let plan = PlaneStage(
            pose: try #require(scene.camera).pose(in: s), space: s,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: true), fonts: .system), camera: try #require(scene.camera))
        // The nearer label is drawn larger than the one farther off on the same ground.
        // The camera faces west from the east, so a point farther west is farther off.
        let near = try #require(plan.scale(at: CGPoint(x: 1000, y: 300), on: .ground))
        let far = try #require(plan.scale(at: CGPoint(x: 300, y: 300), on: .ground))
        #expect(near > far * 1.2, "\(near) against \(far)")
        // A stroke of one width, painted on the ground, is narrower where it is farther.
        func width(at x: CGFloat) throws -> CGFloat {
            var p = Path()
            p.move(to: CGPoint(x: x, y: 250))
            p.addLine(to: CGPoint(x: x, y: 350))
            let outline = p.strokedPath(StrokeStyle(lineWidth: 10))
            return try #require(plan.project(outline, .identity, .ground, closing: true)).boundingRect.width
        }
        #expect(try width(at: 300) < width(at: 1000) * 0.8)
    }

    @Test func planesAreDrawnBackToFrontWhateverTheirDocumentOrder() throws {
        let e = try explainer()
        let s = try space(e)
        let scene = e.still(after: 3)
        let camera = try #require(scene.camera)
        let plan = PlaneStage(pose: camera.pose(in: s), space: s,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: true), fonts: .system), camera: camera)
        // The ground is drawn before the panel that stands on it, seen from the front, from above and from level.
        let moving = scene.elements.filter { $0.isVisible && !$0.fixed }
        #expect(plan.order(moving) == [nil, "sky"])
        // A plane lying above the ground is drawn after it when the eye is above both, and before it when below.
        var stacked = s
        stacked.planes["roof"] = PlanePlacement(at: CGPoint(x: 0, y: 0), height: 100)
        stacked.planeOf["ceiling"] = "roof"
        let ceiling = SceneElement("ceiling", .shape(.lines([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)], closed: true), Paint(fill: .text)))
        let above = PlaneStage(pose: camera.pose(in: stacked), space: stacked, drawing: plan.drawing, camera: camera)
        #expect(above.order([ceiling] + moving.filter { stacked.plane(ofElement: $0.id) == nil }.prefix(1)) == [nil, "roof"])
        var below = camera.pose(in: stacked)
        below.look = Vec3(below.look.x, below.look.y, -500)
        let under = PlaneStage(pose: below, space: stacked, drawing: plan.drawing, camera: camera)
        #expect(under.order([ceiling] + moving.filter { stacked.plane(ofElement: $0.id) == nil }.prefix(1)) == ["roof", nil])
    }

    @Test func whatIsOutsideTheShotIsDimmedAsThePictureShowsItOnEveryPlane() throws {
        let e = try explainer()
        let s = try space(e)
        // In the overview the standing panel, outside the shot, is dimmed, and the Earth, in it, is not.
        let scene = e.still(after: 3)
        let camera = try #require(scene.camera)
        #expect(camera.dim > 0)
        let plan = PlaneStage(pose: camera.pose(in: s), space: s,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: true), fonts: .system), camera: camera)
        #expect(plan.dimming(of: try #require(scene.element("earth"))) == 0)
        #expect(plan.dimming(of: try #require(scene.element("disc"))) > 0)
        // Looking at the panel, the Earth, which lies on the ground, is out of shot and dimmed, and the panel is not.
        let sky = e.still(after: 2)
        let skyCamera = try #require(sky.camera)
        let there = PlaneStage(pose: skyCamera.pose(in: s), space: s,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: true), fonts: .system), camera: skyCamera)
        #expect(there.dimming(of: try #require(sky.element("disc"))) == 0)
        #expect(there.dimming(of: try #require(sky.element("earth"))) > 0)
        // During the move the dimming is between the two shots'.
        let step = try #require(e.resolved.steps.firstIndex { $0.name == "look" })
        let moving = try #require(e.scene(step: step, at: e.film.cameraMove.at + e.film.cameraMove.duration / 2).camera)
        let between = PlaneStage(pose: moving.pose(in: s), space: s,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: true), fonts: .system), camera: moving)
        let earth = try #require(sky.element("earth"))
        let before = PlaneStage(pose: try #require(e.still(after: 1).camera).pose(in: s), space: s, drawing: plan.drawing, camera: try #require(e.still(after: 1).camera))
        let (d0, d1, dm) = (before.dimming(of: earth), there.dimming(of: earth), between.dimming(of: earth))
        #expect(dm > min(d0, d1) - 1e-9 && dm < max(d0, d1) + 1e-9, "\(d0) \(dm) \(d1)")
    }

    @MainActor
    @Test func aTiltedSceneIsDrawnThroughThePlanePainter() throws {
        let e = try explainer()
        let scene = e.still(after: 3)
        func pixels(_ scene: Scene) throws -> [UInt8] {
            let renderer = ImageRenderer(content: ExplainerStage(scene: scene).frame(width: 710, height: 400))
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            let data = try #require(image.dataProvider?.data)
            return Array(CFDataGetBytePtr(data)!.withMemoryRebound(to: UInt8.self, capacity: CFDataGetLength(data)) {
                UnsafeBufferPointer(start: $0, count: CFDataGetLength(data))
            })
        }
        let tilted = try pixels(scene)
        var flat = scene
        flat.space = nil
        #expect(tilted != (try pixels(flat)), "the flat painter draws it differently")
        #expect(Set(tilted).count > 8, "something is drawn")
    }

    // MARK: where the camera stands

    /// The sky shot standing at the Earth, `[790, 260]`, which lies east of the panel's foot along the
    /// direction the shot faces (270).
    static func standing(_ json: JSONValue = Self.json, at from: String = "[790, 260]") throws -> JSONValue {
        json.setting("/shots/sky/from", try JSONValue.parse(from))
    }

    /// Whether the box round `region`'s corners on `plane`, as `pose` shows them, fits `viewport` as a
    /// flat shot's region does: inside it, touching it along one axis, and centred.
    func fits(_ region: CGRect, on plane: PlanePlacement, _ pose: CameraPose, _ viewport: CGRect) -> Bool {
        let shown = plane.corners(of: region).compactMap { pose.project($0) }
        guard shown.count == 4 else { return false }
        let xs = shown.map(\.x), ys = shown.map(\.y)
        let (w, h) = (xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        let over = max(w / viewport.width, h / viewport.height)
        let mid = CGPoint(x: (xs.max()! + xs.min()!) / 2, y: (ys.max()! + ys.min()!) / 2)
        return abs(over - 1) < 1e-6 && near(mid, CGPoint(x: viewport.midX, y: viewport.midY), 1e-6)
    }

    @Test func aShotThatSaysWhereItStandsHasItsEyeThereAndFitsWhatItFrames() throws {
        let e = try explainer(try Self.standing())
        let s = try space(e)
        let c = try camera(e, "sky")
        let pose = c.pose(in: s)
        // Level, the eye is above the point the shot names, at the height of the middle of the view.
        #expect(abs(pose.eye.x - 790) < 1e-9 && abs(pose.eye.y - 260) < 1e-9, "\(pose.eye)")
        #expect(abs(pose.eye.z - (815 - Double(c.view.midY))) < 1e-9, "\(pose.eye)")
        #expect(fits(try #require(c.focus), on: s.placement("sky"), pose, c.viewport))
        // The panel moved twice as far away: the camera stays at the Earth, and the view still fits.
        let far = try explainer(try Self.standing(Self.json.setting("/planes/sky/at", try JSONValue.parse("[-200, 260]"))))
        let cf = try camera(far, "sky")
        let pf = cf.pose(in: try space(far))
        #expect(abs(pf.eye.x - 790) < 1e-9 && abs(pf.eye.y - 260) < 1e-9 && abs(pf.eye.z - pose.eye.z) < 1e-9, "\(pf.eye)")
        #expect(fits(try #require(cf.focus), on: try space(far).placement("sky"), pf, cf.viewport))
        // Its values may be expressions of values that do not change.
        let named = try explainer(try Self.standing(Self.json.setting("/let", try JSONValue.parse(#"{ "ex": 790 }"#)), at: #"["ex", "200 + 60"]"#))
        #expect(try camera(named, "sky") == c)
        // And the timeline's report of where the camera stands is that eye.
        let reported = try #require(e.spaceCamera(step: 2, at: e.resolved.steps[2].duration))
        #expect(abs(reported.eye.x - 790) < 1e-6 && abs(reported.eye.y - 260) < 1e-6)
    }

    @Test func aTiltedShotOnTheGroundThatSaysWhereItStandsLooksThroughTheMiddleOfItsView() throws {
        // The overview from a point east of the diagram, at 55: the camera stands above that point, as high
        // as its line of sight needs to pass through the middle of the view.
        let e = try explainer(Self.json.setting("/shots/overview/from", try JSONValue.parse("[1300, 260]")))
        let s = try space(e)
        let c = try camera(e, "overview")
        let pose = c.pose(in: s)
        let middle = Vec3(Double(c.view.midX), Double(c.view.midY), 0)
        let ahead = 1300 - middle.x
        #expect(abs(pose.eye.x - 1300) < 1e-9 && abs(pose.eye.y - 260) < 1e-9)
        #expect(abs(pose.eye.z - ahead / tan(55 * .pi / 180)) < 1e-6, "\(pose.eye)")
        // The line of sight reaches the ground as far ahead as the middle of the view; the lens's shift
        // takes up the middle's distance to the side.
        #expect(abs(pose.look.x - middle.x) < 1e-6 && abs(pose.look.y - 260) < 1e-6 && abs(pose.look.z) < 1e-6, "\(pose.look)")
        #expect(fits(try #require(c.focus), on: .ground, pose, c.viewport))
    }

    @Test func aShotWithoutWhereItStandsIsFramedAsBefore() throws {
        let before = try explainer()
        let after = try explainer(try Self.standing())
        // Only the shot that says where it stands changes.
        for shot in ["system", "dive", "overview"] { #expect(try camera(before, shot) == camera(after, shot)) }
        let c = try camera(before, "sky")
        #expect(c.from == nil)
        let distance = Double(c.view.height) / 2 / tan(try space(before).lens * .pi / 360)
        #expect(abs(c.pose(in: try space(before)).eye.x - (295 + distance)) < 1e-6)
        #expect(try camera(after, "sky") != c, "and two shots that differ only in where they stand frame differently")
    }

    @Test func aShotThatStandsWithoutATiltOrFacingAwayFromWhatItFramesIsRefused() throws {
        // Looking straight down there is no line of sight to stand back along.
        has(reading(try Self.standing().setting("/shots/sky/tilt", nil)), .error, .schema, "/shots/sky/from", "tilt above 0")
        has(reading(try Self.standing().setting("/shots/sky/tilt", .number(0))), .error, .schema, "/shots/sky/from", "tilt above 0")
        let zero = try refusal(try Self.standing().setting("/shots/sky/tilt", .string("90 - 90")))
        #expect(matching(zero, "/shots/sky/from", "looks straight down"), "\(zero)")
        // Standing west of the panel and facing west, the panel is behind the camera: the finding gives the way to face.
        let away = try refusal(try Self.standing(at: "[100, 260]"))
        #expect(matching(away, "/shots/sky/from", "not ahead of it", "an up of 90"), "\(away)")
        has(reading(try Self.standing(at: "[1]")), .error, .schema, "/shots/sky/from", "not a point")
        has(reading(try Self.standing().setting("/requires", nil).setting("/planes", nil).setting("/elements/card/plane", nil)
            .setting("/elements/disc/plane", nil).setting("/elements/seeLabel/plane", nil).setting("/shots/sky/plane", nil)
            .setting("/shots/sky/tilt", nil).setting("/shots/overview/tilt", nil).setting("/shots/sky/from", try JSONValue.parse("[790, 260]"))),
            .error, .capability, "/shots/sky/from", "drawing.planes")
    }

    @Test func theEyeStaysAboveWhereItStandsWhileTheCameraTilts() throws {
        // From looking down into the Earth to looking level from it at the panel: the eye moves straight up or down.
        let e = try explainer(try Self.standing().setting("/shots/dive/up", .number(270)))
        let s = try space(e)
        let eyes = (0...10).map { Camera.between(try! camera(e, "dive"), try! camera(e, "sky"), Double($0) / 10).pose(in: s).eye }
        let start = eyes[0]
        #expect(eyes.allSatisfy { abs($0.x - start.x) < 1e-6 && abs($0.y - start.y) < 1e-6 }, "\(eyes)")
        #expect(abs(start.x - 790) < 1e-6 && abs(start.y - 260) < 1e-6)
    }

    // MARK: a backdrop

    /// The panel's own colour, which the sky shot fills its picture with.
    static func backdrop(_ json: JSONValue = Self.json) throws -> JSONValue {
        json.setting("/colours", try JSONValue.parse(##"{ "night": { "cue": "the sky behind the panel", "light": "#1E2A44", "dark": "#305178" } }"##))
            .setting("/elements/card/fill", .string("night"))
            .setting("/shots/sky/backdrop", .string("night"))
    }

    /// The colour of the pixel at `point` of `scene` drawn at 710 by 400 points, in sRGB from 0 to 1.
    @MainActor func pixel(_ scene: Scene, dark: Bool, at point: (Int, Int), area: CGSize = CGSize(width: 710, height: 400)) throws -> RGB {
        let renderer = ImageRenderer(content: ExplainerStage(scene: scene).frame(width: area.width, height: area.height)
            .background(ExplainerStyle.standard.palette(dark: dark).sheet.color).environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let k = (point.1 * image.width + point.0) * 4
        return RGB(red: Double(bytes[k]) / 255, green: Double(bytes[k + 1]) / 255, blue: Double(bytes[k + 2]) / 255)
    }

    func close(_ a: RGB, _ b: RGB) -> Bool { abs(a.red - b.red) < 0.02 && abs(a.green - b.green) < 0.02 && abs(a.blue - b.blue) < 0.02 }

    @MainActor @Test func aBackdropFillsThePictureBehindThePlanesInBothAppearances() throws {
        let e = try explainer(try Self.backdrop())
        let c = try camera(e, "sky")
        let ink = try #require(c.backdrops.first?.ink)
        #expect(c.backdrops == [CameraBackdrop(ink: ink)])
        let still = e.still(after: 2)
        #expect(still.camera?.backdrops == c.backdrops)
        for dark in [false, true] {
            let palette = ExplainerStyle.standard.palette(dark: dark)
            let sky = ink.rgb(palette)
            #expect(close(sky, dark ? RGB(red: 48 / 255.0, green: 81 / 255.0, blue: 120 / 255.0) : RGB(red: 30 / 255.0, green: 42 / 255.0, blue: 68 / 255.0)))
            // A corner of the picture, beyond the panel, is the sky's colour, and not the sheet's.
            for corner in [(2, 2), (707, 2), (2, 397), (707, 397)] {
                let seen = try pixel(still, dark: dark, at: corner)
                #expect(close(seen, sky), "\(dark ? "dark" : "light") \(corner): \(seen) against \(sky)")
            }
            // Without the backdrop the corner is the sheet.
            var bare = still
            bare.camera?.backdrops = []
            #expect(!close(try pixel(bare, dark: dark, at: (2, 2)), sky))
        }
    }

    @MainActor @Test func aBackdropFillsTheWholeAreaWhateverItsShapeAndFadesOverIt() throws {
        let e = try explainer(try Self.backdrop())
        let still = e.still(after: 2)
        let ink = try #require(still.camera?.backdrops.first?.ink)
        let sheet = ExplainerStyle.standard.palette(dark: false)
        let sky = ink.rgb(sheet)
        // A shape wider and one taller than the scene's: the picture is fitted in the area with bands, and the
        // backdrop fills the bands too, at every corner and in the middle of each edge.
        for area in [CGSize(width: 1000, height: 300), CGSize(width: 300, height: 700), CGSize(width: 710, height: 400)] {
            let w = Int(area.width), h = Int(area.height)
            for point in [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3), (w / 2, 2), (2, h / 2), (w - 3, h / 2), (w / 2, h - 3)] {
                let seen = try pixel(still, dark: false, at: point, area: area)
                #expect(close(seen, sky), "\(area) \(point): \(seen) against \(sky)")
            }
            // A scene without the backdrop keeps the sheet in its bands.
            var bare = still
            bare.camera?.backdrops = []
            #expect(close(try pixel(bare, dark: false, at: (2, 2), area: area), sheet.sheet))
        }
        // Half faded, the bands and the picture are the same colour, so the fade is over the whole area.
        var half = still
        half.camera?.backdrops = [CameraBackdrop(ink: ink, opacity: 0.5)]
        let area = CGSize(width: 1000, height: 300)
        let band = try pixel(half, dark: false, at: (2, 150), area: area)
        let inside = try pixel(half, dark: false, at: (500, 2), area: area)
        #expect(close(band, inside), "\(band) against \(inside)")
        let mixed = RGB(red: (sky.red + sheet.sheet.red) / 2, green: (sky.green + sheet.sheet.green) / 2, blue: (sky.blue + sheet.sheet.blue) / 2)
        #expect(close(band, mixed), "\(band) against \(mixed)")
    }

    @MainActor @Test func whileABackdropFillsTheAreaThePlanesAreDrawnIntoTheBandsAndNotCutAtThePicturesEdge() throws {
        // The panel's card keeps the sheet's colour, and the shot frames only the disc, so the card runs past the picture's
        // edges; in an area wider than the scene the bands beside the picture are the backdrop's, and the card is seen
        // in them, not cut along the picture's edge, as a plane passing the edge during a tilt was.
        let json = try Self.backdrop().setting("/elements/card/fill", .string("sheet"))
            .setting("/parts/face", .string("disc")).setting("/shots/sky/frame", try JSONValue.parse(#"["face"]"#))
        let e = try explainer(json)
        let still = e.still(after: 2)
        let palette = ExplainerStyle.standard.palette(dark: false)
        let sky = try #require(still.camera?.backdrops.first?.ink).rgb(palette)
        let area = CGSize(width: 1000, height: 300)
        let (s, origin) = still.fit(in: area)
        #expect(origin.x > 200, "the area has a band beside the picture: \(origin)")
        // A point of the card in the right-hand band, where the picture shows the card.
        let camera = try #require(still.camera)
        let pose = camera.pose(in: try space(e))
        let placement = try space(e).placement("sky")
        let right = try #require(pose.project(placement.world(CGPoint(x: 950, y: 640))))
        let band = CGPoint(x: origin.x + right.x * s, y: origin.y + right.y * s)
        #expect(right.x > camera.viewport.maxX && band.x < area.width - 2, "the point is in the band: \(right), \(band)")
        let seen = try pixel(still, dark: false, at: (Int(band.x), Int(band.y)), area: area)
        #expect(close(seen, palette.sheet), "the card in the band: \(seen) against the sheet \(palette.sheet), not the sky \(sky)")
        // The bands of an area that has none of the card are the backdrop's.
        #expect(close(try pixel(still, dark: false, at: (2, 2), area: area), sky))
    }

    @Test func thePlanesAreDrawnOutToTheAreasEdgesOnlyWhileABackdropFillsItAndNotOverTheBandAtTheTop() throws {
        let still = try explainer(try Self.backdrop()).still(after: 2)
        let area = CGSize(width: 1000, height: 300)
        let (s, origin) = still.fit(in: area)
        let whole = CGRect(x: -origin.x / s, y: -origin.y / s, width: area.width / s, height: area.height / s)
        #expect(still.picture(in: area) == whole)
        // Without a backdrop the bands are the sheet's, and the picture is the viewport.
        var bare = still
        bare.camera?.backdrops = []
        #expect(bare.picture(in: area) == bare.camera?.viewport)
        // A viewport below a band kept for fixed elements keeps its top edge, and reaches the area's edges on the other sides.
        var banded = still
        banded.camera?.viewport = CGRect(x: 0, y: 120, width: still.size.width, height: still.size.height - 120)
        #expect(banded.picture(in: area) == CGRect(x: whole.minX, y: 120, width: whole.width, height: whole.maxY - 120))
    }

    @Test func aBackdropFadesInWithTheMoveAndOutWithTheNext() throws {
        let e = try explainer(try Self.backdrop())
        let look = try #require(e.resolved.steps.firstIndex { $0.name == "look" })
        let move = e.film.cameraMove
        let halfway = try #require(e.camera(look, at: move.at + move.duration / 2))
        let opacity = try #require(halfway.backdrops.first?.opacity)
        #expect(opacity > 0 && opacity < 1, "\(opacity)")
        #expect(try #require(e.camera(look, at: e.resolved.steps[look].duration)).backdrops.first?.opacity == 1)
        let back = look + 1
        let leaving = try #require(e.camera(back, at: move.at + move.duration / 2))
        #expect(leaving.backdrops.count == 1 && leaving.backdrops[0].opacity < 1)
        #expect(try #require(e.camera(back, at: e.resolved.steps[back].duration)).backdrops.isEmpty)
        // Between two backdrops the second is laid over the first.
        let a = [CameraBackdrop(ink: .text)], b = [CameraBackdrop(ink: .sheet)]
        #expect(CameraBackdrop.between(a, b, 0.25) == [CameraBackdrop(ink: .text), CameraBackdrop(ink: .sheet, opacity: 0.25)])
    }

    @Test func aDocumentWithoutABackdropDrawsAsBeforeAndOneIsReadAsAFill() throws {
        let e = try explainer()
        for shot in ["system", "dive", "sky", "overview"] { #expect(try camera(e, shot).backdrops.isEmpty) }
        // Only a shot with a backdrop differs.
        let with = try explainer(try Self.backdrop())
        for shot in ["system", "dive", "overview"] {
            #expect(try camera(with, shot) == camera(try explainer(try Self.backdrop().setting("/shots/sky/backdrop", nil)), shot))
        }
        // A backdrop names a role, as a fill does, and is part of the capability.
        has(reading(Self.json.setting("/shots/sky/backdrop", .string("nothing"))), .error, .ref, "/shots/sky/backdrop", "no role 'nothing'")
        has(reading(Self.json.setting("/shots/sky/backdrop", .string("night.wide"))), .error, .schema, "/shots/sky/backdrop", "not a role")
        let flat = Self.json.setting("/requires", nil).setting("/planes", nil).setting("/elements/card/plane", nil).setting("/elements/disc/plane", nil)
            .setting("/elements/seeLabel/plane", nil).setting("/shots/sky/plane", nil).setting("/shots/sky/tilt", nil).setting("/shots/overview/tilt", nil)
        #expect(reading(flat).conforms, "\(reading(flat).findings)")
        has(reading(flat.setting("/shots/sky/backdrop", .string("text"))), .error, .capability, "/shots/sky/backdrop", "drawing.planes")
    }

    @Test func aColourDrawnOnlyAsABackdropIsNotHeldToTheSheet() throws {
        // A colour close to both sheets: as a fill it is hard to see, and as a backdrop it takes the sheet's place.
        let pale = Self.json.setting("/colours", try JSONValue.parse(##"{ "haze": { "cue": "the sky", "light": "#FCFCFB", "dark": "#1E2124" } }"##))
        func sheetWarnings(_ json: JSONValue) -> [DocumentFinding] {
            reading(json).findings.filter { $0.path == "/colours/haze" && $0.message.contains("sheet") }
        }
        #expect(!sheetWarnings(pale.setting("/elements/card/fill", .string("haze"))).isEmpty)
        #expect(sheetWarnings(pale.setting("/shots/sky/backdrop", .string("haze"))).isEmpty)
    }
}

extension CGPoint {
    fileprivate func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

// Two flat gears turning on the ground while a tilted camera goes round them (EXP-11, EXP-18, EXP-20): a
// document of the open profile reads with a `motion` warning and plays, and the maths profile refuses it.

struct GearsOnPlanesTests {
    static let source = #"""
        {
          "format": "chalkscript-explainer",
          "version": "1.0",
          "profile": "open",
          "id": "gears",
          "title": "Two gears",
          "sourceLocale": "en-US",
          "requires": ["drawing.planes", "drawing.turn"],
          "params": {},
          "samples": [{}],
          "appearances": ["dark"],
          "areas": [{ "layout": "stage", "ratio": [1.6, 1.9] }],
          "layouts": { "stage": { "size": [1420, 800], "camera": true } },
          "let": { "ax": 560, "ay": 400, "bx": 714, "by": 400 },
          "elements": {
            "gridAcross": {
              "kind": "line", "repeat": 21, "ink": "line", "width": 2, "z": -5,
              "from": [-200, "100 * i - 600"], "to": [1600, "100 * i - 600"]
            },
            "floorDown": {
              "kind": "line", "repeat": 19, "ink": "line", "width": 2, "z": -5,
              "from": ["100 * i - 200", -600], "to": ["100 * i - 200", 1400]
            },
            "bigBody": { "kind": "shape", "ellipse": ["ax - 120", "ay - 120", 240, 240], "fill": "sun", "ink": "line", "width": 3 },
            "bigTeeth": {
              "kind": "shape", "repeat": 16, "rect": ["ax - 11", "ay - 137", 22, 22], "corner": 4, "fill": "sun",
              "pivot": ["ax", "ay"], "turn": "22.5 * i"
            },
            "bigSpoke": {
              "kind": "line", "repeat": 3, "from": ["ax", "ay"], "to": ["ax", "ay - 92"], "ink": "text", "width": 10,
              "pivot": ["ax", "ay"], "turn": "120 * i", "z": 1
            },
            "bigHub": { "kind": "shape", "ellipse": ["ax - 22", "ay - 22", 44, 44], "fill": "text", "z": 2 },
            "big": { "kind": "group", "members": "bigTeeth + bigBody + bigSpoke + bigHub", "start": { "opacity": 0 } },
            "smallBody": { "kind": "shape", "ellipse": ["bx + 42 - 60", "by - 60", 120, 120], "fill": "earth", "ink": "line", "width": 3 },
            "smallTeeth": {
              "kind": "shape", "repeat": 8, "rect": ["bx + 42 - 11", "by - 77", 22, 22], "corner": 4, "fill": "earth",
              "pivot": ["bx + 42", "by"], "turn": "22.5 + 45 * i"
            },
            "smallSpoke": {
              "kind": "line", "repeat": 2, "from": ["bx + 42", "by"], "to": ["bx + 42", "by - 40"], "ink": "text", "width": 8,
              "pivot": ["bx + 42", "by"], "turn": "180 * i", "z": 1
            },
            "smallHub": { "kind": "shape", "ellipse": ["bx + 42 - 14", "by - 14", 28, 28], "fill": "text", "z": 2 },
            "small": { "kind": "group", "members": "smallTeeth + smallBody + smallSpoke + smallHub", "start": { "opacity": 0 } },
            "bigName": { "kind": "text", "at": ["ax", "ay + 185"], "anchor": "middle", "style": "body", "text": "bigName", "start": { "opacity": 0 } },
            "smallName": { "kind": "text", "at": ["bx + 42", "by + 125"], "anchor": "middle", "style": "body", "text": "smallName", "start": { "opacity": 0 } }
          },
          "parts": {
            "gears": "big + small"
          },
          "shots": {
            "flat": { "frame": ["gears"], "margin": 70 },
            "machine": { "frame": ["gears"], "margin": 50, "tilt": 55 },
            "round": { "frame": ["gears"], "margin": 50, "tilt": 55, "up": "300" }
          },
          "opening": "flat",
          "sequence": ["meet", "tip", "together", "flatAgain"],
          "steps": {
            "meet": {
              "say": "meet",
              "actions": {
                "bigIn": { "do": "appear", "dur": 0.6, "target": "big + bigName" },
                "smallIn": { "at": "end(bigIn) + 0.3", "do": "appear", "dur": 0.6, "target": "small + smallName" }
              }
            },
            "tip": {
              "say": "tip",
              "shot": "machine",
              "actions": {
                "bigTurn": { "do": "turn", "target": "big", "to": 90, "dur": 3, "ease": "easeInOut" },
                "smallTurn": { "do": "turn", "target": "small", "to": -180, "dur": 3, "ease": "easeInOut" }
              }
            },
            "together": {
              "say": "together",
              "actions": {
                "bigTurn": { "do": "turn", "target": "big", "to": 450, "dur": 7, "ease": "easeInOut" },
                "smallTurn": { "do": "turn", "target": "small", "to": -900, "dur": 7, "ease": "easeInOut" },
                "swing": { "do": "frame", "shot": "round", "at": 0.5, "dur": 6, "ease": "easeInOut" }
              }
            },
            "flatAgain": {
              "say": "flatAgain",
              "shot": "flat",
              "hold": 1
            }
          },
          "wording": {
            "en-US": {
              "everyday": {
                "meet": "Here are two gears, a big one and a small one.",
                "tip": "Let's look at them from the side. When the big gear turns, it pushes the small gear the other way.",
                "together": "The small gear has half as many teeth, so it turns twice for every turn of the big gear.",
                "flatAgain": "From above, they are the same two gears."
              },
              "shared": {
                "bigName": { "text": "Big gear", "visual": true },
                "smallName": { "text": "Small gear", "visual": true }
              }
            }
          },
          "colours": {
            "earth": { "cue": "the small gear", "dark": "#6390FF", "light": "#247BEA" },
            "sun": { "cue": "the big gear", "dark": "#FCA200", "light": "#CF6900" }
          },
          "planes": {}
        }
        """#

    /// The document, declaring `profile` in place of open, or none.
    static func text(profile: String?) -> String {
        source.replacingOccurrences(of: #""profile": "open","#, with: profile.map { #""profile": "\#($0)","# } ?? "")
    }

    /// What reading the document finds, and what resolving it for its one sample finds or refuses it with.
    static func read(profile: String?) throws -> (reading: [DocumentFinding], resolved: [DocumentFinding], plays: Bool) {
        let reading = ExplainerDocument.read(Data(text(profile: profile).utf8))
        let doc = try #require(reading.document)
        do {
            let e = try DocumentExplainer(document: doc, problem: [:])
            return (Array(reading.findings), e.resolved.findings, true)
        } catch {
            return (Array(reading.findings), error.findings, false)
        }
    }

    @Test func theGearsDeclaredOpenReadWithTheMotionWarningAndNoFindingButTheirColoursAndPlay() throws {
        for profile in ["open", nil] {
            let found = try Self.read(profile: profile)
            #expect(found.plays, "\(profile ?? "none"): \(found.resolved)")
            #expect(found.reading.errors.isEmpty && found.resolved.errors.isEmpty, "\(found.reading) \(found.resolved)")
            let motion = found.resolved.filter { $0.code == .motion }
            let swing = try #require(motion.first)
            #expect(motion.count == 1 && swing.severity == .warning && swing.path == "/steps/together/actions/swing", "\(motion)")
            #expect(swing.message.contains("bigTurn") && swing.message.contains("smallTurn") && swing.message.contains("the maths profile refuses this"), "\(swing.message)")
            let others = (found.reading + found.resolved).filter { $0.code != .motion && $0.code != .colour }
            #expect(others.isEmpty, "\(others)")
        }
    }

    @Test func theGearsDeclaredMathsAreRefusedNamingTheCameraMoveAndTheTurns() throws {
        let found = try Self.read(profile: "maths")
        #expect(!found.plays)
        let refusal = try #require(found.resolved.errors.first)
        #expect(refusal.code == .motion && refusal.path == "/steps/together/actions/bigTurn", "\(refusal)")
        #expect(refusal.message.contains("swing") && refusal.message.contains("bigTurn") && refusal.message.contains("smallTurn"), "\(refusal.message)")
    }
}
