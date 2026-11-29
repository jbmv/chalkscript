import CoreGraphics
import Foundation
import Testing
@testable import ChalkScript

// The explainer camera (EXP-18) on `BarExplainer` given a motion file read in the test. A step
// names a shot and the drawing eases to it with the motion file's duration and easing; what is
// out of shot is dimmed by the style's amount; touches are read through the camera, so a framed
// piece is a larger target; Reduce Motion cuts. A move runs while a line is said, lands before
// the learner is asked to act, and never moves while the learner draws.

@MainActor
struct CameraTests {
    static let area = CGSize(width: 800, height: 600)

    /// Shots on the bar and on the count's number. `grow` and `slide` leave their camera to the
    /// style's defaults; `count` moves late and linearly.
    static let motionFile = """
        { "format": "explainer-motion", "version": 1, "explainer": "bar",
          "shots": { "whole": { "region": [0, 0, 1000, 540], "margin": 0 },
                     "bar": { "frame": ["bar"], "margin": 30 },
                     "count": { "region": [700, 420, 200, 120], "margin": 10 } },
          "opening": "whole",
          "steps": { "show": { "shot": "whole" },
                     "grow": { "shot": "bar" },
                     "slide": { "shot": "bar" },
                     "count": { "shot": "count", "camera": { "at": 0.2, "duration": 1, "easing": "linear" } } } }
        """

    /// The style with the dimming a camera test reads.
    static let style = ExplainerStyle.read(Data(#"{ "motion": { "camera": { "dim": 0.45 } } }"#.utf8))

    static func motion(_ json: String = motionFile, style: ExplainerStyle = style) -> ExplainerMotion {
        BarExplainer.motion(json, style: style)
    }

    static func explainer(_ json: String = motionFile, style: ExplainerStyle = style) -> BarExplainer {
        BarExplainer(length: 6, laysOut: true, motion: motion(json, style: style)).laidOut(for: area)
    }

    /// The child version of a bar, laid out for the area; do it with me, with every doable step
    /// the learner's, on the second bar. Returns the player, its voice and the second bar.
    static func player(reduceMotion: Bool = false, learnerSteps: LearnerSteps = .every) -> (GuidedPlayer, RecordingVoice, BarExplainer) {
        let v = RecordingVoice()
        let lesson = BarExplainer.lesson(whatIf: false, laysOut: true, motion: motion())
        let p = GuidedPlayer(
            lesson: lesson, voice: v, labels: Fixture.guidedLabels, learnerSteps: learnerSteps, reduceMotion: reduceMotion, drivesItself: false)
        p.layOut(for: area)
        return (p, v, lesson.doWithMe.laidOut(for: area))
    }

    // MARK: shots

    @Test func aStepEasesToItsShotWithTheMotionFilesDurationAndEasing() {
        let e = Self.explainer()
        let plan = e.plan!
        let whole = plan.camera("whole")
        let bar = plan.camera("bar")
        #expect(whole != bar && bar.view.width < whole.view.width, "the bar is framed closer")
        let before = e.apply(0, e.start)
        let (after, motion) = e.watch(1, from: before)
        let move = e.motion!.steps["grow"]!.camera
        let style = Self.style.camera
        #expect(move.at == style.at && move.duration == style.duration && move.easingName == style.easing, "the style's defaults")
        #expect(motion.picture(0).camera == whole, "the step starts on the shot before it")
        for f in [0.25, 0.5, 0.75] {
            let t = move.at + move.duration * f
            #expect(motion.picture(t).camera == Camera.between(whole, bar, move.easing(f)), "at \(f) of the move")
        }
        #expect(motion.picture(move.end).camera?.view == bar.view, "it has landed")
        #expect(motion.end.camera == bar && e.picture(after, marking: 1).camera == bar)
        // The move comes first; the step's own picture changes once it lands.
        #expect(motion.picture(move.end - 0.01).element("grown") == nil, "nothing else moves while the camera does")
        #expect(motion.picture(motion.script.duration).element("grown") != nil)
        #expect(motion.script.duration == 1 + move.end)
        #expect(motion.cameraMoves == [move.at...move.end], "the player is told when the camera moves")

        // Another motion file's duration and easing, with no change to the explainer's code.
        let slowFile = Self.motionFile.replacingOccurrences(
            of: "\"count\": { \"shot\": \"count\", \"camera\": { \"at\": 0.2, \"duration\": 1, \"easing\": \"linear\" } }",
            with: "\"count\": { \"shot\": \"count\", \"camera\": { \"at\": 0, \"duration\": 2, \"easing\": \"linear\" } }")
        let slow = Self.explainer(slowFile)
        let slowMove = slow.motion!.steps["count"]!.camera
        #expect(slowMove.duration == 2 && slowMove.easing == .linear)
        let from = slow.apply(2, slow.apply(1, slow.apply(0, slow.start)))
        let counted = slow.watch(3, from: from).motion
        #expect(counted.picture(1).camera == Camera.between(plan.camera("bar"), slow.plan!.camera("count"), 0.5), "linear, half way at 1 of 2 seconds")
        #expect(counted.script.duration == 1 + 2)
    }

    @Test func whatIsOutOfShotIsDimmedByTheStylesAmount() {
        let e = Self.explainer()
        let s = e.apply(1, e.apply(0, e.start))
        var counted = s
        counted.counted = true
        let framed = e.picture(counted, marking: nil)
        guard let camera = framed.camera else { Issue.record("no camera"); return }
        #expect(camera.dim == Self.style.camera.dim)
        #expect(camera.dimming(of: framed.element("counted")!) == camera.dim, "a number far out of shot")
        #expect(camera.dimming(of: framed.element("grown")!) == camera.dim, "a piece far out of shot")
        #expect(camera.dimming(of: framed.element("label")!) == 0, "a label in shot")
        #expect(camera.dimming(of: framed.element("question")!) == 0, "what stays fixed is never dimmed")
        // The whole drawing dims nothing.
        let whole = e.picture(e.apply(0, e.start), marking: nil)
        #expect(whole.camera!.focus == nil && whole.elements.allSatisfy { whole.camera!.dimming(of: $0) == 0 })
        // Dimming fades in past the edge of the focus, so a piece just outside is dimmed less.
        let focus = camera.focus!
        let edge = SceneElement("edge", .label("edge", at: CGPoint(x: focus.maxX + Camera.feather / 2, y: focus.midY)))
        #expect(abs(camera.dimming(of: edge) - camera.dim / 2) < 1e-9)
        // A style with another amount.
        let dimmer = Self.explainer(style: ExplainerStyle.read(Data(#"{ "motion": { "camera": { "dim": 0.7 } } }"#.utf8)))
        let d = dimmer.picture(dimmer.apply(1, dimmer.apply(0, dimmer.start)), marking: nil)
        #expect(d.camera!.dimming(of: d.element("grown")!) == 0.7)
    }

    @Test func touchesMapThroughTheCameraSoAFramedPieceIsALargerTarget() {
        let e = Self.explainer()
        let whole = e.picture(e.apply(0, e.start), marking: nil)
        let framed = e.picture(e.apply(1, e.apply(0, e.start)), marking: nil)
        let small = whole.screenRect(e.end, in: Self.area)
        let large = framed.screenRect(e.end, in: Self.area)
        #expect(large.width > small.width * 1.5, "framed, the end is \(large.width) points; whole, \(small.width)")
        // A touch where the end is drawn is read on it, in either shot.
        for scene in [whole, framed] {
            let r = scene.screenRect(e.end, in: Self.area)
            let p = scene.scenePoint(CGPoint(x: r.midX, y: r.midY), in: Self.area)
            #expect(abs(p.x - e.end.midX) < 1e-6 && abs(p.y - e.end.midY) < 1e-6)
        }

        // Do it with me: a tap where the end was before the camera moved misses; a tap on the
        // end where it is shown grows the bar.
        let (p, v, d) = Self.player()
        p.jump(to: .doWithMe)
        p.jump(toStep: 1)
        p.settle(v)
        #expect(p.phase == .doing(1) && p.readsMarks)
        Self.tap(p, whole.screenRect(d.end, in: Self.area))
        #expect(p.phase == .doing(1) && p.note != nil, "the tap lands elsewhere through the camera")
        Self.tap(p, p.scene.screenRect(d.end, in: Self.area))
        #expect(Self.wait(p, v) { p.phase == .doing(2) }, "the tap on the end on screen grew the bar, and the next step opened")
    }

    @Test func withReduceMotionTheCameraCutsToEachShot() {
        let (p, v, e) = Self.player(reduceMotion: true)
        let plan = e.plan!
        p.primary()
        p.settle(v)
        p.primary()
        #expect(p.phase == .playing(1))
        #expect(p.scene.camera == plan.camera("bar"), "the shot at once, while the line is said")
        // In do it with me, the step the learner does is framed at once as its instruction is said.
        p.jump(to: .doWithMe)
        p.jump(toStep: 3)
        #expect(p.listening && p.scene.camera == plan.camera("count"))
    }

    // MARK: when the camera moves

    @Test func aCameraMoveRunsWhileItsLineIsSaid() {
        let (p, v, e) = Self.player()
        let plan = e.plan!
        let grow = e.motion!.steps["grow"]!.camera
        p.primary()
        p.settle(v)
        p.primary()
        p.advance(by: grow.duration / 2)
        #expect(v.busy && v.said.last == BarExplainer.line("watch.grow", "Watch grow."), "the step's line is being said")
        let camera = p.scene.camera!
        #expect(camera != plan.camera("whole") && camera != plan.camera("bar"), "while the camera moves")
        p.settle(v)
        #expect(p.phase == .paused(1) && p.scene.camera == plan.camera("bar"))

        // A step the learner does: the camera moves while its instruction is said.
        p.jump(to: .doWithMe)
        p.jump(toStep: 3)
        let count = e.motion!.steps["count"]!.camera
        p.advance(by: count.end / 2)
        #expect(p.listening && v.said.last == e.instruction(3, e.start))
        #expect(p.scene.camera != plan.camera("count"), "still moving as the instruction is said")
        p.settle(v)
        #expect(p.scene.camera == plan.camera("count") && p.readsMarks, "landed before the learner can act")
    }

    /// At every moment the learner can first mark, the camera has landed on the step's shot;
    /// while each of the learner's marks is made, the camera does not move.
    @Test func theCameraLandsBeforeTheLearnerActsAndNeverMovesWhileSheMarks() {
        let (p, v, e) = Self.player()
        let plan = e.plan!
        p.jump(to: .doWithMe)
        p.primary()
        // Show plays, then the beat, then the first step the learner does is introduced.
        #expect(Self.wait(p, v) { p.phase == .doing(1) && p.readsMarks }, "the learner's first step opens")
        #expect(p.scene.camera == plan.camera("bar"), "grow: framed and landed")
        Self.tap(p, p.scene.screenRect(e.end, in: Self.area))
        // Slide: dragged from the bar past x = 600 in the drawing's units.
        #expect(Self.wait(p, v) { p.phase == .doing(2) && p.readsMarks }, "the second opens")
        #expect(p.scene.camera == plan.camera("bar"), "slide: still framed")
        Self.drag(p, v, from: CGPoint(x: 130, y: 220), to: CGPoint(x: 650, y: 220))
        // Count: the camera moves to the number while the instruction is said, then the learner touches.
        #expect(Self.wait(p, v) { p.phase == .doing(3) && p.readsMarks }, "the third opens")
        #expect(p.scene.camera == plan.camera("count"), "count: framed and landed")
        Self.tap(p, p.scene.screenRect(CGRect(x: 780, y: 450, width: 40, height: 60), in: Self.area))
        #expect(Self.wait(p, v) { p.phase == .paused(3) })
    }

    @Test func aTouchRestingOnTheDrawingHoldsTheCamera() {
        let (p, v, e) = Self.player()
        let plan = e.plan!
        p.primary()
        p.settle(v)
        // The next step moves the camera from the whole drawing to the bar as it begins.
        p.primary()
        #expect(p.phase == .playing(1))
        let before = p.scene.camera
        #expect(before == plan.camera("whole"))
        p.touchBegan(at: CGPoint(x: 300, y: 300))
        for _ in 0..<180 {
            p.advance(by: 1.0 / 60)
            v.finish()
        }
        #expect(p.scene.camera == before, "a palm on the drawing holds the camera")
        p.touchEnded(at: CGPoint(x: 300, y: 300))
        for _ in 0..<120 {
            p.advance(by: 1.0 / 60)
            v.finish()
        }
        #expect(p.scene.camera != before, "it moves once the hand lifts")
    }

    // MARK: helpers

    /// Runs the clock in frames, finishing each line as it is said, until `done`; false if it
    /// does not come.
    static func wait(_ p: GuidedPlayer, _ v: RecordingVoice, limit: Int = 5_000, until done: () -> Bool) -> Bool {
        var frames = 0
        while !done(), frames < limit {
            p.advance(by: 1.0 / 60)
            v.finish()
            frames += 1
        }
        return done()
    }

    /// Taps the middle of `screen`, a rectangle on screen.
    static func tap(_ p: GuidedPlayer, _ screen: CGRect) {
        let at = p.scene.scenePoint(CGPoint(x: screen.midX, y: screen.midY), in: area)
        p.touchBegan(at: at)
        p.touchEnded(at: at)
    }

    /// Drags from `start` to `end`, in the drawing's units, with time passing, checking the
    /// camera does not move under the drag.
    static func drag(_ p: GuidedPlayer, _ v: RecordingVoice, from start: CGPoint, to end: CGPoint) {
        let camera = p.scene.camera
        p.touchBegan(at: start)
        for step in 1...3 {
            for _ in 0..<6 {
                p.advance(by: 1.0 / 60)
                v.finish()
            }
            #expect(p.scene.camera == camera, "the camera moved while the learner dragged")
            let f = CGFloat(step) / 3
            p.touchMoved(to: CGPoint(x: start.x + (end.x - start.x) * f, y: start.y + (end.y - start.y) * f))
        }
        p.touchEnded(at: end)
    }
}

// A shot in a step in which a `set` changes a value (sections 10.1 and 10.3 of the format's
// reference): framed round what its parts cover at every checked value of each change, with the
// drawing's extent taken the same way, and the resolver's lead agreeing with the film's cameras.

/// A seed under the soil that grows into a plant with two leaves, drawn from one number `g`; the
/// plant's height is the problem's. The shot `close` frames the plant.
enum SproutDocument {
    static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "sprout", "title": "A sprout", "sourceLocale": "en-US",
          "requires": ["drawing.follow", "drawing.turn"],
          "params": { "height": { "type": "int", "min": 150, "max": 250 } },
          "samples": [{ "height": 220 }, { "height": 150 }],
          "vars": { "g": 0 },
          "layouts": { "stage": { "size": [800, 500], "camera": true } },
          "colours": {
            "leaf": { "light": "#2E8B3A", "dark": "#5CCB6A", "cue": "the stem and the leaves" },
            "seed": { "light": "#8A5A2B", "dark": "#C08A55", "cue": "the seed" }
          },
          "elements": {
            "soil": { "kind": "line", "from": [150, 420], "to": [650, 420], "width": 3, "start": { "progress": 0 } },
            "seed": { "kind": "shape", "ellipse": [386, 410, 28, 18], "fill": "seed", "start": { "opacity": 0 }, "z": 1 },
            "stem": {
              "kind": "line", "from": [400, 418], "to": [400, "418 - height * g"], "ink": "leaf", "width": "2 + 5 * g", "z": 2
            },
            "leaf": {
              "kind": "shape", "repeat": 2, "fill": "leaf", "closed": true, "z": 3,
              "let": { "side": "i == 0 ? -1 : 1", "open": "max(0, (g - 0.25) / 0.75)", "l": "0.45 * height * open", "ay": "418 - 0.8 * height * g" },
              "points": [{ "arc": [400, "ay - l / 2", "l * 0.3", "l / 2"], "from": 180, "to": 540 }],
              "turn": "side * (10 + 50 * open)", "pivot": [400, "ay"]
            }
          },
          "sequence": ["seed", "grow", "after"],
          "steps": {
            "seed": { "say": "seed", "actions": {
              "soil": { "do": "draw", "target": "soil", "dur": 0.8 },
              "seed": { "do": "appear", "target": "seed", "grow": 0.4, "at": "end(soil)" }
            } },
            "grow": { "say": "grow", "shot": "close", "actions": {
              "grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }
            } },
            "after": { "say": "after", "actions": { "ring": { "do": "pulse", "target": "stem" } } }
          },
          "wording": { "en-US": { "everyday": {
            "seed": "A seed lies just under the soil.", "grow": "Over a few days it sends up a stem, and two leaves unfold.",
            "after": "The plant stands."
          }, "shared": {} } },
          "parts": { "plant": "seed + stem + leaf" },
          "shots": { "close": { "frame": ["plant"], "margin": 30 } }
        }
        """#

    /// The document with `edits` made to its text, each `(old, new)` and `old` found in it.
    static func document(_ edits: [(String, String)] = []) throws -> ExplainerDocument {
        var text = source
        for (old, new) in edits {
            #expect(text.contains(old), "\(old)")
            text = text.replacingOccurrences(of: old, with: new)
        }
        return try #require(ExplainerDocument.read(Data(text.utf8)).document)
    }

    /// The edit that makes the shot `close` follow `g`.
    static let following: [(String, String)] = [(#""margin": 30 }"#, #""margin": 30, "follow": "g" }"#)]

    static func explainer(height: Int = 220, _ edits: [(String, String)] = []) throws -> DocumentExplainer {
        try DocumentExplainer(document: document(edits), problem: ["height": .number(Double(height))])
    }

    /// The box round the plant (seed, stem and leaves) full grown, as a document that starts with
    /// `g` at 1 draws it.
    static func fullGrown(height: Int = 220) throws -> CGRect {
        let e = try explainer(height: height, [(#""vars": { "g": 0 }"#, #""vars": { "g": 1 }"#)])
        let names = ["seed", "stem", "leaf"]
        return e.film.painter.instances.filter { names.contains($0.instance.element) }.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
    }
}

@MainActor
struct ChangingShotCameraTests {
    typealias Sprout = SproutDocument

    func camera(_ e: DocumentExplainer, step: Int) throws -> Camera {
        try #require(e.film.camera(step: step, shot: e.resolved.steps[step].shot))
    }

    @Test func theDocumentReadsWithNoFinding() throws {
        let d = try Sprout.document()
        #expect(d.conforms, "\(d.findings)")
    }

    @Test func aShotInAStepThatGrowsFramesTheFullGrownPlant() throws {
        for height in [220, 150] {
            let e = try Sprout.explainer(height: height)
            let plant = try Sprout.fullGrown(height: height)
            let grow = try camera(e, step: 1)
            #expect(grow.view.contains(plant), "the view \(grow.view) holds the plant \(plant)")
            #expect(grow.focus?.contains(plant) == true, "so does what is in focus")
            // Framed at the starting values, the shot fits the seed, and the plant grows out of the picture.
            let atStart = try #require(e.film.cameras["close"])
            #expect(!atStart.view.contains(plant) && atStart.view.width < grow.view.width)
            // Through the step, the camera holds and the plant is inside the picture and in focus.
            for t in stride(from: 0.0, through: e.resolved.steps[1].duration, by: 0.25) {
                let s = e.scene(step: 1, at: t)
                let c = try #require(s.camera)
                for id in ["stem", "leaf.0", "leaf.1"] {
                    let element = try #require(s.element(id))
                    #expect(c.dimming(of: element) == 0, "\(id) at \(t) s")
                    if let b = element.bounds, t >= e.resolved.steps[1].lead { #expect(c.view.insetBy(dx: -1e-6, dy: -1e-6).contains(b), "\(id) at \(t) s") }
                }
            }
            #expect(e.still(after: 1).camera?.view == grow.view)
        }
    }

    @Test func theLeadMovesTheCameraToTheFrameOverTheChangeAndTheStepHoldsIt() throws {
        let e = try Sprout.explainer()
        let grow = try camera(e, step: 1)
        let lead = e.resolved.steps[1].lead
        #expect(lead > 0)
        #expect(e.scene(step: 1, at: lead).camera?.view == grow.view)
        #expect(e.scene(step: 1, at: lead + 2.5).camera?.view == grow.view, "it holds while the value changes")
        #expect(e.scene(step: 1, at: 0).camera?.view == (try camera(e, step: 0)).view, "it starts where the step before left it")
    }

    @Test func aStepWithoutAChangeIsFramedAsBefore() throws {
        // The first step changes nothing and starts at the document's values: its shot's own camera.
        let e = try Sprout.explainer()
        #expect(e.film.stepCameras[0] == nil)
        #expect(try camera(e, step: 0) == e.film.wholeCamera)
        // A document whose step changes nothing has no camera of a step's own at all.
        let still = try Sprout.explainer(height: 220, [
            (#""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#, #""grow": { "do": "pulse", "target": "stem" }"#),
            (#""requires": ["drawing.follow", "drawing.turn"]"#, #""requires": ["drawing.turn"]"#),
        ])
        #expect(still.film.stepCameras.allSatisfy { $0 == nil })
        #expect(try camera(still, step: 1) == still.film.cameras["close"])
    }

    @Test func aStepAfterAChangeIsFramedAtTheValuesItBeginsWith() throws {
        let e = try Sprout.explainer()
        let plant = try Sprout.fullGrown()
        let after = try camera(e, step: 2)
        #expect(after.view.contains(plant) || after == e.film.wholeCamera)
        // It holds the whole drawing as the plant stands: the extent includes the full-grown plant.
        #expect(e.film.stepCameras[2] != nil && e.film.stepCameras[2]?.view.contains(plant) == true)
    }

    @Test func theResolversLeadAgreesWithTheFilmsCameraForEachStep() throws {
        for edits: [(String, String)] in [
            [],
            [(#""after": { "say": "after", "actions""#, #""after": { "say": "after", "shot": "close", "actions""#)],
            [(#""grow": { "say": "grow", "shot": "close""#, #""grow": { "say": "grow""#)],
            [(#""after": { "say": "after", "actions""#, #""after": { "say": "after", "shot": "close", "actions""#),
             (#""seed": { "say": "seed", "actions""#, #""seed": { "say": "seed", "shot": "close", "actions""#)],
        ] {
            for height in [220, 150] {
                let e = try Sprout.explainer(height: height, edits)
                for k in e.resolved.steps.indices {
                    let held = k == 0 ? try #require(e.film.camera(e.film.opening)) : try camera(e, step: k - 1)
                    let now = try camera(e, step: k)
                    let same = held.view == now.view && held.focus == now.focus && held.up == now.up
                    #expect((e.resolved.steps[k].lead == 0) == same, "step \(k) of \(edits.count) edits at \(height): lead \(e.resolved.steps[k].lead), \(held.view) to \(now.view)")
                }
            }
        }
    }

    @Test func aShotWithNoNameFramesTheWholeDrawingOverTheChange() throws {
        let e = try Sprout.explainer(height: 220, [(#""grow": { "say": "grow", "shot": "close""#, #""grow": { "say": "grow""#)])
        let plant = try Sprout.fullGrown()
        let c = try camera(e, step: 1)
        #expect(c.view.contains(plant), "the whole picture holds the plant it will grow")
        #expect(c.focus == nil)
        #expect(e.resolved.steps[1].lead > 0, "from the picture at the first step's values to the one over the change")
    }
}

// A shot that follows a changing value (`follow`, section 10.4): the camera is the shot framed with the
// value as it is at each moment.
@MainActor
struct FollowingCameraTests {
    typealias Sprout = SproutDocument

    static func following(height: Int = 220, _ more: [(String, String)] = []) throws -> DocumentExplainer {
        try Sprout.explainer(height: height, Sprout.following + more)
    }

    /// The edit that declares the document's profile, none when `profile` is nil.
    static func declaring(_ profile: String?) -> [(String, String)] {
        profile.map { [(#""id": "sprout","#, #""profile": "\#($0)", "id": "sprout","#)] } ?? []
    }

    /// What a refusal says, or "" when the document is played. The document declares `profile`, the
    /// profile whose motion rules refuse it unless another is given.
    static func refusal(_ edits: [(String, String)], profile: String? = "maths") -> String {
        do {
            _ = try Sprout.explainer(height: 220, Sprout.following + declaring(profile) + edits)
            return ""
        } catch let e as DocumentRefusal {
            return e.description
        } catch {
            return "\(error)"
        }
    }

    /// The `motion` findings of the document played under `profile`, which it must be.
    static func motion(_ edits: [(String, String)], profile: String?) throws -> [DocumentFinding] {
        let e = try Sprout.explainer(height: 220, Sprout.following + declaring(profile) + edits)
        return e.resolved.findings.filter { $0.code == .motion }
    }

    /// The plant's box with `g` at `g`, as a document that starts there draws it.
    static func plant(at g: Double, height: Int = 220) throws -> CGRect {
        let e = try Sprout.explainer(height: height, [(#""vars": { "g": 0 }"#, #""vars": { "g": \#(g) }"#)])
        return e.film.painter.instances.filter { ["seed", "stem", "leaf"].contains($0.instance.element) }.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
    }

    @Test func theDocumentReadsWithNoFinding() throws {
        let d = try Sprout.document(Sprout.following)
        #expect(d.conforms && d.findings.allSatisfy { $0.code == .colour }, "\(d.findings)")
    }

    @Test func theCameraAtTheStartOfTheChangeIsTheShotFramedAtZeroAndAtItsEndAtOne() throws {
        let e = try Self.following()
        let follow = try #require(e.film.followCameras[1])
        // The shot framed in a document that starts with g at 0 and at 1.
        let atZero = try #require(Sprout.explainer(height: 220).film.cameras["close"])
        let atOne = try #require(try Sprout.explainer(height: 220, [(#""vars": { "g": 0 }"#, #""vars": { "g": 1 }"#)]).film.cameras["close"])
        #expect(follow.first.view == atZero.view && follow.first.focus == atZero.focus)
        #expect(follow.last.view == atOne.view && follow.last.focus == atOne.focus)
        let lead = e.resolved.steps[1].lead
        #expect(lead > 0)
        // The lead lands on the shot at 0 and the change ends on the shot at 1; the still is that.
        #expect(e.scene(step: 1, at: lead).camera?.view == follow.first.view)
        #expect(e.scene(step: 1, at: lead + 5).camera?.view == follow.last.view)
        #expect(e.still(after: 1).camera?.view == follow.last.view)
        #expect(e.film.camera(step: 1, shot: "close")?.view == follow.last.view)
    }

    @Test func thePlantIsInsideTheViewAndInFocusAtEveryMoment() throws {
        for height in [220, 150] {
            let e = try Self.following(height: height)
            let lead = e.resolved.steps[1].lead
            for t in stride(from: lead, through: lead + 5, by: 0.1) {
                let s = e.scene(step: 1, at: t)
                let c = try #require(s.camera)
                let g = try #require(e.values(step: 1, at: t)["g"])
                let plant = try Self.plant(at: g, height: height)
                #expect(c.view.insetBy(dx: -1e-6, dy: -1e-6).contains(plant), "g \(g): the view \(c.view) holds \(plant)")
                for id in ["stem", "leaf.0", "leaf.1", "seed"] {
                    #expect(c.dimming(of: try #require(s.element(id))) == 0, "\(id) at \(t)")
                }
            }
        }
    }

    @Test func halfwayThroughTheChangeTheViewHoldsThePlantAndIsBetweenTheTwoEnds() throws {
        let e = try Self.following()
        let follow = try #require(e.film.followCameras[1])
        let lead = e.resolved.steps[1].lead
        // The first moment at which g has passed a half.
        var t = lead
        while (e.values(step: 1, at: t)["g"] ?? 0) < 0.5 { t += 0.01 }
        let g = try #require(e.values(step: 1, at: t)["g"])
        let view = try #require(e.scene(step: 1, at: t).camera).view
        #expect(view.contains(try Self.plant(at: g)))
        #expect(view.width > follow.first.view.width && view.width < follow.last.view.width)
    }

    @Test func theCameraHoldsWhenTheValueHolds() throws {
        // A wait for the voice at the end of the change: the camera has landed where it ends.
        let e = try Self.following(height: 220, [(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "hear": { "do": "say", "line": "after", "at": "end(grow)", "wait": "voice" }"#)])
        let step = e.resolved.steps[1]
        let wait = try #require(step.waits.first)
        let held = Motion.wait(heldAt: wait - Motion.beforeWait, in: step.waits)
        #expect(held == wait)
        let follow = try #require(e.film.followCameras[1])
        #expect(e.camera(1, at: wait - Motion.beforeWait, holdingAt: held) == follow.last)
        #expect(e.camera(1, at: wait - Motion.beforeWait) != follow.last, "played through, the camera is a moment short of it")
        // A wait in the middle of the change: the picture held is the picture at that moment.
        let mid = try Self.following(height: 220, [(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "hear": { "do": "say", "line": "after", "at": 3, "wait": "voice" }"#)])
        let w = try #require(mid.resolved.steps[1].waits.first)
        let t = w - Motion.beforeWait
        let held2 = Motion.wait(heldAt: t, in: mid.resolved.steps[1].waits)
        #expect(mid.camera(1, at: t, holdingAt: held2) == mid.camera(1, at: t))
        let g = try #require(mid.values(step: 1, at: t)["g"])
        #expect(g > 0.3 && g < 1)
        let plantThen = try Self.plant(at: g)
        #expect(mid.camera(1, at: t)?.view.contains(plantThen) == true)
    }

    @Test func aShotThatFollowsATravellingThingIsRefusedAndNamesTheStep() throws {
        let text = #"""
            {
              "format": "chalkscript-explainer", "version": "1.0", "id": "orbit", "title": "Orbit", "sourceLocale": "en-US",
              "requires": ["drawing.follow"],
              "params": { "a": { "type": "int", "min": 0, "max": 3 } },
              "samples": [{ "a": 1 }],
              "vars": { "p": 0 },
              "layouts": { "stage": { "size": [800, 500], "camera": true } },
              "elements": {
                "base": { "kind": "line", "from": [100, 450], "to": [700, 450], "width": 2 },
                "ring": { "kind": "shape", "ellipse": ["200 + 400 * p", 200, 40, 40], "ink": "line", "width": 2 }
              },
              "parts": { "ring": "ring" },
              "shots": { "track": { "frame": ["ring"], "margin": 20, "follow": "p" } },
              "sequence": ["go"],
              "steps": { "go": { "say": "go", "shot": "track", "actions": { "sweep": { "do": "set", "value": "p", "to": 1, "dur": 3 } } } },
              "wording": { "en-US": { "plain": { "go": "It goes round." }, "shared": {} } }
            }
            """#
        let maths = try #require(ExplainerDocument.read(Data(text.replacingOccurrences(of: #""id": "orbit","#, with: #""profile": "maths", "id": "orbit","#).utf8)).document)
        #expect(maths.conforms, "\(maths.findings)")
        do {
            _ = try DocumentExplainer(document: maths, problem: ["a": .number(1)])
            Issue.record("a shot that follows a travelling thing is played")
        } catch let e as DocumentRefusal {
            let f = try #require(e.findings.first)
            #expect(f.code == .motion && f.severity == .error)
            #expect(f.message.contains("step go") && f.message.contains("does not grow or shrink") && f.message.contains("removing follow"), "\(f.message)")
            #expect(f.message.contains("draw the view from the traveller"), "\(f.message)")
        }
        // With no profile, which is open, it plays with a warning that says why and names the forms that work.
        let doc = try #require(ExplainerDocument.read(Data(text.utf8)).document)
        let played = try DocumentExplainer(document: doc, problem: ["a": .number(1)])
        let advice = try #require(played.resolved.findings.first { $0.code == .motion })
        #expect(played.resolved.findings.filter { $0.code == .motion }.count == 1 && advice.severity == .warning && advice.path == "/steps/go")
        #expect(advice.message.contains("does not grow or shrink") && advice.message.contains("the maths profile refuses this"), "\(advice.message)")
        #expect(advice.message.contains("removing follow from shot track") && advice.message.contains("draw the view from the traveller"), "\(advice.message)")
        // The same document with the follow taken out is framed over the whole path, as before.
        let plain = try #require(ExplainerDocument.read(Data(text.replacingOccurrences(of: #", "follow": "p""#, with: "").utf8)).document)
        let e = try DocumentExplainer(document: plain, problem: ["a": .number(1)])
        #expect(e.film.followCameras.isEmpty)
        let path = try #require(e.film.camera(step: 0, shot: "track"))
        #expect(path.view.contains(CGRect(x: 200, y: 200, width: 440, height: 40)))
    }

    @Test func anActionThatRunsWhileTheCameraFollowsIsRefusedNamingBoth() throws {
        let said = Self.refusal([(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "pop": { "do": "appear", "target": "seed", "at": 2, "dur": 1 }"#)])
        #expect(said.contains("error motion") && said.contains("/steps/grow/actions/pop") && said.contains("/steps/grow/actions/grow"), "\(said)")
        // One that starts when the change is over, or that only says a line, is allowed.
        #expect(Self.refusal([(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "pop": { "do": "pulse", "target": "seed", "at": "end(grow)" }, "line": { "do": "say", "line": "after", "at": 2 }"#)]) == "")
    }

    @Test func anActionThatRunsWhileTheCameraFollowsIsOneWarningNamingEachInOpenAndWithNoProfile() throws {
        let two = [(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }, "pop": { "do": "appear", "target": "seed", "at": 2, "dur": 1 }, "ring": { "do": "pulse", "target": "stem", "at": 3 }"#)]
        for profile in [nil, "open"] {
            let found = try Self.motion(two, profile: profile)
            let f = try #require(found.first)
            #expect(found.count == 1 && f.severity == .warning && f.path == "/steps/grow/actions/grow", "\(profile ?? "none"): \(found)")
            #expect(f.message.contains("/steps/grow/actions/pop") && f.message.contains("/steps/grow/actions/ring"), "\(f.message)")
            #expect(f.message.contains("the maths profile refuses this") && f.message.contains("nothing else runs while the camera follows"), "\(f.message)")
        }
        let maths = Self.refusal(two)
        #expect(maths.contains("error motion") && maths.contains("/steps/grow/actions/pop") && maths.contains("/steps/grow/actions/ring"), "\(maths)")
    }

    @Test func aFollowedChangeShorterThanTheCameraMoveIsRefused() throws {
        let said = Self.refusal([(#""dur": 5"#, #""dur": 0.5"#)])
        #expect(said.contains("error motion") && said.contains("0.5 s") && said.contains("camera's move"), "\(said)")
        #expect(Self.refusal([(#""dur": 5"#, #""dur": 0.9"#)]) == "", "as long as the move is allowed")
        for profile in [nil, "open"] {
            let found = try Self.motion([(#""dur": 5"#, #""dur": 0.5"#)], profile: profile)
            #expect(found.count == 1 && found.first?.severity == .warning && found.first?.message.contains("0.5 s") == true, "\(found)")
        }
    }

    @Test func aFollowedChangeMadeTwiceInAStepIsRefused() throws {
        let said = Self.refusal([(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 0.5, "dur": 2 }, "more": { "do": "set", "value": "g", "to": 1, "at": "end(grow)", "dur": 2 }"#)])
        #expect(said.contains("changes once in a step"), "\(said)")
    }

    @Test func theRulesAPlayerNeedsToDrawAreErrorsInEveryProfile() throws {
        let twice = [(
            #""grow": { "do": "set", "value": "g", "to": 1, "dur": 5, "ease": "easeOut" }"#,
            #""grow": { "do": "set", "value": "g", "to": 0.5, "dur": 2 }, "more": { "do": "set", "value": "g", "to": 1, "at": "end(grow)", "dur": 2 }"#)]
        let noPart = [(#""close": { "frame": ["plant"], "margin": 30"#, #""close": { "margin": 30"#)]
        for profile in ["maths", "open", nil] {
            let name = profile ?? "none"
            let second = Self.refusal(twice, profile: profile)
            #expect(second.contains("error eval") && second.contains("changes once in a step"), "\(name): \(second)")
            let none = Self.refusal(noPart, profile: profile)
            #expect(none.contains("error eval") && none.contains("frames no part or region"), "\(name): \(none)")
        }
    }

    @Test func aShotWithoutMarginWhoseShareOfThePictureStaysTheSameIsRefused() throws {
        let said = Self.refusal([(#""margin": 30"#, #""margin": 0"#)])
        #expect(said.contains("error motion") && said.contains("give the shot a margin"), "\(said)")
        for profile in [nil, "open"] {
            let found = try Self.motion([(#""margin": 30"#, #""margin": 0"#)], profile: profile)
            #expect(found.count == 1 && found.first?.severity == .warning && found.first?.message.contains("give the shot a margin") == true, "\(found)")
        }
    }

    /// The edits that make the shot frame the soil (`half` either side of the stem) and the stem, a
    /// region wider than tall at the start, and `margin` round it.
    static func soilAndStem(half: Int, margin: Int = 30) -> [(String, String)] {
        [(#""parts": { "plant": "seed + stem + leaf" }"#, #""parts": { "plant": "soil + stem" }"#),
         (#""from": [150, 420], "to": [650, 420]"#, #""from": [\#(400 - half), 420], "to": [\#(400 + half), 420]"#),
         (#""margin": 30"#, #""margin": \#(margin)"#)]
    }

    /// A stem rising from the middle of a region wider than tall leaves the region's larger side as it
    /// was until the height overtakes the width. The refusal says that, with the stretch, and not that
    /// the region keeps its size, which its own numbers (260 to 282) contradict.
    @Test func aRegionWiderThanTallThatKeepsItsWidthAtFirstIsRefusedNamingTheFlatStretch() throws {
        let said = Self.refusal(Self.soilAndStem(half: 100))
        #expect(said.contains("goes from 260 to 282"), "\(said)")
        #expect(said.contains("keeps its larger side at 260 from g = 0 to 0.875"), "\(said)")
        #expect(said.contains("a change of 8 percent, where a quarter of the smaller is needed"), "\(said)")
        #expect(said.contains("frame a part that grows from the start of the change") && said.contains("removing follow from shot close"), "\(said)")
        #expect(!said.contains("keeps its size"), "\(said)")
        // With the stem able to rise well past the width, the region grows enough and the shot is followed.
        #expect(Self.refusal(Self.soilAndStem(half: 40)) == "")
    }

    @Test func aRegionThatKeepsItsSizeOverTheWholeChangeIsRefusedAsKeepingIt() throws {
        let said = Self.refusal(Self.soilAndStem(half: 150))
        #expect(said.contains("keeps its size over the whole change (its larger side stays at 360; it does not grow or shrink)"), "\(said)")
        #expect(said.contains("removing follow from shot close") && !said.contains("grows and shrinks"), "\(said)")
        #expect(said.contains("draw the view from the traveller"), "\(said)")
        // Declared open or with no profile, it plays with that one warning, and the share of the picture, which the same
        // region fails too, is not reported on top of it.
        for profile in [nil, "open"] {
            let found = try Self.motion(Self.soilAndStem(half: 150), profile: profile)
            #expect(found.count == 1 && found.first?.severity == .warning && found.first?.path == "/steps/grow", "\(found)")
            #expect(found.first?.message.contains("keeps its size over the whole change") == true && found.first?.message.contains("the maths profile refuses this") == true, "\(found)")
        }
    }

    /// The edits that make the part the stem, which leans round a dip of `dip` at g = 0.5 (a hook straightening), and
    /// a margin of 30.
    static func hook(dip: Double) -> [(String, String)] {
        [(#""parts": { "plant": "seed + stem + leaf" }"#, #""parts": { "plant": "stem" }"#),
         (#""to": [400, "418 - height * g"]"#, #""to": [400, "418 - height * g + \#(dip) * max(0, 1 - abs(g - 0.5) / 0.06)"]"#)]
    }

    @Test func aRegionThatFallsByAHairIsFollowedAndOneThatFallsByFivePercentIsNotAndSaysWhere() throws {
        // A fall of 0.3 percent of the larger side, between two checked values, passes in every profile.
        let hair = Self.hook(dip: 14.2)
        #expect(Self.refusal(hair) == "")
        #expect(try Self.motion(hair, profile: "open").isEmpty)
        // A fall of 4.5 percent is refused, and the finding says from what, to what and at which values.
        let said = Self.refusal(Self.hook(dip: 28.7))
        #expect(said.contains("error motion") && said.contains("grows and shrinks while g changes"), "\(said)")
        #expect(said.contains("its larger side grows from 60 at g = 0 to 156 at g = 0.438 and then falls to 149 at g = 0.469"), "\(said)")
        #expect(said.contains("more than the 2 percent of the largest size reached that a steady zoom allows"), "\(said)")
        let advice = try Self.motion(Self.hook(dip: 28.7), profile: "open")
        #expect(advice.count == 1 && advice.first?.severity == .warning && advice.first?.message.contains("falls to 149 at g = 0.469") == true, "\(advice)")
    }

    @Test func aRegionThatGrowsAndThenShrinksIsRefusedNamingWhereItTurns() throws {
        // The stem leans out to 200 wide at g = 0.5 and back to nothing wide at 1, 100 high.
        let said = Self.refusal([(#""parts": { "plant": "seed + stem + leaf" }"#, #""parts": { "plant": "stem" }"#),
                                 (#""to": [400, "418 - height * g"]"#, #""to": ["400 + 400 * min(g, 1 - g)", "418 - 100 * g"]"#)])
        #expect(said.contains("grows and shrinks while g changes"), "\(said)")
        #expect(said.contains("its larger side grows from 60 at g = 0 to 260 at g = 0.5 and then falls to 248 at g = 0.531"), "\(said)")
        #expect(said.contains("removing follow from shot close") && !said.contains("keeps its size"), "\(said)")
    }

    @Test func aRegionThatGrowsSteadilyByLessThanAQuarterIsRefusedSaying() throws {
        // A stem 600 high that rises to 700: its larger side grows from 600 to 700 at every value, by 17 percent.
        let said = Self.refusal([(#""parts": { "plant": "seed + stem + leaf" }"#, #""parts": { "plant": "stem" }"#),
                                 (#""to": [400, "418 - height * g"]"#, #""to": [400, "418 - 600 - 100 * g"]"#), (#""margin": 30"#, #""margin": 0"#)])
        #expect(said.contains("grows steadily, but not enough (its larger side goes from 600 to 700, a change of 17 percent, where a quarter of the smaller is needed)"), "\(said)")
        #expect(!said.contains("keeps its size"), "\(said)")
    }

    @Test func aFollowNamingNoVarsValueIsAReferenceError() throws {
        let d = try Sprout.document([(#""margin": 30 }"#, #""margin": 30, "follow": "h" }"#)])
        let found = d.findings.filter { $0.code == .ref && $0.path == "/shots/close/follow" }
        #expect(found.count == 1 && found.first?.severity == .error && found.first?.message.contains("no vars value 'h'") == true, "\(d.findings)")
        #expect(!d.conforms)
        let number = try Sprout.document([(#""margin": 30 }"#, #""margin": 30, "follow": 3 }"#)])
        #expect(number.findings.contains { $0.code == .schema && $0.path == "/shots/close/follow" })
    }

    @Test func aFollowNoStepThatPlaysInTheShotChangesIsAWarning() throws {
        let d = try Sprout.document(Sprout.following + [(#""grow": { "say": "grow", "shot": "close""#, #""grow": { "say": "grow", "shot": "wide""#),
            (#""shots": {"#, #""shots": { "wide": { "frame": ["plant"], "margin": 30 },"#)])
        let found = d.findings.filter { $0.path == "/shots/close/follow" }
        #expect(found.count == 1 && found.first?.severity == .warning && found.first?.code == .ref, "\(d.findings)")
        #expect(d.conforms, "a warning does not stop the document playing")
    }

    @Test func theSpikesPicturesAtTheMomentsItsSheetShowsAreTheSame() throws {
        // The grow step of the sprout at height 220, the lead and the change, as the spike measured it.
        let e = try Self.following()
        func view(_ t: Double) throws -> CGRect { try #require(e.scene(step: 1, at: t).camera).view }
        func near(_ r: CGRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
            abs(r.minX - x) < 0.06 && abs(r.minY - y) < 0.06 && abs(r.width - w) < 0.06 && abs(r.height - h) < 0.06
        }
        let (a, b, c) = (try view(0.9), try view(2.9 + 0.9 - 0.9 + 0.0), try view(5.9))
        #expect(near(a, 337.6, 380.0, 124.8, 78.0), "\(a)")
        #expect(near(b, 233.8, 250.2, 332.4, 207.8), "\(b)")
        #expect(near(c, 154.8, 151.6, 490.3, 306.4), "\(c)")
        #expect(abs((e.values(step: 1, at: 2.9)["g"] ?? 0) - 0.571) < 0.001)
    }

    @Test func aDocumentWithoutFollowIsFramedAsBefore() throws {
        let e = try Sprout.explainer()
        #expect(e.film.followCameras.isEmpty)
        let follow = try Self.following()
        let over = try #require(e.film.camera(step: 1, shot: "close"))
        let end = try #require(follow.film.camera(step: 1, shot: "close"))
        #expect(over.view == end.view, "framed over the whole change, it is where the following camera ends, though it sits there throughout")
        #expect(e.scene(step: 1, at: e.resolved.steps[1].lead).camera?.view != follow.scene(step: 1, at: follow.resolved.steps[1].lead).camera?.view)
    }
}

// A step that cuts to its shot, and what the camera dims (sections 10.3 and 12.5 of the format's
// reference, EXP-18): a step with `"camera": "cut"` has no lead, and an element whose bounds
// contain the shot's region is not dimmed.

@MainActor
struct CutCameraTests {
    /// Two dots far apart, a rectangle over the whole drawing, and one over its left part. Step
    /// `go` cuts to the shot on the right dot, `back` moves to the left, and `again` is `like` `go`.
    static let source = #"""
        {
          "format": "chalkscript-explainer", "version": "1.0", "id": "cut", "title": "Cut", "sourceLocale": "en-US",
          "params": { "a": { "type": "int", "min": 1, "max": 1 } }, "samples": [{ "a": 1 }],
          "layouts": { "stage": { "size": [600, 400], "camera": true } },
          "elements": {
            "cover": { "kind": "shape", "rect": [-100, -100, 900, 700], "fill": "text", "z": 0 },
            "half": { "kind": "shape", "rect": [0, 0, 300, 400], "fill": "text", "z": 1 },
            "west": { "kind": "shape", "ellipse": [90, 90, 20, 20], "fill": "text", "z": 2 },
            "east": { "kind": "shape", "ellipse": [490, 290, 20, 20], "fill": "text", "z": 2 }
          },
          "parts": { "west": "west", "east": "east" },
          "shots": {
            "onLeft": { "frame": ["west"], "margin": 40 },
            "onRight": { "frame": ["east"], "margin": 40 },
            "turned": { "frame": ["east"], "margin": 40, "up": 30 }
          },
          "opening": "onLeft",
          "sequence": ["first", "go", "back", "again", "stay"],
          "steps": {
            "first": { "say": "line", "shot": "onLeft", "actions": { "ping": { "do": "pulse", "target": "west" } } },
            "go": { "say": "line", "shot": "onRight", "camera": "cut", "actions": { "ping": { "do": "pulse", "target": "east" } } },
            "back": { "say": "line", "shot": "onLeft", "actions": { "ping": { "do": "pulse", "target": "west" } } },
            "again": { "like": "go" },
            "stay": { "say": "line", "camera": "cut", "actions": { "ping": { "do": "pulse", "target": "east" } } }
          },
          "wording": { "en-US": { "plain": { "line": "Look." } } }
        }
        """#

    static func explainer(_ edits: [(String, String)] = []) throws -> DocumentExplainer {
        var text = source
        for (old, new) in edits {
            #expect(text.contains(old), "\(old)")
            text = text.replacingOccurrences(of: old, with: new)
        }
        let r = ExplainerDocument.read(Data(text.utf8))
        let d = try #require(r.document)
        #expect(r.conforms && r.findings.isEmpty, "\(r.findings)")
        return try DocumentExplainer(document: d, problem: DocumentFixture.values(("a", 1)))
    }

    @Test func aStepThatCutsHasNoLeadAndItsActionsStartAtZero() throws {
        let e = try Self.explainer()
        let go = e.resolved.steps[1]
        #expect(go.lead == 0 && go.cuts)
        #expect(go.actions.first?.start == 0)
        #expect(go.duration == go.timeline + go.hold)
        // The same step without the key moves, so its actions start after the lead.
        let moving = try Self.explainer([(#""shot": "onRight", "camera": "cut""#, #""shot": "onRight""#)]).resolved.steps[1]
        #expect(moving.lead > 0 && !moving.cuts)
        #expect(moving.actions.first?.start == moving.lead)
        #expect(moving.duration == go.duration + moving.lead)
        // A step that moves back is unchanged, whatever the step before did.
        let back = e.resolved.steps[2]
        #expect(back.lead > 0 && !back.cuts)
    }

    @Test func aCutsFirstFrameIsFramedOnItsShotAndAMovesIsNot() throws {
        let e = try Self.explainer()
        let onRight = try #require(e.film.camera("onRight"))
        let onLeft = try #require(e.film.camera("onLeft"))
        #expect(onRight.view != onLeft.view)
        #expect(try #require(e.scene(step: 1, at: 0).camera) == onRight, "the first frame of the cut")
        #expect(try #require(e.scene(step: 1, at: 0.4).camera) == onRight)
        #expect(try #require(e.scene(step: 1, at: e.resolved.steps[1].duration).camera) == onRight)
        // The step that moves back starts on the shot before it, and reaches its own after its lead.
        let back = e.resolved.steps[2]
        #expect(try #require(e.scene(step: 2, at: 0).camera) == onRight)
        #expect(try #require(e.scene(step: 2, at: back.lead).camera) == onLeft)
        // The step after it, a `like` of the cut, cuts back to the right.
        #expect(e.resolved.steps[3].lead == 0 && e.resolved.steps[3].cuts)
        #expect(try #require(e.scene(step: 3, at: 0).camera) == onRight)
    }

    @Test func aCutInAStepWhoseShotDoesNotChangeChangesNothing() throws {
        let e = try Self.explainer()
        let stay = e.resolved.steps[4]
        #expect(stay.lead == 0 && !stay.cuts, "the camera was already there, so nothing is cut")
        #expect(try #require(e.scene(step: 4, at: 0).camera) == e.film.camera("onRight"))
    }

    @Test func aDocumentWithoutTheKeyIsNotChanged() throws {
        let plain = try Self.explainer([(#", "camera": "cut""#, "")])
        #expect(plain.resolved.steps.allSatisfy { !$0.cuts })
        #expect(plain.resolved.steps[1].lead == plain.resolved.steps[2].lead && plain.resolved.steps[1].lead > 0)
    }

    @Test func theCameraKeyIsCutAndNothingElse() throws {
        let source = Self.source.replacingOccurrences(of: #""camera": "cut", "actions": { "ping": { "do": "pulse", "target": "east" } } },"#, with: #""camera": "fade", "actions": { "ping": { "do": "pulse", "target": "east" } } },"#)
        let r = read(source)
        has(r, .error, .schema, "/steps/go/camera", "not one of cut")
        let number = read(Self.source.replacingOccurrences(of: #""camera": "cut", "actions": { "ping": { "do": "pulse", "target": "east" } } },"#, with: #""camera": 3, "actions": { "ping": { "do": "pulse", "target": "east" } } },"#))
        has(number, .error, .schema, "/steps/go/camera", "not a string")
    }

    @Test func aRectangleCoveringTheDrawingIsNotDimmedInAnOffCentreShot() throws {
        let e = try Self.explainer()
        let scene = e.still(after: 1)
        let camera = try #require(scene.camera)
        let focus = try #require(camera.focus)
        #expect(camera.dim > 0 && focus.midX > 400 && focus.midY > 250, "the shot is off-centre")
        func dimming(_ id: String) throws -> Double { camera.dimming(of: try #require(scene.element(id))) }
        #expect(try dimming("cover") == 0, "its bounds contain the shot's region")
        #expect(try dimming("half") == camera.dim, "a rectangle that does not reach the shot is dimmed by its middle, as before")
        #expect(try dimming("west") == camera.dim)
        #expect(try dimming("east") == 0)
    }

    @Test func aCoverIsNotDimmedInATurnedShotEither() throws {
        let e = try Self.explainer()
        let turned = try #require(e.film.camera("turned"))
        #expect(turned.up == 30 && turned.dim > 0)
        let scene = e.still(after: 1)
        func dimming(_ id: String) throws -> Double { turned.dimming(of: try #require(scene.element(id))) }
        #expect(try dimming("cover") == 0)
        #expect(try dimming("half") == turned.dim)
        // A rectangle that holds the focus's middle but not its corners, in the turned frame, is dimmed by its middle: not at all.
        let focus = try #require(turned.focus)
        let small = CGRect(x: focus.midX - 2, y: focus.midY - 2, width: 4, height: 4)
        #expect(turned.dimming(of: SceneElement("small", .target(small))) == 0)
        // Its middle outside the focus keeps the dimming, as before.
        let out = CGRect(x: focus.midX + 300, y: focus.midY + 300, width: 4, height: 4)
        #expect(turned.dimming(of: SceneElement("out", .target(out))) == turned.dim)
    }

    @Test func aRectangleThatEdgesTheShotsRegionExactlyCoversIt() throws {
        let e = try Self.explainer()
        let camera = try #require(e.film.camera("onRight"))
        let focus = try #require(camera.focus)
        let near = CGRect(x: focus.minX, y: focus.minY, width: focus.width, height: focus.height)
        #expect(camera.dimming(of: SceneElement("exact", .target(near))) == 0)
        // A point-like element never contains a region, and keeps its dimming.
        let far = SceneElement("far", .label("far", at: CGPoint(x: 0, y: 0)))
        #expect(camera.dimming(of: far) == camera.dim)
    }
}
