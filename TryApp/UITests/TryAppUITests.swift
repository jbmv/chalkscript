import XCTest

/// The app driven in the simulator with the lines not spoken. A simulated touch is one small
/// contact, so these tests show that the drawing's touch layer reads a drag and that a screen
/// reader is given the handle; they say nothing of a hand.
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
        app.buttons["try.close"].tap()
        XCTAssertTrue(app.buttons["try.open"].waitForExistence(timeout: 5))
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
}
