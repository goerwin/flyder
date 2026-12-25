import FlyderCore
import SwiftUI
import UniformTypeIdentifiers

/// Asks for the default note: any text file in Files, or a new one anywhere.
struct NotePrompt: View {
    let voice: VoiceNotesModel
    let done: () -> Void
    @State private var isPicking = false
    @State private var isCreating = false
    @State private var failure: String?
    @State private var height = 300.0

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                FlyderIcon(size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Default Note").font(.headline).accessibilityAddTraits(.isHeader)
                    Text(voice.defaultNote?.lastPathComponent ?? "None yet").font(.subheadline).foregroundStyle(Color.whisper).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text("Every voice note goes at the top of this file. It can be anywhere in Files or iCloud Drive.")
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 10) {
                button("Choose File", .violet) { isPicking = true }
                    .fileImporter(isPresented: $isPicking, allowedContentTypes: [.plainText, .markdown]) { choose($0) }
                button("New File", .white.opacity(0.14)) { isCreating = true }
                    .fileExporter(isPresented: $isCreating, document: EmptyNote(), contentType: .markdown, defaultFilename: "Voice Notes") { choose($0) }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .padding(.bottom, 14)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .voiceNoteSheet()
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .alert("Can't Use This File", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func button(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(color, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func choose(_ picked: Result<URL, Error>) {
        Task {
            do {
                try await voice.chooseNote(picked.get())
                done()
            } catch {
                failure = error is TextFileError ? "It isn't a text file." : error.localizedDescription
            }
        }
    }
}

private struct EmptyNote: FileDocument {
    static let readableContentTypes = [UTType.markdown]

    init() {}
    init(configuration: ReadConfiguration) {}
    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: Data()) }
}

private extension UTType {
    static let markdown = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
}
