import Foundation

/// What the `flyder` CLI sends to a running Flyder over its message port,
/// skipping LaunchServices (~90ms per call from a fresh process).
public enum OpenMessage: Equatable, Sendable {
    case open([String])
    case quit

    public static let portName = "com.goerwin.Flyder.open"

    public var data: Data {
        let payload: [String] = switch self {
        case .open(let paths): ["open"] + paths
        case .quit: ["quit"]
        }
        return (try? JSONEncoder().encode(payload)) ?? Data()
    }

    public init?(data: Data) {
        guard let payload = try? JSONDecoder().decode([String].self, from: data), let kind = payload.first else { return nil }
        switch kind {
        case "open": self = .open(Array(payload.dropFirst()))
        case "quit" where payload.count == 1: self = .quit
        default: return nil
        }
    }
}
