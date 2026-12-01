import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript
@testable import ChalkScriptStudioCore

/// The window's preview of do it with me (EXP-14): the part, the steps the learner does, and a mark made on a
/// framed picture.
@MainActor
struct GuidedPreviewTests {
    /// A project of the subtraction example and a copy of it without any `act`.
    func project() throws -> TemporaryProject {
        let project = try TemporaryProject()
        let text = try String(contentsOf: project.url("subtraction"), encoding: .utf8)
        let parsed = try JSONSerialization.jsonObject(with: Data(text.utf8))
        var json = try #require(parsed as? [String: Any])
        var steps = try #require(json["steps"] as? [String: Any])
        for (name, step) in steps {
            guard var step = step as? [String: Any] else { continue }
            step["act"] = nil
            steps[name] = step
        }
        json["steps"] = steps
        json["id"] = "watched-only"
        try JSONSerialization.data(withJSONObject: json).write(to: project.url("watched-only"))
        return project
    }

    @Test func doItWithMeIsPlayedByTheLearnersPlayerOnTheProblemShown() throws {
        let project = try project()
        let model = try openModel(project)
        model.select("subtraction")
        #expect(model.setProblem(["a": .number(54), "b": .number(26)], for: "subtraction").isEmpty)
        #expect(model.guidedUnavailable == nil)
        #expect(model.guided == nil)
        #expect(model.doableSteps == ["trade", "takeOnes", "takeTens", "count"])

        model.setPart(.doWithMe)
        let guided = try #require(model.guided)
        #expect(guided.part == .doWithMe)
        #expect(guided.phase == .ready)
        #expect(guided.steps.map(\.id) == model.stepNames)
        // The studio's own player is kept, for what reads the watched part.
        #expect(model.player != nil)

        model.setPart(.watch)
        #expect(model.guided == nil)
    }

    @Test func theLearnerDoesEveryStepUntilFadingIsChosen() throws {
        let project = try project()
        let model = try openModel(project)
        model.select("subtraction")
        model.setProblem(["a": .number(54), "b": .number(26)], for: "subtraction")
        model.setPart(.doWithMe)
        #expect(model.shownLearnerSteps == .every)
        #expect(model.stepsLearnerDoes == ["trade", "takeOnes", "takeTens", "count"])
        #expect(model.stepsLearnerDoes == model.doableSteps)
        #expect(model.guided?.doSet.count == 4)

        model.setLearnerSteps(.fading(visit: 1))
        #expect(model.stepsLearnerDoes == ["count"])
        #expect(model.guided?.doSet.count == 1)

        model.setLearnerSteps(.fading(visit: 3))
        #expect(model.stepsLearnerDoes == ["takeOnes", "takeTens", "count"])
        let names = try #require(model.guided?.steps.map(\.id))
        #expect(model.guided?.doSet.sorted().map { names[$0] } == ["takeOnes", "takeTens", "count"])
        #expect(model.guided?.phase == .ready)

        // A visit past the last that differs is shown as that one.
        model.setLearnerSteps(.fading(visit: 9))
        #expect(model.shownLearnerSteps == .fading(visit: 4))
        #expect(model.stepsLearnerDoes == model.doableSteps)

        // The choice is the window's: another document is shown in its watched part with it kept.
        model.select("equal-groups")
        #expect(model.part == .watch)
        #expect(model.guided == nil)
        #expect(model.learnerSteps == .fading(visit: 9))
        #expect(model.shownLearnerSteps == .fading(visit: 1))
    }

    @Test func aDocumentWithoutAnActSaysWhyItHasNoDoItWithMe() throws {
        let project = try project()
        let model = try openModel(project)
        model.select("watched-only")
        #expect(model.player != nil)
        #expect(model.guidedUnavailable?.reason == "No act")
        #expect(model.doableSteps.isEmpty)
        model.setPart(.doWithMe)
        #expect(model.guided == nil)
    }

    @Test func anAgentsShowReturnsTheWindowToTheWatchedPart() throws {
        let project = try project()
        let model = try openModel(project)
        model.select("subtraction")
        model.setPart(.doWithMe)
        _ = try model.show("subtraction", step: nil, problem: nil)
        #expect(model.part == .watch)
        #expect(model.guided == nil)
    }

    /// The equal-groups example is drawn on the stage, so in a square preview its picture is set
    /// in a frame with a margin above and below. A tap on a group as it is shown there is taken,
    /// and the same point without the margin taken off is not.
    @Test func aMarkOnAFramedPictureIsReadWhereItIsShown() throws {
        let document = try #require(ExplainerDocument.read(contentsOf: examples[1]).document)
        let problem = try #require(document.samples.first)
        let made = try GuidedDocument(document: document, problem: problem)
        let shaped = ShapedGuided(made, ratio: 1.1).laidOut(for: CGSize(width: 500, height: 500))
        let last = shaped.guidedSteps.lastIndex { $0.doable }
        let step = try #require(last)

        var state = shaped.start
        for k in 0..<step { state = shaped.watch(k, from: state).state }
        state = shaped.begin(step, state).state
        let act = try #require(shaped.shown.played(state.record).resolved.steps[step].act)
        let target = try #require(act.targets.first.flatMap { act.bounds[$0] })

        let plain = shaped.shown.picture(state, marking: step)
        let framed = shaped.picture(state, marking: step)
        #expect(plain.camera == nil)
        let margin = (framed.size.height - plain.size.height) / 2
        #expect(margin > 100)

        let shownAt = CGPoint(x: target.midX + (framed.size.width - plain.size.width) / 2, y: target.midY + margin)
        let taken = shaped.read(.tap(shownAt), step: step, state)
        #expect(taken.state.record != state.record)
        let missed = shaped.read(.tap(CGPoint(x: target.midX, y: target.midY)), step: step, state)
        #expect(missed.state.record == state.record)
        // A tap act's tap that takes nothing is a hint (section 15.4 of the format's reference).
        if case .hint = missed.note {} else { Issue.record("a tap in the margin above the group was not read as taking nothing") }
    }

    /// A drag step of the clock offers its handle to a screen reader through the wrapper, as the
    /// document does: named, valued as read, moved a place of rest at a time, and checked.
    @Test func aDragStepOfTheClockOffersItsHandleThroughTheWrapper() throws {
        let clock = MarkDragTests.clock
        let document = try #require(ExplainerDocument.read(contentsOf: clock).document)
        let made = try GuidedDocument(document: document, problem: ["hour": .number(8), "minute": .number(30)])
        let shaped = ShapedGuided(made, ratio: 1.1).laidOut(for: CGSize(width: 500, height: 500))
        let step = try #require(shaped.guidedSteps.firstIndex { $0.input == .drag })

        var state = shaped.start
        for k in 0..<step { state = shaped.watch(k, from: state).state }
        // Before the step opens there is no handle.
        #expect(shaped.handle(step, state) == nil)

        state = shaped.begin(step, state).state
        let handle = try #require(shaped.handle(step, state))
        #expect(handle == made.handle(step, state))
        #expect(handle.label == "the short hand")

        // One place on is one hour on, and the same place the document reaches.
        let moved = shaped.moveHandle(by: 1, step: step, state)
        #expect(moved.state.record != state.record)
        #expect(shaped.handle(step, moved.state)?.value != handle.value)
        #expect(shaped.handle(step, moved.state) == made.handle(step, moved.state))
        let back = shaped.moveHandle(by: -1, step: step, moved.state)
        #expect(shaped.handle(step, back.state) == handle)

        // Checked at the first place, which is not the right one, it is not done and the step stays open.
        let checked = shaped.checkHandle(step, moved.state)
        if case .hint = checked.note {} else { Issue.record("a handle checked short of the 8 did not hint") }
        #expect(checked.state.record.steps["hour"]?.done == false && shaped.handle(step, checked.state) != nil)

        // Seven places further on is the 8, and checking it there is right.
        var at = moved.state
        for _ in 0..<7 { at = shaped.moveHandle(by: 1, step: step, at).state }
        #expect(shaped.handle(step, at)?.value == "pointing to the eight")
        let right = shaped.checkHandle(step, at)
        #expect(right.state.record.steps["hour"]?.done == true)
    }

    /// A drag on the preview reaches the document through the wrapper: without this the clock's hands could not be turned with the mouse.
    @Test func aDragOnThePreviewReachesTheDocumentThroughTheWrapper() throws {
        let document = try #require(ExplainerDocument.read(contentsOf: MarkDragTests.clock).document)
        let made = try GuidedDocument(document: document, problem: ["hour": .number(8), "minute": .number(30)])
        let shaped = ShapedGuided(made, ratio: 1.1).laidOut(for: CGSize(width: 500, height: 500))
        let step = try #require(shaped.guidedSteps.firstIndex { $0.input == .drag })
        var state = shaped.start
        for k in 0..<step { state = shaped.watch(k, from: state).state }
        state = shaped.begin(step, state).state

        // Drags from each place of a grid over the framed picture to the place opposite it: before
        // the wrapper passed a drag on, every one was ignored; now at least one takes hold of the hand.
        let size = shaped.picture(state, marking: step).size
        var turned = 0
        let n = 12
        for i in 0..<n { for j in 0..<n {
            let from = CGPoint(x: size.width * (CGFloat(i) + 0.5) / CGFloat(n), y: size.height * (CGFloat(j) + 0.5) / CGFloat(n))
            let to = CGPoint(x: size.width - from.x, y: size.height - from.y)
            var at = state
            for drag in [Drag.began(from), .moved(to), .ended(to)] {
                at = shaped.read(drag, step: step, at).state
                if at != state { turned += 1 }
            }
        } }
        #expect(turned > 0)
    }
}
