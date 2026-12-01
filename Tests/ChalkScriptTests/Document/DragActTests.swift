import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// The drag input of do it with me (capability input.drag; sections 2.3, 15.2 and 15.6 of the format's
// reference): what a reader finds in a drag act and in the document round it. The document is the
// clock of the studio's fixtures, "O'clock and half past", changed one key at a time.

enum ClockFixture {
    static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("ChalkScriptStudioCoreTests/Fixtures/clock-oclock-half-past.explainer")
    static let data = (try? Data(contentsOf: url)) ?? Data()
    static let json: JSONValue = (try? JSONValue.parse(data)) ?? .null
    static let threeOClock = DocumentFixture.values(("hour", 3), ("minute", 0))
    static let halfPastEight = DocumentFixture.values(("hour", 8), ("minute", 30))
}

private func j(_ text: String) -> JSONValue { try! JSONValue.parse(text) }

/// The opposite of `has`: no finding with this code, and at this path where one is given.
private func hasNot(
    _ r: DocumentReading, _ code: DocumentFinding.Code, _ path: String? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    let hit = r.findings.filter { $0.code == code && (path == nil || $0.path == path) }
    #expect(hit.isEmpty, "\(hit.map(\.description).joined(separator: "\n"))", sourceLocation: sourceLocation)
}

struct DragActTests {
    let clock = ClockFixture.json

    // MARK: the clock reads, and its watched part plays as the same clock without the drag acts

    @Test func theClockReadsWithNoFinding() {
        let r = read(clock)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings.map(\.description).joined(separator: "\n"))")
        #expect(r.document?.requiredInputs == ["input.drag"])
    }

    /// The same document with its two drag acts, the capability they need, and the wording only they say taken out.
    var today: JSONValue {
        var d = clock.setting("/steps/hour/act", nil).setting("/steps/half/act", nil)
            .setting("/requires", j(#"["drawing.turn", "drawing.follow"]"#))
        for key in clock.value(at: "/wording/en-US/everyday")?.object?.keys ?? [] where key.hasPrefix("do.") {
            d = d.setting("/wording/en-US/everyday/" + key, nil)
        }
        return d.setting("/let/shownHour", nil).setting("/let/shownNumber", nil)
    }

    @Test func theWatchedPartPlaysAsTheClockWithoutTheDragsDoes() throws {
        let todayReading = read(today)
        #expect(todayReading.conforms && todayReading.findings.isEmpty, "\(todayReading.findings)")
        let dragged = try #require(read(clock).document)
        let plain = try #require(todayReading.document)
        for problem in [ClockFixture.threeOClock, ClockFixture.halfPastEight] {
            let a = try DocumentExplainer(document: dragged, problem: problem)
            let b = try DocumentExplainer(document: plain, problem: problem)
            #expect(a.stepCount == b.stepCount && a.stepCount == (problem["minute"] == .number(0) ? 7 : 8), "\(a.stepCount)")
            for step in 0..<a.stepCount {
                let (x, y) = (a.resolved.steps[step], b.resolved.steps[step])
                #expect(x.name == y.name && x.duration == y.duration && x.line == y.line, "\(x.name)")
                #expect(a.valueChanges(step: step) == b.valueChanges(step: step))
                #expect(a.still(after: step) == b.still(after: step), "still of \(x.name)")
                for t in [0.0, 0.7, 1.5, x.duration / 2, x.duration - 0.01] {
                    #expect(a.scene(step: step, at: t) == b.scene(step: step, at: t), "\(x.name) at \(t)")
                    #expect(a.values(step: step, at: t) == b.values(step: step, at: t), "\(x.name) values at \(t)")
                }
            }
        }
        // Half past 8: t goes to 480 in the hour step and on to 510 in the half step, which are the values the drags ask for.
        let e = try DocumentExplainer(document: dragged, problem: ClockFixture.halfPastEight)
        let changes = (0..<e.stepCount).flatMap { e.valueChanges(step: $0) }
        #expect(changes.map(\.to) == [480, 510], "\(changes)")
    }

    // MARK: each finding of section 4.1

    @Test func theHandleMustFollowTheValue() {
        has(read(clock.setting("/steps/hour/act/handle", .string("face"))), .error, .ref, "/steps/hour/act/handle", "does not follow t")
        // A hand that is turned by a number does not follow, one turned through a let that names t does.
        has(read(clock.setting("/elements/hourHand/turn", .number(90))), .error, .ref, "/steps/hour/act/handle", "hourHand does not follow t")
        let through = clock.setting("/let/half", .string("t / 2")).setting("/elements/hourHand/turn", .string("half"))
        hasNot(read(through), .ref)
        hasNot(read(clock), .ref)
    }

    @Test func theValueMustBeAVarsValueThatStartsAsANumberAndFollowMustBeRequired() {
        has(read(clock.setting("/steps/hour/act/value", .string("u"))), .error, .ref, "/steps/hour/act/value", "no vars value 'u'")
        has(read(clock.setting("/steps/hour/act/value", .number(1))), .error, .schema, "/steps/hour/act/value")
        has(read(clock.setting("/vars/t", .bool(true))), .error, .ref, "/steps/hour/act/value", "start as a number")
        // With no set of the value and no let that names it, the drag is what uses drawing.follow.
        let pulse = j(#"{"do": "pulse", "target": "nums[hour - 1]"}"#)
        var noFollow = clock.setting("/steps/hour/actions/turn", pulse).setting("/steps/hour/act/right", .string("t == hourT"))
            .setting("/steps/half/actions/turn", pulse).setting("/steps/half/act", nil)
            .setting("/requires", j(#"["drawing.turn", "input.drag"]"#)).setting("/let/shownHour", nil).setting("/let/shownNumber", nil)
        for key in clock.value(at: "/wording/en-US/everyday")?.object?.keys ?? [] where key.hasPrefix("do.") {
            noFollow = noFollow.setting("/wording/en-US/everyday/" + key, .string("Here."))
        }
        noFollow = noFollow.setting("/wording/en-US/everyday/do.halfPlace", .string("Here."))
        has(read(noFollow), .error, .capability, "/steps/hour/act/value", "drawing.follow")
    }

    @Test func aDragActNeedsTheCapabilityInRequires() {
        let r = read(clock.setting("/requires", j(#"["drawing.turn", "drawing.follow"]"#)))
        has(r, .error, .capability, "/steps/half/act/input", "input.drag")
        #expect(!r.conforms)
        // Said once, though two steps use it.
        #expect(r.findings.filter { $0.message.contains("input.drag") }.count == 1)
    }

    @Test func aStepNeedsExactlyOneSetOfTheValueOrARight() {
        // No set, and no right.
        let pulse = j(#"{"do": "pulse", "target": "nums[hour - 1]"}"#)
        has(read(clock.setting("/steps/hour/actions/turn", pulse)), .error, .schema, "/steps/hour/act", "no set of t")
        // No set, with a right: accepted.
        let right = read(clock.setting("/steps/hour/actions/turn", pulse).setting("/steps/hour/act/right", .string("t == hourT")))
        hasNot(right, .schema)
        // Two sets.
        let two = read(clock.setting("/steps/hour/actions/again", j(#"{"do": "set", "value": "t", "to": "hourT", "at": "end(turn)", "dur": 1}"#)))
        has(two, .error, .schema, "/steps/hour/act", "2 sets of t")
    }

    @Test func theSetsToMustBeInTheRangeOnAPlaceOfTheSnap() {
        // 480 is the hour of 8, and 510 half past; neither is inside [0, 400].
        has(read(clock.setting("/steps/hour/act/range", j("[0, 400]"))), .error, .eval, "/steps/hour/actions/turn/to", "outside the drag's range")
        // A snap of 7 has no place at 510.
        let off = read(clock.setting("/steps/half/act/snap", .number(7)))
        has(off, .error, .eval, "/steps/half/actions/turn/to", "multiple of the drag's snap 7")
        hasNot(off, .eval, "/steps/hour/actions/turn/to")
        // A range with no length, and a snap that is not above 0.
        has(read(clock.setting("/steps/hour/act/range", j("[5, 5]"))), .error, .eval, "/steps/hour/act/range", "no length")
        has(read(clock.setting("/steps/hour/act/snap", .number(0))), .error, .eval, "/steps/hour/act/snap", "not more than 0")
        hasNot(read(clock), .eval)
    }

    @Test func aWrapMustNotJump() {
        // A range that ends at 700 leaves the hour hand 350 degrees round, which is not where it began.
        let jump = clock.setting("/steps/hour/act/range", j("[0, 700]"))
        has(read(jump), .error, .eval, "/steps/hour/act/wrap", "going round would jump")
        // Without wrap the range may end anywhere.
        hasNot(read(jump.setting("/steps/hour/act/wrap", .bool(false))), .eval, "/steps/hour/act/wrap")
        // A range of whole turns of the hands is the same drawing at both ends.
        hasNot(read(clock), .eval, "/steps/hour/act/wrap")
    }

    @Test func aStepAlreadyRightAsItBeginsIsWarnedOf() {
        has(read(clock.setting("/steps/hour/act/right", .string("t >= 0"))), .warning, .eval, "/steps/hour/act", "already right")
        // By default, what is right is the set's to, which the value is not as the step begins.
        hasNot(read(clock), .eval, "/steps/hour/act")
        // Twelve o'clock is 0 on the clock, where the hour step begins.
        has(read(clock.setting("/samples", j(#"[{"hour": 12, "minute": 0}]"#))), .warning, .eval, "/steps/hour/act", "already right")
    }

    @Test func aHandleThatFoldsBackIsWarnedOf() {
        // The short hand goes round to half way, and then back.
        let folded = clock.setting("/elements/hourHand/turn", .string("t < 360 ? t / 2 : 360 - t / 2"))
        has(read(folded), .warning, .eval, "/steps/hour/act/range", "doubles back")
        // A hand that turns the same way throughout does not, though the long hand passes the same place twelve times.
        hasNot(read(clock), .eval, "/steps/hour/act/range")
        hasNot(read(clock), .eval, "/steps/half/act/range")
    }

    @Test func aHandleTooNarrowOrTooCloseIsWarnedOf() {
        // The short hand is 22 units wide, and a unit is 0.82 points at the narrowest shape the clock is made for.
        let narrow = read(clock.setting("/steps/hour/act/pad", .number(0)))
        has(narrow, .warning, .touch, "/steps/hour/act/pad", "pad of")
        hasNot(read(clock), .touch)
        // Places of rest half a degree apart.
        let close = read(clock.setting("/steps/hour/act/snap", .number(1)))
        has(close, .warning, .touch, "/steps/hour/act/snap", "from the next place of the snap")
        #expect(narrow.conforms && close.conforms)
    }

    @Test func aMissSelectionThatOverlapsTheHandleIsWarnedOf() {
        // At 12 the two hands lie one over the other when the half step begins.
        let twelve = clock.setting("/samples", j(#"[{"hour": 12, "minute": 30}]"#))
        has(read(twelve), .warning, .touch, "/steps/half/act/misses/hourHand", "overlaps")
        // At 1 they are 30 degrees apart, which is still within each other's pad away from the hub.
        has(read(clock.setting("/samples", j(#"[{"hour": 1, "minute": 30}]"#))), .warning, .touch, "/steps/half/act/misses/hourHand", "overlaps")
        // At 2, 60 degrees apart, they are not.
        hasNot(read(clock.setting("/samples", j(#"[{"hour": 2, "minute": 30}]"#))), .touch)
        hasNot(read(clock), .touch)
    }

    @Test func aMissSelectionThatSelectsTheHandleIsAnError() {
        let r = read(clock.setting("/steps/half/act/misses/minuteHand", .string("do.notTheShortHand")))
        has(r, .error, .eval, "/steps/half/act/misses/minuteHand", "selects minuteHand, the handle")
    }

    @Test func labelAndReadsAreRequiredAndMustTellPlacesApart() {
        has(read(clock.setting("/steps/hour/act/label", nil)), .error, .schema, "/steps/hour/act", "'label'")
        has(read(clock.setting("/steps/hour/act/reads", nil)), .error, .schema, "/steps/hour/act", "'reads'")
        // An entry the wording lacks is listed in what it cannot play, not a finding.
        let lacking = read(clock.setting("/wording/en-US/everyday/do.shortHandReads", nil))
        #expect(lacking.conforms)
        #expect(lacking.document?.coverage.first?.missing[.guided]?.contains("do.shortHandReads") == true)
        // The short hand's places, an hour apart, all read the long hand's number.
        let same = clock.setting("/wording/en-US/everyday/do.shortHandReads", .string("pointing to the {shownNumber}"))
        has(read(same), .warning, .wording, "/steps/hour/act/reads", "cannot tell the two places apart")
        // The long hand reads the same number each hour, and is drawn the same.
        hasNot(read(clock), .wording)
    }

    @Test func aLooserRightWhileALaterStepNamesTheParameterIsWarnedOf() {
        // Any whole hour is right, and the half step then takes t to the hour of the parameter and a half.
        let loose = read(clock.setting("/steps/hour/act/right", .string("mod(t, 60) == 0")))
        has(loose, .warning, .eval, "/steps/hour/act/right", "the parameter hour")
        #expect(loose.findings.filter { $0.path == "/steps/hour/act/right" }.count == 1, "\(loose.findings)")
        // A right that names the parameter fixes it.
        hasNot(read(clock.setting("/steps/hour/act/right", .string("t == hourT"))), .eval, "/steps/hour/act/right")
    }

    @Test func aDragActInAShotSeenInSpaceIsRefused() {
        let tilted = clock.setting("/shots", j(#"{"tilted": {"region": [140, 100, 600, 600], "tilt": 30}}"#)).setting("/steps/hour/shot", .string("tilted"))
        has(read(tilted), .error, .capability, "/steps/hour/act", "step hour has an act")
    }

    // MARK: the keys of a drag

    @Test func aDragActHasNoKeyOfAStrokeOrATap() {
        for (key, value) in [
            ("targets", "\"nums\""), ("need", "1"), ("many", "true"), ("order", "[\"nums\"]"), ("bind", "\"t\""), ("keep", "true"),
            ("ink", "\"pencil\""), ("tally", "\"add\""), ("interrupts", "true"),
        ] {
            let r = read(clock.setting("/steps/hour/act/" + key, j(value)))
            has(r, .error, .schema, "/steps/hour/act/" + key, "has no \(key)")
            #expect(!r.conforms, "\(key)")
        }
    }

    @Test func aDragActNeedsItsOwnKeys() {
        for key in ["handle", "value", "range", "label", "reads"] {
            has(read(clock.setting("/steps/hour/act/" + key, nil)), .error, .schema, "/steps/hour/act", "'\(key)'")
        }
        has(read(clock.setting("/steps/hour/act/range", j("[0]"))), .error, .schema, "/steps/hour/act/range", "[min, max]")
        has(read(clock.setting("/steps/hour/act/wrap", .string("yes"))), .error, .schema, "/steps/hour/act/wrap")
        has(read(clock.setting("/steps/hour/act/colour", .string("red"))), .warning, .unknown, "/steps/hour/act/colour")
        has(read(clock.setting("/steps/hour/act/input", .string("swipe"))), .error, .schema, "/steps/hour/act/input", "not one of stroke, tap, drag")
    }

    @Test func theKeysOfADragBelongToADragAlone() {
        let sub = j(String(decoding: DocumentFixture.data("subtraction.explainer"), as: UTF8.self))
        let stroke = read(sub.setting("/steps/trade/act/handle", .string("hand")).setting("/steps/trade/act/snap", .number(5)))
        has(stroke, .error, .schema, "/steps/trade/act/handle", "input \"drag\"")
        has(stroke, .error, .schema, "/steps/trade/act/snap")
        hasNot(stroke, .unknown)
    }

    @Test func aDragsMissesAreTapNothingShortAndPlaceAndSelections() {
        for kind in ["stroke", "tooMany", "order"] {
            has(read(clock.setting("/steps/hour/act/misses/" + kind, .string("do.holdIt"))), .error, .schema, "/steps/hour/act/misses/" + kind, "has no \(kind) miss")
        }
        // The kinds of a drag are not selections, and any other key is.
        #expect(read(clock.setting("/steps/hour/act/misses/minuteHand", .string("do.holdIt"))).conforms)
        has(read(clock.setting("/steps/hour/act/misses/misspelt", .string("do.holdIt"))), .error, .expr, "/steps/hour/act/misses/misspelt")
    }

    // MARK: a reader that does not know the capability, and a player that does not offer it

    @Test func aReaderWithoutTheCapabilityRefusesTheDocumentNamingIt() {
        let without = ExplainerDocument.capabilities.subtracting(["input.drag"])
        let r = ExplainerDocument.read(ClockFixture.data, capabilities: without)
        has(r, .error, .capability, "/requires/2", "the capability 'input.drag' is not implemented")
        #expect(!r.conforms)
        // The same reader reads the clock without the drags, and the reader that knows the capability reads both.
        #expect(ExplainerDocument.read(today.data, capabilities: without).conforms)
        #expect(ExplainerDocument.read(ClockFixture.data).conforms)
    }

    @Test func aPlayerThatReadsTheCapabilityKnowsWhichInputsItMustOffer() throws {
        #expect(ExplainerDocument.capabilities.contains("input.drag") && ExplainerDocument.inputCapabilities == ["input.drag"])
        #expect(try #require(read(clock).document).requiredInputs == ["input.drag"])
        #expect(try #require(read(today).document).requiredInputs.isEmpty)
        #expect(DocumentFixture.subtraction.requiredInputs.isEmpty && DocumentFixture.equalGroups.requiredInputs.isEmpty)
    }

    // MARK: What if?

    private var whatIf: JSONValue {
        j("""
            {"handle": "minuteHand", "bind": "t", "range": [0, 720], "snap": 5, "label": "do.longHandName", "reads": "do.longHandReads",
             "goals": [{"say": "do.half", "when": "t == 510", "show": "510", "done": "do.half"}], "done": "do.half"}
            """)
    }

    @Test func aWhatIfReadsItsDragFromTheDrawingAsADragActDoes() {
        let r = read(clock.setting("/whatIf", whatIf))
        #expect(r.conforms, "\(r.findings)")
        // The handle must follow the value, as a drag's does.
        has(read(clock.setting("/whatIf", whatIf.setting("/handle", .string("face")))), .error, .ref, "/whatIf/handle", "does not follow t")
        // The handle is named and read for a person who hears it, as a drag act's is.
        has(read(clock.setting("/whatIf", whatIf.setting("/label", nil))), .error, .schema, "/whatIf", "'label'")
    }

    @Test func aWhatIfNeedsTheCapabilityAndHasNoAxisAndPer() {
        let plain = read(today.setting("/whatIf", whatIf))
        has(plain, .error, .capability, "/whatIf", "input.drag")
        let old = read(clock.setting("/whatIf", whatIf.setting("/axis", .string("x")).setting("/per", .number(1))))
        has(old, .error, .schema, "/whatIf/axis")
        has(old, .error, .schema, "/whatIf/per")
    }

    // MARK: what reading did not change

    @Test func theExamplesAndTheOtherClockReadWithNoFinding() throws {
        #expect(DocumentFixture.subtraction.findings.isEmpty && DocumentFixture.equalGroups.findings.isEmpty)
        let other = ClockFixture.url.deletingLastPathComponent().appendingPathComponent("clock-hour-minute.explainer")
        let r = ExplainerDocument.read(contentsOf: other)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        #expect(ExplainerDocument.capabilities.isSuperset(of: ["components.arithmetic", "drawing.turn", "drawing.follow", "drawing.planes"]))
    }
}
