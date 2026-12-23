/**
 * File: WebFrameInFoldedCalloutTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A web page in a folded callout asks for nothing on the Mac until the callout is opened, in the reading view
 *              and in Live Preview's callout.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// Docs/Guide-videos-todo.md, section 3: a lesson of the Guide has a video in the callout of each device, and only the
/// open callout's may load. The pages come from the test's own server and hold text only; nothing plays.
@MainActor
final class WebFrameInFoldedCalloutTests: XCTestCase {
    private static let notePath = "Lesson.md"
    private var server: LoopbackWebServer!
    private var root: URL!

    override func setUp() async throws {
        server = try await LoopbackWebServer(pages: ["/ipad": "<html><body>iPad</body></html>", "/mac": "<html><body>Mac</body></html>"])
        root = try TemporaryVault.make(prefix: "FoldedFrames", for: self).root
    }

    override func tearDown() async throws { server.stop() }

    private func frameTag(_ path: String) -> String { "<iframe src=\"\(server.address(path).absoluteString)\" width=\"100%\" height=\"120\"></iframe>" }

    func testTheReadingViewAsksForAFoldedCalloutsPageOnlyOnceItIsOpened() async throws {
        let note = "# Lesson\n\n> [!mac]- Steps on Mac\n> \(frameTag("/mac"))\n\n> [!ipad]- Steps on iPad\n> \(frameTag("/ipad"))\n\nThe end.\n"
        let index = try VaultIndex(databaseURL: root.appendingPathComponent(".index.sqlite"))
        let folds = CalloutFoldStore()
        let preview = MarkdownPreview(source: note, path: try VaultPath(Self.notePath), root: root, index: index, configuration: ReadingConfiguration(),
                                      headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil),
                                      navigate: { _, _ in }, openPDF: { _, _ in }, updateProperties: nil)
        try await checkThatOnlyTheOpenCalloutLoads(preview.environment(\.calloutFoldNote, (folds, Self.notePath)), folds: folds)
    }

    func testLivePreviewsCalloutAsksForItsPageOnlyOnceItIsOpened() async throws {
        let folds = CalloutFoldStore()
        var environment = LivePreviewEnvironment(root: root, textSize: 17, colorsEnabled: false, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        environment.calloutFoldNote = (folds, Self.notePath)
        let mac = try XCTUnwrap(WebFrameSyntax.frame(startingAt: 0, lineCount: 1, line: { _ in self.frameTag("/mac") })?.frame)
        let ipad = try XCTUnwrap(WebFrameSyntax.frame(startingAt: 0, lineCount: 1, line: { _ in self.frameTag("/ipad") })?.frame)
        let callouts = VStack {
            LivePreviewCalloutView(type: "mac", title: "Steps on Mac", folding: .collapsed, bodyBlocks: [.webFrame(mac)], environment: environment, revealSource: {})
            LivePreviewCalloutView(type: "ipad", title: "Steps on iPad", folding: .collapsed, bodyBlocks: [.webFrame(ipad)], environment: environment, revealSource: {})
        }
        try await checkThatOnlyTheOpenCalloutLoads(callouts, folds: folds)
    }

    private func checkThatOnlyTheOpenCalloutLoads(_ view: some View, folds: CalloutFoldStore) async throws {
        let size = CGSize(width: 700, height: 700)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .top))
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.contentView = nil; window.orderOut(nil) }

        // The callout written for the Mac is open on the Mac, though its header folds it.
        try await waitUntil("the Mac's page is asked for", timeoutSeconds: 40) {
            window.contentView?.layoutSubtreeIfNeeded()
            return self.server.requestedPaths.contains("/mac")
        }
        try await expectThroughout(seconds: 1.5, "the folded callout asks for nothing") {
            window.contentView?.layoutSubtreeIfNeeded()
            return !self.server.requestedPaths.contains("/ipad")
        }
        folds.setExpanded(true, notePath: Self.notePath, key: ReadAloudFolding.calloutKey(type: "ipad", title: "Steps on iPad", occurrence: 0))
        try await waitUntil("the opened callout's page is asked for", timeoutSeconds: 40) {
            window.contentView?.layoutSubtreeIfNeeded()
            return self.server.requestedPaths.contains("/ipad")
        }
    }
}
