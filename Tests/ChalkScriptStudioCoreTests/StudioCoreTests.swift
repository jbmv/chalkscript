import ChalkScript
import ChalkScriptMCP
import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ChalkScriptStudioCore

/// The repository's root, for the example documents, the guide and the extension's manifest.
let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let examples = ["subtraction.explainer", "equal-groups.explainer"].map {
    repository.appendingPathComponent("docs/format/examples").appendingPathComponent($0)
}

/// A project folder in the temporary folder holding copies of the examples, removed afterwards.
final class TemporaryProject {
    let folder: URL

    init(examples files: [URL] = examples) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString.prefix(8))")
        try ProjectFolder.addExamples(files, to: folder)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func url(_ name: String) -> URL { folder.appendingPathComponent(name + ".explainer") }
}

@MainActor
func openModel(_ project: TemporaryProject, watch: Bool = false) throws -> StudioModel {
    let guide = try AuthoringGuide(contentsOf: repository.appendingPathComponent("docs/format/authoring-guide.md"))
    let model = StudioModel(guide: guide, drivesPlayer: false)
    model.open(folder: project.folder, watch: watch)
    return model
}

extension StudioReply {
    var result: ChalkScriptMCP.JSONValue? {
        if case let .result(r) = self { return r }
        return nil
    }

    var errorCode: Int? {
        if case let .error(code, _, _) = self { return code }
        return nil
    }

    var errorMessage: String? {
        if case let .error(_, message, _) = self { return message }
        return nil
    }
}

func params(_ text: String) throws -> ChalkScriptMCP.JSONObject {
    try ChalkScriptMCP.JSONValue.parse(text).object!
}

/// The studio's end of the helper protocol, answered from a project of the two examples.
@MainActor
struct StudioMethodTests {
    @Test func listGivesEveryDocumentWithItsHashAndCounts() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let list = try #require(model.respond(to: Studio.Method.list, params: [:], client: nil).result)
        #expect(list["project"]?.string == project.folder.lastPathComponent)
        let docs = try #require(list["documents"]?.array).compactMap(DocumentSummary.init(json:))
        #expect(docs.map(\.doc) == ["equal-groups", "subtraction"])
        let groups = try #require(docs.first)
        #expect(groups.title == "Multiplying as equal groups")
        #expect(groups.hash.count == 12)
        #expect(groups.errors == 0)
        #expect(groups.warnings != nil)
    }

    @Test func readGivesThePartAtAPointerInTheDocumentsOrder() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(model.respond(to: Studio.Method.read, params: try params(#"{"doc":"equal-groups","pointer":"/steps/groups"}"#), client: nil).result)
        #expect(r["hash"]?.string == model.document(named: "equal-groups")?.hash)
        #expect(r["value"]?.object?.keys == ["shot", "say", "hold", "actions"])
        #expect(r["value"]?["hold"] == .number("0.4"))
    }

    @Test func readOfAMissingValueNamesWhatIsThere() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let reply = model.respond(to: Studio.Method.read, params: try params(#"{"doc":"equal-groups","pointer":"/steps/nope/hold"}"#), client: nil)
        #expect(reply.errorCode == Studio.ErrorCode.noValue)
        #expect(reply.errorMessage?.contains("the deepest part that exists is /steps, which holds groups, same, skip") == true)
        #expect(reply.errorMessage?.contains("…") == false)
        // Every key is listed, however many there are.
        let top = model.respond(to: Studio.Method.read, params: try params(#"{"doc":"equal-groups","pointer":"/nope"}"#), client: nil)
        let keys = try #require(model.document(named: "equal-groups")?.document?.json.object?.keys)
        #expect(keys.count > 12)
        #expect(top.errorMessage?.contains("the document, which holds " + keys.joined(separator: ", ")) == true)
        let missing = model.respond(to: Studio.Method.read, params: try params(#"{"doc":"nothing","pointer":""}"#), client: nil)
        #expect(missing.errorCode == Studio.ErrorCode.noDocument)
    }

    @Test func noProjectIsErrorTwo() throws {
        let model = StudioModel(guide: AuthoringGuide(text: ""), drivesPlayer: false)
        #expect(model.respond(to: Studio.Method.list, params: [:], client: nil).errorCode == Studio.ErrorCode.noProject)
        #expect(model.respond(to: Studio.Method.read, params: try params(#"{"doc":"x","pointer":""}"#), client: nil).errorCode
                == Studio.ErrorCode.noProject)
    }

    /// The edit the maintainer's test makes: a duration and a line of equal groups.
    @Test func anAcceptedPatchIsSavedAndPlayedAtOnce() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let before = try #require(model.document(named: "equal-groups"))
        model.select("equal-groups")
        model.player?.show(step: 0)
        let ops = #"[{"op":"replace","path":"/steps/groups/hold","value":1.5},"#
            + #"{"op":"replace","path":"/wording/en-US/everyday/make","value":"Make {groups:a}. Put {b} in each one."}]"#
        let reply = model.respond(to: Studio.Method.patch, params: try params(#"{"doc":"equal-groups","base":"\#(before.hash)","ops":\#(ops)}"#), client: nil)
        let r = try #require(reply.result)
        #expect(r["applied"]?.bool == true)
        let hash = try #require(r["hash"]?.string)
        #expect(hash != before.hash)
        #expect(r["errors"]?.int == 0)
        #expect(r["findings"] == nil && r["plays"] == nil)

        // Saved: the file reads back to the new hash, keeps its key order and stays laid out.
        let saved = ExplainerDocument.read(contentsOf: project.url("equal-groups"))
        #expect(saved.document?.shortHash == hash)
        #expect(saved.document?.json.object?.keys == before.document?.json.object?.keys)
        let text = try String(contentsOf: project.url("equal-groups"), encoding: .utf8)
        #expect(text.contains(#""make": "Make {groups:a}. Put {b} in each one.""#))
        #expect(text.split(separator: "\n").count > 40)

        // Shown: the player is new, plays the step it was on, and says the new line.
        let player = try #require(model.player)
        #expect(player.phase == .playing(0))
        let e = try #require((player.explainer as? ShapedExplainer)?.shown)
        #expect(e.resolved.steps[0].hold == 1.5)
        #expect(e.resolved.steps[0].line.line.display == "Make 2 groups. Put 2 in each one.")
    }

    /// The window plays with the stand-in voice, so a step whose action waits for the voice lasts
    /// longer than its motion.
    @Test func theWindowPlaysWithTheStandInVoiceSoAStepLastsAsSpoken() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.select("equal-groups")
        let player = try #require(model.player)
        let e = try #require((player.explainer as? ShapedExplainer)?.shown)
        var longer: [String] = []
        for (k, step) in e.resolved.steps.enumerated() where !step.waits.isEmpty {
            player.show(step: k)
            var clock = 0.0
            while case .playing = player.phase, clock < 600 {
                player.advance(by: 1.0 / 60)
                clock += 1.0 / 60
            }
            #expect(player.phase == .paused(k), "step \(step.name) ended")
            if clock > e.script(for: k).duration + 0.5 { longer.append(step.name) }
        }
        #expect(!longer.isEmpty, "a step with a wait for the voice lasts longer than its motion alone")
    }

    @Test func aStalePatchIsRefusedWithTheCurrentHash() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let hash = try #require(model.document(named: "equal-groups")?.hash)
        let reply = model.respond(to: Studio.Method.patch, params: try params(
            #"{"doc":"equal-groups","base":"000000000000","ops":[{"op":"replace","path":"/steps/groups/hold","value":1}]}"#), client: nil)
        let r = try #require(reply.result)
        #expect(r["applied"]?.bool == false)
        #expect(r["hash"]?.string == hash)
        let finding = try #require(r["findings"]?.array?.first.flatMap(ChalkScriptMCP.Finding.init(json:)))
        #expect(finding.code == "patch")
        #expect(try Data(contentsOf: project.url("equal-groups")) == Data(contentsOf: examples[1]))
    }

    @Test func aPatchWhoseResultHasAnErrorIsRefusedAndNothingIsSaved() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let hash = try #require(model.document(named: "equal-groups")?.hash)
        let reply = model.respond(to: Studio.Method.patch, params: try params(
            #"{"doc":"equal-groups","base":"\#(hash)","ops":[{"op":"replace","path":"/steps/groups/say","value":"nothing"}]}"#), client: nil)
        let r = try #require(reply.result)
        #expect(r["applied"]?.bool == false)
        #expect((r["errors"]?.int ?? 0) > 0)
        #expect(model.document(named: "equal-groups")?.hash == hash)
    }

    @Test func anAcceptedPatchIsOneStepOfUndo() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        let hash = try #require(model.document(named: "equal-groups")?.hash)
        _ = model.respond(to: Studio.Method.patch, params: try params(
            #"{"doc":"equal-groups","base":"\#(hash)","ops":[{"op":"replace","path":"/steps/same/hold","value":2}]}"#), client: nil)
        let edited = try #require(model.document(named: "equal-groups")?.hash)
        #expect(edited != hash)
        #expect(undo.canUndo)
        #expect(undo.undoActionName == "Edit by Agent")
        undo.undo()
        #expect(model.document(named: "equal-groups")?.hash == hash)
        #expect(ExplainerDocument.read(contentsOf: project.url("equal-groups")).document?.shortHash == hash)
        undo.redo()
        #expect(model.document(named: "equal-groups")?.hash == edited)
    }

    @Test func checkGivesFindingsUnderAPointerAndAllTheCounts() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(model.respond(to: Studio.Method.check, params: try params(#"{"doc":"subtraction"}"#), client: nil).result)
        #expect(r["errors"]?.int == 0)
        let all = try #require(r["findings"]?.array)
        #expect(all.count == r["warnings"]?.int)
        let narrow = try #require(model.respond(to: Studio.Method.check, params: try params(#"{"doc":"subtraction","pointer":"/steps/show"}"#), client: nil).result)
        #expect(narrow["warnings"] == r["warnings"])
        for f in narrow["findings"]?.array ?? [] { #expect(f["path"]?.string?.hasPrefix("/steps/show") == true) }
    }

    @Test func checkFindsWhatRefusesASample() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let hash = try #require(model.document(named: "equal-groups")?.hash)
        // A slice past the last dot fails for every sample, though the document reads.
        let r = try #require(model.respond(to: Studio.Method.patch, params: try params(
            #"{"doc":"equal-groups","base":"\#(hash)","ops":[{"op":"replace","path":"/elements/hint/around","value":"slice(dot, 0, a * b + 1)"}]}"#), client: nil).result)
        #expect(r["applied"]?.bool == true)
        #expect(r["errors"]?.int == 1)
        // The reply says the document does not play, with the first finding that stops it.
        #expect(r["plays"]?.bool == false)
        let stops = try #require(r["findings"]?.array?.first.flatMap(ChalkScriptMCP.Finding.init(json:)))
        #expect(r["findings"]?.array?.count == 1 && stops.severity == "error" && stops.code == "eval")
        #expect(stops.path == "/elements/hint/around")
        let c = try #require(model.respond(to: Studio.Method.check, params: try params(#"{"doc":"equal-groups"}"#), client: nil).result)
        let f = try #require(c["findings"]?.array?.first.flatMap(ChalkScriptMCP.Finding.init(json:)))
        #expect(f.code == "eval")
        #expect(f.path == "/elements/hint/around")
        #expect(f.values != nil)
        #expect(model.player == nil)
        #expect(!model.refusal.isEmpty)
    }

    @Test func showPlaysTheStepForTheProblem() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(model.respond(to: Studio.Method.show, params: try params(
            #"{"doc":"subtraction","step":"trade","problem":{"a":54,"b":26}}"#), client: nil).result)
        #expect(r["step"]?.string == "trade")
        #expect(r["index"]?.int == 3)
        #expect(r["count"]?.int == 6)
        #expect(r["image"] == nil)
        #expect(model.selectedName == "subtraction")
        #expect(model.player?.phase == .playing(2))
        #expect(model.problem(for: "subtraction") == ["a": .number(54), "b": .number(26)])

        let first = try #require(model.respond(to: Studio.Method.show, params: try params(#"{"doc":"equal-groups"}"#), client: nil).result)
        #expect(first["step"]?.string == "groups")
        #expect(first["index"]?.int == 1)
    }

    @Test func showOfAStepTheProblemLacksNamesTheStepsItHas() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let reply = model.respond(to: Studio.Method.show, params: try params(
            #"{"doc":"subtraction","step":"trade","problem":{"a":58,"b":26}}"#), client: nil)
        #expect(reply.errorCode == Studio.ErrorCode.noStep)
        #expect(reply.errorMessage?.contains("does not have the step trade") == true)
        #expect(reply.errorMessage?.contains("show, enough, takeOnes, takeTens, count") == true)
        let outside = model.respond(to: Studio.Method.show, params: try params(#"{"doc":"subtraction","problem":{"a":5,"b":2}}"#), client: nil)
        #expect(outside.errorCode == Studio.ErrorCode.failed)
    }

    @Test func showReturnsASmallPictureOnlyWhenAsked() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let r = try #require(model.respond(to: Studio.Method.show, params: try params(#"{"doc":"equal-groups","step":"skip","image":true}"#), client: nil).result)
        let data = try #require(r["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) })
        #expect(r["image"]?["mimeType"]?.string == "image/png")
        #expect(data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        // The width and height in the PNG header: 480 by 259 pixels.
        let width = data[16..<20].reduce(0) { $0 << 8 | Int($1) }
        let height = data[20..<24].reduce(0) { $0 << 8 | Int($1) }
        #expect(width == 480)
        #expect(height == 259)
    }

    @Test func guideGivesItsTopicsThenEachTopic() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let contents = try #require(model.respond(to: Studio.Method.guide, params: [:], client: nil).result?["text"]?.string)
        #expect(contents.contains("- editing: "))
        #expect(contents.contains("- all: the whole guide"))
        let editing = try #require(model.respond(to: Studio.Method.guide, params: try params(#"{"topic":"editing"}"#), client: nil).result?["text"]?.string)
        #expect(editing.hasPrefix("## editing"))
        #expect(!editing.contains("## document"))
        let unknown = model.respond(to: Studio.Method.guide, params: try params(#"{"topic":"nope"}"#), client: nil)
        #expect(unknown.errorCode == Studio.ErrorCode.failed)
        #expect(unknown.errorMessage?.contains("editing, new, document") == true)
    }

    @Test func anUnknownMethodIsMethodNotFound() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        #expect(model.respond(to: "document.export", params: [:], client: nil).errorCode == Studio.RPCError.methodNotFound)
    }
}

/// The open project, its documents and what is played.
@MainActor
struct StudioProjectTests {
    @Test func theFirstSampleIsPlayedUntilAnotherProblemIsChosen() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.select("subtraction")
        #expect(model.problem(for: "subtraction") == ["a": .number(10), "b": .number(1)])
        let outside = model.setProblem(["a": .number(54), "b": .number(60)], for: "subtraction")
        #expect(outside.first?.code == .range)
        #expect(model.problem(for: "subtraction") == ["a": .number(10), "b": .number(1)])
        #expect(model.setProblem(["a": .number(54), "b": .number(26)], for: "subtraction").isEmpty)
        let e = try #require(model.shaped?.shown)
        #expect(e.problem == ["a": .number(54), "b": .number(26)])
    }

    /// The options bar fills its fields from `shownProblem` each time `playerSerial` changes.
    @Test func theShownProblemIsThePlayedOneEachTimeThePlayerChanges() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        func played() -> [String: DocumentValue]? { model.shaped?.shown.problem }
        #expect(model.selectedName == "equal-groups")
        #expect(model.shownProblem == ["a": .number(2), "b": .number(2)])

        // The helper shows another document with a problem: the player changes, and the problem
        // read then is the new document's, where the one found by the name shown before is not.
        var serial = model.playerSerial
        _ = try #require(model.respond(to: Studio.Method.show, params: try params(
            #"{"doc":"subtraction","problem":{"a":54,"b":26}}"#), client: nil).result)
        #expect(model.playerSerial != serial)
        #expect(model.shownProblem == ["a": .number(54), "b": .number(26)])
        #expect(model.shownProblem == played())
        #expect(model.problem(for: "equal-groups") == ["a": .number(2), "b": .number(2)])

        // A sample or the fields set the problem of the document shown.
        serial = model.playerSerial
        #expect(model.setProblem(["a": .number(83), "b": .number(12)], for: "subtraction").isEmpty)
        #expect(model.playerSerial != serial)
        #expect(model.shownProblem == ["a": .number(83), "b": .number(12)])
        #expect(model.shownProblem == played())

        // Another document chosen in the list, and a new document.
        serial = model.playerSerial
        model.select("equal-groups")
        #expect(model.playerSerial != serial)
        #expect(model.shownProblem == ["a": .number(2), "b": .number(2)])
        serial = model.playerSerial
        try model.createDocument(title: "Starter")
        #expect(model.playerSerial != serial)
        #expect(model.selectedName == "starter")
        #expect(model.shownProblem == played())

        model.close()
        #expect(model.shownProblem.isEmpty)
    }

    @Test func wordingAndPlaybackAreChosen() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.select("equal-groups")
        #expect(model.playedWording == "everyday")
        model.setWording("formal")
        #expect(model.playedWording == "formal")
        model.setControl(.skippable)
        #expect(model.player?.explainer.version == .parent)
        // A wording the shown document lacks takes the document's own choice.
        model.setWording("nonesuch")
        #expect(model.playedWording == "everyday")
    }

    @Test func aChangeMadeOnDiskIsReadAgain() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.select("equal-groups")
        let text = try String(contentsOf: project.url("equal-groups"), encoding: .utf8)
        try text.replacingOccurrences(of: #""hold": 0.4"#, with: #""hold": 0.9"#).write(to: project.url("equal-groups"), atomically: true, encoding: .utf8)
        try String(contentsOf: examples[1], encoding: .utf8).write(to: project.url("copy"), atomically: true, encoding: .utf8)
        model.reload()
        #expect(model.documents.map(\.name) == ["copy", "equal-groups", "subtraction"])
        let e = try #require(model.shaped?.shown)
        #expect(e.resolved.steps[0].hold == 0.9)
    }

    @Test func theWatcherReadsAChangeWithoutBeingAsked() async throws {
        let project = try TemporaryProject()
        let model = try openModel(project, watch: true)
        let hash = model.document(named: "equal-groups")?.hash
        let text = try String(contentsOf: project.url("equal-groups"), encoding: .utf8)
        try text.replacingOccurrences(of: #""hold": 0.4"#, with: #""hold": 0.8"#).write(to: project.url("equal-groups"), atomically: true, encoding: .utf8)
        for _ in 0..<150 where model.document(named: "equal-groups")?.hash == hash {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.document(named: "equal-groups")?.hash != hash)
    }

    /// FSEvents is slow when the machine is busy, so the watcher also compares what the folder
    /// holds. Each change another program makes shows in that comparison.
    @Test func theWatcherSeesAChangeInWhatTheFolderHolds() throws {
        let project = try TemporaryProject()
        let before = FolderWatcher.signature(of: project.folder)
        #expect(before.keys.sorted() == ["equal-groups", "subtraction"])
        #expect(FolderWatcher.signature(of: project.folder) == before)
        let text = try String(contentsOf: project.url("equal-groups"), encoding: .utf8)
        // A change of the same length is seen by the time of the write.
        try text.replacingOccurrences(of: #""hold": 0.4"#, with: #""hold": 0.8"#).write(to: project.url("equal-groups"), atomically: true, encoding: .utf8)
        let changed = FolderWatcher.signature(of: project.folder)
        #expect(changed != before)
        try "{}".write(to: project.url("added"), atomically: true, encoding: .utf8)
        #expect(FolderWatcher.signature(of: project.folder).keys.sorted() == ["added", "equal-groups", "subtraction"])
        try FileManager.default.removeItem(at: project.url("added"))
        #expect(FolderWatcher.signature(of: project.folder) == changed)
    }

    @Test func aFileThatIsNotJSONIsListedWithItsError() throws {
        let project = try TemporaryProject(examples: [])
        try "{ not json".write(to: project.url("broken"), atomically: true, encoding: .utf8)
        let model = try openModel(project)
        let d = try #require(model.document(named: "broken"))
        #expect(d.document == nil)
        #expect(d.errors == 1)
        #expect(d.hash.count == 12)
        #expect(model.player == nil)
        let read = model.respond(to: Studio.Method.read, params: try params(#"{"doc":"broken","pointer":""}"#), client: nil)
        #expect(read.errorCode == Studio.ErrorCode.failed)
    }

    @Test func documentsInFoldersAreNamedByTheirPath() throws {
        let project = try TemporaryProject(examples: [])
        let sub = project.folder.appendingPathComponent("Unit 1")
        try ProjectFolder.addExamples([examples[1]], to: sub)
        try ProjectFolder.addExamples([examples[0]], to: project.folder.appendingPathComponent(".hidden"))
        #expect(ProjectFolder.scan(project.folder).map(\.name) == ["Unit 1/equal-groups"])
    }

    @Test func examplesAreAddedOnlyWhereMissing() throws {
        let project = try TemporaryProject(examples: [examples[0]])
        try "{}".write(to: project.url("subtraction"), atomically: true, encoding: .utf8)
        let copied = try ProjectFolder.addExamples(examples, to: project.folder)
        #expect(copied.map(\.lastPathComponent) == ["equal-groups.explainer"])
        #expect(try String(contentsOf: project.url("subtraction"), encoding: .utf8) == "{}")
    }

    @Test func findingsHaveTheirLineInTheFile() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let d = try #require(model.document(named: "equal-groups"))
        let text = try String(contentsOf: project.url("equal-groups"), encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
        let line = try #require(d.line(of: "/steps/groups/hold"))
        #expect(text[line - 1].contains(#""hold": 0.4"#))
        #expect(d.line(of: "/steps/groups/nothing/here") == d.line(of: "/steps/groups"))
    }
}

/// The text a studio writes.
struct DocumentTextTests {
    @Test(arguments: examples)
    func writingKeepsTheDocumentAndItsKeyOrder(_ url: URL) throws {
        let doc = try #require(ExplainerDocument.read(contentsOf: url).document)
        let text = DocumentText.format(doc.json)
        let again = try #require(ExplainerDocument.read(Data(text.utf8)).document)
        #expect(again.hash == doc.hash)
        #expect(again.json.object?.keys == doc.json.object?.keys)
        #expect(DocumentText.format(again.json) == text)
        for line in text.split(separator: "\n") where line.count > DocumentText.width {
            // Only a value that cannot be broken, such as a long string, runs past the width.
            #expect(!line.hasSuffix("{") && !line.hasSuffix("["))
        }
    }

    @Test func smallValuesStayOnOneLineAndSymbolsAreNotEscaped() throws {
        let value = try DocJSON.parse(#"{"a":{"type":"int","min":2,"max":5},"t":"{a} × {b}\n","n":0.1}"#)
        #expect(DocumentText.format(value) == #"{ "a": { "type": "int", "min": 2, "max": 5 }, "t": "{a} × {b}\n", "n": 0.1 }"# + "\n")
    }
}

/// The desktop extension's manifest declares the helper's tools.
struct ExtensionManifestTests {
    @Test func theManifestNamesTheHelpersToolsAndBinary() throws {
        let url = repository.appendingPathComponent("Studio/Extension/manifest.json")
        let manifest = try ChalkScriptMCP.JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        #expect(manifest["tools"]?.array?.compactMap { $0["name"]?.string } == HelperTools.names)
        func describe(_ tool: String, _ tools: [ChalkScriptMCP.JSONValue]?) -> String? {
            tools?.first { $0["name"]?.string == tool }?["description"]?.string
        }
        for tool in ["show", "mark"] { #expect(describe(tool, manifest["tools"]?.array) == describe(tool, HelperTools.definitions)) }
        #expect(manifest["server"]?["type"]?.string == "binary")
        #expect(manifest["server"]?["mcp_config"]?["command"]?.string == "${__dirname}/server/chalkscript-mcp")
        #expect(manifest["version"]?.string == HelperInfo.version)
        #expect(manifest["compatibility"]?["platforms"] == .array([.string("darwin")]))
    }
}

/// The studio answering the helper's own client over a socket.
@MainActor
struct StudioSocketTests {
    @Test func theHelpersClientIsAnsweredThroughTheSocket() async throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let path = FileManager.default.temporaryDirectory.path + "/cs-\(UUID().uuidString.prefix(8)).sock"
        try model.startListening(path: path)
        defer { model.stopListening() }
        let outcome = await Task.detached {
            StudioClient(socketPath: path).call(Studio.Method.read, params: ["doc": .string("equal-groups"), "pointer": .string("/id")],
                                                client: Implementation(name: "test", version: "1"))
        }.value
        guard case let .result(r) = outcome else {
            Issue.record("the call gave \(outcome)")
            return
        }
        #expect(r["value"] == .string("multiply-equal-groups"))
        #expect(model.activity == "test: read equal-groups/id")
    }

    @Test func aSecondStudioCannotTakeTheSocket() throws {
        let project = try TemporaryProject()
        let a = try openModel(project)
        let b = try openModel(project)
        let path = FileManager.default.temporaryDirectory.path + "/cs-\(UUID().uuidString.prefix(8)).sock"
        try a.startListening(path: path)
        defer { a.stopListening() }
        #expect(throws: (any Error).self) { try b.startListening(path: path) }
    }
}

/// How long checking a document takes, since every edit is checked before it is answered.
@MainActor
struct CheckTimeTests {
    @Test func checkingTheLargerExampleTakesWellUnderASecond() throws {
        let data = try Data(contentsOf: examples[0])
        let start = ContinuousClock.now
        let d = StudioDocument(name: "subtraction", url: examples[0], data: data)
        let elapsed = ContinuousClock.now - start
        print("checked subtraction (\(d.findings.count) findings) in \(elapsed)")
        #expect(elapsed < .seconds(1))
    }
}

struct ConnectCommandTests {
    @Test func theClaudeCodeCommandQuotesTheHelpersPath() {
        let app = URL(fileURLWithPath: "/Applications/ChalkScript Studio.app")
        #expect(ConnectCommand.claudeCode(helper: ConnectCommand.helper(inApp: app))
                == "claude mcp add --transport stdio --scope user chalkscript -- '/Applications/ChalkScript Studio.app/Contents/Helpers/chalkscript-mcp'")
        #expect(ConnectCommand.quoted("it's") == #"'it'\''s'"#)
    }
}

/// Making a document (section 6.8 of the helper protocol).
@MainActor
struct CreateDocumentTests {
    func create(_ model: StudioModel, _ text: String) throws -> StudioReply {
        model.respond(to: Studio.Method.create, params: try params(text), client: nil)
    }

    /// The names of the files in the project folder's top level.
    func files(_ project: TemporaryProject) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: project.folder.path).sorted()
    }

    @Test func aTitleAloneWritesTheStarterAndShowsItSquare() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.defaultPreview = .ratio(Preset.square.nominal)
        let reply = try create(model, #"{"title":"Reading the clock"}"#)
        let r = try #require(reply.result)
        #expect(r["doc"]?.string == "reading-the-clock")
        #expect(r["errors"]?.int == 0 && r["warnings"]?.int == 0)
        #expect(r["hash"]?.string == model.document(named: "reading-the-clock")?.hash)
        #expect(r["value"]?["id"]?.string == "reading-the-clock")
        #expect(r["value"]?.object?.keys.prefix(4) == ["format", "version", "id", "title"])
        // The file is in the folder's top level, and the studio lists, selects and shows it without
        // the watcher (the model was opened without one).
        #expect(try files(project).contains("reading-the-clock.explainer"))
        #expect(model.documents.map(\.name).contains("reading-the-clock"))
        #expect(model.selectedName == "reading-the-clock")
        #expect(model.preview == .ratio(1.1))
        #expect(model.player != nil)
        #expect(model.shownLayout == "stage")
        #expect(model.stepNames == ["start"])
        #expect(model.madeFor == [.square])
    }

    @Test func theCheckReportsAWarningOfTwoWaitsForDifferentMarksAtOneMoment() throws {
        func document(moonAt: String) -> String {
            """
            {"format": "chalkscript-explainer", "version": "1.0", "id": "marks", "title": "Marks", "sourceLocale": "en-US",
             "params": {"a": {"type": "int", "min": 1, "max": 3}}, "samples": [{"a": 1}],
             "elements": {"earth": {"kind": "shape", "ellipse": [200, 160, 40, 40], "fill": "text", "start": {"opacity": 0}},
                          "moon": {"kind": "shape", "ellipse": [300, 160, 20, 20], "fill": "text", "start": {"opacity": 0}}},
             "sequence": ["meet"],
             "steps": {"meet": {"say": "meet", "actions": {
               "earthIn": {"do": "appear", "target": "earth", "wait": "@earth"},
               "moonIn": {"do": "appear", "target": "moon", "at": \(moonAt), "wait": "@moon"}}}},
             "wording": {"en-US": {"shared": {}, "plain": {"meet": "{@earth}Here is our Earth. And {@moon}here is the Moon."}}}}
            """
        }
        let together = DocumentCheck.findings(of: ExplainerDocument.read(Data(document(moonAt: "0").utf8)))
        #expect(together.errors.isEmpty)
        #expect(together.warnings.contains { $0.code == .eval && $0.path == "/steps/meet/actions/moonIn/wait" && $0.message.contains("@earth") && $0.message.contains("@moon") }, "\(together)")
        let apart = DocumentCheck.findings(of: ExplainerDocument.read(Data(document(moonAt: #""end(earthIn)""#).utf8)))
        #expect(apart.isEmpty, "\(apart)")
    }

    @Test func theStarterIsReadWithNoFindingsAndIsMadeForSquareAtItsOwnSize() throws {
        let json = DocumentStarter.starter(id: "reading-the-clock", title: "Reading the clock")
        let reading = ExplainerDocument.read(Data(DocumentText.format(json).utf8))
        #expect(reading.findings.isEmpty, "\(reading.findings)")
        let doc = try #require(reading.document)
        #expect(DocumentCheck.findings(of: reading).isEmpty)
        #expect(doc.json.value(at: "/id") == .string("reading-the-clock"))
        #expect(doc.json.value(at: "/title") == .string("Reading the clock"))
        #expect(doc.json.value(at: "/areas") == (try DocJSON.parse(#"[{"layout":"stage","ratio":[0.9,1.35]}]"#)))
        #expect(doc.json.value(at: "/layouts") == (try DocJSON.parse(#"{"stage":{"size":[880,800]}}"#)))
        #expect(Shapes.madeFor(doc) == [.square])
        // Square's nominal ratio is the stage's own.
        #expect(Preset.square.nominal == 880.0 / 800.0)
        // A title with characters JSON escapes is kept as it is.
        let odd = DocumentStarter.starter(id: "odd", title: "Say \"hi\" \\ there\n")
        #expect(odd.value(at: "/title") == .string("Say \"hi\" \\ there\n"))
        #expect(ExplainerDocument.read(Data(DocumentText.format(odd).utf8)).findings.isEmpty)
    }

    @Test func aNameIsMadeFromATitle() {
        let cases: [(String, String)] = [
            ("Reading the clock", "reading-the-clock"),
            ("  Reading -- the  CLOCK!  ", "reading-the-clock"),
            ("Café au lait", "caf-au-lait"),
            ("2 + 3 = 5", "explainer-2-3-5"),
            ("!!!", "explainer"),
            ("日本語", "explainer"),
            (String(repeating: "a", count: 80), String(repeating: "a", count: 64)),
            (String(repeating: "ab ", count: 30), String(String(repeating: "ab-", count: 30).prefix(64))),
            // A cut that ends on a hyphen drops it.
            (String(repeating: "a", count: 63) + " b", String(repeating: "a", count: 63)),
        ]
        for (title, name) in cases {
            #expect(DocumentStarter.name(forTitle: title) == name, "\(title)")
            #expect(DocumentStarter.isValid(name: DocumentStarter.name(forTitle: title)), "\(title)")
        }
        #expect(DocumentStarter.available("clock") { $0 == "clock" || $0 == "clock-2" } == "clock-3")
        // The suffix keeps the whole within 64 characters.
        let long = String(repeating: "a", count: 64)
        #expect(DocumentStarter.available(long) { $0 == long }.count == 64)
        #expect(DocumentStarter.available(long) { $0 == long } == String(repeating: "a", count: 62) + "-2")
        for name in ["a", "reading-the-clock", "a1-b2"] { #expect(DocumentStarter.isValid(name: name)) }
        for name in ["", "Clock", "1a", "-a", "a_b", "a b", "é", String(repeating: "a", count: 65)] {
            #expect(!DocumentStarter.isValid(name: name), "\(name)")
        }
    }

    @Test func aSecondCreateWithTheSameTitleEndsInTwo() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        #expect(try create(model, #"{"title":"Reading the clock"}"#).result?["doc"]?.string == "reading-the-clock")
        let second = try create(model, #"{"title":"Reading the clock"}"#).result
        #expect(second?["doc"]?.string == "reading-the-clock-2")
        #expect(second?["value"]?["id"]?.string == "reading-the-clock-2")
        #expect(second?["value"]?["title"]?.string == "Reading the clock")
        #expect(try create(model, #"{"title":"Reading the clock"}"#).result?["doc"]?.string == "reading-the-clock-3")
        // A file the studio has not read yet takes its name too.
        try "{}".write(to: project.url("fresh"), atomically: true, encoding: .utf8)
        #expect(try create(model, #"{"title":"Fresh"}"#).result?["doc"]?.string == "fresh-2")
    }

    @Test func aNameThatIsTakenOrMalformedIsErrorSixAndWritesNoFile() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let before = try files(project)
        let hashes = model.documents.map(\.hash)
        let taken = try create(model, #"{"title":"Again","name":"subtraction"}"#)
        #expect(taken.errorCode == Studio.ErrorCode.failed)
        #expect(taken.errorMessage?.contains("subtraction") == true)
        #expect(model.document(named: "subtraction")?.title == "Two-digit subtraction by trading a ten")
        // One the folder holds that the studio has not read.
        try "{}".write(to: project.url("unread"), atomically: true, encoding: .utf8)
        let unread = try files(project)
        #expect(try create(model, #"{"title":"Again","name":"unread"}"#).errorCode == Studio.ErrorCode.failed)
        #expect(try String(contentsOf: project.url("unread"), encoding: .utf8) == "{}")
        for name in ["Clock", "1clock", "a_b", "", "-x", String(repeating: "a", count: 65)] {
            let reply = try create(model, #"{"title":"Again","name":\#(ChalkScriptMCP.JSONValue.string(name).serialized)}"#)
            #expect(reply.errorCode == Studio.ErrorCode.failed, "\(name)")
        }
        #expect(try files(project) == unread)
        #expect(Set(unread).subtracting(before) == ["unread.explainer"])
        #expect(model.documents.filter { $0.name != "unread" }.map(\.hash) == hashes)
        // A valid name is used as given.
        #expect(try create(model, #"{"title":"Again","name":"my-own-name"}"#).result?["doc"]?.string == "my-own-name")
    }

    @Test func aMissingOrEmptyTitleIsInvalidParams() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let before = try files(project)
        for text in [#"{}"#, #"{"title":""}"#, #"{"title":"   "}"#, #"{"title":3}"#, #"{"title":"A","name":3}"#, #"{"title":"A","from":false}"#] {
            #expect(try create(model, text).errorCode == Studio.RPCError.invalidParams, "\(text)")
        }
        #expect(try files(project) == before)
    }

    @Test func noProjectIsErrorTwo() throws {
        let model = StudioModel(guide: AuthoringGuide(text: ""), drivesPlayer: false)
        #expect(model.respond(to: Studio.Method.create, params: try params(#"{"title":"A"}"#), client: nil).errorCode
                == Studio.ErrorCode.noProject)
    }

    @Test func fromMakesACopyWithItsOwnIdAndTitleThatPlaysAsTheOriginalDoes() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let original = try Data(contentsOf: project.url("subtraction"))
        model.select("subtraction")
        let steps = model.stepNames
        let originalJSON = try #require(model.document(named: "subtraction")?.document?.json)
        let r = try #require(try create(model, #"{"title":"Adding tens","from":"subtraction"}"#).result)
        #expect(r["doc"]?.string == "adding-tens")
        #expect(r["value"]?["id"]?.string == "adding-tens")
        #expect(r["value"]?["title"]?.string == "Adding tens")
        #expect(model.selectedName == "adding-tens")
        #expect(!steps.isEmpty)
        #expect(model.stepNames == steps)
        // Everything but the two keys is the original's, in its order.
        var copy = try #require(model.document(named: "adding-tens")?.document?.json.object)
        var source = try #require(originalJSON.object)
        #expect(copy.keys == source.keys)
        for key in ["id", "title"] { copy[key] = nil; source[key] = nil }
        #expect(copy == source)
        #expect(model.document(named: "adding-tens")?.errors == 0)
        // The original's file and the studio's reading of it are unchanged.
        #expect(try Data(contentsOf: project.url("subtraction")) == original)
        #expect(model.document(named: "subtraction")?.document?.json == originalJSON)
        #expect(model.document(named: "subtraction")?.title == "Two-digit subtraction by trading a ten")
        // A copy takes a name given too, and a document in a folder can be copied.
        #expect(try create(model, #"{"title":"Again","from":"subtraction","name":"again"}"#).result?["doc"]?.string == "again")
    }

    @Test func aFromThatNamesNoDocumentIsErrorThreeAndWritesNoFile() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let before = try files(project)
        let reply = try create(model, #"{"title":"Adding tens","from":"nonesuch"}"#)
        #expect(reply.errorCode == Studio.ErrorCode.noDocument)
        #expect(try files(project) == before)
        // A document that cannot be read cannot be copied; that is error 6.
        try "not json".write(to: project.url("broken"), atomically: true, encoding: .utf8)
        let broken = try create(model, #"{"title":"Adding tens","from":"broken"}"#)
        #expect(broken.errorCode == Studio.ErrorCode.failed)
        #expect(!(try files(project)).contains("adding-tens.explainer"))
    }

    @Test func theGuidesFirstPatchIsAcceptedByANewDocumentAndPlays() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let guide = try #require(model.respond(to: Studio.Method.guide, params: try params(#"{"topic":"new"}"#), client: nil).result?["text"]?.string)
        let fence = "```json\n"
        let start = try #require(guide.range(of: fence)).upperBound
        let end = try #require(guide.range(of: "\n```", range: start..<guide.endIndex)).lowerBound
        let ops = try #require(try DocJSON.parse(String(guide[start..<end])).array)
        let made = try model.createDocument(title: "Counting dots")
        let result = try model.patch(made.name, base: made.hash, ops: ops)
        #expect(result.applied, "\(result.findings)")
        let after = try #require(model.document(named: made.name))
        #expect(after.errors == 0)
        #expect(after.warnings == 0)
        #expect(model.stepNames == ["dots", "count", "total"])
        #expect(model.player != nil)
    }

    @Test func theWindowCanCallItWithATitleAlone() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        let made = try model.createDocument(title: "Counting up")
        #expect(made.name == "counting-up")
        #expect(model.selectedName == "counting-up")
        #expect(throws: (any Error).self) { try model.createDocument(title: "") }
    }

    @Test func theFirstDocumentOfAnEmptyProjectIsShownAtTheDefaultPreview() throws {
        let project = try TemporaryProject(examples: [])
        let model = try openModel(project)
        model.defaultPreview = .ratio(Preset.square.nominal)
        try model.createDocument(title: "Alpha")
        #expect(model.selectedName == "alpha")
        #expect(model.preview == .ratio(1.1))
        #expect(model.player != nil)
    }
}

/// What the authoring guide says of colour roles, `select` and `cases`, `draw` and `wait`,
/// checked against the reader and the player.
struct GuideStatementTests {
    /// A complete document of one integer parameter `k`, with `elements`, one step that makes the
    /// element `e` appear and then `extra` actions, and the wording `entries` (JSON members).
    private func document(
        requires: [String] = [], elements: String, extra: String = "", entries: String = "", params: String = #""k": {"type": "int", "min": 1, "max": 9}"#,
        samples: String = #"{"k": 3}"#, style: String = ""
    ) -> String {
        let req = requires.isEmpty ? "" : #""requires": [\#(requires.map { "\"\($0)\"" }.joined(separator: ", "))],"#
        return """
        {"format": "chalkscript-explainer", "version": "1.0", "id": "t", "title": "T", "sourceLocale": "en-US",
         \(req) \(style) "params": {\(params)}, "samples": [\(samples)],
         "elements": \(elements), "sequence": ["s"],
         "steps": {"s": {"say": "s", "actions": {"show": {"do": "appear", "target": "e"}\(extra)}}},
         "wording": {"en-US": {"shared": {"hi": {"text": "hi", "visual": true}, "eq": {"text": "{k} here", "visual": true}},
                               "everyday": {"s": "A line."\(entries)}}}}
        """
    }

    /// The errors of reading the document and playing every sample.
    private func errors(_ json: String) -> [DocumentFinding] {
        DocumentCheck.findings(of: ExplainerDocument.read(Data(json.utf8))).errors
    }

    private let neutral = ["text", "muted", "line", "pencil", "sheet"]
    private let operations = ["result", "add", "subtract", "trade", "multiply", "divide"]
    private let forms = ["", ".fill", ".ink", ".soft"]
    private func needsArithmetic(_ role: String) -> Bool { role.split(separator: ".").first.map { $0 != "result" && operations.contains(String($0)) } ?? false }

    /// Every form of every role, for a key that takes the roles of the table's first row.
    private var allRoles: [String] { neutral + ["paper", "onResult"] + neutral.map { $0 + ".ink" } + operations.flatMap { op in forms.map { op + $0 } } }

    private func acceptedByFirstRow(_ role: String) -> Bool {
        neutral.contains(role) || operations.contains { role.hasPrefix($0) && forms.contains(String(role.dropFirst($0.count))) }
    }

    @Test func theFirstRowOfTheRoleTableIsWhatTheReaderAndPlayerAccept() throws {
        let kinds: [(String, (String) -> String)] = [
            ("text ink", { #"{"e": {"kind": "text", "at": [100, 100], "text": "hi", "style": "body", "ink": "\#($0)"}}"# }),
            ("line ink", { #"{"e": {"kind": "line", "from": [0, 0], "to": [10, 10], "ink": "\#($0)"}}"# }),
            ("shape ink", { #"{"e": {"kind": "shape", "rect": [0, 0, 10, 10], "ink": "\#($0)"}}"# }),
            ("shape fill", { #"{"e": {"kind": "shape", "rect": [0, 0, 10, 10], "fill": "\#($0)"}}"# }),
        ]
        for (label, element) in kinds {
            for role in allRoles {
                for withCapability in [false, true] {
                    let findings = errors(document(requires: withCapability ? ["components.arithmetic"] : [], elements: element(role)))
                    let expected = acceptedByFirstRow(role) && (withCapability || !needsArithmetic(role))
                    #expect(findings.isEmpty == expected, "\(label) \(role) requires arithmetic: \(withCapability): \(findings)")
                }
            }
        }
    }

    @Test func theSecondRowTakesAnOperationRoleBareOnAnArrowABoxAndATint() throws {
        let arrow: (String) -> String = { #"{"e": {"kind": "arrow", "from": [0, 0], "to": [10, 10], "ink": "\#($0)"}}"# }
        let box: (String) -> String = { #"{"e": {"kind": "outline", "rect": [0, 0, 10, 10], "style": "box", "ink": "\#($0)"}}"# }
        let ring: (String) -> String = { #"{"e": {"kind": "outline", "rect": [0, 0, 10, 10], "style": "ring", "ink": "\#($0)"}}"# }
        let tint: (String) -> String = {
            document(elements: #"{"e": {"kind": "text", "style": "equation", "at": [100, 100], "text": "eq"}}"#,
                     extra: #", "t": {"do": "tint", "target": "e.k", "ink": "\#($0)"}"#)
        }
        for role in allRoles {
            for withCapability in [false, true] {
                let expected = operations.contains(role) && (withCapability || role == "result")
                let requires = withCapability ? ["components.arithmetic"] : []
                for (label, json) in [
                    ("arrow", document(requires: requires, elements: arrow(role))),
                    ("box", document(requires: requires, elements: box(role))),
                    ("ring", document(requires: requires, elements: ring(role))),
                    ("tint", withCapability ? tint(role).replacingOccurrences(of: #""params""#, with: #""requires": ["components.arithmetic"], "params""#) : tint(role)),
                ] {
                    let findings = errors(json)
                    #expect(findings.isEmpty == expected, "\(label) \(role) requires arithmetic: \(withCapability): \(findings)")
                }
            }
        }
    }

    @Test func hintAndTargetOutlinesTakeNoInk() throws {
        for style in ["hint", "target"] {
            #expect(errors(document(elements: #"{"e": {"kind": "outline", "rect": [0, 0, 10, 10], "style": "\#(style)"}}"#)).isEmpty)
            #expect(!errors(document(elements: #"{"e": {"kind": "outline", "rect": [0, 0, 10, 10], "style": "\#(style)", "ink": "result"}}"#)).isEmpty)
        }
    }

    @Test func aRunsInkIsResultOrTextInAnEquationOnly() throws {
        func run(_ style: String, _ role: String) -> String {
            document(elements: #"{"e": {"kind": "text", "style": "\#(style)", "at": [100, 100], "text": "eq", "runs": {"k": {"ink": "\#(role)"}}}}"#)
        }
        for role in allRoles {
            #expect(errors(run("equation", role)).isEmpty == ["result", "text"].contains(role), "equation \(role)")
            #expect(!errors(run("body", role)).isEmpty, "body \(role)")
        }
    }

    @Test func totalAndEquationTextAreCentredInTheirOwnRole() throws {
        func text(_ style: String, _ extra: String) -> String {
            document(elements: #"{"e": {"kind": "text", "style": "\#(style)", "at": [100, 100], "text": "hi"\#(extra)}}"#)
        }
        // Left out, they are what the guide says; given, only those values are drawn.
        for style in ["total", "equation"] { #expect(errors(text(style, "")).isEmpty) }
        #expect(errors(text("total", #", "ink": "result", "anchor": "middle""#)).isEmpty)
        #expect(errors(text("equation", #", "ink": "text", "anchor": "middle""#)).isEmpty)
        for extra in [#", "ink": "result.ink""#, #", "ink": "text""#, #", "ink": "muted""#, #", "anchor": "start""#] {
            #expect(!errors(text("total", extra)).isEmpty, "total \(extra)")
        }
        for extra in [#", "ink": "result""#, #", "ink": "muted""#, #", "anchor": "start""#] {
            #expect(!errors(text("equation", extra)).isEmpty, "equation \(extra)")
        }
        for style in ["label", "note", "body"] {
            for extra in [#", "ink": "result""#, #", "ink": "pencil""#, #", "anchor": "start""#, #", "anchor": "end""#] {
                #expect(errors(text(style, extra)).isEmpty, "\(style) \(extra)")
            }
        }
    }

    @Test func aDocumentWithAPaletteIsRefusedAsASchemaErrorNamingColours() throws {
        let json = document(elements: #"{"e": {"kind": "text", "at": [100, 100], "text": "hi"}}"#,
                            style: ##""style": {"palette": {"light": {"text": "#336699"}, "dark": {"text": "#99BBDD"}}},"##)
        let findings = errors(json)
        #expect(findings.map(\.code) == [.schema], "\(findings)")
        #expect(findings.first?.path == "/style/palette")
        #expect(findings.first?.message.contains("colours") == true)
    }

    // MARK: select and cases

    /// The `select` entry the guide gives, as it is printed there.
    private func guideSelectEntry() throws -> String {
        let guide = try String(contentsOf: repository.appendingPathComponent("docs/format/authoring-guide.md"), encoding: .utf8)
        let start = try #require(guide.range(of: #"{"select""#)).lowerBound
        let end = try #require(guide.range(of: "}}", range: start..<guide.endIndex)).upperBound
        return String(guide[start..<end]).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }

    private func said(_ json: String, minute: Double) throws -> String {
        let doc = try #require(ExplainerDocument.read(Data(json.utf8)).document)
        return try DocumentExplainer(document: doc, problem: ["minute": .number(minute)]).resolved.steps[0].line.line.display
    }

    private func clock(entry: String) -> String {
        document(elements: #"{"e": {"kind": "text", "at": [100, 100], "text": "hi"}}"#, entries: #", "hand": \#(entry)"#
                 ).replacingOccurrences(of: #""say": "s""#, with: #""say": "hand""#)
            .replacingOccurrences(of: #""k": {"type": "int", "min": 1, "max": 9}"#, with: #""minute": {"type": "int", "min": 0, "max": 59}"#)
            .replacingOccurrences(of: #"{"k": 3}"#, with: #"{"minute": 0}, {"minute": 25}"#)
    }

    @Test func theGuidesSelectEntryIsReadAndSaysEachCase() throws {
        let json = clock(entry: try guideSelectEntry())
        #expect(errors(json).isEmpty, "\(errors(json))")
        #expect(try said(json, minute: 0) == "The long hand points straight up.")
        #expect(try said(json, minute: 25) == "Move the long hand to 25 minutes.")
    }

    @Test func casesAreKeyedByTruthIntegerOrStringAndStarMatchesTheRest() throws {
        let byInteger = clock(entry: #"{"select": "mod(minute, 5)", "cases": {"0": "On a five.", "*": "Between fives."}}"#)
        #expect(errors(byInteger).isEmpty)
        #expect(try said(byInteger, minute: 25) == "On a five.")
        #expect(try said(byInteger, minute: 26) == "Between fives.")
        let byString = clock(entry: #"{"select": "minute == 0 ? 'zero' : 'other'", "cases": {"zero": "None.", "other": "Some."}}"#)
        #expect(try said(byString, minute: 0) == "None.")
        // A value with no case and no star is an error for that problem.
        let missing = clock(entry: #"{"select": "mod(minute, 5)", "cases": {"1": "Off by one."}}"#)
        #expect(errors(missing).first?.code == .eval, "\(errors(missing))")
    }

    // MARK: draw

    private func hand(_ element: String) throws -> DocumentExplainer {
        let json = document(elements: #"{"e": \#(element)}"#).replacingOccurrences(of: #""do": "appear""#, with: #""do": "draw""#)
        let doc = try #require(ExplainerDocument.read(Data(json.utf8)).document)
        return try DocumentExplainer(document: doc, problem: ["k": .number(3)])
    }

    @Test func drawSweepsAStrokeButAFillIsWholeFromTheStart() throws {
        // Both start with progress 0 and are drawn by `draw`; the fill is there before it, the stroke is not.
        let filled = try hand(#"{"kind": "shape", "points": [[0, 0], [90, 20], [0, 40]], "closed": true, "fill": "pencil", "start": {"progress": 0}}"#)
        #expect(filled.scene(step: 0, at: 0).element("e")?.isVisible == true)
        let stroked = try hand(#"{"kind": "shape", "points": [[0, 0], [90, 20], [0, 40]], "closed": true, "ink": "pencil", "start": {"progress": 0}}"#)
        #expect(stroked.scene(step: 0, at: 0).element("e")?.isVisible == false)
        #expect(stroked.scene(step: 0, at: 1).element("e")?.isVisible == true)
        for element in [#"{"kind": "line", "from": [0, 0], "to": [90, 20]"#, #"{"kind": "arrow", "from": [0, 0], "to": [90, 20], "ink": "result""#,
                        #"{"kind": "outline", "rect": [0, 0, 9, 9], "style": "box", "ink": "result""#] {
            let d = try hand(element + #", "start": {"progress": 0}}"#)
            #expect(d.scene(step: 0, at: 0).element("e")?.isVisible == false, "\(element)")
            #expect(d.scene(step: 0, at: 1).element("e")?.isVisible == true, "\(element)")
        }
    }

    @Test func aWaitForTheVoiceHoldsTheClockAtTheActionsStart() throws {
        let json = document(elements: #"{"e": {"kind": "text", "at": [100, 100], "text": "hi"}}"#,
                            extra: #", "later": {"do": "fade", "target": "e", "to": 0.5, "at": 0.5, "wait": "voice"}"#)
        let doc = try #require(ExplainerDocument.read(Data(json.utf8)).document)
        let d = try DocumentExplainer(document: doc, problem: ["k": .number(3)])
        #expect(d.resolved.steps[0].waits == [0.5])
    }
}

/// The timeline `step.show` returns: the step's lines, holds and actions on the stand-in voice's
/// clock.
@MainActor
struct StepTimelineTests {
    /// A clock document whose count runs over the twelve numerals, with a `when` on its actions.
    private let clock = repository.appendingPathComponent("Tests/ChalkScriptStudioCoreTests/Fixtures/clock-hour-minute.explainer")

    private func timeline(_ project: TemporaryProject, step: String, problem: String) throws -> [String] {
        let model = try openModel(project)
        let r = try #require(model.respond(to: Studio.Method.show, params: try params(
            #"{"doc":"clock-hour-minute","step":"\#(step)","problem":\#(problem)}"#), client: nil).result)
        return try #require(r["timeline"]?.string).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    @Test func aCountOverTwelveNumeralsGivesTheStepsLengthEachIterationsStartAndTheEmptyOnesAsOneRow() throws {
        let rows = try timeline(try TemporaryProject(examples: [clock]), step: "minutes", problem: #"{"hour":7,"minute":25}"#)
        #expect(rows[0] == "step minutes (10 of 12), hour 7, minute 25: 24.3 s as played, 18 s on its own clock, "
                + "which stops while held for the voice; ends of lines estimated")
        #expect(rows.contains { $0.hasPrefix("0-6.3 line says ") })
        #expect(rows.contains("0-6.3 held for the voice, at the waits of count and sweep"))
        #expect(rows.contains("6.3-24.3 count each nums[0-11], 12 times, each waiting for the voice"))
        let starts = rows.filter { $0.hasPrefix("  ") && $0.contains("] word says") }.map { $0.split(separator: " ")[0] }
        #expect(starts == ["6.3", "7.8", "9.3", "10.8", "12.3"])
        #expect(rows.contains("  13.8-24.3 [5-11] nothing: every when is false"))
        #expect(rows.filter { $0.contains("nothing") }.count == 1)
        #expect(rows.contains { $0.hasPrefix("6.3-13.8 sweep turn minuteHand") })
    }

    @Test func theHourStepsPulseIsMovedByTheWaitOnTurnAndItsRowSaysSo() throws {
        let rows = try timeline(try TemporaryProject(examples: [clock]), step: "hour", problem: #"{"hour":7,"minute":25}"#)
        // The hold names the action whose wait it is.
        #expect(rows.contains("0.5-3 held for the voice, at turn's wait"), "\(rows)")
        // The pulse was written for 0.5 s and plays at 3 s, after the hold; so do the actions that follow the turn.
        #expect(rows.contains("3-3.3 goalHour pulse hourText; written for 0.5 s, after the hold at turn"), "\(rows)")
        #expect(rows.contains("4.6-4.9 point pulse nums[6]; written for 2.1 s, after the hold at turn"), "\(rows)")
        // An action before the wait, the action that waits and a line are not moved by a hold of another action.
        #expect(rows.contains("0-0.5 goal appear hourText + colon + minText"), "\(rows)")
        #expect(rows.contains("3-4.6 turn turn hourHand"), "\(rows)")
        #expect(!rows.contains { $0.contains("says") && $0.contains("written for") })
    }

    @Test func aStepWithNoWaitHasNoRowThatSaysItWasMoved() throws {
        let rows = try timeline(try TemporaryProject(examples: [clock]), step: "circle", problem: #"{"hour":7,"minute":25}"#)
        #expect(!rows.contains { $0.contains("written for") || $0.contains("held") }, "\(rows)")
    }

    @Test func aProblemWithNoWaitingIterationsHasNoEmptyRowAndAnOwnClockEqualToItsLength() throws {
        let rows = try timeline(try TemporaryProject(examples: [clock]), step: "circle", problem: #"{"hour":7,"minute":25}"#)
        #expect(rows[0] == "step circle (1 of 12), hour 7, minute 25: 3 s as played; ends of lines estimated")
        #expect(rows.count == 3)
    }

    /// The seconds the engine's player takes to play step `k` with the stand-in voice, advanced a
    /// millisecond at a time so that a line's end is found to a thousandth.
    private func played(_ e: DocumentExplainer, step k: Int, reduceMotion: Bool = false) -> Double {
        let player = ExplainerPlayer(explainer: e, voice: EstimatedVoice(), reduceMotion: reduceMotion, drivesItself: false)
        player.show(step: k)
        var clock = 0.0
        while case .playing = player.phase, clock < 600 {
            player.advance(by: 0.001)
            clock += 0.001
        }
        return clock
    }

    @Test func theTimelinesLengthIsTheTimeThePlayerTakesForEveryStepOfTheExamplesAndTheClock() throws {
        var steps = 0
        for file in examples + [clock] {
            let doc = try #require(ExplainerDocument.read(contentsOf: file).document)
            for sample in doc.samples {
                let e = try DocumentExplainer(document: doc, problem: sample)
                for k in 0..<e.stepCount {
                    let length = StepTimeline.make(e, step: k).length
                    let took = played(e, step: k)
                    #expect(abs(length - took) <= 1.0 / 60, "\(file.lastPathComponent) \(e.resolved.steps[k].name) \(sample): \(length) s against \(took) s")
                    steps += 1
                }
            }
        }
        #expect(steps > 40)
    }

    @Test func withReduceMotionTheTimelinesLengthIsTheTimeThePlayerTakesWithItOn() throws {
        var steps = 0
        for file in examples + [clock] {
            let doc = try #require(ExplainerDocument.read(contentsOf: file).document)
            let e = try DocumentExplainer(document: doc, problem: try #require(doc.samples.first))
            for k in 0..<e.stepCount {
                let timeline = StepTimeline.make(e, step: k, reduceMotion: true)
                let took = played(e, step: k, reduceMotion: true)
                #expect(abs(timeline.length - took) <= 1.0 / 60, "\(file.lastPathComponent) \(e.resolved.steps[k].name): \(timeline.length) s against \(took) s")
                #expect(timeline.length <= StepTimeline.make(e, step: k).length + 1e-9)
                #expect(timeline.text.contains(": with Reduce Motion, "))
                steps += 1
            }
        }
        #expect(steps > 10)
    }
}

/// The picture `step.show` returns at a moment of a step, in the seconds of its timeline.
@MainActor
struct StepMomentTests {
    private let clock = repository.appendingPathComponent("Tests/ChalkScriptStudioCoreTests/Fixtures/clock-hour-minute.explainer")

    private func show(_ model: StudioModel, _ text: String) -> StudioReply {
        model.respond(to: Studio.Method.show, params: try! params(text), client: nil)
    }

    private func picture(_ model: StudioModel, _ text: String) throws -> Pixels {
        let r = try #require(show(model, text).result)
        return try #require(r["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) }.flatMap(Pixels.init(png:)))
    }

    @Test func atTheStartAStepWithOneAppearShowsNothingOfItsTargetAndAtItsLengthItsStill() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.previewAppearance = .light
        try model.createDocument(title: "Starter")
        let doc = try #require(model.document(named: "starter")?.document)
        let e = try DocumentExplainer(document: doc, problem: [:])
        let length = StepTimeline.make(e, step: 0).length
        #expect(e.resolved.steps[0].actions.map(\.verb) == ["appear"])

        // The scene: the note is not there at 0, is part shown on the way, and is whole at the end.
        func note(at moment: Double) -> Double? {
            let scene = StepPicture.scene(ShapedExplainer(e, ratio: 1.1), area: CGSize(width: 480, height: 436), step: 0, atPlayed: moment)
            return scene.elements.first { $0.id == "note" }?.opacity
        }
        #expect(note(at: 0) == 0)
        let part = try #require(note(at: 0.1))
        #expect(part > 0 && part < 1)
        #expect(note(at: length) == 1)

        // The picture, at the document's own shape: the sheet alone at 0, and the step's still at
        // its length.
        let asked = #""doc":"starter","image":true,"ratio":1.1"#
        let still = try picture(model, "{\(asked)}")
        let start = try picture(model, "{\(asked),\"at\":0}")
        let sheet = ExplainerStyle.standard.palette(dark: false).sheet
        #expect(start.count(sheet) == start.width * start.height)
        #expect(still.count(sheet) < still.width * still.height)
        #expect(try picture(model, "{\(asked),\"at\":\(length)}").differing(from: still) == 0)
        // The timeline writes the length to a tenth, and that is the end too.
        let tenth = (length * 10).rounded() / 10
        #expect(try picture(model, "{\(asked),\"at\":\(tenth)}").differing(from: still) == 0)
        let r = try #require(show(model, "{\(asked),\"at\":0.1}").result)
        #expect(r["at"] == .number("0.1"))
        #expect(show(model, "{\(asked)}").result?["at"] == nil)
    }

    @Test func aMomentInsideAHoldShowsThePictureBeforeTheWait() throws {
        let project = try TemporaryProject(examples: [clock])
        let model = try openModel(project)
        // The step's line is said from 0 to 6.3 with the clock held, and the minute hand sweeps after.
        func at(_ moment: String) throws -> Pixels {
            try picture(model, #"{"doc":"clock-hour-minute","step":"minutes","problem":{"hour":7,"minute":25},"image":true,"at":\#(moment)}"#)
        }
        let before = try at("0")
        #expect(try at("3").differing(from: before) == 0)
        #expect(try at("6.2").differing(from: before) == 0)
        let swept = try at("10")
        #expect(swept.differing(from: before) > 100)
        #expect(try at("12").differing(from: swept) > 100)
    }

    @Test func aMomentPastTheStepsLengthIsRefusedWithTheLength() throws {
        let project = try TemporaryProject(examples: [clock])
        let model = try openModel(project)
        let circle = #""doc":"clock-hour-minute","step":"circle","problem":{"hour":7,"minute":25},"image":true"#
        let past = show(model, "{\(circle),\"at\":3.5}")
        #expect(past.errorCode == Studio.ErrorCode.failed)
        #expect(past.errorMessage == "at 3.5 is past the end of the step circle, which lasts 3 s as played; "
                + "at is in the seconds of the step's timeline, from 0 to 3.")
        #expect(show(model, "{\(circle),\"at\":3}").result?["image"] != nil)
        for bad in ["-1", #""2""#, "true"] {
            let reply = show(model, "{\(circle),\"at\":\(bad)}")
            #expect(reply.errorCode == Studio.RPCError.invalidParams, "\(bad)")
            #expect(reply.errorMessage == "at must be a number of seconds from the step's start, 0 or more.")
        }
        // Without a picture, a moment is still checked against the step's length.
        #expect(show(model, #"{"doc":"clock-hour-minute","step":"circle","at":99}"#).errorCode == Studio.ErrorCode.failed)
    }
}

/// The recipes and sentences the guide gives for wording, timing and an outline round text, copied
/// from the guide into documents and checked against the reader and the player.
struct GuideRecipeTests {
    private let guide: String = {
        (try? String(contentsOf: repository.appendingPathComponent("docs/format/authoring-guide.md"), encoding: .utf8)) ?? ""
    }()

    /// The members of the fenced block that holds `key`, as the guide prints them.
    private func block(holding key: String) throws -> String {
        let at = try #require(guide.range(of: key)).lowerBound
        let start = try #require(guide.range(of: "```json\n", options: .backwards, range: guide.startIndex..<at)).upperBound
        let end = try #require(guide.range(of: "```", range: at..<guide.endIndex)).lowerBound
        return String(guide[start..<end]).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }

    /// A `"name": "expression"` member of the guide's text.
    private func member(_ name: String) throws -> String {
        let range = try #require(guide.range(of: "\"\(name)\": \"[^\"]+\"", options: .regularExpression))
        return String(guide[range])
    }

    private func read(_ json: String) throws -> ExplainerDocument {
        let reading = ExplainerDocument.read(Data(json.utf8))
        #expect(reading.findings.isEmpty, "\(reading.findings)")
        return try #require(reading.document)
    }

    private func clock(entries: String, hour: Int = 7, minute: Int = 5) throws -> DocumentExplainer {
        let json = """
            {"format": "chalkscript-explainer", "version": "1.0", "id": "clock", "title": "Clock", "sourceLocale": "en-US",
             "params": {"hour": {"type": "int", "min": 1, "max": 12}, "minute": {"type": "int", "min": 0, "max": 59}},
             "let": {\(try member("tens")), \(try member("ones"))},
             "samples": [{"hour": 7, "minute": 5}],
             "elements": {"e": {"kind": "text", "at": [100, 100], "text": "hi"}},
             "sequence": ["s"], "steps": {"s": {"say": "goal", "actions": {"show": {"do": "appear", "target": "e"}}}},
             "wording": {"en-US": {"shared": {"hi": {"text": "{hour}", "visual": true}}, "everyday": {\(entries)}}}}
            """
        return try DocumentExplainer(document: try read(json), problem: ["hour": .number(Double(hour)), "minute": .number(Double(minute))])
    }

    @Test func theCaptionRecipeShowsSevenOhFiveAndSaysIt() throws {
        let recipe = try block(holding: "\"clockOh\"")
        let line = try clock(entries: recipe).resolved.steps[0].line
        #expect(line.shown == "Make the clock say 7:05.")
        #expect(line.spoken == "Make the clock say seven oh five.")
        // A minute of ten or more has no padding to say.
        let late = try clock(entries: recipe, minute: 25).resolved.steps[0].line
        #expect(late.shown == "Make the clock say 7:25.")
    }

    @Test func aPaddedNumberWithoutSpokenIsSaidRunTogether() throws {
        let recipe = try block(holding: "\"clockOh\"").replacingOccurrences(of: #", "spoken": "{hour} oh {n}""#, with: "")
        #expect(!recipe.contains("spoken"))
        let line = try clock(entries: recipe).resolved.steps[0].line
        #expect(line.shown == "Make the clock say 7:05.")
        #expect(line.spoken == "Make the clock say seven:zerofive.")
    }

    private func steps(_ actions: String, count: Int = 5) throws -> ResolvedStep {
        let json = """
            {"format": "chalkscript-explainer", "version": "1.0", "id": "t", "title": "T", "sourceLocale": "en-US",
             "params": {"k": {"type": "int", "min": 1, "max": 9}}, "samples": [{"k": 3}],
             "elements": {"e": {"kind": "text", "at": [100, 100], "text": "hi"}, "f": {"kind": "text", "at": [100, 200], "text": "hi"},
                          "dots": {"kind": "shape", "repeat": \(count), "ellipse": ["20 * i", 0, 10, 10], "fill": "muted"}},
             "sequence": ["s"], "steps": {"s": {"say": "s", "actions": \(actions)}},
             "wording": {"en-US": {"shared": {"hi": {"text": "{k}", "visual": true}}, "everyday": {"s": "A line."}}}}
            """
        return try DocumentExplainer(document: try read(json), problem: ["k": .number(3)]).resolved.steps[0]
    }

    @Test func anActionWithoutAtStartsAtZeroAndEndChainsTheNext() throws {
        let step = try steps(#"""
            {"first": {"do": "appear", "target": "e", "dur": 1}, "second": {"do": "appear", "target": "f", "dur": 1},
             "chained": {"do": "fade", "target": "e", "to": 0.5, "at": "end(first)"}}
            """#)
        func action(_ name: String) throws -> ResolvedAction { try #require(step.actions.first { $0.name == name }) }
        #expect(try action("first").start == 0 && action("second").start == 0)
        #expect(try action("chained").start == action("first").end)
    }

    @Test func anEachOverFirstNTakesNGapsAndAWhenInThenStillTakesThemAll() throws {
        let skipping = try steps(#"""
            {"count": {"do": "each", "target": "dots", "gap": 1, "then": {"in": {"do": "appear", "when": "i < 2", "dur": 0.2}}}}
            """#)
        let counted = try steps(#"""
            {"count": {"do": "each", "target": "first(2, dots)", "gap": 1, "then": {"in": {"do": "appear", "dur": 0.2}}}}
            """#)
        #expect(skipping.timeline >= 5 && counted.timeline < 3, "\(skipping.timeline) against \(counted.timeline)")
    }

    private func outlines(_ element: String, entries: [String] = ["1", "24"]) throws -> [CGRect] {
        var boxes: [CGRect] = []
        for text in entries {
            let json = """
                {"format": "chalkscript-explainer", "version": "1.0", "id": "t", "title": "T", "sourceLocale": "en-US",
                 "params": {"k": {"type": "int", "min": 1, "max": 99}}, "samples": [{"k": 3}],
                 "elements": {"digits": {"kind": "text", "at": [300, 300], "size": 40, "text": "num"}, \(element)},
                 "sequence": ["s"], "steps": {"s": {"say": "s", "actions": {"show": {"do": "appear", "target": "digits"}}}},
                 "wording": {"en-US": {"shared": {"num": {"text": "{k}", "visual": true}}, "everyday": {"s": "A line."}}}}
                """
            let d = try DocumentExplainer(document: try read(json), problem: ["k": .number(Double(text)!)])
            guard case let .box(r, _, _)? = d.still(after: -1).element("ring")?.kind else { Issue.record("no ring"); continue }
            boxes.append(r)
        }
        return boxes
    }

    @Test func padIsOneNumberAndARectGivesBoxesOfOneSizeRoundNumerals() throws {
        // Round the text as drawn, a single digit has a tall, narrow box and two digits a wider one.
        let fitted = try outlines(#""ring": {"kind": "outline", "style": "ring", "ink": "result", "around": "digits", "pad": 8}"#)
        #expect(fitted[0].height > fitted[0].width && fitted[1].width > fitted[0].width)
        // `pad` is a single number: a pair for across and down is refused.
        let pair = #"""
            {"format": "chalkscript-explainer", "version": "1.0", "id": "t", "title": "T", "sourceLocale": "en-US",
             "params": {"k": {"type": "int", "min": 1, "max": 9}}, "samples": [{"k": 3}],
             "elements": {"digits": {"kind": "text", "at": [300, 300], "text": "num"},
                          "ring": {"kind": "outline", "style": "ring", "ink": "result", "around": "digits", "pad": [4, 8]}},
             "sequence": ["s"], "steps": {"s": {"say": "s", "actions": {"show": {"do": "appear", "target": "digits"}}}},
             "wording": {"en-US": {"shared": {"num": {"text": "{k}", "visual": true}}, "everyday": {"s": "A line."}}}}
            """#
        #expect(ExplainerDocument.read(Data(pair.utf8)).findings.contains { $0.path == "/elements/ring/pad" && $0.severity == .error })
        // A `rect` of one size, centred on the numeral, boxes both alike.
        let alike = try outlines(#""ring": {"kind": "outline", "style": "ring", "ink": "result", "rect": [270, 250, 60, 70]}"#)
        #expect(alike[0] == alike[1] && alike[0].size == CGSize(width: 60, height: 70))
    }
}

/// The notice for an operation whose colour a document changes (EXP-6), and the control that
/// restores the standard colour.
@MainActor
struct OverrideNoticeTests {
    static let purple = ##"{"light": "#995DE1", "dark": "#C67EFF", "asked": "Make taking away purple."}"##

    /// A model showing the subtraction example, made for `profile`, with `style` as given, and an
    /// undo manager.
    private func model(_ project: TemporaryProject, style: String, profile: String? = "maths") throws -> (StudioModel, UndoManager) {
        var json = try DocJSON.parse(String(contentsOf: project.url("subtraction"), encoding: .utf8))
        var root = try #require(json.object)
        root["profile"] = profile.map { .string($0) }
        root["style"] = try DocJSON.parse(style)
        json = .object(root)
        try Data(DocumentText.format(json).utf8).write(to: project.url("subtraction"))
        let model = try openModel(project)
        model.select("subtraction")
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        return (model, undo)
    }

    private func saved(_ model: StudioModel) throws -> ExplainerDocument {
        try #require(ExplainerDocument.read(contentsOf: model.document(named: "subtraction")!.url).document)
    }

    @Test func aDocumentWithoutAnOverrideHasNoNotice() throws {
        let project = try TemporaryProject()
        let model = try openModel(project)
        model.select("subtraction")
        #expect(model.overrideNotices.isEmpty)
        #expect(model.useStandardColour(for: .subtract).isEmpty)
        #expect(try saved(model).json["style"] == nil)
    }

    @Test func aDocumentOfTheOpenProfileChangesAColourWithNoNotice() throws {
        let project = try TemporaryProject()
        let style = ##"{"overrides": {"subtract": {"light": "#995DE1", "dark": "#C67EFF"}}}"##
        for profile in [nil, "open"] as [String?] {
            let (model, _) = try model(project, style: style, profile: profile)
            #expect(model.player?.scene.operationColours[.subtract] != nil, "\(model.refusal)")
            #expect(model.overrideNotices.isEmpty)
            #expect(model.selected?.findings.contains { $0.code == .override } == false)
        }
    }

    @Test func theNoticeNamesTheOperationAndWhyItsColourIsFixedAndTheRequest() throws {
        let project = try TemporaryProject()
        let (model, _) = try model(project, style: #"{"overrides": {"subtract": \#(Self.purple)}}"#)
        #expect(model.player != nil, "the notice does not stop the document playing: \(model.refusal)")
        let notice = try #require(model.overrideNotices.first)
        #expect(model.overrideNotices.count == 1 && notice.operation == .subtract)
        #expect(notice.title == "This explainer changes the colour for taking away.")
        #expect(notice.reason.contains("the same in every maths explainer") && notice.reason.contains("research") && notice.reason.contains("colour-blind"))
        #expect(notice.asked == "Make taking away purple.")
        // The agent's tools report the same override, as a warning.
        let check = try #require(model.respond(to: Studio.Method.check, params: try params(#"{"doc":"subtraction"}"#), client: nil).result)
        #expect("\(check)".contains("override") && "\(check)".contains("taking away"))
    }

    @Test func theButtonRemovesTheOverrideAsOneStepOfUndo() throws {
        let project = try TemporaryProject()
        let (model, undo) = try model(project, style: #"{"overrides": {"subtract": \#(Self.purple)}}"#)
        let before = try saved(model)
        #expect(model.player?.scene.operationColours[.subtract] != nil)

        #expect(model.useStandardColour(for: .subtract).isEmpty)
        var doc = try saved(model)
        // The override was all the style held, so the style goes with it.
        #expect(doc.json["style"] == nil && doc.overrides.isEmpty)
        #expect(model.overrideNotices.isEmpty)
        #expect(model.selected?.findings.contains { $0.code == .override } == false)
        #expect(model.player?.scene.operationColours.isEmpty == true)
        #expect(undo.undoActionName == StudioModel.standardColourTitle)

        undo.undo()
        doc = try saved(model)
        #expect(doc.shortHash == before.shortHash && !undo.canUndo)
        #expect(model.overrideNotices.map(\.operation) == [.subtract])
        #expect(model.player?.scene.operationColours[.subtract] != nil)
    }

    @Test func removingOneOverrideLeavesTheOthersAndTheRestOfTheStyle() throws {
        let project = try TemporaryProject()
        let trade = ##"{"light": "#1B8A8A", "dark": "#4EBABA", "asked": "Teal for trading."}"##
        let (model, _) = try model(project, style: #"{"overrides": {"trade": \#(trade), "subtract": \#(Self.purple)}, "motion": {"durations": {"appear": 0.4}}}"#)
        // In the operations' order, whatever the document's.
        #expect(model.overrideNotices.map(\.operation) == [.subtract, .trade])
        #expect(model.overrideNotices.last?.title == "This explainer changes the colour for trading or regrouping.")

        #expect(model.useStandardColour(for: .subtract).isEmpty)
        var doc = try saved(model)
        #expect(doc.json["style"]?["overrides"]?.object?.keys == ["trade"])
        #expect(model.overrideNotices.map(\.operation) == [.trade])

        #expect(model.useStandardColour(for: .trade).isEmpty)
        doc = try saved(model)
        #expect(doc.json["style"]?.object?.keys == ["motion"])
        #expect(model.overrideNotices.isEmpty)
    }
}

/// The step's timeline names each change of a value, and `show` with a picture returns the values at
/// its moment.
@MainActor
struct ChangingValueShowTests {
    private let source = #"""
    {"format":"chalkscript-explainer","version":"1.0","id":"sweep","title":"Sweep","sourceLocale":"en-US","requires":["drawing.follow","drawing.turn"],"params":{"phase":{"type":"int","min":0,"max":7}},"samples":[{"phase":3},{"phase":0}],"vars":{"p":"phase"},"elements":{"disc":{"kind":"shape","ellipse":[335,520,210,210],"ink":"line","width":2,"z":1},"lit":{"kind":"shape","closed":true,"fill":"result","z":2,"let":{"side":"mod(p, 8) <= 4 ? 1 : -1"},"points":[{"arc":[440,625,"105 * side",105],"from":0,"to":180},{"arc":[440,625,"105 * side * cos(45 * p)",105],"from":180,"to":0}]},"view":{"kind":"group","members":"disc + lit","z":1},"ring":{"kind":"outline","style":"ring","ink":"result","z":3,"let":{"rx":"440 + 170 * sin(270 - 45 * p)","ry":"270 - 170 * cos(270 - 45 * p)"},"rect":["rx - 46","ry - 46",92,92]},"box":{"kind":"outline","style":"box","ink":"result","around":"ring","pad":4},"sight":{"kind":"arrow","ink":"result","z":3,"let":{"b":"270 - 45 * p"},"from":["440 + 40 * sin(b)","270 - 40 * cos(b)"],"to":["440 + 120 * sin(b)","270 - 120 * cos(b)"]},"hand":{"kind":"line","from":[440,625],"to":[440,540],"ink":"line","turn":"45 * p","pivot":[440,625]},"day":{"kind":"text","at":[590,540],"text":"dayText","let":{"night":"round(29.5 * mod(p, 8) / 8)"}}},"sequence":["nextNight","month"],"steps":{"nextNight":{"say":"nextNight","actions":{"sweep":{"do":"set","value":"p","to":"phase + 1","dur":3,"at":0.3}}},"month":{"say":"month","actions":{"sweep":{"do":"set","value":"p","to":"phase + 8","dur":8,"ease":"linear"}}}},"wording":{"en-US":{"shared":{"dayText":{"text":"Night {night}","visual":true}},"plain":{"nextNight":"The next night.","month":"A whole month."}}}}
    """#

    private func project() throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sweep-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sweep.explainer")
        try Data(source.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    private func show(_ model: StudioModel, _ text: String) throws -> ChalkScriptMCP.JSONValue {
        try #require(model.respond(to: Studio.Method.show, params: try params(text), client: nil).result)
    }

    @Test func theTimelineGivesEachSetOfAValueItsRangeItsCurveAndWhatFollowsIt() throws {
        let model = try openModel(try project())
        let r = try show(model, #"{"doc":"sweep","step":"nextNight","problem":{"phase":3}}"#)
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows[0].hasPrefix("step nextNight (1 of 2), phase 3: "), "\(rows)")
        #expect(rows.contains("0.3-3.3 sweep set p 3 to 4, easeInOut; follows: box, day, hand, view, lit, ring, sight"), "\(rows)")
        let month = try show(model, #"{"doc":"sweep","step":"month","problem":{"phase":3}}"#)
        let monthRows = try #require(month["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(monthRows.contains { $0.hasSuffix(" sweep set p 4 to 11, linear; follows: box, day, hand, view, lit, ring, sight") }, "\(monthRows)")
    }

    @Test func showAtAMomentWithAPictureReturnsTheValueThen() throws {
        let model = try openModel(try project())
        let step = #""doc":"sweep","step":"nextNight","problem":{"phase":3},"image":true"#
        let middle = try show(model, "{\(step),\"at\":1.8}")
        #expect(middle["image"] != nil)
        #expect(middle["values"] == .object(["p": .number("3.5")]), "\(String(describing: middle["values"]))")
        #expect(try show(model, "{\(step),\"at\":0}")["values"] == .object(["p": .number("3")]))
        // The still has the value at the step's end, and no picture no values.
        #expect(try show(model, "{\(step)}")["values"] == .object(["p": .number("4")]))
        #expect(try show(model, #"{"doc":"sweep","step":"nextNight","problem":{"phase":3},"at":1.8}"#)["values"] == nil)
        // A document that changes nothing has none.
        let plain = try openModel(try TemporaryProject())
        let r = try show(plain, #"{"doc":"subtraction","image":true}"#)
        #expect(r["image"] != nil && r["values"] == nil)
    }

    @Test func showWithReduceMotionGivesTheValueAtItsEndAtEveryMomentAndSaysSoInTheTimeline() throws {
        let model = try openModel(try project())
        let step = #""doc":"sweep","step":"nextNight","problem":{"phase":3},"reduceMotion":true"#
        let r = try show(model, "{\(step),\"image\":true,\"at\":0}")
        #expect(r["reduceMotion"] == .bool(true))
        #expect(r["values"] == .object(["p": .number("4")]), "\(String(describing: r["values"]))")
        // The picture at the start is the step's still, where with motion it is not.
        func pixels(_ v: ChalkScriptMCP.JSONValue) throws -> Pixels {
            try #require(v["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) }.flatMap(Pixels.init(png:)))
        }
        let moving = #"{"doc":"sweep","step":"nextNight","problem":{"phase":3},"image":true"#
        let still = try pixels(try show(model, moving + "}"))
        #expect(try pixels(r).differing(from: still) == 0)
        #expect(try pixels(try show(model, "{\(step),\"image\":true}")).differing(from: still) == 0)
        #expect(try pixels(try show(model, moving + #","at":0}"#)).differing(from: still) > 100)
        // Only the line takes time: "The next night." is three words, 1.3 s.
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows[0] == "step nextNight (1 of 2), phase 3: with Reduce Motion, 1.3 s, the time its lines take; "
            + "the finished picture is shown from the start and nothing moves; ends of lines estimated", "\(rows)")
        #expect(rows.contains(#"0-1.3 line says "The next night.""#), "\(rows)")
        #expect(rows.contains("0 sweep set p at 4, the end of its change; follows: box, day, hand, view, lit, ring, sight"), "\(rows)")
        // A moment is in the seconds of that timeline.
        let late = model.respond(to: Studio.Method.show, params: try params("{\(step),\"at\":3}"), client: nil)
        #expect(late.errorCode == Studio.ErrorCode.failed)
        #expect(late.errorMessage?.contains("which lasts 1.3 s with Reduce Motion") == true, "\(String(describing: late.errorMessage))")
        // Without the option, or with false, the timeline is the one with motion.
        let plain = try show(model, #"{"doc":"sweep","step":"nextNight","problem":{"phase":3},"reduceMotion":false}"#)
        #expect(plain["reduceMotion"] == nil && plain["timeline"]?.string?.contains("as played") == true)
        let bad = model.respond(to: Studio.Method.show, params: try params(#"{"doc":"sweep","reduceMotion":"yes"}"#), client: nil)
        #expect(bad.errorCode == Studio.RPCError.invalidParams)
    }
}

/// The step's timeline has a row for the camera's lead and one for a camera that follows a value, and
/// `show` with a picture says what the camera shows and how much of the area the layout fills.
@MainActor
struct CameraShowTests {
    private func source(size: String = "[800,500]", camera: String = "true", follow: Bool = true) -> String {
        #"""
        {"format":"chalkscript-explainer","version":"1.0","id":"sprout","title":"A sprout","sourceLocale":"en-US","requires":["drawing.follow","drawing.turn"],"params":{"height":{"type":"int","min":150,"max":250}},"samples":[{"height":220},{"height":150}],"vars":{"g":0},"layouts":{"stage":{"size":\#(size),"camera":\#(camera)}},"colours":{"leaf":{"light":"#2E8B3A","dark":"#5CCB6A","cue":"the stem and the leaves"},"seed":{"light":"#8A5A2B","dark":"#C08A55","cue":"the seed"}},"elements":{"soil":{"kind":"line","from":[150,420],"to":[650,420],"width":3,"start":{"progress":0}},"seed":{"kind":"shape","ellipse":[386,410,28,18],"fill":"seed","start":{"opacity":0},"z":1},"stem":{"kind":"line","from":[400,418],"to":[400,"418 - height * g"],"ink":"leaf","width":"2 + 5 * g","z":2},"leaf":{"kind":"shape","repeat":2,"fill":"leaf","closed":true,"z":3,"let":{"side":"i == 0 ? -1 : 1","open":"max(0, (g - 0.25) / 0.75)","l":"0.45 * height * open","ay":"418 - 0.8 * height * g"},"points":[{"arc":[400,"ay - l / 2","l * 0.3","l / 2"],"from":180,"to":540}],"turn":"side * (10 + 50 * open)","pivot":[400,"ay"]}},"sequence":["seed","grow"],"steps":{"seed":{"say":"seed","actions":{"soil":{"do":"draw","target":"soil","dur":0.8},"seed":{"do":"appear","target":"seed","grow":0.4,"at":"end(soil)"}}},"grow":{"say":"grow","shot":"close","actions":{"grow":{"do":"set","value":"g","to":1,"dur":5,"ease":"easeOut"}}}},"wording":{"en-US":{"everyday":{"seed":"A seed lies just under the soil.","grow":"Over a few days it sends up a stem, and two leaves unfold."},"shared":{}}},"parts":{"plant":"seed + stem + leaf"},"shots":{"close":{"frame":["plant"],"margin":30\#(follow ? #","follow":"g""# : "")}}}
        """#
    }

    private func project(_ text: String) throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sprout-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sprout.explainer")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    private func show(_ model: StudioModel, _ text: String) throws -> ChalkScriptMCP.JSONValue {
        try #require(model.respond(to: Studio.Method.show, params: try params(text), client: nil).result)
    }

    private func numbers(_ v: ChalkScriptMCP.JSONValue?) throws -> [Double] {
        try #require(v?.array).compactMap { if case .number(let n) = $0 { Double(n) } else { nil } }
    }

    @Test func theGrowTimelineHasARowForTheLeadAndOneForTheFollowingCamera() throws {
        let model = try openModel(try project(source()))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220}}"#)
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows[0].hasPrefix("step grow (2 of 2), height 220: 5.9 s as played"), "\(rows)")
        #expect(rows.contains("0-0.9 camera moves to close, framed at g 0"), "\(rows)")
        #expect(rows.contains { $0.hasPrefix("0.9-5.9 grow set g 0 to 1, easeOut; follows: ") }, "\(rows)")
        #expect(rows.contains("0.9-5.9 camera follows g in close: view 125 by 78 to 490 by 306 at the end, zooming out 3.9 times"), "\(rows)")
        // The rows come in time order, the camera's after the change's own.
        let lead = try #require(rows.firstIndex { $0.contains("camera moves to") })
        let set = try #require(rows.firstIndex { $0.contains(" grow set g") })
        let follow = try #require(rows.firstIndex { $0.contains("camera follows") })
        #expect(lead < set && set + 1 == follow, "\(rows)")
        // A step that begins in the shot it holds has no lead row.
        let seed = try show(model, #"{"doc":"sprout","step":"seed","problem":{"height":220}}"#)
        #expect(try #require(seed["timeline"]?.string).contains("camera") == false)
    }

    @Test func aStepThatCutsHasARowForTheCutAndItsActionsStartAtZero() throws {
        let text = source().replacingOccurrences(of: #""grow":{"say":"grow","shot":"close","#, with: #""grow":{"say":"grow","shot":"close","camera":"cut","#)
        let model = try openModel(try project(text))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220}}"#)
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows[0].hasPrefix("step grow (2 of 2), height 220: 5 s as played"), "\(rows)")
        #expect(rows.contains("0 camera cuts to close, framed at g 0"), "\(rows)")
        #expect(rows.contains { $0.hasPrefix("0-5 grow set g 0 to 1, easeOut; follows: ") }, "\(rows)")
        #expect(!rows.contains { $0.contains("camera moves") })
    }

    @Test func aFrameHasARowAsTheLeadDoesAndShowNamesItsShot() throws {
        let text = source()
            .replacingOccurrences(of: #""shots":{"close":{"#, with: #""shots":{"ground":{"region":[150,380,500,60]},"close":{"#)
            .replacingOccurrences(of: #""ease":"easeOut"}}}}"#, with: #""ease":"easeOut"},"look":{"do":"frame","shot":"ground","at":"end(grow)"}}}}"#)
        let model = try openModel(try project(text))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"at":6.2}"#)
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows.contains("0-0.9 camera moves to close, framed at g 0"), "\(rows)")
        #expect(rows.contains("5.9-6.8 camera moves to ground, framed over g 0 to 1 (look)"), "\(rows)")
        #expect(!rows.contains { $0.contains("look frame") }, "\(rows)")
        #expect(r["camera"]?["shot"]?.string == "ground" && r["camera"]?["follows"] == nil, "\(String(describing: r["camera"]))")
    }

    @Test func aShotThatDoesNotFollowIsFramedOverTheChangeAndSaysSo() throws {
        let model = try openModel(try project(source(follow: false)))
        let rows = try #require(try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220}}"#)["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows.contains("0-0.9 camera moves to close, framed over g 0 to 1"), "\(rows)")
        #expect(!rows.contains { $0.contains("camera follows") })
    }

    @Test func showAtAMomentReturnsTheViewWhichHoldsThePlantAndTheValueOfG() throws {
        let model = try openModel(try project(source()))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"at":2.9}"#)
        #expect(r["values"] == .object(["g": .number("0.5709")]), "\(String(describing: r["values"]))")
        let camera = try #require(r["camera"]?.object)
        #expect(camera["shot"] == .string("close") && camera["follows"] == .string("g"))
        let view = try numbers(camera["view"])
        #expect(view == [233.8, 250.2, 332.4, 207.8], "\(view)")
        // The plant at that value: the stem from its foot to its top and the leaves either side of it.
        let box = CGRect(x: 365, y: 280, width: 70, height: 140)
        #expect(CGRect(x: view[0], y: view[1], width: view[2], height: view[3]).contains(box))
        #expect(camera["scale"] == .number("2.41"))
        // At the end the view is the one the change ends on, and before it the one in close on the seed.
        let end = try numbers(try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true}"#)["camera"]?["view"])
        #expect(end == [154.8, 151.6, 490.3, 306.4], "\(end)")
        let start = try numbers(try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"at":0.9}"#)["camera"]?["view"])
        #expect(start == [337.6, 380, 124.8, 78], "\(start)")
    }

    @Test func showWithReduceMotionGivesAFollowingShotsEndFramingFromTheStart() throws {
        let model = try openModel(try project(source()))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"at":0,"reduceMotion":true}"#)
        #expect(r["values"] == .object(["g": .number("1")]), "\(String(describing: r["values"]))")
        let camera = try #require(r["camera"]?.object)
        #expect(camera["shot"] == .string("close") && camera["follows"] == .string("g"))
        #expect(try numbers(camera["view"]) == [154.8, 151.6, 490.3, 306.4])
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows[0].hasPrefix("step grow (2 of 2), height 220: with Reduce Motion, "), "\(rows)")
        #expect(rows.contains("0 camera is on close, framed at g 1: view 490 by 306, with no move"), "\(rows)")
        #expect(rows.contains { $0.hasPrefix("0 grow set g at 1, the end of its change; follows: ") }, "\(rows)")
        #expect(!rows.contains { $0.contains("camera moves") || $0.contains("camera follows") }, "\(rows)")
        // The first step draws and shows without a value: its actions are named as finished.
        let seed = try show(model, #"{"doc":"sprout","step":"seed","problem":{"height":220},"reduceMotion":true}"#)
        #expect(try #require(seed["timeline"]?.string).split(separator: "\n").contains("0 shown finished: soil, seed"))
        // The window is not changed by the option.
        #expect(model.reduceMotion == false && model.player?.reduceMotion == false)
    }

    @Test func theModelsReduceMotionShowsEachStepsStillAndPlaysMotionAgainWhenTurnedOff() throws {
        let model = try openModel(try project(source()))
        #expect(model.reduceMotion == false)
        _ = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220}}"#)
        let player = try #require(model.player)
        let still = player.explainer.still(after: 1)
        #expect(player.phase == .playing(1) && player.scene != still)

        // Turned on while the step plays: its finished picture at once, on the shot's end framing.
        model.setReduceMotion(true)
        #expect(player.reduceMotion && player.phase == .playing(1))
        #expect(player.scene == still)
        // A player made afterwards, for another playback or another step, is still too.
        model.setControl(.skippable)
        #expect(model.player !== player && model.player?.reduceMotion == true)
        _ = try show(model, #"{"doc":"sprout","step":"seed","problem":{"height":220}}"#)
        #expect(model.player?.scene == model.player?.explainer.still(after: 0))

        // Turned off, the same player plays motion again.
        let shown = try #require(model.player)
        model.setReduceMotion(false)
        #expect(model.player === shown && shown.reduceMotion == false)
        _ = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220}}"#)
        let again = try #require(model.player)
        #expect(again.phase == .playing(1) && again.scene != again.explainer.still(after: 1))
    }

    @Test func aNearSquareLayoutInAWidePreviewFillsLessThanSevenTenthsOfTheArea() throws {
        // An 880 by 800 layout shown at 1.78 is scaled to fit inside with margins: 1.1 / 1.78 of the area.
        let model = try openModel(try project(source(size: "[880,800]")))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"ratio":1.78}"#)
        guard case .number(let text)? = r["camera"]?["fills"], let fills = Double(text) else {
            Issue.record("no fills in \(String(describing: r["camera"]))")
            return
        }
        #expect(fills < 0.7 && fills == 0.62, "\(fills)")
        // At the layout's own shape it fills the area.
        let square = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"ratio":1.1}"#)
        #expect(square["camera"]?["fills"] == .number("1"))
    }

    @Test func aLayoutWithoutTheCameraStillSaysHowMuchItFills() throws {
        let model = try openModel(try project(source(camera: "false")))
        let r = try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"image":true,"ratio":1.78}"#)
        let camera = try #require(r["camera"]?.object)
        #expect(camera["view"] == nil && camera["shot"] == nil && camera["scale"] == nil)
        #expect(camera["fills"] == .number("0.9"), "\(String(describing: camera["fills"]))")
        // And no picture, no camera.
        #expect(try show(model, #"{"doc":"sprout","step":"grow","problem":{"height":220},"at":1}"#)["camera"] == nil)
    }
}

/// The timeline of a step that says a line with marks and holds the clock for them: a row for each mark at its
/// estimated time, and each hold and wait naming its mark.
@MainActor
struct MarkTimelineTests {
    /// Step `meet` has `earthIn` wait at 0.5 s for the mark before "Here is our Earth", and `moonIn` wait at
    /// 1.5 s for the one before "here is the Moon"; step `quiet` says the same line with no wait.
    private static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "marks", "title": "Marks", "sourceLocale": "en-US",
          "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
          "elements": {
            "sun": { "kind": "shape", "ellipse": [40, 160, 40, 40], "fill": "text", "start": { "opacity": 0 } },
            "earth": { "kind": "shape", "ellipse": [200, 160, 40, 40], "fill": "text", "start": { "opacity": 0 } },
            "moon": { "kind": "shape", "ellipse": [300, 160, 20, 20], "fill": "text", "start": { "opacity": 0 } }
          },
          "sequence": ["meet", "quiet"],
          "steps": {
            "meet": { "say": "meet", "actions": {
              "sunIn": { "do": "appear", "target": "sun", "dur": 0.5 },
              "earthIn": { "do": "appear", "target": "earth", "at": 0.5, "dur": 0.5, "wait": "@earth" },
              "moonIn": { "do": "appear", "target": "moon", "at": 1.5, "dur": 0.5, "wait": "@moon" }
            } },
            "quiet": { "say": "meet", "actions": { "sunOut": { "do": "fade", "target": "sun", "to": 0.5 } } }
          },
          "wording": { "en-US": { "shared": {}, "plain": {
            "meet": "Here is the Sun. {@earth}Here is our Earth. And {@moon}here is the Moon."
          } } }
        }
        """#

    private func explainer() throws -> DocumentExplainer {
        let r = ExplainerDocument.read(Data(Self.source.utf8))
        let doc = try #require(r.document)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        return try DocumentExplainer(document: doc, problem: ["a": .number(1)])
    }

    @Test func eachMarkHasARowAtItsEstimatedTimeAndEachWaitNamesItsMark() throws {
        let e = try explainer()
        let rows = StepTimeline.make(e, step: 0).text.split(separator: "\n").map(String.init)
        // Four words before the first mark and nine before the second: 0.3 + 4/3 and 0.3 + 9/3 seconds.
        #expect(rows.contains("1.6 mark @earth (estimated)"), "\(rows)")
        #expect(rows.contains("3.3 mark @moon (estimated)"), "\(rows)")
        #expect(rows.contains("0.5-1.6 held for @earth, at earthIn's wait"), "\(rows)")
        #expect(rows.contains("2.6-3.3 held for @moon, at moonIn's wait"), "\(rows)")
        #expect(rows.contains("1.6-2.1 earthIn appear earth, waits for @earth"), "\(rows)")
        #expect(rows.contains("3.3-3.8 moonIn appear moon, waits for @moon; written for 1.5 s, after the hold at earthIn"), "\(rows)")
        // An action before the first wait is not moved by it, and the line is said from the start.
        #expect(rows.contains("0-0.5 sunIn appear sun"), "\(rows)")
        #expect(rows.contains { $0.hasPrefix("0-4.6 line says ") && !$0.contains("@") }, "\(rows)")
    }

    @Test func aStepWithMarksAndNoWaitHasMarkRowsAndNoHold() throws {
        let rows = StepTimeline.make(try explainer(), step: 1).text.split(separator: "\n").map(String.init)
        #expect(rows.contains("1.6 mark @earth (estimated)") && rows.contains("3.3 mark @moon (estimated)"), "\(rows)")
        #expect(!rows.contains { $0.contains("held") || $0.contains("waits for") }, "\(rows)")
    }

    @Test func theTimelinesLengthIsTheTimeThePlayerTakesWithTheStandInVoice() throws {
        let e = try explainer()
        for k in 0..<e.stepCount {
            let player = ExplainerPlayer(explainer: e, voice: EstimatedVoice(), drivesItself: false)
            player.show(step: k)
            var clock = 0.0
            while case .playing = player.phase, clock < 60 {
                player.advance(by: 0.001)
                clock += 0.001
            }
            let length = StepTimeline.make(e, step: k).length
            #expect(abs(length - clock) <= 1.0 / 60, "\(e.resolved.steps[k].name): \(length) s against \(clock) s")
        }
    }
}

/// The timeline and `show` of a tilted shot: where the camera stands in each move, and what the picture
/// shows of its texts and what cannot be seen (section 6.6 of the helper protocol).
@MainActor
struct TiltedShowTests {
    private let source = #"""
    {"format":"chalkscript-explainer","version":"1.0","id":"sky","title":"Sky","sourceLocale":"en-US","requires":["drawing.planes"],"params":{},"samples":[{}],"layouts":{"stage":{"size":[1420,800],"camera":true}},"planes":{"sky":{"origin":[815,815],"at":[295,260],"toward":270,"tilt":90}},"elements":{"grid":{"kind":"line","repeat":5,"from":[-400,"100 * i + 100"],"to":[1900,"100 * i + 100"],"ink":"line","width":2,"z":-5},"earth":{"kind":"shape","ellipse":[758,228,64,64],"fill":"text"},"orbit":{"kind":"shape","points":[{"arc":[790,260,150],"from":270,"to":-90}],"ink":"muted","width":2},"labelEarth":{"kind":"text","at":[790,330],"anchor":"middle","style":"body","text":"label"},"card":{"kind":"shape","rect":[490,450,650,365],"corner":18,"fill":"sheet","ink":"line","width":3,"plane":"sky","z":-1},"disc":{"kind":"shape","ellipse":[615,530,190,190],"fill":"muted","ink":"line","plane":"sky"},"seeLabel":{"kind":"text","at":[710,505],"anchor":"middle","style":"note","text":"label","plane":"sky"}},"parts":{"home":"earth","top":"earth + orbit + labelEarth","sky":"card + disc + seeLabel"},"shots":{"system":{"frame":["top"],"margin":30},"dive":{"frame":["home"],"margin":12,"up":270},"sky":{"frame":["sky"],"margin":15,"plane":"sky","up":270,"tilt":90},"overview":{"frame":["top"],"margin":20,"up":270,"tilt":55}},"opening":"system","sequence":["meet","dive","look","back"],"steps":{"meet":{"say":"line","shot":"system"},"dive":{"say":"line","shot":"dive"},"look":{"say":"line","shot":"sky"},"back":{"say":"line","shot":"overview"}},"wording":{"en-US":{"shared":{"label":{"text":"Earth","visual":true}},"plain":{"line":"Look."}}}}
    """#

    private func project() throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sky-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sky.explainer")
        try Data(source.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    private func show(_ model: StudioModel, _ text: String) throws -> ChalkScriptMCP.JSONValue {
        let reply = model.respond(to: Studio.Method.show, params: try params(text), client: nil)
        return try #require(reply.result, "\(String(describing: reply.errorMessage))")
    }

    private func numbers(_ v: ChalkScriptMCP.JSONValue?) throws -> [Double] {
        try #require(v?.array).compactMap { if case .number(let n) = $0 { Double(n) } else { nil } }
    }

    @Test func aTiltRowSaysWhereTheCameraStandsAtEachEnd() throws {
        let model = try openModel(try project())
        let look = try show(model, #"{"doc":"sky","step":"look"}"#)
        let rows = try #require(look["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows.contains("0-0.9 camera tilts to sky (tilt 0 to 90, facing 270); stands at 790, 260, 120.9 high to 837.6, 260, 182.5 high"), "\(rows)")
        // A move that keeps the tilt is a move, and says the tilt it has.
        let back = try show(model, #"{"doc":"sky","step":"back"}"#)
        let backRows = try #require(back["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(backRows.contains { $0.hasPrefix("0-0.9 camera tilts to overview (tilt 90 to 55, facing 270); stands at 837.6, 260, 182.5 high to ") }, "\(backRows)")
        // A flat shot between flat shots has no such row.
        let dive = try show(model, #"{"doc":"sky","step":"dive"}"#)
        #expect(try #require(dive["timeline"]?.string).contains("stands at") == false)
        let meet = try show(model, #"{"doc":"sky","step":"meet"}"#)
        #expect(try #require(meet["timeline"]?.string).contains("tilt") == false)
        // With Reduce Motion the camera is on the shot, and the row says where it stands.
        let still = try show(model, #"{"doc":"sky","step":"look","reduceMotion":true}"#)
        let stillRows = try #require(still["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(stillRows.contains { $0.hasPrefix("0 camera is on sky: view ") && $0.hasSuffix("with no move; tilt 90, facing 270, stands at 837.6, 260, 182.5 high") }, "\(stillRows)")
    }

    @Test func showReturnsWhereTheCameraStandsAndWhatItShows() throws {
        let model = try openModel(try project())
        let r = try show(model, #"{"doc":"sky","step":"look","image":true}"#)
        let camera = try #require(r["camera"]?.object)
        #expect(camera["shot"] == .string("sky") && camera["plane"] == .string("sky") && camera["tilt"] == .number("90") && camera["up"] == .number("270"))
        #expect(try numbers(camera["eye"]) == [837.6, 260, 182.5], "\(String(describing: camera["eye"]))")
        #expect(try numbers(camera["looksAt"]) == [295, 260, 182.5])
        #expect(camera["lens"] == .number("40"))
        // The texts the picture shows, with the size each is drawn at, and what cannot be seen, with why.
        let texts = try #require(camera["texts"]?.array)
        #expect(texts.contains { $0["id"] == .string("seeLabel") }, "\(texts)")
        let hidden = try #require(camera["hidden"]?["named"]?.array)
        #expect(hidden.contains { $0["id"] == .string("labelEarth") && $0["why"] != nil && $0["dimmed"] != nil }, "\(hidden)")
        // How many are hidden behind a plane or the camera and how many are out of shot, which add up to the count.
        let counts = try #require(camera["hidden"]?.object)
        let (behind, out, all) = (try #require(counts["behind"]?.int), try #require(counts["outOfShot"]?.int), try #require(counts["count"]?.int))
        #expect(behind + out == all && out >= 1, "\(counts)")
        // A shot with no `from` and no backdrop says neither.
        #expect(camera["from"] == nil && camera["backdrop"] == nil)
        // A flat shot has none of these.
        let flat = try show(model, #"{"doc":"sky","step":"meet","image":true}"#)
        let flatCamera = try #require(flat["camera"]?.object)
        #expect(flatCamera["tilt"] == nil && flatCamera["eye"] == nil && flatCamera["texts"] == nil && flatCamera["hidden"] == nil)
        // The eye moves in a straight line during the tilt: the picture at a moment says where it stands then.
        let eyes = try [0.05, 0.45, 0.89].map { t in
            let moment = try show(model, "{\"doc\":\"sky\",\"step\":\"look\",\"image\":true,\"at\":\(t)}")
            return try numbers(moment["camera"]?["eye"])
        }
        #expect(eyes[0].count == 3 && abs(eyes[0][0] - 790) < 5 && abs(eyes[2][0] - 837.6) < 5, "\(eyes)")
        let (first, second) = ((eyes[1][0] - eyes[0][0]) / (eyes[1][2] - eyes[0][2]), (eyes[2][0] - eyes[1][0]) / (eyes[2][2] - eyes[1][2]))
        #expect(abs(first - second) < 0.02 && eyes.allSatisfy { abs($0[1] - 260) < 0.1 }, "the eye keeps to one line: \(eyes)")
    }

    /// The sky document with its `look` step in a shot that has a backdrop of the colour `muted`.
    private func nightProject() throws -> TemporaryProject {
        let night = #""night":{"frame":["sky"],"margin":15,"plane":"sky","up":270,"tilt":90,"from":[900,260],"backdrop":"muted"}"#
        let text = source.replacingOccurrences(of: #""overview":{"#, with: night + #","overview":{"#)
            .replacingOccurrences(of: #""look":{"say":"line","shot":"sky"}"#, with: #""look":{"say":"line","shot":"night"}"#)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("night-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sky.explainer")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    /// The colour of the pixel at (`x`, `y`) of `image`, in 0 to 255.
    private func colour(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
        let cell = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try pixel.withUnsafeMutableBytes { buffer in
            let c = try #require(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(cell, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel.prefix(3).map(Int.init)
    }

    @Test func aBackdropFillsTheWholeAreaOfAPictureAtAnyRatioAndOfAVideoFrame() throws {
        let model = try openModel(try nightProject())
        let palette = ExplainerStyle.standard.palette(dark: false)
        for ratio in [2.6, 0.6, 1.78] {
            let r = try show(model, #"{"doc":"sky","step":"look","image":true,"appearance":"light","ratio":\#(ratio)}"#)
            let data = try #require(r["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) })
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let (w, h) = (image.width, image.height)
            for point in [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3), (w / 2, 2), (2, h / 2), (w - 3, h / 2), (w / 2, h - 3)] {
                let seen = try colour(image, point.0, point.1)
                #expect(near(seen, palette.muted, within: 3), "ratio \(ratio) at \(point): \(seen)")
            }
            // The shot before it has no backdrop, and its bands are the sheet.
            let meet = try show(model, #"{"doc":"sky","step":"meet","image":true,"appearance":"light","ratio":\#(ratio)}"#)
            let bare = try #require(meet["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) }.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(near(try colour(bare, 2, 2), palette.sheet, within: 3))
        }
        // A video frame: the drawing area of a shape other than the frame's is the backdrop's colour, and the margin is the sheet.
        model.select("sky")
        model.previewAppearance = .light
        let exportSource = try #require(model.videoExportSource)
        var settings = VideoExportSettings()
        settings.drawingShape = "Square"
        let plan = try VideoExportPlan(exportSource, settings: settings)
        var clock = VideoExport.Clock(plan)
        // The camera moves into the sky shot and out of it again within a second or so, so the frame is the first
        // in which the backdrop is all but fully in.
        var frames = 0
        while (clock.player.scene.camera?.backdrops.first?.opacity ?? 0) < 0.99, frames < 5000, !clock.advanceFrame() { frames += 1 }
        #expect((clock.player.scene.camera?.backdrops.first?.opacity ?? 0) >= 0.99, "the camera reached the sky shot")
        let frame = try #require(FrameView.image(plan, scene: clock.player.scene, areaUse: clock.player.areaUse, caption: clock.caption))
        let area = plan.drawingArea
        let k = VideoFrame.pixelsPerPoint
        for (x, y) in [(area.minX + 2, area.minY + 2), (area.maxX - 2, area.minY + 2), (area.minX + 2, area.maxY - 2), (area.maxX - 2, area.maxY - 2)] {
            let seen = try colour(frame, Int(x * k), Int(y * k))
            #expect(near(seen, palette.muted, within: 3), "video at \(x), \(y): \(seen)")
        }
        #expect(near(try colour(frame, 4, 4), palette.sheet, within: 3))
    }

    @Test func aShotThatSaysWhereItStandsAndHasABackdropReportsBothAndTheTimelineSaysWhereItStands() throws {
        let model = try openModel(try nightProject())
        let r = try show(model, #"{"doc":"sky","step":"look","image":true}"#)
        let camera = try #require(r["camera"]?.object)
        #expect(try numbers(camera["from"]) == [900, 260], "\(String(describing: camera["from"]))")
        #expect(camera["backdrop"] == .string("muted"))
        #expect(try numbers(camera["eye"]).prefix(2) == [900, 260], "\(String(describing: camera["eye"]))")
        let rows = try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
        #expect(rows.contains { $0.hasPrefix("0-0.9 camera tilts to night (tilt 0 to 90, facing 270); stands at ") && $0.hasSuffix(", above its from 900, 260") }, "\(rows)")
        // The shot without them, in the same document, says neither.
        let meet = try show(model, #"{"doc":"sky","step":"meet","image":true}"#)
        #expect(meet["camera"]?["from"] == nil && meet["camera"]?["backdrop"] == nil)
        let still = try show(model, #"{"doc":"sky","step":"look","reduceMotion":true}"#)
        #expect(try #require(still["timeline"]?.string).contains("with no move; tilt 90, facing 270, stands at 900, 260, ") == true)
        #expect(try #require(still["timeline"]?.string).contains(", above its from 900, 260") == true)
    }

    /// A grid of lines standing behind the camera as it looks west from the ground.
    private func projectWithGridBehind() throws -> TemporaryProject {
        let wall = #""wall":{"kind":"line","repeat":12,"from":["1100 + 40 * i",0],"to":["1100 + 40 * i",800],"ink":"line","width":2,"z":-5},"#
        let text = source.replacingOccurrences(of: #""orbit":{"#, with: wall + #""orbit":{"#)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("grid-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sky.explainer")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    @Test func aGridBehindTheCameraIsOneEntryWithItsCountNotAnEntryForEachLine() throws {
        let model = try openModel(try projectWithGridBehind())
        let r = try show(model, #"{"doc":"sky","step":"look","image":true}"#)
        let hidden = try #require(r["camera"]?["hidden"]?.object)
        let named = try #require(hidden["named"]?.array)
        let walls = try #require(named.first { $0["id"] == .string("wall") }, "\(named)")
        #expect(walls["count"] == .number("12") && walls["why"] == .string("behind the camera"), "\(walls)")
        // The number is of instances, the grid's twelve among them, and what is named is a few.
        let count = try #require(hidden["count"]?.int)
        #expect(count >= 12 && named.count <= 4, "\(hidden)")
        #expect(!named.contains { $0["id"]?.string?.hasPrefix("wall[") == true }, "\(named)")
        // A shot that hides nothing has no `hidden`.
        let flat = try show(model, #"{"doc":"sky","step":"meet","image":true}"#)
        #expect(flat["camera"]?["hidden"] == nil)
    }
}
