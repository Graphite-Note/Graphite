import Foundation
import XCTest

/// Waits until `condition` is true, for the work a test does not own: a web view that
/// loads, a callback from a framework, a background task that publishes its result. It
/// checks at once, then every `pollingIntervalSeconds`, and fails the test with the
/// description of what it waited for when `timeoutSeconds` pass first. A test that can
/// tell its own work to proceed (an injected clock, a continuation) does not poll.
///
/// It runs on the actor of its caller, so a main-actor test's condition reads main-actor
/// state directly. The hosted iPad target compiles this file as one of its own sources, so
/// both suites wait the same way.
public func waitUntil(_ description: String = "the condition", timeoutSeconds: TimeInterval = 20, pollingIntervalSeconds: TimeInterval = 0.02,
                      file: StaticString = #filePath, line: UInt = #line, isolation: isolated (any Actor)? = #isolation,
                      _ condition: () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(timeoutSeconds)
    while !(try await condition()) {
        guard ContinuousClock.now < deadline else {
            XCTFail("Timed out after \(timeoutSeconds) seconds waiting until \(description).", file: file, line: line)
            return
        }
        try await Task.sleep(for: .seconds(pollingIntervalSeconds))
    }
}

/// Lets `seconds` pass and fails at the first look at which `condition` is false: for what must not happen, such as a
/// keyboard that must not rise or a haptic that must not play. It looks as often as `waitUntil`, so something that comes
/// and goes is seen, too. Without a condition it only lets the time pass, for a system animation nothing reports the end of.
public func expectThroughout(seconds: TimeInterval, _ description: String = "the condition",
                             file: StaticString = #filePath, line: UInt = #line, isolation: isolated (any Actor)? = #isolation,
                             _ condition: () throws -> Bool = { true }) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    repeat {
        guard try condition() else { return XCTFail("It did not hold that \(description).", file: file, line: line) }
        let nextLook = ContinuousClock.now + .milliseconds(20)
        try await waitUntil("the next look at \(description)", file: file, line: line) { ContinuousClock.now >= nextLook }
    } while ContinuousClock.now < end
}
