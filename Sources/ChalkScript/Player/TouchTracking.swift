import SwiftUI

/// The limits by which a finger on the drawing is told from a hand resting on it (EXP-17).
public struct TouchRules: Equatable, Sendable {
    /// The largest radius of contact read as a finger, in points. A larger contact is taken for
    /// a palm or the side of a hand and is never followed. A Pencil is followed whatever its size.
    ///
    /// The default is set so that a finger is not turned away, at the cost of following a small
    /// hand: published readings of `UITouch.majorRadius` on an iPad put a fingertip at 12 to 31, a
    /// finger laid flat at 51 to 64 with a tolerance of 6, and a hand at 115 and over. It has not
    /// been measured against a child's hand.
    public var fingertip: Double
    /// How far a touch may move from where it began and still be at rest, in points.
    public var rest: Double
    /// How long a touch at rest is down before a new touch is followed in its place, in seconds.
    public var restTime: Double

    public init(fingertip: Double = 90, rest: Double = 10, restTime: Double = 0.3) {
        self.fingertip = fingertip
        self.rest = rest
        self.restTime = restTime
    }
}

/// One contact on the drawing as it ended, for an app that measures hands.
public struct TouchContact: Equatable, Sendable {
    /// What became of a contact.
    public enum Outcome: Equatable, Sendable {
        /// Followed until it lifted.
        case followed
        /// Never followed: it landed larger than `TouchRules.fingertip`.
        case tooLarge
        /// Never followed: another touch was being followed when it landed.
        case second
        /// Followed and let go: it grew past `TouchRules.fingertip` before it moved.
        case grew
        /// Followed and let go: it was at rest when a new touch landed.
        case gaveWay
    }

    /// The radius of contact it landed with, in points.
    public var landed: Double
    /// The largest radius of contact it had, in points.
    public var radius: Double
    public var pencil: Bool
    public var outcome: Outcome

    /// Whether the drawing followed it at any time.
    public var followed: Bool { outcome != .tooLarge && outcome != .second }
}

/// Chooses the one touch the drawing follows from all that are on it, by identity.
///
/// The first fingertip or Pencil down is followed until it lifts, and a touch that lands
/// meanwhile is ignored for as long as it is down. Two cases are a hand at rest and not a finger:
/// a contact larger than `TouchRules.fingertip` is never followed, and a followed touch that has
/// stayed in place for `TouchRules.restTime` gives way to a new touch, so a palm that reached the
/// drawing first does not keep the finger from it.
struct TouchFollower {
    enum Event: Equatable {
        case began(CGPoint)
        case moved(CGPoint)
        case ended(CGPoint)
        /// The followed touch is let go without being lifted.
        case cancelled
    }

    struct Contact {
        var id: Int
        var point: CGPoint
        /// The radius of contact, in points.
        var radius: Double
        var pencil = false
        /// When it was read, in seconds on any one clock.
        var time: Double
    }

    private struct Followed {
        var id: Int
        var origin: CGPoint
        var began: Double
        var pencil: Bool
        var landed: Double
        var largest: Double
        var moved = false

        func contact(_ outcome: TouchContact.Outcome) -> TouchContact {
            TouchContact(landed: landed, radius: largest, pencil: pencil, outcome: outcome)
        }
    }

    var rules = TouchRules()
    private var followed: Followed?
    /// The touches that are down and not followed, each with the largest radius it has had and
    /// why it is not followed.
    private var others: [Int: TouchContact] = [:]

    init(rules: TouchRules = TouchRules()) {
        self.rules = rules
    }

    /// The touch followed now.
    var following: Int? { followed?.id }

    mutating func began(_ c: Contact) -> [Event] {
        guard c.pencil || c.radius <= rules.fingertip else {
            others[c.id] = TouchContact(landed: c.radius, radius: c.radius, pencil: c.pencil, outcome: .tooLarge)
            return []
        }
        guard let f = followed else {
            follow(c)
            return [.began(c.point)]
        }
        if !f.moved, !f.pencil, c.time - f.began >= rules.restTime {
            others[f.id] = f.contact(.gaveWay)
            follow(c)
            return [.cancelled, .began(c.point)]
        }
        others[c.id] = TouchContact(landed: c.radius, radius: c.radius, pencil: c.pencil, outcome: .second)
        return []
    }

    mutating func moved(_ c: Contact) -> [Event] {
        guard var f = followed, f.id == c.id else {
            if let o = others[c.id] { others[c.id]?.radius = max(o.radius, c.radius) }
            return []
        }
        f.largest = max(f.largest, c.radius)
        if !f.moved, hypot(c.point.x - f.origin.x, c.point.y - f.origin.y) > rules.rest { f.moved = true }
        // A hand that comes down edge first is small when it lands and grows where it lies. A
        // finger that flattens while it drags has moved, and is kept.
        if !f.moved, !f.pencil, c.radius > rules.fingertip {
            followed = nil
            others[f.id] = f.contact(.grew)
            return [.cancelled]
        }
        followed = f
        return [.moved(c.point)]
    }

    /// The touch `id` lifts at `point`. The contact is what an app that measures hands is told.
    mutating func ended(_ id: Int, at point: CGPoint) -> (events: [Event], contact: TouchContact?) {
        if let f = followed, f.id == id {
            followed = nil
            return ([.ended(point)], f.contact(.followed))
        }
        return ([], others.removeValue(forKey: id))
    }

    /// The system took the touch `id` away.
    mutating func cancelled(_ id: Int) -> [Event] {
        guard followed?.id == id else {
            others[id] = nil
            return []
        }
        followed = nil
        return [.cancelled]
    }

    private mutating func follow(_ c: Contact) {
        followed = Followed(id: c.id, origin: c.point, began: c.time, pencil: c.pencil, landed: c.radius, largest: c.radius)
    }
}

#if os(iOS)
import UIKit

/// A clear layer over the drawing that reads every touch on it with its identity and its size of
/// contact, which SwiftUI's gestures do not give, and passes on the one `TouchFollower` follows.
/// Points are in the layer's own space, which is the drawing area's.
struct TouchSurface: UIViewRepresentable {
    var rules: TouchRules
    var onContact: (@MainActor (TouchContact) -> Void)?
    var onEvent: @MainActor (TouchFollower.Event) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        // The drawing is one accessibility element of SwiftUI's; this layer adds none.
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.follower.rules = rules
        view.onContact = onContact
        view.onEvent = onEvent
    }
}

final class TouchView: UIView {
    var follower = TouchFollower()
    var onContact: (@MainActor (TouchContact) -> Void)?
    var onEvent: (@MainActor (TouchFollower.Event) -> Void)?

    private func contact(_ touch: UITouch) -> TouchFollower.Contact {
        TouchFollower.Contact(
            id: ObjectIdentifier(touch).hashValue, point: touch.location(in: self), radius: Double(touch.majorRadius),
            pencil: touch.type == .pencil, time: touch.timestamp)
    }

    private func send(_ events: [TouchFollower.Event]) {
        for event in events { onEvent?(event) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { send(follower.began(contact(touch))) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { send(follower.moved(contact(touch))) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let c = contact(touch)
            // The last size of contact is read before the lift is.
            send(follower.moved(c).filter { $0 == .cancelled })
            let (events, measured) = follower.ended(c.id, at: c.point)
            send(events)
            if let measured { onContact?(measured) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { send(follower.cancelled(ObjectIdentifier(touch).hashValue)) }
    }
}
#endif
