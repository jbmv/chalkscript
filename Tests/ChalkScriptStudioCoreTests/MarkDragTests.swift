import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// The `step.mark` method on a drag (section 6.9 of the helper protocol): drags made in a step of the
/// clock "O'clock and half past", the handle's mapping, and the handle adjusted and activated as VoiceOver does.
@MainActor
struct MarkDragTests {
    static let clock = repository.appendingPathComponent("Tests/ChalkScriptStudioCoreTests/Fixtures/clock-oclock-half-past.explainer")

    func mark(_ model: StudioModel, _ step: String, _ marks: String, fading: Int? = nil, problem: String = #"{"hour":8,"minute":30}"#) throws -> StudioReply {
        let v = fading.map { ",\"fading\":\($0)" } ?? ""
        return model.respond(
            to: Studio.Method.mark,
            params: try params(#"{"doc":"clock-oclock-half-past","step":"\#(step)","problem":\#(problem),"marks":\#(marks)\#(v)}"#),
            client: Implementation(name: "test", version: "1"))
    }

    func clock() throws -> (TemporaryProject, StudioModel) {
        let project = try TemporaryProject(examples: [Self.clock])
        return (project, try openModel(project))
    }

    func text(_ r: StudioReply) -> String { r.result?["text"]?.string ?? r.errorMessage ?? "" }

    /// The lines of an account, with the opening lines before the first mark.
    func marks(_ r: StudioReply) -> [String] { text(r).split(separator: "\n").map(String.init) }

    @Test func aDragToTheRightValueIsTakenFollowedAndLetGoRight() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, "hour", #"[{"drag":{"on":"hourHand","to":480}}]"#).result)
        let lines = marks(.result(r))
        #expect(r["done"]?.bool == true)
        #expect(lines[0] == "step hour of clock-oclock-half-past, on hour = 8, minute = 30, the viewer doing every step with an act")
        #expect(lines[1].hasPrefix("asks for a drag saying \"Turn the short hand round to the 8.\"; the handle is hourHand, which it moves by changing t 0 to 720, a range that wraps round, snapping to 60 (12 places of rest)"), "\(lines[1])")
        #expect(lines[2] == "right is t 480, where the step's set goes; the step opens at t 0")
        #expect(lines[3] == "the handle is named \"the short hand\", and reads \"pointing to the 12\" as the step opens")
        #expect(lines.contains { $0.hasPrefix("misses: place says \"That points to the 12.") && $0.contains("short says \"Keep going, round to the 8.\"") })
        #expect(lines.contains("  took hourHand, the grabbed point at (440, 262); the touch was on its drawn shape"))
        #expect(lines.contains { $0.contains(" moves from (440, 262); t along the way: ") && $0.contains(" (8 of the ") }, "\(lines)")
        #expect(lines.contains("  the grabbed point was never more than 0 units from the finger"))
        #expect(lines.contains("  let go at t 480: right") && lines.last == "  the step is done")
        #expect(lines.contains { $0.hasPrefix("  plays ") } && lines.contains { $0.hasPrefix("  the picture then differs in 3 elements: hourHand, hourRing") })
        #expect(model.activity == "test: mark clock-oclock-half-past hour")
    }

    @Test func aDragAlongAPathOfPointsIsReadAsAFingerWouldReportIt() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        // The tip of the short hand at the 12, round by the 3 and the 6 to the 8: a finger on a face centred at (440, 400).
        let path = [[440, 262], [578, 400], [440, 538], [320.5, 469]]
        let body = "[{\"drag\":\(path)}]"
        let lines = marks(try mark(model, "hour", body))
        #expect(lines.contains("mark 1: drag along a path of 4 points from (440, 262) to (320.5, 469)"), "\(lines)")
        #expect(lines.contains { $0.contains(" moves from (440, 262); t along the way: ") })
        #expect(lines.contains { $0.hasPrefix("  let go at t ") && $0.hasSuffix("snaps to 480: right") || $0.hasPrefix("  let go at t 480: right") }, "\(lines)")
    }

    @Test func aDragThatTakesHoldOfNothingNamesTheNearestHandleAndHowFarOutsideItsPad() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let lines = marks(try mark(model, "hour", #"[{"drag":{"from":[300,300],"to":[320,320]}}]"#))
        let took = try #require(lines.first { $0.hasPrefix("  took nothing") })
        #expect(took.contains("nearest handle hourHand is ") && took.contains(" units from the touch, ") && took.contains(" outside its pad"), "\(took)")
        #expect(lines.contains { $0.hasPrefix("  let go at t 0: missed as 'nothing'; the note says \"Put your finger on the short hand") }, "\(lines)")
        #expect(lines.last == "  the step is not done")
    }

    @Test func theMissesAreNamedByTheirKindAndSayTheirLines() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        // The short hand is not the handle of the half step, and does not move.
        let hour = marks(try mark(model, "half", #"[{"drag":{"from":[320.5,469],"to":[320.5,520]}}]"#))
        #expect(hour.contains("  took an instance of the selection 'hourHand', which does not move"), "\(hour)")
        #expect(hour.contains { $0.contains("missed as 'hourHand'; the note says \"That's the short hand. This time, turn the long one.\"") })
        // A tap on the handle where a drag is asked for.
        let tap = marks(try mark(model, "half", #"[{"drag":[[440,150],[441,151]]}]"#))
        #expect(tap.contains { $0.contains("missed as 'tap'; the note says \"Hold the hand and slide it round.\"") }, "\(tap)")
        // Let go well short of the right value is a hint, and one place of rest from it names where the hand points.
        let short = marks(try mark(model, "hour", #"[{"drag":{"to":300}},{"drag":{"to":420}}]"#))
        #expect(short.contains { $0.hasPrefix("  let go at t 300: short of the right value, a hint 'short' and not a miss; the note says \"Keep going, round to the 8.\"") }, "\(short)")
        #expect(short.contains { $0.contains("missed as 'place'; the note says \"That points to the 7. Turn it to the 8.\"") }, "\(short)")
        #expect(short.last == "  the step is not done")
    }

    @Test func aReleaseBetweenPlacesOfRestSnapsAndAGoingBackTheOtherWayRoundArrives() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let near = marks(try mark(model, "hour", #"[{"drag":{"to":470}}]"#))
        #expect(near.contains("  let go at t 470, which snaps to 480: right"), "\(near)")
        let back = marks(try mark(model, "hour", #"[{"drag":{"to":480,"back":true}}]"#))
        #expect(back.contains { $0.contains("the way of decreasing t") } && back.contains("  let go at t 480: right"), "\(back)")
        #expect(back.contains { $0.contains(" moves from (440, 262); ") && $0.contains("t along the way: ") })
    }

    @Test func aTouchCanBeHeldAndLetGoLaterAndALiftTakesHoldAgainWhereTheHandleIs() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let held = marks(try mark(model, "hour", #"[{"drag":{"to":300,"hold":true}},{"drag":{"to":480}}]"#))
        #expect(held.contains { $0.hasPrefix("  the finger stays down at ") && $0.hasSuffix("the handle at t 300; nothing is checked until it lets go") }, "\(held)")
        #expect(held.contains { $0.hasPrefix("  went on from where the finger was held, at ") }, "\(held)")
        #expect(held.contains("  let go at t 480: right"))
        let lifted = marks(try mark(model, "hour", #"[{"drag":{"to":480,"lift":0.5}}]"#))
        #expect(lifted.contains { $0.hasPrefix("  touch 1: took hourHand") } && lifted.contains { $0.hasPrefix("  touch 2: took hourHand") }, "\(lifted)")
        #expect(lifted.contains { $0.contains("short of the right value") } && lifted.contains("  let go at t 480: right"), "\(lifted)")
        let release = marks(try mark(model, "hour", #"[{"drag":{"to":300,"hold":true}},{"release":true}]"#))
        #expect(release.contains { $0.hasPrefix("  let go at t 300: short") }, "\(release)")
        #expect(try mark(model, "hour", #"[{"release":true}]"#).errorMessage?.contains("No touch is down") == true)
    }

    @Test func aMapGivesTheValueAtEachPlaceOfRestAndWhereTheGrabbedPointIsThen() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let lines = marks(try mark(model, "hour", #"[{"map":true}]"#))
        #expect(lines.contains { $0.hasPrefix("  hourHand follows t from 0 to 720, wrapping, snapping to 60 (12 places of rest); ") && $0.hasSuffix("the step holds t 0, and the right value is 480") }, "\(lines)")
        #expect(lines.contains("  t 0: the grabbed point at (440, 262); reads \"pointing to the 12\""))
        #expect(lines.contains("  t 480: the grabbed point at (320.5, 469); reads \"pointing to the 8\""))
        #expect(lines.filter { $0.hasPrefix("  t ") }.count == 12)
        // Many places are spread, and the right value and where the handle is are among them.
        let long = marks(try mark(model, "half", #"[{"map":true},{"map":{"at":[480,510]}}]"#))
        #expect(long.contains { $0.hasPrefix("  24 of the 144 places are listed") }, "\(long)")
        #expect(long.contains { $0.hasPrefix("  t 510: the grabbed point at ") } && long.contains { $0.hasPrefix("  t 480: the grabbed point at ") })
        let some = marks(try mark(model, "hour", #"[{"map":{"on":"hourHand","at":[60,300]}}]"#))
        let listed = some.filter { $0.hasPrefix("  t ") }
        #expect(listed.count == 2 && listed[0].hasPrefix("  t 60:") && listed[1].hasPrefix("  t 300:"), "\(some)")
    }

    @Test func theHandleIsAdjustedAndActivatedAsVoiceOverWouldAndOnlyActivatingChecksIt() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let r = try mark(model, "hour", #"[{"adjust":3},{"activate":true},{"adjust":5},{"adjust":-1},{"activate":true}]"#)
        let lines = marks(r)
        #expect(lines.contains("mark 1: adjust by 3 places"))
        #expect(lines.contains("  the handle is \"the short hand\" and reads \"pointing to the three\""), "\(lines)")
        #expect(lines.contains("  t is 180") && lines.contains("  nothing is checked until the handle is activated"))
        #expect(lines.contains { $0.hasPrefix("  let go at t 180: short of the right value") || $0.hasPrefix("  let go at t 180: missed as 'place'") }, "\(lines)")
        #expect(lines.contains("  t is 420") && lines.contains("  the handle is \"the short hand\" and reads \"pointing to the seven\""), "\(lines)")
        #expect(r.result?["done"]?.bool == false)
        let right = marks(try mark(model, "hour", #"[{"adjust":8},{"activate":true},{"adjust":1}]"#))
        #expect(right.contains("  let go at t 480: right") && right.contains { $0.hasPrefix("  plays ") }, "\(right)")
        #expect(right.last == "  not read: the step is done already" || right.contains("  not read: the step is done already"))
        #expect(try mark(model, "hour", #"[{"drag":{"to":300,"hold":true}},{"adjust":1}]"#).errorMessage?.contains("A touch is still down") == true)
    }

    @Test func aStepAfterAnEarlierDragIsOpenedWithTheEarlierOneDoneRight() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        // With fading at visit 2 the viewer does the hour, so the half step opens with the short hand at the 8.
        let text = text(try mark(model, "half", #"[{"drag":{"to":510}}]"#, fading: 2))
        #expect(text.hasPrefix("step half of clock-oclock-half-past, on hour = 8, minute = 30, with fading at visit 2 (the viewer first does it at visit 1); steps done right before it: hour"), "\(text)")
        #expect(text.contains("right is t 510, where the step's set goes; the step opens at t 480"))
        #expect(text.contains("  let go at t 510: right"))
    }

    @Test func aTapOrStrokeOnADragStepAndADragOnATapStepAreRefusedWithWhatToMake() throws {
        let (project, model) = try clock()
        defer { withExtendedLifetime(project) {} }
        let tap = try mark(model, "hour", #"[{"tap":[1,2]}]"#)
        #expect(tap.errorCode == Studio.ErrorCode.failed && tap.errorMessage?.contains("asks for a drag") == true, "\(tap.errorMessage ?? "")")
        let outside = try mark(model, "hour", #"[{"drag":{"to":900}}]"#)
        #expect(outside.errorMessage?.contains("900 is outside the range of t, 0 to 720") == true, "\(outside.errorMessage ?? "")")
        let named = try mark(model, "half", #"[{"drag":{"on":"hourHand","to":300}}]"#)
        #expect(named.errorMessage == "hourHand is not a handle of half; its handle is minuteHand.")
        for bad in [#"{"drag":{"to":1,"lift":2}}"#, #"{"drag":{"to":1,"lift":0.5,"hold":true}}"#, #"{"drag":{"from":[1,2],"to":3}}"#, #"{"drag":{"on":"hourHand","from":[1,2],"to":[3,4]}}"#, #"{"drag":{"to":"x"}}"#, #"{"drag":{"nope":1}}"#, #"{"adjust":0}"#] {
            #expect(try mark(model, "hour", "[\(bad)]").errorCode != nil, "\(bad)")
        }
    }
}
