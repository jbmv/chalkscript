import CoreGraphics
import Testing
@testable import ChalkScript

// Which of the touches on the drawing is followed (EXP-17): one, by identity, and never a contact
// larger than a finger. The sizes of contact a device reports for a child's finger and palm are
// not known here; these tests hold the rules for whatever sizes are given.
struct TouchTrackingTests {
    typealias Event = TouchFollower.Event

    func contact(_ id: Int, _ x: Double, _ y: Double, radius: Double = 20, pencil: Bool = false, at time: Double = 0) -> TouchFollower.Contact {
        TouchFollower.Contact(id: id, point: CGPoint(x: x, y: y), radius: radius, pencil: pencil, time: time)
    }

    @Test func oneTouchIsFollowedFromDownToLift() {
        var f = TouchFollower()
        #expect(f.began(contact(1, 10, 10)) == [.began(CGPoint(x: 10, y: 10))])
        #expect(f.moved(contact(1, 60, 10)) == [.moved(CGPoint(x: 60, y: 10))])
        let end = f.ended(1, at: CGPoint(x: 60, y: 10))
        #expect(end.events == [.ended(CGPoint(x: 60, y: 10))])
        #expect(end.contact == TouchContact(landed: 20, radius: 20, pencil: false, outcome: .followed))
        #expect(f.following == nil)
    }

    @Test func aSecondTouchDuringADragIsIgnoredByIdentity() {
        var f = TouchFollower()
        _ = f.began(contact(1, 10, 10))
        _ = f.moved(contact(1, 80, 10, at: 0.1))
        // The second touch lands, moves and lifts: none of it reaches the drawing.
        #expect(f.began(contact(2, 300, 300, at: 0.2)).isEmpty)
        #expect(f.moved(contact(2, 400, 300, at: 0.3)).isEmpty)
        let second = f.ended(2, at: CGPoint(x: 400, y: 300))
        #expect(second.events.isEmpty)
        #expect(second.contact?.outcome == .second && second.contact?.followed == false)
        #expect(f.following == 1)
        // The first is still the one followed, and its own moves and lift are read.
        #expect(f.moved(contact(1, 120, 10, at: 0.4)) == [.moved(CGPoint(x: 120, y: 10))])
        #expect(f.ended(1, at: CGPoint(x: 120, y: 10)).events == [.ended(CGPoint(x: 120, y: 10))])
    }

    @Test func aTouchThatWasIgnoredIsNotFollowedWhenTheFirstLifts() {
        var f = TouchFollower()
        _ = f.began(contact(1, 10, 10))
        _ = f.moved(contact(1, 80, 10))
        _ = f.began(contact(2, 300, 300))
        _ = f.ended(1, at: CGPoint(x: 80, y: 10))
        #expect(f.moved(contact(2, 320, 300)).isEmpty)
        #expect(f.following == nil)
        // A new touch is followed while the ignored one is still down.
        #expect(f.began(contact(3, 50, 50)) == [.began(CGPoint(x: 50, y: 50))])
    }

    @Test func aContactLargerThanAFingertipIsNeverFollowed() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40))
        #expect(f.began(contact(1, 200, 700, radius: 41)).isEmpty)
        #expect(f.moved(contact(1, 260, 700, radius: 60)).isEmpty)
        #expect(f.following == nil)
        // The finger that comes after it is followed while the palm lies there.
        #expect(f.began(contact(2, 100, 100, radius: 22)) == [.began(CGPoint(x: 100, y: 100))])
        #expect(f.moved(contact(2, 150, 100, radius: 22)) == [.moved(CGPoint(x: 150, y: 100))])
        #expect(f.ended(1, at: CGPoint(x: 260, y: 700)) == ([], TouchContact(landed: 41, radius: 60, pencil: false, outcome: .tooLarge)))
        #expect(f.following == 2)
    }

    @Test func aContactOfExactlyTheFingertipSizeIsFollowed() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40))
        #expect(f.began(contact(1, 10, 10, radius: 40)) == [.began(CGPoint(x: 10, y: 10))])
    }

    @Test func aPencilIsFollowedWhateverItsSize() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40))
        #expect(f.began(contact(1, 10, 10, radius: 90, pencil: true)) == [.began(CGPoint(x: 10, y: 10))])
    }

    @Test func aTouchAtRestThatGrowsPastAFingertipIsLetGo() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40, rest: 10))
        _ = f.began(contact(1, 200, 700, radius: 25))
        #expect(f.moved(contact(1, 203, 701, radius: 55)) == [.cancelled])
        #expect(f.following == nil)
        #expect(f.moved(contact(1, 300, 701, radius: 55)).isEmpty)
        let lifted = f.ended(1, at: CGPoint(x: 300, y: 701)).contact
        #expect(lifted == TouchContact(landed: 25, radius: 55, pencil: false, outcome: .grew))
        #expect(lifted?.followed == true)
    }

    @Test func aFingerThatFlattensWhileItDragsIsKept() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40, rest: 10))
        _ = f.began(contact(1, 100, 100, radius: 25))
        _ = f.moved(contact(1, 160, 100, radius: 25))
        #expect(f.moved(contact(1, 200, 100, radius: 55)) == [.moved(CGPoint(x: 200, y: 100))])
    }

    @Test func aSmallTouchAtRestGivesWayToANewTouch() {
        var f = TouchFollower(rules: TouchRules(fingertip: 40, rest: 10, restTime: 0.3))
        // The edge of a hand, as small as a fingertip, has lain still for a second.
        _ = f.began(contact(1, 200, 700, radius: 30, at: 0))
        _ = f.moved(contact(1, 202, 701, radius: 30, at: 0.5))
        #expect(f.began(contact(2, 100, 100, at: 1)) == [.cancelled, .began(CGPoint(x: 100, y: 100))])
        #expect(f.following == 2)
        #expect(f.moved(contact(1, 260, 701, radius: 30, at: 1.1)).isEmpty)
        #expect(f.moved(contact(2, 150, 100, at: 1.2)) == [.moved(CGPoint(x: 150, y: 100))])
        #expect(f.ended(1, at: CGPoint(x: 260, y: 701)).contact?.outcome == .gaveWay)
    }

    @Test func aTouchJustPutDownDoesNotGiveWay() {
        var f = TouchFollower(rules: TouchRules(restTime: 0.3))
        _ = f.began(contact(1, 100, 100, at: 0))
        // A second finger a tenth of a second later: the first is a finger about to move, not a hand at rest.
        #expect(f.began(contact(2, 300, 300, at: 0.1)).isEmpty)
        #expect(f.following == 1)
    }

    @Test func aCancelledTouchIsLetGoAndAnotherMayFollow() {
        var f = TouchFollower()
        _ = f.began(contact(1, 10, 10))
        #expect(f.cancelled(1) == [.cancelled])
        #expect(f.cancelled(1).isEmpty)
        #expect(f.began(contact(2, 20, 20)) == [.began(CGPoint(x: 20, y: 20))])
    }

    /// A finger laid flat is followed by the rules an app is given when it sets none: the readings
    /// published for one on an iPad are 51 to 64 points, and 6 more within the tolerance.
    @Test func aFingerLaidFlatIsFollowedByTheDefaultRules() {
        var f = TouchFollower()
        #expect(f.began(contact(1, 100, 100, radius: 31)) == [.began(CGPoint(x: 100, y: 100))])
        // It flattens where it lies, before it moves.
        #expect(f.moved(contact(1, 101, 100, radius: 70)) == [.moved(CGPoint(x: 101, y: 100))])
        #expect(f.ended(1, at: CGPoint(x: 101, y: 100)).contact == TouchContact(landed: 31, radius: 70, pencil: false, outcome: .followed))
        // One that lands flat is followed too, and a hand, read at 115 points and over, is not.
        #expect(f.began(contact(2, 100, 100, radius: 70)) == [.began(CGPoint(x: 100, y: 100))])
        _ = f.ended(2, at: CGPoint(x: 100, y: 100))
        #expect(f.began(contact(3, 100, 100, radius: 115)).isEmpty)
    }

    /// A step that begins while a touch is on the drawing forgets the touch. The lift must still
    /// let the controls go, or they stay held until `PalmGuard.stuckAfter` has passed.
    @MainActor @Test func aTouchHeldWhileItsStepBeginsStillLetsTheControlsGoWhenItLifts() {
        final class Clock { var t = 100.0 }
        let clock = Clock()
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: BarExplainer.lesson(), voice: v, labels: Fixture.guidedLabels, drivesItself: false)
        p.palm.now = { clock.t }
        p.press(.primary)
        p.settle(v)
        #expect(p.phase == .paused(0))

        // A finger is on the drawing when the next step begins under it, as a step of do it with
        // me does by itself and a dot or Next does when pressed.
        p.touchBegan(at: CGPoint(x: 300, y: 300))
        p.jump(toStep: 1)
        p.touchMoved(to: CGPoint(x: 360, y: 320))
        #expect(p.palm.hold == .touchDown, "the finger is still on the drawing")
        p.touchEnded(at: CGPoint(x: 360, y: 320))
        #expect(p.palm.hold == .afterLift, "the lift is the lift of a touch on the drawing")

        clock.t += PalmGuard.quiet + 0.1
        p.settle(v)
        let before = p.phase
        p.pressBegan(.again)
        p.press(.again)
        #expect(p.palm.lastIgnored == nil, "Again was pressed with no touch on the drawing")
        #expect(p.phase != before, "Again replays the step")
    }

    /// The palm rule says which control's press it ignored, and forgets it at the next press taken.
    @MainActor @Test func thePalmRuleNamesThePressItIgnored() {
        final class Clock { var t = 0.0 }
        let clock = Clock()
        let palm = PalmGuard()
        palm.now = { clock.t }
        #expect(palm.hold == nil && palm.lastIgnored == nil)
        palm.penDown()
        palm.pressBegan("again")
        #expect(!palm.accepts("again") && palm.lastIgnored == "again")
        palm.penUp()
        #expect(palm.hold == .afterLift)
        clock.t += PalmGuard.quiet + 0.1
        palm.pressBegan("again")
        #expect(palm.accepts("again") && palm.lastIgnored == nil)
    }
}
