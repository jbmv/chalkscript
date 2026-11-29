import Foundation
import Testing
@testable import ChalkScript

// An act's `order` names selections; where one selects nothing for a sample while the instruction says the same
// as for a sample where it selects something, the instruction very likely names pieces that are not there
// (EXP-18, EXP-19; section 15.11 of the format's reference). The document is the small one of the fixtures with
// a few big and a few small squares to tap, one count of each changed by the sample.

private func j(_ text: String) -> JSONValue { try! JSONValue.parse(text) }

struct AbsentOrderTests {
    /// `big` squares and `small` squares to tap, bigs first, with the samples of one, none and both of the small.
    static let base: JSONValue = DocumentFixture.tiny
        .setting("/params", j(#"{"a": {"type": "int", "min": 0, "max": 3}, "b": {"type": "int", "min": 0, "max": 3}}"#))
        .setting("/samples", j(#"[{"a": 2, "b": 0}, {"a": 2, "b": 2}, {"a": 0, "b": 2}]"#))
        .setting("/elements/big", j(#"{"kind": "shape", "repeat": "a", "rect": ["100 + i * 80", 100, 60, 60], "fill": "muted"}"#))
        .setting("/elements/small", j(#"{"kind": "shape", "repeat": "b", "rect": ["100 + i * 80", 300, 60, 60], "fill": "muted"}"#))
        .setting("/steps/show/act", j(#"{"input": "tap", "targets": "big + small", "order": ["big", "small"], "pad": 20, "say": "do.count"}"#))
        .setting("/wording/en-US/plain/do.count", .string("Touch each one, bigs first."))

    func found(_ json: JSONValue) -> [DocumentFinding] {
        let r = read(json)
        #expect(!r.findings.hasErrors, "\(r.findings)")
        return r.findings.filter { $0.code == .wording }
    }

    @Test func anOrderSelectionThatIsEmptyUnderTheSameInstructionIsWarnedWithTheSample() throws {
        let findings = found(Self.base)
        // Of the two selections, `small` is empty at b = 0 and `big` at a = 0; each is named once, at the first sample.
        let small = try #require(findings.first { $0.path == "/steps/show/act/order/1" })
        #expect(small.severity == .warning)
        #expect(small.values?["b"] == .number(0), "\(small)")
        #expect(small.message.contains("step show"))
        #expect(small.message.contains("small"))
        #expect(small.message.contains("a = 2, b = 0"))
        #expect(small.message.contains("Touch each one, bigs first."))
        #expect(small.message.contains("a case"))
        let big = try #require(findings.first { $0.path == "/steps/show/act/order/0" })
        #expect(big.values?["a"] == .number(0), "\(big)")
        #expect(findings.count == 2)
    }

    @Test func anInstructionWithACaseForEachShapeOfTheProblemIsNotWarned() {
        let cased = Self.base.setting("/wording/en-US/plain/do.count", j(#"""
            {"select": "a > 0 ? (b > 0 ? 'both' : 'big') : (b > 0 ? 'small' : 'none')", "cases": {
              "both": "Touch each one, bigs first.", "big": "Touch each big one.", "small": "Touch each small one.", "none": "Nothing to touch." }}
            """#))
        #expect(found(cased).isEmpty, "\(found(cased))")
    }

    @Test func anOrderSelectionThatIsNeverEmptyOrNeverFullIsNotWarned() {
        // Always something selected: nothing is absent.
        let full = Self.base.setting("/samples", j(#"[{"a": 2, "b": 1}, {"a": 1, "b": 2}]"#))
        #expect(found(full).isEmpty, "\(found(full))")
        // Always empty: there is no sample where the same text names something present.
        let empty = Self.base.setting("/samples", j(#"[{"a": 2, "b": 0}, {"a": 1, "b": 0}]"#))
        #expect(found(empty).isEmpty, "\(found(empty))")
    }

    @Test func anInstructionThatReadsDifferentlyForTheEmptySampleIsNotWarned() {
        // The text carries the count, so the sample where `small` is empty is not given the text of another.
        let counted = Self.base.setting("/wording/en-US/plain/do.count", .string("Touch {a} big and {b} small."))
        #expect(found(counted).isEmpty, "\(found(counted))")
    }

    @Test func theExamplesReadWithNoFindingOfThisKind() {
        for d in [DocumentFixture.subtraction, DocumentFixture.equalGroups] {
            #expect(d.findings.filter { $0.code == .wording && $0.path.contains("/order/") }.isEmpty, "\(d.findings)")
        }
    }

    @Test func theSubtractionCountLineNamesOnlyWhatIsLeft() throws {
        let doc = DocumentFixture.subtraction
        func line(_ a: Double, _ b: Double) throws -> String {
            // A step the viewer does is resolved with the guided record.
            let explainer = try DocumentExplainer(
                document: doc, problem: DocumentFixture.values(("a", a), ("b", b)), wording: "everyday", locale: nil, playback: DocumentPlayback(), area: nil, guided: GuidedRecord())
            let step = try #require(explainer.resolved.steps.first { $0.name == "count" })
            return try #require(step.act).instruction.display
        }
        #expect(try line(10, 1) == "Let's count what's left. Touch each one.")
        #expect(try line(50, 20) == "Let's count what's left. Touch each ten.")
        #expect(try line(83, 12) == "Let's count what's left. Touch each piece, tens first.")
        #expect(try line(99, 99) == "Let's count what's left.")
    }

    @Test func theSubtractionExampleWouldHaveBeenCaughtWithItsOldLine() throws {
        // The line as it was: one text for every problem.
        var json = try JSONValue.parse(String(decoding: DocumentFixture.data("subtraction.explainer"), as: UTF8.self))
        json = json.setting("/wording/en-US/everyday/do.count", .string("Let's count what's left. Touch each piece, tens first."))
        let r = read(json)
        let hit = r.findings.first { $0.code == .wording && $0.path == "/steps/count/act/order/0" }
        #expect(hit?.values?["a"] == .number(10) && hit?.values?["b"] == .number(1), "\(r.findings)")
        #expect(hit?.message.contains("cten") == true)
    }
}
