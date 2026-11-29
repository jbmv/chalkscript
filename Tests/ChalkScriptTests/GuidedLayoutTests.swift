import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ChalkScript

// The child version's screen in the spaces the watched steps' screen is laid out in (EXP-17):
// its own cut-off, the height its column needs where it is narrow; the drawing area it says it
// gives against the one it gives; and, from pictures of it, that nothing is drawn against the
// card's edges and that no part's name is cut short or set smaller.

@MainActor
struct GuidedLayoutTests {
    static let palette = ExplainerStyle.standard.palette(dark: false)

    /// A picture's pixels, one for each point, rows from the top.
    struct Pixels {
        let width: Int, height: Int
        let bytes: [UInt8]

        init?(_ image: CGImage?) {
            guard let image else { return nil }
            width = image.width
            height = image.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
                guard let c = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            guard drawn else { return nil }
            bytes = pixels
        }

        func isColour(_ colour: RGB, x: Int, y: Int, within d: Int = 3) -> Bool {
            let i = (y * width + x) * 4
            let want = [colour.red, colour.green, colour.blue].map { Int(($0 * 255).rounded()) }
            return (0..<3).allSatisfy { abs(Int(bytes[i + $0]) - want[$0]) <= d }
        }

        /// The columns of `rect` that hold a pixel of `colour`: the first and the last.
        func extent(of colour: RGB, in rect: CGRect) -> ClosedRange<Int>? {
            var first = Int.max, last = -1
            for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY), height) {
                for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX), width) where isColour(colour, x: x, y: y) {
                    first = min(first, x)
                    last = max(last, x)
                }
            }
            return last < 0 ? nil : first...last
        }

        /// How many pixels of `rect` are not `sheet`, the sheet's colour.
        func marks(in rect: CGRect, sheet: RGB) -> Int {
            var n = 0
            for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY), height) {
                for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX), width) where !isColour(sheet, x: x, y: y) {
                    n += 1
                }
            }
            return n
        }
    }

    /// A player at a moment of the lesson: `ready`; `why`, a watched step that offers Why? beside
    /// Next; `last`, the last watched step, which offers Do it with me; `start`, do it with me
    /// before it begins; and `miss`, a step the learner does after two misses, with a hint of
    /// two sentences, a tally and Show me.
    static func player(_ moment: String, asks: Bool = false) -> GuidedPlayer {
        let v = RecordingVoice()
        let p = GuidedPlayer(lesson: BarExplainer.lesson(asks: asks), voice: v, labels: Fixture.guidedLabels, drivesItself: false)
        switch moment {
        case "why", "last":
            for _ in 0..<8 where moment == "why" ? !p.whyOffered : p.primaryControl != .doWithMe {
                p.press(.primary)
                p.settle(v)
            }
        case "start":
            p.jump(to: .doWithMe)
        case "miss":
            p.jump(to: .doWithMe)
            p.press(.primary)
            var frames = 0
            while p.phase != .doing(1), frames < 20_000 {
                v.finish()
                p.advance(by: 1.0 / 60)
                frames += 1
            }
            v.finish()
            p.mark(.tap(CGPoint(x: 900, y: 500)))
            p.mark(.tap(CGPoint(x: 900, y: 500)))
        default: break
        }
        return p
    }

    static func picture(_ player: GuidedPlayer, _ space: CGSize, _ arrangement: ScreenArrangement, dotsJump: Bool = false) -> Pixels? {
        Pixels(ArrangementTests.render(GuidedView(player: player, forceStill: true, dotsJump: dotsJump, arrangement: arrangement), space))
    }

    func plan(_ w: CGFloat, _ h: CGFloat, _ a: ScreenArrangement, _ content: ScreenContent = .guided(question: false)) -> ScreenPlan {
        ScreenPlan.choose(for: CGSize(width: w, height: h), hand: .right, arrangement: a, content: content)
    }

    // MARK: the cut-offs

    @Test func theMomentsAreWhatTheyAreNamed() {
        #expect(Self.player("why").whyOffered && Self.player("why").primaryControl == .next)
        #expect(Self.player("last").primaryControl == .doWithMe)
        #expect(Self.player("start").part == .doWithMe && Self.player("start").primaryControl == .start)
        let miss = Self.player("miss", asks: true)
        #expect(miss.showMeOffered && miss.showMeUrged && miss.primaryControl == nil && miss.tally != nil && miss.question != nil)
        #expect(miss.note?.display == "Touch the end of the bar. Or tap Show me.")
    }

    /// The child version's narrow column needs 451 points of height; either side of it, and
    /// either side of the width from which the column is 340 points wide and needs no more
    /// than the watched steps' screen does.
    @Test func theChildVersionsNarrowColumnNeedsItsHeight() {
        #expect(ScreenPlan.guidedNarrowColumnLeast == 451)
        for content in [ScreenContent.guided(question: false), .guided(question: true)] {
            // The narrowest column, in the space a window of the studio's least size gives.
            #expect(plan(448, 420, .captionBeside, content) == .stacked)
            #expect(plan(448, 420, .automatic, content) == .stacked)
            #expect(plan(448, 450, .captionBeside, content) == .stacked)
            #expect(plan(448, 451, .captionBeside, content) == .column(width: 202, onLeft: false))
            // Wider than tall, so Automatic follows the same height.
            #expect(plan(700, 450, .automatic, content) == .stacked)
            #expect(plan(700, 451, .automatic, content) == .column(width: 315, onLeft: false))
            #expect(plan(700, 450, .captionBeside, content) == .stacked && plan(700, 451, .captionBeside, content) == plan(700, 451, .automatic, content))
            // From 755 points of width the column is 340 wide, and fits from 400 of height.
            #expect(plan(754, 400, .captionBeside, content) == .stacked && plan(754, 450, .automatic, content) == .stacked)
            #expect(plan(755, 400, .captionBeside, content) == .column(width: 340, onLeft: false))
            #expect(plan(755, 400, .automatic, content) == .column(width: 340, onLeft: false))
            // Too short for the drawing, the caption goes below and the screen scrolls.
            #expect(plan(755, 399, .captionBeside, content) == .scroll && plan(755, 399, .automatic, content) == .scroll)
            // Too narrow for any column, as for the watched steps.
            #expect(plan(447, 900, .captionBeside, content) == .stacked && plan(448, 900, .captionBeside, content) == .column(width: 202, onLeft: false))
            // The caption below is not the column's business.
            #expect(plan(448, 400, .captionBelow, content) == .stacked && plan(448, 399, .captionBelow, content) == .scroll)
        }
        // The watched steps keep their column in all of these.
        #expect(plan(448, 420, .captionBeside, .watched) == .column(width: 202, onLeft: false))
        #expect(plan(448, 400, .automatic, .watched) == .column(width: 202, onLeft: false))
        #expect(plan(700, 450, .automatic, .watched) == .column(width: 315, onLeft: false))
        #expect(plan(755, 399, .captionBeside, .watched) == .scrollingColumn(width: 340, onLeft: false))
    }

    /// Wherever Automatic puts the child version's caption beside, the caption beside does too,
    /// in the same column, and wherever the child version has a column the watched steps have it.
    @Test func automaticAndCaptionBesideAgreeForTheChildVersion() {
        let guided = ScreenContent.guided(question: true)
        for w in stride(from: CGFloat(300), through: 1500, by: 7) {
            for h in stride(from: CGFloat(300), through: 1200, by: 11) {
                let size = CGSize(width: w, height: h)
                if ExplainerScreen.captionIsBeside(for: size, arrangement: .automatic, content: guided) {
                    #expect(plan(w, h, .captionBeside, guided) == plan(w, h, .automatic, guided), "\(w) by \(h)")
                }
                if ExplainerScreen.captionIsBeside(for: size, arrangement: .captionBeside, content: guided) {
                    #expect(plan(w, h, .captionBeside, .watched) == plan(w, h, .captionBeside, guided), "\(w) by \(h)")
                }
            }
        }
        #expect(!ExplainerScreen.captionIsBeside(for: CGSize(width: 448, height: 450), arrangement: .captionBeside, content: guided))
        #expect(ExplainerScreen.captionIsBeside(for: CGSize(width: 448, height: 451), arrangement: .captionBeside, content: guided))
        #expect(ExplainerScreen.captionIsBeside(for: CGSize(width: 448, height: 450), arrangement: .captionBeside))
    }

    // MARK: the drawing area

    static let spaces: [(CGSize, ScreenArrangement)] = [
        (ArrangementTests.tall, .automatic), (ArrangementTests.square, .automatic), (ArrangementTests.wide, .automatic),
        (ArrangementTests.tall, .captionBeside), (ArrangementTests.square, .captionBeside), (ArrangementTests.wide, .captionBelow),
        // The least height, with the caption below and beside; the studio's least; a phone upright.
        (CGSize(width: 448, height: 400), .automatic), (CGSize(width: 755, height: 400), .automatic),
        (CGSize(width: 448, height: 420), .captionBeside), (CGSize(width: 448, height: 451), .captionBeside),
        (CGSize(width: 390, height: 844), .automatic), (CGSize(width: 340, height: 600), .captionBelow),
    ]

    /// The bands are fixed, so the drawing area is known beforehand, and the drawing is never
    /// what gives way: with the caption below it is 20 points shorter than the watched steps',
    /// and 38 more where the question is shown apart.
    @Test func theDrawingAreaTheChildVersionGivesIsTheOneTheScreenSays() throws {
        #expect(ScreenPlan.stackedChrome(.watched) == ScreenPlan.stackedChrome)
        #expect(ScreenPlan.stackedChrome(.guided(question: false)) == ScreenPlan.stackedChrome + 20)
        #expect(ScreenPlan.stackedChrome(.guided(question: true)) == ScreenPlan.stackedChrome + 58)
        for (space, arrangement) in Self.spaces {
            for moment in ["ready", "why", "last", "start", "miss"] {
                for asks in [false, true] {
                    let player = Self.player(moment, asks: asks)
                    _ = Self.picture(player, space, arrangement, dotsJump: moment != "start")
                    let said = try #require(ExplainerScreen.drawingArea(for: space, arrangement: arrangement, content: .guided(question: asks)))
                    #expect(ArrangementTests.near(player.drawingArea, said), "\(arrangement) at \(space), \(moment): \(String(describing: player.drawingArea)), said \(said)")
                    #expect(said.height >= 88, "\(arrangement) at \(space)")
                }
            }
        }
        // At the least height the watched steps' drawing is 146 points high; the child version's is 126, or 88 under a question.
        #expect(ExplainerScreen.drawingArea(for: CGSize(width: 448, height: 400), arrangement: .captionBelow)?.height == 146)
        #expect(ExplainerScreen.drawingArea(for: CGSize(width: 448, height: 400), arrangement: .captionBelow, content: .guided(question: false))?.height == 126)
        #expect(ExplainerScreen.drawingArea(for: CGSize(width: 448, height: 400), arrangement: .captionBelow, content: .guided(question: true))?.height == 88)
    }

    // MARK: nothing outside its space

    /// What is drawn against the card's edges: the pixels that are not the sheet's in a band 8
    /// points deep inside each edge, clear of the corners, of the card's own line, and of the
    /// rule beside the column. The header, the column and the controls keep 14 points or more
    /// from each edge, so a mark there is something pushed out of its place.
    static func marksAtTheEdges(_ pixels: Pixels, _ space: CGSize, column: CGFloat?) -> Int {
        let w = space.width, h = space.height
        var bands: [CGRect] = []
        // The column's own left edge, inside the rule, and the spans of the top and bottom edges either side of the rule.
        var spans: [ClosedRange<CGFloat>] = [30...(w - 30)]
        if let column {
            let rule = w - column - 1.5
            spans = [30...(rule - 4), (rule + 5)...(w - 30)]
            bands.append(CGRect(x: rule + 5, y: 30, width: 8, height: h - 60))
        } else {
            bands.append(CGRect(x: 3, y: 30, width: 8, height: h - 60))
        }
        bands.append(CGRect(x: w - 11, y: 30, width: 8, height: h - 60))
        for span in spans where span.upperBound > span.lowerBound {
            bands.append(CGRect(x: span.lowerBound, y: 3, width: span.upperBound - span.lowerBound, height: 8))
            bands.append(CGRect(x: span.lowerBound, y: h - 11, width: span.upperBound - span.lowerBound, height: 8))
        }
        return bands.reduce(0) { $0 + pixels.marks(in: $1, sheet: palette.sheet) }
    }

    @Test func nothingIsDrawnAgainstTheEdgesOfItsSpace() throws {
        for (space, arrangement) in Self.spaces {
            for moment in ["ready", "why", "last", "start", "miss"] {
                for dotsJump in [false, true] {
                    let asks = moment == "miss" || moment == "why"
                    let pixels = try #require(Self.picture(Self.player(moment, asks: asks), space, arrangement, dotsJump: dotsJump))
                    #expect(pixels.width == Int(space.width) && pixels.height == Int(space.height), "the picture is the space's size")
                    var column: CGFloat?
                    if case let .column(width, _) = ScreenPlan.choose(for: space, hand: .right, arrangement: arrangement, content: .guided(question: asks)) {
                        column = width
                    }
                    let marks = Self.marksAtTheEdges(pixels, space, column: column)
                    #expect(marks == 0, "\(arrangement) at \(space), \(moment), dots as controls \(dotsJump): \(marks) pixels at the edges")
                }
            }
        }
    }

    // MARK: the parts' names

    /// The names' row: the header's band in the stacked arrangement, which the dots share, and
    /// the first row of the column, above the dots.
    static func namesBand(_ space: CGSize, column: CGFloat?) -> CGRect {
        if let column { return CGRect(x: space.width - column + 4, y: 14, width: column - 8, height: 30) }
        return CGRect(x: 4, y: 14, width: space.width - 8, height: 44)
    }

    /// The names in a picture: how wide the name of the part playing is drawn, and how wide the
    /// names of the parts to come are together, nil where they are not drawn. A name to come is
    /// in a colour no dot has. The name of the part playing shares its colour with the rings of
    /// the dots the learner does, to its right, so it is looked for to the left of the names
    /// to come, or, where it stands alone, from the row's start to `ownWidth` and a little more.
    static func names(_ pixels: Pixels, _ space: CGSize, column: CGFloat?, ownWidth: Int?) -> (now: Int?, rest: Int?) {
        let band = namesBand(space, column: column)
        let rest = pixels.extent(of: palette.muted, in: band)
        var left = band
        if column == nil {
            if let rest { left.size.width = CGFloat(rest.lowerBound) - band.minX } else if let ownWidth { left.size.width = 20 + CGFloat(ownWidth) + 6 - band.minX }
        }
        return (pixels.extent(of: palette.colors(.result).ink, in: left)?.count, rest?.count)
    }

    /// The name of the part playing is drawn whole and at its own size in every space, and the
    /// other names are drawn whole or not at all: a name is never cut short or set smaller.
    @Test func noPartsNameIsCutShort() throws {
        // The names at their own size, from a row with room to spare: Watch playing, then Do it with me.
        var own: [String: (now: Int, rest: Int)] = [:]
        for moment in ["ready", "start"] {
            let space = CGSize(width: 1400, height: 800)
            let wide = Self.names(try #require(Self.picture(Self.player(moment), space, .captionBelow)), space, column: nil, ownWidth: nil)
            own[moment] = (try #require(wide.now), try #require(wide.rest))
        }
        #expect(own["start"]!.now > own["ready"]!.now, "Do it with me is the longer name")

        var alone = 0, all = 0
        func check(_ space: CGSize, _ arrangement: ScreenArrangement, _ moment: String, dotsJump: Bool) throws {
            let pixels = try #require(Self.picture(Self.player(moment), space, arrangement, dotsJump: dotsJump))
            var column: CGFloat?
            if case let .column(width, _) = ScreenPlan.choose(for: space, hand: .right, arrangement: arrangement, content: .guided(question: false)) {
                column = width
            }
            let drawn = Self.names(pixels, space, column: column, ownWidth: own[moment]!.now)
            let said = "\(arrangement) at \(space), \(moment), dots as controls \(dotsJump)"
            let now = try #require(drawn.now, "\(said): the part playing has no name")
            #expect(abs(now - own[moment]!.now) <= 2, "\(said): the name of the part playing is \(now) wide, not \(own[moment]!.now)")
            if let rest = drawn.rest {
                #expect(abs(rest - own[moment]!.rest) <= 2, "\(said): the other names are \(rest) wide, not \(own[moment]!.rest)")
                all += 1
            } else {
                alone += 1
            }
        }
        for moment in ["ready", "start"] {
            for dotsJump in [false, true] {
                for width in stride(from: CGFloat(330), through: 700, by: 9) {
                    try check(CGSize(width: width, height: 620), .captionBelow, moment, dotsJump: dotsJump)
                }
                for width in stride(from: CGFloat(448), through: 1000, by: 23) {
                    try check(CGSize(width: width, height: 620), .captionBeside, moment, dotsJump: dotsJump)
                }
            }
        }
        #expect(alone > 0 && all > 0, "both the row of every name and the one name alone were drawn")

        // Either side of the row's cut-off, where the learner's dots are 14 points each at the
        // least: with Watch playing the four names are 293 points wide in all, so with the row's
        // margins of 20, the gap of 8 and four dots the row needs 397 points. The first width
        // that shows every name is that one, and the widths under it show Watch alone.
        var least: CGFloat?
        for width in stride(from: CGFloat(380), through: 430, by: 1) {
            let pixels = try #require(Self.picture(Self.player("ready"), CGSize(width: width, height: 620), .captionBelow))
            if Self.names(pixels, CGSize(width: width, height: 620), column: nil, ownWidth: own["ready"]!.now).rest != nil {
                least = width
                break
            }
        }
        let cutOff = try #require(least)
        #expect(abs(cutOff - 397) <= 2, "every name is shown from \(cutOff) points of width")
    }
}
