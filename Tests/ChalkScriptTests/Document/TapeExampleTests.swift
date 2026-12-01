import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// The example "How many more or fewer?" (`docs/format/examples/compare-tape.explainer`; EXP-3, EXP-15, EXP-19): it reads
// with no finding; its kind picks, for do it with me and try one, problems that ask the same question with a difference of
// the same shape and another size; every sample plays in every part; and on the do-it-with-me problems of the first and the
// last sample each What if? goal is met by the finger, caught by `near` and met by Show me. In What if? the picture is on a
// scale to 99, so a shell is 620 / 99 units across.

/// The first and the last sample of the example.
enum TapeSample {
    static let first = DocumentFixture.values(("a", 34), ("b", 52))
    static let last = DocumentFixture.values(("a", 12), ("b", 90))
}

@MainActor
struct TapeExampleTests {
    typealias Problem = [String: DocumentValue]

    static let reading = ExplainerDocument.read(DocumentFixture.data("compare-tape.explainer"))
    static let unit = 620.0 / 99.0

    func tape() throws -> ExplainerDocument { try #require(Self.reading.document, "\(Self.reading.findings)") }

    func numbers(_ p: Problem) -> (a: Int, b: Int) {
        guard case let .number(a)? = p["a"], case let .number(b)? = p["b"] else { Issue.record("no a or b in \(p)"); return (0, 0) }
        return (Int(a), Int(b))
    }

    // MARK: reading

    @Test func itReadsWithNoFindingAndEachSampleAndTheProblemsOfItsKindResolveWithNone() throws {
        #expect(Self.reading.findings.isEmpty, "\(Self.reading.findings)")
        let doc = try tape()
        #expect(doc.samples.count == 4 && doc.samples.first == TapeSample.first && doc.samples.last == TapeSample.last)
        for s in doc.samples {
            let picked = doc.problemsOfKind(s)
            for p in [s, picked.doWithMe, picked.tryOne] {
                let e = try DocumentExplainer(document: doc, problem: p)
                let found = e.resolved.findings + e.edgeFindings()
                #expect(found.isEmpty, "\(p): \(found)")
            }
        }
    }

    // MARK: the problems of the kind (EXP-3)

    @Test func theKindPicksTheSameQuestionWithADifferenceOfTheSameShapeAndTryOneDiffersFromDoItWithMe() throws {
        let doc = try tape()
        let picked = doc.problemsOfKind(TapeSample.first)
        #expect(picked.doWithMe == DocumentFixture.values(("a", 30), ("b", 49)))
        #expect(picked.tryOne == DocumentFixture.values(("a", 33), ("b", 54)))
        for s in doc.samples {
            let k = doc.problemsOfKind(s)
            let (w, d, t) = (numbers(s), numbers(k.doWithMe), numbers(k.tryOne))
            func gap(_ p: (a: Int, b: Int)) -> Int { abs(p.a - p.b) }
            for p in [d, t] {
                #expect((p.a < p.b) == (w.a < w.b), "the same question: \(w) and \(p)")
                #expect((gap(p) >= 10) == (gap(w) >= 10) && (gap(p) % 10 == 0) == (gap(w) % 10 == 0), "a difference of the same shape: \(w) and \(p)")
                #expect(gap(p) >= 3 && gap(p) != gap(w) && min(p.a, p.b) != min(w.a, w.b), "another difference and smaller amount: \(w) and \(p)")
            }
            #expect(gap(t) != gap(d) && min(t.a, t.b) != min(d.a, d.b), "try one differs from do it with me: \(d) and \(t)")
        }
    }

    // MARK: every sample in every part

    @Test func everySamplePlaysWatchDoItWithMeWhatIfAndTryOne() throws {
        let doc = try tape()
        for s in doc.samples {
            let lesson = try GuidedDocument.lesson(document: doc, watching: s)
            let v = RecordingVoice()
            let p = GuidedPlayer(lesson: lesson, voice: v, labels: Fixture.guidedLabels, drivesItself: false)
            #expect(p.parts == [.watch, .doWithMe, .whatIf, .tryOne])
            var parts: [GuidedPart] = []
            var met: [Int] = []
            var frames = 0
            while p.phase != .tryOne, frames < 100_000 {
                if parts.last != p.part { parts.append(p.part) }
                if case let .whatIf(g, true) = p.phase, met.last != g { met.append(g) }
                if p.primaryControl != nil {
                    p.primary()
                } else if case .doing = p.phase, p.readsMarks {
                    p.showMe()
                } else if case .whatIf(_, false) = p.phase, p.showMeOffered, !p.listening {
                    p.showMe()
                }
                v.finish()
                p.advance(by: 1.0 / 60)
                frames += 1
            }
            parts.append(p.part)
            #expect(parts == [.watch, .doWithMe, .whatIf, .tryOne], "\(s): \(parts)")
            #expect(met == [0, 1, 2] && p.haptics == 3, "\(s): goals met \(met)")
            #expect(p.caption.display == "Now you try one.")
            // The answer is said for the problem watched and for the one done together.
            for problem in [s, lesson.doWithMe.problem] {
                let (a, b) = numbers(problem)
                let answer = "Maya found \(abs(a - b)) \(a < b ? "fewer" : "more") shells than Leo."
                #expect(v.said.map(\.display).contains(answer), "\(problem): \(answer)")
            }
        }
    }

    // MARK: What if?, on the do-it-with-me problems of the first and the last sample

    func make(_ sample: Problem, screenReader: Bool = false) throws -> (GuidedPlayer, RecordingVoice, Int) {
        let lesson = try GuidedDocument.lesson(document: try tape(), watching: sample)
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: lesson, voice: v, labels: Fixture.guidedLabels, drivesItself: false)
        p.screenReaderOn = { screenReader }
        p.jump(to: .whatIf)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && !p.listening, "\(p.phase)")
        #expect(p.caption.display == "Drag the end of Maya's bar. Make it just as long as Leo's.")
        return (p, v, numbers(lesson.doWithMe.problem).b)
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

    func grip(_ p: GuidedPlayer) -> CGRect {
        guard case let .shape(.rect(r, _), _)? = p.scene.element("grip")?.kind else { Issue.record("no grip"); return .zero }
        return r
    }

    /// Maya's bar, in shells.
    func shells(_ p: GuidedPlayer) -> Double {
        guard case let .shape(.rect(r, _), _)? = p.scene.element("topBar")?.kind else { Issue.record("no topBar"); return .nan }
        return r.width / Self.unit
    }

    func close(_ a: Double, _ b: Int, by: Double = 0.02) -> Bool { abs(a - Double(b)) <= by }

    func text(_ p: GuidedPlayer, _ element: String) -> String? {
        switch p.scene.element(element)?.kind {
        case let .words(shown, _)?: shown
        case let .equation(line)?: line.text
        default: nil
        }
    }

    /// The finger takes hold of the grip at its middle and goes, in steps, to where Maya's bar is `to` shells, and lets go.
    func drag(_ p: GuidedPlayer, to target: Int) {
        let g = grip(p)
        let distance = (Double(target) - shells(p)) * Self.unit
        p.touchBegan(at: CGPoint(x: g.midX, y: g.midY))
        let moves = max(1, Int((abs(distance) / 6).rounded(.up)))
        for k in 1...moves { p.touchMoved(to: CGPoint(x: g.midX + distance * Double(k) / Double(moves), y: g.midY)) }
        p.touchEnded(at: CGPoint(x: g.midX + distance, y: g.midY))
    }

    @Test(arguments: [TapeSample.first, TapeSample.last])
    func eachGoalIsMetByTheFingerInTurn(_ sample: Problem) throws {
        let (p, v, b) = try make(sample)
        // The bars the same.
        drag(p, to: b)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), b))
        #expect(p.caption.display == "Same length! Nobody has more, so the dashed part is gone.")
        #expect(text(p, "story") == "Maya found \(b) shells at the beach. Leo found \(b) shells.")
        #expect(p.scene.element("same")?.opacity == 1 && p.scene.element("gap")?.opacity == 0)
        through(p, v)

        // The dashed part exactly 10, below Leo's bar.
        #expect(p.phase == .whatIf(goal: 1, met: false) && p.caption.display == "Now make the dashed part exactly 10.")
        drag(p, to: b - 10)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: true) && close(shells(p), b - 10))
        #expect(p.caption.display == "Now Maya has 10 fewer shells than Leo.")
        #expect(text(p, "gapValue") == "10" && text(p, "equation") == "\(b) − \(b - 10) = 10")
        through(p, v)

        // The question turned: it opened below Leo's bar, so it asks for more. Further below is not it, and past Leo's is.
        #expect(p.phase == .whatIf(goal: 2, met: false))
        #expect(p.caption.display == "Can Maya have more shells than Leo? Drag Maya's bar past Leo's.")
        let said = v.said.count
        drag(p, to: b - 20)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: false) && v.said.count == said && close(shells(p), b - 20))
        drag(p, to: b + 5)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: true) && close(shells(p), b + 5))
        #expect(p.caption.display == "Now the question asks how many more. The dashed part still shows the answer.")
        #expect(text(p, "question") == "How many more shells did Maya find than Leo?")
        through(p, v)
        #expect(p.primaryControl == .tryOne && p.haptics == 3)
    }

    @Test(arguments: [TapeSample.first, TapeSample.last])
    func aTouchThatTakesHoldOfTheGripMovesTheBarByOnePlaceHoweverShortItsTravel(_ sample: Problem) throws {
        let (p, v, b) = try make(sample)
        let start = Int(shells(p).rounded())
        // One shell is under half of the 14 units a touch must travel to be more than a tap on nothing.
        #expect(Self.unit < 14 / 2)
        // Away from Leo's bar, so that a goal's catch does not take the bar elsewhere.
        let away = start > b ? 1 : -1
        for step in 1...3 {
            let g = grip(p)
            let to = Double(away) * Self.unit
            p.touchBegan(at: CGPoint(x: g.midX, y: g.midY))
            p.touchMoved(to: CGPoint(x: g.midX + to / 2, y: g.midY))
            p.touchEnded(at: CGPoint(x: g.midX + to, y: g.midY))
            quiet(p, v)
            #expect(close(shells(p), start + away * step), "after \(step) places: \(shells(p))")
        }
        // Back one place, and then a tap on the grip, and a touch that moves under half a place and comes to rest where it began.
        drag(p, to: start + away * 2)
        quiet(p, v)
        let was = shells(p)
        let g = grip(p)
        p.touchBegan(at: CGPoint(x: g.midX, y: g.midY))
        p.touchEnded(at: CGPoint(x: g.midX, y: g.midY))
        p.touchBegan(at: CGPoint(x: g.midX, y: g.midY))
        p.touchMoved(to: CGPoint(x: g.midX + 0.4 * Self.unit, y: g.midY))
        p.touchEnded(at: CGPoint(x: g.midX + 0.4 * Self.unit, y: g.midY))
        quiet(p, v)
        #expect(close(shells(p), Int(was.rounded())) && p.haptics == 0)
    }

    @Test(arguments: [TapeSample.first, TapeSample.last])
    func eachGoalIsCaughtNearItOrMetByShowMe(_ sample: Problem) throws {
        let (p, v, b) = try make(sample)
        // Three past Leo's is not near; two past is, and the bar glides to Leo's.
        drag(p, to: b + 3)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: false) && close(shells(p), b + 3) && p.haptics == 0)
        drag(p, to: b + 20)
        quiet(p, v)
        drag(p, to: b + 2)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 0, met: true) && close(shells(p), b))
        through(p, v)

        // Twelve past Leo's is caught at ten past.
        drag(p, to: b + 12)
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: true) && close(shells(p), b + 10))
        #expect(p.caption.display == "Now Maya has 10 more shells than Leo.")
        through(p, v)

        // Met above Leo's bar, the question asks for fewer, and Show me goes 15 below Leo's.
        #expect(p.caption.display == "Can Maya have fewer shells than Leo? Make Maya's bar shorter than Leo's.")
        p.showMe()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: true) && close(shells(p), b - 15))
        #expect(p.caption.display == "Now the question asks how many fewer. The dashed part still shows the answer.")
    }

    @Test(arguments: [TapeSample.first, TapeSample.last])
    func showMeMeetsEachGoalFromWhereTheBarIs(_ sample: Problem) throws {
        let (p, v, b) = try make(sample)
        p.showMe()
        through(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: false) && close(shells(p), b))
        p.showMe()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 1, met: true) && close(shells(p), b + 10))
        through(p, v)
        p.showMe()
        quiet(p, v)
        #expect(p.phase == .whatIf(goal: 2, met: true) && close(shells(p), b - 15) && p.haptics == 3)
    }

    @Test(arguments: [TapeSample.first, TapeSample.last])
    func theGripIsTakenWithinItsPadAndTheHandleReadsOneShell(_ sample: Problem) throws {
        let (p, v, b) = try make(sample)
        let start = Int(shells(p).rounded())
        // The pad is 24 units round the grip as drawn; 30 units out takes nothing.
        let g = grip(p)
        p.touchBegan(at: CGPoint(x: g.maxX + 30, y: g.midY))
        p.touchMoved(to: CGPoint(x: g.maxX + 90, y: g.midY))
        p.touchEnded(at: CGPoint(x: g.maxX + 90, y: g.midY))
        quiet(p, v)
        #expect(close(shells(p), start), "\(shells(p))")
        p.touchBegan(at: CGPoint(x: g.maxX + 20, y: g.midY))
        p.touchMoved(to: CGPoint(x: g.maxX + 20 + 3 * Self.unit, y: g.midY))
        p.touchEnded(at: CGPoint(x: g.maxX + 20 + 3 * Self.unit, y: g.midY))
        quiet(p, v)
        #expect(close(shells(p), start + 3), "\(shells(p))")

        // With a screen reader, the handle goes to the end of the range, where the story says one shell.
        let (q, w, _) = try make(sample, screenReader: true)
        q.moveHandle(by: -200)
        #expect(q.handle == GuidedHandle(label: "the end of Maya's bar", value: "one shell"))
        #expect(text(q, "story") == "Maya found 1 shell at the beach. Leo found \(b) shells.")
        #expect(q.phase == .whatIf(goal: 0, met: false) && w.said.count == 1)
    }
}
