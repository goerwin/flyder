import FlyderCore
import SwiftUI

/// The drawer: the folder's tree and Recent, anchored to the bottom so they sit near the
/// thumb, and Filter, New Note, Change Folder and Settings in the bottom row.
struct DrawerView: View {
    let model: FolderModel
    let voice: VoiceNotesModel
    let close: () -> Void
    let showDeleted: () -> Void
    let showRecordings: () -> Void
    let showSettings: () -> Void
    @State private var query = ""
    @State private var isPicking = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { geometry in
                ScrollView {
                    // Short lists sit at the bottom, near the thumb.
                    VStack(alignment: .leading, spacing: 0) {
                        if query.trimmingCharacters(in: .whitespaces).isEmpty { treeAndRecent } else { matches }
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .bottomLeading)
                }
                .defaultScrollAnchor(.bottom)
            }
            Divider()
            bottomRow
        }
        .background(Color(.secondarySystemBackground))
        .folderPicker(isPresented: $isPicking) { folder in
            close()
            await model.choose(folder)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.folder?.lastPathComponent ?? "").font(.title2.bold()).lineLimit(1)
            if let place { Text(place).font(.footnote).foregroundStyle(Color.quiet) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// Where the folder lives, when it's somewhere people know by name.
    private var place: String? {
        guard let path = model.folder?.path else { return nil }
        if path.contains("/Mobile Documents/") { return "iCloud Drive" }
        if path.contains("/File Provider Storage/") { return "On My iPhone" }
        return nil
    }

    // MARK: Lists

    @ViewBuilder private var treeAndRecent: some View {
        ForEach(rows(model.tree, depth: 0), id: \.node.path) { row in
            if row.node.isFolder {
                let isOpen = model.expanded.contains(row.node.path)
                DrawerRow(name: row.node.name, symbol: "folder", depth: row.depth, isOpen: isOpen) { model.toggle(row.node.path) }
                    .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            } else {
                DrawerRow(name: row.node.name, symbol: "doc.text", depth: row.depth, isCurrent: row.node.path == model.file?.path) { open(row.node.path) }
            }
        }
        if !model.recent.isEmpty {
            Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet)
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(model.recent, id: \.self) { path in
                DrawerRow(name: (path as NSString).lastPathComponent, detail: (path as NSString).deletingLastPathComponent, symbol: "clock") { open(path) }
                    .accessibilityIdentifier("recent:" + path)
            }
        }
        // Closest to the thumb, only when there's something to restore.
        let deleted = model.deletedFiles().count
        if deleted > 0 {
            let detail = "\(deleted) file\(deleted == 1 ? "" : "s") · 7 days"
            DrawerRow(name: "Recently Deleted", detail: detail, symbol: "trash", action: showDeleted)
                .accessibilityLabel("Recently Deleted")
                .accessibilityValue(detail)
                .padding(.top, 8)
        }
        let recordings = voice.recordings.count
        if recordings > 0 {
            let detail = "\(recordings) voice note\(recordings == 1 ? "" : "s") · \(VoiceNotesModel.daysKept) days"
            DrawerRow(name: "Recordings", detail: detail, symbol: "waveform", action: showRecordings)
                .accessibilityLabel("Recordings")
                .accessibilityValue(detail)
                .padding(.top, deleted > 0 ? 0 : 8)
        }
    }

    @ViewBuilder private var matches: some View {
        let found = model.filter(query)
        if found.isEmpty {
            Text("No files match").foregroundStyle(Color.quiet).frame(maxWidth: .infinity).padding()
        }
        ForEach(found, id: \.path) { match in
            DrawerRow(name: highlighted(match), symbol: "doc.text", isCurrent: match.path == model.file?.path) { open(match.path) }
                .accessibilityLabel(match.path)
        }
    }

    private func highlighted(_ match: FileMatch) -> AttributedString {
        var text = AttributedString(match.path)
        let characters = Array(text.characters.indices)
        for range in match.highlights where range.upperBound <= characters.count {
            let end = range.upperBound < characters.count ? characters[range.upperBound] : text.endIndex
            text[characters[range.lowerBound]..<end].foregroundColor = .accentColor
            text[characters[range.lowerBound]..<end].font = .body.bold()
        }
        return text
    }

    /// The tree as rows, with open folders' contents below them.
    private func rows(_ nodes: [FileNode], depth: Int) -> [(node: FileNode, depth: Int)] {
        nodes.flatMap { node in
            [(node, depth)] + (node.isFolder && model.expanded.contains(node.path) ? rows(node.children ?? [], depth: depth + 1) : [])
        }
    }

    // MARK: Bottom row

    private var bottomRow: some View {
        HStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                TextField("Filter", text: $query, prompt: Text("Filter").foregroundStyle(Color.quiet))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { if let first = model.filter(query).first { open(first.path) } }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Color(.tertiarySystemFill), in: Capsule())
            DrawerButton(symbol: "square.and.pencil", label: "New Note") {
                close()
                Task { await model.newNote() }
            }
            DrawerButton(symbol: "folder", label: "Change Folder") { isPicking = true }
            DrawerButton(symbol: "gearshape", label: "Settings", action: showSettings)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func open(_ path: String) {
        query = ""
        close()
        Task { await model.openFile(path) }
    }
}

private struct DrawerRow: View {
    var name: AttributedString
    var detail: String?
    var symbol: String
    var depth = 0
    /// For folders: nil for files.
    var isOpen: Bool?
    var isCurrent = false
    let action: () -> Void

    init(name: String, detail: String? = nil, symbol: String, depth: Int = 0, isOpen: Bool? = nil, isCurrent: Bool = false, action: @escaping () -> Void) {
        self.init(name: AttributedString(name), detail: detail, symbol: symbol, depth: depth, isOpen: isOpen, isCurrent: isCurrent, action: action)
    }

    init(name: AttributedString, detail: String? = nil, symbol: String, depth: Int = 0, isOpen: Bool? = nil, isCurrent: Bool = false, action: @escaping () -> Void) {
        self.name = name
        self.detail = detail
        self.symbol = symbol
        self.depth = depth
        self.isOpen = isOpen
        self.isCurrent = isCurrent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isOpen == true ? 90 : 0))
                    .opacity(isOpen == nil ? 0 : 0.5)
                    .frame(width: 12)
                Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).lineLimit(1)
                    if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8 + CGFloat(depth) * 16)
            .padding(.trailing, 12)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
            // The open file is marked by its background only, so nothing moves.
            .background(isCurrent ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct DrawerButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(width: 44, height: 44)
                .background(Color(.tertiarySystemFill), in: Circle())
        }
        .accessibilityLabel(label)
    }
}
