import ChalkScript
import ChalkScriptStudioCore
import SwiftUI

/// The window: the project's documents in a sidebar that can be hidden, and the shown document
/// played beside them, with its problem, its findings and what the agent last did.
struct ContentView: View {
    let model: StudioModel
    let delegate: StudioDelegate
    @Environment(\.undoManager) private var undoManager
    @State private var showsConnect = false

    var body: some View {
        NavigationSplitView {
            DocumentList(model: model)
                .navigationSplitViewColumnWidth(min: 150, ideal: 180, max: 260)
        } detail: {
            DocumentPane(model: model)
        }
        .navigationTitle(model.selected?.title ?? "ChalkScript Studio")
        .navigationSubtitle(model.folder?.lastPathComponent ?? "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showsConnect = true } label: { Label("Connect an Agent", systemImage: "link") }
                    .help("How to connect Claude's desktop app or Claude Code to the studio")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { delegate.chooseProject() } label: { Label("Open Project Folder", systemImage: "folder") }
                    .help("Open another project folder")
            }
        }
        .sheet(isPresented: $showsConnect) { ConnectView(model: model) }
        .sheet(isPresented: Bindable(delegate.newDocument).isShown) { NewDocumentSheet(model: model) }
        // The least in which the document's pane is whole beside the sidebar at its ideal width,
        // and in which the player has its least height above the first of the notes.
        .frame(minWidth: 660, minHeight: 720)
        .onAppear {
            model.undoManager = undoManager
            model.speakingVoice = { SystemVoice(locale: $0) }
            model.setSpeaksLines(UserDefaults.standard.bool(forKey: SystemVoice.enabledKey))
            #if DEBUG
            // The launch argument `-StudioReduceMotion YES` starts with Reduce Motion ticked, for a
            // session that cannot click the control.
            if UserDefaults.standard.bool(forKey: "StudioReduceMotion") { model.setReduceMotion(true) }
            // `-StudioVisit 2` and `-StudioPart doWithMe` start with that visit and that part.
            let visit = UserDefaults.standard.integer(forKey: "StudioVisit")
            if visit > 0 { model.setVisit(visit) }
            if let part = UserDefaults.standard.string(forKey: "StudioPart").flatMap(PreviewPart.init(rawValue:)) { model.setPart(part) }
            #endif
        }
        // A closed window is heard no longer.
        .onDisappear {
            model.player?.stop()
            model.guided?.stop()
        }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        #if DEBUG
        .onReceive(DistributedNotificationCenter.default().publisher(for: Self.windowSizeRequest)) { note in
            Self.resizeWindow(to: note.object as? String)
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Self.mouseRequest)) { note in
            Self.useMouse(note.object as? String)
        }
        #endif
    }

    #if DEBUG
    /// The name of a distributed notification this copy of the app answers in a debug build: the
    /// app's bundle identifier and `request`. A copy built under another identifier therefore
    /// hears only what is posted to it, and not what is posted to the copy a person is using.
    static func debugRequest(_ request: String) -> Notification.Name {
        Notification.Name((Bundle.main.bundleIdentifier ?? "org.chalkscript.studio") + "." + request)
    }

    /// In a debug build, another process may set the window's size by posting the distributed
    /// notification below with the width and the height in points as its object ("660 720"), for
    /// a session that cannot drag the window's edge. A size under the window's least gives the
    /// least.
    static let windowSizeRequest = debugRequest("windowSize")

    /// In a debug build, another process may use the mouse in the window, for a session that has
    /// none, by posting the distributed notification below with `click 398 480` or
    /// `drag 398 440 398 680` as its object: a press and a release at one point, or a press at
    /// the first point, a drag to the second and a release there. A point is in points from the
    /// top left corner of the window, as a picture of the window shows it. The events are put
    /// in the app's own queue, so they reach the window's controls and the drawing's gesture as
    /// the mouse's do, and the pointer is not moved. A window that is not the key window gives a
    /// first press to its controls and not to the drawing, as it does a press of the mouse, so
    /// a mark on the drawing needs the app in front: the object `front` brings it there, and
    /// nothing else here does.
    static let mouseRequest = debugRequest("mouse")

    private static func useMouse(_ text: String?) {
        let words = (text ?? "").split(separator: " ")
        let n = words.dropFirst().compactMap { Double($0) }
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        let height = window.frame.height
        func post(_ type: NSEvent.EventType, _ x: Double, _ y: Double, after delay: Double) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
                else { return }
                NSApp.postEvent(event, atStart: false)
            }
        }
        switch (words.first, n.count) {
        case ("click", 2):
            post(.leftMouseDown, n[0], n[1], after: 0)
            post(.leftMouseUp, n[0], n[1], after: 0.08)
        case ("drag", 4):
            post(.leftMouseDown, n[0], n[1], after: 0)
            for k in 1...12 {
                let f = Double(k) / 12
                post(.leftMouseDragged, n[0] + (n[2] - n[0]) * f, n[1] + (n[3] - n[1]) * f, after: 0.03 * Double(k))
            }
            post(.leftMouseUp, n[2], n[3], after: 0.42)
        case ("front", _):
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        default: break
        }
    }

    private static func resizeWindow(to text: String?) {
        let parts = (text ?? "").split(separator: " ").compactMap { Double($0) }
        guard parts.count == 2, let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        let least = window.minSize
        let size = CGSize(width: max(parts[0], least.width), height: max(parts[1], least.height))
        var frame = window.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        window.setFrame(frame, display: true)
    }
    #endif
}

/// The documents of the project, by name, with a mark on any that has an error. A document's
/// context menu renames it, duplicates it and moves it to the Trash.
struct DocumentList: View {
    let model: StudioModel
    @State private var renaming: DocumentSubject?
    @State private var trashing: DocumentSubject?
    @State private var failure: CommandFailure?

    var body: some View {
        List(selection: Binding(get: { model.selectedName }, set: { model.select($0) })) {
            Section(model.folder?.lastPathComponent ?? "No project") {
                ForEach(model.documents, id: \.name) { d in
                    HStack(spacing: 6) {
                        Text(d.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if d.errors > 0 {
                            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                                .help(d.errors == 1 ? "1 error" : "\(d.errors) errors")
                        }
                    }
                    .tag(d.name)
                    .contextMenu {
                        // A file that cannot be read has no title to change and nothing to copy.
                        Button("Rename…") { renaming = DocumentSubject(d) }
                            .disabled(d.document == nil)
                        Button("Duplicate") { duplicate(d) }
                            .disabled(d.document == nil)
                        Divider()
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([d.url]) }
                        Button("Open in Text Editor") { NSWorkspace.shared.open(d.url) }
                        Divider()
                        Button("Move to Trash", role: .destructive) { trashing = DocumentSubject(d) }
                    }
                }
            }
        }
        .overlay {
            if model.folder != nil && model.documents.isEmpty {
                ContentUnavailableView("No documents", systemImage: "doc",
                                       description: Text("Choose New Explainer or Add Example Documents from the File menu, or ask the agent to make one."))
            }
        }
        .sheet(item: $renaming) { RenameSheet(model: model, subject: $0) }
        .confirmationDialog(
            "Move “\(trashing?.title ?? "")” to the Trash?",
            isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }),
            presenting: trashing
        ) { subject in
            Button("Move to Trash", role: .destructive) { trash(subject) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You can put it back from the Trash in Finder.")
        }
        .alert(
            failure?.title ?? "",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
            presenting: failure
        ) { _ in
            Button("OK") {}
        } message: {
            Text($0.reason)
        }
    }

    private func duplicate(_ d: StudioDocument) {
        do {
            try model.duplicateDocument(d.name)
        } catch {
            failure = CommandFailure(title: "The explainer was not duplicated.", reason: error.localizedDescription)
        }
    }

    private func trash(_ subject: DocumentSubject) {
        do {
            try model.trashDocument(subject.name)
        } catch {
            failure = CommandFailure(title: "The explainer was not moved to the Trash.", reason: error.localizedDescription)
        }
    }
}

/// The document a command of the sidebar is about: its name, for the model, and its title, or
/// its name when it has none, for what the person is asked.
struct DocumentSubject: Identifiable {
    let name: String
    let title: String
    var id: String { name }

    init(_ d: StudioDocument) {
        name = d.name
        title = d.title ?? d.name
    }
}

/// Why a command of the sidebar did nothing, for an alert.
struct CommandFailure {
    let title: String
    let reason: String
}

/// Asks for a document's new title. The file's name and the document's `id` follow the title, so
/// the sheet asks for nothing else.
struct RenameSheet: View {
    let model: StudioModel
    let subject: DocumentSubject
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var refusal: String?
    @FocusState private var titleFocused: Bool

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Explainer").font(.headline)

            LabeledContent("Title:") {
                TextField("Title", text: $title, prompt: Text("What the explainer is about"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($titleFocused)
                    .onSubmit(rename)
            }

            Text(refusal ?? "The name in the sidebar changes to match the title.")
                .font(.callout)
                .foregroundStyle(refusal == nil ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename", action: rename)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedTitle.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            title = subject.title
            titleFocused = true
        }
        .onChange(of: title) { refusal = nil }
    }

    private func rename() {
        guard !trimmedTitle.isEmpty else { return }
        do {
            try model.renameDocument(subject.name, title: trimmedTitle)
            dismiss()
        } catch {
            refusal = "The explainer was not renamed. \(error.localizedDescription)"
        }
    }
}

/// The shown document: its options, its player and its findings. The player is the studio's
/// own for the watched part, and the learner's (`GuidedView`) while do it with me is previewed,
/// where the mouse makes the learner's marks (EXP-14). The player alone is drawn in
/// the appearance chosen in the options bar, or, when the document is not made for that one, in
/// the one it is made for (EXP-20); the rest of the window keeps the Mac's.
struct DocumentPane: View {
    let model: StudioModel
    @State private var arrangement: ScreenArrangement = .automatic
    /// The space the player has, less its margin, which decides where the caption goes.
    @State private var playerSpace: CGSize = .zero
    /// The appearance chosen for the preview; nil until one is chosen, when the Mac's is used.
    /// It is the window's, like the arrangement: no document holds it and it is not kept.
    @State private var chosenAppearance: ColorScheme? = DocumentPane.startingAppearance
    @Environment(\.colorScheme) private var macAppearance

    private var appearance: Binding<ColorScheme> {
        Binding(get: { chosenAppearance ?? macAppearance }, set: { chosenAppearance = $0 })
    }

    /// In a debug build, the launch argument `-StudioPreviewAppearance light` or `dark` starts
    /// the preview in that appearance, for a session that cannot click the control.
    private static var startingAppearance: ColorScheme? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "StudioPreviewAppearance") {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
        #else
        return nil
        #endif
    }

    /// What the status line says when Caption Beside is chosen and the player is too narrow for
    /// the column, so that it shows the caption below (EXP-17): why, and what is shown, in few
    /// enough words for a narrow pane. Nil otherwise. The window's least width gives the player the column's least beside
    /// the sidebar at its ideal width, so this is said only beside a wider sidebar.
    private var arrangementStatus: String? {
        guard arrangement == .captionBeside, model.player != nil, playerSpace.width > 0,
              !ExplainerScreen.captionIsBeside(for: playerSpace, arrangement: arrangement) else { return nil }
        return "Too narrow for Caption Beside; the caption is below."
    }

    /// The appearance do it with me is drawn in: the one chosen, or, for a document not made for
    /// it, the one it is made for, as the studio's own player draws the watched part (EXP-20).
    private func guidedAppearance(_ shown: StudioDocument) -> ColorScheme {
        let asked: Appearance = appearance.wrappedValue == .dark ? .dark : .light
        let used = Appearance.use(asked: asked, madeFor: shown.document?.appearances ?? Appearance.both).used
        return used == .dark ? .dark : .light
    }

    static let playerMargin: CGFloat = 16
    /// The least height the player is given. In less than 400 points the player's screen scrolls
    /// rather than show its drawing, line and controls together.
    static let playerLeast: CGFloat = 400 + 2 * playerMargin
    /// The least height do it with me is laid out in with the caption below the drawing: the
    /// height the player has in a window of the least size, which leaves the drawing about 120
    /// points.
    static let guidedLeast: CGFloat = 420
    /// The least height it is laid out in with the caption beside the drawing: what the column
    /// takes at its narrowest, where the controls stand one above the other, with a hint of two
    /// lines, the tally and Show me.
    static let guidedColumnLeast: CGFloat = 580

    /// How do it with me is arranged in `space`, the height it is laid out in, and whether each
    /// of its `steps` dots is a control that plays its step. Automatic
    /// puts the caption below where the space is too short for the column, which the learner's
    /// screen needs more height for than the watched one; the arrangement is otherwise the one
    /// chosen. A space shorter than the arrangement needs gives the height it needs. With the
    /// caption below, the dots share a row with the names of the parts, and as controls each
    /// is 44 points wide; where the row has no room for both, the dots only show the place, so
    /// that the names are not cut short. A click on a finding still plays its step.
    private func guidedScreen(in space: CGSize, steps: Int) -> (arrangement: ScreenArrangement, height: CGFloat, dotsJump: Bool) {
        var chosen = arrangement
        if chosen == .automatic, space.height < Self.guidedColumnLeast, ExplainerScreen.captionIsBeside(for: space, arrangement: chosen) {
            chosen = .captionBelow
        }
        let beside = ExplainerScreen.captionIsBeside(
            for: CGSize(width: space.width, height: max(space.height, Self.guidedColumnLeast)), arrangement: chosen)
        let height = max(space.height, beside ? Self.guidedColumnLeast : Self.guidedLeast)
        return (chosen, height, beside || space.width >= Self.partNamesWidth + 44 * CGFloat(steps))
    }

    /// The width the names of the three parts take in the row they share with the dots, with
    /// the row's margins and the least gap between the two.
    static let partNamesWidth: CGFloat = 300

    var body: some View {
        VStack(spacing: 0) {
            if let shown = model.selected {
                OptionsBar(model: model, document: shown, arrangement: $arrangement, appearance: appearance)
                Divider()
                PlayerFirstLayout(playerLeast: Self.playerLeast, notesLeast: 72) {
                    if let guided = model.guided {
                        // The learner's screen has a hint, a tally and Show me besides what the
                        // watched one has, and in less height than it needs it would run over
                        // the options above it and the notes below. There it keeps the height
                        // it needs and scrolls, as the watched screen does in less than its own
                        // least, and it is never drawn outside its space.
                        GeometryReader { space in
                            let screen = guidedScreen(in: space.size, steps: guided.steps.count)
                            let view = GuidedView(player: guided, forceStill: model.reduceMotion, dotsJump: screen.dotsJump, arrangement: screen.arrangement)
                                .frame(width: space.size.width, height: screen.height)
                                .onGeometryChange(for: CGSize.self) { $0.size } action: { playerSpace = $0 }
                            if space.size.height >= screen.height {
                                view
                            } else {
                                ScrollView(.vertical) { view }
                            }
                        }
                        .clipped()
                        .id(model.playerSerial)
                        .environment(\.colorScheme, guidedAppearance(shown))
                        .padding(Self.playerMargin)
                        // The status line reads the area from the studio's own player, which
                        // is not on screen now, so it is laid out for the same area.
                        .onChange(of: guided.drawingArea, initial: true) { _, area in
                            if let area { model.player?.layOut(for: area) }
                        }
                        // After Try one the learner's player starts over at its own watched
                        // part, which the studio's player plays.
                        .onChange(of: guided.part) { _, now in
                            if now == .watch { model.setPart(.watch) }
                        }
                    } else if let player = model.player {
                        ExplainerView(player: player, labels: .studio, forceStill: model.reduceMotion, dotsJump: true, arrangement: arrangement)
                            .id(model.playerSerial)
                            .environment(\.colorScheme, appearance.wrappedValue)
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { playerSpace = $0 }
                            .padding(Self.playerMargin)
                    } else {
                        RefusalView(document: shown, findings: model.refusal)
                    }
                    DocumentNotes(model: model, document: shown)
                }
            } else {
                ContentUnavailableView("No document", systemImage: "rectangle.on.rectangle",
                                       description: Text("Choose a document in the sidebar."))
            }
            StatusLine(model: model, arrangementStatus: arrangementStatus)
        }
        // The model answers an agent's picture in the appearance previewed, and says in the
        // status line when the document is not made for it.
        .onChange(of: appearance.wrappedValue, initial: true) { _, now in
            model.previewAppearance = now == .dark ? .dark : .light
        }
        #if DEBUG
        // In a debug build, the distributed notification `org.chalkscript.studio.arrangement` with
        // `automatic`, `captionBelow` or `captionBeside` as its object chooses the arrangement, for
        // a session that cannot click the menu.
        .onReceive(DistributedNotificationCenter.default().publisher(for: ContentView.debugRequest("arrangement"))) { note in
            if let asked = (note.object as? String).flatMap(ScreenArrangement.init(rawValue:)) { arrangement = asked }
        }
        #endif
    }
}

/// Places the player above the document's notes and gives the notes the height they ask for,
/// which has a limit of its own, and less before the player would be shorter than `playerLeast`.
/// The notes keep `notesLeast`, or their own height if that is less, so that what scrolls can be
/// seen to be there.
struct PlayerFirstLayout: Layout {
    let playerLeast: CGFloat
    let notesLeast: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 400, height: playerLeast))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let notes = subviews[1]
        let wanted = notes.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        let spare = bounds.height - playerLeast
        let height = min(max(min(wanted, spare), min(wanted, notesLeast)), bounds.height)
        subviews[0].place(
            at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height - height))
        notes.place(
            at: CGPoint(x: bounds.minX, y: bounds.maxY - height),
            proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}

/// Below the player, the notices of changed colours and the findings. Each has a height it does
/// not exceed and scrolls within it, so together they take a known height from the player. When
/// the window leaves less than that, the findings' list gives way before the notices do.
struct DocumentNotes: View {
    let model: StudioModel
    let document: StudioDocument

    /// The most height the notices take: one of them whole, and the first line of a second.
    static let noticesMost: CGFloat = 120

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if !model.overrideNotices.isEmpty {
                HeightUpTo(most: Self.noticesMost) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { OverrideNotices(model: model) }
                    }
                }
                .layoutPriority(1)
                Divider()
            }
            FindingsPanel(model: model, document: document)
        }
    }
}

/// Above the findings, a notice for each operation whose colour the document changes (EXP-6):
/// which operation, why its colour is normally fixed, what the person asked, and a button that
/// restores the standard colour as one step of Edit > Undo. It informs and holds nothing back.
struct OverrideNotices: View {
    let model: StudioModel
    @State private var refused: String?

    var body: some View {
        ForEach(model.overrideNotices) { notice in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "paintpalette").foregroundStyle(.secondary).frame(width: 16)
                    Text(notice.title).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button(StudioModel.standardColourTitle) {
                        refused = model.useStandardColour(for: notice.operation).first.map { "The colour was not changed. \($0.message)" }
                    }
                    .controlSize(.small)
                    .help("Draw \(notice.meaning) in the colour every maths explainer uses. Edit > Undo brings the change back.")
                }
                Group {
                    Text(notice.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let asked = notice.asked {
                        Text("Asked: “\(asked)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if let refused {
                        Text(refused).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 24)
            }
            // The text wraps and is never cut short, so it is measured at a width the pane always
            // has: measured narrower, as a window's least size is, it would be many lines tall.
            .frame(minWidth: 270, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
        .onChange(of: model.playerSerial) { refused = nil }
    }
}

/// Shown in place of the player when the document cannot be played for its problem.
struct RefusalView: View {
    let document: StudioDocument
    let findings: [DocumentFinding]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("This document cannot be played", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(findings.isEmpty ? "It has an error." : "Ask Claude to fix it; Claude sees the same errors.")
                .foregroundStyle(.secondary)
            ForEach(Array(findings.prefix(6).enumerated()), id: \.offset) { _, f in
                Text(f.message).font(.callout)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What the agent last asked of the studio, or what the studio has to say of the document's
/// appearances; whether the studio can be reached; and the layout the document is drawn in and
/// the area it is shown at; when that area is not one the document is made for, it says so and
/// offers to add it (EXP-17).
struct StatusLine: View {
    let model: StudioModel
    /// Why the caption is not where the arrangement chosen puts it, if it is not.
    var arrangementStatus: String?
    @State private var refused: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.listening != nil ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(refused ?? said ?? status).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(refused == nil ? Color.secondary : Color.red)
                .help(refused ?? said ?? status)
                // What the studio says of the document is kept whole before the area is.
                .layoutPriority(said == nil ? 0 : 1)
            Spacer(minLength: 0)
            if let area = model.areaStatus {
                Text(area).lineLimit(1).truncationMode(.head)
                    .help(area)
            }
        }
        .onChange(of: model.playerSerial) { refused = nil }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    /// What the studio has to say of the shown document's appearances: the values a tick added,
    /// why the preview is not drawn in the appearance chosen (EXP-20),
    /// or why the caption is below with Caption Beside chosen.
    private var said: String? {
        if let notice = model.notice { return notice }
        let statuses = [model.appearanceStatus, arrangementStatus].compactMap { $0 }
        return statuses.isEmpty ? nil : statuses.joined(separator: " ")
    }

    private var status: String {
        if model.listening == nil {
            return model.listenFailure.map { "Agents cannot reach the studio: \($0)" } ?? "Agents cannot reach the studio."
        }
        return model.activity.map { "Last call: \($0)" } ?? "Ready for an agent."
    }
}

extension ExplainerLabels {
    static let studio = ExplainerLabels(
        watch: "Watch", next: "Next", watchAgain: "Watch again", again: "Again",
        progress: { "Step \($0) of \($1)" })
}
