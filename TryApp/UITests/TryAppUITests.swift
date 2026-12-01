import XCTest

/// The app driven in the simulator with the lines not spoken. A simulated touch is one small
/// contact, so these tests show that the drawing's touch layer reads a drag, that a screen
/// reader is given the handle, and that an adult gets around; they say nothing of a hand.
///
/// With `TRY_PICTURES` set in the test runner's environment to a folder, each test writes
/// pictures of the screen there.
final class TryAppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: [String] = []) {
        app.launchArguments = ["-TrySpeakLines", "NO"] + arguments
        app.launch()
    }

    private func picture(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["TRY_PICTURES"] else { return }
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    private var drawing: XCUIElement { app.descendants(matching: .any)["explain.drawing"] }
    private var handle: XCUIElement { app.descendants(matching: .any)["explain.handle"] }
    private var primary: XCUIElement { app.buttons["explain.primary"] }
    private var caption: XCUIElement { app.staticTexts["explain.caption"] }

    /// Waits until `element`'s value is one for which `holds` is true.
    private func wait(_ element: XCUIElement, timeout: TimeInterval = 60, until holds: @escaping (String) -> Bool) -> Bool {
        let predicate = NSPredicate { object, _ in holds(((object as? XCUIElement)?.value as? String) ?? "") }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    /// The point `radius` drawing units from the middle of the clock's face at `degrees` clockwise
    /// from the 12. The face is in the middle of the 880 by 800 drawing, which is fitted to its area.
    private func onFace(_ degrees: Double, _ radius: Double) -> XCUICoordinate {
        let frame = drawing.frame
        let scale = min(frame.width / 880, frame.height / 800)
        let dx = radius * scale * sin(degrees * .pi / 180)
        let dy = -radius * scale * cos(degrees * .pi / 180)
        return drawing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: dx, dy: dy))
    }

    /// Starts do it with me on the clock and waits for the step in which the short hand is turned.
    private func reachTheShortHand() {
        launch(["-TryOpen", "clock-oclock-half-past", "-TryPart", "doWithMe", "-TryShowContacts", "YES"])
        XCTAssertTrue(primary.waitForExistence(timeout: 20))
        primary.tap()
        let opened = wait(handle) { $0.hasPrefix("pointing to") }
        if !opened {
            picture("failed-step-did-not-open")
            print("TRY-MEASURE handle exists: \(handle.exists) caption: \(caption.label)")
        }
        XCTAssertTrue(opened, "the short hand's step did not open")
        // The step reads touches once its instruction has been said.
        sleep(4)
    }

    func testTheHomeScreenListsTheDocumentsAndOpensTheClock() {
        launch()
        let clock = app.buttons["try.entry.clock-oclock-half-past"]
        XCTAssertTrue(clock.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["try.entry.subtraction"].exists)
        XCTAssertTrue(app.buttons["try.entry.equal-groups"].exists)
        XCTAssertTrue(app.buttons["try.open"].exists)
        picture("01-home")
        clock.tap()
        XCTAssertTrue(primary.waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["try.title"].label, "O'clock and half past")
        picture("02-clock-before-watch")
        primary.tap()
        sleep(6)
        picture("03-clock-watching")
    }

    private var state: XCUIElement { app.descendants(matching: .any)["explain.debug.state"] }

    /// What an adult does to get around, each without the hold that guards the options: the part
    /// from the bar's menu, a step from its dot, Again, starting over, and back to the list.
    func testAnAdultGetsToTheShortHandByItsDotUsesAgainStartsOverAndGoesBack() {
        launch(["-TryOpen", "clock-oclock-half-past", "-TryDebugState", "YES"])
        XCTAssertTrue(primary.waitForExistence(timeout: 20))
        picture("07-bar")
        app.buttons["try.part"].tap()
        let doWithMe = app.buttons["try.part.doWithMe"]
        XCTAssertTrue(doWithMe.waitForExistence(timeout: 5))
        picture("08-part-menu")
        doWithMe.tap()
        XCTAssertTrue(wait(state, timeout: 10) { $0.contains("doWithMe") }, "the menu did not start do it with me: \(state.value ?? "")")

        // The fourth dot is the step in which the short hand is turned.
        let dot = app.buttons["explain.dot.3"]
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        dot.tap()
        XCTAssertTrue(wait(handle, timeout: 20) { $0.hasPrefix("pointing to") }, "the dot did not open the short hand's step")
        XCTAssertTrue(wait(state, timeout: 20) { $0.contains("doing:3") }, "state: \(state.value ?? "")")
        picture("09-short-hand-by-its-dot")

        // Again says the step's instruction again, during which the step is listening.
        app.buttons["explain.again"].tap()
        XCTAssertTrue(wait(state, timeout: 5) { $0.contains("listening:3") }, "Again did not start the step again: \(state.value ?? "")")
        picture("10-again")

        app.buttons["try.startOver"].tap()
        XCTAssertTrue(wait(state, timeout: 10) { $0.contains("watch") && $0.contains("ready") }, "state: \(state.value ?? "")")
        picture("11-started-over")

        app.buttons["try.back"].tap()
        XCTAssertTrue(app.buttons["try.open"].waitForExistence(timeout: 5))
        picture("12-back-at-the-list")
    }

    /// Again responds on a watched step once it has played.
    func testAgainReplaysAWatchedStep() {
        launch(["-TryOpen", "clock-oclock-half-past", "-TryDebugState", "YES"])
        XCTAssertTrue(primary.waitForExistence(timeout: 20))
        primary.tap()
        XCTAssertTrue(wait(state, timeout: 60) { $0.contains("paused:0") }, "state: \(state.value ?? "")")
        app.buttons["explain.again"].tap()
        XCTAssertTrue(wait(state, timeout: 5) { $0.contains("playing:0") }, "Again did not replay the step: \(state.value ?? "")")
    }

    /// With the option off the dots are not controls, as on a learner's screen.
    func testTheDotsAreNotControlsWhenTheOptionIsOff() {
        launch(["-TryOpen", "clock-oclock-half-past", "-TryDotsJump", "NO"])
        XCTAssertTrue(primary.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["explain.dot.3"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["explain.dots"].exists)
    }

    func testOptionsOpenWhenHeldAndNotWhenTapped() {
        launch(["-TryOpen", "clock-oclock-half-past"])
        let options = app.descendants(matching: .any)["try.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 20))
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.descendants(matching: .any)["try.learnerSteps"].waitForExistence(timeout: 2), "a tap opened the options")
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.6)
        XCTAssertFalse(app.descendants(matching: .any)["try.learnerSteps"].waitForExistence(timeout: 2), "a short press opened the options")
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 2.2)
        XCTAssertTrue(app.descendants(matching: .any)["try.learnerSteps"].waitForExistence(timeout: 5))
        picture("06-options")
        let dots = app.switches["try.dotsJump"]
        XCTAssertTrue(dots.exists)
        XCTAssertEqual(dots.value as? String, "1", "dots play their step unless it is turned off")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["try.fingertip"].waitForExistence(timeout: 5))
        picture("06b-options-touches")
    }

    func testAScreenReaderIsGivenTheShortHandAsAnElementWithAValue() {
        reachTheShortHand()
        XCTAssertEqual(handle.label, "the short hand")
        XCTAssertEqual(handle.value as? String, "pointing to the twelve")
        print("TRY-MEASURE handle element type raw value: \(handle.elementType.rawValue)")
    }

    func testAFingerTurnsTheShortHandToTheHourAsked() throws {
        reachTheShortHand()
        picture("04-do-it-with-me-short-hand")
        // "Turn the short hand round to the 5.": the hour is the number the line ends with.
        let line = caption.label
        let hour = try XCTUnwrap(Int(line.split(whereSeparator: { !$0.isNumber }).last ?? ""), "no hour in: \(line)")
        // Round the face clockwise in pieces of at most a quarter turn, lifting between them, so
        // that no piece crosses the middle of the face, where a hand is not turned.
        var from = 0.0
        let to = Double(hour % 12) * 30
        while from < to {
            let next = min(to, from + 90)
            onFace(from, 110).press(forDuration: 0.3, thenDragTo: onFace(next, 110), withVelocity: .slow, thenHoldForDuration: 0.3)
            from = next
            if from < to {
                XCTAssertTrue(wait(handle, timeout: 10) { $0.hasPrefix("pointing to") })
                sleep(3)
            }
        }
        // The step is done: the handle is gone, and the readout shows the contact.
        XCTAssertTrue(handle.waitForNonExistence(timeout: 20), "the hand let go at the \(hour) did not end the step")
        let contacts = app.descendants(matching: .any)["try.contacts"]
        print("TRY-MEASURE contacts readout: \(contacts.staticTexts.allElementsBoundByIndex.map { $0.label })")
        picture("05-short-hand-turned")
    }

    /// The hand turned one hour past the hour asked and lifted is a miss: its line is under the caption
    /// as an element a screen reader reaches, and says where the hand points. The announcement that a
    /// screen reader gives it is not read here, for a test cannot turn VoiceOver on; the player's tests
    /// show it is posted (`AnnouncementTests`).
    func testAHandLiftedAtAWrongHourGivesAMissLineAsAnElement() throws {
        reachTheShortHand()
        let line = caption.label
        let hour = try XCTUnwrap(Int(line.split(whereSeparator: { !$0.isNumber }).last ?? ""), "no hour in: \(line)")
        try XCTSkipIf(hour > 10, "no place past the hour asked can be reached from the twelve for the \(hour)")
        // One hour past the hour asked, in pieces of at most 60 degrees, none lifted at the hour asked,
        // where the step would end.
        var from = 0.0
        let to = Double(hour + 1) * 30
        while from < to {
            var next = min(to, from + 60)
            if next == Double(hour) * 30 { next -= 15 }
            onFace(from, 110).press(forDuration: 0.3, thenDragTo: onFace(next, 110), withVelocity: .slow, thenHoldForDuration: 0.3)
            from = next
            if from < to {
                XCTAssertTrue(wait(handle, timeout: 10) { $0.hasPrefix("pointing to") })
                sleep(3)
            }
        }
        let note = app.staticTexts["explain.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 20), "no line was shown for the hand let go at the \(hour + 1)")
        XCTAssertTrue(note.label.hasPrefix("That points to the"), "the line was: \(note.label)")
        picture("07-miss-line")
    }
}
