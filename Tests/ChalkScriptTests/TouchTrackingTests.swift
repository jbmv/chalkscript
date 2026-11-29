import CoreGraphics
import Testing
@testable import ChalkScript

// Which of the touches on the drawing is followed (EXP-17): one, by identity, and never a contact
// larger than a fingertip. The sizes of contact a device reports for a child's finger and palm are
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
        #expect(end.contact == TouchContact(radius: 20, pencil: false, followed: true))
        #expect(f.following == nil)
    }

    @Test func aSecondTouchDuringADragIsIgnoredByIdentity() {
        var f = TouchFollower()
        _ = f.began(contact(1, 10, 10))
        _ = f.moved(contact(1, 80, 10, at: 0.1))
        // The second touch lands, moves and lifts: none of it reaches the drawing.
        #expect(f.began(contact(2, 300, 300, at: 0.2)).isEmpty)
        #expect(f.moved(contact(2, 400, 300, at: 0.3)).isEmpty)
        #expect(f.ended(2, at: CGPoint(x: 400, y: 300)).events.isEmpty)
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
        #expect(f.ended(1, at: CGPoint(x: 260, y: 700)) == ([], TouchContact(radius: 60, pencil: false, followed: false)))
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
        #expect(f.ended(1, at: CGPoint(x: 300, y: 701)).contact == TouchContact(radius: 55, pencil: false, followed: true))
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
}
