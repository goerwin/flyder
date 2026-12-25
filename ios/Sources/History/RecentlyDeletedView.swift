import FlyderCore
import SwiftUI

/// Files deleted in the last 7 days, from their history. Restoring one puts it back where it was.
struct RecentlyDeletedView: View {
    let model: FolderModel
    let close: () -> Void
    @State private var files: [FolderModel.DeletedFile] = []
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List(files) { file in
                NavigationLink(value: file.path) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((file.path as NSString).lastPathComponent)
                        Text(detail(file)).font(.footnote).foregroundStyle(Color.quiet)
                    }
                }
                .solidRows()
            }
            .overlay { if files.isEmpty { ContentUnavailableView("No Deleted Files", systemImage: "trash") } }
            .solidSheet()
            .navigationTitle("Recently Deleted")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
            .navigationDestination(for: String.self) { path in
                if let file = files.first(where: { $0.path == path }) {
                    VersionPreview(
                        title: (file.path as NSString).lastPathComponent, detail: detail(file),
                        lines: LineDiff(from: "", to: file.text).lines.filter { $0.kind == .added },
                        action: "Restore"
                    ) {
                        Task {
                            do {
                                try await model.restoreDeleted(file)
                                close()
                            } catch {
                                failure = error.localizedDescription
                            }
                        }
                    }
                }
            }
            .alert("Can't Restore", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK") {}
            } message: {
                Text(failure ?? "")
            }
        }
        .onAppear { files = model.deletedFiles() }
    }

    /// "work · Deleted Dec 3, 3:10 PM"
    private func detail(_ file: FolderModel.DeletedFile) -> String {
        let folder = (file.path as NSString).deletingLastPathComponent
        let when = file.date.formatted(date: .abbreviated, time: .shortened)
        return folder.isEmpty ? when : "\(folder) · \(when)"
    }
}
