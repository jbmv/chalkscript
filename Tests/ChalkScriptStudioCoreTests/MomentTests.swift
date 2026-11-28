import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// Several moments of a step in one `show`, the boxes of what is drawn, and the gap between a mark and the
/// action that waits for it (section 6.6 of the helper protocol).
@MainActor
struct MomentTests {
    /// A sprout that grows during one step, in a layout with the camera.
    private let sprout = #"""
    {"format":"chalkscript-explainer","version":"1.0","id":"sprout","title":"Sprout","sourceLocale":"en-US","requires":["drawing.follow"],"params":{},"samples":[{}],"vars":{"g":0},"layouts":{"stage":{"size":[800,500],"camera":true}},"elements":{"soil":{"kind":"line","from":[100,420],"to":[700,420],"width":3,"ink":"line"},"stem":{"kind":"line","from":[400,420],"to":[400,"420 - 200 * g"],"width":6,"ink":"line"},"leaf":{"kind":"shape","repeat":3,"ellipse":["300 + 80 * i",330,40,20],"fill":"muted"}},"parts":{"plant":"stem + leaf"},"sequence":["grow"],"steps":{"grow":{"say":"line","actions":{"grow":{"do":"set","value":"g","to":1,"dur":4}}}},"wording":{"en-US":{"shared":{},"plain":{"line":"It grows."}}}}
    """#

    private func project(_ text: String, name: String = "sprout") throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("moments-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name).explainer")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    private func call(_ model: StudioModel, _ text: String) throws -> StudioReply {
        model.respond(to: Studio.Method.show, params: try params(text), client: nil)
    }

    private func show(_ model: StudioModel, _ text: String) throws -> ChalkScriptMCP.JSONValue {
        let reply = try call(model, text)
        return try #require(reply.result, "\(String(describing: reply.errorMessage))")
    }

    @Test func sixMomentsAreOnePictureNoLargerThanOneAndSixEntries() throws {
        let model = try openModel(try project(sprout))
        let r = try show(model, #"{"doc":"sprout","image":true,"at":[0.5,1,1.5,2,2.5,3]}"#)
        let moments = try #require(r["moments"]?.array)
        #expect(moments.count == 6)
        #expect(moments.compactMap { m -> Double? in if case .number(let n)? = m["at"] { Double(n) } else { nil } } == [0.5, 1, 1.5, 2, 2.5, 3])
        // Each moment has what a single moment has: the value then, the camera and what is at the edge.
        let g = try moments.map { m -> Double in
            guard case .number(let n)? = m["values"]?["g"], let d = Double(n) else { throw CocoaError(.fileReadCorruptFile) }
            return d
        }
        #expect(g == g.sorted() && g[0] < g[5] && g[5] > 0, "\(g)")
        #expect(moments.allSatisfy { $0["camera"]?["view"]?.array?.count == 4 && $0["edges"]?.array != nil })
        // Each moment is what a call for that moment alone says.
        let alone = try show(model, #"{"doc":"sprout","image":true,"at":2}"#)
        #expect(moments[3]["values"] == alone["values"] && moments[3]["camera"] == alone["camera"] && moments[3]["edges"] == alone["edges"])
        // One picture, no larger than one moment's, and the moments' own values, camera and edges are not repeated at the top.
        let png = try #require(r["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) }.flatMap(Pixels.init(png:)))
        let single = try #require(alone["image"]?["data"]?.string.flatMap { Data(base64Encoded: $0) }.flatMap(Pixels.init(png:)))
        #expect(max(png.width, png.height) <= 480 && max(png.width, png.height) >= 470, "\(png.width) by \(png.height)")
        #expect(max(png.width, png.height) <= max(single.width, single.height))
        #expect(r["at"] == nil && r["values"] == nil && r["camera"] == nil && r["edges"] == nil)
        // Without a picture the moments are still there, with what needs none.
        let plain = try show(model, #"{"doc":"sprout","at":[1,2]}"#)
        #expect(plain["image"] == nil && plain["moments"]?.array?.count == 2 && plain["moments"]?.array?[0]["edges"] != nil)
        #expect(plain["moments"]?.array?[0]["values"] == nil)
    }

    @Test func aSheetOfMomentsHasCellsInColumnsAndRowsWithinTheSideAsked() {
        for (count, columns, rows) in [(1, 1, 1), (2, 2, 1), (3, 3, 1), (4, 2, 2), (6, 3, 2), (9, 3, 3)] {
            for ratio in [0.6, 1.1, 1.8] {
                let c = StepPicture.cells(count: count, ratio: ratio, label: 12, gap: 4)
                #expect(c.columns == columns && c.rows == rows, "\(count)")
                let w = Double(c.columns) * c.width + 4 * Double(c.columns - 1)
                let h = Double(c.rows) * (c.height + 12) + 4 * Double(c.rows - 1)
                #expect(max(w, h) <= 480 && c.width > 0, "\(count) moments at \(ratio): \(w) by \(h)")
            }
        }
    }

    @Test func momentsAreCheckedAgainstTheStepsLengthAndNumbered() throws {
        let model = try openModel(try project(sprout))
        let late = try call(model, #"{"doc":"sprout","at":[1,99]}"#)
        #expect(late.errorCode == Studio.ErrorCode.failed)
        #expect(late.errorMessage?.hasPrefix("at 99 is past the end of the step grow") == true, "\(String(describing: late.errorMessage))")
        for bad in ["[]", "[1,2,3,4,5,6,7,8,9,10]", #"[1,"2"]"#, "[-1]"] {
            let reply = try call(model, #"{"doc":"sprout","at":\#(bad)}"#)
            #expect(reply.errorCode == Studio.RPCError.invalidParams, "\(bad)")
        }
        // A moment at the end of the step is its still, and so is the end of a one-moment list.
        let header = try #require(try show(model, #"{"doc":"sprout"}"#)["timeline"]?.string?.split(separator: "\n").first.map(String.init))
        let length = try #require(header.components(separatedBy: " s as played")[0].split(separator: " ").last)
        let end = try show(model, #"{"doc":"sprout","image":true,"at":[\#(length)]}"#)
        let still = try show(model, #"{"doc":"sprout","image":true}"#)
        #expect(end["moments"]?.array?[0]["values"] == still["values"] && still["values"] != nil, "\(header)")
    }

    @Test func boundsOfAStillListEveryInstanceDrawnAndAskedForAreFiltered() throws {
        let model = try openModel(try project(sprout))
        let r = try show(model, #"{"doc":"sprout","bounds":true}"#)
        #expect(r["image"] == nil)
        let boxes = try #require(r["bounds"]?.array)
        #expect(boxes.compactMap { $0["id"]?.string } == ["leaf[0]", "leaf[1]", "leaf[2]", "soil", "stem"], "\(boxes)")
        func box(_ id: String) -> [Double]? {
            boxes.first { $0["id"]?.string == id }?["box"]?.array?.compactMap { if case .number(let n) = $0 { Double(n) } else { nil } }
        }
        // A line is drawn with half its width on either side, and a shape is as it is, each to a whole unit; the order is the draw order.
        #expect(box("soil") == [99, 419, 603, 3], "\(String(describing: box("soil")))")
        #expect(box("leaf[1]") == [380, 330, 40, 20], "\(String(describing: box("leaf[1]")))")
        // The stem has grown by the end.
        let stem = try #require(box("stem"))
        #expect(stem[1] == 217 && stem[3] > 200, "\(stem)")
        // By a part, an element, an instance or several, and at a moment.
        func ids(_ text: String) throws -> [String] {
            try #require(try show(model, text)["bounds"]?.array).compactMap { $0["id"]?.string }
        }
        #expect(try ids(#"{"doc":"sprout","bounds":["plant"]}"#) == ["leaf[0]", "leaf[1]", "leaf[2]", "stem"])
        #expect(try ids(#"{"doc":"sprout","bounds":["leaf"]}"#) == ["leaf[0]", "leaf[1]", "leaf[2]"])
        #expect(try ids(#"{"doc":"sprout","bounds":["leaf[2]","soil"]}"#) == ["leaf[2]", "soil"])
        let early = try show(model, #"{"doc":"sprout","bounds":["stem"],"at":0}"#)
        let first = try #require(early["bounds"]?.array?.first?["box"]?.array?.compactMap { if case .number(let n) = $0 { Double(n) } else { nil } })
        #expect(first[3] < 20, "\(first)")
        // One entry for each moment of several.
        let many = try show(model, #"{"doc":"sprout","bounds":["stem"],"at":[0,2,4]}"#)
        let heights = try #require(many["moments"]?.array).map { m -> Double in
            guard case .number(let h)? = m["bounds"]?.array?.first?["box"]?.array?[3], let d = Double(h) else { return -1 }
            return d
        }
        #expect(heights == heights.sorted() && heights[0] < heights[2], "\(heights)")
        // A name that is nothing is refused with the name.
        let refused = try call(model, #"{"doc":"sprout","bounds":["roots"]}"#)
        #expect(refused.errorCode == Studio.RPCError.invalidParams && refused.errorMessage?.contains("roots") == true)
        #expect(try call(model, #"{"doc":"sprout","bounds":"all"}"#).errorCode == Studio.RPCError.invalidParams)
    }

    // MARK: the gap after a mark

    /// A line with two marks, and the actions of a step; the voice reaches @first 0.3 s in and @second at 2 s.
    private func marks(camera: Bool, actions: String) -> String {
        #"""
        {"format":"chalkscript-explainer","version":"1.0","id":"marks","title":"Marks","sourceLocale":"en-US","params":{},"samples":[{}],"layouts":{"stage":{"size":[800,500],"camera":\#(camera)}},"elements":{"sun":{"kind":"shape","ellipse":[100,100,60,60],"fill":"text","start":{"opacity":0}},"moon":{"kind":"shape","ellipse":[300,100,40,40],"fill":"text","start":{"opacity":0}},"star":{"kind":"shape","ellipse":[500,100,20,20],"fill":"text","start":{"opacity":0}}},"parts":{"near":"moon"},"shots":{"near":{"frame":["near"],"margin":40}},"sequence":["meet"],"steps":{"meet":{"say":"meet","actions":\#(actions)}},"wording":{"en-US":{"shared":{},"plain":{"meet":"{@first}Here is the Sun. And {@second}here is a star."}}}}
        """#
    }

    private func rows(_ text: String) throws -> [String] {
        let model = try openModel(try project(text, name: "marks"))
        let r = try show(model, #"{"doc":"marks"}"#)
        return try #require(r["timeline"]?.string).split(separator: "\n").map(String.init)
    }

    private let chained = #"{"sunIn":{"do":"appear","target":"sun","dur":3},"moonIn":{"do":"appear","target":"moon","at":"end(sunIn)","wait":"@first"},"look":{"do":"frame","shot":"near","at":"end(moonIn)","wait":"@first"},"starIn":{"do":"appear","target":"star","at":"end(look)","wait":"@second"}}"#

    @Test func theRowOfAnActionThatWaitsForAMarkEndsWithTheMarkAndHowLongAfterItItStarts() throws {
        let rows = try rows(marks(camera: true, actions: chained))
        // The voice reaches @first at 0.3 s and @second at 2 s; each action is chained after one that ends later.
        #expect(rows.contains("0.3 mark @first (estimated)") && rows.contains("2 mark @second (estimated)"), "\(rows)")
        #expect(rows.contains("3-3.3 moonIn appear moon, waits for @first, 2.7 s after it"), "\(rows)")
        // A `frame` says it waits too, and the camera's move is its row's span.
        #expect(rows.contains("3.3-4.2 camera moves to near (look), waits for @first, 3 s after it"), "\(rows)")
        #expect(rows.contains("4.2-4.5 starIn appear star, waits for @second, 2.2 s after it"), "\(rows)")
    }

    @Test func anActionThatStartsWhereItsMarkIsReachedHasNoGap() throws {
        let rows = try rows(marks(camera: true, actions: #"{"starIn":{"do":"appear","target":"star","wait":"@second"}}"#))
        let star = try #require(rows.first { $0.contains(" starIn appear ") })
        #expect(star.hasSuffix(" starIn appear star, waits for @second"), "\(rows)")
    }

    @Test func aFrameInALayoutWithoutTheCameraStillSaysWhatItWaitsFor() throws {
        let rows = try rows(marks(camera: false, actions: #"{"sunIn":{"do":"appear","target":"sun","dur":3},"look":{"do":"frame","shot":"near","at":"end(sunIn)","wait":"@first"}}"#))
        let look = try #require(rows.first { $0.contains(" look frame ") })
        #expect(look.hasSuffix("this layout has no camera, so nothing moves, waits for @first, 2.7 s after it"), "\(look)")
    }
}
