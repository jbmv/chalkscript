import CoreGraphics
import Foundation
import class SwiftUI.ImageRenderer
import protocol SwiftUI.View
import struct SwiftUI.Font
import struct SwiftUI.Text
import Testing
@testable import ChalkScript

// Resolving a document for a problem (EXP-19): the steps, each action's targets, starts and
// durations, each step's duration, and the lines filled with their shown and spoken forms.

func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

func closeAll(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { close($0, $1) } }

struct ResolutionTests {
    let sub = DocumentFixture.subtraction
    let learner = DocumentPlayback(control: .paced, counts: .spoken, countPace: 1)
    let parent = DocumentPlayback(control: .skippable, counts: .shown, countPace: 0.4)

    func step(_ r: ResolvedExplainer, _ name: String) throws -> ResolvedStep { try #require(r.steps.first { $0.name == name }) }
    func action(_ s: ResolvedStep, _ name: String) throws -> ResolvedAction { try #require(s.actions.first { $0.name == name }) }

    @Test func theStepsAreThoseWhoseWhenIsTrue() throws {
        let steps: [(Double, Double, [String])] = [
            (54, 26, ["show", "short", "trade", "takeOnes", "takeTens", "count"]),
            (83, 12, ["show", "enough", "takeOnes", "takeTens", "count"]),
            (50, 20, ["show", "takeTens", "count"]),
            (44, 5, ["show", "short", "trade", "takeOnes", "count"]),
            (47, 5, ["show", "enough", "takeOnes", "count"]),
            (10, 10, ["show", "takeTens", "count"]),
        ]
        for (a, b, want) in steps {
            #expect(try sub.resolve(problem: DocumentFixture.values(("a", a), ("b", b)), wording: "everyday").stepNames == want, "\(a) - \(b)")
        }
    }

    /// 54 - 26, watched: the trade breaks the last ten, the ones are crossed out from the loose
    /// ones first, the tens still whole are crossed out from the last, and what is left is counted.
    @Test func theActionsAreResolvedWithTheirTargetsAndTimes() throws {
        let r = try sub.resolve(problem: DocumentFixture.values(("a", 54), ("b", 26)), wording: "everyday", playback: learner)
        #expect(r.layout == "stage" && r.size == CGSize(width: 1000, height: 540) && !r.camera)

        let show = try step(r, "show")
        #expect(close(show.duration, 1.99))
        let tens = try action(show, "tens")
        #expect(tens.targets == (0..<5).map { ten($0) } && closeAll(tens.starts, [0, 0.18, 0.36, 0.54, 0.72]) && close(tens.end, 1.04))
        let ones = try action(show, "ones")
        #expect(ones.targets == (0..<4).map { one($0) } && close(ones.start, 1.05) && close(ones.end, 1.79) && ones.ease == "linear")

        let short = try step(r, "short")
        #expect(close(short.duration, 1.5))
        let mark = try action(short, "mark")
        #expect(mark.mark && mark.targets == [DocumentInstance("equation", part: .run("bO"))] && mark.ease == "easeOut")

        let trade = try step(r, "trade")
        #expect(close(trade.duration, 5.93))
        let boxed = (0..<10).map { DocumentInstance("boxed", $0) }
        let split = try action(trade, "split")
        #expect(split.targets == boxed && close(split.start, 0.7) && close(split.end, 1.41))
        #expect(try action(trade, "fade").targets == [ten(4)])
        #expect(close(try action(trade, "cross").start, 1.51))
        let travel = try action(trade, "travel")
        // Staggered from the last instance: boxed[9] leaves first.
        #expect(travel.reverse && close(travel.start, 2.09) && close(travel.starts[9], 2.09) && close(travel.starts[0], 3.53) && close(travel.end, 5.03))
        #expect(travel.ease == "easeInOut" && close(travel.duration, 1.5))
        #expect(try action(trade, "settle").targets == [DocumentInstance("ten", 4, part: .cross)])

        let takeOnes = try step(r, "takeOnes")
        let crossOnes = try action(takeOnes, "cross")
        #expect(crossOnes.targets == (0..<4).map { one($0) } + [DocumentInstance("boxed", 0), DocumentInstance("boxed", 1)])
        #expect(close(crossOnes.end, 3.03) && close(takeOnes.hold, 0.15) && close(takeOnes.duration, 3.18))

        let takeTens = try step(r, "takeTens")
        #expect(try action(takeTens, "cross").targets == [ten(2), ten(3)])
        #expect(close(takeTens.duration, 1.26))

        let count = try step(r, "count")
        let gather = try action(count, "gather")
        #expect(gather.targets == [DocumentInstance("cten", 0), DocumentInstance("cten", 1)] + (0..<8).map { DocumentInstance("cone", $0) })
        #expect(close(gather.end, 1.76) && gather.ease == "settle")
        let each = try action(count, "count")
        #expect(each.iterations.count == 10)
        #expect(each.iterations.map { $0.locals["n"]!.integer! } == [10, 20, 1, 2, 3, 4, 5, 6, 7, 8])
        #expect(closeAll(each.iterations.map(\.start), [1.76, 2.61, 3.46, 4.02, 4.58, 5.14, 5.7, 6.26, 6.82, 7.38]))
        #expect(close(each.end, 7.94) && each.waitsForVoice)
        let first = try #require(each.iterations.first)
        #expect(first.actions.map(\.name) == ["look", "tag", "say", "total"])
        #expect(first.actions.first { $0.name == "tag" }?.targets == [DocumentInstance("cten", 0)])
        #expect(first.actions.first { $0.name == "total" }?.text?.shown == "10")
        #expect(each.iterations[2].actions.first { $0.name == "running" }?.text?.shown == "20 + 1")
        let join = try action(count, "join")
        let answerAction = try action(count, "answer")
        #expect(close(join.start, 8.19) && close(answerAction.end, 9.09))
        #expect(close(count.duration, 9.09))
        #expect(closeAll(count.waits, [1.76, 2.61, 3.46, 4.02, 4.58, 5.14, 5.7, 6.26, 6.82, 7.38, 8.19, 8.69, 9.09].reduce(into: [0.0]) { $0.append($1) }))
    }

    @Test func linesAreFilledWithTheirShownAndSpokenForms() throws {
        let r = try sub.resolve(problem: DocumentFixture.values(("a", 54), ("b", 26)), wording: "everyday", playback: learner)
        #expect(r.intro?.shown == "54 minus 26. Let's see how!" && r.intro?.spoken == "fifty-four minus twenty-six. Let's see how!")
        #expect(r.guidedIntro?.shown == "Now let's do one together: 54 minus 26.")
        let short = try step(r, "short").line
        #expect(short.shown == "We need to take away 6 ones. But we only have 4!")
        #expect(short.spoken == "We need to take away six ones. But we only have four!")
        let count = try step(r, "count")
        #expect(count.lines.map(\.entry.entry) == ["count"] + Array(repeating: "tick", count: 10) + ["join", "answer"])
        #expect(count.lines.filter(\.count).map(\.entry.spoken!) == ["ten", "twenty", "one", "two", "three", "four", "five", "six", "seven", "eight"])
        #expect(count.lines.filter(\.count).allSatisfy { $0.spoken && !$0.caption })
        let answer = try #require(count.lines.last)
        #expect(answer.entry.shown == "54 minus 26 is 28!" && answer.entry.spoken == "fifty-four minus twenty-six is twenty-eight!")
        #expect(answer.entry.emphasis == "28" && answer.entry.line.emphasisRange != nil && close(answer.time, 9.09))
        // One ten and one one take the singular forms.
        let few = try sub.resolve(problem: DocumentFixture.values(("a", 21), ("b", 11)), wording: "everyday")
        #expect(try step(few, "takeOnes").line.shown == "Cross out 1 one.")
        #expect(try step(few, "takeTens").line.shown == "Now cross out 1 ten.")
        // A visual entry is shown and never said.
        let set = try #require(try action(count, "count").iterations[3].actions.first { $0.name == "running" }?.text)
        #expect(set.shown == "20 + 2" && set.spoken == nil)
    }

    @Test func anotherWordingFillsItsOwnLinesAndSelectsItsCases() throws {
        let r = try sub.resolve(problem: DocumentFixture.values(("a", 54), ("b", 26)), wording: "formal", playback: parent)
        #expect(r.intro?.shown == "54 minus 26, trading a ten.")
        #expect(try step(r, "show").line.shown == "54 is 5 tens and 4 ones.")
        #expect(try step(r, "show").line.spoken == "fifty-four is five tens and four ones.")
        let plain = try sub.resolve(problem: DocumentFixture.values(("a", 83), ("b", 12)), wording: "formal", playback: parent)
        #expect(plain.intro?.shown == "83 minus 12. There are enough ones.")
        // The wording's do it with me line is absent, and only the watched part needs none.
        #expect(plain.guidedIntro?.entry == "intro")
        // plays suggests no wording here, so without one the first is used.
        #expect(try sub.resolve(problem: DocumentFixture.values(("a", 54), ("b", 26))).wording == "everyday")
    }

    @Test func countsShownAreNeitherSpokenNorCaptionedAndTheirStepIsPaced() throws {
        let values = DocumentFixture.values(("a", 54), ("b", 26))
        let spoken = try step(try sub.resolve(problem: values, wording: "formal", playback: learner), "count")
        let shown = try step(try sub.resolve(problem: values, wording: "formal", playback: parent), "count")
        #expect(shown.lines.filter(\.count).allSatisfy { !$0.spoken && !$0.caption })
        #expect(close(shown.duration, 0.4 * spoken.duration))
        #expect(closeAll(shown.lines.map(\.time), spoken.lines.map { 0.4 * $0.time }))
        // Steps not marked counts keep their pace.
        let a = try sub.resolve(problem: values, wording: "formal", playback: parent)
        #expect(close(try step(a, "trade").duration, 5.93))
    }

    @Test func theCameraLeadsAStepWhoseShotFramesDifferently() throws {
        #expect(sub.layout(for: CGSize(width: 660, height: 760)) == "tall")
        #expect(sub.layout(for: CGSize(width: 1000, height: 540)) == "stage")
        let r = try sub.resolve(problem: DocumentFixture.values(("a", 54), ("b", 26)), wording: "everyday", area: CGSize(width: 660, height: 760))
        #expect(r.layout == "tall" && r.camera && close(Double(r.size.height), (640.0 * 760 / 660).rounded()))
        #expect(r.steps.map(\.lead) == [0, 0.9, 0.9, 0.9, 0.9, 0.9])
        // takeOnes after the trade is in the ones shot again, but the trade's shot framed the ten too.
        let short = try step(r, "short")
        #expect(close(short.duration, 0.9 + 1.5) && short.lines[0].time == 0)
        #expect(close(try action(short, "loop").start, 0.9))
        // 83 - 12: enough and takeOnes share the ones shot, so the camera moves only once.
        let e = try sub.resolve(problem: DocumentFixture.values(("a", 83), ("b", 12)), wording: "everyday", area: CGSize(width: 660, height: 760))
        #expect(e.steps.map(\.lead) == [0, 0.9, 0, 0.9, 0.9])
    }

    @Test func equalGroupsResolves() throws {
        let d = DocumentFixture.equalGroups
        let r = try d.resolve(problem: DocumentFixture.values(("a", 3), ("b", 4)), wording: "everyday")
        #expect(r.stepNames == ["groups", "same", "skip"])
        let groups = try step(r, "groups")
        let build = try action(groups, "build")
        #expect(closeAll(build.iterations.map(\.start), [0, 0.78, 1.56]) && close(build.end, 2.42) && close(groups.duration, 2.82))
        #expect(build.iterations[1].actions.first { $0.name == "dots" }?.targets == (4..<8).map { DocumentInstance("dot", $0) })
        #expect(build.iterations[1].actions.first { $0.name == "ring" }?.targets == [DocumentInstance("ring", 1)])
        let skip = try step(r, "skip")
        #expect(skip.lines.map(\.entry.shown) == ["Count on 4 for each group.", "4", "8", "12", "3 times 4 is 12!"])
        #expect(closeAll(skip.lines.map(\.time), [0, 0, 0.9, 1.8, 3.85]) && close(skip.duration, 3.85))
        #expect(try step(r, "groups").line.spoken == "Make three groups, with four in each.")
        let formal = try d.resolve(problem: DocumentFixture.values(("a", 5), ("b", 6)), wording: "formal")
        #expect(formal.intro?.shown == "5 times 6: 5 groups of 6." && formal.intro?.spoken == "five times six: five groups of six.")
    }

    @Test func aProblemOutsideTheParametersIsRefused() {
        for values in [DocumentFixture.values(("a", 9), ("b", 1)), DocumentFixture.values(("a", 54), ("b", 60)), DocumentFixture.values(("a", 54)),
                       DocumentFixture.values(("a", 54.5), ("b", 1)), DocumentFixture.values(("a", 54), ("b", 1), ("c", 1))] {
            do {
                _ = try sub.resolve(problem: values)
                Issue.record("\(values) is resolved")
            } catch {
                #expect(error.findings.allSatisfy { $0.code == .range && $0.values == values }, "\(error)")
            }
        }
    }

    @Test func aDocumentThatIsNotSoundForAProblemIsRefusedWithTheFailure() throws {
        let tiny = DocumentFixture.tiny
        let div = try #require(ExplainerDocument.read(tiny.setting("/let/q", .string("abs(1 / (a - 2))")).setting("/steps/show/hold", .string("q")).data).document)
        #expect(div.conforms)
        _ = try div.resolve(problem: DocumentFixture.values(("a", 1)))
        do {
            _ = try div.resolve(problem: DocumentFixture.values(("a", 2)))
            Issue.record("a = 2 is resolved")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.path == "/let/q" && f.at == 6 && f.message == "division by zero" && f.values == ["a": .number(2)])
            #expect(f.description == "error eval /let/q @6 {a: 2}: division by zero")
        }
        // end() of an action that does not run for the problem.
        let skip = try #require(ExplainerDocument.read(tiny.setting("/steps/show/actions/in/when", .string("a > 1")).data).document)
        _ = try skip.resolve(problem: DocumentFixture.values(("a", 2)))
        do {
            _ = try skip.resolve(problem: DocumentFixture.values(("a", 1)))
            Issue.record("a = 1 is resolved")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.path == "/steps/show/actions/draw/at" && f.at == 0 && f.message.contains("does not run"), "\(f)")
        }
        // A value that fails only where it is not used does not make the document unsound.
        let unused = try #require(ExplainerDocument.read(tiny.setting("/let/q", .string("1 / (a - 2)")).setting("/let/r", .string("a == 2 ? 0 : q"))
            .setting("/steps/show/hold", .string("r")).data).document)
        #expect(try unused.resolve(problem: DocumentFixture.values(("a", 2))).steps[0].hold == 0)
        // A document with an error is not resolved.
        let broken = try #require(ExplainerDocument.read(tiny.setting("/steps/show/hold", .string("nope")).data).document)
        #expect(throws: DocumentRefusal.self) { try broken.resolve(problem: DocumentFixture.values(("a", 1))) }
    }

    /// A mark is undone as the next step begins (section 12.7), so the next step's selection sees
    /// the piece whole again; a cross-out that is not a mark lasts.
    @Test func selectionsSeeTheStateTheStepBeginsIn() throws {
        let doc = try JSONValue.parse(#"""
            {
              "format": "chalkscript-explainer", "version": "1.0", "requires": ["components.arithmetic"], "id": "marks", "title": "Marks",
              "sourceLocale": "en-US", "params": { "a": { "type": "int", "min": 3, "max": 3 } }, "samples": [{ "a": 3 }],
              "elements": { "dot": { "kind": "one", "repeat": "a", "rect": ["i * 30", 0, 20, 20] } },
              "sequence": ["look", "take", "again"],
              "steps": {
                "look": { "say": "line", "actions": { "x": { "do": "cross", "target": "dot[0]", "mark": true } } },
                "take": { "say": "line", "actions": { "x": { "do": "cross", "target": "first(1, whole(dot))", "fade": 0.35 } } },
                "again": { "say": "line", "actions": { "x": { "do": "cross", "target": "first(1, whole(dot))" } } }
              },
              "wording": { "en-US": { "shared": {}, "plain": { "line": "Look." } } }
            }
            """#)
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        let r = try d.resolve(problem: DocumentFixture.values(("a", 3)))
        let dot = { (k: Int) in DocumentInstance("dot", k) }
        #expect(r.steps.map { $0.actions[0].targets } == [[dot(0)], [dot(0)], [dot(1)]])
    }

    @Test func aMissingTranslationFallsBackToTheSourceLocale() throws {
        let tiny = DocumentFixture.tiny
        let es = try JSONValue.parse(#"{"shared": {"label": {"text": "{a}", "visual": true}}, "plain": {}}"#)
        let d = try #require(ExplainerDocument.read(tiny.setting("/wording/es", es).data).document)
        let r = try d.resolve(problem: DocumentFixture.values(("a", 3)), wording: "plain", locale: "es")
        #expect(r.fallbacks == ["show"] && r.steps[0].line.locale == "en-US" && r.steps[0].line.shown == "This is 3, and twice it is 6.")
        let translated = try #require(ExplainerDocument.read(tiny.setting("/wording/es", es.setting("/plain/show", .string("Esto es {a}."))).data).document)
        let t = try translated.resolve(problem: DocumentFixture.values(("a", 3)), wording: "plain", locale: "es")
        #expect(t.fallbacks.isEmpty && t.steps[0].line.shown == "Esto es 3." && t.steps[0].line.spoken == "Esto es tres.")
    }

    @Test func pluralCategoriesFollowCLDR() {
        #expect(PluralRules.category(1, language: "en-US") == "one" && PluralRules.category(0, language: "en") == "other")
        #expect(PluralRules.category(0, language: "fr") == "one" && PluralRules.category(1_000_000, language: "es") == "many")
        #expect((1...5).map { PluralRules.category($0, language: "ru")! } == ["one", "few", "few", "few", "many"])
        #expect(PluralRules.category(21, language: "ru") == "one" && PluralRules.category(11, language: "ru") == "many")
        #expect(PluralRules.category(2, language: "ar") == "two" && PluralRules.category(5, language: "ja") == "other")
        #expect(PluralRules.category(3, language: "xx") == nil)
    }

    // MARK: an element's own let, and the entry its text shows

    /// `tiny` with the element `nums` added, and `numeral` as the entry it shows.
    func numerals(_ element: String, entry: String) throws -> ExplainerDocument {
        let json = try JSONValue.parse(element)
        let entryValue = try JSONValue.parse(entry)
        let doc = DocumentFixture.tiny.setting("/elements/nums", json).setting("/wording/en-US/shared/numeral", entryValue)
        return try #require(ExplainerDocument.read(doc.data).document)
    }

    func shown(_ doc: ExplainerDocument, _ prefix: String) throws -> [String] {
        let e = try DocumentExplainer(document: doc, problem: DocumentFixture.values(("a", 1)))
        return e.still(after: 0).elements(prefix).compactMap { if case let .words(text, _) = $0.kind { text } else { nil } }
    }

    /// A repeated text element shows `{k}` from its own `let`, here the numerals 1 to 12.
    @Test func aRepeatedTextElementShowsTheValuesOfItsOwnLet() throws {
        let doc = try numerals(
            #"{"kind": "text", "repeat": 12, "let": {"k": "i + 1"}, "at": ["30 * k", 100], "text": "numeral"}"#, entry: #"{"text": "{k}", "visual": true}"#)
        #expect(doc.conforms, "\(doc.findings)")
        #expect(try shown(doc, "nums") == (1...12).map(String.init))
        // The let's value places each instance, too.
        let e = try DocumentExplainer(document: doc, problem: DocumentFixture.values(("a", 1)))
        let at: [CGFloat] = e.still(after: 0).elements("nums.").compactMap { x -> CGFloat? in
            if case let .words(_, set) = x.kind { return set.at.x }
            return nil
        }
        #expect(at == (1...12).map { CGFloat(30 * $0) })
    }

    /// The reference lets a repeated element's own entry show `{i}`; the player once refused it.
    @Test func aRepeatedTextElementShowsItsIndex() throws {
        let doc = try numerals(#"{"kind": "text", "repeat": 3, "at": ["30 * i", 100], "text": "numeral"}"#, entry: #"{"text": "{i}", "visual": true}"#)
        #expect(doc.conforms, "\(doc.findings)")
        #expect(try shown(doc, "nums") == ["0", "1", "2"])
    }

    /// Values of an element's `let` may name one another, and are ordered by dependency; an
    /// element without `repeat` has no `i`.
    @Test func anElementsLetValuesAreOrderedByDependency() throws {
        let doc = try numerals(
            #"{"kind": "text", "let": {"b": "a2 * 2", "a2": "a + 1"}, "at": ["b", 100], "text": "numeral"}"#, entry: #"{"text": "{b}-{a2}", "visual": true}"#)
        #expect(doc.conforms, "\(doc.findings)")
        #expect(try shown(doc, "nums") == ["4-2"])
    }

    /// A clock's marks: sixty ticks, every fifth longer, placed with `sin` and `cos` and an
    /// element's `let` for the inner radius; the four at the quarters are exact.
    @Test func ticksAreRoundTheFaceWithSineAndCosine() throws {
        let doc = try numerals(
            #"""
            {"kind": "line", "repeat": 60, "let": {"r": "mod(i, 5) == 0 ? 254 : 268"},
             "from": ["440 + r * sin(6 * i)", "380 - r * cos(6 * i)"], "to": ["440 + 280 * sin(6 * i)", "380 - 280 * cos(6 * i)"]}
            """#, entry: #"{"text": "{a}", "visual": true}"#)
        #expect(doc.conforms, "\(doc.findings)")
        let e = try DocumentExplainer(document: doc, problem: DocumentFixture.values(("a", 1)))
        let ticks = e.still(after: 0).elements("nums.").compactMap { x -> [CGPoint]? in
            if case let .shape(.lines(points, _), _) = x.kind { return points }
            return nil
        }
        #expect(ticks.count == 60)
        #expect(ticks[0] == [CGPoint(x: 440, y: 126), CGPoint(x: 440, y: 100)])
        #expect(ticks[15] == [CGPoint(x: 694, y: 380), CGPoint(x: 720, y: 380)])
        #expect(ticks[30] == [CGPoint(x: 440, y: 634), CGPoint(x: 440, y: 660)])
        #expect(ticks[45] == [CGPoint(x: 186, y: 380), CGPoint(x: 160, y: 380)])
        let lengths = ticks.map { hypot($0[1].x - $0[0].x, $0[1].y - $0[0].y) }
        for (k, length) in lengths.enumerated() { #expect(abs(length - (k % 5 == 0 ? 26 : 12)) < 1e-9, "tick \(k) is \(length) long") }
    }

    // MARK: turning an element about its pivot (the capability drawing.turn)

    /// A hand drawn pointing at twelve, 100 units long, with its pivot at its hub.
    static let hand = #"{"kind": "shape", "closed": true, "fill": "text", "pivot": [200, 300], "points": [[210, 300], [200, 200], [190, 300], [200, 320]]}"#

    /// A document with the element `hand`, whatever else `extra` adds to `elements` (a JSON
    /// object's members, written with a leading comma), and one step for each entry of `steps`, a
    /// JSON object of actions.
    func handDocument(_ element: String = ResolutionTests.hand, extra: String = "", layouts: String = "", steps: [String]) throws -> ExplainerDocument {
        let names = steps.indices.map { "\"s\($0)\"" }.joined(separator: ", ")
        let body = steps.enumerated().map { "\"s\($0.offset)\": { \"say\": \"line\", \"actions\": \($0.element) }" }.joined(separator: ", ")
        let doc = try JSONValue.parse("""
            {
              "format": "chalkscript-explainer", "version": "1.0", "requires": ["drawing.turn"], "id": "hands", "title": "Hands",
              "sourceLocale": "en-US", "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
              \(layouts)
              "elements": { "hand": \(element)\(extra) },
              "sequence": [\(names)],
              "steps": { \(body) },
              "wording": { "en-US": { "shared": {}, "plain": { "line": "Turn." } } }
            }
            """)
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        return d
    }

    func explainer(_ doc: ExplainerDocument) throws -> DocumentExplainer { try DocumentExplainer(document: doc, problem: DocumentFixture.values(("a", 1))) }

    /// The angle a scene draws the element at, in degrees from 0 up to 360.
    func angle(_ scene: Scene, _ id: String = "hand") throws -> Double {
        let t = try #require(scene.element(id)).transform
        let a = atan2(Double(t.b), Double(t.a)) * 180 / .pi
        return a < 0 ? a + 360 : a
    }

    func equal(_ a: Double, _ b: Double, _ what: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        let d = abs(a - b)
        #expect(min(d, 360 - d) < 1e-6, "\(a) is not \(b) \(what)", sourceLocation: sourceLocation)
    }

    /// From 0, `to: 150` is at 75 half-way under linear, and at 150 at the end; `to: -30` turns
    /// anticlockwise, half-way at -15; and a later `to: 360` from 150 carries on round to twelve.
    @Test func aTurnGoesByTheDifferenceOfItsAnglesAndTheNumbersGiveTheDirection() throws {
        let clockwise = try explainer(try handDocument(steps: [#"{ "go": { "do": "turn", "target": "hand", "to": 150, "dur": 2, "ease": "linear" } }"#]))
        equal(try angle(clockwise.scene(step: 0, at: 0)), 0)
        equal(try angle(clockwise.scene(step: 0, at: 1)), 75)
        equal(try angle(clockwise.still(after: 0)), 150)
        let anticlockwise = try explainer(try handDocument(steps: [#"{ "go": { "do": "turn", "target": "hand", "to": -30, "dur": 2, "ease": "linear" } }"#]))
        equal(try angle(anticlockwise.scene(step: 0, at: 1)), -15)
        equal(try angle(anticlockwise.still(after: 0)), -30)
        // The turn is about the pivot, which stays where it is.
        let pivot = try #require(clockwise.scene(step: 0, at: 1).element("hand")).transform
        #expect(CGPoint(x: 200, y: 300).applying(pivot) == CGPoint(x: 200, y: 300))
        // Round: 150 then to 360 goes on through 255, not back through 45.
        let round = try explainer(try handDocument(steps: [
            #"{ "go": { "do": "turn", "target": "hand", "to": 150, "dur": 1 } }"#,
            #"{ "go": { "do": "turn", "target": "hand", "to": 360, "dur": 2, "ease": "linear" } }"#,
        ]))
        equal(try angle(round.scene(step: 1, at: 0)), 150, "the step starts where the last left it")
        equal(try angle(round.scene(step: 1, at: 1)), 255)
        equal(try angle(round.still(after: 1)), 0)
        // 390 is a whole turn and 30 more, and is drawn at 30.
        let more = try explainer(try handDocument(steps: [#"{ "go": { "do": "turn", "target": "hand", "to": 390, "dur": 2, "ease": "linear" } }"#]))
        equal(try angle(more.scene(step: 0, at: 1)), 195)
        equal(try angle(more.still(after: 0)), 30)
    }

    /// The turn key places the element at its angle before any step; a turn without `to` goes
    /// back to the place's angle, which is that angle or the last `to` a step left.
    @Test func aTurnWithoutToReturnsToTheAngleOfThePlace() throws {
        let keyed = ResolutionTests.hand.replacingOccurrences(of: #""closed""#, with: #""turn": 40, "closed""#)
        let marked = try explainer(try handDocument(keyed, steps: [#"""
            { "go": { "do": "turn", "target": "hand", "to": 150, "dur": 1, "ease": "linear", "mark": true },
              "back": { "do": "turn", "target": "hand", "at": "end(go)", "dur": 1, "ease": "linear" } }
            """#]))
        equal(try angle(marked.still(after: -1)), 40, "drawn at its turn before any step")
        equal(try angle(marked.scene(step: 0, at: 1)), 150)
        equal(try angle(marked.scene(step: 0, at: 1.5)), 95)
        equal(try angle(marked.still(after: 0)), 40)
        // A turn that is not a mark makes its `to` the place's angle for the steps after it.
        let kept = try explainer(try handDocument(keyed, steps: [
            #"{ "go": { "do": "turn", "target": "hand", "to": 150, "dur": 1 } }"#,
            #"""
            { "go": { "do": "turn", "target": "hand", "to": 60, "dur": 1, "ease": "linear", "mark": true },
              "back": { "do": "turn", "target": "hand", "at": "end(go)", "dur": 1, "ease": "linear" } }
            """#,
        ]))
        equal(try angle(kept.still(after: 0)), 150)
        equal(try angle(kept.scene(step: 1, at: 0)), 150, "the step starts at the place's angle")
        equal(try angle(kept.scene(step: 1, at: 1)), 60)
        equal(try angle(kept.still(after: 1)), 150, "back to 150, the place's angle, and not to the key's 40")
        // The turn after a mark that is undone is not carried to the next step.
        let marks = try explainer(try handDocument(steps: [
            #"{ "go": { "do": "turn", "target": "hand", "to": 90, "dur": 1, "mark": true } }"#,
            #"{ "wait": { "do": "pulse", "target": "hand" } }"#,
        ]))
        equal(try angle(marks.still(after: 0)), 90)
        equal(try angle(marks.scene(step: 1, at: 0)), 0)
    }

    /// An instance with a pivot grows and pulses about it, so the pivot stays still; one without
    /// grows and pulses about the middle of its geometry, which is not at its reference point.
    @Test func growAndPulseKeepThePivotStill() throws {
        let hub = CGPoint(x: 200, y: 300)
        func hubMoves(_ element: String) throws -> [CGPoint] {
            let e = try explainer(try handDocument(element, steps: [
                #"{ "in": { "do": "appear", "target": "hand", "dur": 2, "grow": 0.2, "ease": "linear" } }"#,
                #"{ "bump": { "do": "pulse", "target": "hand", "dur": 2 } }"#,
            ]))
            var seen: [CGPoint] = []
            for (step, t) in [(0, 1.0), (0, 2.0), (1, 1.0)] {
                let scene = e.scene(step: step, at: t)
                let element = try #require(scene.element("hand"))
                seen.append(hub.applying(element.transform))
            }
            return seen
        }
        for turn in [0.0, 90, 150] {
            let pivoted = ResolutionTests.hand.replacingOccurrences(of: #""closed""#, with: #""turn": \#(turn), "start": { "opacity": 0 }, "closed""#)
            for point in try hubMoves(pivoted) { #expect(abs(point.x - hub.x) < 1e-9 && abs(point.y - hub.y) < 1e-9, "turned \(turn): \(point)") }
        }
        // Without a pivot, the first point is where the shape is grown from its middle, so moves.
        let free = ResolutionTests.hand.replacingOccurrences(of: #""pivot": [200, 300], "#, with: "")
            .replacingOccurrences(of: #""closed""#, with: #""start": { "opacity": 0 }, "closed""#)
        let moved = try hubMoves(free)
        #expect(moved[0] != hub && moved[2] != hub, "\(moved)")
        // The pulse is by 15 per cent half-way, about the pivot: the tip is 115 units out.
        let e = try explainer(try handDocument(
            ResolutionTests.hand.replacingOccurrences(of: #""closed""#, with: #""turn": 90, "closed""#), steps: [#"{ "bump": { "do": "pulse", "target": "hand", "dur": 2 } }"#]))
        let t = try #require(e.scene(step: 0, at: 1).element("hand")).transform
        let pulsed = CGPoint(x: 200, y: 200).applying(t)
        #expect(abs(pulsed.x - 315) < 1e-9 && abs(pulsed.y - 300) < 1e-9, "\(pulsed)")
    }

    /// A turned instance is as large as the box round its turned geometry, and `around`, a part
    /// and a shot frame it so, at its angle now and at the angle a step has left it at.
    @Test func boundsAreTheBoxRoundTheTurnedGeometry() throws {
        let turned = ResolutionTests.hand.replacingOccurrences(of: #""closed""#, with: #""turn": 90, "closed""#)
        let frame = #", "frame": { "kind": "outline", "style": "hint", "around": "hand", "pad": 0 }, "far": { "kind": "text", "at": [500, 380], "text": "line" }"#
        let layouts = #""layouts": { "stage": { "size": [600, 400], "camera": true } }, "parts": { "handPart": "hand" }, "shots": { "handShot": { "frame": ["handPart"], "margin": 0 } },"#
        let doc = try handDocument(turned, extra: frame, layouts: layouts, steps: [#"{ "go": { "do": "turn", "target": "hand", "to": 180, "dur": 1 } }"#])
        let r = Resolver(doc, problem: DocumentFixture.values(("a", 1)), layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback())
        // Pointing at twelve, the hand is 20 wide and 120 tall; turned 90 it is 120 wide and 20 tall,
        // from its hub to 100 on, with its tail 20 back.
        let box = CGRect(x: 180, y: 290, width: 120, height: 20)
        #expect(try r.bounds(DocumentInstance("hand")) == box)
        #expect(try r.bounds(DocumentInstance("frame")) == box, "around frames the turned hand")
        #expect(try r.region(ofPart: "handPart") == box)
        // A hand that has been turned to 180 and has then been moved is the box of that, at its place.
        r.state[DocumentInstance("hand"), default: InstanceState()].angle = 180
        #expect(try r.bounds(DocumentInstance("hand")) == CGRect(x: 190, y: 280, width: 20, height: 120))
        r.state[DocumentInstance("hand"), default: InstanceState()].place = CGPoint(x: 310, y: 400)
        #expect(try r.bounds(DocumentInstance("hand")) == CGRect(x: 290, y: 380, width: 20, height: 120), "its reference point (210, 300) is at (310, 400)")
        // The camera's shot frames the turned hand, in the player, and not the hand pointing up.
        let e = try explainer(doc)
        #expect(try #require(e.film.cameras["handShot"]).focus == box)
        // An ellipse is boxed by its turned ellipse, and a rectangle by its turned corners.
        let round = try handDocument(#"{ "kind": "shape", "ellipse": [100, 100, 80, 40], "fill": "text", "pivot": [140, 120], "turn": 90 }"#, steps: [#"{}"#])
        let r2 = Resolver(round, problem: DocumentFixture.values(("a", 1)), layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback())
        let b = try r2.bounds(DocumentInstance("hand"))
        #expect(abs(b.minX - 120) < 1e-9 && abs(b.minY - 80) < 1e-9 && abs(b.width - 40) < 1e-9 && abs(b.height - 80) < 1e-9, "\(b)")
    }

    /// A turned arrow is drawn through its turn, so its head follows the turned path.
    @Test func aTurnedArrowIsDrawnThroughItsTurnWithItsHead() throws {
        let arrow = #"{"kind": "arrow", "ink": "result", "pivot": [200, 300], "from": [200, 300], "to": [200, 200], "turn": 90}"#
        let e = try explainer(try handDocument(arrow, steps: [#"{ "go": { "do": "turn", "target": "hand", "to": 180, "dur": 1 } }"#]))
        let before = try #require(e.still(after: -1).element("hand"))
        guard case let .arrow(points, _, _) = before.kind else { Issue.record("not an arrow"); return }
        // The arrow's points are where it is placed; the head is drawn from them, and both are turned.
        #expect(points == [CGPoint(x: 200, y: 300), CGPoint(x: 200, y: 200)])
        equal(try angle(e.still(after: -1)), 90)
        let tip = points[1].applying(before.transform)
        #expect(abs(tip.x - 300) < 1e-9 && abs(tip.y - 300) < 1e-9, "\(tip)")
        let after = try #require(e.still(after: 0).element("hand"))
        let down = points[1].applying(after.transform)
        #expect(abs(down.x - 200) < 1e-9 && abs(down.y - 400) < 1e-9, "\(down)")
    }

    // MARK: several turns of one target in one step

    /// Twelve small places, for a hand an `each` turns from one to the next.
    static let places = #", "places": { "kind": "shape", "repeat": 12, "ellipse": ["20 * i", 0, 10, 10], "fill": "muted" }"#

    /// A hand turned by an `each` over the first five of twelve places, with `i` in its `to`,
    /// ends at the fifth place's angle, and passes through each place's angle on the way.
    @Test func turnsInAnEachChainFromOnePlaceToTheNext() throws {
        let each = #"""
            { "count": { "do": "each", "gap": 1, "target": "first(5, places)",
                "then": { "go": { "do": "turn", "target": "hand", "to": "30 * (i + 1)", "dur": 0.5, "ease": "linear" } } } }
            """#
        let e = try explainer(try handDocument(extra: ResolutionTests.places, steps: [each]))
        equal(try angle(e.scene(step: 0, at: 0)), 0)
        for place in 0..<5 {
            let t = Double(place)
            equal(try angle(e.scene(step: 0, at: t + 0.25)), Double(30 * place) + 15, "half-way to place \(place + 1)")
            equal(try angle(e.scene(step: 0, at: t + 0.5)), Double(30 * (place + 1)), "at place \(place + 1)")
        }
        equal(try angle(e.still(after: 0)), 150, "the hand ends at the fifth place")
        // Its place's angle is the last `to`, so a turn without `to` in the next step goes back to it.
        let back = try explainer(try handDocument(extra: ResolutionTests.places, steps: [
            each, #"{ "go": { "do": "turn", "target": "hand", "to": 10, "dur": 1 }, "back": { "do": "turn", "target": "hand", "at": "end(go)", "dur": 1 } }"#,
        ]))
        equal(try angle(back.scene(step: 1, at: 0)), 150, "the next step starts at the fifth place")
        equal(try angle(back.still(after: 1)), 150)
    }

    /// Turns that are timed in the order opposite to the document's leave the angle of the last
    /// to start, and each starts from the angle the one before left.
    @Test func turnsOfOneTargetTakeEffectInTheOrderOfTheirTimes() throws {
        let later = #"""
            { "second": { "do": "turn", "target": "hand", "at": 2, "to": 50, "dur": 1, "ease": "linear" },
              "first": { "do": "turn", "target": "hand", "at": 0, "to": 120, "dur": 1, "ease": "linear" } }
            """#
        let e = try explainer(try handDocument(steps: [later, #"{ "back": { "do": "turn", "target": "hand", "dur": 1, "ease": "linear" } }"#]))
        equal(try angle(e.scene(step: 0, at: 1.5)), 120)
        equal(try angle(e.scene(step: 0, at: 2.5)), 85, "the second turn starts from 120")
        equal(try angle(e.still(after: 0)), 50)
        equal(try angle(e.scene(step: 1, at: 0)), 50, "the place's angle is the last to start, not the last in the document")
    }

    // MARK: an outline round text

    /// A document with the elements of `elements`, a JSON object's members, and the entry `phrase`.
    func texts(_ elements: String) throws -> ExplainerDocument {
        var doc = DocumentFixture.tiny.setting("/wording/en-US/shared/phrase", try JSONValue.parse(#"{"text": "Gigypq", "visual": true}"#))
            .setting("/requires", try JSONValue.parse(#"["components.arithmetic"]"#))
        for (name, element) in try JSONValue.parse("{\(elements)}").object?.entries ?? [] { doc = doc.setting("/elements/\(name)", element) }
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        return d
    }

    /// The size SwiftUI sets `text` in, in the faces the stage uses by default.
    @MainActor func setSize(_ text: String, size: Double, display: Bool) throws -> CGSize {
        let font: Font = display ? .system(size: size, weight: .bold, design: .rounded) : .system(size: size)
        let image = try #require(ImageRenderer(content: Text(verbatim: text).font(font)).nsImage)
        return image.size
    }

    /// An outline round a text element is the box the text is set in, grown by `pad`: its line sits on
    /// `at` and its left, middle or right edge is at `at`, for each anchor and each style.
    @MainActor @Test func anOutlineRoundTextEnclosesTheTextAsDrawn() throws {
        let doc = try texts(#"""
            "head": { "kind": "text", "at": [100, 200], "anchor": "start", "size": 40, "text": "phrase" },
            "mid": { "kind": "text", "at": [300, 200], "anchor": "middle", "size": 40, "text": "phrase" },
            "tail": { "kind": "text", "at": [500, 200], "anchor": "end", "size": 40, "text": "phrase" },
            "note": { "kind": "text", "at": [300, 300], "style": "label", "text": "phrase" },
            "total": { "kind": "text", "at": [300, 400], "style": "total", "text": "phrase" },
            "sum": { "kind": "text", "at": [300, 500], "style": "equation", "text": "phrase" },
            "r0": { "kind": "outline", "style": "box", "ink": "add", "around": "head" },
            "r1": { "kind": "outline", "style": "ring", "ink": "multiply", "around": "mid", "pad": 6 },
            "r2": { "kind": "outline", "style": "box", "ink": "add", "around": "tail", "pad": 10 },
            "r3": { "kind": "outline", "style": "box", "ink": "add", "around": "note" },
            "r4": { "kind": "outline", "style": "box", "ink": "add", "around": "total", "pad": 4 },
            "r5": { "kind": "outline", "style": "box", "ink": "add", "around": "sum" }
            """#)
        let e = try explainer(doc)
        let scene = e.still(after: -1)
        func box(_ id: String) throws -> CGRect {
            guard case let .box(r, _, _)? = scene.element(id)?.kind else { throw ExtentError.notABox(id) }
            return r
        }
        // (outline, line's size and face, anchor, `at`, pad)
        let cases: [(String, (Double, Bool), String, CGPoint, CGFloat)] = [
            ("r0", (40, true), "start", CGPoint(x: 100, y: 200), 0), ("r1", (40, true), "middle", CGPoint(x: 300, y: 200), 6),
            ("r2", (40, true), "end", CGPoint(x: 500, y: 200), 10), ("r3", (18, false), "start", CGPoint(x: 300, y: 300), 0),
            ("r4", (54, true), "middle", CGPoint(x: 300, y: 400), 4), ("r5", (44, true), "middle", CGPoint(x: 300, y: 500), 0),
        ]
        for (id, (size, display), anchor, at, pad) in cases {
            let set = try setSize("Gigypq", size: size, display: display)
            let x = anchor == "start" ? at.x : anchor == "end" ? at.x - set.width : at.x - set.width / 2
            let want = CGRect(x: x, y: at.y - set.height, width: set.width, height: set.height).insetBy(dx: -pad, dy: -pad)
            let got = try box(id)
            #expect(abs(got.minX - want.minX) < 1 && abs(got.minY - want.minY) < 1 && abs(got.width - want.width) < 1 && abs(got.height - want.height) < 1,
                "\(id): \(got), not \(want)")
        }
        // A text that is moved is enclosed where it has gone.
        let moved = try texts(#"""
            "mid": { "kind": "text", "at": [300, 200], "anchor": "middle", "size": 40, "text": "phrase" },
            "r": { "kind": "outline", "style": "box", "ink": "add", "around": "mid" }
            """#)
        let r = Resolver(moved, problem: DocumentFixture.values(("a", 1)), layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback())
        let before = try r.bounds(DocumentInstance("r"))
        r.state[DocumentInstance("mid"), default: InstanceState()].place = CGPoint(x: 350, y: 260)
        let after = try r.bounds(DocumentInstance("r"))
        #expect(abs(after.minX - before.minX - 50) < 1e-9 && abs(after.minY - before.minY - 60) < 1e-9 && after.size == before.size)
    }

    enum ExtentError: Error { case notABox(String) }

    // MARK: a repeated element that selects with its own i

    /// Twelve numerals, a ring repeated round each, and an arrow repeated from the middle to each,
    /// every one selecting `nums[i]`.
    @MainActor @Test func aRepeatedElementSelectsWithItsOwnIndex() throws {
        let doc = try texts(#"""
            "nums": { "kind": "text", "repeat": 12, "anchor": "middle", "size": 40, "let": { "num": "i + 1" },
                "at": ["400 + 300 * sin(30 * i + 30)", "420 - 300 * cos(30 * i + 30)"], "text": "numeral" },
            "rings": { "kind": "outline", "style": "ring", "ink": "multiply", "repeat": 12, "around": "nums[i]", "pad": 6 },
            "spokes": { "kind": "arrow", "ink": "add", "repeat": 12, "from": [400, 420], "to": "nums[i]" },
            "tail": { "kind": "outline", "style": "box", "ink": "add", "repeat": 3, "around": "first(i, nums)" }
            """#.replacingOccurrences(of: "\"numeral\"", with: "\"phrase\""))
        let e = try explainer(doc)
        let scene = e.still(after: -1)
        for k in 0..<12 {
            let numeral = try #require(Self.words(scene, "nums.\(k)"))
            let ring = try #require(Self.box(scene, "rings.\(k)"))
            let set = try setSize("Gigypq", size: 40, display: true)
            let at = numeral.at
            let want = CGRect(x: at.x - set.width / 2, y: at.y - set.height, width: set.width, height: set.height).insetBy(dx: -6, dy: -6)
            #expect(abs(ring.minX - want.minX) < 1 && abs(ring.minY - want.minY) < 1 && abs(ring.width - want.width) < 1,
                "ring \(k) is \(ring), not \(want)")
            guard case let .arrow(points, _, _)? = scene.element("spokes.\(k)")?.kind else { Issue.record("no spoke \(k)"); continue }
            // An arrow to a text ends 8 units above the box of the text as drawn.
            let end = try #require(points.last)
            #expect(abs(end.x - at.x) < 1e-9 && abs(end.y - (at.y - set.height - 8)) < 1, "spoke \(k) ends at \(end)")
        }
        // An instance whose selection is empty is not drawn, and one that selects two is round both.
        #expect(scene.element("tail.0") == nil || Self.box(scene, "tail.0") == nil)
        let two = try #require(Self.box(scene, "tail.2"))
        let one = try #require(Self.box(scene, "tail.1"))
        #expect(two.width > one.width && two.contains(one))
    }

    static func words(_ scene: Scene, _ id: String) -> Typeset? {
        if case let .words(_, set)? = scene.element(id)?.kind { return set }
        return nil
    }

    static func box(_ scene: Scene, _ id: String) -> CGRect? {
        if case let .box(r, _, _)? = scene.element(id)?.kind { return r }
        return nil
    }
}

// A document's own colours are drawn wherever a role is taken, in both appearances (EXP-20).
struct DocumentColourDrawingTests {
    static let hour = DocumentColour(name: "hour", light: RGB(hex: 0xB5481F), dark: RGB(hex: 0xF59623))
    static let minute = DocumentColour(name: "minute", light: RGB(hex: 0x8A4FD0), dark: RGB(hex: 0xA569E6))

    /// A document that draws with `hour` and `minute` wherever a role is taken, whose tag has `tagInk`.
    static func source(tagInk: String) -> String {
        ##"""
            {
              "format": "chalkscript-explainer", "version": "1.0", "profile": "open", "id": "coloured", "title": "Coloured",
              "sourceLocale": "en-US", "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
              "colours": {
                "hour": { "light": "#B5481F", "dark": "#F59623", "cue": "the short hand" },
                "minute": { "suggested": "purple", "cue": "the long hand" }
              },
              "elements": {
                "hand": { "kind": "shape", "rect": [0, 0, 20, 100], "fill": "hour" },
                "tint": { "kind": "shape", "rect": [30, 0, 20, 100], "fill": "hour.soft", "ink": "hour" },
                "words": { "kind": "text", "at": [100, 50], "text": "say", "ink": "minute" },
                "rule": { "kind": "line", "from": [0, 120], "to": [90, 120], "ink": "minute" },
                "go": { "kind": "arrow", "from": [0, 140], "to": [90, 140], "ink": "hour" },
                "ring": { "kind": "outline", "style": "ring", "rect": [0, 150, 50, 50], "ink": "minute" },
                "eq": { "kind": "text", "style": "equation", "at": [200, 50], "text": "eqEntry", "runs": { "a": { "ink": "hour" } } }
              },
              "sequence": ["s"],
              "steps": { "s": { "say": "line", "actions": {
                "tag": { "do": "tag", "target": "words", "text": "say"TAGINK, "dur": 5 },
                "tint": { "do": "tint", "target": "eq.a", "ink": "minute", "mark": true }
              } } },
              "wording": { "en-US": { "shared": { "say": { "text": "Hi", "visual": true }, "eqEntry": { "text": "{a} here", "visual": true } },
                "plain": { "line": "Look." } } }
            }
            """##.replacingOccurrences(of: "TAGINK", with: tagInk)
    }

    func explainer(tagInk: String = ", \"ink\": \"hour\"") throws -> DocumentExplainer {
        let r = ExplainerDocument.read(Data(Self.source(tagInk: tagInk).utf8))
        let d = try #require(r.document)
        // With no ink the tag is the answer's, which `minute` is too near to be drawn beside.
        #expect(r.conforms && r.findings.count == (tagInk.isEmpty ? 1 : 0), "\(r.findings)")
        return try DocumentExplainer(document: d, problem: DocumentFixture.values(("a", 1)))
    }

    func rgb(_ ink: Ink, dark: Bool) -> RGB { ink.rgb(ExplainerStyle.standard.palette(dark: dark)) }

    @Test(arguments: [false, true]) func theInkFillAndSoftFormsAreDrawnInTheAppearance(dark: Bool) throws {
        let e = try explainer()
        let scene = e.still(after: -1)
        let hour = Self.hour.value(dark: dark)!
        let minute = Self.minute.value(dark: dark)!
        let sheet = ExplainerStyle.standard.palette(dark: dark).sheet
        guard case let .shape(_, hand)? = scene.element("hand")?.kind, case let .shape(_, tint)? = scene.element("tint")?.kind,
            case let .words(_, set)? = scene.element("words")?.kind, case let .shape(_, rule)? = scene.element("rule")?.kind,
            case let .arrow(_, _, arrow)? = scene.element("go")?.kind, case let .box(_, _, ring)? = scene.element("ring")?.kind
        else { Issue.record("an element is not drawn as expected"); return }
        #expect(rgb(try #require(hand.fill), dark: dark) == hour)
        #expect(rgb(try #require(tint.fill), dark: dark) == DocumentColour.soft(hour, over: sheet, dark: dark))
        #expect(rgb(try #require(tint.stroke), dark: dark) == hour)
        #expect(rgb(set.ink, dark: dark) == minute)
        #expect(rgb(try #require(rule.stroke), dark: dark) == minute)
        #expect(rgb(.ink(arrow), dark: dark) == hour)
        #expect(rgb(.ink(ring), dark: dark) == minute)
    }

    @Test(arguments: [false, true]) func aTagAndATintedRunTakeTheirColoursAndAnEquationRunItsOwn(dark: Bool) throws {
        let e = try explainer()
        let hour = Self.hour.value(dark: dark)!
        let minute = Self.minute.value(dark: dark)!
        let scene = e.scene(step: 0, at: 1)
        guard case let .hueTag(_, _, _, tagHue)? = scene.element("words.tag")?.kind else { Issue.record("no tag in a hue of its own"); return }
        #expect(rgb(.ink(tagHue), dark: dark) == hour)
        guard case let .equation(line)? = e.still(after: 0).element("eq")?.kind, let mark = line.mark else { Issue.record("no marked run"); return }
        #expect(rgb(.ink(mark.op), dark: dark) == minute)
        #expect(rgb(.soft(mark.op), dark: dark) == DocumentColour.soft(minute, over: ExplainerStyle.standard.palette(dark: dark).sheet, dark: dark))
        guard case let .hue(runHue) = line.runs[0].role else { Issue.record("the run is not in a hue"); return }
        #expect(rgb(.ink(runHue), dark: dark) == hour)
    }

    @Test func aTagWithNoInkIsStillTheAnswersNumberTag() throws {
        guard case .numberTag? = try explainer(tagInk: "").scene(step: 0, at: 1).element("words.tag")?.kind else {
            Issue.record("not the answer's number tag")
            return
        }
    }
}


// A `vars` value that a `set` with `value` changes during a step, and what follows it (EXP-19,
// capability `drawing.follow`, section 9.7 of the format's reference).

/// A small document whose lit part, ring, arrow, hand and label follow the value `p`.
enum SweepFixture {
    static let json: JSONValue = try! JSONValue.parse(#"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "sweep", "title": "Sweep", "sourceLocale": "en-US",
          "requires": ["drawing.follow", "drawing.turn"],
          "params": { "phase": { "type": "int", "min": 0, "max": 7 } },
          "samples": [{ "phase": 3 }, { "phase": 0 }],
          "vars": { "p": "phase" },
          "elements": {
            "disc": { "kind": "shape", "ellipse": [335, 520, 210, 210], "ink": "line", "width": 2, "z": 1 },
            "lit": {
              "kind": "shape", "closed": true, "fill": "result", "z": 2,
              "let": { "side": "mod(p, 8) <= 4 ? 1 : -1" },
              "points": [
                { "arc": [440, 625, "105 * side", 105], "from": 0, "to": 180 },
                { "arc": [440, 625, "105 * side * cos(45 * p)", 105], "from": 180, "to": 0 }
              ]
            },
            "view": { "kind": "group", "members": "disc + lit", "z": 1 },
            "ring": {
              "kind": "outline", "style": "ring", "ink": "result", "z": 3,
              "let": { "rx": "440 + 170 * sin(270 - 45 * p)", "ry": "270 - 170 * cos(270 - 45 * p)" },
              "rect": ["rx - 46", "ry - 46", 92, 92]
            },
            "box": { "kind": "outline", "style": "box", "ink": "result", "around": "ring", "pad": 4 },
            "sight": {
              "kind": "arrow", "ink": "result", "z": 3,
              "let": { "b": "270 - 45 * p" },
              "from": ["440 + 40 * sin(b)", "270 - 40 * cos(b)"], "to": ["440 + 120 * sin(b)", "270 - 120 * cos(b)"]
            },
            "hand": { "kind": "line", "from": [440, 625], "to": [440, 540], "ink": "line", "turn": "45 * p", "pivot": [440, 625] },
            "day": {
              "kind": "text", "at": [590, 540], "text": "dayText",
              "let": { "night": "round(29.5 * mod(p, 8) / 8)" }
            }
          },
          "sequence": ["nextNight", "month"],
          "steps": {
            "nextNight": { "say": "nextNight", "actions": {
              "sweep": { "do": "set", "value": "p", "to": "phase + 1", "dur": 2 }
            } },
            "month": { "say": "month", "actions": {
              "sweep": { "do": "set", "value": "p", "to": "phase + 8", "dur": 8, "ease": "linear" }
            } }
          },
          "wording": { "en-US": {
            "shared": { "dayText": { "text": "Night {night}", "visual": true } },
            "plain": { "nextNight": "The next night.", "month": "A whole month." }
          } }
        }
        """#)

    static let problem = DocumentFixture.values(("phase", 3))

    static func document(_ edits: [String: String?] = [:]) throws -> ExplainerDocument {
        var doc = json
        for (pointer, text) in edits { doc = doc.setting(pointer, try text.map { try JSONValue.parse($0) }) }
        return try #require(ExplainerDocument.read(doc.data).document)
    }
}

@MainActor
struct ChangingValueTests {
    func explainer(_ edits: [String: String?] = [:]) throws -> DocumentExplainer {
        let d = try SweepFixture.document(edits)
        #expect(d.conforms, "\(d.findings)")
        return try DocumentExplainer(document: d, problem: SweepFixture.problem)
    }

    @Test func aSetFromThreeToFourOverTwoSecondsIsAtThreeAndAHalfAtOneSecond() throws {
        let e = try explainer()
        #expect(close(e.values(step: 0, at: 0)["p"] ?? -1, 3))
        #expect(close(e.values(step: 0, at: 1)["p"] ?? -1, 3.5))
        // The step ends at its end value, and the next step starts from it.
        #expect(close(e.values(step: 0, at: 5)["p"] ?? -1, 4))
        #expect(close(e.values(step: 1, at: 0)["p"] ?? -1, 4))
        // The next step's linear change from 4 to 11 over 8 seconds.
        #expect(close(e.values(step: 1, at: 4)["p"] ?? -1, 7.5))
        #expect(close(e.values(step: 1, at: 9)["p"] ?? -1, 11))
    }

    @Test func aMarkSetIsUndoneAtTheNextStep() throws {
        let e = try explainer(["/steps/nextNight/actions/sweep/mark": "true"])
        #expect(close(e.values(step: 0, at: 5)["p"] ?? -1, 4))
        #expect(close(e.values(step: 1, at: 0)["p"] ?? -1, 3))
    }

    @Test func theResolverGivesTheSetItsEndAndTheCurveOfTravel() throws {
        let d = try SweepFixture.document()
        let r = try d.resolve(problem: SweepFixture.problem, wording: "plain")
        let sweep = try #require(r.steps[0].actions.first)
        #expect(sweep.value == "p" && sweep.valueTo == 4 && close(sweep.duration, 2) && sweep.ease == "easeInOut" && sweep.targets.isEmpty)
        #expect(r.steps[1].actions.first?.ease == "linear")
        #expect(r.steps[1].actions.first?.valueTo == 11)
    }

    @Test func twoOverlappingSetsOfOneValueAreAnEvalError() throws {
        let d = try SweepFixture.document([
            "/steps/nextNight/actions/again": #"{"do": "set", "value": "p", "to": 9, "at": 1, "dur": 2}"#,
        ])
        #expect(d.conforms, "\(d.findings)")
        do {
            _ = try d.resolve(problem: SweepFixture.problem, wording: "plain")
            Issue.record("resolved")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.path == "/steps/nextNight/actions/again" && f.message.contains("/steps/nextNight/actions/sweep"), "\(f)")
        }
        // Back to back is not an overlap.
        let ok = try SweepFixture.document([
            "/steps/nextNight/actions/again": #"{"do": "set", "value": "p", "to": 9, "at": 2, "dur": 2}"#,
        ])
        let e = try DocumentExplainer(document: ok, problem: SweepFixture.problem)
        #expect(close(e.values(step: 0, at: 3)["p"] ?? -1, 6.5))
    }

    @Test func aMoveOfAnInstanceWhoseFirstPointFollowsIsAnEvalErrorAndOfAGroupHoldingItIsNot() throws {
        for target in ["lit", "ring", "sight", "box"] {
            let d = try SweepFixture.document([
                "/steps/nextNight/actions/shift": #"{"do": "move", "target": "\#(target)", "to": [10, 10]}"#,
            ])
            #expect(d.conforms, "\(d.findings)")
            do {
                _ = try d.resolve(problem: SweepFixture.problem, wording: "plain")
                Issue.record("\(target) was moved")
            } catch {
                let f = try #require(error.findings.first)
                #expect(f.code == .eval && f.path == "/steps/nextNight/actions/shift/target" && f.message.contains(target) && f.message.contains("move"), "\(f)")
            }
        }
        let group = try SweepFixture.document([
            "/steps/nextNight/actions/shift": #"{"do": "move", "target": "view", "to": [10, 10]}"#,
        ])
        _ = try group.resolve(problem: SweepFixture.problem, wording: "plain")
        // A text that only shows a following number is placed by its own `at`, so it may move.
        let text = try SweepFixture.document([
            "/steps/nextNight/actions/shift": #"{"do": "move", "target": "day", "to": [10, 10]}"#,
        ])
        _ = try text.resolve(problem: SweepFixture.problem, wording: "plain")
    }

    @Test func aTurnOfAnInstanceWhoseAngleFollowsIsAnEvalError() throws {
        let d = try SweepFixture.document(["/steps/nextNight/actions/spin": #"{"do": "turn", "target": "hand", "to": 90}"#])
        #expect(d.conforms, "\(d.findings)")
        do {
            _ = try d.resolve(problem: SweepFixture.problem, wording: "plain")
            Issue.record("resolved")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.path == "/steps/nextNight/actions/spin/target" && f.message.contains("hand"), "\(f)")
        }
        // The line's first point does not follow, so it may be moved.
        let moved = try SweepFixture.document(["/steps/nextNight/actions/shift": #"{"do": "move", "target": "hand", "to": [10, 10]}"#])
        _ = try moved.resolve(problem: SweepFixture.problem, wording: "plain")
    }

    @Test func anArcWhoseSweepExceedsThreeHundredSixtyOnlyAtThreeAndAHalfIsRefusedWithThatValue() throws {
        let d = try SweepFixture.document(["/elements/lit/points/0/to": #""p == 3.5 ? 361 : 180""#])
        #expect(d.conforms, "\(d.findings)")
        do {
            _ = try DocumentExplainer(document: d, problem: SweepFixture.problem)
            Issue.record("played")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.path == "/elements/lit/points/0" && f.message.contains("sweeps more than 360") && f.message.contains("p at 3.5"), "\(f)")
            #expect(f.time.map { close($0, 1) } == true, "\(f)")
        }
    }

    @Test func aValueThatIsChangedStartsAsANumber() throws {
        let d = try SweepFixture.document(["/vars/p": #""phase > 2""#])
        #expect(d.conforms, "\(d.findings)")
        do {
            _ = try d.resolve(problem: SweepFixture.problem, wording: "plain")
            Issue.record("resolved")
        } catch {
            #expect(error.findings.first?.path == "/vars/p")
        }
    }

    @Test func aStepAfterTheChangeSelectsAndTimesWithTheValueItStartsAt() throws {
        // The second step's action starts at the value `p` has then: 4, so at 4 - 3 = 1 second.
        let d = try SweepFixture.document([
            "/steps/month/actions/later": #"{"do": "fade", "target": "ring", "to": 0, "at": "p - phase"}"#,
        ])
        let r = try d.resolve(problem: SweepFixture.problem, wording: "plain")
        let later = try #require(r.steps[1].actions.first { $0.name == "later" })
        #expect(close(later.start, 1))
    }

    @Test func aDocumentWithNoChangingValuePlaysAsBefore() throws {
        let e = try DocumentExplainer(document: DocumentFixture.subtraction, problem: DocumentFixture.values(("a", 54), ("b", 26)), wording: "everyday")
        #expect(e.values(step: 0, at: 0.5).isEmpty)
    }
}

// A camera move within a step (section 13.15 of the format's reference, EXP-18): a `frame` moves the
// camera to a shot at a time in the step, nothing else runs while it does, and the step ends in the
// last one's shot.

enum FrameDocument {
    /// The whole drawing, then, in step `look`, a move to the Earth at 1 s, a pulse, and a move up to the
    /// sky; step `after` has no shot, so it plays in the sky.
    static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "frames", "title": "Frames", "sourceLocale": "en-US",
          "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
          "layouts": { "stage": { "size": [600, 400], "camera": true } },
          "elements": {
            "earth": { "kind": "shape", "ellipse": [90, 290, 20, 20], "fill": "text" },
            "star": { "kind": "shape", "ellipse": [490, 40, 20, 20], "fill": "text" }
          },
          "parts": { "earth": "earth", "star": "star" },
          "shots": { "onEarth": { "frame": ["earth"], "margin": 40 }, "onSky": { "frame": ["star"], "margin": 40 } },
          "sequence": ["look", "after"],
          "steps": {
            "look": { "say": "line", "actions": {
              "zoom": { "do": "frame", "shot": "onEarth", "at": 1 },
              "glow": { "do": "pulse", "target": "earth", "at": "end(zoom)" },
              "up": { "do": "frame", "shot": "onSky", "at": "end(glow) + 0.2" }
            } },
            "after": { "say": "line", "actions": { "ping": { "do": "pulse", "target": "star" } } }
          },
          "wording": { "en-US": { "plain": { "line": "Look." } } }
        }
        """#

    /// The document with `edits` made to its text, declaring `profile` unless that is nil.
    static func text(_ edits: [(String, String)], profile: String? = nil) -> String {
        var text = source
        if let profile { text = text.replacingOccurrences(of: #""id": "frames","#, with: #""profile": "\#(profile)", "id": "frames","#) }
        for (old, new) in edits {
            #expect(text.contains(old), "\(old)")
            text = text.replacingOccurrences(of: old, with: new)
        }
        return text
    }

    static func explainer(_ edits: [(String, String)] = [], profile: String? = nil) throws -> DocumentExplainer {
        let r = ExplainerDocument.read(Data(text(edits, profile: profile).utf8))
        let d = try #require(r.document)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        return try DocumentExplainer(document: d, problem: ["a": .number(1)])
    }

    /// The `motion` findings of the document with `edits` played under `profile`, which it must be.
    static func motion(_ edits: [(String, String)], profile: String?) throws -> [DocumentFinding] {
        try explainer(edits, profile: profile).resolved.findings.filter { $0.code == .motion }
    }

    /// What a refusal of the document with `edits` says, or "" when it is played. The document declares
    /// `profile`, which is the one whose motion rules refuse it unless another is given.
    static func refusal(_ edits: [(String, String)], profile: String? = "maths") -> String {
        do {
            _ = try explainer(edits, profile: profile)
            return ""
        } catch let e as DocumentRefusal {
            return e.description
        } catch {
            return "\(error)"
        }
    }
}

@MainActor
struct FrameTests {
    let move = ExplainerStyle.standard.camera.duration

    @Test func aFrameIsResolvedWithTheCamerasDurationAndCurve() throws {
        let e = try FrameDocument.explainer()
        let look = e.resolved.steps[0]
        #expect(look.lead == 0, "the step's own shot is the one the camera holds")
        let zoom = try #require(look.actions.first { $0.name == "zoom" })
        #expect(zoom.verb == "frame" && zoom.shot == "onEarth" && zoom.targets.isEmpty)
        #expect(close(zoom.start, 1) && close(zoom.duration, move) && close(zoom.end, 1 + move))
        #expect(zoom.ease == ExplainerStyle.standard.camera.easing)
        #expect(look.frames.map(\.name) == ["zoom", "up"] && look.endShot == "onSky")
        // A frame's own dur and ease replace the camera's.
        let slow = try FrameDocument.explainer([(#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "dur": 2, "ease": "linear" }"#)])
        let z = try #require(slow.resolved.steps[0].actions.first { $0.name == "zoom" })
        #expect(close(z.end, 3) && z.ease == "linear")
    }

    @Test func aFrameAtOneSecondMovesTheCameraFromOneSecondForTheCamerasDuration() throws {
        let e = try FrameDocument.explainer()
        let whole = try #require(e.film.camera(nil))
        let earth = try #require(e.film.camera("onEarth"))
        #expect(whole.view != earth.view)
        #expect(try #require(e.scene(step: 0, at: 0.5).camera) == whole)
        #expect(try #require(e.scene(step: 0, at: 1).camera) == whole, "the move starts at 1 s")
        let half = try #require(e.scene(step: 0, at: 1 + move / 2).camera)
        #expect(half.view != whole.view && half.view != earth.view)
        #expect(half.view.width < whole.view.width && half.view.width > earth.view.width)
        #expect(try #require(e.scene(step: 0, at: 1 + move).camera) == earth, "and lands after the camera's duration")
        #expect(try #require(e.scene(step: 0, at: 1 + move + 0.25).camera) == earth, "and holds while the pulse runs")
        // The player holds both moves under a touch, and the report names the shot moved to.
        let look = e.resolved.steps[0]
        let up = try #require(look.actions.first { $0.name == "up" })
        #expect(e.cameraMoves(step: 0) == [1...(1 + move), up.start...up.end])
        #expect(e.cameraReport(step: 0, at: 0.5, areaRatio: 1.5).shot == nil)
        #expect(e.cameraReport(step: 0, at: 1.2, areaRatio: 1.5).shot == "onEarth")
        #expect(e.cameraReport(step: 0, at: up.start + 0.1, areaRatio: 1.5).shot == "onSky")
    }

    @Test func theStepsStillIsFramedOnTheLastFramesShotAndTheNextStepBeginsThere() throws {
        let e = try FrameDocument.explainer()
        let sky = try #require(e.film.camera("onSky"))
        let look = e.resolved.steps[0]
        #expect(try #require(e.still(after: 0).camera) == sky)
        #expect(try #require(e.scene(step: 0, at: look.duration).camera) == sky)
        #expect(e.cameraReport(step: 0, at: look.duration, areaRatio: 1.5).shot == "onSky")
        // The next step has no shot, so it keeps the one the camera holds: no lead, and the sky throughout.
        let after = e.resolved.steps[1]
        #expect(after.shot == "onSky" && after.lead == 0)
        #expect(try #require(e.scene(step: 1, at: 0).camera) == sky)
        // A next step in another shot moves from the sky.
        let back = try FrameDocument.explainer([(#""after": { "say": "line", "#, #""after": { "say": "line", "shot": "onEarth", "#)])
        #expect(back.resolved.steps[1].lead > 0)
        #expect(try #require(back.scene(step: 1, at: 0).camera) == sky)
        #expect(try #require(back.scene(step: 1, at: back.resolved.steps[1].lead).camera) == back.film.camera("onEarth"))
    }

    @Test func aFrameInAStepWithALeadIsTimedAfterTheLead() throws {
        let e = try FrameDocument.explainer([(#""look": { "say": "line", "#, #""look": { "say": "line", "shot": "onSky", "#)])
        let look = e.resolved.steps[0]
        #expect(look.lead > 0)
        let zoom = try #require(look.actions.first { $0.name == "zoom" })
        #expect(close(zoom.start, look.lead + 1))
        // The move starts from the step's own shot, once the lead has landed on it.
        #expect(try #require(e.scene(step: 0, at: look.lead + 0.5).camera) == e.film.camera("onSky"))
        #expect(try #require(e.scene(step: 0, at: zoom.end).camera) == e.film.camera("onEarth"))
        // A step that cuts has no lead, and its frames still move.
        let cut = try FrameDocument.explainer([(#""look": { "say": "line", "#, #""look": { "say": "line", "shot": "onSky", "camera": "cut", "#)])
        let z = try #require(cut.resolved.steps[0].actions.first { $0.name == "zoom" })
        #expect(cut.resolved.steps[0].lead == 0 && close(z.start, 1))
        #expect(try #require(cut.scene(step: 0, at: 1 + move / 2).camera).view != cut.film.camera("onEarth")?.view)
    }

    @Test func aFrameWithNoDurationCuts() throws {
        let e = try FrameDocument.explainer([(#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "dur": 0 }"#)])
        #expect(try #require(e.scene(step: 0, at: 0.999).camera) == e.film.camera(nil))
        #expect(try #require(e.scene(step: 0, at: 1).camera) == e.film.camera("onEarth"))
        #expect(e.cameraMoves(step: 0).count == 1, "a cut is not a move a touch holds")
    }

    @Test func anAppearThatOverlapsAFrameIsAnEvalErrorNamingBoth() throws {
        let said = FrameDocument.refusal([(#""glow": {"#, #""pop": { "do": "appear", "target": "star", "at": 1.5 }, "glow": {"#)])
        #expect(said.contains("error motion") && said.contains("/steps/look/actions/pop") && said.contains("/steps/look/actions/zoom"), "\(said)")
        #expect(said.contains("nothing else runs while the camera moves"), "\(said)")
        // An instant action during the move is refused too; one at its end, and a line said during it, are not.
        let instant = FrameDocument.refusal([(#""glow": {"#, #""tone": { "do": "look", "target": "earth", "value": "traded", "at": 1.2 }, "glow": {"#)])
        #expect(instant.contains("/steps/look/actions/tone"), "\(instant)")
        #expect(FrameDocument.refusal([(#""glow": {"#, #""more": { "do": "say", "line": "line", "at": 1.3 }, "glow": {"#)]) == "")
        // Two frames that overlap, or that start together, are refused.
        let two = FrameDocument.refusal([(#""at": "end(glow) + 0.2""#, #""at": 1.5"#)])
        #expect(two.contains("eval") && two.contains("/steps/look/actions/"), "\(two)")
        let together = FrameDocument.refusal([
            (#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "dur": 0 }"#), (#""at": "end(glow) + 0.2""#, #""at": 1, "dur": 0"#),
            (#""at": "end(zoom)" }"#, #""at": 2 }"#),
        ])
        #expect(together.contains("same moment"), "\(together)")
    }

    @Test func twoFramesThatStartTogetherOrOverlapAreEvalErrorsInEveryProfile() throws {
        let overlap = [(#""at": "end(glow) + 0.2""#, #""at": 1.5"#)]
        let together = [
            (#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "dur": 0 }"#), (#""at": "end(glow) + 0.2""#, #""at": 1, "dur": 0"#),
            (#""at": "end(zoom)" }"#, #""at": 2 }"#),
        ]
        for profile in ["maths", "open", nil] {
            let two = FrameDocument.refusal(overlap, profile: profile)
            #expect(two.contains("error eval") && two.contains("one shot at a time") && !two.contains("motion"), "\(profile ?? "none"): \(two)")
            let same = FrameDocument.refusal(together, profile: profile)
            #expect(same.contains("error eval") && same.contains("same moment"), "\(profile ?? "none"): \(same)")
        }
    }

    @Test func anActionDuringAFrameIsOneWarningNamingEveryActionInOpenAndWithNoProfile() throws {
        let both = [(#""glow": {"#, #""pop": { "do": "appear", "target": "star", "at": 1.5 }, "tone": { "do": "pulse", "target": "star", "at": 1.2 }, "glow": {"#)]
        for profile in ["open", nil] {
            let found = try FrameDocument.motion(both, profile: profile)
            let f = try #require(found.first)
            #expect(found.count == 1 && f.severity == .warning && f.path == "/steps/look/actions/zoom", "\(profile ?? "none"): \(found)")
            #expect(f.message.contains("/steps/look/actions/pop") && f.message.contains("/steps/look/actions/tone"), "\(f.message)")
            #expect(f.message.contains("the maths profile refuses this") && f.message.contains("nothing else runs while the camera moves"), "\(f.message)")
        }
        // Under maths the same document is refused, naming every action too.
        let said = FrameDocument.refusal(both)
        #expect(said.contains("error motion") && said.contains("/steps/look/actions/pop") && said.contains("/steps/look/actions/tone"), "\(said)")
        // A frame that nothing runs beside gives none.
        #expect(try FrameDocument.motion([], profile: "open").isEmpty)
    }

    @Test func aWaitForTheVoiceInsideAFrameIsRefusedAndOneAtItsStartIsNot() throws {
        let inside = FrameDocument.refusal([(#""glow": {"#, #""more": { "do": "say", "line": "line", "at": 1.3, "wait": "voice" }, "glow": {"#)])
        #expect(inside.contains("error motion") && inside.contains("/steps/look/actions/more/wait") && inside.contains("part way"), "\(inside)")
        #expect(FrameDocument.refusal([(#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "wait": "voice" }"#)]) == "")
        for profile in ["open", nil] {
            let found = try FrameDocument.motion([(#""glow": {"#, #""more": { "do": "say", "line": "line", "at": 1.3, "wait": "voice" }, "glow": {"#)], profile: profile)
            #expect(found.count == 1 && found.first?.severity == .warning && found.first?.path == "/steps/look/actions/more/wait", "\(found)")
            #expect(found.first?.message.contains("part way") == true && found.first?.message.contains("the maths profile refuses this") == true, "\(found)")
        }
    }

    @Test func theReaderRefusesAFrameWithoutAShotWithATargetOrAMarkOrOutsideTheStepsActions() throws {
        func reading(_ edits: [(String, String)]) -> DocumentReading { read(FrameDocument.text(edits)) }
        has(reading([(#""shot": "onEarth", "at": 1"#, #""at": 1"#)]), .error, .schema, "/steps/look/actions/zoom", "requires")
        has(reading([(#""shot": "onEarth", "at": 1"#, #""shot": "nowhere", "at": 1"#)]), .error, .ref, "/steps/look/actions/zoom/shot", "no shot")
        has(reading([(#""shot": "onEarth", "at": 1"#, #""shot": "onEarth", "at": 1, "target": "earth""#)]), .error, .schema, "/steps/look/actions/zoom/target")
        has(reading([(#""shot": "onEarth", "at": 1"#, #""shot": "onEarth", "at": 1, "mark": true"#)]), .error, .schema, "/steps/look/actions/zoom/mark", "not a mark")
        // A cut written the way a step writes it, or as a key of its own, is refused with the way to write it.
        has(reading([(#""shot": "onEarth", "at": 1"#, #""shot": "onEarth", "at": 1, "cut": true"#)]), .error, .schema, "/steps/look/actions/zoom/cut", "\"dur\": 0")
        has(reading([(#""shot": "onEarth", "at": 1"#, #""shot": "onEarth", "at": 1, "camera": "cut""#)]), .error, .schema, "/steps/look/actions/zoom/camera", "\"dur\": 0")
        has(reading([(#""ping": { "do": "pulse", "target": "star" }"#,
            #""ping": { "do": "each", "target": "star", "gap": 1, "then": { "go": { "do": "frame", "shot": "onEarth" } } }"#)]),
            .error, .schema, "/steps/after/actions/ping/then/go/do", "each")
        has(reading([(#""after": { "say": "line", "#, #""after": { "say": "line", "why": { "say": "line", "actions": { "go": { "do": "frame", "shot": "onEarth" } } }, "#)]),
            .error, .schema, "/steps/after/why/actions/go/do")
    }

    @Test func aFrameBeforeTheChangeAFollowingShotFollowsIsRefusedAndOneAfterItMovesOn() throws {
        let ground = [(#""shots": { "close": {"#, #""shots": { "ground": { "region": [150, 380, 500, 60] }, "close": {"#)]
        func sprout(_ frame: String) -> [(String, String)] {
            SproutDocument.following + ground + [(
                #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
                #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "look": \#(frame)"#)]
        }
        do {
            // A cut at 0 overlaps nothing, but it leaves the shot the change is followed in.
            _ = try SproutDocument.explainer(height: 220, sprout(#"{ "do": "frame", "shot": "ground", "dur": 0 }"#))
            Issue.record("a frame before the followed change is played")
        } catch let e as DocumentRefusal {
            #expect(e.description.contains("/steps/grow/actions/look") && e.description.contains("only after the change it follows"), "\(e)")
            #expect(e.findings.first?.code == .eval, "an error in every profile: \(e)")
        }
        let e = try SproutDocument.explainer(height: 220, sprout(#"{ "do": "frame", "shot": "ground", "at": "end(grow)" }"#))
        let follow = try #require(e.film.followCameras[1])
        let look = try #require(e.resolved.steps[1].actions.first { $0.name == "look" })
        #expect(try #require(e.scene(step: 1, at: look.start).camera) == follow.last)
        let landed = try #require(e.scene(step: 1, at: look.end).camera)
        #expect(landed.shot == "ground" && landed.view != follow.last.view)
        #expect(try #require(e.still(after: 1).camera) == landed)
        #expect(e.cameraReport(step: 1, at: look.start + 0.1, areaRatio: 1.6).follows == nil)
    }

    @Test func withoutTheCameraAFrameChangesNothingAndKeepsItsTime() throws {
        let e = try FrameDocument.explainer([(#""camera": true"#, #""camera": false"#)])
        let zoom = try #require(e.resolved.steps[0].actions.first { $0.name == "zoom" })
        #expect(close(zoom.start, 1) && close(zoom.end, 1 + move))
        #expect(e.scene(step: 0, at: 1.5).camera == nil && e.still(after: 0).camera == nil)
        #expect(e.cameraMoves(step: 0).isEmpty)
    }

    @Test func aDocumentWithoutAFrameIsFramedAsBefore() throws {
        let e = try FrameDocument.explainer([
            (#""zoom": { "do": "frame", "shot": "onEarth", "at": 1 },"#, ""), (#""glow": { "do": "pulse", "target": "earth", "at": "end(zoom)" },"#, #""glow": { "do": "pulse", "target": "earth" }"#),
            (#""up": { "do": "frame", "shot": "onSky", "at": "end(glow) + 0.2" }"#, ""),
        ])
        #expect(e.resolved.steps[0].frames.isEmpty && e.resolved.steps[0].endShot == nil)
        #expect(e.film.frameMoves.allSatisfy { $0.isEmpty })
        #expect(try #require(e.still(after: 0).camera) == e.film.camera(nil))
    }
}

// What a profile says of the motion rules (EXP-20): `rules` refuses a document that breaks one about what a
// learner can follow, and `advice` reports it as a warning.

@MainActor
struct MotionProfileTests {
    @Test func theTwoExamplesResolveAtEverySampleWithNoMotionFinding() throws {
        for document in [DocumentFixture.subtraction, DocumentFixture.equalGroups] {
            #expect(!document.samples.isEmpty)
            for sample in document.samples {
                let e = try DocumentExplainer(document: document, problem: sample)
                #expect(e.resolved.findings.isEmpty, "\(document.id) at \(sample): \(e.resolved.findings)")
            }
        }
    }

    @Test func theBundledProfilesStateTheirMotion() throws {
        #expect(try #require(ExplainerStyle.profiles["maths"]?.profile).motion == .rules)
        #expect(try #require(ExplainerStyle.profiles["open"]?.profile).motion == .advice)
        #expect(ExplainerStyle.profiles[ExplainerStyle.defaultProfile]?.profile?.motion == .advice, "a document with no profile reads as the default")
    }

    @Test func aProfileFileWithoutMotionReadsAsRulesAndAnUnknownValueIsListedWithItsPath() throws {
        func style(_ motion: String) -> ExplainerStyle {
            let text = #"{ "format": "explainer-style", "version": 1, "profile": { "id": "plain", "title": "Plain", "overrides": "free"\#(motion), "fixed": {} } }"#
            return ExplainerStyle.read(Data(text.utf8), over: .standard)
        }
        let without = style("")
        #expect(without.profile?.motion == .rules)
        #expect(!without.issues.contains { $0.path.hasSuffix("motion") }, "\(without.issues)")
        #expect(style(#", "motion": "advice""#).profile?.motion == .advice)
        let unknown = style(#", "motion": "loose""#)
        #expect(unknown.profile?.motion == .rules, "an unknown value takes the default")
        let issue = try #require(unknown.issues.first { $0.path.hasSuffix("motion") })
        #expect(issue.kind == .invalid && issue.note.contains("\"loose\" is not rules or advice"), "\(unknown.issues)")
    }
}

// A document `let` that names a changing value follows it, as an element's `let` does.
@MainActor
struct SharedLetFollowingTests {
    func explainer(_ doc: JSONValue) throws -> DocumentExplainer {
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        return try DocumentExplainer(document: d, problem: SweepFixture.problem)
    }

    @Test func theRingAndTheSightAreDrawnAsWhenEachElementWritesItsOwnLet() throws {
        let own = try explainer(SweepFixture.json)
        let shared = try explainer(SharedLetReaderTests.shared)
        for (step, times) in [(0, [0, 0.5, 1, 1.7, 2]), (1, [0, 2, 4.5, 8])] as [(Int, [Double])] {
            for t in times {
                for name in ["ring", "box", "sight"] {
                    #expect(shared.scene(step: step, at: t).element(name)?.kind == own.scene(step: step, at: t).element(name)?.kind, "\(name) in step \(step) at \(t)")
                }
            }
        }
        #expect(shared.scene(step: 0, at: 0).element("ring")?.kind != shared.scene(step: 0, at: 1).element("ring")?.kind)
        #expect(shared.still(after: 0).elements == own.still(after: 0).elements)
    }

    @Test func aLetThroughAnotherLetFollowsToo() throws {
        // `aim` is `b + 10`; a sight written with it turns with p and differs from one written with `b`.
        let doc = SharedLetReaderTests.shared
            .setting("/elements/sight/from", try JSONValue.parse(#"["440 + 40 * sin(aim)", "270 - 40 * cos(aim)"]"#))
        let e = try explainer(doc)
        #expect(e.scene(step: 0, at: 0).element("sight")?.kind != e.scene(step: 0, at: 1).element("sight")?.kind)
        let plain = try explainer(SharedLetReaderTests.shared)
        #expect(e.scene(step: 0, at: 1).element("sight")?.kind != plain.scene(step: 0, at: 1).element("sight")?.kind)
    }

    @Test func aLetThatNamesNoValueDoesNotFollowAndIsFixed() throws {
        let doc = SharedLetReaderTests.shared
            .setting("/let/k", .string("phase * 20"))
            .setting("/elements/hand/from", try JSONValue.parse(#"["380 + k", 625]"#))
        let e = try explainer(doc)
        #expect(e.scene(step: 0, at: 0).element("hand")?.kind == e.scene(step: 0, at: 1).element("hand")?.kind)
    }

    @Test func aLetIsEvaluatedAgainAtEachValueAndKeptForTheValueItWasComputedAt() throws {
        let d = try #require(ExplainerDocument.read(SharedLetReaderTests.shared.data).document)
        let r = Resolver(d, problem: SweepFixture.problem, layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback(control: .paced, counts: .spoken, countPace: 1))
        func rx() throws -> Double {
            guard case let .number(n)? = try r.value(of: "rx") else { throw EvalFailure(path: "", message: "rx") }
            return n
        }
        func expected(_ p: Double) -> Double { 440 + 170 * sin((270 - 45 * p) * Double.pi / 180) }
        r.varValues["p"] = .number(3)
        #expect(close(try rx(), expected(3)))
        r.varValues["p"] = .number(3.5)
        #expect(close(try rx(), expected(3.5)))
        r.varValues["p"] = .number(3)
        #expect(close(try rx(), expected(3)))
    }
}

// The value of another instance's `let` (section 6.3, `s.m`): eight moons whose three parts name one
// place, written once in the dark disc.
@MainActor
struct InstanceLetResolutionTests {
    static func moons(shared: Bool, radius: Int = 24) -> JSONValue {
        let place = #"{"mx": "300 + 150 * sin(270 - 45 * i)", "my": "260 - 150 * cos(270 - 45 * i)"}"#
        let own = shared ? "" : #", "let": \#(place)"#
        let mx = shared ? "orbDark[i].mx" : "mx"
        let my = shared ? "orbDark[i].my" : "my"
        return try! JSONValue.parse(#"""
            {
              "format": "chalkscript-explainer", "version": "1.0", "id": "moons", "title": "Moons", "sourceLocale": "en-US",
              "params": {}, "samples": [{}],
              "elements": {
                "orbDark": { "kind": "shape", "repeat": 8, "ellipse": ["mx - \#(radius)", "my - \#(radius)", \#(2 * radius), \#(2 * radius)], "fill": "muted", "ink": "line", "z": 1, "let": \#(place) },
                "orbLit": { "kind": "shape", "repeat": 8, "closed": true, "fill": "result", "z": 2, "points": [{ "arc": ["\#(mx)", "\#(my)", \#(radius)], "from": 180, "to": 360 }]\#(own) },
                "nearArc": { "kind": "shape", "repeat": 8, "ink": "result", "width": 6, "z": 3, "let": { "b": "450 - 45 * i"\#(shared ? "" : ", \"mx\": \"300 + 150 * sin(270 - 45 * i)\", \"my\": \"260 - 150 * cos(270 - 45 * i)\"") },
                  "points": [{ "arc": ["\#(mx)", "\#(my)", \#(radius + 7)], "from": "b - 55", "to": "b + 55" }] },
                "moon": { "kind": "group", "repeat": 8, "members": "orbDark[i] + orbLit[i] + nearArc[i]" }
              },
              "sequence": ["show"],
              "steps": { "show": { "say": "show", "actions": { "in": { "do": "appear", "target": "moon[3]" } } } },
              "wording": { "en-US": { "plain": { "show": "The Moon." } } }
            }
            """#)
    }

    func explainer(_ doc: JSONValue) throws -> DocumentExplainer {
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        return try DocumentExplainer(document: d, problem: [:])
    }

    @Test func theThreePartsOfEachMoonAreDrawnWherTheirOwnLetsWouldPutThem() throws {
        // `orbLit` and `nearArc` take the place from `orbDark[i]`; with a `let` of their own they draw the same.
        let shared = try explainer(Self.moons(shared: true))
        let own = try explainer(Self.moons(shared: false))
        #expect(shared.still(after: 0).elements == own.still(after: 0).elements)
        #expect(shared.still(after: -1).elements == own.still(after: -1).elements)
    }

    @Test func aChangeToTheRadiusInOneElementKeepsEveryMoonsPartsTogether() throws {
        // The lit half and the arc are drawn from the dark disc's place, so a larger disc moves nothing of the lit half's place.
        let small = try explainer(Self.moons(shared: true))
        let larger = try explainer(Self.moons(shared: true, radius: 30))
        #expect(small.still(after: 0).elements != larger.still(after: 0).elements)
    }

    @Test func anIndexOutOfRangeIsAnEvalError() throws {
        let doc = Self.moons(shared: true).setting("/elements/orbLit/repeat", .number(9))
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        do {
            _ = try DocumentExplainer(document: d, problem: [:])
            Issue.record("played")
        } catch {
            let f = try #require(error.findings.first)
            #expect(f.code == .eval && f.message.contains("orbDark[8]") && f.message.contains("outside"), "\(f)")
        }
    }

    @Test func twoElementsWhoseLetsNameEachOthersAreReportedByTheReaderAndNeverLoop() throws {
        let doc = Self.moons(shared: true)
            .setting("/elements/orbDark/let/mx", .string("300 + 150 * sin(270 - 45 * i) + 0 * nearArc[i].c"))
            .setting("/elements/nearArc/let/c", .string("orbLit[i].k"))
            .setting("/elements/orbLit/let", try JSONValue.parse(#"{"k": "orbDark[i].mx"}"#))
        let r = ExplainerDocument.read(doc.data)
        #expect(r.findings.contains { $0.code == .expr && $0.message.contains("cycle") }, "\(r.findings)")
        // The player refuses a document with the cycle; a resolver asked for a value on it says so and ends.
        let d = try #require(r.document)
        let resolver = Resolver(d, problem: [:], layout: "stage", area: nil, wording: "plain", locale: "en-US", playback: DocumentPlayback(control: .paced, counts: .spoken, countPace: 1))
        do {
            _ = try resolver.letValue(of: DocumentInstance("orbDark", 2), "mx")
            Issue.record("evaluated")
        } catch {
            #expect(error.message.contains("depends on itself"), "\(error)")
        }
    }

    @Test func aMoonWhosePlaceFollowsANumberKeepsItsPartsTogetherThroughTheNumber() throws {
        // One Moon whose place is a let of `orbDark` that names `p`: `orbLit` follows through `orbDark.mx`.
        let doc = try JSONValue.parse(#"""
            {
              "format": "chalkscript-explainer", "version": "1.0", "id": "moon", "title": "Moon", "sourceLocale": "en-US",
              "requires": ["drawing.follow"], "params": {}, "samples": [{}], "vars": { "p": 0 },
              "elements": {
                "orbDark": { "kind": "shape", "ellipse": ["mx - 24", "my - 24", 48, 48], "fill": "muted", "ink": "line", "z": 1,
                  "let": { "mx": "300 + 150 * sin(270 - 45 * p)", "my": "260 - 150 * cos(270 - 45 * p)" } },
                "orbLit": { "kind": "shape", "closed": true, "fill": "result", "z": 2,
                  "points": [{ "arc": ["orbDark.mx", "orbDark.my", 24], "from": 180, "to": 360 }] }
              },
              "sequence": ["go"],
              "steps": { "go": { "say": "go", "actions": { "go": { "do": "set", "value": "p", "to": 1, "dur": 1 } } } },
              "wording": { "en-US": { "plain": { "go": "It goes round." } } }
            }
            """#)
        let e = try explainer(doc)
        func lit(_ t: Double) -> SceneElement.Kind? { e.scene(step: 0, at: t).element("orbLit")?.kind }
        #expect(lit(0) != lit(0.5) && lit(0.5) != lit(1))
        // The lit half is where the dark disc's place puts it: the same arc as a Moon that names `p` itself.
        let own = try explainer(doc.setting("/elements/orbLit/points/0/arc", try JSONValue.parse(
            #"["300 + 150 * sin(270 - 45 * p)", "260 - 150 * cos(270 - 45 * p)", 24]"#)))
        for t in [0, 0.25, 0.5, 1] as [Double] {
            #expect(e.scene(step: 0, at: t).element("orbLit")?.kind == own.scene(step: 0, at: t).element("orbLit")?.kind, "at \(t)")
        }
    }
}

// Marks in a line and waits for them (EXP-10, sections 12.6 and 14 of the reference): what the
// resolver gives, what the stand-in voice estimates, and how the player holds the clock.

/// Step `meet` says a line with a mark before "Here is our Earth", and its `earthIn` waits for it;
/// step `go` changes the value `p` that `moon` follows, and its second change waits for a mark.
enum MarkFixture {
    static let json: JSONValue = try! JSONValue.parse(#"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "marks", "title": "Marks", "sourceLocale": "en-US",
          "requires": ["drawing.follow"],
          "params": { "a": { "type": "int", "min": 1, "max": 3 } }, "samples": [{ "a": 1 }],
          "vars": { "p": 0 },
          "elements": {
            "sun": { "kind": "shape", "ellipse": [40, 160, 40, 40], "fill": "text", "start": { "opacity": 0 } },
            "earth": { "kind": "shape", "ellipse": [200, 160, 40, 40], "fill": "text", "start": { "opacity": 0 } },
            "moon": { "kind": "shape", "ellipse": ["300 + 100 * p", 160, 20, 20], "fill": "text" }
          },
          "sequence": ["meet", "go"],
          "steps": {
            "meet": { "say": "meet", "actions": {
              "sunIn": { "do": "appear", "target": "sun", "dur": 0.5 },
              "earthIn": { "do": "appear", "target": "earth", "at": 0.5, "dur": 0.5, "wait": "@earth" }
            } },
            "go": { "say": "go", "actions": {
              "half": { "do": "set", "value": "p", "to": 0.5, "dur": 0.5 },
              "rest": { "do": "set", "value": "p", "to": 1, "at": 0.5, "dur": 1, "wait": "@rest" }
            } }
          },
          "wording": { "en-US": {
            "shared": {},
            "plain": {
              "meet": "Here is the Sun. {@earth}Here is our Earth. And here is the Moon.",
              "go": "The Moon moves a little. {@rest}Now it moves on."
            }
          } }
        }
        """#)

    static let problem = DocumentFixture.values(("a", 1))

    static func document(_ edits: [String: String?] = [:]) throws -> ExplainerDocument {
        var doc = json
        for (pointer, text) in edits { doc = doc.setting(pointer, try text.map { try JSONValue.parse($0) }) }
        let d = try #require(ExplainerDocument.read(doc.data).document)
        #expect(d.conforms, "\(d.findings)")
        return d
    }

    static func explainer(_ edits: [String: String?] = [:], locale: String? = nil) throws -> DocumentExplainer {
        try DocumentExplainer(document: document(edits), problem: problem, locale: locale)
    }

    /// The same step in Spanish with no mark in its line.
    static let withoutMark: [String: String?] = [
        "/wording/es": #"{"shared": {}, "plain": {"meet": "Aquí está el Sol. Aquí está nuestra Tierra. Y aquí está la Luna.", "go": "La Luna se mueve."}}"#,
    ]
}

/// A voice that is told of no mark, as one written before marks would be.
@MainActor
final class MarklessVoice: ExplainerVoice {
    private let inner = EstimatedVoice()
    func say(_ line: Line, onFinish: @escaping @MainActor () -> Void) { inner.say(line, onFinish: onFinish) }
    func say(_ line: Line, onMark: @escaping @MainActor (String) -> Void, onFinish: @escaping @MainActor () -> Void) { inner.say(line, onFinish: onFinish) }
    func stop() { inner.stop() }
    func advance(by seconds: Double) { inner.advance(by: seconds) }
}

/// A voice that implements only what the protocol required before marks.
@MainActor
final class RequiredOnlyVoice: ExplainerVoice {
    private let inner = EstimatedVoice()
    func say(_ line: Line, onFinish: @escaping @MainActor () -> Void) { inner.say(line, onFinish: onFinish) }
    func stop() { inner.stop() }
    func advance(by seconds: Double) { inner.advance(by: seconds) }
}

@MainActor
struct MarkTests {
    /// Plays step `k` a hundredth of a second at a time until `done` or `limit` seconds, and returns the seconds
    /// the player's clock ran for, where `done` is told the player.
    func play(_ e: DocumentExplainer, step k: Int, voice: any ExplainerVoice, limit: Double = 30, until done: (ExplainerPlayer) -> Bool) -> (player: ExplainerPlayer, seconds: Double) {
        let player = ExplainerPlayer(explainer: e, voice: voice, drivesItself: false)
        player.show(step: k)
        var clock = 0.0
        while !done(player), clock < limit {
            player.advance(by: 0.01)
            clock += 0.01
        }
        return (player, clock)
    }

    @Test func aMarkIsAbsentFromTheShownAndTheSpokenLineAndPositionedInTheSpokenOne() throws {
        let r = try MarkFixture.document().resolve(problem: MarkFixture.problem)
        let line = r.steps[0].line
        #expect(line.shown == "Here is the Sun. Here is our Earth. And here is the Moon.")
        #expect(line.spoken == line.shown)
        #expect(line.marks == [LineMark(name: "earth", offset: 17)])
        #expect(line.line.marks == line.marks && line.line.display == line.shown)
        // A number spelled out for the voice moves the mark in the spoken form only.
        let tiny = DocumentFixture.tiny
            .setting("/wording/en-US/plain/show", .string("There are {a} apples. {@m}Eat them."))
            .setting("/steps/show/actions/draw/wait", .string("@m"))
        let d = try #require(ExplainerDocument.read(tiny.data).document)
        #expect(d.conforms, "\(d.findings)")
        let t = try d.resolve(problem: DocumentFixture.values(("a", 3)), wording: "plain").steps[0].line
        #expect(t.shown == "There are 3 apples. Eat them." && t.spoken == "There are three apples. Eat them.")
        #expect(t.marks == [LineMark(name: "m", offset: 24)] && String((t.spoken ?? "").unicodeScalars.dropFirst(24).prefix(3)) == "Eat")
    }

    @Test func theEstimatePutsAMarkAfterTheWordsBeforeIt() throws {
        let line = try MarkFixture.document().resolve(problem: MarkFixture.problem).steps[0].line.line
        let earth = try #require(line.marks.first)
        // 0.3 s and a third of a second for each of the four words before it.
        #expect(close(ReadingTime.seconds(to: earth, in: line), 0.3 + 4.0 / 3))
        #expect(String(format: "%.2f", ReadingTime.seconds(to: earth, in: line)) == "1.63")
        #expect(close(ReadingTime.seconds(line), 0.3 + 13.0 / 3))
        // A line with no words reaches its marks at once.
        #expect(ReadingTime.seconds(to: LineMark(name: "m", offset: 0), in: Line(key: "k", display: "", spoken: "")) == 0)
    }

    @Test func theStandInVoiceReportsAMarkWhenItsEstimateHasPassedAndBeforeTheLinesEnd() throws {
        let line = try MarkFixture.document().resolve(problem: MarkFixture.problem).steps[0].line.line
        let voice = EstimatedVoice()
        var marks: [String] = []
        var finished = false
        voice.say(line, onMark: { marks.append($0) }, onFinish: { finished = true })
        voice.advance(by: 1.6)
        #expect(marks.isEmpty && !finished)
        voice.advance(by: 0.04)
        #expect(marks == ["earth"] && !finished)
        voice.advance(by: 3)
        #expect(marks == ["earth"] && finished)
    }

    @Test func theResolverGivesAWaitForAMarkItsOwnHoldAndNoWaitForTheVoice() throws {
        let r = try MarkFixture.document().resolve(problem: MarkFixture.problem)
        let meet = r.steps[0]
        let earthIn = try #require(meet.actions.first { $0.name == "earthIn" })
        #expect(earthIn.waitsForMark == "earth" && !earthIn.waitsForVoice)
        #expect(meet.waits.isEmpty && meet.markWaits == [MarkWait(time: 0.5, mark: "earth")] && meet.holds == [0.5])
        // The script holds the clock for the mark, after the lines said at its moment.
        let e = try MarkFixture.explainer()
        let events = e.script(for: 0).events
        #expect(events.contains(StepEvent(0.5, .waitForMark("earth"))) && !events.contains { $0.action == .waitForVoice })
    }

    @Test func theClockHoldsAtTheWaitUntilTheVoiceReachesTheMark() throws {
        let e = try MarkFixture.explainer()
        let (player, seconds) = play(e, step: 0, voice: EstimatedVoice()) { $0.time > 0.5 }
        // The mark is at 0.3 + 4/3 s; the clock was held at the action's start until then.
        #expect(abs(seconds - (0.3 + 4.0 / 3)) < 0.02, "\(seconds)")
        #expect(player.voiceBusy, "the line is still being said")
        // The step then ends with the line, at 0.3 + 13/3 s.
        let (_, whole) = play(e, step: 0, voice: EstimatedVoice()) { if case .paused = $0.phase { true } else { false } }
        #expect(abs(whole - (0.3 + 13.0 / 3)) < 0.02, "\(whole)")
    }

    @Test func aVoiceThatReportsNoMarkReleasesTheWaitAtTheEndOfTheLine() throws {
        let e = try MarkFixture.explainer()
        let end = 0.3 + 13.0 / 3
        for voice: any ExplainerVoice in [MarklessVoice(), RequiredOnlyVoice()] {
            let (player, seconds) = play(e, step: 0, voice: voice) { $0.time > 0.5 }
            #expect(abs(seconds - end) < 0.02, "\(type(of: voice)): \(seconds)")
            #expect(!player.voiceBusy || player.time > 0.5)
        }
    }

    @Test func aSilentVoiceNeverHolds() throws {
        let e = try MarkFixture.explainer()
        let (player, seconds) = play(e, step: 0, voice: SilentVoice()) { $0.time >= 0.7 }
        #expect(abs(seconds - 0.7) < 0.02 && !player.voiceBusy, "\(seconds)")
        let (_, whole) = play(e, step: 0, voice: SilentVoice()) { if case .paused = $0.phase { true } else { false } }
        #expect(abs(whole - e.resolved.steps[0].duration) < 0.02, "\(whole)")
    }

    @Test func aTranslationWithoutTheMarkWaitsForTheWholeLine() throws {
        let en = try MarkFixture.explainer()
        let es = try MarkFixture.explainer(MarkFixture.withoutMark, locale: "es")
        let step = es.resolved.steps[0]
        #expect(step.line.locale == "es" && step.line.marks.isEmpty)
        let earthIn = try #require(step.actions.first { $0.name == "earthIn" })
        #expect(earthIn.waitsForVoice && earthIn.waitsForMark == "earth", "it waits for the voice, as the line has no mark")
        #expect(step.markWaits.isEmpty && step.waits == [0.5])
        #expect(es.script(for: 0).events.contains { $0.action == .waitForVoice } && !es.script(for: 0).events.contains { $0.action == .waitForMark("earth") })
        // The reader warns, and the clock is held until the line's end.
        has(read(MarkFixture.json.setting("/wording/es", try JSONValue.parse(MarkFixture.withoutMark["/wording/es"]!!))), .warning, .wording, "/wording/es/plain/meet", "{@earth}")
        let (_, seconds) = play(es, step: 0, voice: EstimatedVoice()) { $0.time > 0.5 }
        let words = Double(ReadingTime.words(in: step.line.spoken ?? ""))
        #expect(abs(seconds - (0.3 + words / 3)) < 0.02 && seconds > 4, "\(seconds)")
        #expect(en.resolved.steps[0].markWaits.count == 1)
    }

    /// The step `meet` with a second action, at `moonAt` s, that waits for `mark`.
    private static func moonEdits(at moonAt: String, waiting mark: String = "@moon", line: String = "Here is the Sun. {@earth}Here is our Earth. And {@moon}here is the Moon.") -> [String: String?] {
        [
            "/steps/meet/actions/moonIn": #"{"do": "appear", "target": "moon", "at": \#(moonAt), "dur": 0.5, "wait": "\#(mark)"}"#,
            "/wording/en-US/plain/meet": "\"\(line)\"",
        ]
    }

    @Test func twoActionsAtOneMomentThatWaitForDifferentMarksAreWarnedOf() throws {
        let r = try MarkFixture.explainer(Self.moonEdits(at: "0.5")).resolved
        let found = r.findings.filter { $0.code == .eval }
        #expect(found.count == 1, "\(r.findings)")
        let f = try #require(found.first)
        #expect(f.severity == .warning && f.path == "/steps/meet/actions/moonIn/wait" && f.time == 0.5)
        for text in ["step meet", "earthIn", "moonIn", "@earth", "@moon", "0.5 s", "both start when the voice reaches @moon", "start moonIn at end(earthIn)"] {
            #expect(f.message.contains(text), "\(text) not in: \(f.message)")
        }
        // The timeline holds them one after the other, as it did.
        #expect(r.steps[0].markWaits == [MarkWait(time: 0.5, mark: "earth"), MarkWait(time: 0.5, mark: "moon")])
    }

    @Test func theWarningNamesTheActionOfTheLaterMarkWhateverTheOrderWritten() throws {
        // The Moon's action is written second but waits for the earlier mark, so the Earth's is the one to move.
        let edits = Self.moonEdits(at: "0.5", waiting: "@earth").merging(["/steps/meet/actions/earthIn/wait": #""@moon""#]) { $1 }
        let found = try MarkFixture.explainer(edits).resolved.findings
        #expect(found.count == 1 && found[0].path == "/steps/meet/actions/earthIn/wait", "\(found)")
        #expect(found[0].message.contains("start earthIn at end(moonIn)"), "\(found)")
    }

    @Test func actionsThatWaitAtDifferentMomentsOrForOneMarkAreNotWarnedOf() throws {
        // The second starts at the end of the first, as the remedy says.
        let apart = try MarkFixture.explainer(Self.moonEdits(at: #""end(earthIn)""#)).resolved
        #expect(apart.findings.isEmpty && apart.steps[0].markWaits.count == 2, "\(apart.findings)")
        // Two waits for one mark are released together.
        let same = try MarkFixture.explainer(Self.moonEdits(at: "0.5", waiting: "@earth")).resolved
        #expect(same.findings.isEmpty, "\(same.findings)")
        #expect(try MarkFixture.explainer().resolved.findings.isEmpty)
    }

    @Test func aWaitHoldsAChangingValueAtItsMomentJustBeforeTheWait() throws {
        let e = try MarkFixture.explainer()
        let go = e.resolved.steps[1]
        #expect(go.markWaits == [MarkWait(time: 0.5, mark: "rest")])
        // The change that ends at the wait is whole while the clock holds there; played through, it is short.
        #expect(close(e.values(step: 1, at: 0.5 - Motion.beforeWait)["p"] ?? -1, 0.5))
        #expect((e.values(step: 1, at: 0.5 - Motion.beforeWait * 1.5)["p"] ?? 1) < 0.5)
        // The one that begins there has not begun, and the held moment is the same as the wait's.
        #expect(Motion.wait(heldAt: 0.5 - Motion.beforeWait, in: go.holds) == 0.5)
        // In the player the value stays at 0.5 while the voice has not reached the mark, and then goes on to 1.
        let (player, seconds) = play(e, step: 1, voice: EstimatedVoice()) { $0.time >= 0.5 && $0.voiceBusy }
        for _ in 0..<50 { player.advance(by: 0.01) }
        #expect(player.time == 0.5, "held at the second change's start")
        #expect(close(e.values(step: 1, at: player.time - Motion.beforeWait)["p"] ?? -1, 0.5))
        let mark = 0.3 + 5.0 / 3
        let (_, released) = play(e, step: 1, voice: EstimatedVoice()) { $0.time > 0.5 }
        #expect(abs(released - mark) < 0.02 && seconds < mark, "\(released)")
        #expect(close(e.values(step: 1, at: e.resolved.steps[1].duration)["p"] ?? -1, 1))
    }

    @Test func aWaitForAMarkInALineBeginningAfterItIsRefusedAndOneInASayAtOrBeforeIsKept() throws {
        let edits: [String: String?] = [
            "/steps/meet/actions/more": #"{"do": "say", "line": "more", "at": 1}"#,
            "/wording/en-US/plain/more": #""Then {@later}look.""#,
            "/steps/meet/actions/earthIn/wait": #""@later""#,
        ]
        // `earthIn` is at 0.5 and the say that has the mark begins at 1.
        #expect(throws: DocumentRefusal.self) { try MarkFixture.explainer(edits.merging(["/wording/en-US/plain/meet": #""Here is the Sun.""#]) { $1 }) }
        let ok = try MarkFixture.explainer(edits.merging(["/wording/en-US/plain/meet": #""Here is the Sun.""#, "/steps/meet/actions/earthIn/at": "1.5"]) { $1 })
        let step = ok.resolved.steps[0]
        #expect(step.markWaits == [MarkWait(time: 1.5, mark: "later")])
        // The say is begun at 1, so the wait at 1.5 holds until the voice reaches the mark in it.
        let (_, seconds) = play(ok, step: 0, voice: EstimatedVoice()) { $0.time > 1.5 }
        #expect(seconds > 1.5, "\(seconds)")
    }

    @Test func aFrameRefusesAMarkWaitInsideItsSpanAndAllowsOneAtItsStart() throws {
        let line = (#""line": "Look.""#, #""line": "Look. {@m}Now.""#)
        let inside = FrameDocument.refusal([line, (#""glow": {"#, #""more": { "do": "say", "line": "line", "at": 1.3, "wait": "@m" }, "glow": {"#)])
        #expect(inside.contains("error motion") && inside.contains("/steps/look/actions/more/wait") && inside.contains("part way"), "\(inside)")
        #expect(FrameDocument.refusal([line, (#""shot": "onEarth", "at": 1 }"#, #""shot": "onEarth", "at": 1, "wait": "@m" }"#)]) == "")
    }

    @Test func aSynthesizersWordsReachEachMarkOnceInOrderInUTF16Offsets() throws {
        let line = try MarkFixture.document().resolve(problem: MarkFixture.problem).steps[0].line.line
        var reach = MarkReach(Line(key: "k", display: "", spoken: line.spoken, marks: line.marks + [LineMark(name: "moon", offset: 40)]))
        #expect(reach.reached(wordAt: 12).isEmpty, "the word before the mark")
        #expect(reach.reached(wordAt: 17) == ["earth"])
        #expect(reach.reached(wordAt: 17).isEmpty && reach.reached(wordAt: 36).isEmpty)
        #expect(reach.reached(wordAt: 40) == ["moon"])
        // A character outside the basic plane is two UTF-16 units before the mark but one scalar.
        var wide = MarkReach(Line(key: "k", display: "", spoken: "\u{1F600} Hi there", marks: [LineMark(name: "m", offset: 5)]))
        #expect(wide.reached(wordAt: 5).isEmpty && wide.reached(wordAt: 6) == ["m"])
    }
}
