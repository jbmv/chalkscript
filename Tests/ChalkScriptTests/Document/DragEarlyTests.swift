import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// A drag act with `early` (EXP-14; section 15.9 of the format's reference): the viewer may take hold of the handle and move
// it while the instruction is said, and the value it rests at is judged once the instruction ends. Played through the guided
// player, without a view, on the clock of the studio's fixtures at half past 8 (see DocumentDragTests): the short hand is
// turned to the 8, which is 240 degrees and the value 480.

@MainActor
struct DragEarlyTests {
    static let centre = DocumentDragTests.centre

    /// The clock, with `early` set on the drag of the hour step.
    static func clock(early: Bool? = true) -> JSONValue {
        guard let early else { return ClockFixture.json }
        return ClockFixture.json.setting("/steps/hour/act/early", .bool(early))
    }

    func make(
        early: Bool? = true, json: JSONValue? = nil, screenReader: Bool = false, reduceMotion: Bool = false
    ) throws -> (GuidedPlayer, RecordingVoice) {
        let doc = try #require(read(json ?? Self.clock(early: early)).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let voice = RecordingVoice()
        let player = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: voice, labels: Fixture.guidedLabels, reduceMotion: reduceMotion,
            drivesItself: false)
        player.screenReaderOn = { screenReader }
        player.jump(to: .doWithMe)
        return (player, voice)
    }

    func at(_ degrees: Double, _ radius: Double = 110) -> CGPoint {
        CGPoint(x: Self.centre.x + radius * sin(degrees * .pi / 180), y: Self.centre.y - radius * cos(degrees * .pi / 180))
    }

    /// Runs the clock until step `k` is saying its instruction, which is left unfinished.
    func listen(_ p: GuidedPlayer, _ v: RecordingVoice, to k: Int) {
        if p.phase == .ready { p.primary() }
        var frames = 0
        while !(p.phase == .doing(k) && p.listening), frames < 40_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.phase == .doing(k) && p.listening)
    }

    /// The instruction is heard to its end, and what the step then opens with has played.
    func endLine(_ p: GuidedPlayer, _ v: RecordingVoice) {
        var frames = 0
        while p.listening, frames < 2_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(!p.listening)
    }

    /// Plays on until step `k` is done, finishing each line.
    func finish(_ p: GuidedPlayer, _ v: RecordingVoice, step k: Int) {
        var frames = 0
        while p.phase != .paused(k), frames < 40_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.phase == .paused(k))
    }

    /// Plays out what is playing while the step stays open, finishing each line.
    func quiet(_ p: GuidedPlayer, _ v: RecordingVoice) {
        var frames = 0
        while p.moving || p.voiceBusy || v.busy, frames < 5_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
    }

    func turn(_ p: GuidedPlayer, from: Double, to: Double, lift: Bool = true) {
        p.touchBegan(at: at(from))
        let moves = max(1, Int((abs(to - from) / 6).rounded()))
        for k in 1...moves { p.touchMoved(to: at(from + (to - from) * Double(k) / Double(moves))) }
        if lift { p.touchEnded(at: at(to)) }
    }

    /// The handle's glide to its place of rest is played out, and the line goes on being said.
    func glide(_ p: GuidedPlayer) {
        for _ in 0..<30 { p.advance(by: 1.0 / 60) }
    }

    func angle(_ p: GuidedPlayer) -> Double {
        guard let t = p.scene.element("hourHand")?.transform else { Issue.record("no hourHand in the picture"); return .nan }
        var a = atan2(t.b, t.a) * 180 / .pi
        if a < 0 { a += 360 }
        return a
    }

    func close(_ a: Double, _ b: Double, by: Double = 0.5) -> Bool {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d < -180 { d += 360 }
        if d > 180 { d -= 360 }
        return abs(d) <= by
    }

    // MARK: the key

    @Test func theKeyIsReadAndIsOffByDefault() throws {
        let (p, _) = try make()
        #expect(p.steps.map(\.early) == [false, false, false, true, false, false, false, false])
        let (q, _) = try make(early: nil)
        #expect(q.steps.allSatisfy { !$0.early })
        let (r, _) = try make(early: false)
        #expect(r.steps.allSatisfy { !$0.early })
    }

    @Test func theKeyIsASchemaErrorOnATapOrAStroke() throws {
        let tapped = try JSONValue.parse(Data(
            #"{"format":"chalkscript-explainer","version":"1.0","profile":"open","id":"x","title":"x","sourceLocale":"en-US","sequence":["a"],"steps":{"a":{"say":"a","act":{"input":"tap","targets":"nums","early":true}}}}"#.utf8))
        let r = read(tapped)
        let hit = r.findings.filter { $0.code == .schema && $0.path == "/steps/a/act/early" }
        #expect(hit.count == 1, "\(r.findings.map(\.description).joined(separator: "\n"))")
        #expect(hit.first?.message.contains("early is a key of an act with input \"drag\"") == true)
    }

    @Test func theKeyMustBeATruthValue() {
        let r = read(ClockFixture.json.setting("/steps/hour/act/early", .string("yes")))
        #expect(r.findings.contains { $0.code == .schema && $0.path == "/steps/hour/act/early" }, "\(r.findings.map(\.description))")
    }

    // MARK: a drag made while the instruction is said

    @Test func theHandleMovesWhileTheInstructionIsSaidAndNothingIsJudged() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        #expect(p.handleFreeEarly)
        let lines = v.said.count
        turn(p, from: 0, to: 240)
        glide(p)
        #expect(close(angle(p), 240), "the handle follows the finger and rests at the 8: \(angle(p))")
        #expect(p.listening && p.phase == .doing(3), "the instruction goes on")
        #expect(p.note == nil && v.said.count == lines, "no line is said and nothing is judged")
        #expect(p.misses == 0)
    }

    @Test func aRightValueSetEarlyIsAcknowledgedWhenTheInstructionEnds() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 240)
        glide(p)
        #expect(p.phase == .doing(3) && p.listening, "a right value is not acknowledged while the instruction is said")
        // The instruction is heard to its end, and then the step is done.
        finish(p, v, step: 3)
        #expect(close(angle(p), 240))
        #expect(p.note == nil && !p.showMeUrged)
    }

    @Test func aWrongValueSetEarlyGivesItsMissWhenTheInstructionEnds() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 210)
        #expect(p.note == nil)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note?.display == "That points to the 7. Turn it to the 8.")
        #expect(v.said.last?.display == "That points to the 7. Turn it to the 8.")
        #expect(close(angle(p), 210), "the handle stays where it was let go")
        #expect(p.misses == 1)
    }

    @Test func aValueShortOfTheRightOneSetEarlyGivesItsHint() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 90)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note != nil && p.misses == 0, "a hint is not a miss: \(String(describing: p.note))")
        #expect(p.note?.display == v.said.last?.display)
    }

    @Test func aHandleNeverMovedIsNotJudged() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note == nil && p.misses == 0 && p.readsMarks)
        #expect(v.said.last?.display == p.caption.display || v.said.count > 0)
        let lines = v.said.count
        quiet(p, v)
        #expect(v.said.count == lines, "nothing is said")
    }

    @Test func aTapOnTheHandleOrOnNothingIsIgnoredWhileTheInstructionIsSaid() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        let lines = v.said.count
        p.touchBegan(at: at(0))
        p.touchEnded(at: at(0))
        p.touchBegan(at: CGPoint(x: 40, y: 40))
        p.touchMoved(to: CGPoint(x: 90, y: 90))
        p.touchEnded(at: CGPoint(x: 90, y: 90))
        #expect(close(angle(p), 0) && p.note == nil && v.said.count == lines && p.listening)
        endLine(p, v)
        quiet(p, v)
        #expect(p.note == nil && p.misses == 0, "neither is judged when the line ends")
    }

    @Test func aHandleReturnedToWhereItBeganIsNotJudged() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 210)
        turn(p, from: 210, to: 0)
        glide(p)
        #expect(close(angle(p), 0))
        endLine(p, v)
        quiet(p, v)
        #expect(p.note == nil && p.misses == 0 && p.phase == .doing(3))
    }

    @Test func aHandleStillHeldWhenTheInstructionEndsIsJudgedOnRelease() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 240, lift: false)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note == nil && p.misses == 0, "a held handle is not judged")
        p.touchEnded(at: at(240))
        finish(p, v, step: 3)
        #expect(close(angle(p), 240))
    }

    @Test func aHandleHeldAtAWrongPlaceWhenTheInstructionEndsIsAMissOnRelease() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 210, lift: false)
        endLine(p, v)
        quiet(p, v)
        #expect(p.note == nil && p.misses == 0)
        p.touchEnded(at: at(210))
        quiet(p, v)
        #expect(p.note?.display == "That points to the 7. Turn it to the 8." && p.misses == 1)
    }

    @Test func theHandleMovedEarlyIsWhereShowMeStarts() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        turn(p, from: 0, to: 120)
        p.showMe()
        #expect(p.phase == .playing(3) && p.shownSteps == [3])
        finish(p, v, step: 3)
    }

    @Test func aDragMadeEarlyOnAStepAfterTheFirstHasItsOwnBegin() throws {
        // The long hand of the half step is dragged after the short hand's step is done.
        let (p, v) = try make(json: Self.clock(early: true).setting("/steps/half/act/early", .bool(true)))
        listen(p, v, to: 3)
        turn(p, from: 0, to: 240)
        finish(p, v, step: 3)
        listen(p, v, to: 5)
        #expect(p.handleFreeEarly)
        let lines = v.said.count
        p.touchBegan(at: at(240, 220))
        p.touchMoved(to: at(270, 220))
        #expect(p.listening && p.note == nil && v.said.count == lines)
    }

    // MARK: without the key, and with a screen reader

    @Test func withoutTheKeyAMarkMadeWhileTheInstructionIsSaidIsIgnored() throws {
        let (p, v) = try make(early: nil)
        listen(p, v, to: 3)
        #expect(!p.handleFreeEarly && !p.readsMarks)
        turn(p, from: 0, to: 240)
        #expect(close(angle(p), 0) && p.note == nil)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note == nil && close(angle(p), 0))
    }

    @Test func withAScreenReaderTheKeyChangesNothing() throws {
        let (p, v) = try make(screenReader: true)
        listen(p, v, to: 3)
        #expect(!p.handleFreeEarly && p.handle == nil)
        // A drag is ignored while the instruction is said, and so are the screen reader's adjust and activate.
        turn(p, from: 0, to: 240)
        p.moveHandle(by: 1)
        p.checkHandle()
        #expect(close(angle(p), 0) && p.note == nil && p.listening)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note == nil && close(angle(p), 0), "nothing was kept for the end of the line")
        #expect(p.handle?.label == "the short hand", "the handle is offered once the instruction is said")
        // Afterwards the step is the one without the key: a miss's line is not cut short by a touch.
        p.moveHandle(by: 7)
        p.checkHandle()
        quiet(p, v)
        #expect(p.misses == 1)
        let stops = v.stops
        p.touchBegan(at: at(210))
        #expect(v.stops == stops, "a touch does not silence the line")
    }

    // MARK: a line said for a miss

    @Test func takingHoldOfTheHandleSilencesAMissAndClearsTheNote() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        endLine(p, v)
        quiet(p, v)
        turn(p, from: 0, to: 210)
        #expect(p.note?.display == "That points to the 7. Turn it to the 8.")
        #expect(v.busy || p.voiceBusy, "the line is being said")
        let stops = v.stops
        p.touchBegan(at: at(210))
        #expect(p.note == nil, "the shown note is cleared at the same moment")
        #expect(v.stops > stops && !p.voiceBusy && !v.busy, "the line is silenced")
        for k in 1...5 { p.touchMoved(to: at(210 + Double(k) * 6)) }
        p.touchEnded(at: at(240))
        finish(p, v, step: 3)
    }

    @Test func aTouchOnTheHandleSilencesAHint() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        endLine(p, v)
        quiet(p, v)
        turn(p, from: 0, to: 90)
        #expect(p.note != nil && p.misses == 0)
        p.touchBegan(at: at(90))
        #expect(p.note == nil && !p.voiceBusy && !v.busy)
        p.touchEnded(at: at(90))
    }

    @Test func withoutTheKeyAMissIsNotCutShortByATouch() throws {
        let (p, v) = try make(early: nil)
        listen(p, v, to: 3)
        endLine(p, v)
        quiet(p, v)
        turn(p, from: 0, to: 210)
        #expect(p.note != nil && (v.busy || p.voiceBusy))
        let stops = v.stops
        p.touchBegan(at: at(210))
        #expect(p.note == nil, "the note is put away, as it was")
        #expect(v.stops == stops && (v.busy || p.voiceBusy), "the line goes on")
        p.touchEnded(at: at(210))
    }

    @Test func aTouchThatTakesNothingDoesNotSilenceAMiss() throws {
        let (p, v) = try make()
        listen(p, v, to: 3)
        endLine(p, v)
        quiet(p, v)
        turn(p, from: 0, to: 210)
        let stops = v.stops
        p.touchBegan(at: CGPoint(x: 30, y: 30))
        #expect(v.stops == stops && p.note != nil)
        p.touchEnded(at: CGPoint(x: 30, y: 30))
    }

    // MARK: with Reduce Motion

    @Test func theHandleMovesEarlyWithMotionReducedToo() throws {
        let (p, v) = try make(reduceMotion: true)
        listen(p, v, to: 3)
        turn(p, from: 0, to: 240)
        #expect(close(angle(p), 240) && p.note == nil)
        finish(p, v, step: 3)
    }
}

extension DragEarlyTests {
    /// The clock with a camera, which frames the hour step's hand while its instruction is said.
    static func framedClock() -> JSONValue {
        clock(early: true).setting("/layouts/stage/camera", .bool(true))
            .setting("/shots", (try? JSONValue.parse(Data(#"{"hand": {"region": [140, 100, 600, 600], "margin": 0}}"#.utf8))) ?? .null)
            .setting("/steps/hour/shot", .string("hand"))
    }

    @Test func theHandleIsFreedOnlyOnceTheCameraOfTheApproachHasLanded() throws {
        let (p, v) = try make(json: Self.framedClock())
        listen(p, v, to: 3)
        #expect(!p.handleFreeEarly, "the camera has not begun to move")
        // A touch while the camera moves is ignored, as it is without the key.
        turn(p, from: 0, to: 240)
        #expect(close(angle(p), 0) && p.listening)
        var frames = 0
        while !p.handleFreeEarly, frames < 600 {
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.handleFreeEarly && p.listening && p.moving, "freed at the camera's end while the line is still said")
        let lines = v.said.count
        turn(p, from: 0, to: 240)
        glide(p)
        #expect(close(angle(p), 240), "the picture is the learner's, not the approach's: \(angle(p))")
        #expect(p.listening && p.note == nil && v.said.count == lines)
        // The end of the line, which the approach's motion no longer carries, opens the step and judges the value.
        finish(p, v, step: 3)
        #expect(close(angle(p), 240))
    }

    @Test func aWrongValueSetEarlyAfterTheCameraLandedIsJudgedWhenTheLineEnds() throws {
        let (p, v) = try make(json: Self.framedClock())
        listen(p, v, to: 3)
        while !p.handleFreeEarly { p.advance(by: 1.0 / 60) }
        turn(p, from: 0, to: 210)
        glide(p)
        #expect(p.note == nil && p.listening)
        endLine(p, v)
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note?.display == "That points to the 7. Turn it to the 8.")
    }

    // MARK: a step that opens with a motion of its own

    /// The clock, with an action that `begin` names, which the step plays as it opens, once the instruction is said.
    static func openingClock() -> JSONValue {
        clock(early: true)
            .setting("/steps/hour/actions/nudge", (try? JSONValue.parse(Data(#"{"do": "pulse", "target": "hourHand", "dur": 0.5}"#.utf8))) ?? .null)
            .setting("/steps/hour/act/begin", .string("nudge"))
    }

    @Test func whatTheStepOpensWithPlaysWhenTheLineEndsAndTheValueIsJudgedAfterIt() throws {
        let (p, v) = try make(json: Self.openingClock())
        listen(p, v, to: 3)
        turn(p, from: 0, to: 210)
        glide(p)
        #expect(p.note == nil)
        // The line ends; the opening plays, the marks wait for it, and then the resting value is a miss.
        v.finish()
        p.advance(by: 1.0 / 60)
        #expect(!p.listening && p.moving && !p.readsMarks, "the opening plays first")
        quiet(p, v)
        #expect(p.phase == .doing(3) && p.note?.display == "That points to the 7. Turn it to the 8.")
        #expect(close(angle(p), 210), "the handle stayed where the learner left it: \(angle(p))")
    }

    @Test func aTouchThatTookTheHandleEarlyIsReadThroughTheOpeningToItsEnd() throws {
        let (p, v) = try make(json: Self.openingClock())
        listen(p, v, to: 3)
        turn(p, from: 0, to: 240, lift: false)
        v.finish()
        p.advance(by: 1.0 / 60)
        #expect(!p.listening && !p.readsMarks, "the opening plays")
        p.touchEnded(at: at(240))
        finish(p, v, step: 3)
        #expect(close(angle(p), 240))
    }
}
