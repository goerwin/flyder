import Foundation
import FlyderCore

/// The palette's file history lists: a file's versions, and deleted files that have some.
@MainActor
enum HistoryRows {
    /// The file's versions that differ from `current`, newest first, like
    /// "Today at 3:10 PM   Saved · +2 −1". Choosing one calls `restore` with its text.
    static func versions(of path: String, current: String, history: HistoryWriter, restore: @escaping (String) -> Void) -> [PaletteView.Row] {
        history.versions(of: path).compactMap { version in
            guard let text = history.text(of: version, of: path), text != current else { return nil }
            let changes = LineChanges(from: current, to: text)
            return PaletteView.Row(
                title: dates.string(from: version.date),
                detail: "\(description(of: version.reason)) · +\(changes.added) −\(changes.removed)",
                toolTip: "Restoring adds \(changes.added) lines and removes \(changes.removed)"
            ) { restore(text) }
        }
    }

    /// Files with history that are gone, most recently changed first. Choosing one calls
    /// `restore` with its path and the text of its newest version.
    static func deletedFiles(history: HistoryWriter, exists: (String) -> Bool, restore: @escaping (_ path: String, _ text: String) -> Void) -> [PaletteView.Row] {
        let gone = history.files().filter { !exists($0) }.compactMap { path -> (String, FileVersion, String)? in
            guard let newest = history.versions(of: path).first, let text = history.text(of: newest, of: path) else { return nil }
            return (path, newest, text)
        }
        return gone.sorted { $0.1.date > $1.1.date }.map { path, newest, text in
            let folder = DisplayPath.string(for: (path as NSString).deletingLastPathComponent, folder: nil)
            return PaletteView.Row(
                title: (path as NSString).lastPathComponent, detail: "\(folder) · \(dates.string(from: newest.date))",
                toolTip: DisplayPath.string(for: path, folder: nil)
            ) { restore(path, text) }
        }
    }

    private static func description(of reason: FileVersion.Reason) -> String {
        switch reason {
        case .original: "Before Flyder saved over it"
        case .saved: "Saved"
        case .discarded: "Unsaved text thrown away"
        case .beforeRestore: "Before a restore"
        case .deleted: "When it was deleted"
        }
    }

    /// "Today at 3:10 PM", "Dec 1, 2026 at 9:05 AM".
    private static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}
