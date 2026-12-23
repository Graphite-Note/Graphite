/**
 * File: WebFrameInFoldedCalloutHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of a web page in a folded callout, as the Guide's lessons show a video for each device: the page
 *              of the device in hand loads, the others ask for nothing until their callout is opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Docs/Guide-videos-todo.md, section 3. The pages come from the test's own server on the loopback address, which records
/// what is asked for; they hold text only, and nothing plays.
@MainActor
final class WebFrameInFoldedCalloutHostedTests: SettingsHostedTestCase {
    func testTheReadingViewAsksOnlyForThePageOfTheDeviceInHandUntilAnotherCalloutIsOpened() async throws {
        try await checkThatOnlyOpenCalloutsLoad(in: .reading)
    }

    func testLivePreviewAsksOnlyForThePageOfTheDeviceInHandUntilAnotherCalloutIsOpened() async throws {
        try await checkThatOnlyOpenCalloutsLoad(in: .livePreview)
    }

    private func checkThatOnlyOpenCalloutsLoad(in viewMode: NoteViewMode) async throws {
        let paths = ["/iphone", "/ipad", "/mac"]
        let server = try await LoopbackWebServer(pages: Dictionary(uniqueKeysWithValues: paths.map { path in (path, "<html><body><h1>\(path)</h1></body></html>") }))
        addTeardownBlock { server.stop() }
        func callout(_ type: String, _ title: String) -> String {
            "> [!\(type)]- \(title)\n> <iframe src=\"\(server.address("/" + type).absoluteString)\" width=\"100%\" height=\"120\"></iframe>\n>\n> The steps on this device."
        }
        let note = "# Lesson\n\n\(callout("iphone", "Steps on iPhone"))\n\n\(callout("ipad", "Steps on iPad"))\n\n\(callout("mac", "Steps on Mac"))\n\nThe end.\n"
        let vault = try TemporaryVault.make(prefix: "FoldedFrames", files: ["Lesson.md": note], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Lesson.md"))
        try XCTUnwrap(workspace.markdownSession).viewMode = viewMode
        let controller = try host(GraphiteRootView(workspace: workspace))

        let own = isPhone ? "/iphone" : "/ipad"
        try await waitUntil("the open callout's page is asked for", timeoutSeconds: 40) { server.requestedPaths.contains(own) }
        let mac = try await element(in: controller, "the Mac's callout") { object in object.accessibilityLabel?.contains("Steps on Mac") == true }
        // The page that would load beside it has had the time the open one took and more.
        try await expectThroughout(seconds: 3, "only the open callout's page is asked for") { server.requestedPaths.allSatisfy { path in path == own } }

        await follow(mac)
        try await waitUntil("the opened callout's page is asked for", timeoutSeconds: 40) { server.requestedPaths.contains("/mac") }
        try await expectThroughout(seconds: 1, "the callout still folded asks for nothing") {
            !server.requestedPaths.contains(self.isPhone ? "/ipad" : "/iphone")
        }
    }
}
#endif
