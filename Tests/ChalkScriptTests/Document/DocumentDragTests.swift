import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// A drag in a document's do it with me (EXP-14, EXP-15; capability input.drag, section 15.9 of the
// format's reference), driven through the guided player without a view on the clock of the studio's
// fixtures, "O'clock and half past", on half past 8: the viewer turns the short hand to the 8, and
// then the long hand to the 6 while the short hand follows it half way to the 9.
//
// A hand is turned by one value, `t`, the minutes after twelve: the short hand by `t / 2` degrees, the
// long hand by `6 * t`. The face is centred at (440, 400).

@MainActor
struct DocumentDragTests {
    static let centre = CGPoint(x: 440, y: 400)

    func make(reduceMotion: Bool = false, problem: [String: DocumentValue] = ClockFixture.halfPastEight) throws -> (GuidedPlayer, RecordingVoice) {
        let doc = try #require(read(ClockFixture.json).document)
        let g = try GuidedDocument(document: doc, problem: problem)
        let voice = RecordingVoice()
        let player = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: voice, labels: Fixture.guidedLabels, reduceMotion: reduceMotion,
            drivesItself: false)
        player.jump(to: .doWithMe)
        return (player, voice)
    }

    /// Runs the clock and the voice until the player reaches `phase`.
    func runOn(_ p: GuidedPlayer, _ v: RecordingVoice, to phase: GuidedPlayer.Phase, limit: Int = 40_000) {
        var frames = 0
        while p.phase != phase, frames < limit {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.phase == phase)
    }

    /// Starts do it with me, or goes on in it, until the viewer can drag in step `k`.
    func reach(_ p: GuidedPlayer, _ v: RecordingVoice, _ k: Int) {
        if p.phase == .ready { p.primary() }
        runOn(p, v, to: .doing(k))
        var frames = 0
        while !p.readsMarks, frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.readsMarks)
    }

    /// Plays out what the last release began, while the step stays open.
    func settle(_ p: GuidedPlayer, _ v: RecordingVoice) {
        guard case let .doing(k) = p.phase else { return }
        var frames = 0
        while p.phase == .doing(k), p.moving || p.voiceBusy || v.busy, frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
    }

    /// The point `radius` units from the middle of the face at `degrees` clockwise from the 12.
    func at(_ degrees: Double, _ radius: Double) -> CGPoint {
        CGPoint(x: Self.centre.x + radius * sin(degrees * .pi / 180), y: Self.centre.y - radius * cos(degrees * .pi / 180))
    }

    /// A finger put on the hand `radius` units out from the middle where it points at `from` degrees, taken round the
    /// face in moves of `by` degrees to `to` degrees, and lifted.
    func drag(_ p: GuidedPlayer, from: Double, to: Double, radius: Double, by: Double = 6, lift: Bool = true) {
        p.touchBegan(at: at(from, radius))
        let moves = max(1, Int((abs(to - from) / by).rounded()))
        for k in 1...moves { p.touchMoved(to: at(from + (to - from) * Double(k) / Double(moves), radius)) }
        if lift { p.touchEnded(at: at(to, radius)) }
    }

    /// The angle, in degrees clockwise from the 12, a hand is drawn at in the picture now.
    func angle(_ p: GuidedPlayer, _ hand: String) -> Double {
        guard let t = p.scene.element(hand)?.transform else { Issue.record("no \(hand) in the picture"); return .nan }
        var a = atan2(t.b, t.a) * 180 / .pi
        if a < 0 { a += 360 }
        return a
    }

    func said(_ v: RecordingVoice) -> [String] { v.said.map(\.display) }

    /// Whether `a` and `b` are the same angle to within `by` degrees.
    func close(_ a: Double, _ b: Double, by: Double = 0.5) -> Bool {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d < -180 { d += 360 }
        if d > 180 { d -= 360 }
        return abs(d) <= by
    }

    // MARK: the clock's steps

    @Test func theClockStepsThatTheViewerDragsAreDragSteps() throws {
        let (p, _) = try make()
        #expect(p.steps.map(\.id) == ["face", "short", "goal", "hour", "long", "half", "past", "read"])
        #expect(p.steps.map(\.doable) == [false, false, false, true, false, true, false, false])
        #expect(p.steps.map(\.input) == [.marks, .marks, .marks, .drag, .marks, .drag, .marks, .marks])
        #expect(p.doSet == [3, 5])
        // The lesson that picks the problems of the kind plays on the clock, which it threw at before.
        let doc = try #require(read(ClockFixture.json).document)
        let lesson = try GuidedDocument.lesson(document: doc, watching: ClockFixture.halfPastEight)
        #expect(lesson.doWithMe.guidedSteps.filter(\.doable).count == 2)
    }

    // MARK: the handle without a drag

    @Test func theHandleIsNamedAndValuedByTheActWhileTheStepWaits() throws {
        let (p, v) = try make()
        #expect(p.handle == nil)
        reach(p, v, 3)
        #expect(p.handle == GuidedHandle(label: "the short hand", value: "pointing to the twelve"))
    }

    @Test func theHandleIsNamedInALessonLaidOutForAnArea() throws {
        let doc = try #require(read(ClockFixture.json).document)
        let lesson = try GuidedDocument.lesson(document: doc, watching: ["hour": .number(3), "minute": .number(0)])
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: lesson, voice: v, labels: Fixture.guidedLabels, learnerSteps: .fading(visit: 1), drivesItself: false)
        p.layOut(for: CGSize(width: 712, height: 800))
        p.jump(to: .doWithMe)
        reach(p, v, 3)
        #expect(p.handle?.label == "the short hand")
        #expect(p.handle?.value == "pointing to the twelve")
    }

    @Test func theHandleIsMovedAPlaceAtATimeWithoutAMissAndCheckedWhenAsked() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        let before = said(v).count
        // Past the 1 to the 7 on the way to the 8: none is checked, so none is a miss.
        // The value is the entry's spoken form, which writes a number as a word.
        for (k, hour) in ["one", "two", "three", "four", "five", "six", "seven"].enumerated() {
            p.moveHandle(by: 1)
            #expect(p.handle?.value == "pointing to the \(hour)")
            #expect(close(angle(p, "hourHand"), Double(k + 1) * 30))
        }
        #expect(p.phase == .doing(3) && p.note == nil && said(v).count == before)
        p.moveHandle(by: 2)
        p.moveHandle(by: -1)
        #expect(p.handle?.value == "pointing to the eight")
        p.checkHandle()
        runOn(p, v, to: .paused(3))
        #expect(p.note == nil && !p.showMeUrged && p.handle == nil)
        #expect(close(angle(p, "hourHand"), 240))
    }

    @Test func theHandleCheckedAtAWrongPlaceIsAMissAndStaysThere() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        for _ in 1...7 { p.moveHandle(by: 1) }
        p.checkHandle()
        settle(p, v)
        #expect(p.phase == .doing(3))
        #expect(p.note?.display == "That points to the 7. Turn it to the 8.")
        #expect(p.handle?.value == "pointing to the seven")
        p.moveHandle(by: 1)
        #expect(p.note == nil)
        p.checkHandle()
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 240))
    }

    @Test func theHandleGoesRoundPastTheTwelveBackwards() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        p.moveHandle(by: -1)
        #expect(p.handle?.value == "pointing to the eleven")
        #expect(close(angle(p, "hourHand"), 330))
    }

    @Test func theLongHandIsSetToTheSixWithoutADrag() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        for _ in 1...8 { p.moveHandle(by: 1) }
        p.checkHandle()
        reach(p, v, 5)
        #expect(p.handle == GuidedHandle(label: "the long hand", value: "pointing to the twelve"))
        for _ in 1...6 { p.moveHandle(by: 1) }
        #expect(p.handle?.value == "pointing to the six")
        p.checkHandle()
        runOn(p, v, to: .paused(5))
        #expect(close(angle(p, "minuteHand"), 180))
    }

    // MARK: the short hand to the 8

    @Test func dragTheShortHandFromTheTwelveToTheEightIsRight() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        #expect(p.caption.display == "Turn the short hand round to the 8.")
        #expect(close(angle(p, "hourHand"), 0))
        drag(p, from: 0, to: 240, radius: 110)
        #expect(p.phase == .doing(3) || p.phase == .paused(3))
        runOn(p, v, to: .paused(3))
        #expect(p.note == nil && !p.showMeUrged && p.shownSteps.isEmpty)
        #expect(close(angle(p, "hourHand"), 240))
        // The step's own actions play from there: the 8 is ringed.
        guard case let .box(_, progress, _)? = p.scene.element("hourRing")?.kind else { Issue.record("the 8 is not ringed"); return }
        #expect(progress == 1)
    }

    @Test func theHandFollowsTheFingerWhileItIsDownAndIsNotSteppedUntilItIsLifted() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        p.touchBegan(at: at(0, 110))
        var worst = 0.0
        for k in 1...40 {
            let degrees = Double(k) * 6
            p.touchMoved(to: at(degrees, 110))
            var d = abs(angle(p, "hourHand") - degrees)
            if d > 180 { d = 360 - d }
            worst = max(worst, d)
        }
        // Held at 240 degrees by the finger, not on the 8 by a step: the hand is where the finger is.
        #expect(worst < 2, "the hand strays \(worst) degrees from the finger")
        p.touchMoved(to: at(233, 110))
        #expect(close(angle(p, "hourHand"), 233, by: 2))
        p.touchEnded(at: at(233, 110))
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 240))
    }

    @Test func letGoTenDegreesShortOfTheEightItSnapsToEightOClock() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        drag(p, from: 0, to: 230, radius: 110)
        // The hand glides to the 8 in a moment, and the step is right.
        #expect(p.phase == .doing(3) && p.moving)
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 240) && p.note == nil)
    }

    @Test func letGoAtTheSevenSaysWhereTheHandPointsAndKeepsItThere() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        drag(p, from: 0, to: 210, radius: 110)
        settle(p, v)
        #expect(p.phase == .doing(3))
        #expect(p.note?.display == "That points to the 7. Turn it to the 8." && !p.showMeUrged)
        #expect(said(v).last == "That points to the 7. Turn it to the 8.")
        #expect(close(angle(p, "hourHand"), 210), "the hand stays where it was let go")
        // The viewer goes on from there: the hand is taken at the 7 and turned on to the 8.
        drag(p, from: 210, to: 240, radius: 110)
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 240) && p.note == nil)
    }

    @Test func letGoBetweenTheTwelveAndTheEightSaysTheHintAndDoesNotOfferShowMe() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        var was = 0.0
        for degrees in [120.0, 150, 90] {
            drag(p, from: was, to: degrees, radius: 110)
            was = degrees
            settle(p, v)
            #expect(p.note?.display == "Keep going, round to the 8.", "let go at \(degrees) degrees")
            #expect(said(v).last == "Keep going, round to the 8.")
            #expect(!p.showMeUrged, "a hint is not a miss")
            #expect(close(angle(p, "hourHand"), degrees))
        }
        // Three hints and the step is still the viewer's; a miss is the second thing that offers Show me.
        drag(p, from: 90, to: 210, radius: 110)
        settle(p, v)
        #expect(p.note?.display == "That points to the 7. Turn it to the 8." && !p.showMeUrged)
    }

    @Test func twoMissesOfferShowMeWhichTurnsTheHandFromWhereItWasLeft() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        drag(p, from: 0, to: 210, radius: 110)
        settle(p, v)
        #expect(!p.showMeUrged)
        // On past the 8 to the 9: a second miss.
        drag(p, from: 210, to: 270, radius: 110)
        settle(p, v)
        #expect(p.note?.display == "That points to the 9. Turn it to the 8. Or tap Show me." && p.showMeUrged)
        #expect(close(angle(p, "hourHand"), 270))
        p.showMe()
        #expect(p.phase == .playing(3) && p.shownSteps == [3])
        // It turns back from the 9, and does not jump to the 12 first.
        #expect(close(angle(p, "hourHand"), 270, by: 1), "the hand starts where it was left, at \(angle(p, "hourHand"))")
        var seen: [Double] = []
        var frames = 0
        while p.phase != .paused(3), frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            seen.append(angle(p, "hourHand"))
            frames += 1
        }
        #expect(p.phase == .paused(3))
        #expect(seen.allSatisfy { $0 >= 239.5 && $0 <= 270.5 }, "the hand stays between the 9 and the 8: \(seen.min() ?? 0) to \(seen.max() ?? 0)")
        #expect(close(angle(p, "hourHand"), 240))
        #expect(said(v).contains("First the hour. The short hand turns round to the 8."))
    }

    @Test func showMeWithoutAnythingDoneTurnsTheHandFromTheTwelve() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        p.showMe()
        #expect(close(angle(p, "hourHand"), 0, by: 1))
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 240))
    }

    @Test func aTouchThatTakesHoldOfNothingOrIsATapIsAnsweredKindly() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        // A tap on the hand, where a drag is asked for.
        p.touchBegan(at: at(0, 110))
        p.touchEnded(at: at(0, 110))
        #expect(p.note?.display == "Hold the hand and slide it round.")
        settle(p, v)
        // A finger put down on the face away from the hand and slid across it.
        p.touchBegan(at: at(120, 250))
        p.touchMoved(to: at(150, 250))
        p.touchEnded(at: at(180, 250))
        #expect(p.note?.display == "Put your finger on the short hand, and slide it round. Or tap Show me.")
        #expect(p.showMeUrged && close(angle(p, "hourHand"), 0), "nothing moved")
        // A touch let go where it took hold changes nothing and says nothing.
        settle(p, v)
        let heard = v.said.count
        p.touchBegan(at: at(0, 110))
        p.touchMoved(to: at(20, 110))
        p.touchMoved(to: at(0, 110))
        p.touchEnded(at: at(0, 110))
        settle(p, v)
        #expect(v.said.count == heard && close(angle(p, "hourHand"), 0) && p.phase == .doing(3))
    }

    @Test func aTouchOnTheHandLetGoAtAnotherPlaceOfRestMovesItHoweverShortItsTravel() throws {
        // The short hand's places of rest are made 6 units of the value (3 degrees) apart, which is under 6 units of drawing
        // at the radius the finger takes it, so that one place is a travel well under the 14 units of a tap.
        let json = ClockFixture.json.setting("/steps/hour/act/snap", .number(6))
        let doc = try #require(read(json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let v = RecordingVoice()
        let p = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: v, labels: Fixture.guidedLabels, reduceMotion: false, drivesItself: false)
        p.jump(to: .doWithMe)
        reach(p, v, 3)
        let place = hypot(at(3, 110).x - at(0, 110).x, at(3, 110).y - at(0, 110).y)
        #expect(place < DragRule.tapExtent, "one place is \(place) units")
        // One place on.
        p.touchBegan(at: at(0, 110))
        p.touchMoved(to: at(1.5, 110))
        p.touchEnded(at: at(3, 110))
        settle(p, v)
        #expect(close(angle(p, "hourHand"), 3, by: 0.1) && p.phase == .doing(3))
        // Two places on, and back one.
        drag(p, from: 3, to: 9, radius: 110, by: 3)
        settle(p, v)
        #expect(close(angle(p, "hourHand"), 9, by: 0.1))
        drag(p, from: 9, to: 6, radius: 110, by: 3)
        settle(p, v)
        #expect(close(angle(p, "hourHand"), 6, by: 0.1))
        // A tap, and a touch that moves under half a place and is let go where it began, change nothing and say nothing of the move.
        p.touchBegan(at: at(6, 110))
        p.touchMoved(to: at(7, 110))
        p.touchEnded(at: at(6.5, 110))
        settle(p, v)
        #expect(close(angle(p, "hourHand"), 6, by: 0.1) && p.phase == .doing(3))
    }

    // MARK: the long hand to the 6, with the short hand following it

    /// Plays on to the step where the viewer turns the long hand, the short hand being right on the 8.
    func toTheLongHand(_ p: GuidedPlayer, _ v: RecordingVoice, hourAt: Double = 240) {
        reach(p, v, 3)
        drag(p, from: 0, to: hourAt, radius: 110)
        runOn(p, v, to: .paused(3))
        reach(p, v, 5)
    }

    @Test func dragTheLongHandFromEightOClockToTheSixLeavesTheShortHandFifteenDegreesPastTheEight() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        #expect(p.caption.display == "Turn the long hand round to the 6. Watch the short hand.")
        #expect(close(angle(p, "minuteHand"), 0) && close(angle(p, "hourHand"), 240))
        drag(p, from: 0, to: 180, radius: 220)
        runOn(p, v, to: .paused(5))
        #expect(close(angle(p, "minuteHand"), 180))
        #expect(close(angle(p, "hourHand"), 255), "the short hand is \(angle(p, "hourHand")) degrees, 15 past the 8 at 240")
        #expect(p.note == nil)
        // The step after plays from that state.
        runOn(p, v, to: .paused(6))
        #expect(said(v).last == "The short hand has gone past the 8. It is half way to the 9.")
        #expect(close(angle(p, "hourHand"), 255) && close(angle(p, "minuteHand"), 180))
        runOn(p, v, to: .paused(7))
        #expect(said(v).last == "Now the clock says half past 8.")
    }

    @Test func theLongHandTurnedTheWrongWayIsAMissThatSaysSoAndTheShortHandWentBackToo() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        // Anticlockwise to the 6 is half an hour back: 7:30, with the short hand at 225 degrees.
        drag(p, from: 0, to: -180, radius: 220)
        settle(p, v)
        #expect(p.phase == .doing(5))
        #expect(p.note?.display == "Now the short hand has moved too. Turn the long hand the way the numbers go, to the 6.")
        #expect(close(angle(p, "hourHand"), 225) && close(angle(p, "minuteHand"), 180))
    }

    @Test func letGoAtTheFiveOnTheLongHandSaysWhereItPointsAndAHandShortOfThatIsAHint() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        // The 4 is 20 minutes: well short of the 6 (30), a hint, with the short hand part of the way.
        drag(p, from: 0, to: 120, radius: 220)
        settle(p, v)
        #expect(p.note?.display == "Keep going, round to the 6." && !p.showMeUrged)
        #expect(close(angle(p, "hourHand"), 250))
        // The 5 is next to the 6: it is named.
        drag(p, from: 120, to: 150, radius: 220)
        settle(p, v)
        #expect(p.note?.display == "That points to the 5. Turn it on to the 6." && !p.showMeUrged)
        drag(p, from: 150, to: 180, radius: 220)
        runOn(p, v, to: .paused(5))
        #expect(close(angle(p, "hourHand"), 255))
    }

    @Test func theShortHandIsNotTheHandInTheHalfStepAndDoesNotMove() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        // A finger on the short hand, far from the long one, slid round.
        p.touchBegan(at: at(240, 110))
        p.touchMoved(to: at(260, 110))
        p.touchMoved(to: at(300, 110))
        p.touchEnded(at: at(330, 110))
        #expect(p.note?.display == "That's the short hand. This time, turn the long one.")
        #expect(close(angle(p, "hourHand"), 240) && close(angle(p, "minuteHand"), 0))
    }

    @Test func aFingerWithinTheDeadRadiusRoundTheHubDoesNotMoveTheHand() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        // Put down on the long hand 15 units from the hub, and wobbled round it by a few units.
        p.touchBegan(at: CGPoint(x: Self.centre.x, y: Self.centre.y - 15))
        for k in 0..<30 {
            let a = Double(k) * 0.9
            p.touchMoved(to: CGPoint(x: Self.centre.x + 18 * sin(a), y: Self.centre.y - 15 * cos(a)))
            #expect(close(angle(p, "minuteHand"), 0, by: 0.01) && close(angle(p, "hourHand"), 240, by: 0.01))
        }
        p.touchEnded(at: CGPoint(x: Self.centre.x, y: Self.centre.y - 15))
        settle(p, v)
        #expect(p.phase == .doing(5) && p.note == nil && close(angle(p, "minuteHand"), 0))
    }

    @Test func aFastFingerRoundATurnAndAHalfFromEightOClockEndsAtHalfPastNine() throws {
        let (p, v) = try make()
        toTheLongHand(p, v)
        // 90 moves of 6 degrees: one minute each, 540 degrees in all.
        drag(p, from: 0, to: 540, radius: 220, by: 6)
        settle(p, v)
        // 9:30: the long hand at the 6, the short hand half way between the 9 and the 10.
        #expect(close(angle(p, "minuteHand"), 180) && close(angle(p, "hourHand"), 285), "\(angle(p, "minuteHand")), \(angle(p, "hourHand"))")
        #expect(p.phase == .doing(5) && p.note != nil)
    }

    // MARK: the end of the range

    @Test func aHandTakenPastTheTwelveGoesOnRoundTheCycle() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        // Anticlockwise from the 12 to the 10 wraps: 10 o'clock, which is not the 8.
        drag(p, from: 360, to: 300, radius: 110)
        settle(p, v)
        #expect(close(angle(p, "hourHand"), 300))
        #expect(p.note?.display == "That points to the 10. Turn it to the 8.")
    }

    // MARK: Reduce Motion

    @Test func withReduceMotionTheSnapAndShowMeShowTheFinishedPicture() throws {
        let (p, v) = try make(reduceMotion: true)
        reach(p, v, 3)
        // A miss: the hand is at the 7 as soon as it is let go, with no glide to wait for.
        drag(p, from: 0, to: 213, radius: 110)
        #expect(close(angle(p, "hourHand"), 210), "snapped to the 7 at once, at \(angle(p, "hourHand"))")
        settle(p, v)
        drag(p, from: 210, to: 270, radius: 110)
        settle(p, v)
        #expect(p.showMeUrged)
        // Show me shows the 8 at once, ringed.
        p.showMe()
        #expect(close(angle(p, "hourHand"), 240), "the finished picture, at \(angle(p, "hourHand"))")
        guard case let .box(_, progress, _)? = p.scene.element("hourRing")?.kind else { Issue.record("the 8 is not ringed"); return }
        #expect(progress == 1)
        runOn(p, v, to: .paused(3))
        // A right drag snaps and finishes in one go.
        reach(p, v, 5)
        drag(p, from: 0, to: 172, radius: 220)
        #expect(close(angle(p, "minuteHand"), 180) && close(angle(p, "hourHand"), 255), "\(angle(p, "minuteHand")), \(angle(p, "hourHand"))")
    }

    // MARK: o'clock, and a document with no drag

    @Test func onAnOClockTheSameHourStepPlaysAndNoLongHandIsDragged() throws {
        let (p, v) = try make(problem: ClockFixture.threeOClock)
        #expect(p.doSet == [3])
        reach(p, v, 3)
        drag(p, from: 0, to: 90, radius: 110)
        runOn(p, v, to: .paused(3))
        #expect(close(angle(p, "hourHand"), 90))
    }
    // MARK: what a touch takes hold of

    @Test func aTouchTakesHoldOfTheHandWithinPadOfItsDrawnShapeAndNotBeyond() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        // The short hand is thin at y = 290: about 2 units to a side. 20 beyond that is within its pad of 24.
        p.touchBegan(at: CGPoint(x: 462, y: 290))
        p.touchMoved(to: at(15, 110))
        p.touchMoved(to: at(30, 110))
        // The touch is 22 units beside the hand's middle line, 11.3 degrees round at 110 units out. The hand keeps that
        // angle to the finger as the finger moves, so the finger at 30 degrees leaves the hand at 18.7.
        let taken = atan2(22.0, 110.0) * 180 / .pi
        #expect(close(angle(p, "hourHand"), 30 - taken, by: 2), "taken from beside the hand, it keeps its angle to the finger: \(angle(p, "hourHand"))")
        p.touchEnded(at: at(30, 110))
        settle(p, v)
        // 30 beyond is not.
        let (q, w) = try make()
        reach(q, w, 3)
        q.touchBegan(at: CGPoint(x: 472, y: 290))
        q.touchMoved(to: at(15, 110))
        q.touchMoved(to: at(30, 110))
        #expect(close(angle(q, "hourHand"), 0, by: 0.01))
        q.touchEnded(at: at(30, 110))
        #expect(q.note?.display == "Put your finger on the short hand, and slide it round.")
    }

    @Test func aTurningHandleTakenOffItsMiddleLineDoesNotJumpAndDoesNotDriftOverAHalfTurn() throws {
        let (p, v) = try make()
        reach(p, v, 3)
        // 22 units beside the hand's middle line, 110 units up: the hand is at 0 degrees and the touch at 11.3.
        let touch = CGPoint(x: 462, y: 290)
        let radius = hypot(22.0, 110.0)
        let taken = atan2(22.0, 110.0) * 180 / .pi
        p.touchBegan(at: touch)
        // The first move brings nothing to the finger: a finger that has hardly moved leaves the hand where it was.
        p.touchMoved(to: CGPoint(x: touch.x + 0.3, y: touch.y))
        #expect(close(angle(p, "hourHand"), 0, by: 0.5), "after the first move the hand is at \(angle(p, "hourHand"))")
        // Half a turn on, the hand has turned as far as the finger and has kept its angle to it.
        var worst = 0.0
        for k in 1...30 {
            let degrees = taken + Double(k) * 6
            p.touchMoved(to: at(degrees, radius))
            var d = abs(angle(p, "hourHand") - Double(k) * 6)
            if d > 180 { d = 360 - d }
            worst = max(worst, d)
        }
        #expect(worst < 1, "the hand drifts \(worst) degrees from the finger's turn over a half turn")
    }

    @Test func whereTwoHandsAreNearTheHandleWinsEvenWhenTheOtherIsNearerTheTouch() throws {
        // At half past 1 the hands start 30 degrees apart. A touch 60 units out, 17 degrees round, is within pad of
        // both hands and nearer the short one, which is not the hand to turn.
        let (p, v) = try make(problem: DocumentFixture.values(("hour", 1), ("minute", 30)))
        toTheLongHand(p, v, hourAt: 30)
        #expect(close(angle(p, "hourHand"), 30) && close(angle(p, "minuteHand"), 0))
        // The hand keeps its angle to the finger, 17 degrees, so the finger goes to 197 to leave it at 180.
        drag(p, from: 17, to: 197, radius: 60)
        runOn(p, v, to: .paused(5))
        #expect(close(angle(p, "minuteHand"), 180) && close(angle(p, "hourHand"), 45), "\(angle(p, "minuteHand")), \(angle(p, "hourHand"))")
        #expect(p.note == nil, "no miss was said")
    }

    // MARK: the ends of the range, and what is right

    @Test func withoutWrapTheValueStopsAtTheEndOfTheRange() throws {
        let doc = try #require(read(ClockFixture.json.setting("/steps/hour/act/wrap", .bool(false))).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let voice = RecordingVoice()
        let q = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: voice, labels: Fixture.guidedLabels, drivesItself: false)
        q.jump(to: .doWithMe)
        reach(q, voice, 3)
        // Anticlockwise from the 12 as far as the 10: the hand stays on the 12 while the finger goes on.
        q.touchBegan(at: at(0, 110))
        for k in 1...10 { q.touchMoved(to: at(-Double(k) * 6, 110)) }
        #expect(close(angle(q, "hourHand"), 0, by: 0.01), "held at the 12: \(angle(q, "hourHand"))")
        // And clockwise from the other end of the range it goes on to the 8 as before.
        for k in 0...40 { q.touchMoved(to: at(-60 + Double(k) * 7.5, 110)) }
        q.touchEnded(at: at(240, 110))
        runOn(q, voice, to: .paused(3))
        #expect(close(angle(q, "hourHand"), 240))
    }

    @Test func aRightThatAdmitsOtherValuesKeepsTheValueTheViewerLeftUntilTheStepsOwnSetTakesItOn() throws {
        let json = ClockFixture.json.setting("/steps/hour/act/right", .string("t >= 420 and t <= 480"))
        let doc = try #require(read(json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: v, labels: Fixture.guidedLabels, drivesItself: false)
        p.jump(to: .doWithMe)
        reach(p, v, 3)
        // Let go at the 7: right here, and the step's own set goes on to the 8 from there.
        drag(p, from: 0, to: 210, radius: 110)
        #expect(p.phase == .doing(3) && p.note == nil)
        var seen: [Double] = []
        var frames = 0
        while p.phase != .paused(3), frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            seen.append(angle(p, "hourHand"))
            frames += 1
        }
        #expect(p.phase == .paused(3) && close(angle(p, "hourHand"), 240))
        #expect(seen.contains { $0 > 215 && $0 < 235 }, "the hand turns on from the 7 to the 8")
        #expect(seen.allSatisfy { $0 >= 200 }, "and does not go back to the 12 first: \(seen.prefix(30).map { Int($0) })")
    }
}

// The rules a drag is read by, apart from any document.
struct DragRuleTests {
    @Test func aValueIsTakenRoundTheCycleOrHeldAtTheEnds() {
        #expect(DragRule.reduce(725, lo: 0, hi: 720, wrap: true) == 5)
        #expect(DragRule.reduce(-5, lo: 0, hi: 720, wrap: true) == 715)
        #expect(DragRule.reduce(725, lo: 0, hi: 720, wrap: false) == 720)
        #expect(DragRule.reduce(-5, lo: 0, hi: 720, wrap: false) == 0)
        #expect(DragRule.snapped(459, lo: 0, hi: 720, snap: 60, wrap: true) == 480)
        #expect(DragRule.snapped(719, lo: 0, hi: 720, snap: 60, wrap: true) == 0, "the 12 at the end of the cycle is the one at its start")
        #expect(DragRule.snapped(719, lo: 0, hi: 720, snap: 60, wrap: false) == 720)
        #expect(DragRule.snapped(-31, lo: 0, hi: 720, snap: 60, wrap: true) == 660)
        #expect(DragRule.snapped(7, lo: 5, hi: 50, snap: 10, wrap: false) == 5, "from the range's start, not from zero")
        #expect(DragRule.ahead(30, of: 700, lo: 0, hi: 720, wrap: true) == 50)
        #expect(DragRule.ahead(30, of: 100, lo: 0, hi: 720, wrap: false) == -70)
    }

    @Test func aBarsEndIsFollowedAlongItsLineWithTheRangeClamped() {
        // A bar 40 units a unit along y = 100: a handle that moves along a line and turns about nothing.
        let end: (Double) -> CGPoint? = { CGPoint(x: 40 * $0, y: 100) }
        #expect(abs(DragRule.follow(from: 3, to: CGPoint(x: 260, y: 180), lo: 0, hi: 10, wrap: false, point: end) - 6.5) < 0.01)
        // A finger that goes on past the end holds the value at the end; no one move covers more than half the range.
        var x = 3.0
        for _ in 0..<4 { x = DragRule.follow(from: x, to: CGPoint(x: 900, y: 100), lo: 0, hi: 10, wrap: false, point: end) }
        #expect(x == 10)
        for _ in 0..<4 { x = DragRule.follow(from: x, to: CGPoint(x: -50, y: 100), lo: 0, hi: 10, wrap: false, point: end) }
        #expect(x == 0)
        let shape: (Double) -> DrawnHandle? = { x in
            DrawnHandle(parts: [DrawnHandle.Part(points: [CGPoint(x: 0, y: 100), CGPoint(x: 40 * x, y: 100)], closed: false, filled: false)], pivot: .zero)
        }
        let grabbed = DrawnHandle.Place(part: 0, edge: 0, along: 1)
        #expect(DragRule.turnedAbout(grabbed, lo: 0, hi: 10, wrap: false, at: 3, point: shape) == nil, "a bar's end does not turn about a point")
    }

    @Test func aHandThatTurnsAboutAFixedPointIsFoundToTurnAboutIt() {
        let pivot = CGPoint(x: 440, y: 400)
        let hand: (Double) -> DrawnHandle? = { t in
            let a = t / 2 * .pi / 180
            let tip = CGPoint(x: pivot.x + 250 * sin(a), y: pivot.y - 250 * cos(a))
            return DrawnHandle(parts: [DrawnHandle.Part(points: [pivot, tip], closed: false, filled: false)], pivot: pivot)
        }
        let grabbed = DrawnHandle.Place(part: 0, edge: 0, along: 0.8)
        #expect(DragRule.turnedAbout(grabbed, lo: 0, hi: 720, wrap: true, at: 100, point: hand) == pivot)
    }

    @Test func aShapeIsTakenWithinItsFillAndOtherwiseByItsOutline() {
        let box = DrawnHandle(
            parts: [DrawnHandle.Part(points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 20), CGPoint(x: 0, y: 20)], closed: true, filled: true)],
            pivot: .zero)
        #expect(box.nearest(to: CGPoint(x: 50, y: 10))?.distance == 0)
        #expect(box.nearest(to: CGPoint(x: 50, y: 50))?.distance == 30)
        let line = DrawnHandle(parts: [DrawnHandle.Part(points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)], closed: false, filled: false)], pivot: .zero)
        let hit = line.nearest(to: CGPoint(x: 25, y: -7))
        #expect(hit?.distance == 7 && hit?.place == DrawnHandle.Place(part: 0, edge: 0, along: 0.25))
        #expect(line.point(at: DrawnHandle.Place(part: 0, edge: 0, along: 0.5)) == CGPoint(x: 50, y: 0))
    }
}
