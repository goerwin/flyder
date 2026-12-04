import CryptoKit
import Foundation

/// A copy of a file's text, kept for a week so it can be restored.
public struct FileVersion: Codable, Equatable, Sendable, Identifiable {
    public enum Reason: String, Codable, Sendable {
        /// The file as it was before Flyder first wrote over it.
        case original
        /// Text Flyder saved.
        case saved
        /// Unsaved text thrown away by "Reload" or "Don't Save".
        case discarded
        /// The text a restore replaced.
        case beforeRestore
        /// The file's text when it was deleted in Flyder.
        case deleted

        /// How the History list describes it.
        public var label: String {
            switch self {
            case .original: "Before Flyder saved over it"
            case .saved: "Saved"
            case .discarded: "Unsaved text thrown away"
            case .beforeRestore: "Before a restore"
            case .deleted: "When it was deleted"
            }
        }
    }

    public let id: UUID
    public let date: Date
    public let reason: Reason
    /// When the run of saves this version stands for began (see `FileHistory.record`).
    let windowStart: Date
    let digest: String
}

/// The versions of one file, newest first.
public struct FileHistory: Codable, Equatable, Sendable {
    public static let keep: TimeInterval = 7 * 24 * 60 * 60
    public static let window: TimeInterval = 5 * 60
    /// Larger files aren't kept.
    public static let maxBytes = 1_000_000

    public var path: String
    public private(set) var versions: [FileVersion] = []

    public enum Change: Equatable, Sendable {
        case added(FileVersion)
        case replaced(FileVersion, by: FileVersion)
    }

    public init(path: String) {
        self.path = path
    }

    /// Adds `text` as the newest version, unless it's the same as the newest one. A save within
    /// five minutes of the save that began the newest version replaces it: an hour of saving keeps
    /// about twelve versions, and always the last save.
    public mutating func record(_ text: String, reason: FileVersion.Reason, at date: Date, id: UUID = UUID()) -> Change? {
        let digest = Self.digest(text)
        guard versions.first?.digest != digest else { return nil }
        if reason == .saved, let newest = versions.first, newest.reason == .saved,
           date.timeIntervalSince(newest.windowStart) < Self.window {
            let version = FileVersion(id: id, date: date, reason: reason, windowStart: newest.windowStart, digest: digest)
            versions[0] = version
            return .replaced(newest, by: version)
        }
        let version = FileVersion(id: id, date: date, reason: reason, windowStart: date, digest: digest)
        versions.insert(version, at: 0)
        return .added(version)
    }

    /// Removes the versions older than a week and returns them.
    public mutating func prune(now: Date) -> [FileVersion] {
        let isOld = { (version: FileVersion) in now.timeIntervalSince(version.date) >= Self.keep }
        let old = versions.filter(isOld)
        versions.removeAll(where: isOld)
        return old
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
