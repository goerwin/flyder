import SwiftUI

/// The editor in a SwiftUI screen, with "Editing" / "Saved" under the title.
struct EditorView: View {
    let document: DocumentSession

    var body: some View {
        EditorRepresentable(document: document)
            .ignoresSafeArea(.container, edges: .bottom)
            .navigationTitle((document.path as NSString).lastPathComponent)
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
    }

    /// "work · Saved": the file's folder (none at the top), then the save status.
    private var subtitle: String {
        let folder = (document.path as NSString).deletingLastPathComponent
        let status = switch document.status {
        case .saved: "Saved"
        case .editing: "Editing"
        case .failed: "Not saved"
        }
        return folder.isEmpty ? status : "\(folder) · \(status)"
    }
}

private struct EditorRepresentable: UIViewControllerRepresentable {
    let document: DocumentSession

    func makeUIViewController(context: Context) -> EditorViewController { EditorViewController(document: document) }
    func updateUIViewController(_ controller: EditorViewController, context: Context) {}
}
