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

    // MARK: the long hand to the 6, with the short hand following it

    /// Plays on to the step where the viewer turns the long hand, the short hand being right on the 8.
    func toTheLongHand(_ p: GuidedPlayer, _ v: RecordingVoice) {
        reach(p, v, 3)
        drag(p, from: 0, to: 240, radius: 110)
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
}
