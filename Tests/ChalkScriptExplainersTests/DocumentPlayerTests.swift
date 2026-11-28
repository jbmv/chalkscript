import CoreGraphics
import Foundation
import class SwiftUI.ImageRenderer
import protocol SwiftUI.View
import Testing
@testable import ChalkScript
@testable import ChalkScriptExplainers

/// Documents played as explainers (EXP-19): the two examples play in the engine's player and
/// view; equal groups, which has no Swift template, passes the checks the templates do (EXP-5,
/// EXP-6, EXP-17); every verb it uses is drawn with its start, motion and end; and what the player
/// does not draw is refused by name.
@MainActor
struct DocumentPlayerTests {
    static let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/format/examples")

    static func read(_ name: String) -> ExplainerDocument {
        ExplainerDocument.read(contentsOf: examples.appendingPathComponent(name)).document!
    }

    static let equalGroups = read("equal-groups.explainer")

    /// The learner's playback and the parent's.
    static let playbacks: [(String, DocumentPlayback)] = [
        ("everyday", DocumentPlayback(control: .paced, counts: .spoken)),
        ("formal", DocumentPlayback(control: .skippable, counts: .shown, countPace: 0.4)),
    ]

    static func groups(_ a: Int, _ b: Int, wording: String = "everyday", playback: DocumentPlayback = DocumentPlayback()) throws -> DocumentExplainer {
        try DocumentExplainer(document: equalGroups, problem: ["a": .number(Double(a)), "b": .number(Double(b))], wording: wording, playback: playback)
    }

    /// Every sample of equal groups, in both playbacks.
    static func everyGroups() throws -> [DocumentExplainer] {
        var out: [DocumentExplainer] = []
        for s in equalGroups.samples {
            for (w, p) in playbacks {
                out.append(try DocumentExplainer(document: equalGroups, problem: s, wording: w, playback: p))
            }
        }
        return out
    }

    /// The pictures of `e`: before the first step, each step's still, and `n` moments of each step.
    static func pictures(_ e: any Explainer, moments n: Int = 8) -> [Scene] {
        var out = (-1..<e.stepCount).map { e.still(after: $0) }
        for k in 0..<e.stepCount {
            let d = e.script(for: k).duration
            out += (0...n).map { e.scene(step: k, at: d * Double($0) / Double(n)) }
        }
        return out
    }

    static func equation(_ s: Scene) -> String? {
        guard case let .equation(line)? = s.element("equation")?.kind else { return nil }
        return line.text
    }

    static func total(_ s: Scene) -> String? {
        guard let e = s.element("total"), e.isVisible, case let .total(text, _, _) = e.kind else { return nil }
        return text
    }

    // MARK: the engine's player and view

    /// Every sample plays through `ExplainerPlayer` step by step, says its counts in order when
    /// they are spoken and none when they are shown, and ends on the answer.
    @Test func everySampleOfEqualGroupsPlaysInThePlayer() throws {
        for e in try Self.everyGroups() {
            guard case let .number(a) = e.problem["a"], case let .number(b) = e.problem["b"] else { continue }
            let p = Int(a * b)
            let voice = RecordingVoice()
            let player = ExplainerPlayer(explainer: e, voice: voice, drivesItself: false)
            #expect(player.caption == e.intro)
            for k in 0..<e.stepCount {
                player.primary()
                #expect(player.phase == .playing(k))
                player.playToPause(voice)
                #expect(player.phase == .paused(k))
            }
            let counts = voice.said.filter { $0.key == "tick" }.map(\.display)
            let expected = e.playback.counts == .spoken ? (1...Int(a)).map { String($0 * Int(b)) } : []
            #expect(counts == expected, "\(e.problem)")
            #expect(voice.said.last?.display.contains("is \(p)") == true, "\(voice.said.last?.display ?? "-")")
            let end = e.still(after: e.stepCount - 1)
            #expect(Self.equation(end) == "\(Int(a)) × \(Int(b)) = \(p)")
            #expect(Self.total(end) == String(p))
            #expect(Self.equation(e.still(after: -1)) == "\(Int(a)) × \(Int(b)) = ?")
            // The skippable playback is the parent's: Next finishes a step that plays (EXP-9).
            #expect(e.version == (e.playback.control == .skippable ? .parent : .child))
        }
    }

    /// The subtraction document plays in the player as the template does: the same lines, said
    /// in the same order. (The fixture's wording has no singular, so no problem here says "1 ten".)
    @Test func theSubtractionDocumentSaysWhatTheTemplateSays() throws {
        for (a, b) in [(54, 26), (83, 25), (91, 9), (50, 20), (99, 99)] {
            let d = try DocumentExplainer(
                document: SubtractionDocumentTests.document, problem: ["a": .number(Double(a)), "b": .number(Double(b))], wording: "everyday")
            let e = Fixture.explainer(a, b)
            func said(_ x: any Explainer) -> [String] {
                let voice = RecordingVoice()
                let player = ExplainerPlayer(explainer: x, voice: voice, drivesItself: false)
                for _ in 0..<x.stepCount {
                    player.primary()
                    player.playToPause(voice)
                }
                return voice.said.map(\.display)
            }
            #expect(said(d) == said(e), "\(a) − \(b)")
        }
    }

    /// The player lays a document out for its drawing area (EXP-17): a tall area takes the
    /// subtraction document's tall layout, with its camera (EXP-18), and the view draws it.
    @Test func theViewDrawsADocumentLaidOutForItsArea() throws {
        let d = try DocumentExplainer(document: SubtractionDocumentTests.document, problem: ["a": .number(54), "b": .number(26)])
        let player = ExplainerPlayer(explainer: d, voice: SilentVoice(), drivesItself: false)
        #expect(player.scene.camera == nil && player.scene.size == Scene.stage)
        player.layOut(for: SubtractionDocumentTests.tall)
        let laid = try #require(player.explainer as? DocumentExplainer)
        #expect(laid.resolved.layout == "tall" && player.scene.camera?.shot == "whole")
        #expect(player.scene.size == CGSize(width: 640, height: 737))
        let labels = ExplainerLabels(watch: "Watch", next: "Next", watchAgain: "Watch again", again: "Again", progress: { "Step \($0) of \($1)" })
        let view = ExplainerView(player: player, labels: labels).frame(width: 660, height: 900)
        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    // MARK: the checks the templates pass

    /// EXP-5: at most two things are marked at any moment of any step.
    @Test func equalGroupsMarksNoMoreThanTwoThings() throws {
        for e in try Self.everyGroups() {
            for k in 0..<e.stepCount {
                let d = e.script(for: k).duration
                for i in 0...200 {
                    let s = e.scene(step: k, at: d * Double(i) / 200)
                    #expect(s.markedCount <= 2, "\(e.problem) step \(k) at \(d * Double(i) / 200)")
                }
                #expect(e.still(after: k).markedCount <= 2)
            }
        }
    }

    /// EXP-17: everything drawn lies inside the drawing.
    @Test func equalGroupsDrawsInsideTheDrawing() throws {
        for e in try Self.everyGroups() {
            for s in Self.pictures(e) {
                let drawing = CGRect(origin: .zero, size: s.size)
                for el in s.visible {
                    guard let b = el.bounds else { continue }
                    #expect(drawing.contains(b), "\(e.problem) \(el.id) at \(b)")
                }
            }
        }
    }

    /// EXP-6, EXP-19: every colour equal groups draws is a role of the style, so a second palette
    /// with the same roles changes every one of them.
    @Test func equalGroupsDrawsOnlyTheStylesRoles() throws {
        let scenes = try Self.everyGroups().flatMap { Self.pictures($0, moments: 4) }
        let second = StyleAndMotionFileTests.secondPalette()
        for dark in [false, true] {
            let a = StyleAndMotionFileTests.colours(scenes, ExplainerStyle.standard.palette(dark: dark))
            let b = StyleAndMotionFileTests.colours(scenes, second.palette(dark: dark))
            #expect(Set(a.keys) == Set(b.keys))
            #expect(Set(a.values).isDisjoint(with: Set(b.values)), "a colour stayed the same")
            for role: Ink in [.pencil, .sheet, .text, .muted, .ink(.multiply), .ink(.result), .soft(.result), .soft(.multiply)] {
                #expect(a[role] != nil, "equal groups does not draw \(role)")
            }
        }
    }

    /// EXP-6: equal groups shows multiply and the answer, which stay apart from each other and
    /// from the pencil and text under simulated colour-vision deficiencies.
    @Test(arguments: [false, true]) func equalGroupsColoursStayApart(dark: Bool) throws {
        var ops: Set<ExplainerOperation> = []
        for e in try Self.everyGroups() { ops.formUnion(ColourVisionTests.operationsShown(by: e)) }
        #expect(ops == [.multiply, .result])
        let p = ExplainerPalette.for(dark: dark)
        let c = ColourVisionTests.closest(ColourVisionTests.shown(.multiply, p), ColourVisionTests.shown(.result, p))
        #expect(c.distance >= ColourVisionTests.minimum)
        for op in ops {
            let n = ColourVisionTests.closest(ColourVisionTests.shown(op, p), [p.pencil, p.ink])
            #expect(n.distance >= ColourVisionTests.minimum, "\(op)")
        }
    }

    // MARK: the verbs (section 13)

    /// 3 × 4, verb by verb: each instance's start, motion and end as the reference defines them.
    @Test func equalGroupsDrawsEachVerb() throws {
        let e = try Self.groups(3, 4)
        func ring(_ s: Scene, _ i: Int) -> (CGRect, Double)? {
            guard case let .box(r, p, op)? = s.element("ring.\(i)")?.kind, op == .multiply else { return nil }
            return (r, p)
        }
        // Before the first step: the rings not drawn, the dots not shown, the answer unknown.
        let before = e.still(after: -1)
        #expect(ring(before, 0)?.1 == 0 && before.element("dot.0")?.opacity == 0)
        // groups: each ring is drawn (draw: progress 0 to 1), then its dots appear one after
        // another (appear: opacity 0 to 1).
        let gap = 0.3 + 4 * 0.12
        let drawing = e.scene(step: 0, at: 0.15)
        #expect(ring(drawing, 0).map { $0.1 > 0 && $0.1 < 1 } == true, "ring 0 is being drawn")
        #expect(ring(drawing, 1)?.1 == 0, "ring 1 waits for its turn")
        let appearing = e.scene(step: 0, at: 0.3 + 0.12 + 0.1)
        #expect(appearing.element("dot.0")?.opacity == 1)
        #expect(appearing.element("dot.1").map { $0.opacity > 0 && $0.opacity < 1 } == true)
        #expect(appearing.element("dot.2")?.opacity == 0, "a staggered dot waits at its start state")
        #expect(e.scene(step: 0, at: gap + 0.1).element("dot.4")?.opacity == 0)
        let grouped = e.still(after: 0)
        #expect((0..<3).allSatisfy { ring(grouped, $0)?.1 == 1 } && (0..<12).allSatisfy { grouped.element("dot.\($0)")?.opacity == 1 })
        // same: the digit is tinted (tint: the run takes the colour at once, the tint grows) and
        // a loop is drawn round the first group; both are marks, gone as the next step begins.
        guard case let .equation(marked)? = e.scene(step: 1, at: 0.1).element("equation")?.kind, let m = marked.mark else {
            Issue.record("the digit is not marked")
            return
        }
        #expect(marked.runs[m.run].text == "4" && m.op == .multiply && m.progress > 0 && m.progress < 1)
        guard case let .hint(_, p)? = e.still(after: 1).element("hint")?.kind else { Issue.record("no loop"); return }
        #expect(p == 1)
        guard case let .equation(unmarked)? = e.scene(step: 2, at: 0).element("equation")?.kind else { return }
        #expect(unmarked.mark == nil)
        guard case .hint(_, 0)? = e.scene(step: 2, at: 0).element("hint")?.kind else { Issue.record("the loop stays"); return }
        // skip: each group counted in turn (look: counted at the iteration's start; tag: a card
        // over the group that comes and goes; set: the total), then the total pulses and the
        // answer appears in the equation.
        let s = e.script(for: 2)
        let counting = e.scene(step: 2, at: 0.9 + 0.3)
        #expect((0..<8).allSatisfy {
            if case .circle(_, .counted)? = counting.element("dot.\($0)")?.kind { true } else { false }
        })
        if case .circle(_, .pencil)? = counting.element("dot.8")?.kind {} else { Issue.record("dot 8 is counted too soon") }
        #expect(Self.total(counting) == "8")
        guard case let .numberTag(text, rect, scale)? = counting.element("ring.1.tag")?.kind else { Issue.record("no tag"); return }
        let ringRect = ring(counting, 1)!.0
        #expect(text == "8" && scale == 1 && counting.element("ring.1.tag")!.opacity == 1)
        #expect(abs(rect.midX - ringRect.midX) < 1e-9 && abs(rect.midY - ringRect.midY) < 1e-9, "the tag is centred on its group")
        #expect(e.still(after: 2).element("ring.1.tag") == nil, "a tag leaves nothing in the still")
        let pulseAt = 3 * 0.9 + 0.25
        // The total grows to 1.15 about the middle of the number as drawn: the box its line fills,
        // whose bottom edge is at the total's point.
        guard let pulsing = e.scene(step: 2, at: pulseAt + 0.25).element("total"), case let .total(shown, at, _) = pulsing.kind else { return }
        let t = pulsing.transform
        #expect(abs(t.a - 1.15) < 1e-9 && abs(t.d - 1.15) < 1e-9 && t.b == 0 && t.c == 0)
        let fixed = CGPoint(x: t.tx / (1 - t.a), y: t.ty / (1 - t.d))
        let height = TextExtent.measure(shown, size: Components.totalSize, display: true).height
        #expect(abs(fixed.x - at.x) < 1e-6 && abs(fixed.y - (at.y - height / 2)) < 1e-6, "the pulse is about \(fixed), not the middle of the number")
        guard case let .equation(answering)? = e.scene(step: 2, at: pulseAt + 0.5 + 0.2).element("equation")?.kind,
            let ans = answering.runs.last
        else { return }
        #expect(ans.text == "12" && ans.role == .answer && ans.opacity > 0 && ans.opacity < 1)
        #expect(abs(s.duration - (pulseAt + 0.9)) < 1e-9)
    }

    // MARK: refusal

    /// A document is refused, naming what is not drawn, when it asks for what this player does
    /// not draw yet: never drawn approximately (section 2.3). The reader finds what the document
    /// alone shows (the second and third), so that document does not conform; the player finds
    /// the rest, once the problem's values give the instances (the first, a target that repeats).
    @Test func whatIsNotDrawnIsRefusedByName() throws {
        let source = try String(contentsOf: Self.examples.appendingPathComponent("equal-groups.explainer"), encoding: .utf8)
        let cases: [(String, String, String, readerFinds: Bool)] = [
            ("\"target\": \"equation.b\"", "\"target\": \"ring\"", "tints only a run", false),
            ("\"style\": \"total\", \"at\": [\"cx\", \"totalY\"]", "\"style\": \"total\", \"at\": [\"cx\", \"totalY\"], \"ink\": \"text\"",
             "a total centred and in the result role", true),
            ("\"ink\": \"multiply\",\n", "\"ink\": \"pencil\",\n", "operation role", true),
        ]
        for (old, new, says, readerFinds) in cases {
            #expect(source.contains(old), "\(old)")
            let reading = ExplainerDocument.read(Data(source.replacingOccurrences(of: old, with: new).utf8))
            let doc = try #require(reading.document)
            #expect(doc.conforms != readerFinds, "\(doc.findings)")
            do {
                _ = try DocumentExplainer(document: doc, problem: ["a": .number(3), "b": .number(4)])
                Issue.record("played a document with \(new)")
            } catch {
                #expect(error.findings.first?.code == .capability && error.findings.first?.message.contains(says) == true, "\(error)")
            }
        }
    }

    // MARK: a clock whose hands turn to the time (the capability drawing.turn)

    /// Setting a clock: the numerals, the fives and the sixty marks placed with `sin` and `cos`
    /// and an element's `let`, and each hand drawn pointing at twelve, appearing from the hub and
    /// turned to the time.
    static let clock = ExplainerDocument.read(Data(ClockFixture.text.utf8)).document!

    static func clock(_ hour: Int, _ minute: Int) throws -> DocumentExplainer {
        try DocumentExplainer(document: clock, problem: ["hour": .number(Double(hour)), "minute": .number(Double(minute))])
    }

    @Test func theClockReadsWithNoFinding() {
        #expect(Self.clock.findings.isEmpty, "\(Self.clock.findings)")
        #expect(Self.clock.conforms)
        // Without the capability, the same document is refused with a finding that names it.
        let without = ClockFixture.text.replacingOccurrences(of: #""requires": ["drawing.turn"],"#, with: "")
        let reading = ExplainerDocument.read(Data(without.utf8))
        #expect(reading.findings.contains { $0.code == .capability && $0.message.contains("drawing.turn") }, "\(reading.findings)")
    }

    /// Where a hand's tip is, in the drawing, at a moment: the point the hand is drawn with at
    /// twelve (its second point), through the turn the player draws it at.
    func tip(_ scene: Scene, _ hand: String) throws -> CGPoint {
        let element = try #require(scene.element(hand))
        guard case let .shape(.lines(points, _), _) = element.kind else { throw ClockError.notAShape }
        return points[1].applying(element.transform)
    }

    enum ClockError: Error { case notAShape }

    /// Where trigonometry puts the tip of a hand of `length` turned `degrees` from twelve about the hub.
    func expected(_ length: Double, _ degrees: Double) -> CGPoint {
        CGPoint(x: 440 + length * sin(degrees * .pi / 180), y: 380 - length * cos(degrees * .pi / 180))
    }

    @Test(arguments: [(7, 25), (3, 0), (12, 3), (10, 42)])
    func eachHandEndsWhereTrigonometryPutsItsTip(hour: Int, minute: Int) throws {
        let e = try Self.clock(hour, minute)
        let end = e.still(after: e.stepCount - 1)
        let minuteTip = try tip(end, "minuteHand")
        let hourTip = try tip(end, "hourHand")
        let m = expected(225, Double(6 * minute))
        let h = expected(150, Double(30 * (hour % 12)) + Double(minute) / 2)
        #expect(hypot(minuteTip.x - m.x, minuteTip.y - m.y) < 1, "minute hand \(minuteTip), not \(m)")
        #expect(hypot(hourTip.x - h.x, hourTip.y - h.y) < 1, "hour hand \(hourTip), not \(h)")
        if (hour, minute) == (3, 0) {
            // Three o'clock: the minute hand points at twelve, and the hour hand is level, at three.
            #expect(hypot(minuteTip.x - 440, minuteTip.y - 155) < 1e-9 && hypot(hourTip.x - 590, hourTip.y - 380) < 1e-9)
        }
    }

    /// Each hand appears at twelve and turns clockwise to the time, and stays there.
    @Test(arguments: [(7, 25), (3, 0)])
    func eachHandAppearsAtTwelveAndTurnsClockwiseToTheTime(hour: Int, minute: Int) throws {
        let e = try Self.clock(hour, minute)
        let steps = e.resolved.stepNames
        let target = [("minuteHand", Double(6 * minute)), ("hourHand", Double(30 * (hour % 12)) + Double(minute) / 2)]
        for (hand, degrees) in target {
            let name = hand == "minuteHand" ? (minute == 0 ? "minuteTop" : "minute") : (minute == 0 ? "hourOn" : "hourPast")
            let k = try #require(steps.firstIndex(of: name))
            let turn = try #require(e.resolved.steps[k].actions.first { $0.name == "turn" })
            let twelve = expected(hand == "minuteHand" ? 225 : 150, 0)
            // Before the step the hand is not shown; when its appearing ends it is at twelve.
            #expect(e.still(after: k - 1).element(hand)?.opacity == 0)
            let appeared = e.scene(step: k, at: turn.start)
            let t0 = try tip(appeared, hand)
            #expect(appeared.element(hand)?.opacity == 1 && hypot(t0.x - twelve.x, t0.y - twelve.y) < 1e-9, "\(hand) at \(t0)")
            // Then it turns clockwise, through angles that only grow, to the time.
            var last = 0.0
            for i in 0...10 {
                let p = try tip(e.scene(step: k, at: turn.start + turn.duration * Double(i) / 10), hand)
                var a = atan2(p.x - 440, 380 - p.y) * 180 / .pi
                if a < -1e-9 { a += 360 }
                #expect(a >= last - 1e-9, "\(hand) turned back at \(i)")
                last = a
            }
            #expect(abs(last - degrees) < 1e-6, "\(hand) ends at \(last), not \(degrees)")
        }
    }
}

/// The clock document of `DocumentPlayerTests`.
enum ClockFixture {
    static let text = #"""
{
  "format": "chalkscript-explainer",
  "version": "1.0",
  "id": "setting-a-clock",
  "title": "Setting a clock",
  "sourceLocale": "en-US",
  "params": {
    "hour": { "max": 12, "min": 1, "type": "int" },
    "minute": { "max": 59, "min": 0, "type": "int" }
  },
  "samples": [
    { "hour": 7, "minute": 25 },
    { "hour": 3, "minute": 0 },
    { "hour": 10, "minute": 42 },
    { "hour": 12, "minute": 3 },
    { "hour": 1, "minute": 1 }
  ],
  "areas": [{ "layout": "stage", "ratio": [0.9, 1.35] }],
  "layouts": { "stage": { "size": [880, 800] } },
  "elements": {
    "digital": {
      "anchor": "middle",
      "at": [440, 770],
      "ink": "result",
      "kind": "text",
      "start": { "opacity": 0 },
      "style": "total",
      "text": "digitalText",
      "z": 1
    },
    "fiveLabels": {
      "anchor": "middle",
      "at": ["440 + 318 * sin(30 * i + 30)", "388 - 318 * cos(30 * i + 30)"],
      "ink": "muted",
      "kind": "text",
      "let": { "k": "5 * (i + 1)" },
      "repeat": 11,
      "size": 22,
      "start": { "opacity": 0 },
      "style": "label",
      "text": "fiveEntry",
      "z": 1
    },
    "hourHand": {
      "closed": true,
      "fill": "text",
      "kind": "shape",
      "pivot": [440, 380],
      "points": [[452, 380], [440, 230], [428, 380], [440, 400]],
      "start": { "opacity": 0 },
      "z": 2
    },
    "hub": {
      "ellipse": [428, 368, 24, 24],
      "fill": "text",
      "kind": "shape",
      "start": { "opacity": 0 },
      "z": 3
    },
    "minuteHand": {
      "closed": true,
      "fill": "muted",
      "kind": "shape",
      "pivot": [440, 380],
      "points": [[448, 380], [440, 155], [432, 380], [440, 405]],
      "start": { "opacity": 0 },
      "z": 2
    },
    "nums": {
      "anchor": "middle",
      "at": ["440 + 222 * sin(30 * i + 30)", "394 - 222 * cos(30 * i + 30)"],
      "kind": "text",
      "let": { "k": "i + 1" },
      "repeat": 12,
      "size": 40,
      "start": { "opacity": 0 },
      "style": "body",
      "text": "numEntry",
      "z": 1
    },
    "rim": {
      "ellipse": [160, 100, 560, 560],
      "fill": "sheet",
      "ink": "line",
      "kind": "shape",
      "start": { "opacity": 0 },
      "z": 0
    },
    "ticks": {
      "from": ["440 + r * sin(6 * i)", "380 - r * cos(6 * i)"],
      "ink": "muted",
      "kind": "line",
      "let": { "r": "mod(i, 5) == 0 ? 254 : 268" },
      "repeat": 60,
      "start": { "opacity": 0 },
      "style": "rule",
      "to": ["440 + 280 * sin(6 * i)", "380 - 280 * cos(6 * i)"],
      "z": 1
    }
  },
  "sequence": [
    "face",
    "fives",
    "ones",
    "minute",
    "minuteTop",
    "hourPast",
    "hourOn",
    "done",
    "doneOclock"
  ],
  "steps": {
    "done": {
      "actions": { "show": { "do": "appear", "rise": 20, "target": "digital" } },
      "say": "done",
      "when": "minute > 0"
    },
    "doneOclock": { "like": "done", "say": "doneOclock", "when": "minute == 0" },
    "face": {
      "actions": {
        "hub": { "at": 0.4, "do": "appear", "dur": 0.6, "target": "hub" },
        "num": { "at": 2, "do": "appear", "dur": 0.6, "each": 0.24, "target": "nums" },
        "rim": { "do": "appear", "dur": 0.6, "grow": 0.9, "target": "rim" },
        "ticks": { "at": 0.6, "do": "appear", "dur": 0.6, "each": 0.02, "target": "ticks" }
      },
      "say": "face"
    },
    "fives": {
      "actions": {
        "count": { "do": "appear", "each": 0.45, "rise": 10, "target": "first(fives, fiveLabels)" }
      },
      "say": "fives",
      "when": "fives > 0"
    },
    "hourOn": { "like": "hourPast", "say": "hourOn", "when": "minute == 0" },
    "hourPast": {
      "actions": {
        "hand": { "do": "appear", "dur": 0.6, "grow": 0, "target": "hourHand" },
        "turn": { "at": "end(hand)", "do": "turn", "target": "hourHand", "to": "hA" }
      },
      "say": "hourPast",
      "when": "minute > 0"
    },
    "minute": {
      "actions": {
        "hand": { "do": "appear", "dur": 0.6, "grow": 0, "target": "minuteHand" },
        "turn": { "at": "end(hand)", "do": "turn", "target": "minuteHand", "to": "mA" }
      },
      "say": "minute",
      "when": "minute > 0"
    },
    "minuteTop": { "like": "minute", "say": "minuteTop", "when": "minute == 0" },
    "ones": {
      "actions": {
        "count": {
          "do": "each",
          "gap": 0.4,
          "target": "slice(ticks, 5 * fives + 1, rem)",
          "then": { "bump": { "do": "pulse" } }
        }
      },
      "say": "ones",
      "when": "rem > 0"
    }
  },
  "wording": {
    "en-US": {
      "everyday": {
        "done": "Now the clock reads {minutes:minute} past {hour}.",
        "doneOclock": "Now the clock reads {hour} o'clock.",
        "face": "This is a clock face. The numbers one to twelve go around the edge, and each small mark between them is one minute.",
        "fives": "Each number stands for five minutes. Count by fives around the clock, starting from the top.",
        "hourOn": "The short hand shows the hour. Point it right at the {hour}.",
        "hourPast": "The short hand shows the hour. Point it between the {hour} and the next number, because it creeps forward as the minutes pass.",
        "minute": "The long hand shows the minutes. Point it at the mark for {minutes:minute}.",
        "minuteTop": "The long hand shows the minutes. For zero minutes, point it straight up at the twelve.",
        "minutes": { "forms": { "one": "{n} minute", "other": "{n} minutes" } },
        "ones": "Then count on by ones, mark by mark, until you reach {minute}."
      },
      "shared": {
        "digitalText": { "text": "{hour}:{mTens}{mOnes}", "visual": true },
        "fiveEntry": { "text": "{k}", "visual": true },
        "numEntry": { "text": "{k}", "visual": true }
      }
    }
  },
  "requires": ["drawing.turn"],
  "let": {
    "fives": "div(minute, 5)",
    "hA": "30 * mod(hour, 12) + minute / 2",
    "mA": "6 * minute",
    "mOnes": "mod(minute, 10)",
    "mTens": "div(minute, 10)",
    "rem": "mod(minute, 5)"
  }
}
"""#
}

/// A `vars` value that a `set` changes during a step (capability `drawing.follow`): the instances
/// that follow it are drawn at each moment with the value then, and a step's still has it at its end.
@MainActor
struct FollowingPlayerTests {
    static let source = #"""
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
        """#

    static func document(_ edits: [(String, String)] = []) throws -> ExplainerDocument {
        var text = source
        for (old, new) in edits {
            #expect(text.contains(old), "\(old)")
            text = text.replacingOccurrences(of: old, with: new)
        }
        return try #require(ExplainerDocument.read(Data(text.utf8)).document)
    }

    static let sweep: ExplainerDocument = try! document()

    static func explainer(phase: Int, _ edits: [(String, String)] = []) throws -> DocumentExplainer {
        try DocumentExplainer(document: document(edits), problem: ["phase": .number(Double(phase))])
    }

    static func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    static func lit(_ s: Scene) -> Outline? {
        if case let .shape(outline, _)? = s.element("lit")?.kind { outline } else { nil }
    }

    @Test func theDocumentReadsAndPlaysForEverySample() throws {
        #expect(Self.sweep.conforms, "\(Self.sweep.findings)")
        for s in Self.sweep.samples { _ = DocumentPlayerTests.pictures(try DocumentExplainer(document: Self.sweep, problem: s)) }
    }

    @Test func theStillAtTheEndOfAChangingStepIsTheDrawingAtTheValueItEndsAt() throws {
        // Phase 3 swept to 4 draws what a document that starts at 4 draws before its first step, and
        // so does the end of the month, which ends at 11 = 3 mod 8.
        let end = try Self.explainer(phase: 3).still(after: 0)
        let four = try Self.explainer(phase: 4).still(after: -1)
        #expect(end.elements == four.elements)
        let month = try Self.explainer(phase: 3).still(after: 1)
        #expect(month.elements == (try Self.explainer(phase: 3).still(after: -1)).elements)
    }

    @Test func theLitPartChangesContinuouslyDuringTheStep() throws {
        let e = try Self.explainer(phase: 3)
        var shapes: [Outline] = []
        for k in 0...8 { shapes.append(try #require(Self.lit(e.scene(step: 0, at: 2 * Double(k) / 8)))) }
        // The shape at the start is not the shape at the end, and the shapes between differ from both and each other.
        #expect(Set(shapes.map { "\($0)" }).count == shapes.count)
        #expect(shapes.first == Self.lit(try Self.explainer(phase: 3).still(after: -1)))
        // At the middle of the step p is 3.5, as a document that starts at 3.5 would draw; an integer
        // phase cannot start there, so compare with the shape evaluated directly: the terminator's radius.
        let mid = e.values(step: 0, at: 1)
        #expect(Self.near(mid["p"] ?? -1, 3.5))
    }

    @Test func theRingTheHandAndTheLabelFollowTheValueToo() throws {
        let e = try Self.explainer(phase: 3)
        let start = e.scene(step: 0, at: 0)
        let mid = e.scene(step: 0, at: 1)
        let end = e.scene(step: 0, at: 2)
        #expect(start.element("ring")?.kind != mid.element("ring")?.kind && mid.element("ring")?.kind != end.element("ring")?.kind)
        #expect(start.element("sight")?.kind != mid.element("sight")?.kind)
        // The hand does not move but is turned with p.
        #expect(start.element("hand")?.transform != mid.element("hand")?.transform)
        // The label shows a whole number of nights at each moment.
        func label(_ s: Scene) -> String? { if case let .words(text, _)? = s.element("day")?.kind { text } else { nil } }
        #expect(label(start) == "Night 11" && label(end) == "Night 15" && label(mid) == "Night 13", "\(label(start) ?? "-") \(label(mid) ?? "-") \(label(end) ?? "-")")
    }

    @Test func aGroupHoldingAFollowerAndAnOutlineAroundOneFollowTooAndAMovedGroupKeepsItsOffset() throws {
        let e = try Self.explainer(phase: 3)
        #expect(e.scene(step: 0, at: 0).element("view")?.kind != e.scene(step: 0, at: 1).element("view")?.kind)
        #expect(e.scene(step: 0, at: 0).element("box")?.kind != e.scene(step: 0, at: 1).element("box")?.kind)
        let m = try Self.explainer(phase: 3, [(
            #""dur": 2 }"#, #""dur": 2 }, "shift": { "do": "move", "target": "view", "to": [500, 700], "dur": 1 }"#)])
        // Moved and following at once: the group is drawn away from where it is when only following.
        #expect(m.scene(step: 0, at: 0.5).element("view")?.transform != e.scene(step: 0, at: 0.5).element("view")?.transform)
        // The move ends where its offset puts the group, and the value goes on to 4 meanwhile.
        #expect(Self.near(m.values(step: 0, at: 2)["p"] ?? -1, 4))
    }

    @Test func aFollowerThatFailsBetweenTheCheckedValuesIsDrawnAsItLastWas() throws {
        // The arc sweeps more than 360 degrees only within a millionth of 3.3, which none of the 33
        // checked values is: the change passes through it, and the lit part stays as it last was.
        let e = try Self.explainer(phase: 3, [
            (#""from": 0, "to": 180 },"#, #""from": 0, "to": "abs(p - 3.3) < 0.000001 ? 361 : 180" },"#),
            (#""dur": 2 }"#, #""dur": 10, "ease": "linear" }"#),
        ])
        let before = try #require(Self.lit(e.scene(step: 0, at: 2.9)))
        let at = try #require(Self.lit(e.scene(step: 0, at: 3.0)))
        let after = try #require(Self.lit(e.scene(step: 0, at: 3.1)))
        #expect(Self.near(e.values(step: 0, at: 3)["p"] ?? -1, 3.3))
        #expect(at == before && after != before)
    }
}

// Two camera moves within one step with one line (section 13.15 of the format's reference, EXP-18): the
// Moon explainer's zoom into the Earth, then a look up at the sky, played in the engine's player.

@MainActor
struct FramePlayerTests {
    static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "moonframes", "title": "Zoom and look up", "sourceLocale": "en-US",
          "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
          "layouts": { "stage": { "size": [880, 800], "camera": true } },
          "elements": {
            "orbit": { "kind": "shape", "ellipse": [140, 100, 600, 600], "ink": "line" },
            "earth": { "kind": "shape", "ellipse": [400, 360, 80, 80], "fill": "text" },
            "town": { "kind": "shape", "rect": [432, 352, 16, 10], "fill": "result", "start": { "opacity": 0 } },
            "moon": { "kind": "shape", "ellipse": [420, 80, 40, 40], "fill": "text" }
          },
          "parts": { "earth": "earth + town", "moon": "moon" },
          "shots": { "onEarth": { "frame": ["earth"], "margin": 30 }, "sky": { "frame": ["moon"], "margin": 60 } },
          "sequence": ["intro", "zoomUp"],
          "steps": {
            "intro": { "say": "intro", "actions": { "ring": { "do": "draw", "target": "orbit" } } },
            "zoomUp": { "say": "zoomUp", "actions": {
              "zoom": { "do": "frame", "shot": "onEarth" },
              "town": { "do": "appear", "target": "town", "at": "end(zoom)" },
              "up": { "do": "frame", "shot": "sky", "at": "end(town) + 0.3", "dur": 1.2 },
              "glow": { "do": "pulse", "target": "moon", "at": "end(up)" }
            } }
          },
          "wording": { "en-US": { "plain": {
            "intro": "The Moon goes round the Earth.", "zoomUp": "Stand on the Earth and look up, and there is the Moon."
          } } }
        }
        """#

    static func explainer() throws -> DocumentExplainer {
        let r = ExplainerDocument.read(Data(source.utf8))
        let d = try #require(r.document)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        return try DocumentExplainer(document: d, problem: ["a": .number(1)])
    }

    @Test func theTwoMovesPlayInOrderWithinTheStep() throws {
        let e = try Self.explainer()
        #expect(e.stepCount == 2 && e.script(for: 1).events.filter { if case .say = $0.action { true } else { false } }.count == 1)
        let voice = RecordingVoice()
        let player = ExplainerPlayer(explainer: e, voice: voice, drivesItself: false)
        player.primary()
        player.playToPause(voice)
        player.primary()
        #expect(player.phase == .playing(1))
        // The camera's shot frame by frame: the whole drawing, then the Earth, then the sky, each held.
        var shots: [String] = []
        var widths: [CGFloat] = []
        var frames = 0
        while case .playing = player.phase, frames < 10_000 {
            let camera = try #require(player.scene.camera)
            let shot = camera.shot ?? "whole"
            if shots.last != shot { shots.append(shot) }
            widths.append(camera.view.width)
            player.advance(by: 1.0 / 60)
            voice.finish()
            frames += 1
        }
        #expect(shots == ["whole", "onEarth", "sky"], "\(shots)")
        #expect(player.scene.camera == e.film.camera("sky"))
        // The view narrows into the Earth and then widens to the sky, so it is not one move.
        let earth = try #require(e.film.camera("onEarth")).view.width
        let narrowest = try #require(widths.firstIndex { abs($0 - earth) < 1e-6 })
        #expect(widths[0] > earth && widths.last! > earth && narrowest > 0 && narrowest < widths.count - 1)
        #expect(voice.said.map(\.key) == ["intro", "zoomUp"])
    }

    @Test func withReduceMotionTheStepShowsItsStillOnTheLastShot() throws {
        let e = try Self.explainer()
        let voice = RecordingVoice()
        let player = ExplainerPlayer(explainer: e, voice: voice, reduceMotion: true, drivesItself: false)
        player.primary()
        player.playToPause(voice)
        player.primary()
        #expect(player.scene.camera == e.film.camera("sky"))
        player.playToPause(voice)
        #expect(player.phase == .paused(1) && player.scene.camera == e.film.camera("sky"))
    }
}
