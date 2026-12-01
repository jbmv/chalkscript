#if os(macOS)
import ChalkScript
import struct ChalkScript.Scene
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The small picture of a step's still, or of a moment of the step, that `step.show` returns when asked (section 6.6 of the
/// helper protocol): laid out for the area of the shape asked for whose longer side is 480
/// points, at one pixel per point because it is sent to a model, in the appearance asked for when the
/// document is made for it and otherwise in the appearance it is made for (EXP-20). For a
/// shape the document does not declare, the drawing is laid out for the nearest declared shape,
/// scaled, centred and framed inside that area (EXP-17).
enum StepPicture {
    static let longerSide: Double = 480

    struct Picture {
        var png: Data
        /// The ratio of the area the picture is laid out for.
        var ratio: Double
        /// The ratio of the shape drawn in it when that is not the same: a shape the document is
        /// not made for.
        var drawn: Double?
        /// The layout drawn.
        var layout: String
        /// The appearance asked for and the one drawn in.
        var appearance: AppearanceUse
        /// What the camera shows in the picture, and how much of the area the layout fills.
        var camera: DocumentExplainer.CameraReport?
    }

    /// The longest the stand-in player's clock moves at once on its way to a moment, in seconds.
    static let tick = 1.0 / 240

    /// The picture `moment` seconds into step `step` as the window plays it with the stand-in
    /// voice, which are the seconds of the step's timeline: the step is played, without being
    /// shown, by a player whose clock is moved to the moment, so that the clock is held for the
    /// voice as it is in the window and a moment inside a hold is the picture before the wait.
    /// With `reduceMotion` the player has Reduce Motion on, as the window's has (EXP-11).
    @MainActor
    static func scene(_ shaped: ShapedExplainer, area: CGSize, step: Int, atPlayed moment: Double, reduceMotion: Bool = false) -> Scene {
        let player = ExplainerPlayer(explainer: shaped, voice: EstimatedVoice(), reduceMotion: reduceMotion, drivesItself: false)
        player.layOut(for: area)
        player.show(step: step)
        var clock = 0.0
        while clock < moment - 1e-9, case .playing = player.phase {
            let d = min(tick, moment - clock)
            player.advance(by: d)
            clock += d
        }
        return player.scene
    }

    /// The explainer laid out for the area of shape `ratio`, as `png` draws it.
    @MainActor
    private static func laid(_ explainer: DocumentExplainer, ratio: Double) -> ShapedExplainer? {
        ShapedExplainer(explainer, ratio: ratio).laidOutExplainer(for: Shapes.area(ratio: ratio, longerSide: longerSide)) as? ShapedExplainer
    }

    /// The seconds of the step's own clock that `moment` as played is, which is its end for the still, and for
    /// Reduce Motion everywhere.
    @MainActor
    private static func clock(_ shown: DocumentExplainer, step: Int, at moment: Double?, reduceMotion: Bool) -> Double {
        reduceMotion ? .infinity : moment.map { StepTimeline.clock(shown, step: step, atPlayed: $0) } ?? .infinity
    }

    /// What the camera shows in the picture `png` makes of the moment, found without drawing it.
    @MainActor
    static func camera(
        _ explainer: DocumentExplainer, step: Int, at moment: Double? = nil, reduceMotion: Bool = false, ratio: Double
    ) -> DocumentExplainer.CameraReport? {
        guard let laid = laid(explainer, ratio: ratio) else { return nil }
        return laid.shown.cameraReport(step: step, at: clock(laid.shown, step: step, at: moment, reduceMotion: reduceMotion), areaRatio: ratio)
    }

    /// The instances at an edge of the picture `png` makes, found without drawing it; nil where the layout has no
    /// camera or the shot is seen in space.
    @MainActor
    static func edges(_ explainer: DocumentExplainer, step: Int, at moment: Double? = nil, reduceMotion: Bool = false, ratio: Double) -> [PictureEdge]? {
        guard let laid = laid(explainer, ratio: ratio) else { return nil }
        return laid.shown.pictureEdges(step: step, at: clock(laid.shown, step: step, at: moment, reduceMotion: reduceMotion))
    }

    /// The boxes the instances of the picture `png` makes are drawn in, in the drawing's units.
    @MainActor
    static func bounds(
        _ explainer: DocumentExplainer, step: Int, at moment: Double? = nil, reduceMotion: Bool = false, ratio: Double, of names: [String]?
    ) -> [DocumentExplainer.DrawnBox] {
        guard let laid = laid(explainer, ratio: ratio) else { return [] }
        return laid.shown.drawnBoxes(step: step, at: clock(laid.shown, step: step, at: moment, reduceMotion: reduceMotion), of: names)
    }

    /// The cells of a sheet of `count` moments: columns and rows, and the width and height of one cell's picture
    /// for an area of shape `ratio`, so that the sheet's longer side is `longerSide` points at most. Each cell has
    /// a line of `label` points under it, and `gap` lies between cells.
    static func cells(count: Int, ratio: Double, label: Double, gap: Double) -> (columns: Int, rows: Int, width: Double, height: Double) {
        let columns = count <= 3 ? count : count == 4 ? 2 : 3
        let rows = (count + columns - 1) / columns
        let byWidth = (longerSide - gap * Double(columns - 1)) / Double(columns)
        let byHeight = (longerSide - gap * Double(rows - 1) - label * Double(rows)) / Double(rows) * ratio
        let width = min(byWidth, byHeight).rounded(.down)
        return (columns, rows, width, (width / ratio).rounded(.down))
    }

    /// One picture of several moments of step `step`, each as `png` draws it, in a grid with each moment written
    /// under it; `moments` are as `png`'s `at`, nil for the step's still, and `labels` the seconds written. It
    /// is no larger than one picture.
    @MainActor
    static func sheet(
        _ explainer: DocumentExplainer, step: Int, at moments: [Double?], labels: [Double], reduceMotion: Bool = false, ratio: Double,
        appearance asked: Appearance
    ) -> Picture? {
        let area = Shapes.area(ratio: ratio, longerSide: longerSide)
        guard let laid = ShapedExplainer(explainer, ratio: ratio).laidOutExplainer(for: area) as? ShapedExplainer else { return nil }
        let used = laid.use?.used ?? area
        let appearance = Appearance.use(asked: asked, madeFor: explainer.appearances)
        let palette = ExplainerStyle.standard.palette(dark: appearance.used.isDark)
        let (columns, rows, width, height) = cells(count: moments.count, ratio: ratio, label: 12, gap: 4)
        let scenes: [Scene] = moments.map { moment in
            (reduceMotion ? moment ?? 0 : moment).map {
                scene(ShapedExplainer(explainer, ratio: ratio), area: area, step: step, atPlayed: $0, reduceMotion: reduceMotion)
            } ?? laid.still(after: step)
        }
        let view = VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(alignment: .top, spacing: 4) {
                    ForEach(0..<columns, id: \.self) { c in
                        let k = r * columns + c
                        if k < scenes.count {
                            VStack(spacing: 0) {
                                ExplainerStage(scene: scenes[k]).frame(width: width, height: height).background(palette.sheet.color)
                                Text(String(format: "%.1f s", labels[k])).font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.ink.color).frame(width: width, height: 12)
                            }
                        }
                    }
                }
            }
        }
        .background(palette.paper.color)
        .environment(\.colorScheme, appearance.used.isDark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { return nil }
        let drawn = Shapes.ratio(used)
        let differs = drawn.map { abs($0 - ratio) >= 0.005 } ?? false
        return Picture(png: data as Data, ratio: ratio, drawn: differs ? drawn : nil, layout: laid.shown.resolved.layout, appearance: appearance, camera: nil)
    }

    /// The picture of step `step`: its still, or, with `moment`, the picture that many seconds
    /// into it as played. With `reduceMotion` it is the picture a player with Reduce Motion on
    /// shows while the step plays, at `moment` or at the step's start.
    @MainActor
    static func png(
        _ explainer: DocumentExplainer, step: Int, at moment: Double? = nil, reduceMotion: Bool = false, ratio: Double,
        appearance asked: Appearance
    ) -> Picture? {
        let area = Shapes.area(ratio: ratio, longerSide: longerSide)
        // As the window shows a preview: the area is the shape asked for, and a drawing laid out
        // for another shape is scaled, centred and framed in it.
        guard let laid = ShapedExplainer(explainer, ratio: ratio).laidOutExplainer(for: area) as? ShapedExplainer else { return nil }
        let used = laid.use?.used ?? area
        let played = reduceMotion ? moment ?? 0 : moment
        let scene = played.map {
            scene(ShapedExplainer(explainer, ratio: ratio), area: area, step: step, atPlayed: $0, reduceMotion: reduceMotion)
        } ?? laid.still(after: step)
        let drawn = Shapes.ratio(used)
        let appearance = Appearance.use(asked: asked, madeFor: explainer.appearances)
        guard let data = render(scene, area: area, appearance: appearance) else { return nil }
        let differs = drawn.map { abs($0 - ratio) >= 0.005 } ?? false
        // With Reduce Motion the camera is on the step's end at every moment.
        let clock = reduceMotion ? .infinity : moment.map { StepTimeline.clock(laid.shown, step: step, atPlayed: $0) } ?? .infinity
        let camera = laid.shown.cameraReport(step: step, at: clock, areaRatio: ratio)
        return Picture(
            png: data, ratio: ratio, drawn: differs ? drawn : nil, layout: laid.shown.resolved.layout, appearance: appearance, camera: camera)
    }

    /// `scene` drawn in an area of `area` points, as a PNG at one pixel per point.
    @MainActor
    private static func render(_ scene: Scene, area: CGSize, appearance: AppearanceUse) -> Data? {
        let palette = ExplainerStyle.standard.palette(dark: appearance.used.isDark)
        let size = CGSize(width: area.width.rounded(), height: area.height.rounded())
        let view = ExplainerStage(scene: scene)
            .frame(width: size.width, height: size.height)
            .background(palette.sheet.color)
            .environment(\.colorScheme, appearance.used.isDark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { return nil }
        return data as Data
    }

    /// What What if? shows with the bound value held at `value`, laid out for the area of shape `ratio` as the window lays out a
    /// document's parts.
    struct WhatIfView {
        /// The picture as drawn, framed for the shape asked for, and the scene before framing.
        var scene: Scene
        var texts: [WhatIfTrial.Shown]
        var layout: String
        /// The ratio of the shape drawn in the area when it is not the shape asked for.
        var drawn: Double?
        var appearances: Set<Appearance>
        var area: CGSize
    }

    @MainActor
    static func whatIf(_ guided: GuidedDocument, value: Double, ratio: Double) -> WhatIfView? {
        let area = Shapes.area(ratio: ratio, longerSide: longerSide)
        let laid = ShapedGuided(guided, ratio: ratio).laidOut(for: area)
        guard let state = laid.shown.whatIfState(at: value) else { return nil }
        let bare = laid.shown.picture(whatIf: state)
        let drawn = laid.frame?.use.flatMap { Shapes.ratio($0.used) }
        let differs = drawn.map { abs($0 - ratio) >= 0.005 } ?? false
        return WhatIfView(
            scene: laid.frame?.framed(bare) ?? bare, texts: WhatIfTrial.texts(in: bare), layout: laid.shown.explainer.resolved.layout,
            drawn: differs ? drawn : nil, appearances: laid.shown.explainer.appearances, area: area)
    }

    /// The picture of What if?'s view, in the appearance asked for where the document is made for it.
    @MainActor
    static func png(_ view: WhatIfView, ratio: Double, appearance asked: Appearance) -> Picture? {
        let appearance = Appearance.use(asked: asked, madeFor: view.appearances)
        guard let data = render(view.scene, area: view.area, appearance: appearance) else { return nil }
        return Picture(png: data, ratio: ratio, drawn: view.drawn, layout: view.layout, appearance: appearance, camera: nil)
    }
}
#endif
