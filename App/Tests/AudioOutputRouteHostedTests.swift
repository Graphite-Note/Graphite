import XCTest
import GraphiteCore
@testable import GraphiteApple

/// The hosted app is a process that hosts tests, so it plays nothing through the speakers of the Mac that runs the
/// simulator.
@MainActor
final class AudioOutputRouteHostedTests: XCTestCase {
    func testTheHostedAppDoesNotPlayThroughTheSpeakers() {
        XCTAssertEqual(AudioOutputRoute.thisProcess, .silent)
    }
}
