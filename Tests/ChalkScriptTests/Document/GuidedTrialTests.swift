import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// The marks an author's tool makes in a step of a document's do it with me (EXP-14, EXP-19; sections
// 15.3 and 15.4 of the format's reference), on the subtraction example's do-it-with-me problem.

struct GuidedTrialTests {
    static let problem = DocumentFixture.values(("a", 54), ("b", 26))

    func open(_ step: String, learnerSteps: LearnerSteps = .every) throws -> GuidedTrial {
        try GuidedTrial.open(document: DocumentFixture.subtraction, problem: Self.problem, step: step, learnerSteps: learnerSteps)
    }

    func name(_ outcome: GuidedTrial.Attempt.Outcome) -> String {
        switch outcome {
        case let .took(ids): "took \(ids.joined(separator: ","))"
        case let .missed(kind, _): "missed \(kind)"
        case let .hint(kind, _): "hint \(kind)"
        case let .passedOver(kind): "passed over \(kind)"
        case .ignored: "ignored"
        case .closed: "closed"
        }
    }

    // MARK: opening a step

    @Test func aStepOpensAsTheViewerMeetsItWithItsTargetsAndMisses() throws {
        let t = try open("trade")
        let o = t.opening
        #expect(o.step == "trade" && o.input == "stroke" && o.need == 1 && o.many == false)
        #expect(o.targets.map(\.id) == (0..<5).map { "ten[\($0)]" })
        #expect(o.targets.allSatisfy { $0.box.width > 0 && $0.box.height > 0 })
        #expect(o.misses.map(\.key) == ["tap", "one + boxed", "nothing"])
        #expect(o.misses[1].instances?.isEmpty == false)
        #expect(!o.instruction.display.isEmpty)
        #expect(o.learnerSteps == .every && o.firstVisit == 4 && o.earlier.isEmpty)
    }

    @Test func theStepsBeforeItThatTheViewerDoesAreDoneRight() throws {
        let t = try open("takeTens", learnerSteps: .fading(visit: 3))
        #expect(t.opening.firstVisit == 2 && t.opening.learnerSteps == .fading(visit: 3) && t.opening.earlier == ["takeOnes"])
        // At the first visit it does, the steps before it are watched.
        #expect(try open("takeTens", learnerSteps: .fading(visit: 2)).opening.earlier.isEmpty)
        // Without fading the viewer does every step with an act.
        #expect(try open("takeTens").opening.earlier == ["trade", "takeOnes"])
    }

    @Test func aVisitBeforeTheViewerDoesTheStepIsRefusedWithTheFirstThatDoes() {
        let refusal = #expect(throws: GuidedTrial.Refusal.self) { _ = try open("trade", learnerSteps: .fading(visit: 2)) }
        #expect(refusal?.message.contains("visit 4") == true && refusal?.message.contains("only takeTens, count") == true, "\(refusal?.message ?? "")")
    }

    @Test func aStepThatHasNoActOrThatTheProblemLacksIsRefusedWithWhatThereIs() {
        let noAct = #expect(throws: GuidedTrial.Refusal.self) { _ = try open("show") }
        #expect(noAct?.message.contains("has no act") == true && noAct?.message.contains("trade, takeOnes, takeTens, count") == true, "\(noAct?.message ?? "")")
        let missing = #expect(throws: GuidedTrial.Refusal.self) { _ = try open("enough") }
        #expect(missing?.message.contains("does not have the step enough") == true, "\(missing?.message ?? "")")
        let unknown = #expect(throws: GuidedTrial.Refusal.self) { _ = try open("nothing") }
        #expect(unknown?.message.contains("no step nothing") == true)
    }

    // MARK: the marks

    @Test func aRightMarkTakesTheTargetSaysWhatItPlaysAndFinishesTheStep() throws {
        var t = try open("trade")
        let made = try t.make(.strokeOn(["ten[0]"]))
        #expect(made.outcome == .took(["ten[0]"]) && made.finished && t.finished)
        #expect(made.takenInAll == 1 && made.plays > 0 && !made.changed.isEmpty)
        #expect(made.said.map(\.display).contains { !$0.isEmpty })
        // The step reads no more marks once it is done.
        let again = try t.make(.strokeOn(["ten[1]"]))
        #expect(again.outcome == .closed)
    }

    @Test func aMarkOfTheWrongKindIsTheMissTheDocumentNames() throws {
        var t = try open("trade")
        let tap = try t.make(.tapOn("ten[0]"))
        guard case let .missed(kind, line) = tap.outcome else { Issue.record("\(tap.outcome)"); return }
        #expect(kind == "tap" && line.display == (t.opening.misses.first { $0.key == "tap" }?.line?.display ?? "?"))
        #expect(tap.because.first?.contains("asks for a stroke") == true && tap.takenInAll == 0 && !tap.finished)
    }

    @Test func aMarkOnWhatASelectionHoldsIsThatMissAndNamesIt() throws {
        var t = try open("takeOnes", learnerSteps: .fading(visit: 3))
        let ten = try t.make(.strokeOn(["ten[0]"]))
        #expect(name(ten.outcome) == "missed whole(ten)", "\(name(ten.outcome))")
        #expect(ten.because.first?.contains("which the miss 'whole(ten)' selects") == true, "\(ten.because)")
    }

    @Test func aMarkThatTakesNothingNamesTheNearestTargetAndWhatItLacked() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        let box = try #require(t.opening.targets.first).box
        // A tap where a stroke is asked for says so; a stroke well off every target is a miss of 'nothing'.
        let far = try t.make(.stroke([CGPoint(x: box.minX - 200, y: box.minY), CGPoint(x: box.minX - 200, y: box.maxY)]))
        #expect(name(far.outcome) == "missed nothing")
        #expect(far.because.contains { $0.hasPrefix("nearest target ten[0]") && $0.contains("units from the stroke") }, "\(far.because)")
        // A stroke that runs inside a target but too short.
        let short = try t.make(.stroke([CGPoint(x: box.midX, y: box.minY + 20), CGPoint(x: box.midX, y: box.minY + 26)]))
        #expect(name(short.outcome) == "missed nothing")
        #expect(short.because.contains { $0.contains("too short") }, "\(short.because)")
        // A stroke that runs far enough along but not across the target is not far enough across.
        let slant = try t.make(.stroke([CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.minX + 2, y: box.minY + 20)]))
        #expect(name(slant.outcome) == "missed nothing")
    }

    @Test func aTapOutsideThePadIsPassedOverAndSaysHowFarOutside() throws {
        var t = try open("count", learnerSteps: .fading(visit: 1))
        let cten = try #require(t.opening.targets.first { $0.id.hasPrefix("cten") })
        let out = CGPoint(x: cten.box.minX - t.opening.pad - 30, y: cten.box.midY)
        // A tap that takes nothing on a tap act is not a miss, and the count act gives it no line.
        let made = try t.make(.tap(out))
        #expect(name(made.outcome) == "passed over nothing" && made.said.isEmpty)
        #expect(made.because.contains { $0.contains("outside its pad of \(Canonical.number(t.opening.pad)) by 30") }, "\(made.because)")
        let stroke = try t.make(.strokeOn([cten.id]))
        #expect(name(stroke.outcome) == "passed over stroke" && stroke.said.isEmpty && stroke.takenInAll == 0)
    }

    @Test func onATapActWithLinesATapOnNothingAndAStrokeAreHints() throws {
        let problem = DocumentFixture.values(("a", 3), ("b", 4))
        var t = try GuidedTrial.open(document: DocumentFixture.equalGroups, problem: problem, step: "skip")
        let ring = try #require(t.opening.targets.first)
        let stroke = try t.make(.strokeOn([ring.id]))
        guard case let .hint(kind, line) = stroke.outcome else { Issue.record("\(stroke.outcome)"); return }
        #expect(kind == "stroke" && line.display == "Touch a group to count it." && stroke.said.isEmpty)
        let nothing = try t.make(.tap(CGPoint(x: ring.box.minX - t.opening.pad - 2, y: ring.box.midY)))
        #expect(name(nothing.outcome) == "hint nothing" && nothing.said.isEmpty && nothing.takenInAll == 0)
    }

    @Test func aTargetOutOfOrderIsTheOrderMissAndNamesWhatComesFirst() throws {
        var t = try open("count", learnerSteps: .fading(visit: 1))
        let one = try #require(t.opening.targets.first { $0.id.hasPrefix("cone") })
        let made = try t.make(.tapOn(one.id))
        #expect(name(made.outcome) == "missed order")
        #expect(made.because.first?.contains("`order` puts after cten[0]") == true, "\(made.because)")
        // Then in order, each tap takes one more, and the tally and the step's end follow.
        var taken = 0
        var last: GuidedTrial.Attempt?
        for target in t.opening.targets.sorted(by: { ($0.id.hasPrefix("cten") ? 0 : 1, $0.id) < ($1.id.hasPrefix("cten") ? 0 : 1, $1.id) }) {
            last = try t.make(.tapOn(target.id))
            taken += 1
            #expect(last?.takenInAll == taken && name(last!.outcome) == "took \(target.id)", "\(target.id): \(name(last!.outcome))")
        }
        #expect(last?.finished == true && t.finished && last?.said.isEmpty == false)
    }

    @Test func aStrokeThatTakesMoreThanTheStepNeedsIsTheTooManyHint() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        #expect(t.opening.need == 2 && t.opening.many)
        let all = t.opening.targets.map(\.id)
        let made = try t.make(.strokeOn(all))
        #expect(name(made.outcome) == "hint tooMany" && made.said.isEmpty, "\(name(made.outcome))")
        #expect(made.because.first?.contains("the step needs 2 more") == true, "\(made.because)")
        // Two at a time take the step's two.
        let two = try t.make(.strokeOn(Array(all.prefix(2))))
        #expect(two.outcome == .took(Array(all.prefix(2))) && two.finished)
    }

    // MARK: a slip of the hand (section 15.3)

    /// A stroke through two tens that runs on 12 units into a third, where the step needs two: the third is a
    /// slip, the two are taken, and the stroke is kept as drawn up to the third's bounds grown by 4.
    @Test func aStrokeThatSlipsIntoOneMoreTakesTheOnesItNeedsAndIsTrimmed() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        let ten = t.opening.targets.map(\.box)
        let y = ten[0].midY
        let made = try t.make(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[2].minX + 12, y: y)]))
        guard case let .took(ids) = made.outcome else { Issue.record("\(made.outcome)"); return }
        #expect(Set(ids) == ["ten[0]", "ten[1]"] && made.finished)
        #expect(made.said.first?.display == "It looks like you meant to cross out 2. Good.", "\(made.said)")
        #expect(made.because.contains { $0.contains("inside ten[2]") && $0.contains("is a slip of the hand") }, "\(made.because)")
        let kept = try #require(t.state.strokes.last?.points)
        #expect(abs((kept.last?.x ?? 0) - (ten[2].minX - 4)) < 0.01 && kept.first == CGPoint(x: ten[0].minX - 10, y: y))
    }

    /// The same at the start of the stroke: it begins inside the first ten.
    @Test func aStrokeThatBeginsInsideOneMoreIsASlipAtItsStart() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        let ten = t.opening.targets.map(\.box)
        let y = ten[0].midY
        let made = try t.make(.stroke([CGPoint(x: ten[0].maxX - 10, y: y), CGPoint(x: ten[2].maxX + 10, y: y)]))
        guard case let .took(ids) = made.outcome else { Issue.record("\(made.outcome)"); return }
        #expect(Set(ids) == ["ten[1]", "ten[2]"])
        let kept = try #require(t.state.strokes.last?.points)
        #expect(abs((kept.first?.x ?? 0) - (ten[0].maxX + 4)) < 0.01)
    }

    /// A stroke that runs right through one ten more than the step needs, one that runs into two more, and one
    /// that stops just short of the far side of the extra ten, are not slips: the `tooMany` hint.
    @Test func aMiscountIsNotASlip() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        let ten = t.opening.targets.map(\.box)
        let y = ten[0].midY
        let through = try t.make(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[2].maxX + 10, y: y)]))
        #expect(name(through.outcome) == "hint tooMany" && through.takenInAll == 0)
        #expect(through.because.contains { $0.contains("not under 0.75 as far, so it is not a slip") }, "\(through.because)")
        let edge = try t.make(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[2].maxX - 1, y: y)]))
        #expect(name(edge.outcome) == "hint tooMany")
        let two = try t.make(.stroke([CGPoint(x: ten[0].minX - 10, y: y), CGPoint(x: ten[3].minX + 12, y: y)]))
        #expect(name(two.outcome) == "hint tooMany" && two.takenInAll == 0)
        // A stroke through three that merely starts inside the first and ends inside the last is not one slip.
        let both = try t.make(.stroke([CGPoint(x: ten[0].maxX - 10, y: y), CGPoint(x: ten[2].minX + 10, y: y)]))
        #expect(name(both.outcome) == "hint tooMany")
    }

    @Test func aMarkOnATargetAlreadyTakenIsIgnored() throws {
        var t = try open("takeTens", learnerSteps: .fading(visit: 2))
        _ = try t.make(.strokeOn(["ten[0]"]))
        let again = try t.make(.strokeOn(["ten[0]"]))
        #expect(again.outcome == .ignored && again.takenInAll == 1 && !again.finished)
    }

    @Test func aMarkIsPlacedOnInstancesAtTheirMiddlesAndALoneStrokeAlongTheLongerSide() throws {
        let t = try open("takeTens", learnerSteps: .fading(visit: 2))
        let box = try #require(t.opening.targets.first).box
        let act = try #require(t.document.played(t.state.record).resolved.steps[t.index].act)
        guard case let .tap(p) = try t.place(.tapOn("ten[0]"), act) else { Issue.record("not a tap"); return }
        #expect(p == CGPoint(x: box.midX, y: box.midY))
        guard case let .stroke(line) = try t.place(.strokeOn(["ten[0]"]), act) else { Issue.record("not a stroke"); return }
        #expect(line.count == 2 && line[0].x == box.midX && line[0].y < box.minY && line[1].y > box.maxY)
        let named = #expect(throws: GuidedTrial.Refusal.self) { _ = try t.place(.tapOn("nothing[3]"), act) }
        #expect(named?.message.contains("nothing[3] is not a target of takeTens") == true, "\(named?.message ?? "")")
    }

    @Test func theEngineAndTheTrialAgreeOnTheWalkthroughsMarks() throws {
        // What `walkthrough` in DocumentGuidedTests does on visit 1, as the tool makes it.
        var t = try open("count", learnerSteps: .fading(visit: 1))
        let wrong = try t.make(.tapOn("cone[0]"))
        #expect(name(wrong.outcome) == "missed order")
        let right = try t.make(.tapOn("cten[0]"))
        #expect(right.outcome == .took(["cten[0]"]))
    }
}
