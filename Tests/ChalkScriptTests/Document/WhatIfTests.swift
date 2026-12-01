import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// What if? in a document (EXP-15; sections 15.6, 15.9 and 15.10 of the format's reference): the keys the reader
// takes and what it finds in them, on the comparison tape of the fixtures, changed one key at a time; and the
// reading of a drag that keeps where a handle was taken, which a drag act and What if? share. Nothing here plays the
// part: the player does not yet.

enum TapeFixture {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    static func json(_ name: String) -> JSONValue { (try? JSONValue.parse((try? Data(contentsOf: folder.appendingPathComponent(name))) ?? Data())) ?? .null }
    /// The tape with the keys of section 15.6 as they are now.
    static let tape = json("compare-tape.explainer")
    /// The tape written with a goal's `say` as the line said when it is met, a goal's flip fixed by the parameter, and no `label` or `reads`.
    static let oldKeys = json("compare-tape.old-keys.explainer")
    /// The problem the tape is watched on, and the one do it with me and What if? are played on.
    static let watched = DocumentFixture.values(("a", 34), ("b", 52))
    static let doWithMe = DocumentFixture.values(("a", 50), ("b", 39))
}

private func j(_ text: String) -> JSONValue { try! JSONValue.parse(text) }

/// The findings at or under `path`.
private func under(_ r: DocumentReading, _ path: String) -> [DocumentFinding] {
    r.findings.filter { $0.path == path || $0.path.hasPrefix(path + "/") }
}

struct WhatIfTests {
    let tape = TapeFixture.tape

    /// The two documents are copies of the comparison tape written in the new keys and in the old, kept in `Fixtures/`.
    @Test func theComparisonTapeFixturesArePresent() {
        #expect(TapeFixture.tape.object != nil, "Fixtures/compare-tape.explainer is missing")
        #expect(TapeFixture.oldKeys.object != nil, "Fixtures/compare-tape.old-keys.explainer is missing")
    }

    // MARK: the comparison tape reads (section 2.4 of the design)

    @Test func theComparisonTapeReadsWithNoError() {
        let r = read(tape)
        #expect(r.conforms && !r.findings.hasErrors, "\(r.findings.map(\.description).joined(separator: "\n"))")
        // The one warning is about the do-it-with-me stroke, and What if? has none.
        #expect(under(r, "/whatIf").isEmpty, "\(under(r, "/whatIf"))")
        #expect(r.document?.requiredInputs == ["input.drag"])
    }

    @Test func theTapeWrittenWithTheOldKeysReadsWithTheFindingsOfTheNewOnes() {
        let r = read(TapeFixture.oldKeys)
        // A goal's `say` is now the line that asks, so the old document says nothing wrong; what it lacks is the
        // handle's name and its reading, which every drag has.
        let errors = r.findings.filter { $0.severity == .error }.map(\.description)
        #expect(errors.count == 2, "\(errors)")
        has(r, .error, .schema, "/whatIf", "no 'label'")
        has(r, .error, .schema, "/whatIf", "no 'reads'")
        #expect(!r.conforms)
    }

    @Test func axisAndPerAreNoLongerKeys() {
        let r = read(tape.setting("/whatIf/axis", .string("x")).setting("/whatIf/per", .number(6)))
        has(r, .error, .schema, "/whatIf/axis", "not a key of a What if?")
        has(r, .error, .schema, "/whatIf/per", "read from the drawing")
    }

    // MARK: each finding of section 4.1, in order

    @Test func aKeyThatIsMissingUnknownOrOfTheWrongKindIsAFinding() {
        has(read(tape.setting("/whatIf/handle", nil)), .error, .schema, "/whatIf", "no 'handle'")
        has(read(tape.setting("/whatIf/reads", nil)), .error, .schema, "/whatIf", "no 'reads'")
        has(read(tape.setting("/whatIf/goals/0/when", nil)), .error, .schema, "/whatIf/goals/0", "no 'when'")
        has(read(tape.setting("/whatIf/goals/1/say", nil)), .error, .schema, "/whatIf/goals/1", "no 'say'")
        has(read(tape.setting("/whatIf/goals", j("[]"))), .error, .schema, "/whatIf/goals", "non-empty array")
        has(read(tape.setting("/whatIf/wrap", .string("yes"))), .error, .schema, "/whatIf/wrap")
        has(read(tape.setting("/whatIf/range", j("[1]"))), .error, .schema, "/whatIf/range", "[min, max]")
        has(read(tape.setting("/whatIf/colour", .string("red"))), .warning, .unknown, "/whatIf/colour")
        has(read(tape.setting("/whatIf/goals/0/colour", .string("red"))), .warning, .unknown, "/whatIf/goals/0/colour")
        // Optional: the part's own line, its done, and a goal's done and near.
        let bare = read(tape.setting("/whatIf/goals/0/done", nil).setting("/whatIf/goals/0/near", nil).setting("/whatIf/say", .string("wi.same")))
        #expect(bare.conforms, "\(bare.findings)")
    }

    @Test func theBoundValueIsAVarsValueThatStartsAsANumber() {
        has(read(tape.setting("/whatIf/bind", .string("b"))), .error, .ref, "/whatIf/bind", "no vars value 'b'")
        has(read(tape.setting("/vars/m", .bool(true))), .error, .ref, "/whatIf/bind", "must start as a number")
    }

    @Test func aWhatIfNeedsTheCapabilitiesTheDragNeeds() {
        has(read(tape.setting("/requires", j(#"["drawing.follow"]"#))), .error, .capability, "/whatIf", "input.drag")
        // The capability is reported once, where it is first used.
        let follow = read(tape.setting("/requires", j(#"["input.drag"]"#)))
        #expect(follow.findings.contains { $0.severity == .error && $0.code == .capability && $0.message.contains("'drawing.follow'") }, "\(follow.findings)")
    }

    @Test func theHandleMustFollowTheBoundValue() {
        // The lower bar is drawn from b and the scale, not from m.
        has(read(tape.setting("/whatIf/handle", .string("bottomBar"))), .error, .ref, "/whatIf/handle", "does not follow m")
    }

    @Test func aHandleDrawnFromARoundedValueCannotBeDragged() {
        let stepped = tape.setting("/elements/grip/rect/0", .string("200 + round(m) * u - 10"))
        has(read(stepped), .error, .eval, "/whatIf/handle", "grip is drawn the same at m 50 and at m 50.25")
        #expect(read(tape).findings.filter { $0.message.contains("drawn the same") }.isEmpty)
    }

    @Test func aHandleThatIsNotDrawnWhenThePartOpensIsAFinding() {
        has(read(tape.setting("/whatIf/actions/grip", nil)), .error, .eval, "/whatIf/handle", "not drawn when the part opens")
    }

    @Test func aTextThatShowsTheValueUnroundedCannotBeShownBetweenPlacesOfRest() {
        has(read(tape.setting("/let/mayaN", .string("m"))), .error, .eval, "/elements/story/text", "half way between two places of rest")
    }

    @Test func theOpeningDoesNotSetTheBoundValueAndTakesNoActionAStepCannot() {
        let sets = tape.setting("/whatIf/actions/jump", j(#"{"do": "set", "value": "m", "to": "5"}"#))
        has(read(sets), .error, .schema, "/whatIf/actions/jump", "the value the viewer drags")
        has(read(tape.setting("/whatIf/actions/jump", j(#"{"do": "juggle"}"#))), .error, .schema, "/whatIf/actions/jump/do", "not a verb")
        // The opening may set another value, as the tape's scale shows.
        #expect(read(tape).conforms)
        // A set of a value is still refused in what a step's `why` and `act` play.
        let why = tape.setting("/steps/answer/why", j(#"{"say": "answerLine", "actions": {"s": {"do": "set", "value": "m", "to": "1"}}}"#))
        has(read(why), .error, .schema, "/steps/answer/why/actions/s", "watched part")
    }

    @Test func aGoalsShowIsInTheRangeOnAPlaceOfRestAndMeetsItsWhen() {
        has(read(tape.setting("/whatIf/goals/0/show", .string("120"))), .error, .eval, "/whatIf/goals/0/show", "outside the range [1, 99]")
        has(read(tape.setting("/whatIf/goals/0/show", .string("b + 0.5"))), .error, .eval, "/whatIf/goals/0/show", "not 1 plus a multiple of snap 1")
        has(read(tape.setting("/whatIf/goals/0/show", .string("b + 3"))), .error, .eval, "/whatIf/goals/0/show", "where its when is not met")
        // A show that uses was, as the flip goal's does, is evaluated with it.
        #expect(read(tape).findings.filter { $0.path.hasSuffix("/show") }.isEmpty)
    }

    @Test func aGoalThatIsMetAsItOpensIsAWarning() {
        // After "exactly 10" is met by Show me, the bar is 10 from Leo's, where this goal is already met.
        let early = tape.setting("/whatIf/goals/2/when", .string("abs(m - b) == 10"))
        has(read(early), .warning, .eval, "/whatIf/goals/2/when", "is met as it opens")
        // Written against the parameter, as the first draft was, the flip is already met on a problem whose Leo is
        // the longer: the old tape, given a name and a reading for its grip, is warned of it.
        let old = TapeFixture.oldKeys.setting("/whatIf/label", .string("wi.gripName")).setting("/whatIf/reads", .string("wi.gripReads"))
        has(read(old), .warning, .eval, "/whatIf/goals/2/when", "is met as it opens")
        #expect(under(read(tape), "/whatIf/goals").isEmpty)
    }

    @Test func nearIsAboveZero() {
        has(read(tape.setting("/whatIf/goals/0/near", .number(0))), .error, .eval, "/whatIf/goals/0/near", "not more than 0")
        has(read(tape.setting("/whatIf/goals/0/near", .number(-2))), .error, .eval, "/whatIf/goals/0/near", "not more than 0")
    }

    @Test func aTextThatShowsWhereTheBoundValueStartedIsAWarning() {
        let story = "Maya found {a} shells at the beach. Leo found {b} shells."
        let r = read(tape.setting("/wording/en-US/shared/storyEntry/text", .string(story)))
        has(r, .warning, .eval, "/elements/story/text", "{a}, which comes from a")
        // A line said, naming it, is the same; a `let` that names the bound value does not show the start.
        let line = read(tape.setting("/wording/en-US/everyday/wi.exactlyMet", .string("Maya has {a} shells.")))
        has(line, .warning, .eval, "/whatIf/goals/1/done", "which comes from a")
        #expect(under(read(tape), "/elements").filter { $0.message.contains("comes from") }.isEmpty)
    }

    @Test func theHandlesCapsuleIsAtLeastAFingerWide() {
        let r = read(tape.setting("/whatIf/pad", .number(10)))
        has(r, .warning, .touch, "/whatIf/pad", "give it a pad of")
        // The spacing of the places of rest is not judged: a number shown tells the viewer where the handle is.
        #expect(r.findings.filter { $0.path == "/whatIf/snap" }.isEmpty)
    }

    @Test func theHandleIsNamedAndReadAndReadsDifferWhereItIsDrawnDifferently() {
        has(read(tape.setting("/whatIf/label", nil)), .error, .schema, "/whatIf", "no 'label'")
        // A reading with no number in it is the same at every place of rest, where the grip is drawn differently.
        has(read(tape.setting("/whatIf/reads", .string("wi.gripName"))), .warning, .wording, "/whatIf/reads", "cannot tell the two places apart")
    }

    @Test func aShotOfWhatIfThatIsTiltedIsRefused() {
        let tilted = tape.setting("/requires", j(#"["drawing.follow", "input.drag", "drawing.planes"]"#))
            .setting("/shots", j(#"{"tilted": {"tilt": 30}}"#)).setting("/steps/answer/shot", .string("tilted"))
        has(read(tilted), .error, .capability, "/whatIf", "tilted")
    }

    // MARK: the bound value is a changing value (sections 5.3 and 9.7)

    @Test func theFollowAnalysisCountsWhatIfsBoundValueAndWhatItsOpeningSets() throws {
        let root = try #require(tape.object)
        let changing = FollowAnalysis.changing(in: root)
        #expect(changing.contains("m") && changing.contains("u"), "\(changing)")
        // Without What if? nothing changes m, which is why the text did not follow it.
        #expect(!FollowAnalysis.changing(in: try #require(tape.setting("/whatIf", nil).object)).contains("m"))
    }

    @Test func aTextThatNamesTheBoundValueFollowsIt() throws {
        let doc = try #require(read(tape).document)
        let e = try DocumentExplainer(document: doc, problem: TapeFixture.doWithMe)
        let last = e.stepCount - 1
        let end = e.resolved.steps[last].duration
        #expect(e.film.follow != nil)
        func shown(_ id: String, _ value: Double) -> String? {
            let scene = e.scene(step: last, at: end, setting: ["m": value, "u": 620.0 / 99])
            return scene.elements.compactMap { element -> String? in
                guard element.id == id || element.id.hasPrefix(id + ".") else { return nil }
                if case let .words(t, _) = element.kind { return t }
                if case let .text(t, _, _) = element.kind { return t }
                if case let .label(t, _) = element.kind { return t }
                return nil
            }.first
        }
        #expect(shown("story", 20) == "Maya found 20 shells at the beach. Leo found 39 shells.", "\(shown("story", 20) ?? "none")")
        #expect(shown("story", 60) == "Maya found 60 shells at the beach. Leo found 39 shells.")
        #expect(shown("topValue", 60) == "60")
        #expect(shown("gapValue", 60) == "21")
        // The text did not follow before: the film of the document without the part follows nothing at m.
        let without = try #require(read(tape.setting("/whatIf", nil)).document)
        let plain = try DocumentExplainer(document: without, problem: TapeFixture.doWithMe)
        #expect(plain.film.follow == nil)
    }

    // MARK: the examples and the fixtures read as they did

    @Test func theThreeExamplesAndTheFixturesReadWithTheFindingsTheyHad() {
        for name in ["subtraction.explainer", "equal-groups.explainer", "oclock-and-half-past.explainer"] {
            let r = ExplainerDocument.read(DocumentFixture.data(name))
            #expect(r.conforms && r.findings.isEmpty, "\(name): \(r.findings.map(\.description))")
        }
        for name in ["clock-oclock-half-past.explainer", "clock-hour-minute.explainer"] {
            let url = ClockFixture.url.deletingLastPathComponent().appendingPathComponent(name)
            let r = ExplainerDocument.read(contentsOf: url)
            #expect(r.conforms && r.findings.isEmpty, "\(name): \(r.findings.map(\.description))")
        }
    }
}

// MARK: a handle taken inside its shape does not jump (section 15.9, 1)

/// A bar whose end is a grip 20 units wide, dragged in do it with me: a touch inside the grip is 5 or 10 units from its
/// outline, which the reading kept the finger at, so that nothing jumps when the grip is taken.
struct HandleOffsetTests {
    static let bar = j(#"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "requires": ["drawing.follow", "input.drag"],
          "id": "bar", "title": "A bar", "sourceLocale": "en-US",
          "params": { "a": { "type": "int", "min": 1, "max": 9 } },
          "let": { "shown": "round(m)" },
          "vars": { "m": "a" },
          "samples": [{ "a": 3 }],
          "layouts": { "stage": { "size": [1000, 300] } },
          "elements": {
            "bar": { "kind": "shape", "rect": [100, 100, "m * 80", 40], "fill": "sheet", "ink": "pencil" },
            "grip": { "kind": "shape", "rect": ["100 + m * 80 - 10", 90, 20, 60], "corner": 8, "fill": "sheet", "ink": "result" },
            "count": { "kind": "text", "at": [500, 40], "text": "countEntry" }
          },
          "sequence": ["move"],
          "steps": {
            "move": {
              "say": "moveLine",
              "actions": { "go": { "do": "set", "value": "m", "to": "a + 4", "dur": 1 } },
              "act": { "input": "drag", "handle": "grip", "value": "m", "range": [1, 9], "snap": 1, "label": "gripName", "reads": "gripReads" }
            }
          },
          "wording": { "en-US": {
            "everyday": { "moveLine": "Drag the end of the bar.", "gripName": "the end of the bar", "gripReads": "{shown}" },
            "shared": { "countEntry": { "text": "{shown}", "visual": true } }
          } }
        }
        """#)
    /// The bar with the end of the drag said by `right`, so that no `set` walks the value through the places between.
    static let barRight = bar.setting("/steps/move/actions", j("{}")).setting("/steps/move/act/right", .string("m == 7"))
    static let problem = DocumentFixture.values(("a", 3))
    /// Drawing units per unit of m.
    static let perUnit = 80.0

    @Test func theBarDocumentReads() {
        let r = read(Self.bar)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings.map(\.description).joined(separator: "\n"))")
    }

    // MARK: the findings of What if?'s handle are also a drag act's

    @Test func aDragActsHandleDrawnFromARoundedValueCannotBeDragged() {
        let r = read(Self.barRight)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        let stepped = Self.barRight.setting("/elements/grip/rect/0", .string("100 + round(m) * 80 - 10"))
        has(read(stepped), .error, .eval, "/steps/move/act/handle", "grip is drawn the same at m 3 and at m 3.25")
    }

    @Test func aTextThatShowsADragActsValueUnroundedCannotBeShownBetweenPlacesOfRest() {
        // The count is drawn where m puts it and shows m.
        let unrounded = Self.barRight.setting("/elements/count/at/0", .string("500 + 0 * m"))
            .setting("/wording/en-US/shared/countEntry/text", .string("{m}"))
        has(read(unrounded), .error, .eval, "/elements/count/text", "half way between two places of rest")
        let rounded = Self.barRight.setting("/elements/count/at/0", .string("500 + 0 * m"))
        let r = read(rounded)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
    }

    // MARK: the reading

    @Test func theGrabbedPointIsBroughtToWhereTheFingerHoldsItNotToTheFinger() {
        // The point at x = 5 units a grip moves with: at m, its right edge is at 100 + 80 m + 10.
        func edge(_ m: Double) -> CGPoint { CGPoint(x: 110 + perUnit * m, y: 120) }
        func value(kept: DragRule.Kept?, finger: CGPoint, from m: Double = 3) -> Double {
            DragRule.follow(from: m, to: finger, holding: kept, lo: 1, hi: 9, wrap: false) { CGPoint(x: edge($0).x, y: 120) }
        }
        let touch = CGPoint(x: 345, y: 120)
        let offset = DragRule.Kept(touch: touch, grabbed: edge(3), pivot: nil)
        // The finger has not moved: the value stays.
        #expect(abs(value(kept: offset, finger: touch) - 3) < 1e-3)
        // Without the offset, the first move brings the edge to the finger, which is 5 units behind where it was.
        #expect(abs(value(kept: nil, finger: touch) - (touch.x - 110) / perUnit) < 1e-3)
        // The finger moves 6: the grabbed point moves 6.
        #expect(abs(value(kept: offset, finger: CGPoint(x: touch.x + 6, y: 120)) - (3 + 6 / perUnit)) < 1e-3)
    }

    var perUnit: Double { Self.perUnit }

    func open() throws -> GuidedTrial {
        let doc = try #require(read(Self.bar).document)
        return try GuidedTrial.open(document: doc, problem: Self.problem, step: "move", learnerSteps: .every)
    }

    @Test func aTouchInsideTheGripDoesNotJumpTheValueAtTheFirstMove() throws {
        var t = try open()
        // The grip, at m = 3, fills x from 330 to 350; a touch at 340 is 10 from its right edge, which is the grabbed point.
        let down = CGPoint(x: 340, y: 120)
        let attempt = try t.drag(GuidedTrial.DragAim(.path([down, CGPoint(x: 346, y: 120), CGPoint(x: 352, y: 120)]), hold: true))
        let touch = try #require(attempt.touches.first)
        guard case let .handle(_, grabbed, away) = touch.took else { Issue.record("\(touch.took)"); return }
        #expect(away == 0 && grabbed.x == 350, "the touch is inside the grip, whose edge is at \(grabbed)")
        let moved = touch.along.map(\.value)
        #expect(moved.count == 2)
        // Each move of 6 units moves the end of the bar 6 units, which is 0.075 of m.
        #expect(abs(moved[0] - (3 + 6 / perUnit)) < 1e-3, "after the first move m is \(moved[0])")
        #expect(abs(moved[1] - (3 + 12 / perUnit)) < 1e-3, "after the second move m is \(moved[1])")
        #expect((touch.largestGap ?? 0) < 1e-3, "the grabbed point stays where the finger holds it: \(touch.largestGap ?? -1)")
    }

    @Test func aTouchBesideTheGripWithinItsPadDoesNotJumpEither() throws {
        var t = try open()
        // 20 units right of the grip's edge, within the pad of 24.
        let down = CGPoint(x: 370, y: 120)
        let attempt = try t.drag(GuidedTrial.DragAim(.path([down, CGPoint(x: 376, y: 120)]), hold: true))
        let touch = try #require(attempt.touches.first)
        guard case let .handle(_, _, away) = touch.took else { Issue.record("\(touch.took)"); return }
        #expect(away == 20)
        #expect(abs((touch.along.first?.value ?? 0) - (3 + 6 / perUnit)) < 1e-3, "\(touch.along)")
    }

    @Test func aDragToAValueMovesTheFingerWhereTheOffsetPutsIt() throws {
        var t = try open()
        let down = CGPoint(x: 340, y: 120)
        _ = try t.drag(GuidedTrial.DragAim(.path([down, CGPoint(x: 346, y: 120)]), hold: true))
        // The finger goes on to where the grabbed point is at 7, and the grip is there, not 10 units short of it.
        let attempt = try t.drag(GuidedTrial.DragAim(.between(.point(CGPoint(x: 346, y: 120)), .value(7)), hold: true))
        let touch = try #require(attempt.touches.first)
        #expect(abs((touch.value ?? 0) - 7) < 0.02, "\(touch.value ?? -1)")
        #expect((touch.largestGap ?? 0) < 0.5, "\(touch.largestGap ?? -1)")
    }
}
