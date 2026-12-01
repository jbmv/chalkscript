#if os(macOS)
import Foundation

/// A tool's result as MCP carries it: content blocks, and whether the call failed in a way the
/// agent can correct.
public struct ToolResult: Sendable, Equatable {
    public var content: [JSONValue]
    public var isError: Bool

    public init(content: [JSONValue], isError: Bool = false) {
        self.content = content
        self.isError = isError
    }

    public static func text(_ text: String, isError: Bool = false) -> ToolResult {
        ToolResult(content: [.object(["type": .string("text"), "text": .string(text)])], isError: isError)
    }

    public var json: JSONValue {
        .object(["content": .array(content), "isError": .bool(isError)])
    }
}

/// The helper's tools: their definitions, and how each call becomes one request to the studio and
/// its reply becomes a short text.
public enum HelperTools {
    /// Server instructions, which Claude Code loads at session start even when it defers the tools.
    public static let instructions = """
        Make and edit explainers (.explainer documents) in ChalkScript Studio, which the person \
        has open beside this conversation. To change one: read the part to change by JSON Pointer, \
        not the whole document; edit with a JSON Patch against the hash read (every operation \
        applies or none; the new hash comes back, to use as the next base). Call guide only for \
        what this does not cover.
        """

    /// The tools in the order `tools/list` gives them.
    public static let definitions: [JSONValue] = {
        // The text is fixed, so a failure to parse it is a fault in this file.
        guard case .array(let tools) = try! JSONValue.parse(definitionsText) else { fatalError("tool list") }
        return tools
    }()

    public static var names: [String] { definitions.compactMap { $0["name"]?.string } }

    // Descriptions are kept short because a client sends them with every request; the guide holds
    // the detail and is read on demand.
    static let definitionsText = #"""
    [
    {"name":"list","description":"List the open project's documents, with each one's hash and counts of errors and warnings.",
     "inputSchema":{"type":"object","additionalProperties":false}},
    {"name":"read","description":"Read the part to change, at a JSON Pointer such as /steps/trade, not the whole document. The first line is its hash, which edit takes as its base.",
     "inputSchema":{"type":"object","properties":{"doc":{"type":"string"},"pointer":{"type":"string"}},"required":["doc"],"additionalProperties":false}},
    {"name":"edit","description":"Change a document by JSON Patch against its current hash; all operations apply or none. Returns the new hash and counts, or the refusal; says when the result does not play.",
     "inputSchema":{"type":"object","properties":{"doc":{"type":"string"},"base":{"type":"string"},"ops":{"type":"array","items":{"type":"object"}}},"required":["doc","base","ops"],"additionalProperties":false}},
    {"name":"check","description":"List a document's errors and warnings, one per line, or only those under a JSON Pointer.",
     "inputSchema":{"type":"object","properties":{"doc":{"type":"string"},"pointer":{"type":"string"}},"required":["doc"],"additionalProperties":false}},
    {"name":"show","description":"Play a step in the window: its timeline and what lies at the picture's edge. image: a picture, values, camera; at: seconds; bounds: boxes. reduceMotion. part whatIf, value: What if?'s picture and texts.",
     "inputSchema":{"type":"object","properties":{"doc":{"type":"string"},"step":{"type":"string"},"problem":{"type":"object"},"ratio":{"type":"number","exclusiveMinimum":0},"appearance":{"enum":["light","dark"]},"at":{"type":["number","array"],"minimum":0,"maxItems":9},"image":{"type":"boolean"},"bounds":{"type":["boolean","array"]},"reduceMotion":{"type":"boolean"},"part":{"const":"whatIf"},"value":{"type":"number"}},"required":["doc"],"additionalProperties":false}},
    {"name":"mark","description":"Make marks in a do it with me step, or in What if? (part: whatIf, goal). {tap|stroke|drag: [x,y], path or ten[0]}, {adjust|activate|map|showMe}. fading: a visit. early: during the line. header: reprint opening.",
     "inputSchema":{"type":"object","properties":{"doc":{"type":"string"},"step":{"type":"string"},"marks":{"type":"array","items":{"type":"object"},"minItems":1,"maxItems":24},"problem":{"type":"object"},"fading":{"type":"integer","minimum":1},"early":{"type":"boolean"},"header":{"type":"boolean"},"part":{"const":"whatIf"},"goal":{"type":"integer","minimum":0}},"required":["doc","marks"],"additionalProperties":false}},
    {"name":"create","description":"Make a new explainer from a title and show it. name names it, from copies one. Returns the document to patch; read guide topic new first.",
     "inputSchema":{"type":"object","properties":{"title":{"type":"string"},"name":{"type":"string"},"from":{"type":"string"}},"required":["title"],"additionalProperties":false}},
    {"name":"guide","description":"Read the authoring guide, or its list of topics without one.",
     "inputSchema":{"type":"object","properties":{"topic":{"type":"string"}},"additionalProperties":false}}
    ]
    """#

    /// The most findings `check` and a refused `edit` write out; the rest are counted.
    public static let findingLines = 40

    /// Runs one tool. Returns nil for a name that is not a tool, and for a call that was cancelled,
    /// to which nothing is sent.
    public static func call(_ name: String, arguments: JSONObject, studio: StudioClient,
                            client: Implementation? = nil, cancellation: StudioCancellation? = nil,
                            marks: MarkHeaders = MarkHeaders()) -> ToolResult? {
        guard names.contains(name) else { return nil }
        let request: (method: String, params: JSONObject)
        switch prepare(name, arguments) {
        case .success(let prepared): request = prepared
        case .failure(let problem): return .text(problem.message, isError: true)
        }
        let outcome = studio.call(request.method, params: request.params, client: client, cancellation: cancellation)
        switch outcome {
        case .cancelled: return nil
        case .result(var result):
            if name == "mark" { result = marks.shorten(result, arguments: arguments) }
            return render(name, result) ?? .text(
                "ChalkScript Studio sent a reply the helper cannot read (the result of \(request.method) "
                + "lacks a field it needs).", isError: true)
        default:
            return .text(describe(outcome, studio: studio), isError: true)
        }
    }

    /// What the helper remembers of the `mark` calls it has answered: which opening the last one printed.
    /// A mark call whose document hash, step, problem and visit are those of the previous one repeats the
    /// opening lines it printed then, so the helper prints one line for them (section 6.9 of
    /// `docs/studio/helper-protocol.md`). The state is the helper process's, so that two agents'
    /// helpers do not shorten each other's replies.
    public final class MarkHeaders: @unchecked Sendable {
        private let lock = NSLock()
        private var last: String?

        public init() {}

        /// `result` as the agent is to read it: the opening lines replaced by one line when the studio's
        /// `headerKey` is the previous answered call's and the call did not ask for `header`.
        func shorten(_ result: JSONValue, arguments: JSONObject) -> JSONValue {
            guard var object = result.object, let key = result["headerKey"]?.string, let count = result["headerLines"]?.int,
                  count > 0, let text = result["text"]?.string else { return result }
            let asked = arguments["header"]?.bool == true
            let unchanged = lock.withLock { () -> Bool in
                let same = last == key
                last = key
                return same
            }
            guard unchanged, !asked else { return result }
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard lines.count >= count else { return result }
            let doc = arguments["doc"]?.string ?? "the document"
            let what = arguments["part"] != nil ? "What if? goal \(arguments["goal"]?.int ?? 0)" : "step \(arguments["step"]?.string ?? "the step")"
            lines.replaceSubrange(0..<count, with: ["\(what) of \(doc): the opening lines are unchanged from the previous mark call; header: true prints them"])
            object["text"] = .string(lines.joined(separator: "\n"))
            return .object(object)
        }
    }

    struct ArgumentProblem: Error {
        let message: String
    }

    static func prepare(_ name: String, _ arguments: JSONObject) -> Result<(method: String, params: JSONObject), ArgumentProblem> {
        func string(_ key: String, required: Bool) throws(ArgumentProblem) -> JSONValue? {
            guard let value = arguments[key] else {
                if required { throw ArgumentProblem(message: "The argument \(key) is required.") }
                return nil
            }
            guard case .string(let text) = value else { throw ArgumentProblem(message: "The argument \(key) must be a string.") }
            if required && text.isEmpty { throw ArgumentProblem(message: "The argument \(key) must not be empty.") }
            return value
        }
        func pointer() throws(ArgumentProblem) -> JSONValue? {
            guard let value = try string("pointer", required: false) else { return nil }
            if let text = value.string, !text.isEmpty, !text.hasPrefix("/") {
                throw ArgumentProblem(message: "The pointer must be empty or begin with '/', as in /steps/trade.")
            }
            return value
        }
        do throws(ArgumentProblem) {
            var params = JSONObject()
            switch name {
            case "list":
                return .success((Studio.Method.list, params))
            case "read":
                params["doc"] = try string("doc", required: true)
                params["pointer"] = try pointer() ?? .string("")
                return .success((Studio.Method.read, params))
            case "edit":
                params["doc"] = try string("doc", required: true)
                params["base"] = try string("base", required: true)
                guard let ops = arguments["ops"]?.array else {
                    throw ArgumentProblem(message: "The argument ops is required and must be an array of operations.")
                }
                guard ops.allSatisfy({ $0.object != nil }) else {
                    throw ArgumentProblem(message: "Each operation in ops must be an object.")
                }
                params["ops"] = .array(ops)
                return .success((Studio.Method.patch, params))
            case "check":
                params["doc"] = try string("doc", required: true)
                params["pointer"] = try pointer()
                return .success((Studio.Method.check, params))
            case "mark":
                params["doc"] = try string("doc", required: true)
                if let part = arguments["part"] {
                    guard part.string == "whatIf" else { throw ArgumentProblem(message: "The argument part must be \"whatIf\".") }
                    guard arguments["step"] == nil else { throw ArgumentProblem(message: "The argument step is left out when part is whatIf: What if? is not a step.") }
                    params["part"] = part
                    if let goal = arguments["goal"] {
                        guard let n = goal.int, n >= 0 else { throw ArgumentProblem(message: "The argument goal must be the goal to open, a whole number from 0.") }
                        params["goal"] = goal
                    }
                } else {
                    params["step"] = try string("step", required: true)
                    guard arguments["goal"] == nil else { throw ArgumentProblem(message: "The argument goal goes with part whatIf.") }
                }
                guard let marks = arguments["marks"]?.array, (1...24).contains(marks.count) else {
                    throw ArgumentProblem(message: "The argument marks is required and must list from one to 24 marks, each a tap, stroke, drag, adjust, activate, release or map.")
                }
                guard marks.allSatisfy(Self.isMark) else {
                    throw ArgumentProblem(message: "A mark is {\"tap\": [x, y]} or {\"tap\": \"ten[0]\"}, or {\"stroke\": [[x, y], ...]} or {\"stroke\": \"ten[0]\"} or {\"stroke\": [\"one[1]\", \"one[2]\"]}, in the drawing's units; for a drag, {\"drag\": [[x, y], ...]}, {\"drag\": {\"on\": \"hourHand\", \"to\": 480}}, {\"drag\": {\"from\": [x, y], \"to\": [x, y]}}, {\"release\": true}, {\"adjust\": 2}, {\"activate\": true} or {\"map\": true}; with early, {\"lineEnds\": true} ends the instruction.")
                }
                params["marks"] = .array(marks)
                if let problem = arguments["problem"] {
                    guard problem.object != nil else { throw ArgumentProblem(message: "The argument problem must be an object.") }
                    params["problem"] = problem
                }
                if let fading = arguments["fading"] {
                    guard let n = fading.int, n >= 1 else { throw ArgumentProblem(message: "The argument fading must be a visit, a whole number from 1.") }
                    params["fading"] = fading
                }
                if let early = arguments["early"] {
                    guard early.bool != nil else { throw ArgumentProblem(message: "The argument early must be true or false.") }
                    params["early"] = early
                }
                // Asked of the helper, not the studio: whether the opening lines are printed in full.
                if let header = arguments["header"] {
                    guard header.bool != nil else { throw ArgumentProblem(message: "The argument header must be true or false.") }
                }
                return .success((Studio.Method.mark, params))
            case "create":
                params["title"] = try string("title", required: true)
                params["name"] = try string("name", required: false)
                params["from"] = try string("from", required: false)
                return .success((Studio.Method.create, params))
            case "show":
                params["doc"] = try string("doc", required: true)
                params["step"] = try string("step", required: false)
                if let part = arguments["part"] {
                    guard part.string == "whatIf" else { throw ArgumentProblem(message: "The argument part must be \"whatIf\".") }
                    params["part"] = part
                }
                if let value = arguments["value"] {
                    guard arguments["part"] != nil else { throw ArgumentProblem(message: "The argument value goes with part whatIf.") }
                    guard value.double?.isFinite == true else { throw ArgumentProblem(message: "The argument value must be a number: the bound value to show.") }
                    params["value"] = value
                }
                if let problem = arguments["problem"] {
                    guard problem.object != nil else { throw ArgumentProblem(message: "The argument problem must be an object.") }
                    params["problem"] = problem
                }
                if let ratio = arguments["ratio"] {
                    guard let r = ratio.double, r > 0, r.isFinite else {
                        throw ArgumentProblem(message: "The argument ratio must be a number greater than 0, the area's width over its height.")
                    }
                    params["ratio"] = ratio
                }
                if let appearance = arguments["appearance"] {
                    guard let a = appearance.string, a == "light" || a == "dark" else {
                        throw ArgumentProblem(message: "The argument appearance must be light or dark.")
                    }
                    params["appearance"] = appearance
                }
                if let at = arguments["at"] {
                    if let list = at.array {
                        guard (1...9).contains(list.count), list.allSatisfy({ ($0.double ?? -1) >= 0 && $0.double?.isFinite == true }) else {
                            throw ArgumentProblem(message: "The argument at must list from one to nine moments, each a number of seconds from the step's start, 0 or more.")
                        }
                    } else {
                        guard let t = at.double, t >= 0, t.isFinite else {
                            throw ArgumentProblem(message: "The argument at must be a number of seconds from the step's start, 0 or more, as its timeline gives them.")
                        }
                    }
                    params["at"] = at
                }
                if let bounds = arguments["bounds"] {
                    guard bounds.bool != nil || bounds.array.map({ !$0.isEmpty && $0.allSatisfy { $0.string?.isEmpty == false } }) == true else {
                        throw ArgumentProblem(message: "The argument bounds must be true, or an array of names of parts, elements or instances such as leaf[3].")
                    }
                    params["bounds"] = bounds
                }
                if let image = arguments["image"] {
                    guard image.bool != nil else { throw ArgumentProblem(message: "The argument image must be true or false.") }
                    params["image"] = image
                }
                if let reduceMotion = arguments["reduceMotion"] {
                    guard reduceMotion.bool != nil else { throw ArgumentProblem(message: "The argument reduceMotion must be true or false.") }
                    params["reduceMotion"] = reduceMotion
                }
                return .success((Studio.Method.show, params))
            default:
                params["topic"] = try string("topic", required: false)
                return .success((Studio.Method.guide, params))
            }
        } catch {
            return .failure(error)
        }
    }

    /// Whether `value` has the shape of one mark of the `mark` tool.
    static func isMark(_ value: JSONValue) -> Bool {
        guard let object = value.object, object.members.count == 1, let member = object.members.first else { return false }
        func point(_ v: JSONValue) -> Bool {
            guard let p = v.array, p.count == 2 else { return false }
            return p.allSatisfy { $0.double?.isFinite == true }
        }
        func name(_ v: JSONValue) -> Bool { v.string?.isEmpty == false }
        switch member.key {
        case "drag":
            if let list = member.value.array { return list.count >= 2 && list.allSatisfy(point) }
            return member.value.object.map { !$0.members.isEmpty } ?? false
        case "adjust": return (member.value.int ?? 0) != 0
        case "activate", "release", "lineEnds", "showMe": return member.value.bool == true
        case "map":
            if member.value.bool == true || member.value.object != nil { return true }
            return member.value.array.map { !$0.isEmpty && $0.allSatisfy { $0.double?.isFinite == true } } ?? false
        case "tap": return name(member.value) || point(member.value)
        case "stroke":
            if name(member.value) { return true }
            guard let list = member.value.array, !list.isEmpty else { return false }
            return list.allSatisfy(name) || (list.count >= 2 && list.allSatisfy(point))
        default: return false
        }
    }

    /// The text of a result, or nil when the result lacks what the protocol says it holds.
    static func render(_ name: String, _ result: JSONValue) -> ToolResult? {
        switch name {
        case "list":
            guard let documents = result["documents"]?.array else { return nil }
            let project = result["project"]?.string ?? "the project"
            if documents.isEmpty { return .text("No documents in \(project).") }
            var lines = ["project \(project)"]
            for item in documents {
                guard let summary = DocumentSummary(json: item) else { return nil }
                var line = "\(summary.doc) \(summary.hash) \(counts(summary.errors, summary.warnings))"
                if let title = summary.title { line += " " + JSONValue.string(title).serialized }
                lines.append(line)
            }
            return .text(lines.joined(separator: "\n"))
        case "read":
            guard let hash = result["hash"]?.string, let value = result["value"] else { return nil }
            return .text("hash \(hash)\n\(value.serialized)")
        case "edit":
            guard let applied = result["applied"]?.bool, let hash = result["hash"]?.string else { return nil }
            let findings = (result["findings"]?.array ?? []).compactMap(Finding.init(json:))
            if applied {
                var text = "applied; hash \(hash); \(counts(result["errors"]?.int, result["warnings"]?.int))"
                if result["plays"]?.bool == false {
                    text += "\nThe edit was applied, but the document does not play for a sample; "
                        + (findings.first.map { "the first finding that stops it: \($0.line)" } ?? "check lists what stops it")
                        + "\nThe studio applies an edit whose result reads but does not play, so that it can be repaired in steps."
                }
                return .text(text)
            }
            return .text((["refused; hash \(hash)"] + lines(findings)).joined(separator: "\n"), isError: true)
        case "check":
            guard let hash = result["hash"]?.string, let items = result["findings"]?.array else { return nil }
            let findings = items.compactMap(Finding.init(json:))
            let errors = result["errors"]?.int ?? findings.filter { $0.severity == "error" }.count
            let warnings = result["warnings"]?.int ?? findings.filter { $0.severity == "warning" }.count
            return .text((["hash \(hash); \(counts(errors, warnings))"] + lines(findings)).joined(separator: "\n"))
        case "create":
            guard let doc = result["doc"]?.string, let hash = result["hash"]?.string, let value = result["value"] else { return nil }
            return .text("created \(doc); hash \(hash); \(counts(result["errors"]?.int, result["warnings"]?.int))\n\(value.serialized)")
        case "show":
            guard let step = result["step"]?.string else { return nil }
            var text = "showing \(step)"
            if let index = result["index"]?.int, let count = result["count"]?.int { text += " (\(index) of \(count))" }
            if result["part"]?.string == "whatIf", let name = result["name"]?.string, case .number(let value)? = result["value"] {
                text += " with \(name) at \(value)"
                let range = numbers(result["range"]?.array)
                if range.count == 2, case .number(let snap)? = result["snap"] { text += " (range \(range[0]) to \(range[1]), snapping to \(snap))" }
            }
            let still = result["reduceMotion"]?.bool == true
            if still { text += result["image"] != nil ? "; timeline and picture as Reduce Motion shows the step" : "; timeline as Reduce Motion shows the step" }
            if result["image"] != nil, case .number(let ratio)? = result["ratio"] {
                text += "; the picture is "
                if let moments = result["moments"]?.array {
                    text += "one sheet of \(moments.count) moments, each labelled in seconds of the step, at "
                } else {
                    text += "at "
                    if case .number(let at)? = result["at"] { text += "\(at) s of the step, at " }
                }
                text += "ratio \(ratio)"
                if let layout = result["layout"]?.string { text += " in the layout \(layout)" }
                if let appearance = result["appearance"]?.string { text += ", drawn \(appearance)" }
                if let other = result["notMadeFor"]?.string { text += "; the document is not made for \(other)" }
                if case .number(let drawn)? = result["drawn"] {
                    text += "; \(ratio) is not a shape the document is made for; drawn at \(drawn) inside it"
                }
            }
            if result["image"] != nil, let values = valuesText(result["values"]?.object) { text += "; " + values }
            if result["image"] != nil, let camera = result["camera"]?.object {
                let parts = cameraParts(camera)
                if !parts.isEmpty { text += "; camera " + parts.joined(separator: ", ") }
                if let texts = camera["texts"]?.array, !texts.isEmpty {
                    let each = texts.prefix(12).compactMap { t -> String? in
                        guard let id = t["id"]?.string, case .number(let size)? = t["size"] else { return nil }
                        return "\(id) \(size)"
                    }
                    text += "\ntext sizes drawn: " + each.joined(separator: ", ") + (texts.count > 12 ? ", and \(texts.count - 12) more" : "")
                }
                if let hidden = camera["hidden"]?.object, let count = hidden["count"]?.int {
                    var named = 0
                    let each = (hidden["named"]?.array ?? []).compactMap { h -> String? in
                        guard let id = h["id"]?.string, let why = h["why"]?.string else { return nil }
                        let of = h["count"]?.int
                        named += of ?? 1
                        return (of.map { "\($0) of " } ?? "") + "\(id) \(why)" + (h["dimmed"] != nil ? " (dimmed)" : "")
                    }
                    // Said for every tilted shot, so that silence is never the sign that it was checked: what a plane or the
                    // camera hides, and what is merely out of shot.
                    let outOfShot = hidden["outOfShot"]?.int ?? 0
                    text += "\nnot seen: \(hidden["behind"]?.int ?? count - outOfShot) hidden behind a plane or the camera, \(outOfShot) out of shot"
                    if count > 0 { text += "; " + each.joined(separator: "; ") + (count > named ? "; and \(count - named) more" : "") }
                }
            }
            if result["part"]?.string == "whatIf" {
                let each = (result["texts"]?.array ?? []).compactMap { t -> String? in
                    guard let id = t["id"]?.string, let shown = t["text"]?.string else { return nil }
                    return "\(id) \(JSONValue.string(shown).serialized)"
                }
                text += "\ntexts shown: " + (each.isEmpty ? "none" : each.joined(separator: "; "))
            }
            if let edges = result["edges"]?.array { text += "\n" + edgesText(edges) }
            if let bounds = result["bounds"]?.array { text += "\n" + boundsText(bounds) }
            // Each moment of a sheet, in the order asked.
            for moment in result["moments"]?.array ?? [] {
                guard case .number(let at)? = moment["at"] else { continue }
                var parts: [String] = []
                if let values = valuesText(moment["values"]?.object) { parts.append(values) }
                if let camera = moment["camera"]?.object {
                    let each = cameraParts(camera)
                    if !each.isEmpty { parts.append("camera " + each.joined(separator: ", ")) }
                }
                if let edges = moment["edges"]?.array { parts.append(edgesText(edges)) }
                if let bounds = moment["bounds"]?.array { parts.append(boundsText(bounds)) }
                text += "\nat \(at) s: " + parts.joined(separator: "; ")
            }
            if let timeline = result["timeline"]?.string, !timeline.isEmpty { text += "\n" + timeline }
            var content: [JSONValue] = [.object(["type": .string("text"), "text": .string(text)])]
            if let image = result["image"] {
                guard let data = image["data"]?.string else { return nil }
                content.append(.object(["type": .string("image"), "data": .string(data),
                                        "mimeType": .string(image["mimeType"]?.string ?? "image/png")]))
            }
            return ToolResult(content: content)
        default:
            guard let text = result["text"]?.string else { return nil }
            return .text(text)
        }
    }

    /// The numbers of an array of values, as written.
    private static func numbers(_ values: [JSONValue]?) -> [String] {
        (values ?? []).compactMap { v -> String? in if case .number(let n) = v { return n } else { return nil } }
    }

    /// `values g 0.5`, for the values a step changes; nil when there are none.
    static func valuesText(_ values: JSONObject?) -> String? {
        guard let values, !values.isEmpty else { return nil }
        return "values " + values.members.compactMap { m -> String? in
            if case .number(let n) = m.value { return "\(m.key) \(n)" }
            return nil
        }.joined(separator: ", ")
    }

    /// The parts of a camera's line: the shot, its view, scale and slide, how much of the area the picture fills, and
    /// for a shot seen in space the tilt, where the camera stands and looks, and the lens.
    static func cameraParts(_ camera: JSONObject) -> [String] {
        var parts: [String] = []
        if let shot = camera["shot"]?.string { parts.append(shot + (camera["follows"]?.string.map { " following \($0)" } ?? "")) }
        let view = numbers(camera["view"]?.array)
        if view.count == 4 { parts.append("view \(view[0]) \(view[1]) \(view[2]) by \(view[3])") }
        if case .number(let scale)? = camera["scale"] { parts.append("scale \(scale)") }
        let slid = numbers(camera["slid"]?.array)
        if slid.count == 2 { parts.append("slid \(slid[0]), \(slid[1]) off the middle of its region") }
        if case .number(let fills)? = camera["fills"] { parts.append("fills \(fills) of the area") }
        func point(_ key: String) -> String? {
            let n = numbers(camera[key]?.array)
            return n.count == 3 ? "\(n[0]), \(n[1]), \(n[2]) high" : nil
        }
        if case .number(let tilt)? = camera["tilt"] {
            parts.append("tilt \(tilt)" + (camera["plane"]?.string.map { " on the plane \($0)" } ?? ""))
            if case .number(let up)? = camera["up"] { parts.append("facing \(up)") }
            if let eye = point("eye"), let look = point("looksAt") { parts.append("eye at \(eye), looking at \(look)") }
            if case .number(let lens)? = camera["lens"] { parts.append("lens \(lens)") }
            let from = numbers(camera["from"]?.array)
            if from.count == 2 { parts.append("standing above \(from[0]), \(from[1])") }
            if let backdrop = camera["backdrop"]?.string { parts.append("backdrop \(backdrop)") }
        }
        return parts
    }

    /// What lies at the picture's edge: each instance, the edge and how far inside it, or that nothing does.
    static func edgesText(_ edges: [JSONValue]) -> String {
        guard !edges.isEmpty else { return "nothing is at the picture's edge" }
        let each = edges.prefix(12).compactMap { e -> String? in
            guard let id = e["id"]?.string, let side = e["side"]?.string, case .number(let distance)? = e["distance"] else { return nil }
            return "\(id) \(side) \(distance)"
        }
        return "at the picture's edge, in units inside it, negative where cut: " + each.joined(separator: "; ")
            + (edges.count > 12 ? "; and \(edges.count - 12) more" : "")
    }

    /// The box each instance is drawn in, in the drawing's units.
    static func boundsText(_ bounds: [JSONValue]) -> String {
        guard !bounds.isEmpty else { return "no instance is drawn there" }
        let each = bounds.prefix(60).compactMap { b -> String? in
            let box = numbers(b["box"]?.array)
            guard let id = b["id"]?.string, box.count == 4 else { return nil }
            return "\(id) \(box.joined(separator: " "))"
        }
        return "bounds in the drawing's units, x y width height: " + each.joined(separator: "; ")
            + (bounds.count > 60 ? "; and \(bounds.count - 60) more" : "")
    }

    static func counts(_ errors: Int?, _ warnings: Int?) -> String {
        guard let errors, let warnings else { return "unchecked" }
        if errors == 0 && warnings == 0 { return "ok" }
        var parts: [String] = []
        if errors > 0 { parts.append(errors == 1 ? "1 error" : "\(errors) errors") }
        if warnings > 0 { parts.append(warnings == 1 ? "1 warning" : "\(warnings) warnings") }
        return parts.joined(separator: ", ")
    }

    static func lines(_ findings: [Finding]) -> [String] {
        var out = findings.prefix(findingLines).map(\.line)
        if findings.count > findingLines {
            out.append("and \(findings.count - findingLines) more; check a narrower pointer to see them")
        }
        return out
    }

    /// The tool error for an outcome that is not a result.
    static func describe(_ outcome: StudioOutcome, studio: StudioClient) -> String {
        switch outcome {
        case .notRunning:
            return "ChalkScript Studio is not open. Ask the person to open it, then try again."
        case .notOwned:
            return "The studio's socket belongs to another user, so the helper will not use it."
        case .versionMismatch(let versions):
            let theirs = versions.isEmpty ? "another version" : "version " + versions.map(String.init).joined(separator: ", ")
            return "ChalkScript Studio speaks \(theirs) of the helper protocol and this helper speaks version "
                + "\(Studio.protocolVersion). Ask the person to update the studio and its extension together."
        case .closed(afterRequest: true):
            return "ChalkScript Studio closed before answering, so the call may or may not have taken effect. "
                + "Ask the person whether the studio is still open; read the document before an edit is tried again."
        case .closed(afterRequest: false):
            return "ChalkScript Studio closed the connection before the call was sent. Ask the person whether it is still open."
        case .timedOut:
            return "ChalkScript Studio did not answer within \(studio.callTimeout.components.seconds) seconds."
        case .malformed(let detail):
            return "ChalkScript Studio sent a reply the helper cannot read (\(detail))."
        case .refused(_, let message, _):
            let text = Finding.oneLine(message)
            if text.isEmpty { return "ChalkScript Studio refused the call without saying why." }
            return text.count > 2000 ? String(text.prefix(2000)) + "…" : text
        case .failed(let detail):
            return "The helper could not reach ChalkScript Studio: \(detail)."
        case .result, .cancelled:
            return ""
        }
    }
}

#endif
