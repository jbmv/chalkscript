import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// A miss's line and a hint reach a screen reader when they appear and the voice does not say them (EXP-14). Played through the
// guided player on the clock of DocumentDragTests, on half past 8, with the voice that says nothing (`EstimatedVoice`) and with
// the one that records what it is asked to say.

@MainActor
struct AnnouncementTests {
    func make(silent: Bool, screenReader: Bool = true) throws -> (GuidedPlayer, RecordingVoice?, () -> [String]) {
        let doc = try #require(read(ClockFixture.json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        let recording = silent ? nil : RecordingVoice()
        let voice: any ExplainerVoice = recording ?? EstimatedVoice()
        let player = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: voice, labels: Fixture.guidedLabels, drivesItself: false)
        player.screenReaderOn = { screenReader }
        var heard: [String] = []
        player.announce = { heard.append($0.display) }
        player.jump(to: .doWithMe)
        return (player, recording, { heard })
    }

    func play(_ p: GuidedPlayer, _ v: RecordingVoice?, until done: () -> Bool, limit: Int = 40_000) {
        var frames = 0
        while !done(), frames < limit {
            v?.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(done())
    }

    func reach(_ p: GuidedPlayer, _ v: RecordingVoice?) {
        p.primary()
        play(p, v) { p.phase == .doing(3) && p.readsMarks }
    }

    func at(_ degrees: Double) -> CGPoint {
        CGPoint(x: DocumentDragTests.centre.x + 110 * sin(degrees * .pi / 180), y: DocumentDragTests.centre.y - 110 * cos(degrees * .pi / 180))
    }

    func letGo(_ p: GuidedPlayer, _ v: RecordingVoice?, at degrees: Double) {
        p.touchBegan(at: at(0))
        for k in 1...max(1, Int(degrees / 6)) { p.touchMoved(to: at(degrees * Double(k) / Double(max(1, Int(degrees / 6))))) }
        p.touchEnded(at: at(degrees))
        play(p, v) { !p.moving && !p.voiceBusy && !(v?.busy ?? false) }
    }

    @Test func aMissIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard) = try make(silent: true)
        reach(p, v)
        letGo(p, v, at: 210)
        #expect(p.note?.display == "That points to the 7. Turn it to the 8.")
        #expect(heard() == ["That points to the 7. Turn it to the 8."])
    }

    @Test func aHintIsAnnouncedWhenTheVoiceIsSilent() throws {
        let (p, v, heard) = try make(silent: true)
        reach(p, v)
        letGo(p, v, at: 90)
        #expect(p.note?.display == "Keep going, round to the 8.")
        #expect(heard() == ["Keep going, round to the 8."])
    }

    @Test func aMissTheVoiceSaysIsNotAnnouncedToo() throws {
        let (p, v, heard) = try make(silent: false)
        reach(p, v)
        letGo(p, v, at: 210)
        #expect(v?.said.last?.display == "That points to the 7. Turn it to the 8.")
        #expect(heard().isEmpty)
    }

    @Test func nothingIsAnnouncedWithoutAScreenReader() throws {
        let (p, v, heard) = try make(silent: true, screenReader: false)
        reach(p, v)
        letGo(p, v, at: 210)
        #expect(p.note != nil && heard().isEmpty)
    }
}
