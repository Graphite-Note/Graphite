/**
 * File: MadeToolbarMenus.swift
 * ----------------------------
 * Layer: Tests
 * Description: The menus the Mac toolbar's buttons make, taken through `toolbarMenuPresentation` instead of being tracked on
 *              screen: a button is chosen through its toolbar item's menu form, as from the bar's overflow menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// The menus the toolbar's buttons made, in the order they were made.
@MainActor
final class MadeToolbarMenus {
    private(set) var menus: [NSMenu] = []

    /// Shows the workspace's window with a toolbar whose menus arrive here.
    func show(_ workspace: WorkspaceModel, for testCase: XCTestCase) throws -> NSWindow {
        let rootView = GraphiteRootView(workspace: workspace)
            .environment(\.toolbarMenuPresentation, ToolbarMenuPresentation { menu, _ in self.menus.append(menu) })
        return try ReleaseVaultWindow.show(rootView, for: testCase)
    }

    /// Chooses the toolbar's button and gives the menu it made, once that menu has the entry.
    func menu(ofItem label: String, withEntry entry: String, in window: NSWindow) async throws -> NSMenu {
        // Until SwiftUI has updated the item, its menu form is AppKit's standard one, aimed at the toolbar item
        // itself, which does not reach the SwiftUI button; SwiftUI's own runs the button, as choosing it in » does.
        var chosen: NSMenuItem?
        try await waitUntil("\(label) is in the toolbar with SwiftUI's menu form") {
            window.layoutIfNeeded()
            guard let item = window.toolbar?.items.first(where: { item in item.label == label }) else { return false }
            chosen = item.menuFormRepresentation
            return chosen?.action != nil && chosen?.target !== item
        }
        let button = try XCTUnwrap(chosen)
        let madeBefore = menus.count
        NSApp.sendAction(try XCTUnwrap(button.action), to: button.target, from: button)
        try await waitUntil("\(label) made its menu with \(entry)") {
            self.menus.count > madeBefore && self.menus.last?.items.contains { item in item.title == entry } == true
        }
        return try XCTUnwrap(menus.last)
    }
}
#endif
