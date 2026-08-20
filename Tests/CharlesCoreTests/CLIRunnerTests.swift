import XCTest
@testable import CharlesCore

final class CLIRunnerTests: XCTestCase {
    func testCapturesStdout() {
        let r = CLIRunner.run(command: "echo hello")
        XCTAssertEqual(r.output, "hello")
        XCTAssertEqual(r.exitCode, 0)
        XCTAssertFalse(r.timedOut)
    }

    func testCapturesStderr() {
        let r = CLIRunner.run(command: "echo oops 1>&2")
        XCTAssertEqual(r.output, "oops")
    }

    func testNonZeroExitCode() {
        let r = CLIRunner.run(command: "exit 3")
        XCTAssertEqual(r.exitCode, 3)
        XCTAssertFalse(r.timedOut)
    }

    func testTimeout() {
        let r = CLIRunner.run(command: "sleep 5", timeout: 1)
        XCTAssertTrue(r.timedOut)
        XCTAssertNil(r.exitCode)
    }

    func testTruncation() {
        // Emit ~1000 'a' characters, cap at 100 bytes.
        let r = CLIRunner.run(command: "printf 'a%.0s' $(seq 1 1000)", maxBytes: 100)
        XCTAssertTrue(r.output.hasSuffix("…(truncated)"))
        XCTAssertLessThan(r.output.utf8.count, 200)
    }
}
