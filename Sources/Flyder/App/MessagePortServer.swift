import AppKit
import FlyderCore

/// Receives `OpenMessage`s from the `flyder` CLI while Flyder is running.
@MainActor
final class MessagePortServer {
    private var port: CFMessagePort?
    private let handle: (OpenMessage) -> Void

    init(handle: @escaping (OpenMessage) -> Void) {
        self.handle = handle
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        port = CFMessagePortCreateLocal(nil, OpenMessage.portName as CFString, { _, _, data, info in
            guard let info, let data, let message = OpenMessage(data: data as Data) else { return nil }
            let server = Unmanaged<MessagePortServer>.fromOpaque(info).takeUnretainedValue()
            // The port's run loop source is on the main run loop.
            MainActor.assumeIsolated { server.handle(message) }
            return nil
        }, &context, nil)
        guard let port, let source = CFMessagePortCreateRunLoopSource(nil, port, 0) else {
            NSLog("Flyder: message port \(OpenMessage.portName) unavailable")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}
