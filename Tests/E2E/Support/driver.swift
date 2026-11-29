import Foundation

/// Runs AppleScript for the e2e suites without starting `osascript` for every keystroke or
/// query (~100ms each). Reads one script per line (JSON string) on stdin and writes one JSON
/// string per line on stdout: the result as `osascript` prints it ("a, b", "true", "missing
/// value"), or "" after an error.
func text(_ descriptor: NSAppleEventDescriptor) -> String {
    switch descriptor.descriptorType {
    case typeAEList:
        guard descriptor.numberOfItems > 0 else { return "" }
        return (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0).map(text) }.joined(separator: ", ")
    case typeTrue: return "true"
    case typeFalse: return "false"
    case typeBoolean: return descriptor.booleanValue ? "true" : "false"
    case typeType where descriptor.typeCodeValue == 0x6D73_6E67: return "missing value"  // 'msng'
    default: return descriptor.stringValue ?? ""
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
while let line = readLine() {
    guard let source = try? JSONDecoder().decode(String.self, from: Data(line.utf8)) else { print("\"\""); continue }
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    let output = result.map(text) ?? ""
    let encoded = (try? JSONEncoder().encode(output)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    print(encoded)
}
