import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// The child version on screen (EXP-8, EXP-14, EXP-17): the parts strip and progress dots, the
/// problem's question where the explainer gives it apart from the drawing, the drawing, which
/// takes the learner's Pencil or finger while a step waits for marks, the line with a hint or miss
/// and a tally, and the controls: Again; Why?, Show me and the large control. A tap on the drawing
/// does what the large control does while it waits.
///
/// It is arranged in the app's `arrangement` (`ScreenLayout`): with the caption below, the
/// question at the top, the drawing in the middle and the line and controls at the bottom; with
/// it beside, one column on the side of the writing hand (`hand`) holds the parts, the question,
/// the line and the controls, and the drawing has the rest at full height. Automatic, the default,
/// puts the caption below in a space taller than wide and beside it in a wider one that holds
/// the column. The drawing area's size is given
/// to the player, which lays the explainer out for it (`GuidedPlayer.layOut`). While a touch is on
/// the drawing and just after, presses on the controls do nothing (`GuidedPlayer.press`).
///
/// It fits wherever the watched steps do (EXP-17), with one exception: its column, where it is
/// narrower than 340 points, needs 451 points of height, and in less the caption goes below.
/// Nothing is cut short to make it fit. Where the parts' names have no room beside the dots, the
/// name of the part playing stands alone; the dots share what room there is; Again is drawn as
/// its arrow alone before a label is set smaller; and Show me, which is offered only while the
/// large control is not, takes the large control's place.
///
/// On iOS the drawing follows one touch by identity and ignores a hand at rest (`TouchFollower`);
/// elsewhere it reads one pointer through a gesture. While a step waits for a drag, or a What if?
/// goal is open and its line has been said, a screen reader is given the handle in place of the
/// picture: an adjustable element named and valued by the step or the picture (`GuidedPlayer.handle`),
/// moved one place of rest at a time and checked when it is activated.
///
/// The learner's dots only show where the learner is (EXP-8). With `dotsJump`, which only an app
/// for authoring or for trying an explainer sets, each dot is a control that plays its step.
public struct GuidedView: View {
    private let player: GuidedPlayer
    private let forceStill: Bool
    private let debugState: Bool
    private let dotsJump: Bool
    private let hand: WritingHand
    private let arrangement: ScreenArrangement
    private let touchRules: TouchRules
    private let onContact: (@MainActor (TouchContact) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.explainerFonts) private var fonts
    @Environment(\.explainerStyle) private var style
    @State private var touching = false
    /// True while the drawing's gesture is live; SwiftUI resets it when the gesture is cancelled
    /// as well as when it ends, which `onEnded` is not called for.
    @GestureState private var gestureLive = false
    /// True while the handle of a step that waits for a drag has the keyboard's focus, on the Mac.
    @FocusState private var handleFocused: Bool

    /// - Parameters:
    ///   - hand: the hand the learner writes with.
    ///   - touchRules: how a finger is told from a hand at rest, on iOS.
    ///   - onContact: called on iOS with each contact on the drawing as it lifts, followed or
    ///     not, for an app that measures hands.
    public init(
        player: GuidedPlayer, forceStill: Bool = false, debugState: Bool = false, dotsJump: Bool = false,
        hand: WritingHand = .right, arrangement: ScreenArrangement = .automatic, touchRules: TouchRules = TouchRules(),
        onContact: (@MainActor (TouchContact) -> Void)? = nil
    ) {
        self.touchRules = touchRules
        self.onContact = onContact
        self.player = player
        self.forceStill = forceStill
        self.debugState = debugState
        self.dotsJump = dotsJump
        self.hand = hand
        self.arrangement = arrangement
    }

    private var labels: GuidedLabels { player.labels }
    private var palette: ExplainerPalette { style.palette(dark: colorScheme == .dark) }
    private var still: Bool { systemReduceMotion || forceStill }

    public var body: some View {
        // Read here, and not where the drawing is built, so that this view is made again when
        // the handle comes, changes or goes.
        let handle = player.handle
        ScreenLayout(
            hand: hand, arrangement: arrangement, content: .guided(question: player.question != nil),
            header: { inColumn in header(inColumn: inColumn) },
            question: { questionText },
            drawing: { drawingArea(handle: handle) },
            line: { lines, inColumn in lineBlock(lines: lines, inColumn: inColumn) },
            controls: { inColumn in controls(inColumn: inColumn) }
        )
        .overlay(alignment: .bottomLeading) { stateElement }
        .onAppear {
            player.reduceMotion = still
            player.screenReaderOn = Self.screenReaderRunning
            player.announce = Self.announce
        }
        .onChange(of: still) { player.reduceMotion = still }
        .onDisappear { player.stop() }
        .sensoryFeedback(.impact(weight: .light), trigger: player.haptics)
    }

    /// Whether VoiceOver is on, asked each time the player needs to know, since it can be turned on or off while the
    /// explainer is open.
    private static let screenReaderRunning: @MainActor () -> Bool = {
        #if os(macOS)
        NSWorkspace.shared.isVoiceOverEnabled
        #elseif os(iOS)
        UIAccessibility.isVoiceOverRunning
        #else
        false
        #endif
    }

    /// Has the screen reader say a miss's line or a hint, which is shown under the caption and
    /// takes no focus. The announcement is high priority, so that it is not dropped for
    /// whatever the screen reader is reading. On the Mac it is posted for the window, which is
    /// where VoiceOver takes it from.
    private static let announce: @MainActor (Line) -> Void = { line in
        let spoken = line.spoken ?? line.display
        #if os(macOS)
        NSAccessibility.post(
            element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        #else
        var text = AttributedString(spoken)
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
        #endif
    }

    /// The parts' names and the dots: in a row above the drawing, or one above the other at the
    /// top of the column. Where the row or the column has no room for every name, the name of
    /// the part playing stands alone, and no name is cut short.
    @ViewBuilder private func header(inColumn: Bool) -> some View {
        if inColumn {
            VStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    partsStrip(all: true).fixedSize()
                    partsStrip(all: false)
                }
                dots(least: 12)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                headerRow(allParts: true, least: 24)
                headerRow(allParts: false, least: 24)
                headerRow(allParts: false, least: 12, fixed: false)
            }
        }
    }

    /// The names at their own width, and the dots in the rest of the row, each `least` wide or
    /// wider. The last row tried is not `fixed`: its one name is set smaller if it must be.
    private func headerRow(allParts: Bool, least: CGFloat, fixed: Bool = true) -> some View {
        HStack(spacing: 8) {
            if fixed { partsStrip(all: allParts).fixedSize() } else { partsStrip(all: allParts) }
            dots(least: least)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The problem's question, where the explainer gives it apart from the drawing.
    @ViewBuilder private var questionText: some View {
        if let question = player.question {
            Text(verbatim: question.display)
                .font(fonts.display(26))
                .foregroundStyle(palette.ink.color)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                // Its own height in the column, where the line under it gives way first.
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("explain.question")
        }
    }

    // MARK: the drawing and the Pencil

    /// The drawing fills the space it is given; its size is given to the player, which lays the
    /// explainer out for it, and the picture is scaled to fit and centred in it (EXP-17).
    private func drawingArea(handle: GuidedHandle?) -> some View {
        GeometryReader { geo in
            let area = geo.size
            let scene = player.scene
            touched(
                ZStack(alignment: .topLeading) {
                    ExplainerStage(scene: scene)
                        .frame(width: area.width, height: area.height)
                    if let why = player.whyScene { whyPanel(why, in: area) }
                    inkLayer(scene, in: area)
                }
                .frame(width: area.width, height: area.height, alignment: .topLeading)
                .contentShape(Rectangle()),
                scene, in: area
            )
            .onAppear { player.layOut(for: area) }
            .onChange(of: area) { player.layOut(for: area) }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: player.caption.display))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("explain.drawing")
        .accessibilityAction { player.tapDrawing() }
        // The picture gives way to the handle while there is one.
        .accessibilityHidden(handle != nil)
        .overlay { if let handle { handleElement(handle) } }
    }

    /// The handle of a step that waits for a drag, or of an open What if? goal, for a screen reader: an element over the drawing
    /// that is adjusted a place of rest at a time and checked when it is activated, so that the
    /// handle is set without a drag. It takes no touch.
    private func handleElement(_ handle: GuidedHandle) -> some View {
        handleBase(handle)
            .accessibilityValue(Text(verbatim: handle.value))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.moveHandle(by: 1)
                case .decrement: player.moveHandle(by: -1)
                @unknown default: break
                }
            }
            .accessibilityAction { player.checkHandle() }
            .accessibilityIdentifier("explain.handle")
    }

    /// The handle's element and its name. On the Mac it is a slider: an element with a default
    /// action is otherwise given the role of a button, which VoiceOver presses and does not offer
    /// to adjust, though the element takes the actions that adjust it. The slider's own value is
    /// not read, because the step's value is given as its description; it stands in the middle of
    /// its range, since VoiceOver does not decrement a slider at its least value or increment one
    /// at its greatest.
    ///
    /// On the Mac the handle also takes the keyboard's focus, so that Tab reaches it and VoiceOver,
    /// whose cursor follows the focus, speaks it: the arrow keys move it, right and up on and left
    /// and down back, and Return or Space checks it. With VoiceOver on, a press on the drawing
    /// gives it the focus too, so that the press is spoken.
    @ViewBuilder private func handleBase(_ handle: GuidedHandle) -> some View {
        #if os(macOS)
        Color.clear
            .allowsHitTesting(false)
            .accessibilityRepresentation {
                Slider(value: .constant(0.5), in: 0...1) { Text(verbatim: handle.label) }
            }
            .focusable()
            .focused($handleFocused)
            .onKeyPress(keys: [.rightArrow, .upArrow, .leftArrow, .downArrow, .return, .space]) { press in
                switch press.key {
                case .rightArrow, .upArrow: player.moveHandle(by: 1)
                case .leftArrow, .downArrow: player.moveHandle(by: -1)
                default: player.checkHandle()
                }
                return .handled
            }
        #else
        Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: handle.label))
        #endif
    }

    /// `drawing` with the touches on it sent to the player.
    @ViewBuilder private func touched(_ drawing: some View, _ scene: Scene, in area: CGSize) -> some View {
        #if os(iOS)
        drawing.overlay {
            TouchSurface(rules: touchRules, onContact: onContact) { event in
                switch event {
                case let .began(p): player.touchBegan(at: scene.scenePoint(p, in: area))
                case let .moved(p): player.touchMoved(to: scene.scenePoint(p, in: area))
                case let .ended(p): player.touchEnded(at: scene.scenePoint(p, in: area))
                case .cancelled: player.touchCancelled()
                }
            }
        }
        #else
        drawing
            .gesture(pencil(scene, in: area))
            .onChange(of: gestureLive) { _, live in
                // Reset without `onEnded`: the touch was cancelled.
                if !live && touching {
                    touching = false
                    player.touchCancelled()
                }
            }
        #endif
    }

    /// Every touch on the drawing goes to the player in the drawing's units, read through the
    /// scene's fit and its camera (EXP-18), so a framed piece is a larger target; the player
    /// reads it as a mark, a drag, or a tap that goes on.
    private func pencil(_ scene: Scene, in area: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($gestureLive) { _, live, _ in live = true }
            .onChanged { value in
                let p = scene.scenePoint(value.location, in: area)
                let start = scene.scenePoint(value.startLocation, in: area)
                if touching {
                    player.touchMoved(to: p)
                } else {
                    touching = true
                    // With VoiceOver on, a press on the drawing gives the handle the focus, where
                    // there is one, so that the press is spoken. Without it a press leaves the focus
                    // alone, and the focus ring is drawn only for someone who came by the keyboard.
                    #if os(macOS)
                    if player.handle != nil, NSWorkspace.shared.isVoiceOverEnabled { handleFocused = true }
                    #endif
                    player.touchBegan(at: start)
                    if p != start { player.touchMoved(to: p) }
                }
            }
            .onEnded { value in
                touching = false
                player.touchEnded(at: scene.scenePoint(value.location, in: area))
            }
    }

    /// The pencil line being drawn, and lines fading that were not read as marks, through the
    /// same fit and camera as the drawing.
    private func inkLayer(_ scene: Scene, in area: CGSize) -> some View {
        let ink = player.ink
        let transform = scene.drawingTransform(in: area)
        return TimelineView(.animation(paused: !ink.contains { $0.fadingSince != nil })) { _ in
            Canvas { context, _ in
                context.concatenate(transform)
                for stroke in ink where stroke.points.count > 1 {
                    var layer = context
                    layer.opacity = player.opacity(of: stroke)
                    var path = Path()
                    path.addLines(stroke.points)
                    layer.stroke(path, with: .color(palette.muted.color),
                        style: StrokeStyle(lineWidth: Components.liveInkWidth, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Why? over the drawing: a veil, a panel inset from Why?'s own picture's edges, and the
    /// picture (EXP-16).
    private func whyPanel(_ why: Scene, in area: CGSize) -> some View {
        let (s, origin) = why.fit(in: area)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(palette.sheet.color.opacity(0.8))
            RoundedRectangle(cornerRadius: 22 * s)
                .fill(palette.sheet.color)
                .overlay(RoundedRectangle(cornerRadius: 22 * s).stroke(palette.line.color, lineWidth: 2.4 * s))
                .frame(width: (why.size.width - 60) * s, height: (why.size.height - 48) * s)
                .offset(x: origin.x + 30 * s, y: origin.y + 24 * s)
            ExplainerStage(scene: why)
                .frame(width: area.width, height: area.height)
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityIdentifier("explain.why.panel")
    }

    // MARK: parts and dots

    /// The names of the parts with the one playing marked, or with `all` false that one alone.
    private func partsStrip(all: Bool) -> some View {
        let parts = player.parts
        let now = parts.firstIndex(of: player.part) ?? 0
        return HStack(spacing: 14) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                if all || i == now {
                    Text(verbatim: labels.name(part))
                        .font(i == now ? fonts.display(17) : fonts.body(15))
                        .foregroundStyle((i == now ? palette.colors(.result).ink : i < now ? palette.ink : palette.muted).color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: labels.name(player.part)))
        .accessibilityIdentifier("explain.parts")
    }

    /// The dots, each in a place `least` wide or wider (`dotCell`): 44 points where it is a
    /// control and the row has the room.
    @ViewBuilder private func dots(least: CGFloat) -> some View {
        let states = player.dots
        if dotsJump {
            // For an app that authors or tries an explainer: each dot plays its step.
            HStack(spacing: 0) {
                ForEach(Array(states.enumerated()), id: \.offset) { i, state in
                    Button { player.jump(toStep: i) } label: {
                        dot(state).dotCell(most: 44, height: 44, least: least).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: labels.progress(i + 1, states.count)))
                    .accessibilityAddTraits(state.state == .current ? .isSelected : [])
                    .accessibilityIdentifier("explain.dot.\(i)")
                }
            }
        } else {
            // 26 points apart, so that the rings of two steps the learner does do not touch.
            HStack(spacing: 0) {
                ForEach(Array(states.enumerated()), id: \.offset) { _, state in
                    dot(state).dotCell(most: 26, height: 24, least: min(least, 14))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: labels.progress((player.currentStep ?? -1) + 1, states.count)))
            .accessibilityIdentifier("explain.dots")
        }
    }

    private func dot(_ dot: GuidedPlayer.Dot) -> some View {
        Circle()
            .fill((dot.state == .done ? palette.ink : dot.state == .current ? palette.colors(.result).fill : palette.line).color)
            .frame(width: 12, height: 12)
            .overlay {
                if dot.learnerDoes {
                    Circle().stroke(palette.colors(.result).ink.color, lineWidth: 2).frame(width: 18, height: 18)
                }
            }
    }

    // MARK: the line

    /// The line, a hint or miss under it, and the tally. With the caption below they share the
    /// line's band (`ScreenPlan.guidedCaptionBand`): the line has room for `lines` lines, a
    /// hint takes its room from them, and a line too long for what is left is set smaller. In
    /// the column the three stand together above the controls: the line takes the lines it
    /// has, up to `lines`, a hint has room kept for one line, and in a column too short for
    /// them the line is set smaller. Either way the drawing does not change size.
    private func lineBlock(lines: Int, inColumn: Bool) -> some View {
        VStack(spacing: 4) {
            Text(captionText)
                .font(fonts.display(26))
                .foregroundStyle(palette.ink.color)
                .multilineTextAlignment(.center)
                .lineLimit(lines)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: inColumn ? nil : .infinity, alignment: .top)
                .accessibilityIdentifier("explain.caption")
            if inColumn || player.note != nil {
                Text(verbatim: player.note?.display ?? " ")
                    .font(fonts.body(18))
                    .foregroundStyle(palette.muted.color)
                    .multilineTextAlignment(.center)
                    .lineLimit(inColumn ? 3 : 2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .accessibilityIdentifier("explain.note")
                    .accessibilityHidden(player.note == nil)
            }
            tallyDots
                .layoutPriority(1)
        }
    }

    private var captionText: AttributedString {
        let line = player.caption
        var text = AttributedString(line.display)
        if let range = line.emphasisRange,
            let lower = AttributedString.Index(range.lowerBound, within: text),
            let upper = AttributedString.Index(range.upperBound, within: text)
        {
            text[lower..<upper].foregroundColor = palette.colors(.result).ink.color
        }
        return text
    }

    @ViewBuilder private var tallyDots: some View {
        let t = player.tally
        HStack(spacing: 6) {
            if let t {
                let colors = palette.colors(t.op)
                ForEach(0..<t.of, id: \.self) { i in
                    Circle()
                        .fill(i < t.done ? colors.fill.color : Color.clear)
                        .overlay(Circle().stroke(colors.ink.color, lineWidth: 2))
                        .frame(width: 14, height: 14)
                }
            }
        }
        .frame(height: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: t.map { labels.tally($0.done, $0.of) } ?? ""))
        .accessibilityHidden(t == nil)
        .accessibilityIdentifier("explain.tally")
    }

    // MARK: controls

    /// The controls: in a row under the line, Again on the left and Why? and the large control
    /// on the right. In the column they are in one row where it holds them, and otherwise the
    /// large control stands above Again and Why?. A row too narrow for its controls draws Again
    /// as its arrow alone, then gives the others less padding, and only then sets a label smaller.
    @ViewBuilder private func controls(inColumn: Bool) -> some View {
        if inColumn {
            ViewThatFits(in: .horizontal) {
                controlsRow(iconOnly: false, compact: false)
                VStack(spacing: 10) {
                    largeControl(compact: true, fills: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { againButton(iconOnly: false); whyButton(compact: false) }
                        HStack(spacing: 10) { againButton(iconOnly: true); whyButton(compact: true) }
                    }
                    // Why?'s height with or without it, so nothing above moves when it comes.
                    .frame(minHeight: 56)
                }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                controlsRow(iconOnly: false, compact: false)
                controlsRow(iconOnly: true, compact: false)
                controlsRow(iconOnly: true, compact: true)
            }
        }
    }

    private func controlsRow(iconOnly: Bool, compact: Bool) -> some View {
        HStack(spacing: 10) {
            againButton(iconOnly: iconOnly)
            Spacer(minLength: 0)
            whyButton(compact: compact)
            largeControl(compact: compact)
        }
    }

    /// The large control, or Show me in its place: Show me is offered while a step waits for the
    /// learner's marks, and the large control only while nothing is awaited (`GuidedPlayer`), so
    /// the two are never shown together. The large control keeps its room while it is not shown.
    /// With `fills` the large control is as wide as the column.
    private func largeControl(compact: Bool, fills: Bool = false) -> some View {
        ZStack(alignment: fills ? .center : .trailing) {
            primaryButton(compact: compact, fills: fills)
            if player.showMeOffered {
                secondary(labels.showMe, id: "explain.showMe", control: .showMe, pulsing: player.showMeUrged && !still, compact: compact)
            }
        }
    }

    /// A button beside the drawing, under the palm rule.
    private func guarded(_ control: GuidedPlayer.ColumnControl) -> PalmGuardedStyle {
        PalmGuardedStyle { [player] in player.pressBegan(control) }
    }

    /// Again, or with `iconOnly` its arrow alone in a circle of the same height.
    private func againButton(iconOnly: Bool) -> some View {
        Button { player.press(.again) } label: {
            if iconOnly {
                Image(systemName: "arrow.counterclockwise")
                    .font(fonts.body(18))
                    .frame(width: 48, height: 48)
                    .accessibilityLabel(Text(verbatim: labels.again))
            } else {
                Label(labels.again, systemImage: "arrow.counterclockwise")
                    .font(fonts.body(18))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
            }
        }
        .buttonStyle(guarded(.again))
        .foregroundStyle(palette.ink.color)
        .overlay(Capsule().stroke(palette.line.color, lineWidth: 1.5))
        .opacity(player.againEnabled ? 1 : 0.35)
        .disabled(!player.againEnabled)
        .accessibilityIdentifier("explain.again")
    }

    @ViewBuilder private func whyButton(compact: Bool) -> some View {
        if player.whyOffered {
            secondary(labels.why, id: "explain.why", control: .why, pulsing: false, compact: compact)
        }
    }

    private func secondary(
        _ title: String, id: String, control: GuidedPlayer.ColumnControl, pulsing: Bool, compact: Bool
    ) -> some View {
        Button { player.press(control) } label: {
            TimelineView(.animation(paused: !pulsing)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                Text(verbatim: title)
                    .font(fonts.display(20))
                    .lineLimit(1)
                    .minimumScaleFactor(compact ? 0.6 : 1)
                    .fixedSize(horizontal: !compact, vertical: false)
                    .foregroundStyle(palette.colors(.result).ink.color)
                    .padding(.horizontal, compact ? 12 : 20)
                    .frame(minHeight: 56)
                    .overlay(Capsule().stroke(palette.colors(.result).ink.color, lineWidth: 2))
                    .scaleEffect(pulsing ? 1 + 0.03 * (1 - cos(2 * .pi * phase)) : 1)
            }
        }
        .buttonStyle(guarded(control))
        .accessibilityIdentifier(id)
    }

    /// The large control. With `compact` it has less padding and a lesser least width, and a
    /// label too long for the room it is given is set smaller on its one line.
    @ViewBuilder private func primaryButton(compact: Bool, fills: Bool) -> some View {
        let control = player.primaryControl
        // While the voice makes the line the control starts with, the control is shown dimmed and
        // breathes slowly instead of pulsing, and cannot be pressed; no spinner.
        let preparing = control != nil && player.gettingReady
        let pulsing = control != nil && !still && !preparing
        Button { player.press(.primary) } label: {
            TimelineView(.animation(paused: !pulsing && (!preparing || still))) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                let breath = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                primaryLabel(control ?? .next)
                    .font(fonts.display(24))
                    .lineLimit(1)
                    .minimumScaleFactor(compact ? 0.6 : 1)
                    .fixedSize(horizontal: !compact, vertical: false)
                    .foregroundStyle(palette.onResult.color)
                    .padding(.horizontal, compact ? 16 : 30)
                    .frame(minWidth: compact ? 120 : 170, maxWidth: fills ? .infinity : nil, minHeight: 64)
                    .background(Capsule().fill(palette.colors(.result).fill.color))
                    .scaleEffect(pulsing ? 1 + 0.03 * (1 - cos(2 * .pi * phase)) : 1)
                    .opacity(preparing ? (still ? 0.45 : 0.4 + 0.15 * (1 - cos(2 * .pi * breath)) / 2) : 1)
            }
        }
        .buttonStyle(guarded(.primary))
        .opacity(control == nil ? 0 : 1)
        .disabled(control == nil || preparing)
        .accessibilityHidden(control == nil)
        .accessibilityIdentifier("explain.primary")
    }

    @ViewBuilder private func primaryLabel(_ control: GuidedPlayer.Control) -> some View {
        switch control {
        case .watch: Label(labels.watch, systemImage: "play.fill")
        case .start: Label(labels.start, systemImage: "play.fill")
        case .watchAgain: Label(labels.watchAgain, systemImage: "arrow.counterclockwise")
        case .next: onward(labels.next)
        case .doWithMe: onward(labels.doWithMe)
        case .whatIf: onward(labels.whatIf)
        case .tryOne: onward(labels.tryOne)
        case .gotIt: onward(labels.gotIt)
        }
    }

    private func onward(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
            Image(systemName: "play.fill").accessibilityHidden(true)
        }
    }

    @ViewBuilder private var stateElement: some View {
        if debugState {
            Color.clear
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityIdentifier("explain.debug.state")
                .accessibilityValue(Text(verbatim: player.stateSummary))
        }
    }
}
