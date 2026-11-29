import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript
@testable import ChalkScriptStudioCore

/// The window's preview of do it with me (EXP-14): the part, the visit, and a mark made on a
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

    @Test func theVisitChoosesTheStepsTheLearnerDoesFromTheLastBack() throws {
        let project = try project()
        let model = try openModel(project)
        model.select("subtraction")
        model.setProblem(["a": .number(54), "b": .number(26)], for: "subtraction")
        model.setPart(.doWithMe)
        #expect(model.shownVisit == 1)
        #expect(model.learnerSteps == ["count"])
        #expect(model.guided?.doSet.count == 1)

        model.setVisit(3)
        #expect(model.learnerSteps == ["takeOnes", "takeTens", "count"])
        let names = try #require(model.guided?.steps.map(\.id))
        #expect(model.guided?.doSet.sorted().map { names[$0] } == ["takeOnes", "takeTens", "count"])
        #expect(model.guided?.phase == .ready)

        // A visit past the last that differs is shown as that one.
        model.setVisit(9)
        #expect(model.shownVisit == 4)
        #expect(model.learnerSteps == model.doableSteps)

        // The visit is the window's: another document is shown in its watched part with it kept.
        model.select("equal-groups")
        #expect(model.part == .watch)
        #expect(model.guided == nil)
        #expect(model.visit == 9)
        #expect(model.shownVisit == 1)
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
        if case .miss = missed.note {} else { Issue.record("a tap in the margin above the group was not a miss") }
    }

    /// The stand-in voice of do it with me finishes a line with nothing to say at once, and
    /// reports nothing of a line after it is stopped.
    @Test func theTimedVoiceFinishesAndStops() async throws {
        let voice = TimedVoice()
        var finished = 0
        voice.say(Line(key: "a", display: "shown", spoken: nil)) { finished += 1 }
        #expect(finished == 1)
        voice.say(Line(key: "b", display: "One.", spoken: "One.")) { finished += 10 }
        voice.stop()
        voice.say(Line(key: "c", display: "Two.", spoken: "Two.")) { finished += 100 }
        try await Task.sleep(for: .seconds(ReadingTime.seconds("Two.") + 0.4))
        #expect(finished == 101)
    }
}
