import ChalkScript
import SwiftUI

/// The problem the document is played with, chosen from its samples or typed within its
/// parameters, the part previewed and, for do it with me, which steps the learner does (EXP-14), the wording,
/// language and playback, whether each step is shown as Reduce Motion
/// shows it, and whether lines are spoken; then, grouped
/// apart as view-only, the area the drawing is previewed at, the appearance it is previewed in and
/// the arrangement an app might give the screen; and, set apart from both, the ticks for the
/// shapes and the appearances the explainer is made for, which change the document (EXP-17,
/// EXP-20).
///
/// It is built here and not in the app so that `swift test` can host it and read what a screen
/// reader is given by it. On the Mac a picker's title is a text of its own beside the control, so
/// each control is also named itself, which changes nothing that is drawn.
public struct OptionsBar: View {
    /// The user default that holds whether the window speaks lines.
    public static let speakLinesKey = "StudioSpeakLines"

    let model: StudioModel
    let document: StudioDocument
    @Binding var arrangement: ScreenArrangement
    @Binding var appearance: ColorScheme
    @State private var drafts: [String: String] = [:]
    @State private var outside: String?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    public init(model: StudioModel, document: StudioDocument, arrangement: Binding<ScreenArrangement>, appearance: Binding<ColorScheme>) {
        self.model = model
        self.document = document
        _arrangement = arrangement
        _appearance = appearance
    }

    private var doc: ExplainerDocument? { document.document }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The two rows of controls wrap, so a pane narrower than a row cuts nothing off.
            WrappingRow(spacing: 10, rowSpacing: 8) {
                samplesMenu
                ForEach(doc?.parameterOrder ?? [], id: \.self) { name in parameterField(name) }
            }
            if let outside {
                Text(outside).font(.caption).foregroundStyle(.red)
            }
            WrappingRow(spacing: 10, rowSpacing: 8) {
                partControls
                if let doc, doc.wordings.count > 1 {
                    Picker("Wording", selection: Binding(get: { model.playedWording ?? "" }, set: { model.setWording($0) })) {
                        ForEach(doc.wordings, id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityLabel(Text("Wording"))
                    .fixedSize()
                }
                if let doc, doc.locales.count > 1 {
                    Picker("Language", selection: Binding(get: { model.locale ?? doc.sourceLocale }, set: { model.setLocale($0) })) {
                        ForEach(doc.locales, id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityLabel(Text("Language"))
                    .fixedSize()
                }
                // Do it with me and What if? are the learner's and are always paced; the choice is kept for Watch.
                Picker("Playback", selection: Binding(get: { doingWithMe ? .paced : model.control }, set: { model.setControl($0) })) {
                    Text("Paced").tag(DocumentPlayback.Control.paced)
                    Text("Skippable").tag(DocumentPlayback.Control.skippable)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(Text("Playback"))
                .fixedSize()
                .disabled(doingWithMe)
                .help(doingWithMe
                    ? "Do it with me and What if? are the learner's parts and are always paced. The playback chosen here is used again in Watch."
                    : "Paced plays as a learner sees it. Skippable plays the helper's version, where Next finishes a step at once and counts run faster. Click a dot to play its step in either.")
                // The player is still whenever the Mac's setting is on, so the tick cannot be taken
                // off then.
                Toggle("Reduce Motion", isOn: Binding(get: { systemReduceMotion || model.reduceMotion }, set: { model.setReduceMotion($0) }))
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .disabled(systemReduceMotion)
                    .help(systemReduceMotion
                        ? "Reduce Motion is on in this Mac's Accessibility settings, so each step shows its finished picture at once. Turn it off there to play motion here."
                        : "Shows each step's finished picture at once, with no motion and the camera already on its last view, as a learner with Reduce Motion on sees it. Lines are still shown and said. It changes nothing in the document.")
                Toggle("Speak lines", isOn: Binding(get: { model.speaksLines }, set: { on in
                    UserDefaults.standard.set(on, forKey: Self.speakLinesKey)
                    model.setSpeaksLines(on)
                }))
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("Says each line aloud in this Mac's voice while its step plays, so you can hear a draft. It stays as you leave it and changes nothing in the document.")
            }
            // One row where the window is wide enough; otherwise the ticks take a row of their
            // own, and in a narrower window the view-only group takes two rows and then three,
            // and at last the ticks take two, so that nothing is squeezed or wrapped.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    viewOnly(rows: 1)
                    Spacer(minLength: 10)
                    madeFor(alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    viewOnly(rows: 1)
                    madeFor(alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 8) {
                    viewOnly(rows: 2)
                    madeFor(alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 8) {
                    viewOnly(rows: 3)
                    madeFor(alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 8) {
                    viewOnly(rows: 3)
                    madeFor(alignment: .leading, rows: 2)
                }
            }
        }
        .controlSize(.small)
        // The rows keep to the leading edge where none of them fills the pane.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear(perform: resetDrafts)
        .onChange(of: model.playerSerial) { resetDrafts() }
    }

    /// Whether the window is playing the shown document in the learner's player: its do it with
    /// me, or What if? or try one after it.
    private var doingWithMe: Bool { model.guided != nil }

    /// The part previewed and, beside it, which steps the learner does in do it with me; or, for
    /// a document that cannot play do it with me, the part's control disabled beside the reason.
    /// What if? is a third part of the control for a document that has one to play (EXP-15).
    /// The two stay together when the row wraps, except with the third part, when together
    /// they are wider than the pane at the window's least width and so wrap as the rest do.
    @ViewBuilder private var partControls: some View {
        if model.hasWhatIf {
            partPicker
            besidePart
        } else {
            HStack(spacing: 10) {
                partPicker
                besidePart
            }
            .fixedSize()
        }
    }

    private var partPicker: some View {
        Picker("Part", selection: Binding(get: { model.shownPart }, set: { model.setPart($0) })) {
            Text("Watch").tag(PreviewPart.watch)
            Text("Do it with me").tag(PreviewPart.doWithMe)
            if model.hasWhatIf { Text("What if?").tag(PreviewPart.whatIf) }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(Text("Part"))
        .fixedSize()
        .disabled(model.guidedUnavailable != nil || model.player == nil)
        .help(model.guidedUnavailable?.detail ?? Self.partHelp(whatIf: model.hasWhatIf, unavailable: model.whatIfUnavailable))
    }

    /// What stands beside the Part control: why do it with me cannot be played, or the Learner
    /// does menu.
    @ViewBuilder private var besidePart: some View {
        if let unavailable = model.guidedUnavailable {
            Label(unavailable.reason, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(unavailable.detail)
        } else if model.player != nil {
            // A document that cannot be played says so in the pane, and has no steps to choose.
            learnerStepsMenu
        }
    }

    /// Which steps the learner does in do it with me, standing in for the choice an app makes
    /// (EXP-14): the window's, saved to no document. The steps chosen are shown by the rings round
    /// the player's dots and named in the help; the row has no room for them in the window's
    /// least width.
    private var learnerStepsMenu: some View {
        let steps = model.doableSteps
        let does = model.stepsLearnerDoes
        let rest = does.count == steps.count ? "" : " and watches the rest"
        return Picker("Learner does", selection: Binding(get: { model.shownLearnerSteps }, set: { model.setLearnerSteps($0) })) {
            Text("Every step").tag(LearnerSteps.every)
            Divider()
            ForEach(1...max(1, steps.count), id: \.self) { visit in
                Text("Fading, visit \(visit)").tag(LearnerSteps.fading(visit: visit))
            }
        }
        .accessibilityLabel(Text("Learner does"))
        .fixedSize()
        .disabled(model.shownPart != .doWithMe)
        .help("Which steps the learner does is the choice of the app that plays the explainer, from the steps the document allows; this stands in for that choice. Every step is the default. Fading is one policy an app may use: the app counts the times a learner has done the explainer, and on the first visit the learner does only the last step, then one step more on each return, from the last step back. Now the learner does \(Self.list(does))\(rest); the dots of those steps are ringed. Of this problem's steps a learner can do \(Self.list(steps)), so visit \(steps.count) is the last that differs. Changing it starts the part again. It is the window's and is saved to no document.")
    }

    /// The Part control's help: what each part it offers is, and why a document's What if? is
    /// not among them when it cannot be played.
    private static func partHelp(whatIf: Bool, unavailable: PartUnavailable?) -> String {
        var text = "The part of the learner's version that is played. In Do it with me the mouse is the learner's pencil: a click on the drawing is a tap and a drag is a stroke, and Show me plays the step instead. It is played on the problem shown, always paced, and goes on to "
        text += whatIf ? "What if? and then Try one as in an app. " : "Try one as in an app. "
        if whatIf {
            text += "What if? opens that part at once, on the same problem with its steps done as watched: drag the handle to meet each goal, or click Show me. "
        } else if let unavailable {
            text += "What if? is not offered: " + unavailable.detail.prefix(1).lowercased() + unavailable.detail.dropFirst() + " "
        }
        return text + "It changes nothing in the document."
    }

    /// "count", "takeTens and count", "takeOnes, takeTens and count".
    private static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }

    /// The Preview control, the appearance and the arrangement, in one group marked as changing
    /// only the view: in one row, in two with the arrangement under the others, or one to a row.
    private func viewOnly(rows: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                previewMenu
                if rows < 3 { appearancePicker }
                if rows == 1 { arrangementPicker }
            }
            if rows == 3 { appearancePicker }
            if rows > 1 { arrangementPicker }
        }
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    /// The shape of area the drawing is previewed in: one of the three presets (EXP-17). Every
    /// preset is offered, whether or not the document is made for it. Any other shape is seen
    /// through an agent, whose `show` takes a ratio.
    private var previewMenu: some View {
        Picker("Preview (not saved)", selection: Binding(get: { previewedPreset }, set: { p in
            if let p { model.setPreview(.ratio(p.nominal)) }
        })) {
            ForEach(Preset.allCases) { Text($0.title).tag(Preset?.some($0)) }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(Text("Preview (not saved)"))
        .fixedSize()
        .help("The shape of the area the drawing is shown in, framed inside the pane. It changes nothing in the document.")
    }

    /// Whether the player is previewed as it looks in the light or in the dark. It follows the
    /// Mac until one is chosen, and is the window's, not the document's.
    private var appearancePicker: some View {
        Picker("Appearance", selection: $appearance) {
            Text("Light").tag(ColorScheme.light)
            Text("Dark").tag(ColorScheme.dark)
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(Text("Appearance"))
        .fixedSize()
        .help("Shows the explainer as it looks on a screen set to light or to dark, so you can check that its colours read well in both. It starts as this Mac is set, and changes nothing in the document.")
    }

    private var previewedPreset: Preset? {
        guard case let .ratio(r) = model.preview else { return nil }
        return Preset.allCases.first { abs($0.nominal - r) < 1e-9 }
    }

    /// The shapes and the appearances the document is made for: the controls here that change the
    /// document. The two kinds stand a little apart in one row, or the appearances under the
    /// shapes in two.
    private func madeFor(alignment: HorizontalAlignment, rows: Int = 1) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            if rows == 1 {
                HStack(spacing: 8) {
                    Text("Explainer is made for:")
                    shapeTicks
                    Divider().frame(height: 12)
                    appearanceTicks
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                    GridRow {
                        Text("Explainer is made for:")
                        HStack(spacing: 8) { shapeTicks }
                    }
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        HStack(spacing: 8) { appearanceTicks }
                    }
                }
            }
            Text("Saved to document — tells the player app which views it can use.")
                .font(.caption)
                .italic()
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .disabled(doc == nil)
    }

    private var shapeTicks: some View {
        ForEach(Preset.allCases) { preset in
            Toggle(preset.title, isOn: Binding(get: { model.madeFor.contains(preset) }, set: { on in
                report(model.setMadeFor(preset, on))
            }))
            .toggleStyle(.checkbox)
            .help("Tick the shapes of drawing area this explainer is meant to be shown in. Edit > Undo takes a change back. In any other shape, a player shows it at the nearest ticked shape, scaled and centred.")
        }
    }

    /// The last ticked appearance cannot be unticked: a document is made for at least one.
    private var appearanceTicks: some View {
        ForEach([Appearance.light, .dark], id: \.self) { appearance in
            let only = model.madeForAppearances == [appearance]
            Toggle(appearance.title, isOn: Binding(get: { model.madeForAppearances.contains(appearance) }, set: { on in
                report(model.setMadeFor(appearance, on))
            }))
            .toggleStyle(.checkbox)
            .disabled(only)
            .help(only
                ? "An explainer is made for at least one of light and dark, so this stays ticked until the other is."
                : "Tick the appearances this explainer is meant to be shown in. A player whose screen is in the other still draws it in a ticked one. Ticking one adds a value for each of the explainer's own colours that has none there. Edit > Undo takes a change back.")
        }
    }

    private func report(_ refused: [DocumentFinding]) {
        outside = refused.isEmpty ? nil : "The studio refused the change: " + refused.prefix(2).map(\.message).joined(separator: "; ")
    }

    /// The arrangement is an app's choice, not the document's, so it is kept from one document to
    /// the next (EXP-17).
    private var arrangementPicker: some View {
        Picker("App arrangement", selection: $arrangement) {
            Text("Automatic").tag(ScreenArrangement.automatic)
            Text("Caption Below").tag(ScreenArrangement.captionBelow)
            Text("Caption Beside").tag(ScreenArrangement.captionBeside)
        }
        .accessibilityLabel(Text("App arrangement"))
        .fixedSize()
        .help("A preview of how an app that plays the explainer might arrange the screen round the drawing. The app chooses its own arrangement; this is not a setting of the document. Caption Beside needs a player at least 448 points wide, which the window has unless the sidebar is widened; in a narrower one the caption is below, and the status line says so.")
    }

    private var problem: [String: DocumentValue] { model.problem(for: document.name) }

    private var samplesMenu: some View {
        Menu("Samples") {
            ForEach(Array((doc?.samples ?? []).enumerated()), id: \.offset) { _, sample in
                Button(describe(sample)) { apply(sample) }
            }
        }
        .fixedSize()
        .help("Play one of the problems the document gives as samples")
    }

    @ViewBuilder private func parameterField(_ name: String) -> some View {
        let declaration = doc?.json.value(at: "/params/\(name)")
        let type = declaration?["type"]?.string ?? ""
        switch type {
        case "bool":
            Toggle(name, isOn: Binding(
                get: { problem[name] == .truth(true) },
                set: { on in var p = problem; p[name] = .truth(on); apply(p) }))
        case "choice":
            let values = declaration?["values"]?.array?.compactMap { DocumentValue(json: $0) } ?? []
            Picker(name, selection: Binding(
                get: { problem[name].map { "\($0)" } ?? "" },
                set: { text in
                    var p = problem
                    p[name] = values.first { "\($0)" == text }
                    apply(p)
                })) {
                ForEach(values.map { "\($0)" }, id: \.self) { Text($0).tag($0) }
            }
            .accessibilityLabel(Text(verbatim: name))
            .fixedSize()
        default:
            HStack(spacing: 2) {
                Text(name).foregroundStyle(.secondary)
                TextField(name, text: Binding(get: { drafts[name] ?? "" }, set: { drafts[name] = $0 }))
                    .frame(width: 44)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(applyDrafts)
                    .help(range(declaration))
                    .accessibilityLabel(Text(verbatim: name))
                if type == "int" {
                    Stepper("", onIncrement: { step(name, by: 1) }, onDecrement: { step(name, by: -1) })
                        .labelsHidden()
                        .accessibilityLabel(Text(verbatim: name))
                }
            }
        }
    }

    private func range(_ declaration: JSONValue?) -> String {
        func bound(_ key: String) -> String {
            switch declaration?[key] {
            case let .number(n)?: Canonical.number(n)
            case let .string(s)?: s
            default: "?"
            }
        }
        return "From \(bound("min")) to \(bound("max"))"
    }

    private func describe(_ values: [String: DocumentValue]) -> String {
        (doc?.parameterOrder ?? values.keys.sorted()).compactMap { k in values[k].map { "\(k) = \($0)" } }.joined(separator: ", ")
    }

    /// Writes the played problem into the fields. The problem is read from the model, not found
    /// by this view's `document`: when the player changes because another document is shown, this
    /// runs while the view still has the document shown before.
    private func resetDrafts() {
        drafts = model.shownProblem.mapValues { "\($0)" }
    }

    private func step(_ name: String, by delta: Double) {
        guard case let .number(n)? = problem[name] else { return }
        var p = problem
        p[name] = .number(n + delta)
        apply(p)
    }

    private func applyDrafts() {
        var p = problem
        for (name, text) in drafts {
            guard let current = p[name] else { continue }
            if case .number = current {
                guard let n = Double(text.trimmingCharacters(in: .whitespaces)) else {
                    outside = "\(name) must be a number."
                    return
                }
                p[name] = .number(n)
            }
        }
        apply(p)
    }

    private func apply(_ values: [String: DocumentValue]) {
        let refused = model.setProblem(values, for: document.name)
        outside = refused.isEmpty ? nil : refused.map(\.message).joined(separator: "; ")
        if !refused.isEmpty { resetDrafts() }
    }
}

/// A row that wraps: its parts in order from the leading edge, each at its own size and centred
/// in its row, and a new row begun where the next part does not fit in the width given.
struct WrappingRow: Layout {
    var spacing: CGFloat = 10
    var rowSpacing: CGFloat = 8

    /// Each row's parts and height, and the size of the whole, in `width`.
    private func rows(in width: CGFloat, _ subviews: Subviews) -> (rows: [(parts: [(index: Int, size: CGSize)], height: CGFloat)], size: CGSize) {
        var rows: [(parts: [(index: Int, size: CGSize)], height: CGFloat)] = []
        var x: CGFloat = 0
        var widest: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if rows.isEmpty || x + spacing + size.width > width {
                rows.append((parts: [(index, size)], height: size.height))
                x = size.width
            } else {
                rows[rows.count - 1].parts.append((index, size))
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
                x += spacing + size.width
            }
            widest = max(widest, x)
        }
        let height = rows.map(\.height).reduce(0, +) + rowSpacing * CGFloat(max(rows.count - 1, 0))
        return (rows, CGSize(width: widest, height: height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(in: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(in: bounds.width, subviews).rows {
            var x = bounds.minX
            for part in row.parts {
                subviews[part.index].place(
                    at: CGPoint(x: x, y: y + (row.height - part.size.height) / 2), proposal: ProposedViewSize(part.size))
                x += part.size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }
}
