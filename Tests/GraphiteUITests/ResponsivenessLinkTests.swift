import XCTest
import GraphiteTestSupport
@testable import GraphiteApple
@testable import GraphiteUI

/// `graphite://responsiveness` turns the freeze recorder on and off and marks a moment; other
/// links are left to the workspace.
@MainActor
final class ResponsivenessLinkTests: XCTestCase {
    func testTheLinkSaysWhatItAsks() throws {
        func request(_ text: String) throws -> ResponsivenessLink.Request? {
            ResponsivenessLink.request(in: try XCTUnwrap(URL(string: text)))
        }
        XCTAssertEqual(try request("graphite://responsiveness?record=on"), .turnOn)
        XCTAssertEqual(try request("GRAPHITE://Responsiveness?record=OFF"), .turnOff)
        XCTAssertEqual(try request("graphite://responsiveness?mark"), .mark)
        XCTAssertEqual(try request("graphite://responsiveness?mark=1&record=on"), .mark)
        XCTAssertNil(try request("graphite://responsiveness"))
        XCTAssertNil(try request("graphite://responsiveness?record=maybe"))
        XCTAssertNil(try request("graphite://open?vault=Vault&file=responsiveness"))
        XCTAssertNil(try request("obsidian://responsiveness?record=on"))
    }

    func testOnStartsAndKeepsTheRecorderOnAndOffStopsIt() throws {
        let suiteName = "ResponsivenessLinkTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let folder = try TemporaryVault.make(prefix: "ResponsivenessLink", for: self).root.appendingPathComponent("Responsiveness")
        let recorder = ResponsivenessRecorder(startsUnderDebugger: true)

        XCTAssertFalse(ResponsivenessLink.handle(try XCTUnwrap(URL(string: "graphite://open?vault=Vault")), recorder: recorder, defaults: defaults, folder: folder))
        XCTAssertTrue(ResponsivenessLink.handle(try XCTUnwrap(URL(string: "graphite://responsiveness?record=on")), recorder: recorder, defaults: defaults, folder: folder))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertTrue(defaults.bool(forKey: ResponsivenessRecorder.preferenceKey), "It stays on for the next launch.")
        XCTAssertTrue(ResponsivenessLink.handle(try XCTUnwrap(URL(string: "graphite://responsiveness?mark")), recorder: recorder, defaults: defaults, folder: folder))
        XCTAssertTrue(ResponsivenessLink.handle(try XCTUnwrap(URL(string: "graphite://responsiveness?record=off")), recorder: recorder, defaults: defaults, folder: folder))
        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(defaults.bool(forKey: ResponsivenessRecorder.preferenceKey))
        recorder.waitForPendingWork()
        let file = folder.appendingPathComponent(ResponsivenessLog.fileName(for: Date()))
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("\"type\":\"start\""), text)
        XCTAssertTrue(text.contains("\"note\":\"Marked by a link\""), text)
        XCTAssertTrue(text.contains("\"type\":\"stop\""), text)

        let laterRecorder = ResponsivenessRecorder()
        laterRecorder.startIfTurnedOn(defaults: defaults)
        XCTAssertFalse(laterRecorder.isRecording, "Off stays off at the next launch.")
    }
}
