import Foundation

/// Line separator used when writing a file back to disk.
public enum LineEnding: String, Sendable, Equatable, Codable {
    case lf = "\n"
    case crlf = "\r\n"
}

public enum TextFileError: Error, Equatable {
    case binary
    case notUTF8
}

/// A UTF-8 text file. The editor works with `text` using LF only, and
/// `encoded()` restores the original line endings and BOM on save.
public struct TextFile: Sendable, Equatable, Codable {
    public var text: String
    public var lineEnding: LineEnding
    public var hasBOM: Bool

    /// Bytes inspected when looking for NUL bytes (the usual binary check).
    public static let binaryProbeLength = 8_000
    static let bom: [UInt8] = [0xEF, 0xBB, 0xBF]

    public init(text: String = "", lineEnding: LineEnding = .lf, hasBOM: Bool = false) {
        self.text = text
        self.lineEnding = lineEnding
        self.hasBOM = hasBOM
    }

    public init(decoding data: Data) throws(TextFileError) {
        if data.prefix(Self.binaryProbeLength).contains(0) {
            throw .binary
        }
        let hasBOM = data.starts(with: Self.bom)
        guard let raw = String(validating: hasBOM ? data.dropFirst(Self.bom.count) : data, as: UTF8.self) else {
            throw .notUTF8
        }
        // The first line break decides the file's line ending.
        let bytes = raw.utf8
        var lineEnding = LineEnding.lf
        if let lf = bytes.firstIndex(of: 10), lf != bytes.startIndex, bytes[bytes.index(before: lf)] == 13 {
            lineEnding = .crlf
        }
        let text = lineEnding == .crlf ? raw.replacing("\r\n", with: "\n") : raw
        self.init(text: text, lineEnding: lineEnding, hasBOM: hasBOM)
    }

    public func encoded() -> Data {
        let body = lineEnding == .crlf ? text.replacing("\n", with: "\r\n") : text
        return (hasBOM ? Data(Self.bom) : Data()) + Data(body.utf8)
    }
}
