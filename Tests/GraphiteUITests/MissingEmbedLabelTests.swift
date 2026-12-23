/**
 * File: MissingEmbedLabelTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: An embed not found says that the vault is still being read until its files are known, in Live Preview too.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import GraphiteTestSupport
import SwiftUI
import XCTest
@testable import GraphiteUI

/// The gallery on the Graphite Guide's first page said "is not in this vault yet" while a vault just downloaded was read
/// for the first time (2026-12-23).
@MainActor
final class MissingEmbedLabelTests: XCTestCase {
    @Observable
    fileprivate final class Reading {
        var isReadingVault = true
    }

    override func setUp() async throws { HostedAccessibility.turnOn(for: self) }

    private func shownTexts(in view: NSView) -> String {
        HostedAccessibility.elements(in: view).map { element in element.label + " " + element.value }.joined(separator: "\n")
    }

    private func hosted(_ view: some View) -> NSView {
        let hostingView = NSHostingView(rootView: view.frame(width: 500, height: 120))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 120), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        return hostingView
    }

    func testALivePreviewEmbedSaysTheVaultIsBeingReadUntilItHasBeen() async throws {
        let vault = try TemporaryVault.make(prefix: "MissingEmbedLabel", for: self).root
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "![[Examples.base#Gallery]]").first)
        guard case .embed(let embed) = block.kind else { return XCTFail("The line is an embed.") }
        let reading = Reading()
        let environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil,
                                                 isReadingVault: { reading.isReadingVault })
        let view = hosted(LivePreviewEmbedView(embed: embed, environment: environment, revealSource: {}))

        try await waitUntil("The embed says that the vault is being read.") { self.shownTexts(in: view).contains("Still reading the vault") }
        XCTAssertFalse(shownTexts(in: view).contains("is not in this vault yet"))

        reading.isReadingVault = false
        try await waitUntil("The embed says that no file has its name.") {
            self.shownTexts(in: view).contains("“Examples.base#Gallery” is not in this vault yet.")
        }
        XCTAssertFalse(shownTexts(in: view).contains("Still reading the vault"))
    }

    func testTheReadingViewsEmbedSaysTheVaultIsBeingRead() async throws {
        let reading = hosted(MissingEmbedLabel(target: "Plan.png").environment(\.isReadingVault, true))
        try await waitUntil("The text is there.") { self.shownTexts(in: reading).contains("Still reading the vault") }
        let read = hosted(MissingEmbedLabel(target: "Plan.png"))
        try await waitUntil("The text is there.") { self.shownTexts(in: read).contains("“Plan.png” is not in this vault yet.") }
    }
}
#endif
