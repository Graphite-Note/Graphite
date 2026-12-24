/**
 * File: RenderedBlockTextMenuTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The Mac's right-click menu over the text of a block drawn in Live Preview, and on its links and a table cell's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import Textual
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-23: the text answers a right click on it, so a callout offered Edit Source beside its words and not on them,
/// and a link in a callout or a table's cell had no entry that opens it.
@MainActor
final class RenderedBlockTextMenuTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.contentView = nil
        window?.close()
        window = nil
        try await super.tearDown()
    }

    func testTheTextOfACalloutOffersItsSourceAsTheRestOfItDoes() async throws {
        try show("> [!note] Title\n> Plain words of the callout\n")

        let menu = try await menu { titles in titles.contains(RenderedBlockEditSourceMenu.title) }

        XCTAssertEqual(menu.items.last?.title, RenderedBlockEditSourceMenu.title, "Last, as in the block's own menu.")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        XCTAssertEqual(revealCount, 1)
    }

    func testALinkInACalloutOffersWhereToOpenIt() async throws {
        try show("> [!note] Title\n> [[Zed|a long link through the whole line]]\n")

        let menu = try await menu { titles in titles.first == "Open Link" }

        XCTAssertEqual(menu.items.prefix(4).map(\.title), ["Open Link", "Open in New Tab", "Open to the Right", "Open in New Window"])
        XCTAssertEqual(menu.items.last?.title, RenderedBlockEditSourceMenu.title)
        menu.performActionForItem(at: 1)
        XCTAssertEqual(openedLinks, ["Zed newTab"])
    }

    func testALinkInATableCellOffersWhereToOpenItAboveTheCellsCommands() async throws {
        let host = try show("| Name |\n| --- |\n| [[Zed]] |\n")

        var items: [NSMenuItem] = []
        try await waitUntil("the link in the cell has its menu", timeoutSeconds: 5) { [self] in
            layOut()
            let points = stride(from: 6, to: host.bounds.height, by: 6).flatMap { y in stride(from: 6, to: 200, by: 12).map { x in CGPoint(x: x, y: y) } }
            items = points.lazy.compactMap { point in self.rightClick(at: point, in: host).map(host.contentMenuItems) }
                .first { items in items.first?.title == "Open Link" } ?? []
            return !items.isEmpty
        }

        XCTAssertEqual(items.prefix(4).map(\.title), ["Open Link", "Open in New Tab", "Open to the Right", "Open in New Window"])
        XCTAssertTrue(items.contains { item in item.title == "Row" }, "The table's own commands follow.")
        let menu = NSMenu()
        for item in items { menu.addItem(item) }
        menu.performActionForItem(at: 0)
        XCTAssertEqual(openedLinks, ["Zed currentTab"])
    }

    private var openedLinks: [String] = []
    private var revealCount = 0

    /// The block `markdown` as Live Preview shows it, in a window that is never on the screen.
    @discardableResult private func show(_ markdown: String) throws -> RenderedBlockHostingView {
        _ = NSApplication.shared
        var environment = LivePreviewEnvironment(root: try TemporaryVault.make(prefix: "Vault", for: self).root, textSize: 17, colorsEnabled: true,
                                                 paletteHexByName: [:], drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in },
                                                 follow: { _, _ in }, updateProperties: nil)
        environment.noteLinkOpening = ReadingNoteLinkOpening(otherSideTitle: { "Open to the Right" }) { [weak self] target, _, placement in
            self?.openedLinks.append("\(target) \(placement)")
        }
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: markdown as NSString).first)
        let entry = LivePreviewBlockEntry(block: block, range: block.range, key: LivePreviewBlockKey.keys(for: [block])[0])
        let root = LivePreviewRenderedBlocks.rootView(for: entry, environment: environment, accentHex: "#000000", colorScheme: .light,
                                                      revealSource: { [weak self] in self?.revealCount += 1 }, reportHeight: { _ in },
                                                      sourceEditing: RenderedBlockSourceEditing(replaceSource: { _, _ in }, setIsEditingInView: { _, _ in }))
        let host = RenderedBlockHost.makeRenderedBlockHost(root: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.window = window
        return host
    }

    private func layOut() {
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.displayIfNeeded()
    }

    /// The menu of the first text whose right click, a little inside its first line or its last, offers what `isWanted` looks for.
    private func menu(where isWanted: @escaping ([String]) -> Bool) async throws -> NSMenu {
        var found: NSMenu?
        try await waitUntil("a text of the block offers it", timeoutSeconds: 5) { [self] in
            layOut()
            found = textViews(below: window?.contentView).lazy.flatMap { textView in
                stride(from: 6, to: textView.bounds.height, by: 6).lazy.compactMap { y in self.menu(of: textView, at: CGPoint(x: 40, y: y)) }
            }.first { menu in isWanted(menu.items.map(\.title)) }
            return found != nil
        }
        return try XCTUnwrap(found)
    }

    private func menu(of textView: NSView, at point: CGPoint) -> NSMenu? {
        rightClick(at: point, in: textView).flatMap { event in textView.menu(for: event) }
    }

    private func rightClick(at point: CGPoint, in view: NSView) -> NSEvent? {
        NSEvent.mouseEvent(with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                           windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }

    private func textViews(below view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return (view is NSTextInteractionView ? [view] : []) + view.subviews.flatMap { subview in textViews(below: subview) }
    }
}
#endif
