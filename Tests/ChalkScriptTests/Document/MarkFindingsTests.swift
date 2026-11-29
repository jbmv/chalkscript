import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// What a reader finds in a tap or a stroke act before any mark is made (EXP-18, EXP-19; section 15.11 of
// the format's reference): a target too small to take, targets a tap cannot tell apart, a `need` the
// targets cannot meet, and a miss that selects a target. The document is the small one of the fixtures
// with three squares to tap, changed one key at a time.

private func j(_ text: String) -> JSONValue { try! JSONValue.parse(text) }

struct MarkFindingsTests {
    /// Three squares 60 across, 80 apart, with a tap act of a `pad` of 20 on them.
    static let base: JSONValue = DocumentFixture.tiny
        .setting("/elements/dot", j(#"{"kind": "shape", "repeat": 3, "rect": ["100 + i * 80", 100, 60, 60], "fill": "muted"}"#))
        .setting("/steps/show/act", j(#"{"input": "tap", "targets": "dot", "pad": 20}"#))

    func found(_ json: JSONValue) -> [DocumentFinding] {
        let r = read(json)
        #expect(!r.findings.hasErrors, "\(r.findings)")
        return r.findings
    }

    func has(
        _ findings: [DocumentFinding], _ code: DocumentFinding.Code, _ path: String, _ text: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let hit = findings.filter { $0.code == code && $0.path == path && $0.severity == .warning }
        #expect(hit.contains { $0.message.contains(text) && $0.values != nil }, "\(findings.map(\.description).joined(separator: "\n"))", sourceLocation: sourceLocation)
    }

    @Test func theBaseDocumentHasNoFinding() {
        #expect(found(Self.base).isEmpty, "\(found(Self.base))")
    }

    // MARK: size

    @Test func aTapTargetThatFingersCannotTakeNamesThePadThatIsEnough() {
        // A drawing 1000 units on its longer side is 800 points: 0.8 points a unit. A target 20 across with no pad is 16 points.
        let small = Self.base.setting("/elements/dot/rect", j(#"["100 + i * 80", 100, 20, 20]"#)).setting("/steps/show/act/pad", .number(0))
        has(found(small), .touch, "/steps/show/act/pad", "the target dot[0] and 2 more is 16 points across with its pad")
        has(found(small), .touch, "/steps/show/act/pad", "give the act a pad of 18 or more")
        // The pad the finding names is enough.
        #expect(found(small.setting("/steps/show/act/pad", .number(18))).filter { $0.code == .touch }.isEmpty)
        #expect(found(small.setting("/steps/show/act/pad", .number(17))).filter { $0.code == .touch }.count == 1)
    }

    @Test func aStrokeTargetIsReachedWithAMarginOfFourAndHasNoPad() {
        let thin = Self.base.setting("/steps/show/act", j(#"{"input": "stroke", "targets": "dot"}"#))
            .setting("/elements/dot/rect", j(#"["100 + i * 80", 100, 20, 60]"#))
        // 20 + 8 units at 0.8 is 22.4 points.
        has(found(thin), .touch, "/steps/show/act/targets", "is 22.4 points across for a stroke to reach")
        #expect(found(Self.base.setting("/steps/show/act", j(#"{"input": "stroke", "targets": "dot"}"#))).isEmpty)
    }

    @Test func theShotTheViewerActsInEnlargesWhatItFrames() {
        // The shot frames one dot, so that the picture draws it larger than the layout whole does.
        let small = Self.base.setting("/elements/dot/rect", j(#"["100 + i * 80", 100, 20, 20]"#)).setting("/steps/show/act/pad", .number(0))
        #expect(found(small).contains { $0.code == .touch })
        let framed = small.setting("/layouts", j(#"{"stage": {"size": [400, 300], "camera": true}}"#))
            .setting("/parts", j(#"{"one": "dot[0]"}"#)).setting("/shots", j(#"{"close": {"frame": ["one"], "margin": 10}}"#))
            .setting("/steps/show/shot", .string("close"))
        #expect(found(framed).filter { $0.code == .touch }.isEmpty, "\(found(framed))")
    }

    // MARK: overlap

    @Test func tapTargetsThatOverlapAreAmbiguous() {
        let near = Self.base.setting("/elements/dot/rect", j(#"["100 + i * 50", 100, 60, 60]"#))
        has(found(near), .touch, "/steps/show/act/targets", "the targets dot[0] and dot[1] overlap by 10 by 60 units")
        has(found(near), .touch, "/steps/show/act/targets", "and 1 more pair do")
        // Touching along an edge is not overlapping, and a stroke reads the longest run, so it does not mind.
        #expect(found(Self.base.setting("/elements/dot/rect", j(#"["100 + i * 60", 100, 60, 60]"#))).filter { $0.code == .touch }.isEmpty)
        let stroke = near.setting("/steps/show/act", j(#"{"input": "stroke", "targets": "dot"}"#))
        #expect(found(stroke).filter { $0.message.contains("overlap") }.isEmpty)
    }

    // MARK: need

    @Test func aNeedBeyondTheTargetsIsReportedWithTheProblemsValues() {
        let greedy = Self.base.setting("/steps/show/act/need", .number(5))
        has(found(greedy), .eval, "/steps/show/act/need", "need is 5 and the act has 3 targets, so the step is done at 3")
        // A need the targets meet, or none, is not.
        #expect(found(Self.base.setting("/steps/show/act/need", .number(3))).isEmpty)
        // A need that depends on the problem is held to the targets of each sample.
        let wide = Self.base.setting("/params/a/max", .number(5)).setting("/samples", j(#"[{"a": 1}, {"a": 4}]"#))
            .setting("/elements/dot/repeat", .string("a")).setting("/steps/show/act/need", .string("a + 1"))
        let findings = found(wide)
        #expect(findings.filter { $0.path == "/steps/show/act/need" }.count == 1)
        #expect(findings.first { $0.path == "/steps/show/act/need" }?.values?["a"] != nil)
    }

    @Test func aNeedBeyondAnIntegersRangeIsNotResolvedByTheReader() {
        // The play refuses what it cannot make; the reader must not trap on it.
        let huge = Self.base.setting("/steps/show/act/need", .number(1e300))
        #expect(read(huge).document != nil && !read(huge).findings.contains { $0.path == "/steps/show/act/need" && $0.code == .eval })
    }

    // MARK: misses

    @Test func aMissThatSelectsATargetIsReported() {
        let shared = Self.base.setting("/steps/show/act/misses", j(#"{"dot[1]": "show"}"#))
        has(found(shared), .eval, "/steps/show/act/misses/dot[1]", "the miss 'dot[1]' selects dot[1], which is also a target")
        let elsewhere = Self.base.setting("/elements/dot/repeat", .number(2))
            .setting("/elements/other", j(#"{"kind": "shape", "rect": [100, 300, 60, 60], "fill": "muted"}"#))
            .setting("/steps/show/act/misses", j(#"{"other": "show"}"#))
        #expect(found(elsewhere).isEmpty, "\(found(elsewhere))")
    }

    // MARK: the examples

    @Test func theExamplesHaveNoFindingOfTheseKinds() {
        for d in [DocumentFixture.subtraction, DocumentFixture.equalGroups] {
            for s in d.samples { #expect(d.markFindings(problem: s).isEmpty, "\(d.markFindings(problem: s))") }
        }
    }

    @Test func aDragActIsNotJudgedHereAndAWatchedStepHasNoAct() throws {
        #expect(read(ClockFixture.json).document?.markFindings().isEmpty == true)
        #expect(try #require(read(DocumentFixture.tiny).document).markFindings().isEmpty)
    }
}
