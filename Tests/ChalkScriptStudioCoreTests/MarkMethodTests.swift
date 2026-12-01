import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// The `step.mark` method (section 6.9 of the helper protocol): marks made in a step of a document's do
/// it with me, and the account of what the step did with each.
@MainActor
struct MarkMethodTests {
    func mark(_ model: StudioModel, _ body: String) throws -> StudioReply {
        model.respond(to: Studio.Method.mark, params: try params(body), client: Implementation(name: "test", version: "1"))
    }

    @Test func aRightMarkIsTakenAndTheAccountSaysWhatTheStepDid() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(try mark(model, #"{"doc":"subtraction","step":"trade","problem":{"a":54,"b":26},"marks":[{"stroke":"ten[0]"}]}"#).result)
        let text = try #require(r["text"]?.string)
        #expect(r["done"]?.bool == true)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines[0] == "step trade of subtraction, on a = 54, b = 26, the viewer doing every step with an act")
        #expect(lines[1].hasPrefix("asks for a stroke saying \"") && lines[1].contains("needs 1 of 5 targets"))
        #expect(lines.contains { $0.hasPrefix("targets, x y width height in the drawing's units: ten[0] ") })
        #expect(lines.contains { $0.hasPrefix("misses: tap says \"") && $0.contains("one + boxed (") })
        #expect(lines.contains { $0.hasPrefix("mark 1: stroke through ") })
        #expect(lines.contains("  took ten[0]; 1 of 1 taken") && lines.last == "  the step is done", "\(text)")
        #expect(lines.contains { $0.hasPrefix("  plays ") && $0.contains(", saying \"") })
        #expect(lines.contains { $0.hasPrefix("  the picture then differs in ") })
        #expect(model.activity == "test: mark subtraction trade")
    }

    @Test func aMissSaysItsKindTheLineAndWhatTheMarkLacked() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(try mark(model, #"""
            {"doc":"subtraction","step":"takeTens","problem":{"a":54,"b":26},"fading":2,
             "marks":[{"tap":"ten[0]"},{"stroke":[[0,0],[0,10]]},{"stroke":"ten[0]"}]}
            """#).result)
        let text = try #require(r["text"]?.string)
        #expect(text.contains("mark 1: tap at "))
        #expect(text.contains("  missed as 'tap'; the note says \""))
        #expect(text.contains("this step asks for a stroke"))
        #expect(text.contains("  missed as 'nothing'; the note says \""))
        #expect(text.contains("nearest target ten[") && text.contains("units from the stroke"))
        #expect(text.contains("  took ten[0]; 1 of 2 taken") && text.hasSuffix("  tally 1 of 2\n  the step is not done"), "\(text)")
        #expect(r["done"]?.bool == false)
    }

    @Test func aHintAndAnIgnoredMarkAreNamedAsSuchWithWhy() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let tens = try #require(try mark(model, #"""
            {"doc":"subtraction","step":"takeTens","problem":{"a":54,"b":26},"fading":2,
             "marks":[{"stroke":["ten[0]","ten[1]","ten[2]"]}]}
            """#).result?["text"]?.string)
        #expect(tens.contains("  a hint 'tooMany', not counted as a miss (the stroke takes more targets than the step still needs, and takes none); the note shows \""), "\(tens)")
        #expect(tens.contains("which is not said; 0 of 2 taken"), "\(tens)")
        let count = try #require(try mark(model, #"""
            {"doc":"subtraction","step":"count","problem":{"a":54,"b":26},"fading":1,
             "marks":[{"tap":[-100,-100]},{"stroke":"cten[0]"}]}
            """#).result?["text"]?.string)
        #expect(count.contains("  ignored as 'nothing', not counted as a miss (a tap that takes nothing where a tap is asked for); the act gives no 'nothing' line, so nothing is shown and the instruction is not repeated; 0 of "), "\(count)")
        #expect(count.contains("  ignored as 'stroke', not counted as a miss (a stroke where a tap is asked for)"), "\(count)")
    }

    @Test func fadingAtAVisitChoosesWhatTheViewerDoesBeforeTheStep() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let text = try #require(try mark(model, #"{"doc":"subtraction","step":"takeTens","problem":{"a":54,"b":26},"fading":3,"marks":[{"stroke":"ten[0]"}]}"#).result?["text"]?.string)
        #expect(text.hasPrefix("step takeTens of subtraction, on a = 54, b = 26, with fading at visit 3 (the viewer first does it at visit 2); steps done right before it: takeOnes"), "\(text)")
    }

    @Test func withoutAProblemItIsTheOneDoItWithMeIsPlayedOnForTheWindowsProblem() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.setProblem(["a": .number(54), "b": .number(26)], for: "subtraction")
        let doWithMe = try #require(model.document(named: "subtraction")?.document).problemsOfKind(["a": .number(54), "b": .number(26)]).doWithMe
        let text = try #require(try mark(model, #"{"doc":"subtraction","step":"count","marks":[{"tap":"cten[0]"}]}"#).result?["text"]?.string)
        #expect(text.hasPrefix("step count of subtraction, on " + MarkAccount.problem(doWithMe)), "\(text)")
        // Asking again changes neither the window's step nor its problem.
        #expect(model.problem(for: "subtraction") == ["a": .number(54), "b": .number(26)])
    }

    @Test func aRefusalSaysWhatToChange() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let noAct = try mark(model, #"{"doc":"subtraction","step":"show","problem":{"a":54,"b":26},"marks":[{"tap":[1,2]}]}"#)
        #expect(noAct.errorCode == Studio.ErrorCode.failed && noAct.errorMessage?.contains("has no act") == true)
        let lacking = try mark(model, #"{"doc":"subtraction","step":"enough","problem":{"a":54,"b":26},"marks":[{"tap":[1,2]}]}"#)
        #expect(lacking.errorCode == Studio.ErrorCode.noStep && lacking.errorMessage?.contains("show, short, trade") == true)
        let visit = try mark(model, #"{"doc":"subtraction","step":"trade","problem":{"a":54,"b":26},"fading":1,"marks":[{"tap":[1,2]}]}"#)
        #expect(visit.errorCode == Studio.ErrorCode.failed && visit.errorMessage?.contains("visit 4") == true)
        let unknown = try mark(model, #"{"doc":"subtraction","step":"trade","problem":{"a":54,"b":26},"marks":[{"tap":"nothing[3]"}]}"#)
        #expect(unknown.errorCode == Studio.ErrorCode.failed && unknown.errorMessage?.contains("nothing[3] is not a target of trade") == true)
        let outside = try mark(model, #"{"doc":"subtraction","step":"trade","problem":{"a":5,"b":2},"marks":[{"tap":[1,2]}]}"#)
        #expect(outside.errorCode == Studio.ErrorCode.failed && outside.errorMessage?.contains("outside subtraction's parameters") == true)
        #expect(try mark(model, #"{"doc":"subtraction","step":"trade","marks":[{"tap":3}]}"#).errorCode == Studio.RPCError.invalidParams)
        #expect(try mark(model, #"{"doc":"subtraction","step":"trade","marks":[]}"#).errorCode == Studio.RPCError.invalidParams)
        #expect(try mark(model, #"{"doc":"subtraction","step":"trade","fading":0,"marks":[{"tap":[1,2]}]}"#).errorCode == Studio.RPCError.invalidParams)
        #expect(try mark(model, #"{"doc":"nothing","step":"trade","marks":[{"tap":[1,2]}]}"#).errorCode == Studio.ErrorCode.noDocument)
    }

    @Test func aDocumentWithNoDragOrActAnswersThatTheStepHasNoAct() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try mark(model, #"{"doc":"equal-groups","step":"groups","marks":[{"tap":[1,2]}]}"#)
        #expect(r.errorMessage?.contains("has no act") == true, "\(r.errorMessage ?? "")")
    }
}
