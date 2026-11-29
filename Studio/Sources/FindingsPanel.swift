import ChalkScript
import ChalkScriptStudioCore
import SwiftUI

/// The document's findings, each with its place: the line of the file and the JSON Pointer.
/// Clicking one on a step plays that step. The heading says how many there are and opens and
/// closes the list. The list is never taller than `listMost` and scrolls within that, so the
/// panel takes the same room from the player however many findings there are.
struct FindingsPanel: View {
    let model: StudioModel
    let document: StudioDocument
    /// Whether the list is open. It is the app's, not a document's, and is kept between launches.
    @AppStorage(FindingsPanel.expandedKey) private var expanded = true

    static let expandedKey = "StudioFindingsExpanded"
    /// The most height the list takes: a finding of two lines whole and most of a second, which
    /// shows that there are more to scroll to. It is short enough that, in a window 780 points
    /// wide and 1000 tall, the player stays taller than wide and keeps its line below the
    /// drawing; left wider than tall, it would put the line beside a smaller drawing.
    static let listMost: CGFloat = 100

    var body: some View {
        VStack(spacing: 0) {
            heading
            if expanded && !document.findings.isEmpty {
                Divider()
                HeightUpTo(most: Self.listMost) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(document.findings.enumerated()), id: \.offset) { _, f in
                                row(f)
                                Divider()
                            }
                        }
                    }
                    .scrollIndicatorsFlash(onAppear: true)
                }
            }
        }
    }

    @ViewBuilder private var heading: some View {
        let label = HStack(spacing: 6) {
            if !document.findings.isEmpty {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption2)
                    .frame(width: 10)
            }
            Text(summary).font(.callout.weight(.medium))
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        Group {
            if document.findings.isEmpty {
                label
            } else {
                Button { expanded.toggle() } label: { label }
                    .buttonStyle(.plain)
                    .help(expanded ? "Hide the findings" : "Show the findings")
                    .accessibilityValue(expanded ? "Shown" : "Hidden")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var summary: String {
        let e = document.errors, w = document.warnings
        if e == 0 && w == 0 { return "No findings" }
        var parts: [String] = []
        if e > 0 { parts.append(e == 1 ? "1 error" : "\(e) errors") }
        if w > 0 { parts.append(w == 1 ? "1 warning" : "\(w) warnings") }
        return parts.joined(separator: ", ")
    }

    private func row(_ f: DocumentFinding) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: f.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(f.severity == .error ? Color.red : Color.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(place(f)).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { if let step = step(of: f) { model.play(stepNamed: step) } }
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(f.description, forType: .string)
            }
        }
    }

    /// The line, the pointer, and the code, with the problem's values when it has them.
    private func place(_ f: DocumentFinding) -> String {
        var parts: [String] = []
        if let line = document.line(of: f.path) { parts.append("line \(line)") }
        parts.append(f.path.isEmpty ? "/" : f.path)
        parts.append(f.code.rawValue)
        if let values = f.values {
            parts.append(values.keys.sorted().map { "\($0) = \(values[$0]!)" }.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    private func step(of f: DocumentFinding) -> String? {
        let parts = f.path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[1] == "steps" else { return nil }
        return String(parts[2])
    }
}

/// Gives its one view the height it asks for at the width offered, up to `most`, and no more
/// than is offered. A scroll view inside it is as tall as what it holds until that is taller
/// than `most`, and scrolls from there.
struct HeightUpTo: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let own = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? own.width, height: min(own.height, most, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
