import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// A document's What if? played by the guided player (EXP-15; section 15.6 of the format's reference), without a view, on the
// comparison tape of the fixtures. Do it with me and What if? are played on 50 and 39: Maya has 50 shells and Leo 39, and
// the picture is on a scale to 99, so a shell is 620 / 99 units across. The grip is on the end of Maya's bar, and goals ask
// for the bars the same, the dashed part exactly 10, and the question turned the other way.

@MainActor
struct DocumentWhatIfTests {
    /// Drawing units to a shell, as What if?'s opening sets the scale.
    static let unit = 620.0 / 99.0

    func make(
        reduceMotion: Bool = false, screenReader: Bool = false, offering: Set<String> = ExplainerDocument.inputCapabilities, json: JSONValue? = nil,
        open: Bool = true
    ) throws -> (GuidedPlayer, RecordingVoice) {
        let doc = try #require(read(json ?? TapeFixture.tape).document)
        let g = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe, offering: offering)
        let voice = RecordingVoice()
        let player = GuidedPlayer(
            lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: voice, labels: Fixture.guidedLabels, reduceMotion: reduceMotion,
            drivesItself: false)
        player.screenReaderOn = { screenReader }
        if open { player.jump(to: .whatIf) }
        return (player, voice)
    }

    /// Plays on until what a release began is done: a goal is met and its line said, or the player waits with the goal open.
    func quiet(_ p: GuidedPlayer, _ v: RecordingVoice, frames limit: Int = 600) {
        var frames = 0
        while p.moving || p.voiceBusy || v.busy, frames < limit {
            if case .whatIf(_, true) = p.phase, !p.voiceBusy, !v.busy { break }
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
    }

    /// Plays on through the beat after a goal is met, until the next goal's line has been said or Try one waits.
    func through(_ p: GuidedPlayer, _ v: RecordingVoice, frames limit: Int = 2_000) {
        var frames = 0
        while p.moving || p.voiceBusy || v.busy, frames < limit {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
    }

    /// Plays on through the opening and the line that asks for the first goal, until the goal is open and nothing is said.
    func open(_ p: GuidedPlayer, _ v: RecordingVoice) {
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && !p.listening, "\(p.phase)")
    }

    /// The width of Maya's bar in shells, and where the grip stands.
    func shells(_ p: GuidedPlayer) -> Double {
        guard case let .shape(.rect(r, _), _)? = p.scene.element("topBar")?.kind else { Issue.record("no topBar"); return .nan }
        return r.width / Self.unit
    }

    func grip(_ p: GuidedPlayer) -> CGRect {
        guard case let .shape(.rect(r, _), _)? = p.scene.element("grip")?.kind else { Issue.record("no grip"); return .zero }
        return r
    }

    func close(_ a: Double, _ b: Double, by: Double = 0.02) -> Bool { abs(a - b) <= by }

    /// The finger takes hold of the grip at its middle and goes to where Maya's bar is `to` shells, in steps; it lifts when `lift`.
    func drag(_ p: GuidedPlayer, to shells: Double, from: Double = 50, lift: Bool = true) {
        let y = grip(p).midY
        let x0 = grip(p).midX
        p.touchBegan(at: CGPoint(x: x0, y: y))
        let distance = (shells - from) * Self.unit
        let moves = max(1, Int((abs(distance) / 6).rounded(.up)))
        for k in 1...moves { p.touchMoved(to: CGPoint(x: x0 + distance * Double(k) / Double(moves), y: y)) }
        if lift { p.touchEnded(at: CGPoint(x: x0 + distance, y: y)) }
    }

    // MARK: the part opens

    @Test func theOpeningScalesThePictureShowsTheGripAndThenTheFirstGoalIsAsked() throws {
        let (p, v) = try make()
        #expect(p.part == .whatIf && p.phase == .whatIf(goal: 0, met: false))
        // Before the opening has played the picture is on the problem's own scale and the grip is not drawn.
        let before = p.scene.element("topBar")
        #expect(before != nil)
        quiet(p, v)
        #expect(close(shells(p), 50) && grip(p).width == 20)
        #expect(p.caption.display == "Drag the end of Maya's bar. Make it just as long as Leo's.")
        #expect(v.said.map(\.display) == ["Drag the end of Maya's bar. Make it just as long as Leo's."], "the opening says no line of its own")
        #expect(p.showMeOffered && p.primaryControl == nil && p.dots.isEmpty)
    }

    @Test func theOpeningSaysThePartsLineBeforeTheFirstGoalsAndNotTheLineOfTheStepItIsMadeAs() throws {
        let (p, v) = try make(json: TapeFixture.tape.setting("/whatIf/say", .string("tryLine")))
        quiet(p, v)
        #expect(v.said.map(\.display) == ["Now you try one.", "Drag the end of Maya's bar. Make it just as long as Leo's."])
        #expect(p.plannedLines(from: .whatIf).first?.display == "Now you try one.")
    }

    // MARK: a drag (c1)

    @Test func aDragOfTheGripMovesTheBarsEndWithTheFinger() throws {
        let (p, v) = try make()
        open(p, v)
        let start = grip(p)
        // The finger takes hold at the grip's middle and goes 40 shells to the left, to 10.
        let y = start.midY
        p.touchBegan(at: CGPoint(x: start.midX, y: y))
        var finger = start.midX
        for _ in 0..<40 {
            finger -= 6
            p.touchMoved(to: CGPoint(x: finger, y: y))
            #expect(abs(grip(p).midX - finger) < 0.01, "the grip stays under the finger: \(grip(p).midX) and \(finger)")
        }
        let m = shells(p)
        #expect(close(m, 50 - 240 / Self.unit), "\(m)")
        // The story's number and the dashed part follow the bar.
        guard case let .words(shown, _)? = p.scene.element("topValue")?.kind else { Issue.record("no topValue"); return }
        #expect(shown == "\(Int(m.rounded()))", "the number follows: \(shown) at \(m)")
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0, "nothing is judged while the finger is down")
        p.touchEnded(at: CGPoint(x: finger, y: y))
    }

    @Test func aTouchFarFromTheGripTakesNothingAndMovesNothing() throws {
        let (p, v) = try make()
        open(p, v)
        p.touchBegan(at: CGPoint(x: 700, y: 450))
        p.touchMoved(to: CGPoint(x: 760, y: 450))
        p.touchEnded(at: CGPoint(x: 760, y: 450))
        quiet(p, v)
        #expect(close(shells(p), 50) && p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && v.said.count == 1)
    }

    @Test func aReleaseAtTheOtherBarsAmountMeetsTheFirstGoalAndSaysItsDoneLine() throws {
        let (p, v) = try make()
        open(p, v)
        drag(p, to: 39)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && p.haptics == 1)
        #expect(p.caption.display == "Same length! Nobody has more, so the dashed part is gone.")
        #expect(v.said.last?.display == "Same length! Nobody has more, so the dashed part is gone.")
        #expect(close(shells(p), 39), "the bar rests at a place of rest: \(shells(p))")
        // The picture holds, and then the next goal opens by itself.
        drag(p, to: 20, from: 39)
        #expect(close(shells(p), 39))
        through(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: false) && p.caption.display == "Now make the dashed part exactly 10.")
    }

    @Test func aReleaseOnePlacePastItIsCaughtByNearAndMeetsTheGoal() throws {
        let (p, v) = try make()
        open(p, v)
        drag(p, to: 40)
        // The bar is let go at 40 and glides on to Leo's 39.
        #expect(p.phase == .whatIf(goal: 0, met: false) && close(shells(p), 40, by: 0.05))
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && p.haptics == 1, "\(p.phase)")
        #expect(close(shells(p), 39) && p.caption.display.hasPrefix("Same length!"))
    }

    @Test func aReleaseTwoPlacesFromItIsCaughtAndOneFurtherIsNot() throws {
        let (p, v) = try make()
        open(p, v)
        drag(p, to: 42)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && close(shells(p), 42), "three from 39 is not near: \(p.phase)")
        drag(p, to: 60, from: 42)
        quiet(p, v)
        drag(p, to: 41, from: 60)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), 39))
    }

    @Test func aReleaseFarFromTheGoalSaysNothingAndLeavesItOpen() throws {
        let (p, v) = try make()
        open(p, v)
        let said = v.said.count
        drag(p, to: 20)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && p.note == nil)
        #expect(v.said.count == said && p.misses == 0, "no line, no miss")
        #expect(close(shells(p), 20), "the bar stays where it was let go: \(shells(p))")
        #expect(p.showMeOffered && !p.showMeUrged && p.primaryControl == nil)
        // The goal is still open: a later release meets it.
        drag(p, to: 39, from: 20)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true))
    }

    @Test func showMeGlidesToTheGoalAndMeetsIt() throws {
        let (p, v) = try make()
        open(p, v)
        p.showMe()
        #expect(close(shells(p), 50, by: 0.5), "the bar starts from where it is: \(shells(p))")
        p.advance(by: 0.2)
        let part = shells(p)
        #expect(part < 50 && part > 39, "it glides: \(part)")
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && p.haptics == 1 && close(shells(p), 39))
        #expect(p.caption.display == "Same length! Nobody has more, so the dashed part is gone.")
    }

    @Test func eachGoalIsMetByShowMeInTurnAndTheLastOffersTryOne() throws {
        let (p, v) = try make()
        open(p, v)
        p.showMe()
        through(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: false) && p.caption.display == "Now make the dashed part exactly 10.")
        p.showMe()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: true) && close(shells(p), 49) && p.caption.display == "Maya has 10 more shells than Leo.")
        through(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: false))
        p.showMe()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: true) && p.primaryControl == .tryOne && p.haptics == 3)
        #expect(close(shells(p), 24))
        p.primary()
        #expect(p.part == .tryOne)
    }

    @Test func theFlipGoalAsksForTheDirectionAwayFromWhereTheBarWas() throws {
        // Dashed part exactly 10 met above Leo's bar: the bar is at 49 and the goal asks for fewer, to 24.
        let (p, v) = try make()
        open(p, v)
        for _ in 0..<2 {
            p.showMe()
            through(p, v)
        }
        #expect(p.phase == .whatIf(goal: 2, met: false))
        #expect(p.caption.display == "Can Maya have fewer shells than Leo? Make the bar shorter.")
        p.showMe()
        quiet(p, v)
        #expect(close(shells(p), 24))

        // Met below Leo's bar, by the finger, at 29: the goal asks for more, and Show me goes to 54.
        let (q, w) = try make()
        open(q, w)
        drag(q, to: 39)
        through(q, w)
        #expect(q.phase == .whatIf(goal: 1, met: false))
        drag(q, to: 29, from: 39)
        quiet(q, w)
        #expect(q.phase == .whatIf(goal: 1, met: true) && close(shells(q), 29))
        through(q, w)
        #expect(q.phase == .whatIf(goal: 2, met: false))
        #expect(q.caption.display == "Can Maya have more shells than Leo? Drag the bar past Leo's.")
        q.showMe()
        quiet(q, w)
        #expect(close(shells(q), 54) && q.phase == .whatIf(goal: 2, met: true))
    }

    @Test func aReleaseOnTheSideTheFlipGoalOpenedOnIsNotTheGoal() throws {
        let (p, v) = try make()
        open(p, v)
        drag(p, to: 39)
        through(p, v)
        drag(p, to: 29, from: 39)
        through(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: false))
        // It asks for more than Leo's 39; going further below is not it, and going above is.
        drag(p, to: 10, from: 29)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: false))
        drag(p, to: 60, from: 10)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: true))
    }

    // MARK: a release made while a goal's line is said (c2)

    @Test func aReleaseMadeWhileTheGoalsLineIsSaidIsJudgedWhenTheLineEndsAndTheLineIsHeardToItsEnd() throws {
        let (p, v) = try make()
        // The opening plays, and the line that asks for the goal is begun and not finished.
        var frames = 0
        while !(p.listening && v.busy), frames < 600 {
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.listening && v.said.last?.display == "Drag the end of Maya's bar. Make it just as long as Leo's.")
        let stops = v.stops
        drag(p, to: 39)
        // The bar goes to its place of rest and nothing is judged; the line goes on.
        for _ in 0..<30 { p.advance(by: 1.0 / 60) }
        #expect(close(shells(p), 39), "\(shells(p))")
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && p.listening)
        #expect(v.busy && v.stops == stops, "the line is not cut off")
        #expect(v.said.count == 1)
        // The line ends: the goal is judged, once, and then its done line is said.
        v.finish()
        p.advance(by: 1.0 / 60)
        #expect(p.phase == .whatIf(goal: 0, met: true) && p.haptics == 1)
        quiet(p, v)
        #expect(v.said.map(\.display) == ["Drag the end of Maya's bar. Make it just as long as Leo's.", "Same length! Nobody has more, so the dashed part is gone."])
        #expect(p.haptics == 1)
    }

    @Test func aReleaseNearTheGoalMadeWhileTheLineIsSaidIsCaughtWhenTheLineEnds() throws {
        let (p, v) = try make()
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        drag(p, to: 41)
        for _ in 0..<30 { p.advance(by: 1.0 / 60) }
        #expect(close(shells(p), 41) && p.phase == .whatIf(goal: 0, met: false))
        v.finish()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), 39))
    }

    @Test func aReleaseMadeWhileTheLineIsSaidThatMissesLeavesTheGoalOpenAndSaysNothing() throws {
        let (p, v) = try make()
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        drag(p, to: 20)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && v.said.count == 1 && close(shells(p), 20))
    }

    @Test func aTouchStillHeldWhenTheLineEndsIsJudgedWhenItIsLetGo() throws {
        let (p, v) = try make()
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        drag(p, to: 39, lift: false)
        v.finish()
        for _ in 0..<10 { p.advance(by: 1.0 / 60) }
        #expect(!p.listening && p.phase == .whatIf(goal: 0, met: false), "the line has ended, and the touch is still held")
        p.touchEnded(at: CGPoint(x: grip(p).midX, y: grip(p).midY))
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true))
    }

    @Test func aValueNotChangedSinceTheGoalOpenedWaitsWhenTheLineEnds() throws {
        let (p, v) = try make()
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        // The handle goes away and comes back to where the goal opened it, and a tap on it does nothing.
        drag(p, to: 70)
        drag(p, to: 50, from: 70)
        p.touchBegan(at: CGPoint(x: grip(p).midX, y: grip(p).midY))
        p.touchEnded(at: CGPoint(x: grip(p).midX, y: grip(p).midY))
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && v.said.count == 1 && close(shells(p), 50))
    }

    @Test func againSaysTheLineAgainAndAReleaseDuringItWaitsForItsEnd() throws {
        let (p, v) = try make()
        open(p, v)
        p.again()
        #expect(p.listening && v.busy && v.said.count == 2)
        drag(p, to: 39)
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true))
        #expect(v.said.count == 3 && v.said.last?.display == "Same length! Nobody has more, so the dashed part is gone.")
    }

    @Test func showMeWhileTheLineIsSaidCutsItShortAsItDid() throws {
        let (p, v) = try make()
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        drag(p, to: 20)
        p.showMe()
        #expect(!p.listening)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), 39))
    }

    // MARK: a screen reader and Reduce Motion (c3)

    @Test func withAScreenReaderTheHandleIsOfferedOnceTheGoalsLineIsSaid() throws {
        let (p, v) = try make(screenReader: true)
        var frames = 0
        while !(p.listening && v.busy), frames < 600 { p.advance(by: 1.0 / 60); frames += 1 }
        #expect(p.handle == nil, "not while the goal's line is said, so that its announcements do not talk over it")
        quiet(p, v)
        #expect(p.handle == GuidedHandle(label: "the end of Maya's bar", value: "fifty shells"))
        p.primary()
        #expect(p.phase == .whatIf(goal: 0, met: false))
    }

    @Test func theHandleIsAdjustableByPlacesOfRestWithNothingCheckedOnTheWay() throws {
        let (p, v) = try make(screenReader: true)
        open(p, v)
        p.moveHandle(by: -1)
        #expect(p.handle?.value == "forty-nine shells" && close(shells(p), 49))
        // Passing 40 and 39 on the way down is no answer.
        for _ in 0..<10 { p.moveHandle(by: -1) }
        #expect(p.handle?.value == "thirty-nine shells" && close(shells(p), 39))
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.haptics == 0 && v.said.count == 1)
        p.moveHandle(by: 1)
        #expect(p.handle?.value == "forty shells")
        p.moveHandle(by: -1)
        #expect(p.handle?.value == "thirty-nine shells")
    }

    @Test func aCheckMeetsTheGoalAsALetGoDoes() throws {
        let (p, v) = try make(screenReader: true)
        open(p, v)
        p.moveHandle(by: -11)
        p.checkHandle()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && p.haptics == 1)
        #expect(v.said.last?.display == "Same length! Nobody has more, so the dashed part is gone.")
        // Met, the handle is not offered; the next goal offers it again once its line is said.
        #expect(p.handle == nil)
        through(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: false) && p.handle?.value == "thirty-nine shells")
    }

    @Test func aCheckNearTheGoalIsCaughtAsAReleaseIs() throws {
        let (p, v) = try make(screenReader: true)
        open(p, v)
        p.moveHandle(by: -9)
        p.checkHandle()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), 39))
    }

    @Test func aCheckOfAValueThatMeetsNothingSaysNothingAndTheHandleStays() throws {
        let (p, v) = try make(screenReader: true)
        open(p, v)
        p.moveHandle(by: -30)
        p.checkHandle()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && p.handle?.value == "twenty shells" && v.said.count == 1)
    }

    @Test func theHandleMovesAtTheEndsOfTheRangeNoFurther() throws {
        let (p, v) = try make(screenReader: true)
        open(p, v)
        p.moveHandle(by: 500)
        #expect(p.handle?.value == "ninety-nine shells")
        p.moveHandle(by: -500)
        #expect(p.handle?.value == "one shells")
    }

    @Test func withReduceMotionTheOpeningShowsItsEndAtOnce() throws {
        let (p, _) = try make(reduceMotion: true)
        // No time has passed: the scale is the opening's and the grip is drawn.
        #expect(close(shells(p), 50) && grip(p).width == 20)
        #expect(p.scene.element("grip")?.opacity == 1)
        let (q, _) = try make()
        #expect(q.scene.element("grip")?.opacity != 1, "without Reduce Motion the grip is not yet drawn")
    }

    @Test func withReduceMotionTheCatchAndShowMeShowTheirEnd() throws {
        let (p, v) = try make(reduceMotion: true)
        open(p, v)
        drag(p, to: 40)
        // At once: let go at 40, and on to 39, with no frame between.
        #expect(close(shells(p), 39), "\(shells(p))")
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true))
        through(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: false))
        p.showMe()
        #expect(close(shells(p), 49), "Show me's glide shows its end at once: \(shells(p))")
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: true))
    }

    // MARK: a player without the input (c4)

    @Test func aPlayerWithoutTheDragInputPlaysTheDocumentWithoutWhatIfAndSaysWhichCapabilityItLacks() throws {
        let doc = try #require(read(TapeFixture.tape).document)
        let g = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe, offering: [])
        #expect(g.lacks == ["input.drag"] && g.whatIf?.goals == nil)
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: v, labels: Fixture.guidedLabels, drivesItself: false)
        #expect(p.parts == [.watch, .doWithMe, .tryOne])
        p.jump(to: .whatIf)
        #expect(p.part == .watch, "the part is left out")
        // The part of do it with me that the tape has is a stroke, which is still the viewer's.
        #expect(g.guidedSteps.contains { $0.doable })
        let offered = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe)
        #expect(offered.lacks.isEmpty && offered.whatIf?.goals == 3)
        let q = GuidedPlayer(lesson: GuidedLesson(watch: offered, doWithMe: offered, tryOne: offered), voice: RecordingVoice(), labels: Fixture.guidedLabels, drivesItself: false)
        #expect(q.parts == [.watch, .doWithMe, .whatIf, .tryOne])
    }

    @Test func aPlayerWithoutTheDragInputPlaysAStepThatAsksForADragAsWatched() throws {
        let doc = try #require(read(ClockFixture.json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight, offering: [])
        let offered = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        #expect(offered.guidedSteps.contains { $0.doable && $0.input == .drag })
        #expect(!g.guidedSteps.contains { $0.doable && $0.input == .drag }, "no step is the viewer's by a drag")
        #expect(g.lacks == ["input.drag"])
    }

    @Test func aWordingThatLacksAnEntryWhatIfSaysPlaysTheTapeWithoutThePart() throws {
        var bare = try #require(TapeFixture.tape["wording"]?["en-US"]?["everyday"]?.object)
        bare["wi.sameMet"] = nil
        let json = TapeFixture.tape.setting("/wording/en-US/plain", .object(bare))
        let doc = try #require(read(json).document)
        #expect(doc.coverage.first { $0.wording == "plain" }?.missing[.whatIf] == ["wi.sameMet"])
        let g = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe, wording: "plain")
        #expect(g.whatIf?.goals == nil && g.lacks.isEmpty, "it is the wording that lacks, not the player")
        let full = try GuidedDocument(document: doc, problem: TapeFixture.doWithMe, wording: "everyday")
        #expect(full.whatIf?.goals == 3)
        let p = GuidedPlayer(lesson: GuidedLesson(watch: g, doWithMe: g, tryOne: g), voice: RecordingVoice(), labels: Fixture.guidedLabels, drivesItself: false)
        #expect(p.parts == [.watch, .doWithMe, .tryOne])
    }

    @Test func aDocumentWithoutAWhatIfHasNoPartAndLacksNothingToSay() throws {
        let doc = try #require(read(ClockFixture.json).document)
        let g = try GuidedDocument(document: doc, problem: ClockFixture.halfPastEight)
        #expect(g.whatIf?.goals == nil)
        #expect(g.lacks.isEmpty)
    }
}
