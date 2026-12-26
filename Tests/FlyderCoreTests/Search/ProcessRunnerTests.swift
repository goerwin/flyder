#if os(macOS)
import XCTest
@testable import FlyderCore

final class ProcessRunnerTests: XCTestCase {
    func testMoreCommandsThanCoresAtOnceAllFinish() {
        let count = ProcessInfo.processInfo.activeProcessorCount * 2
        let finished = expectation(description: "every command finished")
        finished.expectedFulfillmentCount = count
        for number in 0..<count {
            Task.detached {
                let lines = try await ProcessRunner.lines(URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 0.2; echo \(number)"], in: "/")
                XCTAssertEqual(lines, ["\(number)"])
                finished.fulfill()
            }
        }
        wait(for: [finished], timeout: 10)
    }
}
#endif
