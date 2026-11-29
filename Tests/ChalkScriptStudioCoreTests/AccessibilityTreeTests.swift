import AppKit
import ChalkScript
import Foundation
import SwiftUI
import Testing
@testable import ChalkScriptStudioCore

/// What a screen reader is given by the studio's views, read in the test's own process from views
/// hosted in a window that is never shown (EXP-14). Nothing is taken from the screen: no window is
/// ordered in, the process is never made active, and no pointer or key is used, so these run
/// within `swift test` while the Mac is in use. They read roles, labels, values, value
/// descriptions, identifiers and the actions an element allows, and call those actions; they do
/// not hear VoiceOver, and they do not read the Studio's own window, which the UI tests in
/// `Studio/UITests/` drive.
@MainActor
@Suite(.serialized)
struct AccessibilityTreeTests {
    // MARK: the clock's short hand

    /// The model on the clock's fixture in do it with me, at the step in which the short hand is
    /// turned, with the step waiting for the learner.
    func atTheShortHand(_ project: TemporaryProject) throws -> (StudioModel, GuidedPlayer) {
        let model = try openModel(project)
        model.select("clock-oclock-half-past")
        model.setPart(.doWithMe)
        let guided = try #require(model.guided)
        guided.jump(toStep: 3)
        try run(guided, until: { $0.readsMarks && $0.handle != nil })
        return (model, guided)
    }

    @Test func theShortHandIsASliderNamedAndValuedByTheStep() throws {
        let project = try TemporaryProject(examples: [MarkDragTests.clock])
        let (_, guided) = try atTheShortHand(project)
        let hosted = Hosted(GuidedView(player: guided, dotsJump: true), size: CGSize(width: 600, height: 700))

        let handle = try #require(hosted.element("explain.handle"))
        #expect(handle.role == "AXSlider")
        #expect(handle.label == "the short hand")
        // The step's value is the description, which VoiceOver speaks in place of the slider's number.
        #expect(handle.valueDescription == "pointing to the twelve")
        #expect(handle.allowed == ["increment", "decrement", "press"])
        // VoiceOver does not decrement a slider at its least value, nor increment one at its
        // greatest, so the slider's own number stands between them.
        let (least, value, greatest) = (try #require(handle.number("accessibilityMinValue")),
            try #require(handle.number("accessibilityValue")), try #require(handle.number("accessibilityMaxValue")))
        #expect(least < value && value < greatest, "\(least) \(value) \(greatest)")
        // The picture gives way to the handle.
        #expect(hosted.element("explain.drawing") == nil)
        #expect(hosted.element("explain.caption")?.text == "Turn the short hand round to the 3.")
        hosted.expectNothingTaken()
    }

    @Test func theShortHandsActionsMoveAndCheckIt() throws {
        let project = try TemporaryProject(examples: [MarkDragTests.clock])
        let (_, guided) = try atTheShortHand(project)
        let hosted = Hosted(GuidedView(player: guided, dotsJump: true), size: CGSize(width: 600, height: 700))

        try #require(hosted.element("explain.handle")).perform("increment")
        #expect(guided.handle?.value == "pointing to the one")
        #expect(hosted.element("explain.handle")?.valueDescription == "pointing to the one")

        try #require(hosted.element("explain.handle")).perform("decrement")
        try #require(hosted.element("explain.handle")).perform("decrement")
        #expect(guided.handle?.value == "pointing to the eleven")

        // Checked at the 11, short of the 3, it is a miss: the step stays open with a note.
        try #require(hosted.element("explain.handle")).perform("press")
        try run(guided, until: { $0.note != nil })
        #expect(guided.phase == .doing(3))
        #expect(hosted.element("explain.handle") != nil)

        // Four places on is the 3, and checking it there ends the step.
        for _ in 0..<4 { try #require(hosted.element("explain.handle")).perform("increment") }
        #expect(guided.handle?.value == "pointing to the three")
        try #require(hosted.element("explain.handle")).perform("press")
        try run(guided, until: { $0.phase != .doing(3) })
        hosted.settle()
        #expect(hosted.element("explain.handle") == nil, "\(String(describing: hosted.element("explain.handle"))) \(guided.phase)")
        hosted.expectNothingTaken()
    }

    // MARK: the options bar

    /// The options bar of subtraction in do it with me, in a window wide enough for one row.
    func optionsBar(_ project: TemporaryProject, document name: String = "subtraction") throws -> (StudioModel, Hosted) {
        let model = try openModel(project)
        model.select(name)
        model.setPart(.doWithMe)
        let shown = try #require(model.selected)
        let bar = OptionsBar(model: model, document: shown, arrangement: .constant(.automatic), appearance: .constant(.light))
        return (model, Hosted(bar, size: CGSize(width: 1400, height: 120)))
    }

    /// The roles of the controls a screen reader stops at, each of which needs a name of its own.
    static let controlRoles: Set<String> = [
        "AXPopUpButton", "AXMenuButton", "AXRadioGroup", "AXRadioButton", "AXCheckBox", "AXTextField", "AXIncrementor", "AXButton",
    ]

    @Test func everyControlOfTheOptionsBarHasAName() throws {
        let project = try TemporaryProject()
        let (_, hosted) = try optionsBar(project)
        // The stepper's own arrows are named by the system, by the stepper.
        let controls = hosted.elements.filter { Self.controlRoles.contains($0.role) && $0.className != "NSAccessibilityStepperArrowButton" }
        #expect(controls.count > 20)
        for control in controls {
            #expect(!control.name.isEmpty, "a control without a name: \(control)")
        }
        let named = Dictionary(controls.map { ($0.role + " " + $0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for name in ["AXRadioGroup Part", "AXRadioGroup Playback", "AXRadioGroup Preview (not saved)", "AXRadioGroup Appearance",
                     "AXMenuButton Samples", "AXCheckBox Reduce Motion", "AXCheckBox Speak lines",
                     "AXTextField a", "AXIncrementor a", "AXTextField b", "AXIncrementor b"] {
            #expect(named[name] != nil, "no \(name)")
        }
        hosted.expectNothingTaken()
    }

    /// The pop-up menus carry their own names, beside the text shown next to them, and the value
    /// chosen.
    @Test func thePopUpMenusOfTheOptionsBarAreNamed() throws {
        let project = try TemporaryProject()
        let (model, hosted) = try optionsBar(project)
        let menus = hosted.elements.filter { $0.role == "AXPopUpButton" }
        #expect(menus.map(\.label) == ["Learner does", "Wording", "App arrangement"])
        #expect(menus.map(\.text) == ["Every step", "everyday", "Automatic"])

        model.setLearnerSteps(.fading(visit: 1))
        hosted.settle()
        #expect(hosted.elements.first { $0.label == "Learner does" }?.text == "Fading, visit 1")
    }

    @Test func theLanguageMenuIsNamedWhereThereIsMoreThanOneLanguage() throws {
        let project = try TemporaryProject()
        // A copy of subtraction whose wording is given in a second locale as well.
        let data = try Data(contentsOf: project.url("subtraction"))
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var wording = try #require(json["wording"] as? [String: Any])
        wording["fr-FR"] = wording["en-US"]
        json["wording"] = wording
        json["id"] = "two-languages"
        try JSONSerialization.data(withJSONObject: json).write(to: project.url("two-languages"))

        let (_, hosted) = try optionsBar(project, document: "two-languages")
        let menus = hosted.elements.filter { $0.role == "AXPopUpButton" }
        #expect(menus.contains { $0.label == "Language" && $0.text == "en-US" }, "\(menus)")
        #expect(menus.allSatisfy { !$0.name.isEmpty }, "\(menus)")
    }

    // MARK: running the player

    /// Runs the player's clock, a frame at a time, until `holds` is true of it.
    func run(_ guided: GuidedPlayer, until holds: (GuidedPlayer) -> Bool, limit: Int = 6000) throws {
        var frames = 0
        while !holds(guided), frames < limit {
            guided.advance(by: 1.0 / 60)
            // The stand-in voice finishes a line on the main run loop.
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            frames += 1
        }
        try #require(holds(guided), "the player did not get there in \(limit) frames; phase \(guided.phase)")
    }
}

/// A view hosted in a borderless window that is never ordered in, with SwiftUI's accessibility
/// turned on for the process, as an assistive app turns it on by asking for it.
@MainActor
final class Hosted {
    let window: NSWindow
    let host: NSView

    init(_ view: some View, size: CGSize) {
        Self.turnOnAccessibility()
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        settle()
    }

    deinit { MainActor.assumeIsolated { window.close() } }

    /// SwiftUI builds its accessibility elements once an assistive app asks for them, which it
    /// does through these attributes of the application; without them the hosting view has none.
    static func turnOnAccessibility() {
        let app = NSApplication.shared
        app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXManualAccessibility"))
        app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        NotificationCenter.default.post(name: NSNotification.Name("NSApplicationDidChangeAccessibilityEnhancedUserInterfaceNotification"), object: app)
    }

    /// Lets the view update and its elements be made again.
    func settle() {
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            _ = host.accessibilityChildren()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// Every element under the hosting view, depth first.
    var elements: [AXRead] {
        var out: [AXRead] = []
        func walk(_ e: Any, _ depth: Int) {
            guard let o = e as? NSObject, depth < 40 else { return }
            if depth > 0 { out.append(AXRead(o)) }
            for k in (o.responds(to: Selector(("accessibilityChildren"))) ? o.value(forKey: "accessibilityChildren") as? [Any] : nil) ?? [] {
                walk(k, depth + 1)
            }
        }
        walk(host, 0)
        return out
    }

    func element(_ identifier: String) -> AXRead? { elements.first { $0.identifier == identifier } }

    /// No window of the test's process was shown, made key, or brought the process to the front.
    func expectNothingTaken() {
        #expect(!window.isVisible && !window.isKeyWindow)
        #expect(!NSApplication.shared.isActive)
        #expect(NSApplication.shared.windows.allSatisfy { !$0.isVisible })
    }
}

/// One accessibility element as a screen reader is given it.
@MainActor
struct AXRead: @MainActor CustomStringConvertible {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    private func string(_ key: String) -> String? {
        guard object.responds(to: Selector((key))) else { return nil }
        switch object.value(forKey: key) {
        case let text as String: return text
        case let text as NSAttributedString: return text.string
        case let other?: return "\(other)"
        case nil: return nil
        }
    }

    var className: String { String(describing: type(of: object)) }
    var role: String { string("accessibilityRole") ?? "" }
    var label: String? { string("accessibilityLabel") }
    var title: String? { string("accessibilityTitle") }
    var identifier: String? { string("accessibilityIdentifier") }
    var valueDescription: String? { string("accessibilityValueDescription") }
    /// The value, which for a static text or a pop-up button is the text it shows.
    var text: String? { string("accessibilityValue") }
    /// The name a screen reader speaks: the label, or else the title.
    var name: String { [label, title].compactMap { $0 }.first { !$0.isEmpty } ?? "" }

    /// A number the element gives, such as a slider's value and its least and greatest values.
    func number(_ key: String) -> Double? {
        guard object.responds(to: Selector((key))) else { return nil }
        switch object.value(forKey: key) {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }

    /// The actions it takes, of increment, decrement and press.
    var allowed: [String] {
        guard object.responds(to: Selector(("isAccessibilitySelectorAllowed:"))) else { return [] }
        typealias Allowed = @convention(c) (AnyObject, Selector, Selector) -> Bool
        let selector = Selector(("isAccessibilitySelectorAllowed:"))
        let imp = unsafeBitCast(object.method(for: selector), to: Allowed.self)
        return ["increment", "decrement", "press"].filter { imp(object, selector, Self.selector($0)) }
    }

    /// Calls the action, as a screen reader does.
    func perform(_ action: String) {
        _ = object.perform(Self.selector(action))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    private static func selector(_ action: String) -> Selector {
        Selector(("accessibilityPerform" + action.prefix(1).uppercased() + action.dropFirst()))
    }

    var description: String {
        "\(className) \(role) label \(label ?? "nil") title \(title ?? "nil") value \(text ?? "nil") id \(identifier ?? "nil")"
    }
}
