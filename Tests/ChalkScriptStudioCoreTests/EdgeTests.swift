import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// The picture's edge (EXP-18): the margin round the drawing's extent, the warning for an instance at an
/// edge, and what `show` returns of it.
@MainActor
struct EdgeTests {
    private func source(elements: String, shots: String = "{}", steps: String = #"{"look":{"say":"line"}}"#) -> String {
        #"""
        {"format":"chalkscript-explainer","version":"1.0","id":"edge","title":"Edge","sourceLocale":"en-US","params":{},"samples":[{}],"layouts":{"stage":{"size":[800,500],"camera":true}},"elements":\#(elements),"shots":\#(shots),"sequence":["look"],"steps":\#(steps),"wording":{"en-US":{"shared":{},"plain":{"line":"Look."}}}}
        """#
    }

    private func explainer(_ text: String) throws -> DocumentExplainer {
        let reading = ExplainerDocument.read(Data(text.utf8))
        let document = try #require(reading.document, "\(reading.findings)")
        return try DocumentExplainer(document: document, problem: [:])
    }

    private func view(_ e: DocumentExplainer, step: Int = 0) throws -> CGRect {
        try #require(e.cameraReport(step: step, at: .infinity, areaRatio: 1.6).view)
    }

    private let ball = #""ball":{"kind":"shape","ellipse":[350,100,100,100],"fill":"text"}"#
    private let ground = #""ground":{"kind":"shape","rect":[100,250,600,200],"fill":"muted"}"#

    private func shot(top: Double, margin: String = #","margin":0"#) -> String {
        #"{"tight":{"region":[0,\#(Canonical.number(top)),800,500]\#(margin)}}"#
    }

    private let tight = #"{"look":{"say":"line","shot":"tight"}}"#

    // MARK: the margin

    @Test func aStepThatFramesTheExtentIsFramedByTheStylesMarginOutsideIt() throws {
        let e = try explainer(source(elements: #"{"bar":{"kind":"shape","rect":[100,200,600,100],"fill":"muted"}}"#))
        let v = try view(e)
        // The extent is 600 wide and wider than the viewport's shape, so the margin sets the width.
        #expect(v.minX == 88 && v.width == 624 && v.midY == 250, "\(v)")
        // A shot with no region takes the margin it names.
        let named = source(
            elements: #"{"bar":{"kind":"shape","rect":[100,200,600,100],"fill":"muted"}}"#, shots: #"{"all":{"margin":30}}"#,
            steps: #"{"look":{"say":"line","shot":"all"}}"#)
        #expect(try view(try explainer(named)).width == 660)
        // A shot with a region and the margin 0 is flush, as it was.
        let flush = source(
            elements: #"{"bar":{"kind":"shape","rect":[100,200,600,100],"fill":"muted"}}"#, shots: #"{"all":{"region":[100,200,600,100],"margin":0}}"#,
            steps: #"{"look":{"say":"line","shot":"all"}}"#)
        #expect(try view(try explainer(flush)).width == 600)
    }

    @Test func aTurnedShotWithNoRegionIsFramedByTheMarginToo() throws {
        let bar = #"{"bar":{"kind":"shape","rect":[100,200,600,100],"fill":"muted"}}"#
        func width(_ margin: String) throws -> CGFloat {
            let shots = #"{"round":{"up":180\#(margin)}}"#
            return try view(try explainer(source(elements: bar, shots: shots, steps: #"{"look":{"say":"line","shot":"round"}}"#))).width
        }
        #expect(try width(#","margin":0"#) == 600)
        #expect(try width("") == 624)
    }

    // MARK: the warning

    @Test func anInstanceAtTheEdgeOfAShotOfMarginZeroIsWarnedAbout() throws {
        let e = try explainer(source(elements: "{\(ball),\(ground)}", shots: shot(top: 100), steps: tight))
        let found = e.edgeFindings()
        #expect(found.count == 1 && found[0].severity == .warning && found[0].code == .camera, "\(found)")
        #expect(found[0].path == "/steps/look" && found[0].time == nil)
        #expect(found[0].message.hasPrefix("step look: ball touches the top of the picture in the still;"), "\(found[0].message)")
        // With the style's margin it is clear of the edge.
        let clear = try explainer(source(elements: "{\(ball),\(ground)}", shots: shot(top: 100, margin: ""), steps: tight))
        #expect(clear.edgeFindings().isEmpty)
        // The studio's check lists it with the document's other findings.
        let text = source(elements: "{\(ball),\(ground)}", shots: shot(top: 100), steps: tight)
        let checked = DocumentCheck.findings(of: ExplainerDocument.read(Data(text.utf8)))
        #expect(checked.warnings.contains { $0.code == .camera && $0.path == "/steps/look" }, "\(checked)")
    }

    @Test func anInstanceCutByASliverIsWarnedAboutAndOneCutByLessIsNot() throws {
        // The edge cuts the ball by 4 units of its 100, and by 1.
        let cut = try explainer(source(elements: "{\(ball),\(ground)}", shots: shot(top: 104), steps: tight)).edgeFindings()
        #expect(cut.count == 1 && cut[0].message.contains("ball is cut by 4 units at the top of the picture in the still"), "\(cut)")
        let less = try explainer(source(elements: "{\(ball),\(ground)}", shots: shot(top: 101), steps: tight)).edgeFindings()
        #expect(less.isEmpty, "\(less)")
        // An instance the edge cuts in half is entering or leaving the picture, not a mistake.
        let half = try explainer(source(elements: "{\(ball),\(ground)}", shots: shot(top: 160), steps: tight)).edgeFindings()
        #expect(half.isEmpty, "\(half)")
    }

    @Test func aDimmedInstanceAtTheEdgeIsNotWarnedAbout() throws {
        // The ball is at the top of the view and the strip at its bottom. With a region as large as the view they are
        // in focus; with one 300 tall, in a view grown to 500, each is out of focus and dimmed.
        let strip = #""strip":{"kind":"shape","rect":[0,520,800,80],"fill":"muted"}"#
        let elements = "{\(ball),\(ground),\(strip)}"
        func edges(_ region: String) throws -> (view: CGRect?, edges: [PictureEdge]?, findings: Int) {
            let shots = #"{"cut":{"region":\#(region),"margin":0}}"#
            let e = try explainer(source(elements: elements, shots: shots, steps: #"{"look":{"say":"line","shot":"cut"}}"#))
            return (e.cameraReport(step: 0, at: .infinity, areaRatio: 1.6).view, e.pictureEdges(step: 0, at: .infinity), e.edgeFindings().count)
        }
        let focused = try edges("[0,100,800,500]")
        #expect(focused.edges?.map(\.id) == ["ball", "strip"] && focused.findings == 1, "\(focused)")
        let dimmed = try edges("[0,200,800,300]")
        #expect(dimmed.view?.minY == 100 && dimmed.edges?.isEmpty == true && dimmed.findings == 0, "\(dimmed)")
    }

    @Test func anInstanceEnteringWithRiseIsNotWarnedAboutWhileItMoves() throws {
        let late = #"{"late":{"kind":"shape","rect":[300,380,200,60],"fill":"text","start":{"opacity":0}},\#(ground)}"#
        let steps = #"{"look":{"say":"line","actions":{"in":{"do":"appear","target":"late","rise":300,"dur":1}}}}"#
        let e = try explainer(source(elements: late, steps: steps))
        // Midway it is still well below its place, and its box crosses the picture's edge.
        let moving = try #require(e.scene(step: 0, at: 0.5).elements.first { $0.id == "late" })
        #expect(moving.transform.ty > 50, "\(moving.transform)")
        #expect(e.pictureEdges(step: 0, at: 0.5)?.isEmpty == true)
        #expect(e.edgeFindings().isEmpty)
    }

    @Test func theExamplesGainNoWarning() throws {
        for file in examples {
            let found = DocumentCheck.findings(of: ExplainerDocument.read(contentsOf: file))
            #expect(!found.contains { $0.code == .camera }, "\(file.lastPathComponent): \(found)")
        }
    }

    // MARK: show

    private func project(_ text: String) throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("edge-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("edge.explainer")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    private func show(_ model: StudioModel, _ text: String) throws -> ChalkScriptMCP.JSONValue {
        let reply = model.respond(to: Studio.Method.show, params: try params(text), client: nil)
        return try #require(reply.result, "\(String(describing: reply.errorMessage))")
    }

    @Test func showReturnsTheInstancesAtTheEdgeWithOrWithoutAPicture() throws {
        let model = try openModel(try project(source(elements: "{\(ball),\(ground)}", shots: shot(top: 100), steps: tight)))
        let edge = ChalkScriptMCP.JSONValue.object(["id": .string("ball"), "side": .string("top"), "distance": .number("0")])
        // An agent asks whether anything touches the edge and needs no picture to be told.
        let plain = try show(model, #"{"doc":"edge"}"#)
        #expect(plain["image"] == nil && plain["edges"] == .array([edge]), "\(String(describing: plain["edges"]))")
        let pictured = try show(model, #"{"doc":"edge","image":true}"#)
        #expect(pictured["edges"] == .array([edge]))
        // With the margin nothing is at the edge, and the reply says so with an empty list.
        let clear = try openModel(try project(source(elements: "{\(ball),\(ground)}", shots: shot(top: 100, margin: ""), steps: tight)))
        #expect(try show(clear, #"{"doc":"edge"}"#)["edges"] == .array([]))
        // A layout with no camera has no edge to report.
        let flat = source(elements: "{\(ball),\(ground)}").replacingOccurrences(of: #""camera":true"#, with: #""camera":false"#)
        #expect(try show(try openModel(try project(flat)), #"{"doc":"edge"}"#)["edges"] == nil)
    }

    @Test func showSaysHowFarTheCameraSlidTheViewOffTheMiddleOfAShot() throws {
        // The shot's region is the disc and 100 round it, centred at 440; the picture may not show paper left of
        // the drawing, which starts at 214, so the view's middle is 30 to the right of the region's.
        let elements = #"{"disc":{"kind":"shape","ellipse":[380,190,120,120],"fill":"text"},"base":{"kind":"shape","rect":[214,420,600,40],"fill":"muted"}}"#
        let text = source(
            elements: elements, shots: #"{"disc":{"frame":["disc"],"margin":100}}"#, steps: #"{"look":{"say":"line","shot":"disc"}}"#)
            .replacingOccurrences(of: #""shots":"#, with: #""parts":{"disc":"disc"},"shots":"#)
        let model = try openModel(try project(text))
        let r = try show(model, #"{"doc":"edge","image":true}"#)
        #expect(r["camera"]?["slid"] == .array([.number("30"), .number("0")]), "\(String(describing: r["camera"]))")
        // A shot that was not slid has none.
        let still = try openModel(try project(source(elements: "{\(ball),\(ground)}", shots: shot(top: 100), steps: tight)))
        #expect(try show(still, #"{"doc":"edge","image":true}"#)["camera"]?["slid"] == nil)
    }
}
