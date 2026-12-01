import XCTest

/// The Studio driven through the accessibility tree, as XCUITest drives it: a copy built under its
/// own bundle identifier (`run.sh`), on a project folder made for the run, with the lines not
/// spoken. The pointer is moved and clicked by the system, so the copy is in front while a test
/// runs and the Mac must be free and unlocked. Each test prints what it measured and keeps
/// pictures of the window in the result bundle. What can be read without the screen is checked
/// in `swift test` instead (`AccessibilityTreeTests`).
final class StudioUITests: XCTestCase {
    private var app: XCUIApplication!
    /// The run's folder, made by `run.sh`, with a project folder for each test.
    private var run: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["STUDIO_UITEST_RUN"] ?? NSTemporaryDirectory())
    }

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() {
        app.terminate()
    }

    /// Launches the copy on the project folder `folder` of the run, with a socket of its own.
    private func launch(_ folder: String, _ arguments: [String] = []) {
        app.launchArguments = [
            "-StudioProjectFolder", run.appendingPathComponent(folder).path,
            "-StudioSocketPath", run.appendingPathComponent("\(folder).sock").path,
            "-StudioSpeakLines", "NO",
            "-ApplePersistenceIgnoreState", "YES",
        ] + arguments
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    // MARK: what a test reads and keeps

    /// What a test measured, in the log, where `run.sh` finds it. The runner is sandboxed and may
    /// not write files.
    private func measure(_ text: String) {
        print("STUDIO-MEASURE [\(name)] \(text)")
    }

    /// A picture of the window, kept in the result bundle; `run.sh` saves it beside the log.
    private func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var handle: XCUIElement { element("explain.handle") }
    private var caption: XCUIElement { element("explain.caption") }
    private var note: XCUIElement { element("explain.note") }

    /// The text of a static text, which on the Mac is its value.
    private func text(_ element: XCUIElement) -> String { (element.value as? String) ?? element.label }

    /// Waits until `element`'s value is one for which `holds` is true.
    private func wait(_ element: XCUIElement, timeout: TimeInterval = 30, until holds: @escaping (String) -> Bool) -> Bool {
        let predicate = NSPredicate { object, _ in holds(((object as? XCUIElement)?.value as? String) ?? "") }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    private func waitForText(_ element: XCUIElement, timeout: TimeInterval = 30, until holds: @escaping (String) -> Bool) -> Bool {
        let predicate = NSPredicate { [unowned self] object, _ in
            guard let e = object as? XCUIElement, e.exists else { return false }
            return holds(self.text(e))
        }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    /// Plays step `index` of do it with me from its dot, which in the Studio is a control.
    private func playStep(_ index: Int) {
        let dot = app.buttons["explain.dot.\(index)"]
        XCTAssertTrue(dot.waitForExistence(timeout: 20), "no dot \(index)")
        dot.click()
    }

    // MARK: the clock's short hand

    /// The point `radius` drawing units from the middle of the clock's face at `degrees` clockwise
    /// from the 12, in `area`. The 880 by 800 drawing is framed in the square preview, so it is
    /// 880 units on its longer side, and is fitted to the area and centred in it.
    private func onFace(_ area: XCUIElement, _ degrees: Double, _ radius: Double) -> XCUICoordinate {
        let frame = area.frame
        let scale = min(frame.width, frame.height) / 880
        let dx = radius * scale * sin(degrees * .pi / 180)
        let dy = -radius * scale * cos(degrees * .pi / 180)
        return area.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: dx, dy: dy))
    }

    /// Starts do it with me on the clock at the step in which the short hand is turned.
    private func reachTheShortHand() {
        launch("clock", ["-StudioPart", "doWithMe"])
        playStep(3)
        XCTAssertTrue(handle.waitForExistence(timeout: 30), "the short hand's step did not open")
    }

    /// What a screen reader is given for the short hand (EXP-14), as XCUITest reads it in the
    /// Studio's own window.
    func testAScreenReaderIsGivenTheShortHand() throws {
        reachTheShortHand()
        picture("clock-short-hand")
        measure("handle: type \(handle.elementType.rawValue) label \"\(handle.label)\" value \"\(handle.value ?? "")\" title \"\(handle.title)\" frame \(handle.frame) hittable \(handle.isHittable) enabled \(handle.isEnabled)")
        if let snapshot = try? handle.snapshot() {
            measure("handle snapshot: \(snapshot.dictionaryRepresentation)")
        }
        measure("drawing exists \(element("explain.drawing").exists)")
        let pane = app.windows.firstMatch
        measure("window tree:\n\(pane.debugDescription)")
        // A slider, which VoiceOver adjusts; a button it would only press.
        XCTAssertEqual(handle.elementType, .slider)
        XCTAssertEqual(handle.label, "the short hand")
        // XCUITest cannot adjust it: it moves a slider by dragging it, for which it reads the
        // slider's orientation, which this one does not give.
    }

    /// XCTest's accessibility audit of the window at the short hand's step, the audit that
    /// Accessibility Inspector makes. Its issues are printed and do not fail the test.
    func testTheAuditOfTheShortHandsStep() throws {
        reachTheShortHand()
        var count = 0
        try app.performAccessibilityAudit(for: .all) { issue in
            count += 1
            let element = issue.element.map { "\($0.elementType.rawValue) id '\($0.identifier)' label '\($0.label)'" } ?? "none"
            self.measure("audit: \(issue.auditType.rawValue) \(issue.compactDescription) | \(issue.detailedDescription) | element \(element)")
            return true
        }
        measure("audit issues: \(count)")
    }

    /// The short hand dragged round to the hour the line asks for, with the mouse.
    func testTheMouseTurnsTheShortHandToTheHour() throws {
        reachTheShortHand()
        let line = text(caption)
        let hour = try XCTUnwrap(Int(line.split(whereSeparator: { !$0.isNumber }).last ?? ""), "no hour in: \(line)")
        measure("line: \(line)")
        // The step takes the mouse once its instruction has been shown.
        sleep(2)
        let area = handle
        var from = 0.0
        let to = Double(hour % 12) * 30
        while from < to {
            let next = min(to, from + 90)
            onFace(area, from, 110).click(forDuration: 0.3, thenDragTo: onFace(area, next, 110), withVelocity: .slow, thenHoldForDuration: 0.3)
            from = next
            if from < to { sleep(2) }
        }
        let ended = handle.waitForNonExistence(timeout: 15)
        picture("clock-short-hand-turned")
        measure("after the drag: handle exists \(handle.exists) line: \(text(caption))")
        XCTAssertTrue(ended, "the hand let go at the \(hour) did not end the step")
    }

    // MARK: subtraction

    /// Do it with me on subtraction (10 - 1, the first sample) at the step in which a ten is
    /// traded, the third of its five: a click on the drawing is a tap, which the step answers with
    /// a hint, and a line drawn through the ten trades it.
    func testSubtractionTakesAWrongMarkAndThenAStroke() throws {
        launch("subtraction", ["-StudioPart", "doWithMe"])
        playStep(2)
        let showMe = app.buttons["explain.showMe"]
        XCTAssertTrue(showMe.waitForExistence(timeout: 20), "the trade step did not wait for a mark")
        // Marks made while the instruction is said are ignored (EXP-14); unspoken, it is shown
        // for about the time it would take to say.
        sleep(5)
        let drawing = element("explain.drawing")
        picture("subtraction-trade")
        measure("drawing frame \(drawing.frame) line: \(text(caption))")

        // The picture is the Square preview (1.1 wide to 1 high), scaled to fit the drawing and
        // centred in it, as the clock's test places the face. Its size comes from the drawing's
        // frame, so the height of the window's text, which sets the frame, does not move a point.
        // In this step the ten is from 0.25 to 0.31 of the picture's width and from 0.33 to 0.94
        // of its height, as a picture of the window shows it.
        let frame = drawing.frame
        let height = min(frame.height, frame.width / 1.1)
        let box = CGSize(width: height * 1.1, height: height)
        let origin = drawing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -box.width / 2, dy: -box.height / 2))
        measure("picture \(box)")
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { origin.withOffset(CGVector(dx: x * box.width, dy: y * box.height)) }

        // A tap where there is nothing, at the top right of the picture, is answered under the line.
        at(0.9, 0.15).click()
        let hinted = waitForText(note, timeout: 10) { $0 == "Draw a line through a ten to break it." }
        picture("subtraction-tap")
        measure("after a tap: line: \(text(caption)) note: \(note.exists ? text(note) : "none")")
        XCTAssertTrue(hinted, "no hint after a tap")

        // A line through the ten, across it.
        at(0.15, 0.6).click(forDuration: 0.1, thenDragTo: at(0.42, 0.66), withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(waitForText(caption, timeout: 10) { $0.contains("enough") }, "the line did not trade the ten: \(text(caption))")
        measure("after the stroke: \(text(caption))")
        picture("subtraction-traded")
    }

    // MARK: What if?

    /// What if? chosen in the Part control (EXP-15), on the comparison tape with Maya's 34 shells
    /// and Leo's 52: the part opens with the steps done, the end of Maya's bar is dragged to the
    /// end of Leo's, which meets the first goal, and Show me meets the second.
    func testThePartControlOpensWhatIfAndTheBarIsDragged() throws {
        launch("tape")
        let part = app.radioGroups.matching(NSPredicate(format: "label == %@", "Part")).firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 20), "no Part control")
        let whatIf = part.radioButtons["What if?"]
        XCTAssertTrue(whatIf.waitForExistence(timeout: 20), "the Part control does not offer What if?")
        measure("parts: \(part.radioButtons.allElementsBoundByIndex.map(\.label)) frame \(part.frame)")
        picture("what-if-offered")
        whatIf.click()

        // The handle is offered once the opening has played and the first goal's line has been shown.
        XCTAssertTrue(handle.waitForExistence(timeout: 30), "What if? did not open a goal")
        XCTAssertEqual(whatIf.value as? Int, 1, "What if? is not the part shown as chosen")
        XCTAssertEqual(text(caption), "Drag the end of Maya's bar. Make it just as long as Leo's.")
        XCTAssertEqual(handle.label, "the end of Maya's bar")
        measure("handle: label \"\(handle.label)\" value \"\(handle.value ?? "")\" frame \(handle.frame)")
        measure("dots in What if?: \(app.buttons["explain.dot.0"].exists)")
        sleep(1)
        picture("what-if-open")

        // The picture is 1000 units wide and 560 high, centred in the drawing and as wide as the
        // Square preview there. In What if? a shell is 620 / 99 units, the bars begin at 200 and
        // Maya's bar is 179 down.
        let frame = handle.frame
        let scale = min(frame.width, frame.height * 1.1) / 1000
        let middle = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        func end(shells: Double) -> XCUICoordinate {
            middle.withOffset(CGVector(dx: (200 + shells * 620 / 99 - 500) * scale, dy: (179 - 280) * scale))
        }
        end(shells: 34).click(forDuration: 0.3, thenDragTo: end(shells: 52), withVelocity: .slow, thenHoldForDuration: 0.3)
        let met = waitForText(caption, timeout: 10) { $0.hasPrefix("Same length!") }
        picture("what-if-dragged")
        measure("after the drag: line: \(text(caption))")
        XCTAssertTrue(met, "the bar dragged to Leo's 52 did not meet the goal: \(text(caption))")

        // The second goal opens by itself, and Show me meets it.
        XCTAssertTrue(waitForText(caption, timeout: 15) { $0 == "Now make the dashed part exactly 10." }, "no second goal: \(text(caption))")
        let showMe = app.buttons["explain.showMe"]
        XCTAssertTrue(showMe.waitForExistence(timeout: 10), "no Show me in What if?")
        showMe.click()
        XCTAssertTrue(waitForText(caption, timeout: 15) { $0.hasPrefix("Maya has 10") }, "Show me did not meet the second goal: \(text(caption))")
        picture("what-if-shown")

        // Watch returns the window to the studio's own player.
        part.radioButtons["Watch"].click()
        XCTAssertTrue(app.buttons["explain.dot.0"].waitForExistence(timeout: 10), "Watch did not return to the watched part")
    }

    // MARK: the Learner does menu

    /// Fading, visit 1 has the learner do the last step alone: the trade step is then watched, so
    /// it does not wait for a mark.
    func testTheLearnerDoesMenuChoosesTheStepsDone() throws {
        launch("subtraction", ["-StudioPart", "doWithMe"])
        let menu = app.popUpButtons.matching(NSPredicate(format: "label == %@", "Learner does")).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "no Learner does menu")
        measure("menu value before: \(menu.value ?? "")")
        menu.click()
        let item = app.menuItems["Fading, visit 1"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        picture("learner-does-open")
        item.click()
        XCTAssertTrue(wait(menu, timeout: 5) { $0 == "Fading, visit 1" }, "menu: \(menu.value ?? "")")
        playStep(2)
        XCTAssertFalse(app.buttons["explain.showMe"].waitForExistence(timeout: 6), "the trade step waits for a mark on visit 1")
        picture("learner-does-visit-1")
    }
}
