import ChalkScript
import SwiftUI

/// The learner's screen with a bar above it. The bar holds what is not for the learner: the way
/// back to the list, the document's name, the part to play, starting over, and the way to the
/// options, which alone opens only when it is held.
struct PlayView: View {
    @Bindable var model: TryModel
    @State private var options = false
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.explainerStyle) private var style

    /// The appearance the document is drawn in (EXP-20): the device's, or the one the document is
    /// made for when it is not made for that.
    private var scheme: ColorScheme {
        let asked: Appearance = systemScheme == .dark ? .dark : .light
        return Appearance.use(asked: asked, madeFor: model.document?.appearances ?? Appearance.both).used == .dark ? .dark : .light
    }

    var body: some View {
        let palette = style.palette(dark: scheme == .dark)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { model.close() } label: { Label("Documents", systemImage: "chevron.left") }
                    .accessibilityIdentifier("try.back")
                Text(verbatim: model.title)
                    .font(.footnote)
                    .foregroundStyle(palette.muted.color)
                    .lineLimit(1)
                    .accessibilityIdentifier("try.title")
                Spacer(minLength: 0)
                if let guided = model.guided { partMenu(guided) }
                Button { model.start(at: .watch) } label: { Label("Start over", systemImage: "backward.end") }
                    .accessibilityIdentifier("try.startOver")
                HoldButton { options = true }
                    .foregroundStyle(palette.muted.color)
            }
            .buttonStyle(.bordered)
            .tint(palette.ink.color)
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(height: 52)
            if model.showsContacts { readout.foregroundStyle(palette.muted.color) }
            player
                .id(model.serial)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .background(palette.sheet.color)
        .environment(\.colorScheme, scheme)
        .sheet(isPresented: $options) { OptionsView(model: model) }
    }

    @ViewBuilder private var player: some View {
        if let guided = model.guided {
            GuidedView(
                player: guided, debugState: model.debugState, dotsJump: model.dotsJump, hand: model.leftHanded ? .left : .right,
                touchRules: model.touchRules
            ) { model.note($0) }
        } else if let watched = model.watched {
            ExplainerView(player: watched, labels: .tryApp, dotsJump: model.dotsJump, hand: model.leftHanded ? .left : .right)
        }
    }

    /// The part playing, and a menu of the parts: choosing one plays it from its start.
    private func partMenu(_ guided: GuidedPlayer) -> some View {
        Menu {
            ForEach(guided.parts, id: \.self) { part in
                Button {
                    model.start(at: part)
                } label: {
                    if part == guided.part {
                        Label(guided.labels.name(part), systemImage: "checkmark")
                    } else {
                        Text(verbatim: guided.labels.name(part))
                    }
                }
                .accessibilityIdentifier("try.part.\(part.rawValue)")
            }
        } label: {
            Label(guided.labels.name(guided.part), systemImage: "chevron.up.chevron.down")
        }
        .accessibilityIdentifier("try.part")
    }

    /// What Show touch sizes shows: the last contacts on the drawing, each with its size and what
    /// became of it, and whether the controls beside the drawing take a press now.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 14) {
                if model.contacts.isEmpty { Text("Touch the drawing: the size of each contact is shown here as it lifts") }
                ForEach(Array(model.contacts.enumerated()), id: \.offset) { _, contact in
                    Text(verbatim: describe(contact))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("try.contacts")
            if let guided = model.guided {
                // The palm rule is not observed and changes with time alone, so it is read again.
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    Text(verbatim: describe(guided.palm, labels: guided.labels))
                        .accessibilityIdentifier("try.controls")
                }
            }
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private func describe(_ contact: TouchContact) -> String {
        if contact.pencil { return "Pencil: followed" }
        func points(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
        let size = points(contact.landed) == points(contact.radius) ? points(contact.radius) : "\(points(contact.landed)) to \(points(contact.radius))"
        let limit = points(model.fingertip)
        let outcome = switch contact.outcome {
        case .followed: "followed"
        case .tooLarge: "ignored, landed over \(limit)"
        case .second: "ignored, another touch was followed"
        case .grew: "let go, grew over \(limit) before it moved"
        case .gaveWay: "let go, at rest when a new touch landed"
        }
        return "\(size) pt: \(outcome)"
    }

    private func describe(_ palm: PalmGuard, labels: GuidedLabels) -> String {
        let state = switch palm.hold {
        case nil: "Controls take a press"
        case .touchDown: "Controls ignore a press: a touch is on the drawing"
        case .afterLift: "Controls ignore a press: a touch on the drawing has just lifted"
        }
        guard let ignored = palm.lastIgnored else { return state }
        let name = switch GuidedPlayer.ColumnControl(rawValue: ignored) {
        case .again: labels.again
        case .showMe: labels.showMe
        case .why: labels.why
        case .primary, nil: "the large control"
        }
        return "\(state). The last press, on \(name), was ignored"
    }
}

/// The way to the options. A tap does nothing: it opens when held for `seconds`, which a learner
/// who brushes it or taps it does not do. A screen reader activates it as a button.
struct HoldButton: View {
    static let seconds = 1.5
    let action: () -> Void
    @State private var holding = false

    var body: some View {
        Label("Hold for options", systemImage: "gearshape")
            .font(.footnote)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(alignment: .leading) {
                // Fills from the left while it is held, so that an adult sees that holding works.
                GeometryReader { geo in
                    Capsule()
                        .fill(.primary.opacity(0.15))
                        .frame(width: holding ? geo.size.width : 0)
                        .animation(holding ? .linear(duration: Self.seconds) : .easeOut(duration: 0.15), value: holding)
                }
                .clipShape(Capsule())
            }
            .overlay(Capsule().stroke(.primary.opacity(0.25), lineWidth: 1))
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: Self.seconds, maximumDistance: 40) {
                holding = false
                action()
            } onPressingChanged: { holding = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Options")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityIdentifier("try.options")
    }
}

/// What an adult sets: which steps the learner does, the problem, whether a dot plays its step,
/// the voice, the hand, and which contacts the drawing follows.
struct OptionsView: View {
    @Bindable var model: TryModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if model.guided != nil {
                    Section {
                        Picker("Learner does", selection: Binding(get: { model.shownLearnerSteps }, set: { model.setLearnerSteps($0) })) {
                            Text("Every step").tag(LearnerSteps.every)
                            ForEach(1...max(1, model.doable), id: \.self) { visit in
                                Text("Fading, visit \(visit)").tag(LearnerSteps.fading(visit: visit))
                            }
                        }
                        .accessibilityIdentifier("try.learnerSteps")
                    } header: {
                        Text("Do it with me")
                    } footer: {
                        Text(model.learnerStepsNote)
                    }
                } else if let why = model.watchedOnly {
                    Section {
                        Text(verbatim: why)
                    } header: {
                        Text("Watched steps only")
                    }
                }
                if model.problems.count > 1 {
                    Section("Problem") {
                        Picker("Problem", selection: Binding(get: { model.problem }, set: { model.setProblem($0) })) {
                            ForEach(Array(model.problems.enumerated()), id: \.offset) { i, problem in
                                Text(verbatim: model.describe(problem)).tag(i)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                Section {
                    Toggle("Dots play their step", isOn: $model.dotsJump)
                        .accessibilityIdentifier("try.dotsJump")
                } header: {
                    Text("Getting around")
                } footer: {
                    Text("On, a press on a progress dot plays that step, for an adult who is trying the explainer. Turn it off for a child's session: a learner's dots only show progress.")
                }
                Section {
                    Toggle("Speak the lines", isOn: $model.speaks)
                        .onChange(of: model.speaks) { model.voiceChanged() }
                    Toggle("Left-handed", isOn: $model.leftHanded)
                }
                Section {
                    Stepper(value: $model.fingertip, in: TryModel.fingertipRange, step: 10) {
                        LabeledContent("Largest contact followed", value: "\(model.fingertip.formatted()) pt")
                    }
                    .accessibilityIdentifier("try.fingertip")
                    Toggle("Show touch sizes", isOn: $model.showsContacts)
                        .accessibilityIdentifier("try.showsContacts")
                } header: {
                    Text("Touches on the drawing")
                } footer: {
                    Text("The drawing follows one finger or Pencil at a time. A contact that lands larger than the limit is taken for a resting hand and ignored; a finger laid flat is read at 50 to 70 points and a hand at over 100. Raise the limit if a finger is ignored, and lower it if a resting hand makes marks. With touch sizes shown, a line under the bar gives the size of each contact as it lifts and why it was or was not followed, and says when the controls beside the drawing ignore a press and why.")
                }
            }
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
