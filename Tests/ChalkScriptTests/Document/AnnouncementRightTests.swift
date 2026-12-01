import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// The line said when a step the learner does is done right, and the line said when a What if? goal is met, reach a screen reader
// when they appear and the voice does not say them, once, as a miss's line does (EXP-14, EXP-15). Played through the guided
// player with the voice that says nothing (`EstimatedVoice`) and with the one that records what it is asked to say.

@MainActor
struct AnnouncementRightTests {
    /// A player on `lesson`, in `part`, with the voice that says nothing or the one that records, and what it was asked to announce.
    func make(
        _ lesson: GuidedLesson<GuidedDocument>, in part: GuidedPart, silent: Bool, screenReader: Bool = true
    ) -> (GuidedPlayer, RecordingVoice?, () -> [String]) {
        let recording = silent ? nil : RecordingVoice()
        let voice: any ExplainerVoice = recording ?? EstimatedVoice()
        let p = GuidedPlayer(lesson: lesson, voice: voice, labels: Fixture.guidedLabels, learnerSteps: .fading(visit: 2), drivesItself: false)
        p.screenReaderOn = { screenReader }
        var heard: [String] = []
        p.announce = { heard.append($0.display) }
        p.jump(to: part)
        return (p, recording, { heard })
    }

    func run(_ p: GuidedPlayer, _ v: RecordingVoice?, until done: () -> Bool, limit: Int = 40_000) {
        var frames = 0
        while !done(), frames < limit {
            v?.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(done())
    }

    /// Plays on until nothing moves or is said.
    func quiet(_ p: GuidedPlayer, _ v: RecordingVoice?) {
        run(p, v) { !p.moving && !p.voiceBusy && !(v?.busy ?? false) }
    }

    // MARK: a right drag, on the clock

    func clock(silent: Bool, screenReader: Bool = true) throws -> (GuidedPlayer, RecordingVoice?, () -> [String]) {
        let doc = try #require(read(ClockFixture.json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let (p, v, heard) = make(GuidedLesson(watch: g, doWithMe: g, tryOne: g), in: .doWithMe, silent: silent, screenReader: screenReader)
        p.primary()
        run(p, v) { p.phase == .doing(3) && p.readsMarks }
        return (p, v, heard)
    }

    func at(_ degrees: Double) -> CGPoint {
        CGPoint(x: DocumentDragTests.centre.x + 110 * sin(degrees * .pi / 180), y: DocumentDragTests.centre.y - 110 * cos(degrees * .pi / 180))
    }

    /// The finger takes hold of the hand at `from` degrees and lets go of it at `degrees`.
    func letGo(_ p: GuidedPlayer, at degrees: Double, from: Double = 0) {
        p.touchBegan(at: at(from))
        let moves = max(1, Int(abs(degrees - from) / 6))
        for k in 1...moves { p.touchMoved(to: at(from + (degrees - from) * Double(k) / Double(moves))) }
        p.touchEnded(at: at(degrees))
    }

    /// The clock's hour step has no line of its own for a right hour, so the line a screen reader is told is the next step's, the
    /// long hand's, which plays after a beat. It is the line the voice would say next.
    static let afterTheHour = "This is the long hand. It shows the minutes. At o'clock it points straight up, to the 12."

    @Test func theLineAfterARightDragIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard) = try clock(silent: true)
        letGo(p, at: 240)
        #expect(heard().isEmpty, "nothing is announced until the line appears")
        run(p, v) { p.phase == .doing(5) && p.readsMarks }
        #expect(heard() == [Self.afterTheHour])
    }

    @Test func theLineAfterARightDragIsNotAnnouncedWhenTheVoiceSaysIt() throws {
        let (p, v, heard) = try clock(silent: false)
        letGo(p, at: 240)
        run(p, v) { p.phase == .doing(5) && p.readsMarks }
        #expect(v?.said.map(\.display).contains(Self.afterTheHour) == true)
        #expect(heard().isEmpty)
    }

    @Test func theLineAfterARightDragIsNotAnnouncedWithoutAScreenReader() throws {
        let (p, v, heard) = try clock(silent: true, screenReader: false)
        letGo(p, at: 240)
        run(p, v) { p.phase == .doing(5) && p.readsMarks }
        #expect(heard().isEmpty)
    }

    @Test func aMissAndTheRightDragAfterItAreEachAnnouncedOnce() throws {
        let (p, v, heard) = try clock(silent: true)
        letGo(p, at: 210)
        quiet(p, v)
        #expect(heard() == ["That points to the 7. Turn it to the 8."])
        letGo(p, at: 240, from: 210)
        run(p, v) { p.phase == .doing(5) && p.readsMarks }
        #expect(heard() == ["That points to the 7. Turn it to the 8.", Self.afterTheHour])
    }

    @Test func showMeAnnouncesNothingOfWhatItPlays() throws {
        let (p, v, heard) = try clock(silent: true)
        p.showMe()
        run(p, v) { p.phase == .doing(5) && p.readsMarks }
        #expect(heard().isEmpty)
    }

    // MARK: a right mark and a graced stroke, on the subtraction

    func subtraction(silent: Bool) throws -> (GuidedPlayer, RecordingVoice?, () -> [String], GuidedDocument) {
        let lesson = try GuidedDocument.lesson(document: DocumentFixture.subtraction, watching: DocumentGuidedTests.subtraction, area: nil)
        let (p, v, heard) = make(lesson, in: .doWithMe, silent: silent)
        p.primary()
        run(p, v) { p.phase == .doing(4) && p.readsMarks }
        return (p, v, heard, lesson.doWithMe)
    }

    func ten(_ g: GuidedDocument, _ i: Int) -> CGRect {
        let want = DocumentInstance("ten", i)
        for s in g.explainer.resolved.steps { if let b = s.act?.bounds[want] { return b } }
        Issue.record("no step reads \(want)")
        return .zero
    }

    @Test func theLineAfterARightMarkIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard, g) = try subtraction(silent: true)
        let tens = (0..<4).map { ten(g, $0) }
        let y = tens[0].midY
        p.mark(.stroke([CGPoint(x: tens[0].minX - 10, y: y), CGPoint(x: tens[3].maxX + 6, y: y)]))
        run(p, v) { p.phase == .paused(4) }
        #expect(heard().first == "The tens are crossed out.", "\(heard())")
        #expect(heard().filter { $0 == "The tens are crossed out." }.count == 1)
    }

    @Test func theLineAfterARightMarkIsNotAnnouncedWhenTheVoiceSaysIt() throws {
        let (p, v, heard, g) = try subtraction(silent: false)
        let tens = (0..<4).map { ten(g, $0) }
        let y = tens[0].midY
        p.mark(.stroke([CGPoint(x: tens[0].minX - 10, y: y), CGPoint(x: tens[3].maxX + 6, y: y)]))
        run(p, v) { p.phase == .paused(4) }
        #expect(v?.said.map(\.display).contains("The tens are crossed out.") == true)
        #expect(heard().isEmpty)
    }

    @Test func aGracedStrokesLineAndTheLineAfterAreEachAnnouncedOnceWhenTheVoiceIsSilent() throws {
        let (p, v, heard, g) = try subtraction(silent: true)
        let tens = (0..<5).map { ten(g, $0) }
        let y = tens[0].midY
        p.mark(.stroke([CGPoint(x: tens[0].minX - 10, y: y), CGPoint(x: tens[4].minX + 12, y: y)]))
        #expect(p.note?.display == "It looks like you meant to cross out 4. Good.")
        run(p, v) { p.phase == .paused(4) }
        let said = heard().filter { $0 == "It looks like you meant to cross out 4. Good." || $0 == "The tens are crossed out." }
        #expect(said == ["It looks like you meant to cross out 4. Good.", "The tens are crossed out."], "\(heard())")
    }

    @Test func aGracedStrokesLinesAreNotAnnouncedWhenTheVoiceSaysThem() throws {
        let (p, v, heard, g) = try subtraction(silent: false)
        let tens = (0..<5).map { ten(g, $0) }
        let y = tens[0].midY
        p.mark(.stroke([CGPoint(x: tens[0].minX - 10, y: y), CGPoint(x: tens[4].minX + 12, y: y)]))
        run(p, v) { p.phase == .paused(4) }
        #expect(v?.said.map(\.display).suffix(2) == ["It looks like you meant to cross out 4. Good.", "The tens are crossed out."])
        #expect(heard().isEmpty)
    }

    // MARK: a What if? goal met, on the tape

    static let unit = DocumentWhatIfTests.unit

    func tape(silent: Bool, screenReader: Bool = true, closing: Bool = false) throws -> (GuidedPlayer, RecordingVoice?, () -> [String]) {
        let json = closing ? TapeFixture.tape.setting("/whatIf/done", .string("tryLine")) : TapeFixture.tape
        let doc = try #require(read(json).document)
        let g = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe)
        let (p, v, heard) = make(GuidedLesson(watch: g, doWithMe: g, tryOne: g), in: .whatIf, silent: silent, screenReader: screenReader)
        run(p, v) { p.phase == .whatIf(goal: 0, met: false) && !p.listening && !p.moving && !p.voiceBusy }
        return (p, v, heard)
    }

    func grip(_ p: GuidedPlayer) -> CGRect {
        guard case let .shape(.rect(r, _), _)? = p.scene.element("grip")?.kind else { Issue.record("no grip"); return .zero }
        return r
    }

    func drag(_ p: GuidedPlayer, to shells: Double, from: Double) {
        let g = grip(p)
        let distance = (shells - from) * Self.unit
        p.touchBegan(at: CGPoint(x: g.midX, y: g.midY))
        let moves = max(1, Int((abs(distance) / 6).rounded(.up)))
        for k in 1...moves { p.touchMoved(to: CGPoint(x: g.midX + distance * Double(k) / Double(moves), y: g.midY)) }
        p.touchEnded(at: CGPoint(x: g.midX + distance, y: g.midY))
    }

    static let same = "Same length! Nobody has more, so the dashed part is gone."

    @Test func aGoalMetIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard) = try tape(silent: true)
        drag(p, to: 39, from: 50)
        run(p, v) { p.phase == .whatIf(goal: 0, met: true) && !p.voiceBusy }
        #expect(heard() == [Self.same])
    }

    @Test func aGoalMetByShowMeIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard) = try tape(silent: true)
        p.showMe()
        run(p, v) { p.phase == .whatIf(goal: 0, met: true) && !p.voiceBusy }
        #expect(heard() == [Self.same])
    }

    @Test func aGoalMetIsNotAnnouncedWhenTheVoiceSaysIt() throws {
        let (p, v, heard) = try tape(silent: false)
        drag(p, to: 39, from: 50)
        run(p, v) { p.phase == .whatIf(goal: 0, met: true) && !p.voiceBusy && !(v?.busy ?? false) }
        #expect(v?.said.last?.display == Self.same)
        #expect(heard().isEmpty)
    }

    @Test func aGoalMetIsNotAnnouncedWithoutAScreenReader() throws {
        let (p, v, heard) = try tape(silent: true, screenReader: false)
        drag(p, to: 39, from: 50)
        run(p, v) { p.phase == .whatIf(goal: 0, met: true) && !p.voiceBusy }
        #expect(heard().isEmpty)
    }

    @Test func aReleaseThatMeetsNoGoalIsAnnouncedAsNothing() throws {
        let (p, v, heard) = try tape(silent: true)
        drag(p, to: 20, from: 50)
        quiet(p, v)
        #expect(heard().isEmpty)
    }

    /// Each goal in turn is met by Show me; the last goal's line is announced with the part's closing line after it.
    @Test func eachGoalMetIsAnnouncedAndTheLastWithThePartsClosingLine() throws {
        let (p, v, heard) = try tape(silent: true, closing: true)
        for g in 0..<3 {
            p.showMe()
            run(p, v) { p.phase == .whatIf(goal: g, met: true) && !p.voiceBusy }
            if g < 2 { run(p, v) { p.phase == .whatIf(goal: g + 1, met: false) && !p.listening && !p.moving && !p.voiceBusy } }
        }
        let lines = heard()
        #expect(lines.count == 3, "\(lines)")
        #expect(lines.first == Self.same)
        #expect(lines.last == "Now the question asks how many fewer. It's still the dashed part. Now you try one.", "\(lines)")
    }
}
