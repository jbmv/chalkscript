import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ChalkScript
import struct ChalkScript.Scene

// A group is drawn as one layer and acts as one thing (EXP-19, section 9.6 of the format's
// reference); `appear` may come from a point (section 13.1); and `pivot` needs no capability (section
// 9.1).

@MainActor
struct GroupTests {
    /// Two overlapping rectangles, the upper drawn after the lower, 300 wide with its middle at (250, 150).
    static let shapes = #"""
        "lower": { "kind": "shape", "fill": "text", "rect": [100, 100, 200, 100] },
        "upper": { "kind": "shape", "fill": "muted", "rect": [200, 100, 200, 100] }
        """#
    static let middle = CGPoint(x: 250, y: 150)

    /// The tiny document with `elements` (members of a JSON object) and `extra` pointers set, and
    /// `actions` added to its step.
    func document(
        _ elements: String = GroupTests.shapes, actions: String = "{}", extra: [String: String] = [:], conforming: Bool = true
    ) throws -> ExplainerDocument {
        var doc = DocumentFixture.tiny
        for (name, element) in try JSONValue.parse("{\(elements)}").object?.entries ?? [] { doc = doc.setting("/elements/\(name)", element) }
        for (name, action) in try JSONValue.parse(actions).object?.entries ?? [] { doc = doc.setting("/steps/show/actions/\(name)", action) }
        for (pointer, json) in extra { doc = doc.setting(pointer, try JSONValue.parse(json)) }
        let d = try #require(ExplainerDocument.read(doc.data).document)
        if conforming { #expect(d.conforms, "\(d.findings)") }
        return d
    }

    func grouped(_ members: String = "lower + upper", rest: String = "", actions: String = "{}", extra: [String: String] = [:]) throws -> DocumentExplainer {
        let g = #""g": { "kind": "group", "members": "\#(members)"\#(rest.isEmpty ? "" : ", " + rest) }"#
        return try explainer(document(Self.shapes + ", " + g, actions: actions, extra: extra))
    }

    func explainer(_ d: ExplainerDocument) throws -> DocumentExplainer { try DocumentExplainer(document: d, problem: DocumentFixture.values(("a", 1))) }

    func resolver(_ d: ExplainerDocument) -> Resolver {
        Resolver(d, problem: DocumentFixture.values(("a", 1)), layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback())
    }

    func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: Double = 1e-9) -> Bool { abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance }

    /// The point a scale transform leaves where it is.
    func fixedPoint(_ t: CGAffineTransform) -> CGPoint { CGPoint(x: t.tx / (1 - t.a), y: t.ty / (1 - t.d)) }

    func action(_ e: DocumentExplainer, _ name: String) throws -> ResolvedAction {
        try #require(e.resolved.steps[0].actions.first { $0.name == name })
    }

    /// The red, green, blue and alpha bytes of the pixel at `(x, y)` of `scene` drawn at one pixel to the unit.
    func pixel(_ scene: Scene, _ x: Int, _ y: Int) throws -> [UInt8] {
        let renderer = ImageRenderer(content: ExplainerStage(scene: scene).frame(width: scene.size.width, height: scene.size.height))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let data = try #require(image.dataProvider?.data) as Data
        let bytes = image.bitsPerPixel / 8
        return (0..<4).map { data[y * image.bytesPerRow + x * bytes + $0] }
    }

    // MARK: drawing

    @Test func aGroupAtHalfOpacityIsOneLayerWhoseOverlapShowsOnlyTheUpperShape() throws {
        let half = #""start": { "opacity": 0.5 }"#
        let both = try grouped(rest: half).still(after: 0)
        // The upper shape alone, in a group at half opacity, and the two as separate shapes at half opacity.
        let alone = try explainer(document(
            #""upper": { "kind": "shape", "fill": "muted", "rect": [200, 100, 200, 100] }, "g": { "kind": "group", "members": "upper", \#(half) }"#)).still(after: 0)
        let apart = try explainer(document(Self.shapes.replacingOccurrences(of: #""kind": "shape","#, with: #""kind": "shape", "start": { "opacity": 0.5 },"#)))
            .still(after: 0)
        let overlap = try pixel(both, 250, 150)
        let upper = try pixel(alone, 250, 150)
        #expect(overlap[3] > 100 && overlap[3] < 150, "alpha \(overlap)")
        for (a, b) in zip(overlap, upper) { #expect(abs(Int(a) - Int(b)) <= 1, "overlap \(overlap), the upper shape alone \(upper)") }
        // Without the layer the lower shape shows through: the two shapes cover more than half.
        #expect(try pixel(apart, 250, 150)[3] > 170)
        // Where only the lower shape is, the group is the lower shape at half strength.
        let lower = try pixel(both, 150, 150)
        #expect(lower[3] == overlap[3], "\(lower) against \(overlap)")
    }

    @Test func aGroupIsOneSceneElementWithItsMembersInsideInTheirOwnOrder() throws {
        let s = try grouped().still(after: 0)
        #expect(s.elements.contains { $0.id == "g" } && !s.elements.contains { $0.id == "lower" || $0.id == "upper" })
        guard case let .group(children)? = s.element("g")?.kind else { Issue.record("not a group"); return }
        #expect(children.map(\.id) == ["lower", "upper"])
        #expect(s.element("g")?.bounds == CGRect(x: 100, y: 100, width: 300, height: 100))
        // A group that has no instance leaves its members to be drawn on their own.
        let none = try explainer(document(Self.shapes + #", "g": { "kind": "group", "members": "lower + upper", "when": "a > 5" }"#)).still(after: 0)
        #expect(none.elements.contains { $0.id == "lower" } && none.elements.contains { $0.id == "upper" })
    }

    @Test func pulseAndGrowKeepAGroupsMembersTogetherAboutItsMiddle() throws {
        let actions = #"""
            { "pop": { "do": "pulse", "target": "g", "at": "end(draw)" },
              "swell": { "do": "appear", "target": "g", "grow": 0.5, "at": "end(pop)" } }
            """#
        let e = try grouped(rest: #""start": { "opacity": 0 }"#, actions: actions)
        let pop = try action(e, "pop")
        let pulsing = e.scene(step: 0, at: pop.start + pop.duration / 2)
        let t = try #require(pulsing.element("g")).transform
        #expect(abs(t.a - 1.15) < 1e-9 && near(fixedPoint(t), Self.middle, 1e-6), "\(t)")
        #expect(pulsing.element("lower")?.transform == CGAffineTransform.identity && pulsing.element("upper")?.transform == CGAffineTransform.identity)
        let swell = try action(e, "swell")
        let growing = e.scene(step: 0, at: swell.start)
        let g = try #require(growing.element("g")).transform
        #expect(abs(g.a - 0.5) < 1e-9 && near(fixedPoint(g), Self.middle, 1e-6), "\(g)")
        #expect(growing.element("lower")?.transform == CGAffineTransform.identity)
        // About a pivot of the group's own, with no capability.
        let pivoted = try grouped(rest: #""pivot": [100, 100]"#, actions: #"{ "pop": { "do": "pulse", "target": "g", "at": "end(draw)" } }"#)
        let p = try action(pivoted, "pop")
        let shown = try #require(pivoted.scene(step: 0, at: p.start + p.duration / 2).element("g")).transform
        #expect(near(fixedPoint(shown), CGPoint(x: 100, y: 100), 1e-6), "\(shown)")
    }

    @Test func moveOfAGroupWithToPutsItsMiddleThere() throws {
        let e = try grouped(actions: #"{ "go": { "do": "move", "target": "g", "to": [500, 300], "at": "end(draw)" } }"#)
        let t = try #require(e.still(after: 0).element("g")).transform
        #expect(near(Self.middle.applying(t), CGPoint(x: 500, y: 300)), "\(t)")
        #expect(near(CGPoint(x: 100, y: 100).applying(t), CGPoint(x: 350, y: 250)))
        // Before it moves, the group is where its members are.
        #expect(try #require(e.scene(step: 0, at: 0).element("g")).transform == CGAffineTransform.identity)
        // The place the move leaves is where bounds and regions find the group afterwards.
        let r = resolver(try document(extra: [:]))
        #expect(try r.bounds(DocumentInstance("lower")) == CGRect(x: 100, y: 100, width: 200, height: 100))
    }

    @Test func aPartAndAShotFrameAGroupByItsMembersBounds() throws {
        let d = try document(Self.shapes + #", "g": { "kind": "group", "members": "lower + upper" }"#,
            extra: ["/parts": #"{ "both": "g", "one": "lower" }"#, "/shots": #"{ "close": { "frame": ["both"], "margin": 10 } }"#])
        let r = resolver(d)
        #expect(try r.bounds(DocumentInstance("g")) == CGRect(x: 100, y: 100, width: 300, height: 100))
        #expect(try r.region(ofPart: "both") == CGRect(x: 100, y: 100, width: 300, height: 100))
        let framing = CameraFraming(r, size: CGSize(width: 1000, height: 540))
        // The drawing's extent includes the group's box, and the shot's region is it grown by the margin.
        #expect(try framing.frame("close").region == CGRect(x: 90, y: 90, width: 320, height: 120))
    }

    @Test func anInstanceInTwoGroupsIsAnErrorThatNamesBoth() throws {
        let d = try document(Self.shapes + #"""
            , "gOne": { "kind": "group", "members": "lower" }, "gTwo": { "kind": "group", "members": "lower + upper" }
            """#)
        do {
            _ = try explainer(d)
            Issue.record("an instance in two groups was drawn")
        } catch let e as DocumentRefusal {
            let named = e.findings.filter { $0.code == .eval && $0.message.contains("gOne") && $0.message.contains("gTwo") && $0.message.contains("lower") }
            #expect(!named.isEmpty, "\(e.findings)")
        }
    }

    @Test func aGroupHoldsWholeInstancesThatAreNotGroupsAndNotFixed() throws {
        func refusal(_ elements: String) throws -> String {
            do { _ = try explainer(document(Self.shapes + ", " + elements)); return "" } catch let e as DocumentRefusal { return e.description } catch { return "\(error)" }
        }
        #expect(try refusal(#""ga": { "kind": "group", "members": "lower" }, "gb": { "kind": "group", "members": "ga" }"#).contains("groups do not nest"))
        #expect(try refusal(#""fixedOne": { "kind": "shape", "fill": "text", "rect": [0, 0, 5, 5], "fixed": true }, "g": { "kind": "group", "members": "fixedOne" }"#)
            .contains("must not be"))
        #expect(try refusal(#""g": { "kind": "group", "members": "first(0, lower)" }"#).contains("no members"))
    }

    // MARK: turning

    @Test func aGroupOfShapesTurnsAboutItsMiddleAndOneWithTextCannotBeTurned() throws {
        let turn = #"{ "do": "turn", "target": "g", "to": 90, "at": "end(draw)" }"#
        let required = ["/requires": #"["drawing.turn"]"#]
        let e = try grouped(actions: "{ \"spin\": \(turn) }", extra: required)
        let t = try #require(e.still(after: 0).element("g")).transform
        #expect(near(Self.middle.applying(t), Self.middle, 1e-9) && abs(t.b - 1) < 1e-9 && abs(t.a) < 1e-9, "\(t)")
        // The box round the members turned about the middle: 300 by 100 becomes 100 by 300.
        let r = resolver(try document(Self.shapes + #", "g": { "kind": "group", "members": "lower + upper", "turn": 90 }"#, extra: required))
        let b = try r.bounds(DocumentInstance("g"))
        #expect(abs(b.width - 100) < 1e-9 && abs(b.height - 300) < 1e-9 && near(CGPoint(x: b.midX, y: b.midY), Self.middle, 1e-9), "\(b)")
        // A text member: the verb and the key both refuse, naming the group and its member.
        for (extra, path) in [
            (["/steps/show/actions/spin": turn], "/steps/show/actions/spin/target"),
            (["/elements/g/turn": "45"], "/elements/g/turn"),
        ] as [([String: String], String)] {
            var more = required
            for (k, v) in extra { more[k] = v }
            let d = try document(Self.shapes + #", "g": { "kind": "group", "members": "lower + label" }"#, extra: more)
            do {
                _ = try explainer(d)
                Issue.record("a group with a text member was turned (\(path))")
            } catch let e as DocumentRefusal {
                #expect(e.findings.contains { $0.code == .eval && $0.path == path && $0.message.contains("cannot be turned") && $0.message.contains("label") }, "\(e.findings)")
            }
        }
    }

    // MARK: an entrance from a point

    @Test func appearFromAPointStartsTheMiddleThereAndCarriesItToItsPlaceAsItGrows() throws {
        let appear = #"{ "do": "appear", "target": "g", "from": [500, 400], "grow": 0.5, "dur": 1, "at": "end(draw)" }"#
        let e = try grouped(rest: #""start": { "opacity": 0 }"#, actions: "{ \"enter\": \(appear) }")
        let a = try action(e, "enter")
        for (p, scale, at) in [(0.0, 0.5, CGPoint(x: 500, y: 400)), (0.5, 0.75, CGPoint(x: 375, y: 275)), (1.0, 1.0, Self.middle)] {
            let s = e.scene(step: 0, at: a.start + p * a.duration)
            let g = try #require(s.element("g"))
            // The middle of the group is carried by the whole transform, which scales about the middle.
            #expect(near(Self.middle.applying(g.transform), at, 1e-6) && abs(g.transform.a - scale) < 1e-9, "p \(p): \(g.transform)")
            #expect(abs(g.opacity - p) < 1e-9)
        }
        // A pivot is the point that starts at `from`, in place of the middle.
        let pivoted = try grouped(rest: #""start": { "opacity": 0 }, "pivot": [100, 100]"#, actions: "{ \"enter\": \(appear) }")
        let g = try #require(pivoted.scene(step: 0, at: try action(pivoted, "enter").start).element("g"))
        #expect(near(CGPoint(x: 100, y: 100).applying(g.transform), CGPoint(x: 500, y: 400), 1e-6), "\(g.transform)")
    }

    @Test func appearFromTheMiddleOfOneInstanceAndOnAnElementThatIsNoGroup() throws {
        let actions = #"{ "enter": { "do": "appear", "target": "lower", "from": "upper", "grow": 0.25, "dur": 1, "at": "end(draw)" } }"#
        let e = try explainer(document(Self.shapes.replacingOccurrences(of: #""fill": "text","#, with: #""fill": "text", "start": { "opacity": 0 },"#), actions: actions))
        let a = try action(e, "enter")
        let start = try #require(e.scene(step: 0, at: a.start).element("lower")).transform
        // The middle of lower, (200, 150), starts at the middle of upper, (300, 150).
        #expect(near(CGPoint(x: 200, y: 150).applying(start), CGPoint(x: 300, y: 150), 1e-6), "\(start)")
        let end = e.still(after: 0).element("lower")?.transform
        #expect(end == .identity || end.map { near(CGPoint(x: 200, y: 150).applying($0), CGPoint(x: 200, y: 150), 1e-9) } == true)
        // From more than one instance is an error that says how many.
        let many = try document(Self.shapes, actions: #"{ "enter": { "do": "appear", "target": "lower", "from": "lower + upper" } }"#)
        do {
            _ = try explainer(many)
            Issue.record("from selected two instances")
        } catch let e as DocumentRefusal {
            #expect(e.findings.contains { $0.path == "/steps/show/actions/enter/from" && $0.message.contains("2 instances, not one") }, "\(e.findings)")
        }
    }

    // MARK: what the reader says

    @Test func fromWithRiseIsRefusedAndFromTakesAPointOrASelection() throws {
        func appear(_ rest: String) throws -> DocumentReading {
            read(DocumentFixture.tiny.setting("/steps/show/actions/enter", try JSONValue.parse(#"{ "do": "appear", "target": "label", \#(rest) }"#)))
        }
        has(try appear(#""from": [0, 0], "rise": 20"#), .error, .schema, "/steps/show/actions/enter", "from or rise")
        #expect(try appear(#""from": [0, 0], "grow": 0.5"#).conforms)
        #expect(try appear(#""from": "rule", "grow": 0.5"#).conforms)
        has(try appear(#""from": [0]"#), .error, .schema, "/steps/show/actions/enter/from", "not a point")
        has(try appear(#""from": "nope""#), .error, .expr, "/steps/show/actions/enter/from")
    }

    @Test func pivotNeedsNoCapabilityAndTurnStillDoes() throws {
        let tiny = DocumentFixture.tiny
        let pivot = try JSONValue.parse("[0, 0]")
        for element in ["rule"] {
            let r = read(tiny.setting("/elements/\(element)/pivot", pivot))
            #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        }
        let g = try JSONValue.parse(#"{ "kind": "group", "members": "label + rule", "pivot": [10, 20] }"#)
        let withPivot = read(tiny.setting("/elements/g", g))
        #expect(withPivot.conforms && withPivot.findings.isEmpty, "\(withPivot.findings)")
        has(read(tiny.setting("/elements/g", g.setting("/turn", .number(30)))), .error, .capability, "/elements/g/turn", "drawing.turn")
        has(read(tiny.setting("/elements/rule/turn", .number(30))), .error, .capability, "/elements/rule/turn", "drawing.turn")
        let text = tiny.setting("/elements/label/pivot", pivot)
        has(read(text), .error, .schema, "/elements/label/pivot", "is for a line, arrow, shape or group")
    }

    @Test func aGroupNeedsMembersWhichDoNotDependOnTheState() throws {
        let tiny = DocumentFixture.tiny
        func build(_ json: String) throws -> DocumentReading { read(tiny.setting("/elements/g", try JSONValue.parse(json))) }
        #expect(try build(#"{ "kind": "group", "members": "label + rule" }"#).conforms)
        has(try build(#"{ "kind": "group" }"#), .error, .schema, "/elements/g", "no 'members'")
        has(try build(#"{ "kind": "group", "members": "whole(rule)" }"#), .error, .schema, "/elements/g/members", "whole()")
        has(try build(#"{ "kind": "group", "members": "nothing" }"#), .error, .expr, "/elements/g/members")
        has(try build(#"{ "kind": "group", "members": "rule", "start": { "progress": 0 } }"#), .warning, .unknown, "/elements/g/start/progress")
        has(try build(#"{ "kind": "group", "members": "rule", "width": 3 }"#), .warning, .unknown, "/elements/g/width")
        #expect(try build(#"{ "kind": "group", "repeat": 2, "members": "rule", "let": { "k": "i" }, "z": "k", "start": { "opacity": 0 } }"#).conforms)
    }

    // MARK: draw order of a group (section 9.6)

    /// The ids of `names`, in the order `scene` draws them.
    func drawn(_ names: [String], in scene: Scene) -> [String] { scene.elements.map(\.id).filter { names.contains($0) } }

    func orderWarnings(_ e: DocumentExplainer) -> [DocumentFinding] { e.resolved.findings.filter { $0.code == .order } }

    /// An element JSON for a filled rectangle at `z`.
    func rect(_ z: Int, _ rect: String) -> String { #"{ "kind": "shape", "fill": "text", "rect": \#(rect), "z": \#(z) }"# }

    @Test func aGroupWithoutZIsDrawnAtTheHighestOfItsMembersAndOneWithZAtItsOwn() throws {
        let elements = #"""
            "low": \#(rect(1, "[0, 0, 40, 40]")), "high": \#(rect(3, "[100, 0, 40, 40]")),
            "mid": \#(rect(2, "[200, 0, 40, 40]")), "over": \#(rect(4, "[300, 0, 40, 40]"))
            """#
        let names = ["low", "high", "mid", "over", "g"]
        func order(_ group: String) throws -> [String] {
            let e = try explainer(document(elements + #", "g": { "kind": "group", "members": "low + high"\#(group) }"#))
            return drawn(names, in: e.still(after: 0))
        }
        // The group takes 3 from `high`: above `mid` (2), below `over` (4).
        #expect(try order("") == ["mid", "g", "over"])
        // A `z` it gives, even 0, is its own; it may name a value.
        #expect(try order(#", "z": 0"#) == ["g", "mid", "over"])
        #expect(try order(#", "z": "a + 4""#) == ["mid", "over", "g"])
        // Its members are drawn inside it, in their own order, whatever it is drawn at.
        let e = try explainer(document(elements + #", "g": { "kind": "group", "members": "high + low" }"#))
        guard case let .group(children)? = e.still(after: 0).element("g")?.kind else { Issue.record("not a group"); return }
        #expect(children.map(\.id) == ["low", "high"])
        // A group with no instance leaves its members at their own `z`.
        let none = try explainer(document(elements + #", "g": { "kind": "group", "members": "low + high", "when": "a > 5" }"#))
        #expect(drawn(names, in: none.still(after: 0)) == ["low", "mid", "high", "over"])
    }

    @Test func theStemTheSunAndTheOrbitAreDrawnInTheOrderOfTheMembersOfTheGroupsTheyOverlap() throws {
        // The sprout: the stem (1) is behind the seed (2) and the soil (3) of the group `ground`, which has no `z`.
        let sprout = try explainer(document(#"""
            "stem": \#(rect(1, "[90, 40, 20, 120]")), "seed": \#(rect(2, "[80, 140, 40, 30]")), "soil": \#(rect(3, "[0, 150, 200, 60]")),
            "ground": { "kind": "group", "members": "soil + seed" }
            """#))
        #expect(drawn(["stem", "ground"], in: sprout.still(after: 0)) == ["stem", "ground"])
        #expect(orderWarnings(sprout).isEmpty, "\(orderWarnings(sprout))")
        // The Sun (1) sets behind the Earth (2) of the group `diagram`, which also holds the orbit (0).
        let sun = try explainer(document(#"""
            "skySun": { "kind": "shape", "fill": "muted", "ellipse": [180, 180, 40, 40], "z": 1 },
            "rays": \#(rect(0, "[0, 0, 20, 20]")), "earthBody": { "kind": "shape", "fill": "text", "ellipse": [100, 100, 100, 100], "z": 2 },
            "orbit": { "kind": "shape", "ink": "line", "ellipse": [50, 50, 200, 200] },
            "diagram": { "kind": "group", "members": "rays + earthBody + orbit" }
            """#))
        #expect(drawn(["skySun", "diagram"], in: sun.still(after: 0)) == ["skySun", "diagram"])
        #expect(orderWarnings(sun).isEmpty, "\(orderWarnings(sun))")
        // The orbit line (0) crosses the Moon, a group of members 1 to 3 with no `z`, and is drawn behind it.
        let moon = try explainer(document(#"""
            "orbit": { "kind": "shape", "ink": "line", "ellipse": [50, 50, 300, 300] },
            "orbDark": { "kind": "shape", "fill": "muted", "ellipse": [30, 190, 40, 40], "z": 1 },
            "orbLit": { "kind": "shape", "fill": "text", "rect": [30, 190, 20, 40], "z": 2 },
            "nearArc": { "kind": "shape", "ink": "text", "ellipse": [30, 190, 40, 40], "z": 3 },
            "moon": { "kind": "group", "members": "orbDark + orbLit + nearArc" }
            """#))
        #expect(drawn(["orbit", "moon"], in: moon.still(after: 0)) == ["orbit", "moon"])
        #expect(orderWarnings(moon).isEmpty, "\(orderWarnings(moon))")
    }

    @Test func anInstanceBetweenTwoMembersZThatOverlapsBothGetsTheOrderWarning() throws {
        // `between` (2) is over `lower1` (1) and under `upper1` (3) where it overlaps them, but the group is one layer at 3.
        let e = try explainer(document(#"""
            "lower1": \#(rect(1, "[0, 0, 100, 100]")), "upper1": \#(rect(3, "[300, 0, 100, 100]")), "between": \#(rect(2, "[50, 20, 300, 60]")),
            "g": { "kind": "group", "members": "lower1 + upper1" }
            """#))
        let found = orderWarnings(e)
        #expect(found.count == 1, "\(found)")
        let f = try #require(found.first)
        #expect(f.severity == .warning && f.path == "/elements/g")
        #expect(f.message.contains("between (z 2) overlaps lower1 (z 1), a member of g"), "\(f.message)")
        #expect(f.message.contains("no z of g keeps both orders"), "\(f.message)")
        // With `lower1` out of the group, the order is the members' and nothing is said.
        let apart = try explainer(document(#"""
            "lower1": \#(rect(1, "[0, 0, 100, 100]")), "upper1": \#(rect(3, "[300, 0, 100, 100]")), "between": \#(rect(2, "[50, 20, 300, 60]")),
            "g": { "kind": "group", "members": "upper1" }
            """#))
        #expect(orderWarnings(apart).isEmpty)
        // Where `between` is clear of `lower1` it overlaps only `upper1`, which the group's layer keeps in order.
        let clear = try explainer(document(#"""
            "lower1": \#(rect(1, "[0, 0, 100, 100]")), "upper1": \#(rect(3, "[300, 0, 100, 100]")), "between": \#(rect(2, "[150, 20, 200, 60]")),
            "g": { "kind": "group", "members": "lower1 + upper1" }
            """#))
        #expect(orderWarnings(clear).isEmpty)
    }

    @Test func aPairThatOverlapsOnlyByBoxesIsNotWarned() throws {
        // A ring (2) drawn round a member `lower1` (1) of a group whose layer is 3: their boxes overlap, the drawn ring does not touch it.
        func ring(_ lower1: String) throws -> DocumentExplainer {
            try explainer(document(#"""
                "lower1": \#(rect(1, lower1)), "upper1": \#(rect(3, "[500, 0, 40, 40]")),
                "ring": { "kind": "shape", "ink": "line", "ellipse": [100, 100, 300, 300], "z": 2 },
                "g": { "kind": "group", "members": "lower1 + upper1" }
                """#))
        }
        let inside = try ring("[240, 240, 20, 20]")
        #expect(orderWarnings(inside).isEmpty, "\(orderWarnings(inside))")
        // Moved onto the ring's line, it is overlapped as drawn, and warned.
        let onTheLine = try ring("[90, 240, 20, 20]")
        #expect(orderWarnings(onTheLine).count == 1, "\(orderWarnings(onTheLine))")
    }

    // MARK: draw order that follows a changing value (section 9.7)

    /// A document with a value `p` that a step sweeps from 0 to 10 over 4 seconds, and `elements` (members of a JSON object).
    static func sweeping(_ elements: String, requires: String = #""requires": ["drawing.follow"],"#) -> String {
        #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "orbit", "title": "Orbit", "sourceLocale": "en-US",
          \#(requires)
          "params": {}, "samples": [{}], "vars": { "p": 0 },
          "layouts": { "stage": { "size": [800, 500] } },
          "elements": { \#(elements) },
          "sequence": ["go"],
          "steps": { "go": { "say": "go", "actions": { "sweep": { "do": "set", "value": "p", "to": 10, "dur": 4, "ease": "linear" } } } },
          "wording": { "en-US": { "shared": {}, "plain": { "go": "Go." } } }
        }
        """#
    }

    func sweepExplainer(_ elements: String) throws -> DocumentExplainer {
        let reading = read(Self.sweeping(elements))
        #expect(reading.conforms, "\(reading.findings)")
        return try DocumentExplainer(document: try #require(reading.document), problem: [:])
    }

    /// The Earth at 2 and a Moon whose `z` is below the Earth's while `p` is under 5 and above it after, centred at `x`.
    func orbit(x: String) -> String {
        #"""
        "earth": { "kind": "shape", "fill": "text", "ellipse": [90, 90, 120, 120], "z": 2 },
        "moon": { "kind": "shape", "fill": "muted", "ellipse": ["\#(x) - 40", 110, 80, 80], "z": "p < 5 ? 1 : 3" }
        """#
    }

    @Test func aZThatNamesAChangingValueReordersWhereItChanges() throws {
        let e = try sweepExplainer(orbit(x: "150"))
        func order(_ t: Double) -> [String] { drawn(["earth", "moon"], in: e.scene(step: 0, at: t)) }
        #expect(order(0) == ["moon", "earth"])
        #expect(drawn(["earth", "moon"], in: e.still(after: 0)) == ["earth", "moon"])
        // It flips once, where p passes 5.
        let times = stride(from: 0.0, through: 4.0, by: 0.05).map { $0 }
        let flip = try #require(times.first { order($0) == ["earth", "moon"] })
        #expect(times.filter { order($0) == ["earth", "moon"] }.count == times.filter { $0 >= flip }.count)
        let p = e.values(step: 0, at: flip)["p"] ?? 0
        let before = e.values(step: 0, at: flip - 0.05)["p"] ?? 0
        #expect(before < 5 && p >= 5, "\(before) \(p)")
        // The order holds for a group that gives no z: its layer is the highest of its members' now.
        let group = try sweepExplainer(#"""
            "x": { "kind": "shape", "fill": "text", "rect": [300, 0, 40, 40], "z": 2 },
            "a": { "kind": "shape", "fill": "muted", "rect": [0, 0, 40, 40], "z": "p < 5 ? 1 : 3" },
            "g": { "kind": "group", "members": "a" }
            """#)
        #expect(drawn(["x", "g"], in: group.scene(step: 0, at: 0)) == ["g", "x"])
        #expect(drawn(["x", "g"], in: group.still(after: 0)) == ["x", "g"])
    }

    @Test func aSwapWhileTwoDiscsOverlapIsWarnedAndOneWhereTheyAreApartIsNot() throws {
        // Centred on the Earth, the Moon is drawn over its middle at the value where the order changes.
        let on = try sweepExplainer(orbit(x: "150"))
        let found = orderWarnings(on)
        #expect(found.count == 1, "\(found)")
        let f = try #require(found.first)
        #expect(f.severity == .warning && f.path == "/elements/moon/z" && f.time != nil)
        #expect(f.message.contains("moon and earth overlap as they change places"), "\(f.message)")
        // Carried across from 100 to 600 as p goes from 0 to 10, the Moon is at 350 where the order changes, well clear of the Earth.
        let apart = try sweepExplainer(orbit(x: "100 + 50 * p"))
        #expect(orderWarnings(apart).isEmpty, "\(orderWarnings(apart))")
    }

    @Test func aZThatNamesAChangingValueNeedsDrawingFollowAndOneThatIsFixedIsDrawnAsBefore() throws {
        let without = read(Self.sweeping(orbit(x: "150"), requires: ""))
        has(without, .error, .capability, "/elements/moon/z", "drawing.follow")
        // A document whose `z` are all fixed has no order to find at each moment, though other keys follow.
        let fixed = try sweepExplainer(#"""
            "earth": { "kind": "shape", "fill": "text", "ellipse": [90, 90, 120, 120], "z": 2 },
            "moon": { "kind": "shape", "fill": "muted", "ellipse": ["100 + 50 * p - 40", 110, 80, 80], "z": 1 }
            """#)
        #expect(!fixed.film.painter.ordered)
        #expect(drawn(["earth", "moon"], in: fixed.scene(step: 0, at: 2)) == ["moon", "earth"])
        #expect(try sweepExplainer(orbit(x: "150")).film.painter.ordered)
    }

    // MARK: dimming by the members (section 10.3)

    /// A document whose one step holds the shot `close` on the region x 250 to 550, y 150 to 250, with
    /// a grid of lines 0 to 400 each way (its middle at (200, 200), outside the shot), and the group
    /// `away` of a box 16 units right of the shot, a box far off and a box in the shot that is hidden.
    static func framed(requires: String = "", shot: String = #""region": [250, 150, 300, 100], "margin": 0"#) -> String {
        #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "framed", "title": "Framed", "sourceLocale": "en-US",
          \#(requires)
          "params": {}, "samples": [{}],
          "layouts": { "stage": { "size": [1000, 540], "camera": true } },
          "elements": {
            "across": { "kind": "line", "repeat": 5, "from": [0, "100 * i"], "to": [400, "100 * i"], "ink": "line" },
            "down": { "kind": "line", "repeat": 5, "from": ["100 * i", 0], "to": ["100 * i", 400], "ink": "line" },
            "grid": { "kind": "group", "members": "across + down" },
            "nearBox": { "kind": "shape", "fill": "muted", "rect": [556, 190, 20, 20] },
            "farBox": { "kind": "shape", "fill": "muted", "rect": [900, 500, 40, 40] },
            "hidden": { "kind": "shape", "fill": "muted", "rect": [390, 190, 20, 20], "start": { "opacity": 0 } },
            "away": { "kind": "group", "members": "nearBox + farBox + hidden" },
            "lone": { "kind": "shape", "fill": "muted", "rect": [900, 0, 40, 40] }
          },
          "shots": { "close": { \#(shot) } },
          "sequence": ["look"],
          "steps": { "look": { "say": "look", "shot": "close", "actions": {} } },
          "wording": { "en-US": { "shared": {}, "plain": { "look": "Look." } } }
        }
        """#
    }

    func framedStill(requires: String = "", shot: String = #""region": [250, 150, 300, 100], "margin": 0"#) throws -> Scene {
        let reading = read(Self.framed(requires: requires, shot: shot))
        #expect(reading.conforms, "\(reading.findings)")
        return try DocumentExplainer(document: try #require(reading.document), problem: [:]).still(after: 0)
    }

    /// A speck at `p`, which the camera dims as it would a group whose middle is there.
    func speck(_ p: CGPoint) -> SceneElement { SceneElement("speck", .target(CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2))) }

    @Test func aGridWhoseMiddleIsOutsideTheShotIsNotDimmedWhereItsLinesLieInIt() throws {
        let still = try framedStill()
        let camera = try #require(still.camera)
        let grid = try #require(still.element("grid"))
        // By its middle, the grid would be dimmed fully: (200, 200) is 50 units left of the shot.
        #expect(abs(camera.dimming(of: speck(CGPoint(x: 200, y: 200))) - camera.dim) < 1e-9 && camera.dim > 0)
        // The lines down at 300 and 400 have their middles in the shot, so the grid is not dimmed.
        #expect(camera.dimming(of: grid) == 0)
        let members = try #require(grid.dimmedByMembers)
        #expect(members.filter { camera.dimming(of: $0) == 0 }.map(\.id) == ["down.3", "down.4"])
    }

    @Test func aGroupWhollyOutsideTheShotIsDimmedByItsNearestVisibleMember() throws {
        let still = try framedStill()
        let camera = try #require(still.camera)
        let away = try #require(still.element("away"))
        // The near box's middle is 16 units right of the shot, two thirds of the feather; the hidden box
        // in the shot does not count.
        let expected = camera.dim * 16 / Double(Camera.feather)
        #expect(abs(camera.dimming(of: away) - expected) < 1e-9, "\(camera.dimming(of: away))")
        #expect(Set(try #require(away.dimmedByMembers).map(\.id)) == ["nearBox", "farBox"])
        // An element that is not a group is dimmed by its middle, as before.
        #expect(camera.dimming(of: try #require(still.element("lone"))) == camera.dim)
    }

    @Test func aGroupMovedAsAWholeIsDimmedByItsMembersWhereTheMoveLeavesThem() throws {
        // A group's transform carries its members: moved 300 down, no line's middle is in the shot; moved
        // 200 right, the lines down at 100, 200 and 300 have theirs there.
        let still = try framedStill()
        var grid = try #require(still.element("grid"))
        let camera = try #require(still.camera)
        grid.transform = CGAffineTransform(translationX: 0, y: 300)
        #expect(camera.dimming(of: grid) == camera.dim)
        grid.transform = CGAffineTransform(translationX: 200, y: 0)
        #expect(camera.dimming(of: grid) == 0)
    }

    @Test func aTiltedShotDimsAGroupByItsMembersAsThePictureShowsThem() throws {
        let still = try framedStill(
            requires: #""requires": ["drawing.planes"],"#, shot: #""region": [250, 150, 300, 100], "margin": 0, "tilt": 40"#)
        let camera = try #require(still.camera)
        let space = try #require(still.space)
        #expect(PlaneStage.draws(still))
        let stage = PlaneStage(pose: camera.pose(in: space), space: space,
            drawing: StageDrawing(palette: ExplainerStyle.standard.palette(dark: false), fonts: .system), camera: camera)
        let grid = try #require(still.element("grid"))
        #expect(stage.dimming(of: speck(CGPoint(x: 200, y: 200))) > 0)
        #expect(stage.dimming(of: grid) == 0)
        let away = try #require(still.element("away"))
        let members = try #require(away.dimmedByMembers)
        let least = try #require(members.map { stage.dimming(of: $0) }.min())
        #expect(stage.dimming(of: away) == least, "\(least) \(stage.dimming(of: away))")
        #expect(stage.dimming(of: speck(CGPoint(x: 920, y: 520))) > 0)
    }
}
