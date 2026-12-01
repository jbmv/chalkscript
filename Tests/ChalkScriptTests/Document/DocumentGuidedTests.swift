import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// A document's do it with me (EXP-14, section 15 of the format's reference), driven through the
// guided player without a view, on the two example documents.

@MainActor
struct DocumentGuidedTests {
    typealias Problem = [String: DocumentValue]

    static let subtraction = DocumentFixture.values(("a", 54), ("b", 26))
    static let groups = DocumentFixture.values(("a", 3), ("b", 4))

    func make(
        _ doc: ExplainerDocument = DocumentFixture.subtraction, _ problem: Problem = Self.subtraction, learnerSteps: LearnerSteps = .every, area: CGSize? = nil
    ) throws -> (GuidedPlayer, RecordingVoice, GuidedDocument) {
        let lesson = try GuidedDocument.lesson(document: doc, watching: problem, area: area)
        let voice = RecordingVoice()
        let player = GuidedPlayer(lesson: lesson, voice: voice, labels: Fixture.guidedLabels, learnerSteps: learnerSteps, drivesItself: false)
        player.jump(to: .doWithMe)
        return (player, voice, lesson.doWithMe)
    }

    /// Runs the clock and the voice until the player reaches `phase`, without finishing a line
    /// said as it gets there.
    func runOn(_ p: GuidedPlayer, _ v: RecordingVoice, to phase: GuidedPlayer.Phase, limit: Int = 40_000) {
        var frames = 0
        while p.phase != phase, frames < limit {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.phase == phase)
    }

    /// Starts do it with me, or goes on in it, until the viewer can mark step `k`: its instruction
    /// has been said and its opening has played.
    func reach(_ p: GuidedPlayer, _ v: RecordingVoice, _ k: Int) {
        if p.phase == .ready { p.primary() }
        runOn(p, v, to: .doing(k))
        var frames = 0
        while !p.readsMarks, frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.readsMarks)
    }

    /// Plays out what the last mark began, while the step stays open.
    func play(_ p: GuidedPlayer, _ v: RecordingVoice) {
        guard case let .doing(k) = p.phase else { return }
        var frames = 0
        while p.phase == .doing(k), p.moving || p.voiceBusy || v.busy, frames < 20_000 {
            v.finish()
            p.advance(by: 1.0 / 60)
            frames += 1
        }
    }

    /// The bounds of `element[index]` as a step that reads it opened.
    func box(_ g: GuidedDocument, _ element: String, _ index: Int) -> CGRect {
        let i = DocumentInstance(element, index)
        for s in g.explainer.resolved.steps { if let b = s.act?.bounds[i] { return b } }
        Issue.record("no step reads \(i)")
        return .zero
    }

    func middle(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    /// A line drawn down through every piece, from above the first to below the last.
    func down(_ pieces: CGRect...) -> Mark {
        let x = pieces[0].midX
        return .stroke([CGPoint(x: x, y: pieces.map(\.minY).min()! - 6), CGPoint(x: x, y: pieces.map(\.maxY).max()! + 6)])
    }

    /// A line drawn across every piece, from left of the first to right of the last.
    func across(_ pieces: CGRect...) -> Mark {
        let y = pieces[0].midY
        return .stroke([CGPoint(x: pieces.map(\.minX).min()! - 6, y: y), CGPoint(x: pieces.map(\.maxX).max()! + 6, y: y)])
    }

    func said(_ v: RecordingVoice) -> [String] { v.said.map(\.display) }

    // MARK: the problem done with the viewer

    @Test func doItWithMeIsPlayedOnTheProblemOfTheKindThatSection55Picks() throws {
        let doc = DocumentFixture.subtraction
        let picked = doc.problemsOfKind(Self.subtraction)
        #expect(picked.doWithMe == DocumentFixture.values(("a", 66), ("b", 47)))
        #expect(picked.tryOne == DocumentFixture.values(("a", 73), ("b", 35)))
        let (_, _, g) = try make()
        #expect(g.problem == picked.doWithMe)
        // A document without `kind` uses the problem itself for both.
        let tiny = try #require(read(DocumentFixture.tiny).document)
        let one = DocumentFixture.values(("a", 2))
        #expect(tiny.problemsOfKind(one) == (doWithMe: one, tryOne: one))
    }

    @Test func theStepsWithActAreTheOnesTheViewerCanDo() throws {
        let (p, _, g) = try make()
        #expect(g.guidedSteps.map(\.id) == ["show", "short", "trade", "takeOnes", "takeTens", "count"])
        #expect(g.guidedSteps.map(\.doable) == [false, false, true, true, true, true])
        #expect(p.parts == [.watch, .doWithMe, .tryOne])
        #expect(p.caption.display == "Now let's do one together: 66 minus 47.")
    }

    // MARK: subtraction, every step done by the viewer

    @Test func subtractionDoItWithMePlaysEachStepFromTheViewersMarks() throws {
        let (p, v, g) = try make()
        #expect(p.doSet == [2, 3, 4, 5])
        let ten = (0..<6).map { box(g, "ten", $0) }
        let one = (0..<6).map { box(g, "one", $0) }
        let boxed = (0..<10).map { box(g, "boxed", $0) }

        // Trade: a stroke through any whole ten (then: watch, bind: traded).
        p.primary()
        runOn(p, v, to: .doing(2))
        #expect(p.listening && p.caption.display == "We need more ones. Break one ten: draw a line through a ten.")
        p.mark(down(ten[0]))
        #expect(p.note == nil && p.scene.element("act.ink.0") == nil, "a mark made while the instruction is said is ignored")
        reach(p, v, 2)
        p.mark(.tap(middle(ten[0])))
        #expect(p.note?.display == "Draw a line through a ten to break it." && !p.showMeUrged)
        #expect(said(v).last == "Draw a line through a ten to break it.")
        play(p, v)
        p.mark(across(one[0]))
        #expect(p.note?.display == "That one is a one. Draw a line through a ten. Or tap Show me." && p.showMeUrged)
        play(p, v)
        p.mark(.stroke([CGPoint(x: 600, y: 480), CGPoint(x: 680, y: 500)]))
        #expect(p.note?.display == "Draw a line right through one ten. Or tap Show me.")
        play(p, v)
        // The first whole ten, where the watched part trades the last.
        p.mark(down(ten[0]))
        #expect(p.note == nil)
        runOn(p, v, to: .paused(2))
        #expect(said(v).contains("Now we have 16 ones. That's enough!"))
        #expect(!said(v).contains("Now we have 16 ones!"), "the step's own line is not said: its instruction was")
        guard case let .arrow(points, progress, _)? = p.scene.element("arrow")?.kind else { Issue.record("no arrow"); return }
        #expect(abs(points[0].x - ten[0].midX) < 0.5 && progress == 1, "the arrow comes from the ten the viewer broke")
        guard case let .ink(_, op)? = p.scene.element("act.ink.0")?.kind else { Issue.record("the stroke is not kept"); return }
        #expect(op == .trade)
        #expect(p.scene.element("ten.0")?.opacity == Components.ghostOpacity && p.scene.element("ten.5")?.opacity == 1)

        // Take ones: lines across the ones, several to a line (many), 7 in all (need), tallied.
        reach(p, v, 3)
        #expect(p.tally == Tally(0, of: 7, op: .subtract))
        p.mark(.tap(middle(one[0])))
        #expect(p.note?.display == "Draw a line across a one to cross it out.")
        play(p, v)
        p.mark(down(one[0], one[1], one[2], one[3], one[4]))
        #expect(p.tally == Tally(5, of: 7, op: .subtract) && p.note == nil)
        play(p, v)
        let heard = v.said.count
        p.mark(across(one[0]))
        #expect(p.tally?.done == 5 && v.said.count == heard, "a mark on a target already taken is ignored")
        let misses = p.misses
        p.mark(down(boxed[0], boxed[2], boxed[4]))
        #expect(p.note?.display == "That's more than we need. Cross out 2 more, one at a time.")
        #expect(p.tally?.done == 5, "a stroke that takes too many takes none")
        #expect(p.misses == misses && v.said.count == heard, "a stroke that takes too many is a hint: shown, not said, not counted")
        play(p, v)
        p.mark(down(ten[1]))
        #expect(p.note?.display == "We're crossing out ones now. Cross out a one. Or tap Show me.")
        play(p, v)
        p.mark(across(one[5]))
        play(p, v)
        p.mark(across(boxed[0]))
        runOn(p, v, to: .paused(3))
        #expect(said(v).last == "The ones are crossed out.")
        for k in 0..<5 { #expect(p.scene.element("one.\(k)")?.opacity == Components.ghostOpacity) }
        #expect(p.scene.element("boxed.0")?.opacity == Components.ghostOpacity && p.scene.element("boxed.1")?.opacity == 1)

        // Take tens: the ten the viewer broke is not a whole ten any more.
        reach(p, v, 4)
        p.mark(down(ten[0]))
        #expect(p.note?.display == "Draw a line right across a ten.")
        play(p, v)
        p.mark(across(boxed[1]))
        #expect(p.note?.display == "We're crossing out tens now. Cross out a ten. Or tap Show me.")
        play(p, v)
        p.mark(across(ten[1], ten[2], ten[3], ten[4]))
        runOn(p, v, to: .paused(4))
        #expect(said(v).last == "The tens are crossed out.")
        #expect(p.scene.element("ten.5")?.opacity == 1 && p.scene.element("ten.4")?.opacity == Components.ghostOpacity)

        // Count: what is left is gathered first (begin), then touched, tens first (order), each
        // count said at once (interrupts); then the join and the answer (done).
        runOn(p, v, to: .doing(5))
        v.finish()
        #expect(!p.listening && p.moving && !p.readsMarks, "the viewer's touches wait for the pieces to gather")
        reach(p, v, 5)
        let cten = box(g, "cten", 0)
        let cone = (0..<9).map { box(g, "cone", $0) }
        p.mark(.tap(middle(cone[0])))
        #expect(p.note?.display == "Count the tens first.")
        play(p, v)
        let stops = v.stops
        p.mark(.tap(middle(cten)))
        #expect(said(v).last == "10" && v.stops > stops, "the count cuts off what was being said")
        for (k, r) in cone.enumerated() {
            p.mark(.tap(middle(r)))
            #expect(said(v).last == "\(k + 1)")
        }
        runOn(p, v, to: .paused(5))
        #expect(said(v).suffix(2) == ["10 plus 9 is 19.", "66 minus 47 is 19!"])
        #expect(p.primaryControl == .tryOne && p.shownSteps.isEmpty)
    }

    // MARK: misses, Show me and the rules of a mark

    @Test func aSecondMissOffersShowMeAndShowMePlaysTheStep() throws {
        let (p, v, g) = try make(learnerSteps: .fading(visit: 1))
        reach(p, v, 5)
        let cone = box(g, "cone", 0)
        p.mark(.tap(middle(cone)))
        #expect(p.note?.display == "Count the tens first." && !p.showMeUrged)
        play(p, v)
        p.mark(.tap(middle(cone)))
        #expect(p.note?.display == "Count the tens first. Or tap Show me." && p.showMeUrged)
        play(p, v)
        p.showMe()
        #expect(p.phase == .playing(5) && p.shownSteps == [5])
        runOn(p, v, to: .paused(5))
        #expect(said(v).suffix(1) == ["66 minus 47 is 19!"])
        guard case let .total(text, _, _)? = p.scene.element("total")?.kind else { Issue.record("no total"); return }
        #expect(text == "19")
    }

    @Test func aStrokeAndATapAreReadAsSection153Says() throws {
        let (p, v, g) = try make(learnerSteps: .fading(visit: 4))
        reach(p, v, 2)
        let ten = box(g, "ten", 3)
        // Less of the line inside the ten than 0.6 of its width: it takes nothing.
        p.mark(.stroke([CGPoint(x: ten.midX, y: ten.midY), CGPoint(x: ten.midX, y: ten.midY + 0.5 * ten.width)]))
        #expect(p.note?.display == "Draw a line right through one ten.")
        play(p, v)
        // A touch that moves less than 14 units and ends at once is a tap, not a stroke.
        p.touchBegan(at: middle(ten))
        p.touchMoved(to: CGPoint(x: ten.midX + 5, y: ten.midY + 5))
        p.touchEnded(at: CGPoint(x: ten.midX + 6, y: ten.midY + 6))
        #expect(p.note?.display == "Draw a line through a ten to break it. Or tap Show me.")
        play(p, v)
        // A touch drawn down the ten is a stroke that takes it.
        p.touchBegan(at: CGPoint(x: ten.midX, y: ten.minY))
        p.touchMoved(to: middle(ten))
        p.touchEnded(at: CGPoint(x: ten.midX, y: ten.maxY))
        runOn(p, v, to: .paused(2))
        guard case let .arrow(points, _, _)? = p.scene.element("arrow")?.kind else { Issue.record("no arrow"); return }
        #expect(abs(points[0].x - ten.midX) < 0.5)
    }

    /// On a tap act, a tap that takes nothing and a stroke are not misses; the count act gives no line for
    /// either, so nothing is shown and the instruction is not said again (section 15.4).
    @Test func onATapActATapOnNothingAndAStrokeWithNoLineAreIgnored() throws {
        let (p, v, g) = try make(learnerSteps: .fading(visit: 1))
        reach(p, v, 5)
        let cten = box(g, "cten", 0)
        let heard = v.said.count
        p.mark(.tap(CGPoint(x: cten.minX - 120, y: cten.midY)))
        #expect(p.note == nil && p.misses == 0 && v.said.count == heard)
        p.mark(across(cten))
        #expect(p.note == nil && p.misses == 0 && !p.showMeUrged && v.said.count == heard)
        #expect(p.ink.allSatisfy { $0.fadingSince != nil }, "the stroke fades")
        p.mark(.tap(middle(cten)))
        #expect(said(v).last == "10")
    }

    /// A stroke that takes too many, on an act with no `tooMany` line, shows nothing and is not counted.
    @Test func aStrokeThatTakesTooManyWithNoLineShowsNothing() throws {
        let doc = try #require(read(DocumentFixture.subtraction.json.setting("/steps/takeTens/act/misses/tooMany", nil)).document)
        let (p, v, g) = try make(doc, learnerSteps: .fading(visit: 2))
        reach(p, v, 4)
        let ten = (0..<5).map { box(g, "ten", $0) }
        let heard = v.said.count
        p.mark(across(ten[0], ten[1], ten[2], ten[3], ten[4]))
        #expect(p.note == nil && p.misses == 0 && p.tally?.done == 0 && v.said.count == heard)
        p.mark(across(ten[0], ten[1], ten[2], ten[3]))
        runOn(p, v, to: .paused(4))
        #expect(said(v).last == "The tens are crossed out.")
    }

    /// A stroke across the four tens the step needs that runs on into a fifth is a slip of the hand: the four
    /// are crossed out, the `slip` line says how many, and the stroke kept on the drawing stops short of the
    /// fifth. A stroke right through the fifth is the `tooMany` hint (section 15.3).
    @Test func aStrokeThatSlipsIntoOneTenMoreCrossesOutTheFourAndIsTrimmed() throws {
        let (p, v, g) = try make(learnerSteps: .fading(visit: 2))
        reach(p, v, 4)
        let ten = (0..<5).map { box(g, "ten", $0) }
        let y = ten[0].midY
        p.mark(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[4].maxX + 10, y: y)]))
        #expect(p.note?.display == "That's more than we need. Cross out 4 more, one at a time." && p.tally?.done == 0)
        p.mark(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[4].minX + 12, y: y)]))
        #expect(p.note?.display == "It looks like you meant to cross out 4. Good." && p.misses == 0 && p.tally?.done == 4)
        runOn(p, v, to: .paused(4))
        #expect(said(v).suffix(2) == ["It looks like you meant to cross out 4. Good.", "The tens are crossed out."])
        #expect(p.scene.element("ten.4")?.opacity == 1 && p.scene.element("ten.3")?.opacity == Components.ghostOpacity)
        guard case let .ink(points, _)? = p.scene.element("act.ink.0")?.kind else { Issue.record("the stroke is not kept"); return }
        #expect(points.map(\.x).max().map { abs($0 - (ten[4].minX - 4)) < 0.01 } == true, "\(points)")
    }

    /// A document whose act gives no `slip` line says nothing for the slip, and the stroke is still read as right.
    @Test func aSlipWithNoLineSaysNothing() throws {
        let doc = try #require(read(DocumentFixture.subtraction.json.setting("/steps/takeTens/act/misses/slip", nil)).document)
        let (p, v, g) = try make(doc, learnerSteps: .fading(visit: 2))
        reach(p, v, 4)
        let ten = (0..<5).map { box(g, "ten", $0) }
        let heard = v.said.count
        p.mark(.stroke([CGPoint(x: ten[0].minX - 10, y: ten[0].midY), CGPoint(x: ten[4].minX + 12, y: ten[0].midY)]))
        #expect(p.note == nil && p.tally?.done == 4)
        runOn(p, v, to: .paused(4))
        #expect(said(v).dropFirst(heard) == ["The tens are crossed out."])
    }

    // MARK: equal groups: taps, in any order

    /// A voice that keeps time by the player's clock (`EstimatedVoice`) finishes an instruction
    /// said while no motion plays, so the step opens for marks: the runner moves the voice's time
    /// while a line is said, not only while a motion runs.
    @Test func anInstructionSaidWithNoMotionEndsWithTheEstimatedVoice() throws {
        let lesson = try GuidedDocument.lesson(document: DocumentFixture.equalGroups, watching: Self.groups, area: nil)
        let p = GuidedPlayer(lesson: lesson, voice: EstimatedVoice(), labels: Fixture.guidedLabels, learnerSteps: .every, drivesItself: false)
        p.jump(to: .doWithMe)
        p.primary()
        var frames = 0
        while p.phase != .doing(2), frames < 40_000 {
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(p.phase == .doing(2))
        frames = 0
        while !p.readsMarks, frames < 20_000 {
            p.advance(by: 1.0 / 60)
            frames += 1
        }
        #expect(!p.moving && !p.voiceBusy)
        #expect(!p.listening && p.readsMarks, "the instruction ended and the step opened for marks")
    }

    /// The same with the player moving its own clock, as the Studio's does: nothing but real time
    /// passes while the instruction is said, and the step opens.
    @Test func anInstructionSaidWithNoMotionEndsWhenThePlayerDrivesItself() async throws {
        let lesson = try GuidedDocument.lesson(document: DocumentFixture.equalGroups, watching: Self.groups, area: nil)
        let p = GuidedPlayer(lesson: lesson, voice: EstimatedVoice(), labels: Fixture.guidedLabels, learnerSteps: .every, drivesItself: true)
        p.jump(to: .doWithMe)
        p.jump(toStep: 2)
        #expect(p.phase == .doing(2) && p.listening && !p.moving)
        var waited = 0.0
        while !p.readsMarks, waited < 15 {
            try await Task.sleep(for: .milliseconds(100))
            waited += 0.1
        }
        #expect(p.readsMarks, "the instruction ended in real time")
        p.stop()
    }

    @Test func equalGroupsCountsEachGroupTouched() throws {
        let doc = DocumentFixture.equalGroups
        let (p, v, g) = try make(doc, Self.groups)
        let a = g.problem["a"]?.integer ?? 0
        let b = g.problem["b"]?.integer ?? 0
        #expect(p.doSet == [2] && a > 0 && b > 0)
        reach(p, v, 2)
        #expect(p.caption.display == "Touch each group to count on \(b).")
        let ring = (0..<a).map { box(g, "ring", $0) }
        // A stroke, and a tap outside every ring by more than its pad of 12, are hints on a tap act: shown and
        // not said, and not counted, so Show me is not urged (section 15.4).
        let heardFirst = v.said.count
        p.mark(across(ring[0]))
        #expect(p.note?.display == "Touch a group to count it." && p.misses == 0 && v.said.count == heardFirst)
        play(p, v)
        p.mark(.tap(CGPoint(x: ring[0].minX - 14, y: ring[0].midY)))
        #expect(p.note?.display == "Touch a group to count it." && p.misses == 0 && !p.showMeUrged && v.said.count == heardFirst)
        play(p, v)
        // Within the pad of the last ring: taken, and counted as the first group.
        p.mark(.tap(CGPoint(x: ring[a - 1].maxX + 10, y: ring[a - 1].midY)))
        #expect(said(v).last == "\(b)" && p.note == nil)
        play(p, v)
        let heard = v.said.count
        p.mark(.tap(middle(ring[a - 1])))
        #expect(v.said.count == heard, "a group already counted is ignored")
        for k in 0..<(a - 1) {
            p.mark(.tap(middle(ring[k])))
            #expect(said(v).last == "\((k + 2) * b)")
        }
        runOn(p, v, to: .paused(2))
        #expect(said(v).last == "\(a) times \(b) is \(a * b)!")
    }

    /// The groups whose dots are all drawn counted: group `k` is `dot[k * b]` to `dot[k * b + b - 1]`.
    func countedGroups(_ p: GuidedPlayer, a: Int, b: Int) -> Set<Int> {
        Set((0..<a).filter { k in
            (0..<b).allSatisfy { j in
                if case let .circle(_, look)? = p.scene.element("dot.\(k * b + j)")?.kind { return look == .counted }
                return false
            }
        })
    }

    /// The learner touches the groups in any order; each touch tints the dots of the group touched,
    /// and the count goes on from the groups counted before (section 13.13: `index` and `i`).
    @Test func equalGroupsTouchedInAnyOrderTintTheGroupTouched() throws {
        let a = try make(DocumentFixture.equalGroups, Self.groups).2.problem["a"]?.integer ?? 0
        #expect(a >= 2)
        // The last group first, the groups from the second on and then the first, and in order.
        for order in [Array((0..<a).reversed()), Array(1..<a) + [0], Array(0..<a)] {
            let (p, v, g) = try make(DocumentFixture.equalGroups, Self.groups)
            let b = g.problem["b"]?.integer ?? 0
            reach(p, v, 2)
            #expect(countedGroups(p, a: a, b: b).isEmpty)
            let ring = (0..<a).map { box(g, "ring", $0) }
            for (n, k) in order.enumerated() {
                p.mark(.tap(middle(ring[k])))
                play(p, v)
                #expect(said(v).compactMap { Int($0) } == (1...(n + 1)).map { $0 * b }, "the count is of the groups taken, in \(order)")
                #expect(countedGroups(p, a: a, b: b) == Set(order.prefix(n + 1)), "the dots of the groups touched, in \(order)")
            }
        }
    }

    /// The watched part takes the groups in order, where `index` is `i`.
    @Test func equalGroupsWatchedTintsEachGroupAsItIsCounted() throws {
        let e = try DocumentExplainer(document: DocumentFixture.equalGroups, problem: Self.groups)
        let step = try #require(e.resolved.steps.first { $0.name == "skip" })
        let count = try #require(step.actions.first { $0.name == "count" })
        #expect(count.iterations.count == 3)
        for it in count.iterations {
            #expect(it.locals["index"] == it.locals["i"] && it.instance == DocumentInstance("ring", it.index))
            let look = try #require(it.actions.first { $0.name == "look" })
            #expect(look.targets == (0..<4).map { DocumentInstance("dot", it.index * 4 + $0) })
        }
    }

    /// `index` is a local of an `each` and is reserved: an act's `then` object has no current
    /// instance, and neither a document value nor an each's `let` may take the name.
    @Test func indexIsInScopeOnlyInAnEach() throws {
        let doc = try JSONValue.parse(DocumentFixture.data("equal-groups.explainer"))
        #expect(read(doc).findings.isEmpty)
        let look = try JSONValue.parse(#"{"do": "look", "target": "slice(dot, index * b, b)", "value": "counted"}"#)
        has(read(doc.setting("/steps/skip/act/then", look)), .error, .expr, "/steps/skip/act/then/target", "'index' is not in scope here")
        has(read(doc.setting("/steps/skip/actions/count/let/index", .string("i"))), .error, .schema,
            "/steps/skip/actions/count/let/index", "reserved")
        has(read(doc.setting("/let/index", .number(1))), .error, .schema, "/let/index", "reserved")
    }

    // MARK: fading over visits (EXP-14)

    @Test func theViewerDoesEveryStepWithAnActByDefault() throws {
        let g = try GuidedDocument(document: DocumentFixture.subtraction, problem: Self.subtraction)
        let lesson = GuidedLesson(watch: g, doWithMe: g, tryOne: g)
        let p = GuidedPlayer(lesson: lesson, voice: RecordingVoice(), labels: Fixture.guidedLabels, drivesItself: false)
        #expect(p.doSet == [2, 3, 4, 5])
    }

    @Test func fadingAtAVisitFadesBackward() throws {
        // An app that fades passes the visit; on the first the viewer does the last step, and one
        // more on each visit, until they do all four.
        for (visit, does) in [(1, [5]), (2, [4, 5]), (4, [2, 3, 4, 5]), (6, [2, 3, 4, 5])] {
            let (p, v, _) = try make(learnerSteps: .fading(visit: visit))
            #expect(p.doSet == Set(does), "visit \(visit)")
            #expect(p.dots.map(\.learnerDoes) == (0..<6).map { does.contains($0) })
            // The steps before the first the viewer does play by themselves.
            reach(p, v, does[0])
            #expect((0..<does[0]).allSatisfy { !p.learnerDoes($0) })
        }
    }

    // MARK: the camera

    @Test func inTheTallLayoutMarksWaitForTheCameraToLand() throws {
        let (p, v, _) = try make(learnerSteps: .fading(visit: 1), area: CGSize(width: 480, height: 800))
        p.primary()
        runOn(p, v, to: .doing(5))
        v.finish()
        // Gathering, then the camera's move to the count area (doShot), before any touch is read.
        var moved = false
        while p.moving {
            #expect(!p.readsMarks)
            if p.scene.camera?.shot == "count" { moved = true }
            p.advance(by: 1.0 / 60)
            v.finish()
        }
        #expect(moved && p.readsMarks && p.scene.camera?.shot == "count")
    }

    // MARK: what is refused

    @Test func aWordingWithoutDoItWithMesLinesAndSkippablePlaybackAreRefused() {
        let doc = DocumentFixture.subtraction
        #expect(throws: DocumentRefusal.self) { try GuidedDocument(document: doc, problem: Self.subtraction, wording: "formal") }
        #expect(throws: DocumentRefusal.self) {
            try GuidedDocument(document: doc, problem: Self.subtraction, playback: DocumentPlayback(control: .skippable))
        }
    }

    @Test func aTallyInARoleThatIsNotAnOperationsIsRefusedAndNotApproximated() throws {
        let pencil = try #require(read(DocumentFixture.subtraction.json.setting("/steps/takeOnes/act/tally", .string("pencil"))).document)
        let refusal = #expect(throws: DocumentRefusal.self) { try GuidedDocument(document: pencil, problem: Self.subtraction) }
        #expect(refusal?.findings.first?.code == .capability && refusal?.findings.first?.path == "/steps/takeOnes/act/tally")
        // The watched part does not read `act`, and plays as before.
        #expect(throws: Never.self) { try DocumentExplainer(document: pencil, problem: Self.subtraction) }
    }

    // MARK: a printout

    /// Prints, for the subtraction document on its do-it-with-me problem, the steps the viewer does
    /// on visits 1 to 4, and what a wrong mark and then a right mark on the first of them produce.
    /// Run it alone with `swift test --filter DocumentGuidedTests/walkthrough`.
    @Test func walkthrough() throws {
        var out: [String] = []
        for visit in 1...4 {
            let (p, v, g) = try make(learnerSteps: .fading(visit: visit))
            let names = p.steps.map(\.id)
            let problem = g.problem.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }.joined(separator: ", ")
            out.append("visit \(visit), on \(problem): the viewer does \(p.doSet.sorted().map { names[$0] }.joined(separator: ", "))")
            guard let first = p.doSet.min() else { continue }
            reach(p, v, first)
            out.append("  \(names[first]), instruction: \"\(p.caption.display)\"")
            let (wrong, right) = marks(for: names[first], g)
            p.mark(wrong.mark)
            out.append("  wrong mark, \(wrong.what): a miss, note \"\(p.note?.display ?? "")\", said \"\(said(v).last ?? "")\"")
            play(p, v)
            let before = v.said.count
            p.mark(right.mark)
            let taken = p.note == nil
            play(p, v)
            let lines = v.said.dropFirst(before).map { "\"\($0.display)\"" }
            let tally = p.tally.map { ", tally \($0.done) of \($0.of)" } ?? ""
            let done = p.phase == .doing(first) ? "the step stays open" : "the step is done"
            out.append("  right mark, \(right.what): \(taken ? "taken" : "not taken")\(tally), \(done); said \(lines.isEmpty ? "nothing" : lines.joined(separator: ", "))")
        }
        print(out.joined(separator: "\n"))
        #expect(out.count == 16)
    }

    /// A wrong mark and a right one for the first mark of a subtraction step, with what each is.
    func marks(for step: String, _ g: GuidedDocument) -> (wrong: (mark: Mark, what: String), right: (mark: Mark, what: String)) {
        switch step {
        case "trade": ((.tap(middle(box(g, "ten", 0))), "a tap on ten[0]"), (down(box(g, "ten", 0)), "a line down ten[0]"))
        case "takeOnes": ((down(box(g, "ten", 0)), "a line down ten[0]"), (down(box(g, "one", 1), box(g, "one", 2)), "a line down one[1] and one[2]"))
        case "takeTens": ((across(box(g, "boxed", 9)), "a line across boxed[9]"), (down(box(g, "ten", 0)), "a line down ten[0]"))
        default: ((.tap(middle(box(g, "cone", 0))), "a tap on cone[0]"), (.tap(middle(box(g, "cten", 0))), "a tap on cten[0]"))
        }
    }
}
