import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript
@testable import ChalkScriptStudioCore

/// The window's preview of What if? (EXP-15): the part is offered for a document that has one to play, and opens on the
/// problem shown with its steps done as watched. The document is the comparison tape of the reader's fixtures.
@MainActor
struct WhatIfPreviewTests {
    static let tape = repository.appendingPathComponent("Tests/ChalkScriptTests/Document/Fixtures/compare-tape.explainer")

    /// A project of the examples and the tape, with the tape shown on 50 and 39.
    func model() throws -> (StudioModel, TemporaryProject) {
        let project = try TemporaryProject(examples: examples + [Self.tape])
        let model = try openModel(project)
        model.select("compare-tape")
        #expect(model.setProblem(["a": .number(50), "b": .number(39)], for: "compare-tape").isEmpty)
        return (model, project)
    }

    /// Plays on until `holds`, with the lines unspoken and timed by their estimate.
    func run(_ guided: GuidedPlayer, limit: Int = 6000, until holds: (GuidedPlayer) -> Bool) throws {
        var frames = 0
        while !holds(guided), frames < limit {
            guided.advance(by: 1.0 / 60)
            frames += 1
        }
        try #require(holds(guided), "the player did not get there in \(limit) frames; phase \(guided.phase)")
    }

    /// The width of Maya's bar in shells, on What if?'s scale of 620 units to 99 shells.
    func shells(_ guided: GuidedPlayer) -> Double {
        guard case let .shape(.rect(r, _), _)? = guided.scene.element("topBar")?.kind else { return .nan }
        return r.width / (620.0 / 99.0)
    }

    @Test func whatIfIsOfferedForADocumentThatHasOneAndOpensWithTheStepsDone() throws {
        let (model, project) = try model()
        _ = project
        #expect(model.hasWhatIf && model.whatIfUnavailable == nil)
        #expect(model.shownPart == .watch)

        model.setPart(.whatIf)
        let guided = try #require(model.guided)
        #expect(model.part == .whatIf && model.shownPart == .whatIf)
        #expect(guided.part == .whatIf && guided.phase == .whatIf(goal: 0, met: false))
        // The steps are done as watched: the picture has both bars and the answer's line, and no step waits.
        #expect(guided.steps.isEmpty)
        try run(guided) { !$0.moving && !$0.listening && !$0.voiceBusy }
        #expect(abs(shells(guided) - 50) < 0.01, "\(shells(guided))")
        #expect(guided.scene.element("grip") != nil)
        #expect(guided.caption.display == "Drag the end of Maya's bar. Make it just as long as Leo's.", "\(guided.caption.display)")

        // Show me meets the goal, as in an app.
        guided.press(.showMe)
        try run(guided) { $0.phase == .whatIf(goal: 0, met: true) }
        #expect(abs(shells(guided) - 39) < 0.01, "\(shells(guided))")

        model.setPart(.watch)
        #expect(model.guided == nil && model.shownPart == .watch)
    }

    @Test func thePartChosenFollowsTheLearnersPlayerIntoWhatIf() throws {
        let (model, project) = try model()
        _ = project
        model.setPart(.doWithMe)
        let guided = try #require(model.guided)
        #expect(model.shownPart == .doWithMe)
        // The learner's player goes on from the last step to What if? by itself.
        guided.jump(to: .whatIf)
        #expect(model.shownPart == .whatIf)
        model.learnerReached(guided.part)
        #expect(model.part == .whatIf)
        // Do it with me can then be chosen again, and starts from its first step.
        model.setPart(.doWithMe)
        #expect(model.guided?.part == .doWithMe && model.guided?.phase == .ready)
        // Try one is not a part of the control: the part chosen stays.
        model.guided?.jump(to: .tryOne)
        model.learnerReached(.tryOne)
        #expect(model.part == .doWithMe && model.shownPart == .doWithMe)
    }

    @Test func aDocumentWithoutAWhatIfIsNotOfferedOne() throws {
        let (model, project) = try model()
        _ = project
        model.setPart(.whatIf)
        // Another document is first shown in its watched part.
        model.select("subtraction")
        #expect(!model.hasWhatIf && model.whatIfUnavailable == nil && model.part == .watch)
        // Choosing a part the document has not got leaves the watched part chosen.
        model.setPart(.whatIf)
        #expect(model.guided == nil && model.part == .watch && model.shownPart == .watch)
    }

    @Test func aWhatIfTheWordingCannotSayIsNotOfferedAndSaysWhy() throws {
        let project = try TemporaryProject(examples: [Self.tape])
        let text = try String(contentsOf: project.url("compare-tape"), encoding: .utf8)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        var wording = try #require(json["wording"] as? [String: Any])
        var en = try #require(wording["en-US"] as? [String: Any])
        var everyday = try #require(en["everyday"] as? [String: Any])
        try #require(everyday["wi.same"] != nil)
        // A second wording that has every entry but one of What if?'s.
        everyday["wi.same"] = nil
        en["plain"] = everyday
        wording["en-US"] = en
        json["wording"] = wording
        // Keys are written in order, so that "everyday" is the first wording and the one the model opens with.
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: project.url("compare-tape"))
        let model = try openModel(project)
        model.select("compare-tape")
        #expect(model.hasWhatIf && model.whatIfUnavailable == nil)
        model.setWording("plain")
        #expect(model.player != nil && !model.hasWhatIf)
        #expect(model.whatIfUnavailable?.detail.contains("wi.same") == true, "\(String(describing: model.whatIfUnavailable))")
        model.setPart(.whatIf)
        #expect(model.guided == nil && model.part == .watch)
    }

    @Test func aDragOnAFramedPictureMovesTheBarWhereItIsShown() throws {
        let document = try #require(ExplainerDocument.read(contentsOf: Self.tape).document)
        let made = try GuidedDocument(document: document, problem: ["a": .number(50), "b": .number(39)])
        let shaped = ShapedGuided(made, ratio: 1.1).laidOut(for: CGSize(width: 500, height: 500))
        var state = try #require(shaped.whatIf).start
        state = shaped.goal(0, state).state

        // The 1000 by 560 picture is centred in the preview's shape, which is taller.
        let plain = shaped.shown.picture(whatIf: state)
        let framed = shaped.picture(whatIf: state)
        #expect(plain.camera == nil)
        let margin = (framed.size.height - plain.size.height) / 2
        #expect(margin > 100, "\(framed.size) \(plain.size)")
        guard case let .shape(.rect(grip, _), _)? = plain.element("grip")?.kind else { Issue.record("no grip"); return }

        // The grip is taken where it is shown, below where the document has it, and let go eleven shells back.
        let unit = 620.0 / 99.0
        let y = grip.midY + margin
        state = shaped.drag(.began(CGPoint(x: grip.midX, y: y)), goal: 0, state)
        for k in 1...11 { state = shaped.drag(.moved(CGPoint(x: grip.midX - Double(k) * unit, y: y)), goal: 0, state) }
        state = shaped.drag(.ended(CGPoint(x: grip.midX - 11 * unit, y: y)), goal: 0, state)
        let settled = shaped.settle(goal: 0, state, showMe: false)
        #expect(settled.met?.display == "Same length! Nobody has more, so the dashed part is gone.", "\(String(describing: settled.met))")
        #expect(abs(settled.state.value - 39) < 0.01)

        // The same touch where the document has the grip, above where it is shown, takes nothing.
        var missed = shaped.goal(0, try #require(shaped.whatIf).start).state
        missed = shaped.drag(.began(CGPoint(x: grip.midX, y: grip.midY)), goal: 0, missed)
        missed = shaped.drag(.ended(CGPoint(x: grip.midX - 11 * unit, y: grip.midY)), goal: 0, missed)
        #expect(shaped.settle(goal: 0, missed, showMe: false).met == nil)
    }

    @Test func theOptionsBarHasWhatIfInThePartControl() throws {
        let (model, project) = try model()
        _ = project
        model.setPart(.whatIf)
        let shown = try #require(model.selected)
        let bar = OptionsBar(model: model, document: shown, arrangement: .constant(.automatic), appearance: .constant(.light))
        let hosted = Hosted(bar, size: CGSize(width: 1400, height: 120))
        let buttons = hosted.elements.filter { $0.role == "AXRadioButton" }.map(\.name)
        #expect(buttons.contains("What if?") && buttons.contains("Do it with me") && buttons.contains("Watch"), "\(buttons)")
        hosted.expectNothingTaken()

        model.select("subtraction")
        let other = try #require(model.selected)
        let plain = Hosted(
            OptionsBar(model: model, document: other, arrangement: .constant(.automatic), appearance: .constant(.light)),
            size: CGSize(width: 1400, height: 120))
        #expect(!plain.elements.filter { $0.role == "AXRadioButton" }.map(\.name).contains("What if?"))
    }
}
