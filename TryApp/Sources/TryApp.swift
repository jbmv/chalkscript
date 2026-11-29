import ChalkScript
import SwiftUI

/// ChalkScript Try: plays an explainer document on the package's learner's screen on an iPad, so
/// that an explainer can be tried by hand. It is the package's own views in a second host.
@main
struct TryApp: App {
    @State private var model = TryModel()

    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView(model: model)
                // A document opened from the Files app.
                .onOpenURL { model.open($0) }
        }
    }
}

struct RootView: View {
    @Bindable var model: TryModel

    var body: some View {
        Group {
            if model.playing {
                PlayView(model: model)
            } else {
                HomeView(model: model)
            }
        }
        .alert(
            model.failure?.title ?? "", isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(verbatim: model.failure?.detail ?? "")
        }
    }
}
