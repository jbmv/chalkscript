import ChalkScript
import SwiftUI

/// The learner's screen with a thin bar above it. The bar holds what is not for the learner: the
/// document's name and the way to the options, which opens only when it is held.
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
            HStack(spacing: 12) {
                Text(verbatim: model.title)
                    .font(.footnote)
                    .lineLimit(1)
                    .accessibilityIdentifier("try.title")
                if model.showsContacts { contacts }
                Spacer(minLength: 0)
                HoldButton { options = true }
            }
            .foregroundStyle(palette.muted.color)
            .padding(.horizontal, 16)
            .frame(height: 40)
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
            GuidedView(player: guided, debugState: model.debugState, hand: model.leftHanded ? .left : .right) { model.note($0) }
        } else if let watched = model.watched {
            ExplainerView(player: watched, labels: .tryApp, hand: model.leftHanded ? .left : .right)
        }
    }

    /// The last contacts on the drawing: the largest radius each had, and whether it was followed.
    private var contacts: some View {
        HStack(spacing: 10) {
            if model.contacts.isEmpty { Text("Touch sizes are shown here") }
            ForEach(Array(model.contacts.enumerated()), id: \.offset) { _, contact in
                Text(verbatim: describe(contact))
            }
        }
        .font(.footnote.monospacedDigit())
        .accessibilityIdentifier("try.contacts")
    }

    private func describe(_ contact: TouchContact) -> String {
        let size = contact.radius.formatted(.number.precision(.fractionLength(0)))
        return "\(contact.pencil ? "Pencil" : "\(size) pt") \(contact.followed ? "followed" : "ignored")"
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

/// What an adult sets: which steps the learner does, the part to start from, the problem, the voice and the hand.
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
                        Button("Start from Watch") { model.start(at: .watch); dismiss() }
                        Button("Start from Do it with me") { model.start(at: .doWithMe); dismiss() }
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
                    Toggle("Speak the lines", isOn: $model.speaks)
                        .onChange(of: model.speaks) { model.voiceChanged() }
                    Toggle("Left-handed", isOn: $model.leftHanded)
                    Toggle("Show touch sizes", isOn: $model.showsContacts)
                } footer: {
                    Text("With touch sizes shown, the bar at the top gives the size of each contact on the drawing as it lifts, and whether the drawing followed it. A contact larger than \(TouchRules().fingertip.formatted()) points is taken for a resting hand and ignored.")
                }
                Section {
                    Button("Close this explainer", role: .destructive) {
                        dismiss()
                        model.close()
                    }
                    .accessibilityIdentifier("try.close")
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
