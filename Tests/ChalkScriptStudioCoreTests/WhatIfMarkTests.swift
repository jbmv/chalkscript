import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// The `step.mark` and `step.show` methods on What if? (`part: "whatIf"`; sections 6.6 and 6.9 of the helper protocol), on the comparison
/// tape written as a document. Do it with me and What if? are played on Maya's 50 shells and Leo's 39; the grip is on the end of Maya's
/// bar, and the goals ask for the bars the same, the dashed part exactly 10, and the question turned the other way.
@MainActor
struct WhatIfMarkTests {
    static let tape = repository.appendingPathComponent("Tests/ChalkScriptStudioCoreTests/Fixtures/compare-tape.explainer")
    static let clock = repository.appendingPathComponent("Tests/ChalkScriptStudioCoreTests/Fixtures/clock-oclock-half-past.explainer")

    func mark(_ model: StudioModel, _ marks: String, goal: Int = 0, early: Bool = false, doc: String = "compare-tape", extra: String = "") throws -> StudioReply {
        model.respond(
            to: Studio.Method.mark,
            params: try params(#"{"doc":"\#(doc)","part":"whatIf","goal":\#(goal),"problem":{"a":50,"b":39},"marks":\#(marks),"early":\#(early)\#(extra)}"#),
            client: Implementation(name: "test", version: "1"))
    }

    func show(_ model: StudioModel, _ body: String) throws -> StudioReply {
        model.respond(to: Studio.Method.show, params: try params(#"{"doc":"compare-tape","part":"whatIf","problem":{"a":50,"b":39}\#(body)}"#), client: nil)
    }

    func tape() throws -> (TemporaryProject, StudioModel) {
        let project = try TemporaryProject(examples: [Self.tape, Self.clock])
        return (project, try openModel(project))
    }

    func text(_ r: StudioReply) -> String { r.result?["text"]?.string ?? r.errorMessage ?? "" }
    func lines(_ r: StudioReply) -> [String] { text(r).split(separator: "\n").map(String.init) }

    @Test func theBeatTheAccountNamesIsTheGuidedPlayersBeat() {
        #expect(WhatIfTrial.beat == GuidedPlayer.beat)
    }

    // MARK: the opening

    @Test func theAccountOpensWithWhatTheGoalAsksAndWhereAHandleIsTaken() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"map":true}]"#).result)
        let all = lines(.result(r))
        #expect(all[0] == "What if? of compare-tape, on a = 50, b = 39, at goal 0 of 3 (goals count from 0)", "\(all[0])")
        #expect(all[1].hasPrefix("the part opens by playing 1.1 s; its actions draw ") && all[1].contains("grip"), "\(all[1])")
        #expect(all[2] == "the handle is grip, which a drag moves by changing m 1 to 99, snapping to 1 (99 places of rest); a touch takes hold within a pad of 30 of the drawn handle; m is 50 as the part opens")
        #expect(all[3] == "the handle is named \"the end of Maya's bar\", and reads \"50 shells\" as the goal opens")
        #expect(all[4].hasPrefix("a drag on the handle takes hold of it at its farthest point from its pivot, (523.1, 212)"), "\(all[4])")
        #expect(all[5].hasPrefix("goal 0 opens saying \"Drag the end of Maya's bar. Make it just as long as Leo's.\"; m was 50 as it opens; near 2"), "\(all[5])")
        #expect(all[5].hasSuffix("Show me goes to m 39, where its `when` holds"), "\(all[5])")
        #expect(r["headerLines"]?.int == 6 && r["done"]?.bool == false)
        #expect(all[6] == "mark 1: map of grip")
        #expect(all.contains("  m 39: the grabbed point at (454.2, 212); reads \"39 shells\""), "\(all)")
        #expect(all.contains("  m 50: the grabbed point at (523.1, 212); reads \"50 shells\""))
        #expect(model.activity == "test: mark compare-tape whatIf 0")
    }

    @Test func aLaterGoalOpensAfterTheGoalsBeforeItAreMetByShowMe() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"map":[49]}]"#, goal: 2))
        #expect(all[0].hasSuffix("at goal 2 of 3 (goals count from 0); the 2 goals before it met by Show me"), "\(all[0])")
        #expect(all.contains("goal 0 asked \"Drag the end of Maya's bar. Make it just as long as Leo's.\" and was met by Show me, which went to m 39, saying \"Same length! Nobody has more, so the dashed part is gone.\""), "\(all)")
        #expect(all.contains { $0.hasPrefix("goal 1 asked \"Now make the dashed part exactly 10.\" and was met by Show me, which went to m 49") })
        #expect(all.contains { $0.hasPrefix("goal 2 opens saying \"Can Maya have fewer shells than Leo? Make the bar shorter.\"; m was 49 as it opens") })
        #expect(all.contains("the handle is named \"the end of Maya's bar\", and reads \"49 shells\" as the goal opens"))
    }

    // MARK: drags

    @Test func aReleaseAtTheOtherBarsAmountMeetsTheGoalAndTheNextGoalOpensAfterTheBeat() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"drag":{"on":"grip","to":39}}]"#).result)
        let all = lines(.result(r))
        #expect(r["done"]?.bool == true)
        #expect(all.contains("mark 1: drag on grip, where it is farthest from its pivot, at (523.1, 212) to m 39"), "\(all)")
        #expect(all.contains("  took grip, the grabbed point at (523.1, 212); the touch was on its drawn shape"))
        #expect(all.contains("  the grabbed point was never more than 0 units from where the finger holds the handle"))
        #expect(all.contains("  let go at m 39: the goal is met"))
        #expect(all.contains { $0.hasPrefix("  plays 0.2 s, saying \"Same length! Nobody has more, so the dashed part is gone.\"") }, "\(all)")
        #expect(all.contains { $0.hasPrefix("  the picture then differs in ") && $0.contains("gapValue") }, "\(all)")
        #expect(all.contains("  after a beat of 1 s goal 1 opens, saying \"Now make the dashed part exactly 10.\", with its value at 39"))
        #expect(all.last == "  the goal is met")
    }

    @Test func aReleaseNearTheGoalsShowIsCaughtAndOneFurtherIsNot() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let caught = lines(try mark(model, #"[{"drag":{"to":41}}]"#))
        #expect(caught.contains("  let go at m 41; within near of `show`, so it glides on to m 39, which meets the goal"), "\(caught)")
        #expect(caught.last == "  the goal is met")
        let far = lines(try mark(model, #"[{"drag":{"to":42}}]"#))
        #expect(far.contains { $0.hasPrefix("  let go at m 42: the goal stays open; nothing is said and no miss is counted; 3 from `show` 39, and near is 2") }, "\(far)")
        #expect(far.last == "  the goal is not met")
    }

    @Test func aReleaseFarFromTheGoalLeavesItOpenWithNothingSaid() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"drag":{"to":20}},{"drag":{"to":39}}]"#).result)
        let all = lines(.result(r))
        #expect(all.contains { $0.hasPrefix("  let go at m 20: the goal stays open; nothing is said and no miss is counted") }, "\(all)")
        // The second drag goes on from the handle where the first left it, and meets the goal.
        #expect(all.contains("  let go at m 39: the goal is met") && r["done"]?.bool == true, "\(all)")
    }

    @Test func aTouchBesideTheHandleTakesNothingAndNamesTheNearestOne() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"drag":{"from":[700,450],"to":[760,450]}}]"#))
        let took = try #require(all.first { $0.hasPrefix("  took nothing") })
        #expect(took.contains("nearest handle grip is ") && took.contains(" outside its pad"), "\(took)")
        #expect(all.contains("  the touch took nothing or barely moved, so it is ignored and the picture is as it was"), "\(all)")
        #expect(all.last == "  the goal is not met")
    }

    @Test func aTouchHeldIsNotJudgedUntilItIsLetGo() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"drag":{"to":39,"hold":true}},{"release":true}]"#))
        #expect(all.contains { $0.hasPrefix("  the finger stays down at ") && $0.contains("the handle at m 39; nothing is judged until it lets go") }, "\(all)")
        #expect(all.contains("mark 2: release at (454.2, 212)") && all.contains("  let go at m 39: the goal is met"), "\(all)")
    }

    @Test func aTapOrAStrokeIsIgnoredBecauseWhatIfHasNothingToTap() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"tap":[500,300]},{"stroke":[[1,2],[30,40]]}]"#))
        #expect(all.contains("mark 1: tap at 500, 300") && all.contains("mark 2: stroke through 2 points"), "\(all)")
        #expect(all.filter { $0 == "  ignored: What if? has nothing to tap or stroke; a touch that takes the handle is a drag" }.count == 2)
    }

    // MARK: Show me, a screen reader's handle

    @Test func showMeGlidesToTheGoalsShowAndSaysItAndTheNextGoal() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"drag":{"to":30}},{"showMe":true}]"#).result)
        let all = lines(.result(r))
        #expect(all.contains("mark 2: Show me"))
        #expect(all.contains { $0.hasPrefix("  m glides from 30 to 39 in 0.") && $0.contains("and the line said is \"Same length!") }, "\(all)")
        #expect(all.contains("  the goal's `when` holds there, so a viewer who got there by hand would meet it too"))
        #expect(all.contains { $0.hasPrefix("  after a beat of 1 s goal 1 opens") })
        #expect(r["done"]?.bool == true)
        // The last goal has no next one.
        let last = lines(try mark(model, #"[{"showMe":true}]"#, goal: 2))
        #expect(last.contains("  this was the last goal: once its line is said, Try one is offered"), "\(last)")
    }

    @Test func aGoalMetAlreadyReadsNoMoreMarks() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"drag":{"to":39}},{"drag":{"to":20}},{"showMe":true}]"#))
        #expect(all.filter { $0 == "  not read: the goal is met already; the next goal is goal 1, which a call with goal: 1 opens" }.count == 2, "\(all)")
        let last = lines(try mark(model, #"[{"drag":{"to":5}},{"drag":{"to":5}}]"#, goal: 2))
        #expect(last.contains("  not read: the goal is met already and it was the last"), "\(last)")
    }

    @Test func adjustingAndActivatingAreAScreenReadersWayToTheHandle() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"adjust":-11},{"activate":true}]"#).result)
        let all = lines(.result(r))
        #expect(all.contains("  the handle is \"the end of Maya's bar\" and reads \"thirty-nine shells\""), "\(all)")
        #expect(all.contains("  nothing is checked until the handle is activated") && all.contains("  m is 39"))
        #expect(all.contains("  let go at m 39: the goal is met") && r["done"]?.bool == true, "\(all)")
        // Passing 39 on the way to somewhere else is no answer.
        let past = lines(try mark(model, #"[{"adjust":-20},{"activate":true}]"#))
        #expect(past.contains { $0.hasPrefix("  let go at m 30: the goal stays open") }, "\(past)")
    }

    // MARK: a goal met as it opens, and a line that is said

    @Test func aGoalMetAsItOpensIsSaidToBeSoAndHowTheViewerMeetsIt() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let hash = try #require(model.document(named: "compare-tape")?.hash)
        let edit = model.respond(to: Studio.Method.patch, params: try params(
            #"{"doc":"compare-tape","base":"\#(hash)","ops":[{"op":"replace","path":"/whatIf/goals/0/when","value":"m >= 1"}]}"#), client: nil)
        #expect(edit.result?["applied"]?.bool == true)
        let all = lines(try mark(model, #"[{"drag":{"to":30}}]"#))
        let met = try #require(all.first { $0.hasPrefix("the goal is met as it opens: its `when` holds at m 50.") })
        #expect(met.contains("letting go where a touch took hold judges nothing"), "\(met)")
        // The viewer meets it by going elsewhere and coming back.
        #expect(all.contains("  let go at m 30: the goal is met"), "\(all)")
    }

    @Test func aReleaseWhileTheGoalsLineIsSaidIsHeldAndJudgedWhenTheLineEnds() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let r = try #require(try mark(model, #"[{"drag":{"to":39}}]"#, early: true).result)
        let all = lines(.result(r))
        #expect(all.contains { $0.hasPrefix("the marks below are made while the goal's line \"Drag the end of Maya's bar.") }, "\(all)")
        #expect(all.contains("  let go at m 39: the handle rests there, held unjudged while the goal's line is said; it is judged once when the line ends"), "\(all)")
        #expect(all.contains("the goal's line ends"))
        #expect(all.contains("    let go at m 39: the goal is met"), "\(all)")
        #expect(all.contains { $0.hasPrefix("    says \"Same length!") || $0.hasPrefix("    plays ") })
        #expect(r["done"]?.bool == true)
        // A release where the goal opened leaves nothing to judge.
        let still = lines(try mark(model, #"[{"drag":{"to":20}},{"drag":{"to":50}}]"#, early: true))
        #expect(still.contains { $0.hasPrefix("  nothing was let go away from where the goal opened (m 50) while the line was said, so nothing is judged") }, "\(still)")
    }

    @Test func aTouchStillHeldWhenTheLineEndsIsJudgedWhenItIsLetGo() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let all = lines(try mark(model, #"[{"drag":{"to":39,"hold":true}},{"lineEnds":true},{"release":true}]"#, early: true))
        #expect(all.contains("  a touch still holds the handle, so nothing is judged now; it is judged when it is let go (make {\"release\": true})"), "\(all)")
        #expect(all.contains("  let go at m 39: the goal is met") && all.last == "  the goal is met", "\(all)")
        let ignored = lines(try mark(model, #"[{"adjust":2},{"activate":true}]"#, early: true))
        #expect(ignored.filter { $0.hasPrefix("  ignored: the handle is offered to a screen reader once the goal's line has been said") }.count == 2, "\(ignored)")
    }

    // MARK: the header, and what is refused

    @Test func theOpeningLinesAreTheSameForTheSameGoalAndChangeWithTheGoalAndTheProblem() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        func key(_ r: StudioReply) -> String? { r.result?["headerKey"]?.string }
        let first = try mark(model, #"[{"drag":{"to":39}}]"#)
        let again = try mark(model, #"[{"drag":{"to":20}}]"#, early: true)
        #expect(key(first) != nil && key(first) == key(again))
        #expect(Array(lines(first).prefix(6)) == Array(lines(again).prefix(6)))
        #expect(key(try mark(model, #"[{"drag":{"to":39}}]"#, goal: 1)) != key(first))
    }

    @Test func aCallThatCannotBeReadIsRefusedWithAMessage() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        let noGoal = try mark(model, #"[{"showMe":true}]"#, goal: 3)
        #expect(noGoal.errorCode == Studio.ErrorCode.noStep && noGoal.errorMessage == "The document's What if? has 3 goals, numbered from 0; there is no goal 3.")
        let none = model.respond(to: Studio.Method.mark, params: try params(#"{"doc":"clock-oclock-half-past","part":"whatIf","problem":{"hour":8,"minute":30},"marks":[{"showMe":true}]}"#), client: nil)
        #expect(none.errorCode == Studio.ErrorCode.failed && none.errorMessage?.hasPrefix("The document has no whatIf") == true, "\(text(none))")
        let step = try mark(model, #"[{"showMe":true}]"#, extra: #","step":"read""#)
        #expect(step.errorCode == Studio.RPCError.invalidParams && step.errorMessage?.contains("leave step out") == true)
        let fading = try mark(model, #"[{"showMe":true}]"#, extra: #","fading":1"#)
        #expect(fading.errorCode == Studio.RPCError.invalidParams)
        let outside = try mark(model, #"[{"drag":{"to":120}}]"#)
        #expect(outside.errorCode == Studio.ErrorCode.failed && outside.errorMessage == "120 is outside the range of m, 1 to 99.")
        let released = try mark(model, #"[{"release":true}]"#)
        #expect(released.errorMessage?.hasPrefix("No touch is down to let go of") == true)
        let part = model.respond(to: Studio.Method.mark, params: try params(#"{"doc":"compare-tape","part":"tryOne","marks":[{"showMe":true}]}"#), client: nil)
        #expect(part.errorCode == Studio.RPCError.invalidParams && part.errorMessage?.contains("part must be \"whatIf\"") == true)
        // Show me is a mark of What if? alone, and a goal goes with it.
        let plain = model.respond(to: Studio.Method.mark, params: try params(#"{"doc":"clock-oclock-half-past","step":"hour","marks":[{"showMe":true}]}"#), client: nil)
        #expect(plain.errorCode == Studio.RPCError.invalidParams && plain.errorMessage?.contains("mark of What if?") == true)
        let goal = model.respond(to: Studio.Method.mark, params: try params(#"{"doc":"clock-oclock-half-past","step":"hour","goal":1,"marks":[{"map":true}]}"#), client: nil)
        #expect(goal.errorCode == Studio.RPCError.invalidParams)
    }

    // MARK: show

    @Test func showGivesThePictureAndItsTextsWithTheBoundValueHeldAtTheValueAsked() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        func texts(_ r: StudioReply) -> [String: String] {
            Dictionary(uniqueKeysWithValues: (r.result?["texts"]?.array ?? []).compactMap { t in
                t["id"]?.string.flatMap { id in t["text"]?.string.map { (id, $0) } }
            })
        }
        let at30 = try show(model, #","value":30"#)
        let r = try #require(at30.result, "\(text(at30))")
        #expect(r["part"]?.string == "whatIf" && r["name"]?.string == "m" && r["values"]?["m"] == .number("30"))
        #expect(texts(at30)["topValue"] == "30" && texts(at30)["bottomValue"] == "39" && texts(at30)["gapValue"] == "9", "\(texts(at30))")
        #expect(texts(at30)["story"]?.contains("Maya found 30 shells") == true && texts(at30)["question"]?.contains("fewer") == true, "\(texts(at30))")
        #expect(r["image"]?["mimeType"]?.string == "image/png" && r["image"]?["data"]?.string?.isEmpty == false)
        #expect(r["ratio"] != nil && r["layout"]?.string == "stage" && r["appearance"]?.string == "light")
        // Without a value it is the value What if? opens at, and the picture can be left out.
        let start = try show(model, #","image":false"#)
        #expect(texts(start)["topValue"] == "50" && texts(start)["question"]?.contains("more") == true && start.result?["image"] == nil, "\(texts(start))")
        // A value between two places of rest is drawn as it is, for a check of what follows it.
        let between = try show(model, #","value":39.5,"image":false"#)
        #expect(texts(between)["topValue"] != nil && between.result?["value"] == .number("39.5"))
    }

    @Test func showRefusesWhatDoesNotGoWithAPartAndAValueOutsideTheRange() throws {
        let (project, model) = try tape()
        defer { withExtendedLifetime(project) {} }
        #expect(try show(model, #","value":100"#).errorMessage == "value 100 is outside the range of m, 1 to 99.")
        #expect(try show(model, #","step":"read""#).errorCode == Studio.RPCError.invalidParams)
        #expect(try show(model, #","at":1"#).errorCode == Studio.RPCError.invalidParams)
        #expect(try show(model, #","value":"high""#).errorCode == Studio.RPCError.invalidParams)
        let none = model.respond(to: Studio.Method.show, params: try params(#"{"doc":"clock-oclock-half-past","part":"whatIf","problem":{"hour":8,"minute":30}}"#), client: nil)
        #expect(none.errorCode == Studio.ErrorCode.failed && none.errorMessage?.hasPrefix("The document has no whatIf") == true)
    }
}
