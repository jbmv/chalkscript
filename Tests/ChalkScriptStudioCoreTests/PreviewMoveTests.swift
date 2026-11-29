import ChalkScript
import struct ChalkScript.Scene
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ChalkScriptStudioCore

/// The window's picture while the camera moves in space, previewed at a shape other than the layout's (EXP-17,
/// EXP-18): the scene is widened round its picture, and the picture must not move when a move begins or ends.
@MainActor
struct PreviewMoveTests {
    /// A layout of 880 by 800 made for every preset, a flat shot, a shot tilted up to a panel with a backdrop, and
    /// one tilted less without a backdrop: `look` moves into the backdrop's shot and `back` out of it.
    private let source = #"""
    {"format":"chalkscript-explainer","version":"1.0","id":"sky","title":"Sky","sourceLocale":"en-US","requires":["drawing.planes"],"params":{},"samples":[{}],"areas":[{"layout":"stage","ratio":[0.6,2.2]}],"layouts":{"stage":{"size":[880,800],"camera":true}},"planes":{"sky":{"origin":[815,815],"at":[295,260],"toward":270,"tilt":90}},"elements":{"grid":{"kind":"line","repeat":9,"from":[-400,"100 * i + 100"],"to":[1900,"100 * i + 100"],"ink":"line","width":4,"z":-5},"posts":{"kind":"line","repeat":9,"from":["200 * i - 100",0],"to":["200 * i - 100",900],"ink":"line","width":4,"z":-5},"earth":{"kind":"shape","ellipse":[758,228,64,64],"fill":"text"},"orbit":{"kind":"shape","points":[{"arc":[790,260,150],"from":270,"to":-90}],"ink":"muted","width":2},"card":{"kind":"shape","rect":[490,450,650,365],"corner":18,"fill":"sheet","ink":"line","width":3,"plane":"sky","z":-1},"disc":{"kind":"shape","ellipse":[615,530,190,190],"fill":"text","ink":"line","plane":"sky"}},"parts":{"home":"earth","top":"earth + orbit","sky":"card + disc"},"shots":{"system":{"frame":["top"],"margin":30},"dive":{"frame":["home"],"margin":60,"up":270},"sky":{"frame":["sky"],"margin":15,"plane":"sky","up":270,"tilt":90,"backdrop":"muted"},"overview":{"frame":["top"],"margin":20,"up":270,"tilt":55}},"opening":"system","sequence":["meet","dive","look","back"],"steps":{"meet":{"say":"line","shot":"system"},"dive":{"say":"line","shot":"dive"},"look":{"say":"line","shot":"sky"},"back":{"say":"line","shot":"overview"}},"wording":{"en-US":{"plain":{"line":"Look."}}}}
    """#

    private func project() throws -> TemporaryProject {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sky-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("sky.explainer")
        try Data(source.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try TemporaryProject(examples: [file])
    }

    /// `scene` as the window's drawing draws it in a drawing area of `area` points, in grey levels, one per point.
    private func grey(_ scene: Scene, _ use: AreaUse?, _ area: CGSize) throws -> [UInt8] {
        let sheet = ExplainerStyle.standard.palette(dark: false).sheet.color
        let renderer = ImageRenderer(content: ExplainerStage(scene: scene, areaUse: use).frame(width: area.width, height: area.height)
            .background(sheet).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let (w, h) = (Int(area.width), Int(area.height))
        var bytes = [UInt8](repeating: 0, count: w * h)
        let context = try #require(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return bytes
    }

    /// How far `b`, a picture `w` points wide, is moved against `a`, across or up and down: the move of up to 200
    /// points along one axis that matches the two pictures best where they overlap, measured on every fourth point.
    /// A frame's own motion of the camera moves the picture by a point or two; a picture drawn in another place
    /// moves it by the width of a band.
    private func shift(_ a: [UInt8], _ b: [UInt8], width w: Int) -> (dx: Int, dy: Int) {
        let h = a.count / w
        func mismatch(_ dx: Int, _ dy: Int) -> Double {
            var total = 0, count = 0
            for y in stride(from: max(0, -dy), to: min(h, h - dy), by: 4) {
                for x in stride(from: max(0, -dx), to: min(w, w - dx), by: 4) {
                    total += abs(Int(a[y * w + x]) - Int(b[(y + dy) * w + x + dx]))
                    count += 1
                }
            }
            return count == 0 ? .infinity : Double(total) / Double(count)
        }
        var best = (dx: 0, dy: 0), least = mismatch(0, 0)
        for d in stride(from: -200, through: 200, by: 2) where d != 0 {
            for (dx, dy) in [(d, 0), (0, d)] {
                let m = mismatch(dx, dy)
                if m < least { (best, least) = ((dx, dy), m) }
            }
        }
        return best
    }

    @Test func thePictureStaysWhereItIsAsAMoveInSpaceBeginsAndEndsInAPreviewOfAnotherShape() throws {
        let model = try openModel(try project())
        model.select("sky")
        let frame = 1.0 / 60
        // The drawing areas the caption below and beside leave in a window, and each preset previewed in them.
        for pane in [CGSize(width: 900, height: 430), CGSize(width: 560, height: 640)] {
            for preset in Preset.allCases {
                model.setPreview(.ratio(preset.nominal))
                let player = try #require(model.player)
                player.layOut(for: pane)
                for (step, name) in [(2, "look"), (3, "back")] {
                    player.show(step: step)
                    var previous = player.scene
                    var edges = 0
                    for _ in 0..<Int(4 / frame) {
                        player.advance(by: frame)
                        let now = player.scene
                        defer { previous = now }
                        // A frame where a move in space begins or ends, and where a backdrop begins or ends.
                        let moving = (previous.camera?.blend != nil, now.camera?.blend != nil)
                        let backdrop = (previous.camera?.backdrops.isEmpty ?? true, now.camera?.backdrops.isEmpty ?? true)
                        guard moving.0 != moving.1 || backdrop.0 != backdrop.1 else { continue }
                        edges += 1
                        let moved = shift(try grey(previous, player.areaUse, pane), try grey(now, player.areaUse, pane), width: Int(pane.width))
                        #expect(abs(moved.dx) <= 2 && abs(moved.dy) <= 2,
                                "\(preset.title) in \(pane), \(name): the picture moves by \(moved) as a move \(moving.1 ? "begins" : "ends")")
                    }
                    #expect(edges >= 2, "\(preset.title) in \(pane), \(name): the move began and ended (\(edges))")
                }
            }
        }
    }
}
