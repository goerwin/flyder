import FlyderCore
import SwiftUI

/// The open folder's files. A plain list for now; the drawer replaces it.
struct FolderView: View {
    let model: FolderModel
    let name: String
    @State private var isPicking = false

    var body: some View {
        NavigationStack {
            List(model.tree, id: \.path, children: \.children) { node in
                if node.isFolder {
                    Label(node.name, systemImage: "folder")
                } else {
                    Button {
                        Task { await model.openFile(node.path) }
                    } label: {
                        Label(node.name, systemImage: "doc.text")
                    }
                    .foregroundStyle(.primary)
                }
            }
            .navigationTitle(name)
            .navigationDestination(isPresented: Binding(get: { model.file != nil }, set: { if !$0 { model.closeFile() } })) {
                if let file = model.file { FileView(file: file) }
            }
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button("Change Folder", systemImage: "folder.badge.gearshape") { isPicking = true }
                }
            }
        }
        .folderPicker(isPresented: $isPicking) { await model.choose($0) }
    }
}

/// A file's text, read only for now; the editor replaces it.
private struct FileView: View {
    let file: FolderModel.OpenFile

    var body: some View {
        Group {
            switch file.content {
            case .loading: Color.clear
            case .downloading: ProgressView("Loading...")
            case .text(let text):
                ScrollView {
                    Text(text)
                        .font(.system(size: 15, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            case .unsupported: ContentUnavailableView("Not a Text File", systemImage: "doc", description: Text("Flyder opens UTF-8 text files."))
            case .failed(let message): ContentUnavailableView("Can't Open This File", systemImage: "exclamationmark.triangle", description: Text(message))
            }
        }
        .navigationTitle((file.path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
    }
}
