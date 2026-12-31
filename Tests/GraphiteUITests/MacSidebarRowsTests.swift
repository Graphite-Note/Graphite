/**
 * File: MacSidebarRowsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The Mac's Tags and Properties rows look like the system's sidebar list, and only those on screen are made.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacSidebarRowsTests: XCTestCase {
    /// Where the parts of the rows are, by name, and which rows were made.
    private final class RowsSeen {
        var frames: [String: CGRect] = [:]
        var madeRows: Set<Int> = []
    }

    /// A row as the Tags panel's: a symbol, a name and a number.
    private struct Row: View {
        let number: Int
        let seen: RowsSeen

        var body: some View {
            HStack {
                Label { Text("topic").modifier(FrameNote(name: "name \(number)", seen: seen)) } icon: {
                    Image(systemName: "number").modifier(FrameNote(name: "symbol \(number)", seen: seen))
                }
                Spacer(minLength: 8)
                Text("7").font(.callout.monospacedDigit()).modifier(FrameNote(name: "number \(number)", seen: seen))
            }
            .rowHoverHighlight()
            .onAppear { seen.madeRows.insert(number) }
        }
    }

    private struct FrameNote: ViewModifier {
        let name: String
        let seen: RowsSeen

        func body(content: Content) -> some View {
            content.onGeometryChange(for: CGRect.self, of: { geometry in geometry.frame(in: .global) }, action: { frame in seen.frames[name] = frame })
        }
    }

    private func show(_ view: some View) throws -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        window.layoutIfNeeded()
        return window
    }

    func testTheRowsStandWhereTheSystemsSidebarListPutsThem() async throws {
        let inList = RowsSeen(), inStack = RowsSeen()
        let rowHeight = FileTreeMetrics.systemSidebarRowHeight
        let listWindow = try show(List { Section { ForEach(0..<4, id: \.self) { number in Row(number: number, seen: inList) } } }
            .listStyle(.sidebar).environment(\.defaultMinListRowHeight, rowHeight))
        let stackWindow = try show(MacSidebarRows { Section { ForEach(0..<4, id: \.self) { number in Row(number: number, seen: inStack) } } })
        try await waitUntil("both have placed their rows") {
            listWindow.layoutIfNeeded()
            stackWindow.layoutIfNeeded()
            return inList.frames.count == 12 && inStack.frames.count == 12
        }

        for (name, frame) in inList.frames {
            let frameInStack = try XCTUnwrap(inStack.frames[name])
            XCTAssertEqual(frameInStack.minX, frame.minX, accuracy: 0.5, name)
            XCTAssertEqual(frameInStack.midY, frame.midY, accuracy: 0.5, name)
            XCTAssertEqual(frameInStack.width, frame.width, accuracy: 0.5, name)
        }
    }

    func testOnlyTheRowsOnScreenAreMade() async throws {
        let seen = RowsSeen()
        let window = try show(MacSidebarRows { Section { ForEach(0..<3_000, id: \.self) { number in Row(number: number, seen: seen) } } })
        try await waitUntil("the rows show") {
            window.layoutIfNeeded()
            return seen.madeRows.contains(0)
        }

        XCTAssertLessThan(seen.madeRows.count, 100, "A window 800 points high shows at most 33 rows.")
    }

    func testTheSidebarShowsTagsAndPropertiesWithoutAListAndASearchWithOne() async throws {
        let vault = try TemporaryVault.make(prefix: "MacSidebarRows", files: ["Note.md": "#exam words"], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let window = try show(NavigationStack {
            VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        }.defaultAppStorage(device.defaults))
        func tables() -> [NSTableView] { Self.views(NSTableView.self, in: window.contentView) }

        for panel in [SidebarPanel.tags, .properties] {
            workspace.sidePanels.sidebarPanel = panel
            try await waitUntil("\(panel) takes the file tree's place") {
                window.layoutIfNeeded()
                return tables().isEmpty
            }
        }
        workspace.sidebarSearch.query = "words"
        try await waitUntil("a search has its list") {
            window.layoutIfNeeded()
            return !tables().isEmpty
        }
    }

    private static func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView?) -> [Kind] {
        guard let view else { return [] }
        return (view as? Kind).map { [$0] } ?? view.subviews.flatMap { subview in views(kind, in: subview) }
    }
}
#endif
