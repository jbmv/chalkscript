import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript
import struct ChalkScript.Scene

// An element's own `opacity`, which may follow a changing value (capability `drawing.follow`, sections
// 9.1 and 9.7 of the format's reference): it multiplies what the verbs give the instance.

@MainActor
struct OpacityTests {
    /// A document with a value `p` that its one step sweeps from 0 to 10 over 4 seconds, `elements`
    /// (members of a JSON object), `actions` added to the step and, with `shot`, the camera on and the
    /// step held on the shot `close`.
    static func sweeping(
        _ elements: String, actions: String = "", requires: String = #""requires": ["drawing.follow"],"#, shot: String? = nil
    ) -> String {
        #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "sun", "title": "Sun", "sourceLocale": "en-US",
          \#(requires)
          "params": {}, "samples": [{}], "vars": { "p": 0 },
          "layouts": { "stage": { "size": [1000, 540]\#(shot == nil ? "" : #", "camera": true"#) } },
          \#(shot.map { #""shots": { "close": { \#($0) } },"# } ?? "")
          "elements": { \#(elements) },
          "sequence": ["go"],
          "steps": { "go": { "say": "go", \#(shot == nil ? "" : #""shot": "close","#)
            "actions": { "sweep": { "do": "set", "value": "p", "to": 10, "dur": 4, "ease": "linear" }\#(actions.isEmpty ? "" : ", " + actions) } } },
          "wording": { "en-US": { "shared": {}, "plain": { "go": "Go." } } }
        }
        """#
    }

    func explainer(_ text: String) throws -> DocumentExplainer {
        let reading = read(text)
        #expect(reading.conforms, "\(reading.findings)")
        return try DocumentExplainer(document: try #require(reading.document), problem: [:])
    }

    func opacity(_ e: DocumentExplainer, _ id: String, at t: Double) -> Double? { e.scene(step: 0, at: t).element(id)?.opacity }

    func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-9 } ?? false }

    static let sun = #""sun": { "kind": "shape", "fill": "muted", "ellipse": [100, 100, 40, 40], "opacity": "p / 10" }"#

    @Test func anElementIsDrawnAtTheOpacityItsValueGivesAtEachMoment() throws {
        let e = try explainer(Self.sweeping(Self.sun))
        #expect(near(opacity(e, "sun", at: 0), 0))
        #expect(e.scene(step: 0, at: 0).element("sun")?.isVisible == false)
        #expect(near(opacity(e, "sun", at: 1), 0.25))
        #expect(near(opacity(e, "sun", at: 2), 0.5))
        #expect(near(e.still(after: 0).element("sun")?.opacity, 1))
        // It follows the value, so a timeline names it among what the change moves.
        #expect(e.valueChanges(step: 0).first?.follows == ["sun"])
    }

    @Test func theVerbsOpacityIsMultipliedByTheElementsOwn() throws {
        // Hidden at the start, it appears in the first half second and is faded to half from 3 s.
        let e = try explainer(Self.sweeping(
            #""sun": { "kind": "shape", "fill": "muted", "ellipse": [100, 100, 40, 40], "opacity": "p / 10", "start": { "opacity": 0 } }"#,
            actions: #""in": { "do": "appear", "target": "sun", "dur": 0.5 }, "half": { "do": "fade", "target": "sun", "to": 0.5, "at": 3, "dur": 0.5 }"#))
        // Half-way through the appear, p is 0.625: the product of the two is under its value's 0.0625.
        let appearing = try #require(opacity(e, "sun", at: 0.25))
        #expect(appearing > 0 && appearing < 0.0625, "\(appearing)")
        #expect(near(opacity(e, "sun", at: 2), 0.5))
        #expect(near(e.still(after: 0).element("sun")?.opacity, 0.5))
        // A group's own opacity multiplies its layer, and a member's only that member.
        let g = try explainer(Self.sweeping(
            Self.sun + #", "rim": { "kind": "shape", "fill": "text", "rect": [0, 0, 10, 10] }, "g": { "kind": "group", "members": "sun + rim", "opacity": 0.5 }"#))
        let s = g.scene(step: 0, at: 2)
        #expect(near(s.element("g")?.opacity, 0.5))
        guard case let .group(children)? = s.element("g")?.kind else { Issue.record("not a group"); return }
        #expect(near(children.first { $0.id == "sun" }?.opacity, 0.5) && near(children.first { $0.id == "rim" }?.opacity, 1))
    }

    @Test func aPiecesCrossOutIsDrawnAtItsOpacityWhichIsNeverBelowAGhost() throws {
        func piece(_ opacity: String) -> String {
            Self.sweeping(
                #""one": { "kind": "one", "rect": [100, 100, 20, 20], "opacity": "\#(opacity)" }"#,
                actions: #""x": { "do": "cross", "target": "one", "dur": 0.4 }"#,
                requires: #""requires": ["drawing.follow", "components.arithmetic"],"#)
        }
        let s = try explainer(piece("0.3 + 0.07 * p")).scene(step: 0, at: 2)
        #expect(near(s.element("one")?.opacity, 0.65) && near(s.element("one.cross")?.opacity, 0.65))
        // A piece is a quantity: hidden by its opacity, it would be removed.
        let low = try #require(read(piece("1 - p / 10")).document)
        do {
            _ = try DocumentExplainer(document: low, problem: [:])
            Issue.record("a piece was drawn below a ghost")
        } catch let e as DocumentRefusal {
            #expect(e.findings.contains { $0.path == "/elements/one/opacity" && $0.message.contains("never drawn below a ghost") }, "\(e.findings)")
        }
    }

    @Test func anOpacityOutsideZeroToOneIsRefusedAndTheKeyNeedsDrawingFollow() throws {
        // Evaluated past 1 for p over 5: refused, at the value the check reached.
        let over = read(Self.sweeping(#""sun": { "kind": "shape", "fill": "muted", "ellipse": [100, 100, 40, 40], "opacity": "p / 5" }"#))
        #expect(over.conforms, "\(over.findings)")
        do {
            _ = try DocumentExplainer(document: try #require(over.document), problem: [:])
            Issue.record("an opacity of 2 was drawn")
        } catch let e as DocumentRefusal {
            #expect(e.findings.contains { $0.code == .eval && $0.path == "/elements/sun/opacity" && $0.message.contains("not a number from 0 to 1") && $0.message.contains("with p at") },
                "\(e.findings)")
        }
        // A fixed number outside the range is a schema error.
        has(read(Self.sweeping(#""sun": { "kind": "shape", "fill": "muted", "ellipse": [100, 100, 40, 40], "opacity": 1.5 }"#)),
            .error, .schema, "/elements/sun/opacity", "not a number from 0 to 1")
        // The key belongs to `drawing.follow`, whether or not it names a changing value.
        has(read(Self.sweeping(Self.sun, requires: "")), .error, .capability, "/elements/sun/opacity", "drawing.follow")
        has(read(Self.sweeping(#""sun": { "kind": "shape", "fill": "muted", "ellipse": [100, 100, 40, 40], "opacity": 0.5 }"#, requires: #""requires": [],"#)),
            .error, .capability, "/elements/sun/opacity", "drawing.follow")
    }

    @Test func aDocumentWithoutTheKeyDrawsAsBefore() throws {
        let plain = #""sun": { "kind": "shape", "fill": "muted", "ellipse": ["100 + 10 * p", 100, 40, 40], "start": { "opacity": 0.4 } }"#
        let without = try explainer(Self.sweeping(plain))
        let withOne = try explainer(Self.sweeping(plain.replacingOccurrences(of: #""start""#, with: #""opacity": 1, "start""#)))
        for t in [0.0, 1.5, 4.0] { #expect(without.scene(step: 0, at: t) == withOne.scene(step: 0, at: t)) }
        #expect(near(opacity(without, "sun", at: 2), 0.4))
        #expect(without.film.painter.instances.allSatisfy { $0.opacity == 1 })
    }

    @Test func anInstanceAtOpacityZeroIsLeftOutOfTheEdgeAndOrderWarnings() throws {
        // A box at the left edge of a shot with no margin is warned while drawn, and not while its opacity is 0.
        let shot = #""region": [0, 0, 400, 216], "margin": 0"#
        func edge(_ opacity: String) throws -> [DocumentFinding] {
            let e = try explainer(Self.sweeping(
                #""box": { "kind": "shape", "fill": "muted", "rect": [0, 80, 40, 40], "opacity": "\#(opacity)" }, "far": { "kind": "shape", "fill": "muted", "rect": [600, 300, 40, 40] }"#,
                shot: shot))
            return e.edgeFindings()
        }
        let shown = try edge("1"), hidden = try edge("0")
        #expect(shown.contains { $0.message.contains("box") }, "\(shown)")
        #expect(hidden.isEmpty, "\(hidden)")
        // The Moon passing the Earth changes order where they overlap; hidden while it does, it is not warned.
        func order(_ opacity: String) throws -> [DocumentFinding] {
            try explainer(Self.sweeping(#"""
                "earth": { "kind": "shape", "fill": "text", "ellipse": [90, 90, 120, 120], "z": 2 },
                "moon": { "kind": "shape", "fill": "muted", "ellipse": [110, 110, 80, 80], "z": "p < 5 ? 1 : 3", "opacity": "\#(opacity)" }
                """#)).resolved.findings.filter { $0.code == .order }
        }
        let swapping = try order("1"), hiddenWhileSwapping = try order("p < 4 or p > 6 ? 1 : 0")
        #expect(swapping.count == 1, "\(swapping)")
        #expect(hiddenWhileSwapping.isEmpty, "\(hiddenWhileSwapping)")
    }
}
