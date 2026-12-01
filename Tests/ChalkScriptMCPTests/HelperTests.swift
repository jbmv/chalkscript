import Darwin
import Foundation
import Synchronization
import Testing
@testable import ChalkScriptMCP

/// The helper executable driven over stdio, with a stand-in for the studio on a socket.
@Suite(.timeLimit(.minutes(1)))
struct InitialisationTests {
    @Test func legacyInitializeAgreesTheRequestedRevision() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let reply = helper.request("initialize", [
            "protocolVersion": .string("2025-06-18"), "capabilities": .object([:]),
            "clientInfo": .object(["name": .string("legacy"), "version": .string("1")]),
        ])
        let result = try #require(reply?["result"])
        #expect(result["protocolVersion"] == .string("2025-06-18"))
        #expect(result["capabilities"]?["tools"] != nil)
        #expect(result["serverInfo"]?["name"] == .string("chalkscript-mcp"))
        #expect(result["instructions"]?.string?.contains("ChalkScript Studio") == true)
        #expect(result["resultType"] == nil, "a legacy result has no resultType")
        helper.send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)

        let list = helper.request("tools/list")
        #expect(list?["result"]?["tools"]?.array?.count == 8)
        #expect(list?["result"]?["resultType"] == nil)
    }

    @Test func instructionsAndToolDefinitionsStayUnder3500Characters() {
        let size = JSONValue.string(HelperTools.instructions).serialized.count
            + JSONValue.array(HelperTools.definitions).serialized.count
        #expect(size < 3500, "\(size) characters")
        #expect(HelperTools.instructions.contains("JSON Pointer"))
        #expect(HelperTools.definitions.first { $0["name"]?.string == "read" }?["description"]?.string?
            .contains("not the whole document") == true)
    }

    @Test func legacyInitializeOffersTheNewestLegacyRevisionForAnUnknownOne() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let reply = helper.request("initialize", ["protocolVersion": .string("2099-01-01"), "capabilities": .object([:])])
        #expect(reply?["result"]?["protocolVersion"] == .string("2025-11-25"))
    }

    @Test func modernDiscoverNeedsNoHandshake() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let result = try #require(helper.modern("server/discover")?["result"])
        #expect(result["resultType"] == .string("complete"))
        #expect(result["supportedVersions"] == .array([.string("2026-07-28")]))
        #expect(result["capabilities"]?["tools"] != nil)
        #expect(result["_meta"]?[MCPServer.Key.serverInfo]?["name"] == .string("chalkscript-mcp"))
        #expect(result["instructions"] != nil)

        let list = try #require(helper.modern("tools/list")?["result"])
        #expect(list["resultType"] == .string("complete"))
        #expect(list["tools"]?.array?.compactMap { $0["name"]?.string } == ["list", "read", "edit", "check", "show", "mark", "create", "guide"])
    }

    @Test func modernRequestForAnUnsupportedRevisionIsRefusedWithTheSupportedOnes() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let reply = helper.request("tools/list", ["_meta": .object([
            MCPServer.Key.protocolVersion: .string("1900-01-01"), MCPServer.Key.clientCapabilities: .object([:]),
        ])])
        #expect(reply?["error"]?["code"]?.int == -32022)
        #expect(reply?["error"]?["data"]?["supported"] == .array([.string("2026-07-28")]))
        #expect(reply?["error"]?["data"]?["requested"] == .string("1900-01-01"))
    }

    @Test func modernRequestWithoutCapabilitiesIsInvalid() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let reply = helper.request("tools/list", ["_meta": .object([MCPServer.Key.protocolVersion: .string("2026-07-28")])])
        #expect(reply?["error"]?["code"]?.int == -32602)
    }

    @Test func requestWithNeitherMetadataNorHandshakeIsInvalid() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        #expect(helper.request("tools/list")?["error"]?["code"]?.int == -32602)
        // A ping is answered in either era.
        #expect(helper.request("ping")?["result"] == .object([:]))
    }

    @Test func toolListIsShort() throws {
        // The whole list as a client receives it, measured on the serialised `tools` array.
        let size = JSONValue.array(HelperTools.definitions).serialized.count
        #expect(size < 3_100, "the tool list is \(size) characters")
        for tool in HelperTools.definitions {
            #expect((tool["description"]?.string?.count ?? 0) <= 220)
        }
    }

    @Test func exitsWhenInputCloses() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        helper.closeInput()
        helper.process.waitUntilExit()
        #expect(helper.process.terminationStatus == 0)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ToolCallTests {
    @Test func listGivesEachDocumentOnOneLine() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("list")
        #expect(!call.isError)
        #expect(call.text == """
            project Examples
            subtraction 3f2a9c1b7e04 2 warnings "Two-digit subtraction"
            equal-groups 9ab1c2d3e4f5 unchecked
            """)
        #expect(call.result?["resultType"] == .string("complete"))
        #expect(studio.studio.requests.last?.method == "documents.list")
        #expect(studio.studio.requests.last?.client?.name == "test-client", "the client's name reaches the studio")
    }

    @Test func readForwardsThePointerAndKeepsTheValueAsWritten() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("read", ["doc": .string("subtraction"), "pointer": .string("/steps/trade")])
        #expect(!call.isError)
        #expect(call.text == "hash 3f2a9c1b7e04\n" + #"{"say":"trade","dur":0.10,"actions":{"z":1,"a":2}}"#)
        let request = try #require(studio.studio.requests.last)
        #expect(request.method == "document.read")
        #expect(request.params["pointer"] == .string("/steps/trade"))
        // Without a pointer the whole document is asked for.
        _ = helper.tool("read", ["doc": .string("subtraction")])
        #expect(studio.studio.requests.last?.params["pointer"] == .string(""))
    }

    @Test func editForwardsThePatchAndReportsTheNewHash() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let ops = try JSONValue.parse(#"[{"op":"replace","path":"/steps/trade/hold","value":0.5},{"op":"add","path":"/elements/x","value":{"kind":"text","at":[1,2]}}]"#)
        let call = helper.tool("edit", ["doc": .string("subtraction"), "base": .string(CannedStudio.hash), "ops": ops])
        #expect(!call.isError)
        #expect(call.text == "applied; hash aaaaaaaaaaaa; 1 warning")
        let request = try #require(studio.studio.requests.last)
        #expect(request.method == "document.patch")
        #expect(request.params["ops"] == ops, "the operations arrive as sent, keys in order")
        #expect(request.params["base"] == .string(CannedStudio.hash))
    }

    @Test func anEditThatAppliesButDoesNotPlaySaysSoWithTheFirstFinding() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let ops = try JSONValue.parse(#"[{"op":"replace","path":"/elements/broken","value":{}}]"#)
        let call = helper.tool("edit", ["doc": .string("subtraction"), "base": .string(CannedStudio.hash), "ops": ops])
        #expect(!call.isError, "the edit was applied, so its new hash is the next base")
        #expect(call.text.hasPrefix("applied; hash aaaaaaaaaaaa; 1 error, 1 warning\n"))
        #expect(call.text.contains("does not play"))
        #expect(call.text.contains("error eval /elements/broken/at {a: 2}: A slice past the last dot."))
    }

    @Test func editAgainstAStaleHashIsAToolError() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("edit", ["doc": .string("subtraction"), "base": .string("000000000000"), "ops": .array([])])
        #expect(call.isError)
        #expect(call.text == "refused; hash 3f2a9c1b7e04\nerror patch /: The base is not the document's hash 3f2a9c1b7e04.")
    }

    @Test func checkWritesFindingsAsTheFormatWritesThem() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("check", ["doc": .string("subtraction"), "pointer": .string("/steps")])
        #expect(!call.isError)
        #expect(call.text == """
            hash 3f2a9c1b7e04; 2 errors
            error expr /steps/takeOnes/actions/cross/target @9: unknown name 'bo' (did you mean 'bO'?)
            error eval /steps/takeTens/actions/cross/target {a: 20, b: 11} t=1.5: ten[2] is outside ten (2 instances)
            """)
        #expect(studio.studio.requests.last?.params["pointer"] == .string("/steps"))
    }

    @Test func checkCountsWhatItDoesNotWriteOut() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let lines = helper.tool("check", ["doc": .string("many")]).text.split(separator: "\n")
        #expect(lines.first == "hash 3f2a9c1b7e04; 45 warnings")
        #expect(lines.count == 1 + HelperTools.findingLines + 1)
        #expect(lines.last == "and 5 more; check a narrower pointer to see them")
    }

    @Test func showReturnsAPictureOnlyWhenAsked() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let plain = helper.tool("show", ["doc": .string("subtraction"), "step": .string("trade")])
        #expect(plain.text == "showing trade (3 of 7)")
        #expect(plain.result?["content"]?.array?.count == 1)

        let problem: JSONValue = .object(["a": .int(52), "b": .int(17)])
        let pictured = helper.tool("show", ["doc": .string("subtraction"), "step": .string("trade"),
                                            "problem": problem, "image": .bool(true)])
        let content = try #require(pictured.result?["content"]?.array)
        #expect(content.count == 2)
        #expect(content[1]["type"] == .string("image"))
        #expect(content[1]["mimeType"] == .string("image/png"))
        #expect(studio.studio.requests.last?.params["problem"] == problem)

        let shaped = helper.tool("show", ["doc": .string("subtraction"), "step": .string("trade"),
                                          "ratio": .number("0.6"), "image": .bool(true)])
        #expect(studio.studio.requests.last?.params["ratio"] == .number("0.6"))
        #expect(shaped.text == "showing trade (3 of 7); the picture is at ratio 0.6 in the layout tall")

        let undeclared = helper.tool("show", ["doc": .string("subtraction"), "step": .string("trade"),
                                              "ratio": .number("0.75"), "image": .bool(true)])
        #expect(undeclared.text == "showing trade (3 of 7); the picture is at ratio 0.75 in the layout tall; "
                + "0.75 is not a shape the document is made for; drawn at 0.9 inside it")
    }

    @Test func createForwardsItsArgumentsAndWritesTheNewDocumentAfterItsHash() throws {
        let handler = CreatingStudio()
        let path = temporarySocketPath()
        let listener = StudioListener(path: path, app: Implementation(name: "stand-in", version: "1"), handler: handler)
        try listener.start()
        defer { listener.stop() }
        let helper = try HelperProcess(socket: path)
        let call = helper.tool("create", ["title": .string("Reading the clock"), "from": .string("subtraction")])
        #expect(!call.isError)
        #expect(call.text == "created reading-the-clock; hash cccccccccccc; ok\n"
                + #"{"id":"reading-the-clock","title":"Reading the clock","steps":{}}"#)
        let request = try #require(handler.requests.last)
        #expect(request.method == "document.create")
        #expect(request.params["title"] == .string("Reading the clock"))
        #expect(request.params["from"] == .string("subtraction"))
        #expect(request.params["name"] == nil)
        // The name is passed as given, and a studio's refusal is the tool's error.
        let named = helper.tool("create", ["title": .string("Reading the clock"), "name": .string("Clock")])
        #expect(named.isError)
        #expect(named.text == "The name Clock is not valid.")
        #expect(handler.requests.last?.params["name"] == .string("Clock"))
    }

    @Test func markForwardsItsMarksAndGivesTheStudiosAccount() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([.object(["tap": .string("ten[0]")]), .object(["stroke": .array([.array([.int(1), .int(2)]), .array([.int(3), .int(4)])])])])
        let call = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": marks, "fading": .int(2)])
        #expect(!call.isError)
        #expect(call.text == "mark 1: tap\n  the step is not done")
        let sent = try #require(studio.studio.requests.last)
        #expect(sent.method == "step.mark" && sent.params["marks"] == marks && sent.params["fading"] == .int(2) && sent.params["step"] == .string("trade"))
    }

    @Test func markTakesEarlyAndHeader() throws {
        let schema = try #require(HelperTools.definitions.first { $0["name"]?.string == "mark" }?["inputSchema"]?["properties"]?.object)
        #expect(schema["early"] != nil && schema["header"] != nil)
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([.object(["tap": .string("ten[0]")])])
        let call = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": marks, "early": .bool(true)])
        #expect(!call.isError)
        #expect(studio.studio.requests.last?.params["early"] == .bool(true))
        #expect(studio.studio.requests.last?.params["header"] == nil, "header is the helper's, not the studio's")
        let refused = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": marks, "early": .string("yes")])
        #expect(refused.isError && refused.text == "The argument early must be true or false.")
        let header = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": marks, "header": .int(1)])
        #expect(header.isError && header.text == "The argument header must be true or false.")
    }

    @Test func markForwardsAPartAndAGoalWithoutAStepAndShortensItsOpeningLikeAStepsOpening() throws {
        let schema = try #require(HelperTools.definitions.first { $0["name"]?.string == "mark" }?["inputSchema"])
        #expect(schema["properties"]?["part"] != nil && schema["properties"]?["goal"] != nil && schema["required"] == .array([.string("doc"), .string("marks")]))
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([.object(["drag": .object(["to": .int(39)])]), .object(["showMe": .bool(true)]), .object(["lineEnds": .bool(true)])])
        let arguments: JSONObject = ["doc": .string("subtraction"), "part": .string("whatIf"), "goal": .int(1), "marks": marks, "early": .bool(true)]
        let first = helper.tool("mark", arguments)
        #expect(!first.isError && first.text == "What if? of subtraction, at goal 1\nthe handle is grip\nmark 1: Show me\n  the goal is met", "\(first.text)")
        let sent = try #require(studio.studio.requests.last)
        #expect(sent.method == "step.mark" && sent.params["part"] == .string("whatIf") && sent.params["goal"] == .int(1) && sent.params["step"] == nil)
        #expect(sent.params["marks"] == marks)
        // The same goal repeats its opening in one line, which names the goal; another goal prints it in full.
        #expect(helper.tool("mark", arguments).text == "What if? goal 1 of subtraction: the opening lines are unchanged from the previous mark call; header: true prints them\nmark 1: Show me\n  the goal is met")
        var next = arguments
        next["goal"] = .int(2)
        #expect(helper.tool("mark", next).text.hasPrefix("What if? of subtraction, at goal 2"))
    }

    @Test func aPartTakesNoStepAndAGoalTakesAPart() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([.object(["showMe": .bool(true)])])
        let both = helper.tool("mark", ["doc": .string("subtraction"), "part": .string("whatIf"), "step": .string("trade"), "marks": marks])
        #expect(both.isError && both.text == "The argument step is left out when part is whatIf: What if? is not a step.")
        let other = helper.tool("mark", ["doc": .string("subtraction"), "part": .string("tryOne"), "marks": marks])
        #expect(other.isError && other.text == "The argument part must be \"whatIf\".")
        let goal = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("trade"), "goal": .int(1), "marks": marks])
        #expect(goal.isError && goal.text == "The argument goal goes with part whatIf.")
        let negative = helper.tool("mark", ["doc": .string("subtraction"), "part": .string("whatIf"), "goal": .int(-1), "marks": marks])
        #expect(negative.isError && negative.text == "The argument goal must be the goal to open, a whole number from 0.")
        let bad = helper.tool("mark", ["doc": .string("subtraction"), "part": .string("whatIf"), "marks": .array([.object(["showMe": .bool(false)])])])
        #expect(bad.isError && bad.text == Self.markForms)
        #expect(studio.studio.requests.isEmpty)
    }

    @Test func showForwardsAPartAndAValueAndSaysWhatTheWhatIfShowsThere() throws {
        let schema = try #require(HelperTools.definitions.first { $0["name"]?.string == "show" }?["inputSchema"]?["properties"])
        #expect(schema["part"] != nil && schema["value"] != nil)
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("show", ["doc": .string("subtraction"), "part": .string("whatIf"), "value": .number("30"), "image": .bool(false)])
        #expect(!call.isError)
        let sent = try #require(studio.studio.requests.last)
        #expect(sent.method == "step.show" && sent.params["part"] == .string("whatIf") && sent.params["value"] == .number("30") && sent.params["image"] == .bool(false))
        #expect(call.text == "showing What if? with m at 30 (range 1 to 99, snapping to 1)\ntexts shown: topValue \"30\"; story \"Maya found \\\"30\\\" shells.\"", "\(call.text)")
        let value = helper.tool("show", ["doc": .string("subtraction"), "value": .number("30")])
        #expect(value.isError && value.text == "The argument value goes with part whatIf.")
        let part = helper.tool("show", ["doc": .string("subtraction"), "part": .string("watch")])
        #expect(part.isError && part.text == "The argument part must be \"whatIf\".")
        let text = helper.tool("show", ["doc": .string("subtraction"), "part": .string("whatIf"), "value": .string("30")])
        #expect(text.isError && text.text == "The argument value must be a number: the bound value to show.")
    }

    static let shortHeader = "step opening of subtraction: the opening lines are unchanged from the previous mark call; header: true prints them"

    @Test func aSecondMarkCallOnTheSameOpeningRepliesWithOneLineAndAChangeOrHeaderTrueRepliesInFull() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([.object(["tap": .string("ten[0]")])])
        let full = "step opening of subtraction, on a = 1\nasks for a tap\nmark 1: tap\n  the step is not done"
        let rest = "mark 1: tap\n  the step is not done"
        func call(_ extra: [String: JSONValue] = [:], doc: String = "subtraction", step: String = "opening") -> String {
            var arguments: JSONObject = ["doc": .string(doc), "step": .string(step), "marks": marks]
            for (key, value) in extra { arguments[key] = value }
            return helper.tool("mark", arguments).text
        }
        let opening = "step opening of subtraction, on a = 1\nasks for a tap"
        #expect(call() == full)
        #expect(call() == Self.shortHeader + "\n" + rest)
        #expect(call() == Self.shortHeader + "\n" + rest)
        // The problem, the visit, the step and the document each change what the opening lines are.
        let problem: [String: JSONValue] = ["problem": .object(["a": .int(2)])]
        #expect(call(problem).hasPrefix(opening))
        #expect(call(problem).hasPrefix(Self.shortHeader))
        #expect(call(["fading": .int(2)]).hasPrefix(opening))
        #expect(call(["fading": .int(2)]).hasPrefix(Self.shortHeader))
        #expect(call(step: "opening2").hasPrefix("step opening2 of subtraction, on a = 1\nasks for a tap"))
        #expect(call(step: "opening2").hasPrefix("step opening2 of subtraction: the opening lines are unchanged"))
        #expect(call(doc: "many").hasPrefix("step opening of many, on a = 1\nasks for a tap"))
        #expect(call(doc: "many").hasPrefix("step opening of many: the opening lines are unchanged"))
        // header: true prints them in full, and the call after it is shortened again.
        #expect(call(["header": .bool(true)], doc: "many") == full.replacingOccurrences(of: "of subtraction", with: "of many"))
        #expect(call(["header": .bool(true)]).hasPrefix(opening))
        #expect(call(["header": .bool(false)]).hasPrefix(Self.shortHeader))
        // A call that the studio refused changes nothing.
        #expect(helper.tool("mark", ["doc": .string("nowhere"), "step": .string("opening"), "marks": marks]).isError)
        #expect(call().hasPrefix(Self.shortHeader))
    }

    @Test func aSecondHelperProcessKeepsItsOwnMemoryOfTheOpening() throws {
        let studio = try RunningStudio()
        let first = try HelperProcess(socket: studio.path)
        let second = try HelperProcess(socket: studio.path)
        let arguments: JSONObject = ["doc": .string("subtraction"), "step": .string("opening"), "marks": .array([.object(["tap": .string("ten[0]")])])]
        #expect(first.tool("mark", arguments).text.hasPrefix("step opening of subtraction, on a = 1"))
        #expect(second.tool("mark", arguments).text.hasPrefix("step opening of subtraction, on a = 1"))
        #expect(first.tool("mark", arguments).text.hasPrefix(Self.shortHeader))
    }

    /// What the helper tells an agent a mark is, when the one given is not.
    static let markForms = "A mark is {\"tap\": [x, y]} or {\"tap\": \"ten[0]\"}, or {\"stroke\": [[x, y], ...]} or {\"stroke\": \"ten[0]\"} or {\"stroke\": [\"one[1]\", \"one[2]\"]}, in the drawing's units; "
        + "for a drag, {\"drag\": [[x, y], ...]}, {\"drag\": {\"on\": \"hourHand\", \"to\": 480}}, {\"drag\": {\"from\": [x, y], \"to\": [x, y]}}, {\"release\": true}, {\"adjust\": 2}, {\"activate\": true} or {\"map\": true}; with early, {\"lineEnds\": true} ends the instruction."

    @Test func markForwardsADragAndItsVoiceOverMarksToTheStudio() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let marks: JSONValue = .array([
            .object(["map": .bool(true)]),
            .object(["drag": .object(["on": .string("hourHand"), "to": .int(480), "lift": .number("0.5")])]),
            .object(["drag": .array([.array([.int(440), .int(262)]), .array([.int(500), .int(300)])])]),
            .object(["adjust": .int(-2)]), .object(["activate": .bool(true)]), .object(["release": .bool(true)]),
            .object(["map": .array([.int(0), .int(60)])]),
        ])
        let call = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("hour"), "marks": marks])
        #expect(!call.isError, "\(call.text)")
        #expect(studio.studio.requests.last?.params["marks"] == marks)
    }

    @Test(arguments: [
        #"{"drag": [[1, 2]]}"#, #"{"drag": 5}"#, #"{"drag": {}}"#, #"{"adjust": 0}"#, #"{"adjust": "up"}"#, #"{"activate": false}"#,
        #"{"release": 1}"#, #"{"map": []}"#, #"{"map": ["a"]}"#, #"{"map": false}"#, #"{"drag": [[1, 2], [3, 4]], "map": true}"#,
    ])
    func aMarkThatIsNoneOfTheFormsIsRefusedBeforeItReachesTheStudio(_ mark: String) throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("mark", ["doc": .string("subtraction"), "step": .string("hour"), "marks": .array([try JSONValue.parse(mark)])])
        #expect(call.isError && call.text == Self.markForms)
        #expect(studio.studio.requests.isEmpty)
    }

    @Test func guideIsFetchedFromTheStudio() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        #expect(helper.tool("guide", ["topic": .string("verbs")]).text == "Topics: format, verbs, editing.")
        #expect(studio.studio.requests.last?.method == "guide.read")
        #expect(studio.studio.requests.last?.params["topic"] == .string("verbs"))
    }

    @Test func aStudioRefusalReachesTheAgentAsAToolError() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("read", ["doc": .string("nothing")])
        #expect(call.isError)
        #expect(call.text == "No document named nothing is in the project.")
    }

    @Test func legacyCallsAreForwardedToo() throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        _ = helper.request("initialize", ["protocolVersion": .string("2025-11-25"), "capabilities": .object([:]),
                                          "clientInfo": .object(["name": .string("legacy-client"), "version": .string("2")])])
        let reply = helper.request("tools/call", ["name": .string("guide"), "arguments": .object([:])])
        #expect(reply?["result"]?["content"]?.array?.first?["text"] == .string("Topics: format, verbs, editing."))
        #expect(reply?["result"]?["resultType"] == nil)
        #expect(studio.studio.requests.last?.client?.name == "legacy-client")
    }

    @Test(arguments: [
        ("read", [:] as JSONObject, "The argument doc is required."),
        ("read", ["doc": .int(3)] as JSONObject, "The argument doc must be a string."),
        ("read", ["doc": .string("subtraction"), "pointer": .string("steps")] as JSONObject,
         "The pointer must be empty or begin with '/', as in /steps/trade."),
        ("edit", ["doc": .string("subtraction"), "base": .string("x"), "ops": .object([:])] as JSONObject,
         "The argument ops is required and must be an array of operations."),
        ("edit", ["doc": .string("subtraction"), "base": .string("x"), "ops": .array([.int(1)])] as JSONObject,
         "Each operation in ops must be an object."),
        ("create", [:] as JSONObject, "The argument title is required."),
        ("create", ["title": .string("")] as JSONObject, "The argument title must not be empty."),
        ("create", ["title": .string("A"), "name": .int(1)] as JSONObject, "The argument name must be a string."),
        ("create", ["title": .string("A"), "from": .bool(true)] as JSONObject, "The argument from must be a string."),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade")] as JSONObject,
         "The argument marks is required and must list from one to 24 marks, each a tap, stroke, drag, adjust, activate, release or map."),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": .array([])] as JSONObject,
         "The argument marks is required and must list from one to 24 marks, each a tap, stroke, drag, adjust, activate, release or map."),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": .array([.object(["tap": .int(3)])])] as JSONObject,
         Self.markForms),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": .array([.object(["stroke": .array([.array([.int(1), .int(2)])])])])] as JSONObject,
         Self.markForms),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": .array([.object(["tap": .string("ten[0]"), "stroke": .string("ten[0]")])])] as JSONObject,
         Self.markForms),
        ("mark", ["doc": .string("subtraction"), "marks": .array([.object(["tap": .string("ten[0]")])])] as JSONObject, "The argument step is required."),
        ("mark", ["doc": .string("subtraction"), "step": .string("trade"), "marks": .array([.object(["tap": .string("ten[0]")])]), "fading": .int(0)] as JSONObject,
         "The argument fading must be a visit, a whole number from 1."),
        ("show", ["doc": .string("subtraction"), "image": .string("yes")] as JSONObject, "The argument image must be true or false."),
        ("show", ["doc": .string("subtraction"), "reduceMotion": .string("on")] as JSONObject, "The argument reduceMotion must be true or false."),
        ("show", ["doc": .string("subtraction"), "ratio": .number("0")] as JSONObject,
         "The argument ratio must be a number greater than 0, the area's width over its height."),
        ("show", ["doc": .string("subtraction"), "appearance": .string("sepia")] as JSONObject,
         "The argument appearance must be light or dark."),
        ("show", ["doc": .string("subtraction"), "at": .number("-1")] as JSONObject,
         "The argument at must be a number of seconds from the step's start, 0 or more, as its timeline gives them."),
        ("show", ["doc": .string("subtraction"), "at": .string("2")] as JSONObject,
         "The argument at must be a number of seconds from the step's start, 0 or more, as its timeline gives them."),
    ])
    func badArgumentsAreToolErrorsAndReachNoStudio(_ name: String, _ arguments: JSONObject, _ message: String) throws {
        let studio = try RunningStudio()
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool(name, arguments)
        #expect(call.isError)
        #expect(call.text == message)
        #expect(studio.studio.requests.isEmpty)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct StudioAbsentOrFaultyTests {
    @Test func noSocketMeansTheStudioIsNotOpen() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let call = helper.tool("list")
        #expect(call.isError)
        #expect(call.text == "ChalkScript Studio is not open. Ask the person to open it, then try again.")
    }

    @Test func aSocketLeftByAStudioThatQuitMeansTheStudioIsNotOpen() throws {
        let path = temporarySocketPath()
        close(try StudioSocket.listen(path: path))
        defer { unlink(path) }
        let helper = try HelperProcess(socket: path)
        #expect(helper.tool("read", ["doc": .string("subtraction")]).text.hasPrefix("ChalkScript Studio is not open."))
    }

    @Test func studioClosingMidCallIsAToolError() throws {
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            ScriptedStudio.readRequest(reader)
        }
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("edit", ["doc": .string("subtraction"), "base": .string("x"), "ops": .array([])])
        #expect(call.isError)
        #expect(call.text.hasPrefix("ChalkScript Studio closed before answering"))
        // The helper is still serving.
        #expect(helper.request("ping")?["result"] != nil)
    }

    @Test func studioClosingBeforeHelloIsAToolError() throws {
        let studio = try ScriptedStudio { _, _ in }
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("list")
        #expect(call.isError)
        #expect(call.text.hasPrefix("ChalkScript Studio closed"))
    }

    @Test(arguments: [
        "this is not json",
        #"[1,2,3]"#,
        #"{"jsonrpc":"2.0","id":99,"result":{}}"#,
        #"{"jsonrpc":"2.0","id":2}"#,
        #"{"jsonrpc":"2.0","id":2,"error":{"message":"no code"}}"#,
    ])
    func malformedRepliesFromTheStudioAreToolErrors(_ line: String) throws {
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            ScriptedStudio.readRequest(reader)
            writer.write(line: line)
        }
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("list")
        #expect(call.isError)
        #expect(call.text.hasPrefix("ChalkScript Studio sent a reply the helper cannot read"))
        #expect(helper.request("ping")?["result"] != nil)
    }

    @Test func aResultLackingWhatTheToolNeedsIsAToolError() throws {
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            let id = ScriptedStudio.readRequest(reader) ?? .null
            writer.write(line: StudioListener.result(id: id, .object(["documents": .string("not an array")])))
        }
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("list")
        #expect(call.isError)
        #expect(call.text.contains("lacks a field it needs"))
    }

    @Test func aHelloWithoutTheProtocolIsMalformed() throws {
        let studio = try ScriptedStudio { reader, writer in
            let id = ScriptedStudio.readRequest(reader) ?? .null
            writer.write(line: StudioListener.result(id: id, .object([:])))
        }
        let helper = try HelperProcess(socket: studio.path)
        #expect(helper.tool("list").text.hasPrefix("ChalkScript Studio sent a reply the helper cannot read"))
    }

    @Test func aStudioOfAnotherProtocolVersionIsNamed() throws {
        let studio = try ScriptedStudio { reader, writer in
            let id = ScriptedStudio.readRequest(reader) ?? .null
            writer.write(line: StudioListener.error(id: id, code: Studio.ErrorCode.unsupportedProtocol, message: "No.",
                                                    data: .object(["supported": .array([.int(2)])])))
        }
        let helper = try HelperProcess(socket: studio.path)
        let call = helper.tool("list")
        #expect(call.isError)
        #expect(call.text.hasPrefix("ChalkScript Studio speaks version 2 of the helper protocol"))
    }

    @Test func notificationsFromTheStudioAreIgnored() throws {
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            let id = ScriptedStudio.readRequest(reader) ?? .null
            writer.write(line: #"{"jsonrpc":"2.0","method":"progress","params":{}}"#)
            writer.write(line: StudioListener.result(id: id, .object(["text": .string("guide text")])))
        }
        let helper = try HelperProcess(socket: studio.path)
        #expect(helper.tool("guide").text == "guide text")
    }

    @Test func aStudioThatDoesNotAnswerTimesOut() throws {
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            ScriptedStudio.readRequest(reader)
            _ = reader.next(deadline: .now + .seconds(5))
        }
        let client = StudioClient(socketPath: studio.path, callTimeout: .milliseconds(300))
        let result = try #require(HelperTools.call("list", arguments: [:], studio: client))
        #expect(result.isError)
        #expect(result.content.first?["text"]?.string?.hasPrefix("ChalkScript Studio did not answer within") == true)
    }

    @Test func aCancelledCallIsNotAnsweredAndClosesItsConnection() throws {
        let sawClose = Mutex(false)
        let studio = try ScriptedStudio { reader, writer in
            ScriptedStudio.greet(reader, writer)
            ScriptedStudio.readRequest(reader)
            if reader.next(deadline: .now + .seconds(10)) == .end { sawClose.withLock { $0 = true } }
        }
        let helper = try HelperProcess(socket: studio.path)
        var params: JSONObject = ["name": .string("list"), "arguments": .object([:])]
        params["_meta"] = HelperProcess.modernMeta
        helper.send(.object(["jsonrpc": .string("2.0"), "id": .string("call-1"), "method": .string("tools/call"),
                             "params": .object(params)]))
        Thread.sleep(forTimeInterval: 0.3)
        helper.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":"call-1"}}"#)
        #expect(studio.done.wait(timeout: .now() + 5) == .success)
        #expect(sawClose.withLock { $0 }, "the studio sees the call's connection close")
        // The next message is the ping's reply, not the cancelled call's.
        let reply = helper.request("ping")
        #expect(reply?["result"] != nil)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct MalformedClientInputTests {
    @Test func helperAnswersAndSurvivesMalformedInput() throws {
        let helper = try HelperProcess(socket: temporarySocketPath())
        let cases: [(String, Int?)] = [
            ("not json at all", -32700),
            (#"{"jsonrpc":"2.0","id":1,"method":"tools/list""#, -32700),
            (#"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#, -32600),
            (#""a string""#, -32600),
            (#"{"jsonrpc":"2.0","id":1}"#, -32600),
            (#"{"jsonrpc":"2.0","id":null,"method":"ping"}"#, -32600),
            (#"{"jsonrpc":"2.0","id":{"x":1},"method":"ping"}"#, -32600),
            (#"{"jsonrpc":"1.0","id":1,"method":"ping"}"#, -32600),
            (#"{"jsonrpc":"2.0","id":1,"method":"ping","params":[1]}"#, -32602),
            (#"{"jsonrpc":"2.0","id":1,"method":"no/such","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#, -32601),
            (#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"nope","_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#, -32602),
            (#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list","arguments":[],"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#, -32602),
            (#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#, -32602),
            (String(repeating: "[", count: 50_000), -32700),
            // A response and an unknown notification get no reply.
            (#"{"jsonrpc":"2.0","id":7,"result":{}}"#, nil),
            (#"{"jsonrpc":"2.0","method":"notifications/whatever"}"#, nil),
            (#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":"never-sent"}}"#, nil),
        ]
        for (line, code) in cases {
            helper.send(line)
            if let code {
                let reply = helper.receive()
                #expect(reply?["error"]?["code"]?.int == code, "\(line.prefix(80))")
            }
        }
        // Invalid UTF-8, and a blank line, which is skipped.
        helper.sendRaw([0x7B, 0xFF, 0xFE, 0x7D, 0x0A, 0x0A])
        #expect(helper.receive()?["error"]?["code"]?.int == -32700)
        // After all of it, the helper still answers.
        #expect(helper.request("ping")?["result"] != nil)
        #expect(helper.process.isRunning)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct StudioListenerTests {
    @Test func listenerRefusesAnotherProtocolAndRequestsBeforeHello() throws {
        let studio = try RunningStudio()
        let other = StudioClient(socketPath: studio.path)

        // A request before hello is refused.
        let fd = try StudioSocket.connect(path: studio.path).get()
        defer { close(fd) }
        LineWriter(fd: fd).write(line: #"{"jsonrpc":"2.0","id":1,"method":"documents.list","params":{}}"#)
        guard case .line(let bytes) = LineReader(fd: fd).next(deadline: .now + .seconds(5)) else {
            Issue.record("no reply")
            return
        }
        #expect(try JSONValue.parse(bytes)["error"]?["code"]?.int == Studio.RPCError.invalidRequest)
        #expect(studio.studio.requests.isEmpty)

        // A well-formed call goes through.
        #expect(other.call(Studio.Method.guide) == .result(.object(["text": .string("Topics: format, verbs, editing.")])))

        // A hello naming another protocol is answered with the supported one.
        let fd2 = try StudioSocket.connect(path: studio.path).get()
        defer { close(fd2) }
        LineWriter(fd: fd2).write(line: #"{"jsonrpc":"2.0","id":1,"method":"hello","params":{"protocol":9}}"#)
        guard case .line(let reply) = LineReader(fd: fd2).next(deadline: .now + .seconds(5)) else {
            Issue.record("no reply")
            return
        }
        let error = try JSONValue.parse(reply)["error"]
        #expect(error?["code"]?.int == Studio.ErrorCode.unsupportedProtocol)
        #expect(error?["data"]?["supported"] == .array([.int(1)]))
    }

    @Test func listenerRemovesItsSocketWhenStopped() throws {
        let path = temporarySocketPath()
        let listener = StudioListener(path: path, app: Implementation(name: "x", version: "1"), handler: CannedStudio())
        try listener.start()
        #expect(FileManager.default.fileExists(atPath: path))
        listener.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(StudioClient(socketPath: path).call(Studio.Method.list) == .notRunning)
    }
}

/// A stand-in for the studio that answers `document.create` only: it refuses a name that is not
/// lower case and otherwise reports a document made.
final class CreatingStudio: StudioHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [(method: String, params: JSONObject)] = []

    var requests: [(method: String, params: JSONObject)] { lock.withLock { received } }

    func respond(to method: String, params: JSONObject, client: Implementation?) -> StudioReply {
        lock.withLock { received.append((method, params)) }
        guard method == Studio.Method.create else {
            return .error(code: Studio.RPCError.methodNotFound, message: "No method \(method).")
        }
        if let name = params["name"]?.string, name != name.lowercased() {
            return .error(code: Studio.ErrorCode.failed, message: "The name \(name) is not valid.")
        }
        let value = try! JSONValue.parse(#"{"id":"reading-the-clock","title":"Reading the clock","steps":{}}"#)
        return .result(.object(["doc": .string("reading-the-clock"), "hash": .string("cccccccccccc"),
                                "errors": .int(0), "warnings": .int(0), "value": value]))
    }
}

struct ShowResultTextTests {
    @Test func theTimelineFollowsTheFirstLineAndComesBeforeThePicture() throws {
        let timeline = "step trade (3 of 7), a 52, b 17: 4 s as played; ends of lines estimated\n0-3 line says \"Trade.\""
        let result: JSONValue = .object(["step": .string("trade"), "index": .int(3), "count": .int(7), "timeline": .string(timeline),
                                         "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]),
                                         "ratio": .number("0.6"), "layout": .string("tall")])
        let rendered = try #require(HelperTools.render("show", result))
        #expect(rendered.content.count == 2)
        #expect(rendered.content[0]["text"]?.string == "showing trade (3 of 7); the picture is at ratio 0.6 in the layout tall\n" + timeline)
        #expect(rendered.content[1]["type"] == .string("image"))
        let bare = try #require(HelperTools.render("show", .object(["step": .string("trade")])))
        #expect(bare.content.count == 1)
        #expect(bare.content[0]["text"]?.string == "showing trade")
    }

    @Test func thePicturesAppearanceIsNamedAndSoIsOneTheDocumentIsNotMadeFor() throws {
        var result: JSONObject = ["step": .string("trade"), "index": .int(3), "count": .int(7),
                                  "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]),
                                  "ratio": .number("1.1"), "layout": .string("stage"), "appearance": .string("dark")]
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing trade (3 of 7); the picture is at ratio 1.1 in the layout stage, drawn dark")
        result["notMadeFor"] = .string("light")
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing trade (3 of 7); the picture is at ratio 1.1 in the layout stage, drawn dark; the document is not made for light")
    }

    @Test func theCameraIsNamedAfterTheValuesWithItsViewScaleAndHowMuchOfTheAreaItFills() throws {
        var result: JSONObject = ["step": .string("grow"), "index": .int(2), "count": .int(2),
                                  "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]),
                                  "ratio": .number("1.1"), "layout": .string("stage"), "appearance": .string("light"), "at": .number("2.9"),
                                  "values": .object(["g": .number("0.5709")]),
                                  "camera": .object(["shot": .string("close"), "follows": .string("g"),
                                                     "view": .array([.number("233.8"), .number("250.2"), .number("332.4"), .number("207.8")]),
                                                     "scale": .number("2.41"), "fills": .number("0.69")])]
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing grow (2 of 2); the picture is at 2.9 s of the step, at ratio 1.1 in the layout stage, drawn light; values g 0.5709; "
            + "camera close following g, view 233.8 250.2 332.4 by 207.8, scale 2.41, fills 0.69 of the area")
        // Without the camera, only how much of the area the layout fills; and no picture, no camera.
        result["camera"] = .object(["fills": .number("0.9")])
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string?.hasSuffix("; camera fills 0.9 of the area") == true)
        result["image"] = nil
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string == "showing grow (2 of 2)")
    }

    @Test func aTiltedShotsCameraNamesTheTiltTheEyeWhatItLooksAtAndWhatCannotBeSeen() throws {
        func point(_ x: String, _ y: String, _ z: String) -> JSONValue { .array([.number(x), .number(y), .number(z)]) }
        let result: JSONObject = ["step": .string("look"), "index": .int(3), "count": .int(4),
                                  "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]),
                                  "camera": .object(["shot": .string("sky"), "plane": .string("sky"), "tilt": .number("90"), "up": .number("270"),
                                                     "view": .array([.number("1"), .number("2"), .number("3"), .number("4")]),
                                                     "fills": .number("1"), "eye": point("837.6", "260", "182.5"), "looksAt": point("295", "260", "182.5"),
                                                     "lens": .number("40"),
                                                     "texts": .array([.object(["id": .string("seeLabel"), "size": .number("43.4")])]),
                                                     "from": .array([.number("837.6"), .number("260")]), "backdrop": .string("night"),
                                                     "hidden": .object(["count": .number("22"), "behind": .number("20"), "outOfShot": .number("2"), "named": .array([
                                                         .object(["id": .string("grid"), "count": .number("18"), "why": .string("behind the camera")]),
                                                         .object(["id": .string("labelFar"), "why": .string("behind the plane sky, under card")]),
                                                         .object(["id": .string("earth"), "why": .string("outside the picture"), "dimmed": .number("0.45")])])])])]
        let text = try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
        #expect(text == "showing look (3 of 4); camera sky, view 1 2 3 by 4, fills 1 of the area, tilt 90 on the plane sky, facing 270, "
            + "eye at 837.6, 260, 182.5 high, looking at 295, 260, 182.5 high, lens 40, standing above 837.6, 260, backdrop night\n"
            + "text sizes drawn: seeLabel 43.4\n"
            + "not seen: 20 hidden behind a plane or the camera, 2 out of shot; 18 of grid behind the camera; "
            + "labelFar behind the plane sky, under card; earth outside the picture (dimmed); and 2 more", "\(String(describing: text))")
    }

    @Test func aTiltedShotThatHidesNothingSaysSoAndOneWithoutTheCameraInSpaceSaysNothing() throws {
        var camera: JSONObject = ["shot": .string("sky"), "tilt": .number("90"), "fills": .number("1"),
                                  "hidden": .object(["count": .number("0"), "behind": .number("0"), "outOfShot": .number("0"), "named": .array([])])]
        let result: JSONObject = ["step": .string("look"), "index": .int(1), "count": .int(2),
                                  "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]), "camera": .object(camera)]
        let text = try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
        #expect(text?.hasSuffix("\nnot seen: 0 hidden behind a plane or the camera, 0 out of shot") == true, "\(String(describing: text))")
        camera["hidden"] = nil
        var flat = result
        flat["camera"] = .object(camera)
        #expect(try #require(HelperTools.render("show", .object(flat))).content[0]["text"]?.string?.contains("not seen") == false)
    }

    @Test func aPictureAtAMomentSaysWhichMoment() throws {
        let prepared = try HelperTools.prepare("show", ["doc": .string("clock"), "at": .number("9.8"), "image": .bool(true)]).get()
        #expect(prepared.params["at"] == .number("9.8"))
        #expect(try HelperTools.prepare("show", ["doc": .string("clock"), "at": .number("0")]).get().params["at"] == .number("0"))
        let result: JSONValue = .object(["step": .string("minutes"), "index": .int(10), "count": .int(12),
                                         "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]),
                                         "ratio": .number("1.1"), "layout": .string("stage"), "appearance": .string("light"), "at": .number("9.8")])
        #expect(try #require(HelperTools.render("show", result)).content[0]["text"]?.string
            == "showing minutes (10 of 12); the picture is at 9.8 s of the step, at ratio 1.1 in the layout stage, drawn light")
    }

    @Test func showSendsReduceMotionAndSaysTheTimelineAndPictureAreAsItShowsThem() throws {
        let prepared = try HelperTools.prepare("show", ["doc": .string("sprout"), "reduceMotion": .bool(true)]).get()
        #expect(prepared.params["reduceMotion"] == .bool(true))
        #expect(try HelperTools.prepare("show", ["doc": .string("sprout")]).get().params["reduceMotion"] == nil)
        var result: JSONObject = ["step": .string("grow"), "index": .int(2), "count": .int(2), "reduceMotion": .bool(true),
                                  "timeline": .string("step grow (2 of 2): with Reduce Motion, 4.3 s")]
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing grow (2 of 2); timeline as Reduce Motion shows the step\nstep grow (2 of 2): with Reduce Motion, 4.3 s")
        result["timeline"] = nil
        result["image"] = .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")])
        result["ratio"] = .number("1.1")
        result["values"] = .object(["g": .number("1")])
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing grow (2 of 2); timeline and picture as Reduce Motion shows the step; the picture is at ratio 1.1; values g 1")
    }

    @Test func whatLiesAtThePicturesEdgeIsListedAndNothingIsSaidSo() throws {
        func edge(_ id: String, _ side: String, _ distance: String) -> JSONValue {
            .object(["id": .string(id), "side": .string(side), "distance": .number(distance)])
        }
        var result: JSONObject = ["step": .string("pick"), "index": .int(4), "count": .int(8),
                                  "edges": .array([edge("moonLit[6]", "top", "0"), edge("orbDark[6]", "top", "-5.2")])]
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing pick (4 of 8)\nat the picture's edge, in units inside it, negative where cut: moonLit[6] top 0; orbDark[6] top -5.2")
        result["edges"] = .array([])
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string
            == "showing pick (4 of 8)\nnothing is at the picture's edge")
        // The slide is part of the camera's line.
        result["image"] = .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")])
        result["camera"] = .object(["shot": .string("disc"), "scale": .number("1.5"), "slid": .array([.number("30"), .number("0")]),
                                    "fills": .number("1")])
        #expect(try #require(HelperTools.render("show", .object(result))).content[0]["text"]?.string?.contains(
            "camera disc, scale 1.5, slid 30, 0 off the middle of its region, fills 1 of the area") == true)
    }

    @Test func showSendsSeveralMomentsAndTheBoundsAskedFor() throws {
        let moments = JSONValue.array([.number("0"), .number("1.5"), .number("3")])
        let prepared = try HelperTools.prepare("show", ["doc": .string("sprout"), "at": moments, "bounds": .array([.string("plant")])]).get()
        #expect(prepared.params["at"] == moments && prepared.params["bounds"] == .array([.string("plant")]))
        #expect(try HelperTools.prepare("show", ["doc": .string("sprout"), "bounds": .bool(true)]).get().params["bounds"] == .bool(true))
        for bad: JSONValue in [.array([]), .array((0..<10).map { .number("\($0)") }), .array([.string("1")]), .array([.number("-1")])] {
            let refused = HelperTools.prepare("show", ["doc": .string("sprout"), "at": bad])
            guard case .failure(let problem) = refused else { Issue.record("\(bad) was accepted"); continue }
            #expect(problem.message.hasPrefix("The argument at must list from one to nine moments"), "\(problem.message)")
        }
        for bad: JSONValue in [.string("all"), .array([]), .array([.number("1")]), .array([.string("")])] {
            let refused = HelperTools.prepare("show", ["doc": .string("sprout"), "bounds": bad])
            guard case .failure(let problem) = refused else { Issue.record("\(bad) was accepted"); continue }
            #expect(problem.message.hasPrefix("The argument bounds must be true"), "\(problem.message)")
        }
    }

    @Test func eachMomentOfASheetHasItsLineAndTheBoundsAreListedInTheirUnits() throws {
        func moment(_ at: String, _ g: String, _ edges: [JSONValue], bounds: [JSONValue]? = nil) -> JSONValue {
            var m: JSONObject = ["at": .number(at), "values": .object(["g": .number(g)]), "edges": .array(edges),
                                 "camera": .object(["shot": .string("close"), "scale": .number("2"), "fills": .number("1")])]
            if let bounds { m["bounds"] = .array(bounds) }
            return .object(m)
        }
        let stem: JSONValue = .object(["id": .string("stem"), "box": .array([.number("398"), .number("217"), .number("6"), .number("203")])])
        let result: JSONValue = .object([
            "step": .string("grow"), "index": .int(2), "count": .int(2),
            "image": .object(["data": .string("iVBORw0KGgo="), "mimeType": .string("image/png")]), "ratio": .number("1.1"), "layout": .string("stage"),
            "moments": .array([moment("0", "0", [], bounds: [stem]),
                               moment("2", "0.5", [.object(["id": .string("soil"), "side": .string("bottom"), "distance": .number("6")])])])])
        let text = try #require(HelperTools.render("show", result)).content[0]["text"]?.string
        #expect(text == "showing grow (2 of 2); the picture is one sheet of 2 moments, each labelled in seconds of the step, at ratio 1.1 in the layout stage\n"
            + "at 0 s: values g 0; camera close, scale 2, fills 1 of the area; nothing is at the picture's edge; "
            + "bounds in the drawing's units, x y width height: stem 398 217 6 203\n"
            + "at 2 s: values g 0.5; camera close, scale 2, fills 1 of the area; "
            + "at the picture's edge, in units inside it, negative where cut: soil bottom 6", "\(String(describing: text))")
        // The bounds of a single moment follow the edges, and a list with nothing in it says so.
        let single: JSONValue = .object(["step": .string("grow"), "edges": .array([]), "bounds": .array([stem])])
        #expect(try #require(HelperTools.render("show", single)).content[0]["text"]?.string
            == "showing grow\nnothing is at the picture's edge\nbounds in the drawing's units, x y width height: stem 398 217 6 203")
        let none: JSONValue = .object(["step": .string("grow"), "bounds": .array([])])
        #expect(try #require(HelperTools.render("show", none)).content[0]["text"]?.string == "showing grow\nno instance is drawn there")
    }

    @Test func showSendsTheAppearanceAsked() throws {
        let prepared = try HelperTools.prepare("show", ["doc": .string("subtraction"), "appearance": .string("dark"), "image": .bool(true)]).get()
        #expect(prepared.params["appearance"] == .string("dark"))
        let none = try HelperTools.prepare("show", ["doc": .string("subtraction")]).get()
        #expect(none.params["appearance"] == nil)
    }
}
