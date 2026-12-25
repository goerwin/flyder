import FlyderCore
import SwiftUI

/// The open file's versions from the last 7 days, by day. Tapping one shows what restoring it
/// brings back (green) and takes away (red).
struct HistoryView: View {
    let model: FolderModel
    let close: () -> Void
    @State private var versions: [FolderModel.Version] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.title) { day in
                    Section {
                        ForEach(day.versions) { version in
                            NavigationLink(value: version.id) { VersionRow(version: version) }.solidRows()
                        }
                    } header: {
                        Text(day.title).foregroundStyle(Color.quiet)
                    }
                }
            }
            .overlay {
                if versions.isEmpty {
                    ContentUnavailableView("No Other Versions", systemImage: "clock", description: Text("Versions show up here as you edit, for 7 days.").foregroundStyle(Color.quiet))
                }
            }
            .solidSheet()
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
            .navigationDestination(for: UUID.self) { id in
                if let version = versions.first(where: { $0.id == id }) {
                    VersionPreview(
                        title: version.version.date.formatted(date: .abbreviated, time: .shortened),
                        detail: version.version.reason.label,
                        lines: LineDiff(from: model.file?.document?.text ?? "", to: version.text).lines,
                        action: "Restore This Version"
                    ) {
                        close()
                        Task { await model.restore(version.text) }
                    }
                }
            }
        }
        .onAppear { versions = model.versions() }
    }

    private var days: [(title: String, versions: [FolderModel.Version])] {
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: versions) { calendar.startOfDay(for: $0.version.date) }
        return byDay.keys.sorted(by: >).map { day in
            let title = calendar.isDateInToday(day) ? "Today" : calendar.isDateInYesterday(day) ? "Yesterday" : day.formatted(date: .complete, time: .omitted)
            return (title, byDay[day] ?? [])
        }
    }
}

private struct VersionRow: View {
    let version: FolderModel.Version

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(version.version.date.formatted(date: .omitted, time: .shortened))
                Text(version.version.reason.label).font(.footnote).foregroundStyle(Color.quiet)
            }
            Spacer()
            Text("+\(version.changes.added)").foregroundStyle(Color.positive)
            Text("−\(version.changes.removed)").foregroundStyle(Color.negative)
        }
        .font(.body.monospacedDigit())
    }
}

/// A version's lines, with the restore button at the bottom, in thumb reach.
struct VersionPreview: View {
    let title: String
    let detail: String
    let lines: [LineDiff.Line]
    let action: String
    let restore: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { index in
                    DiffLine(line: lines[index])
                }
            }
            .padding(.vertical, 8)
        }
        .solidSheet()
        .navigationTitle(title)
        .quietSubtitle(detail)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(action: restore) {
                Text(action).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.violet)
            .controlSize(.large)
            .padding()
        }
    }
}

private struct DiffLine: View {
    let line: LineDiff.Line

    var body: some View {
        let (mark, color): (String, Color?) = switch line.kind {
        case .kept: (" ", nil)
        case .added: ("+", .positive)
        case .removed: ("−", .negative)
        }
        HStack(alignment: .top, spacing: 6) {
            Text(mark).foregroundStyle(color ?? .quiet)
            Text(String(line.text)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13, design: .monospaced))
        .padding(.horizontal, 12)
        .padding(.vertical, 1)
        .background(color.map { $0.opacity(0.15) } ?? .clear)
        .accessibilityElement(children: .combine)
    }
}
