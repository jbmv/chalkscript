import SwiftUI
import UniformTypeIdentifiers

/// The list of documents: the ones in the app, and a file from the Files app.
struct HomeView: View {
    @Bindable var model: TryModel
    @State private var importing = false

    /// The `.explainer` type, and JSON for a file whose type the device does not know.
    private var types: [UTType] {
        [UTType("org.chalkscript.explainer"), UTType(filenameExtension: "explainer"), .json].compactMap { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.bundled) { entry in
                        Button { model.open(entry.url) } label: {
                            Label(entry.title, systemImage: "play.rectangle")
                                .font(.title3)
                                .padding(.vertical, 8)
                        }
                        .accessibilityIdentifier("try.entry.\(entry.url.deletingPathExtension().lastPathComponent)")
                    }
                } header: {
                    Text("In this app")
                }
                Section {
                    Button { importing = true } label: {
                        Label("Open a document from Files", systemImage: "folder")
                            .font(.title3)
                            .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("try.open")
                } footer: {
                    Text("A document is a file whose name ends in .explainer. It is played with its first sample problem. While it plays, the bar at the top comes back here, starts the explainer over and chooses the part, and a progress dot plays its step. Hold Options at the top right to change the problem, the steps the learner does and what a touch does.")
                }
            }
            .navigationTitle("ChalkScript Try")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: types) { result in
            if case let .success(url) = result { model.open(url) }
        }
    }
}
