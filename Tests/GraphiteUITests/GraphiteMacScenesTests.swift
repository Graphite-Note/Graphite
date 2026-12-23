import XCTest
import SwiftUI
@testable import GraphiteUI

#if os(macOS)
/// The Mac's scenes: windows of workspaces, the Guide's window and a Settings scene.
@MainActor
final class GraphiteMacScenesTests: XCTestCase {
    func testTheWorkspaceWindowsHaveTheIdentifierMain() {
        XCTAssertEqual(GraphiteWindow.identifier, "main")
    }

    /// A window group of workspaces (decision 12: windows on one vault share its index), the
    /// Guide's window, which holds no workspace, and Settings.
    func testTheMacAppIsAGroupOfWorkspaceWindowsTheGuideWindowAndASettingsScene() throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let scenes = GraphiteMacScenes(processServices: device.makeServices(), launchMode: .hostedTests)
        let sceneType = String(describing: type(of: scenes.body))
        XCTAssertEqual(sceneType.components(separatedBy: "WindowGroup<").count - 1, 1)
        XCTAssertTrue(sceneType.contains("GraphiteWindowScene"))
        XCTAssertEqual(sceneType.components(separatedBy: "GuideView").count - 1, 1)
        XCTAssertEqual(sceneType.components(separatedBy: "Settings<").count - 1, 1)
    }

    /// Windows whose saves only end once every window's save has begun, as they do when all are saved together.
    private func window(named name: String, fails: Bool, begun: @escaping () -> Void, allHaveBegun: @escaping () -> Bool) -> OpenWindow {
        OpenWindow(name: { name }, isRecording: { false }, isReadingAloud: { false }, stopReadingAloud: {}, saveOpenDocuments: {
            begun()
            // Bounded: windows saved one after another would otherwise wait here for good.
            for _ in 0..<1_000 where !allHaveBegun() { await Task.yield() }
            if fails || !allHaveBegun() { throw CocoaError(.fileWriteNoPermission) }
        }, keepUnsavedDocuments: { _ in true }, presentProblem: { _ in }, hasVaultOpen: { _ in false }, openVaultIdentifier: { nil },
        hasFileInTab: { _ in false }, follow: { _ in }, corePluginDidSwitch: { _, _ in })
    }

    func testQuittingSavesEveryWindowAtOnceAndNamesTheFirstThatFailed() async {
        var begunCount = 0
        let windows = [false, true, true].enumerated().map { position, fails in
            window(named: "Window \(position)", fails: fails, begun: { begunCount += 1 }, allHaveBegun: { begunCount == 3 })
        }
        let failure = await GraphiteApplicationDelegate.saveTogether(windows)
        XCTAssertEqual(failure?.window.name(), "Window 1")
    }

    func testAWindowsWorkspaceIsMadeOnceForItsFirstFrame() throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let holder = WindowWorkspace()
        let first = holder.workspace { device.makeWorkspace() }
        XCTAssertTrue(holder.workspace { XCTFail("The window has its workspace."); return device.makeWorkspace() } === first)
    }
}
#endif
