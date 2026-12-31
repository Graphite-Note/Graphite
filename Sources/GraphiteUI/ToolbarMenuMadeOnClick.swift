/**
 * File: ToolbarMenuMadeOnClick.swift
 * ----------------------------------
 * Layer: UI
 * Description: A menu of the Mac window's toolbar whose entries are made only when it is opened, under its button or,
 *              folded into the bar's overflow menu, at the pointer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI

/// A toolbar button that opens a menu made from `content` when it is clicked, in the toolbar's own environment.
///
/// A SwiftUI `Menu` in the Mac toolbar makes an AppKit menu item for each of its entries as soon as the bar shows it,
/// keeps them while the note is open, and makes them again whenever AppKit lays the toolbar out, as it does when a
/// note's toolbar comes back after the library. In a test window with three menus of 25 entries (2026-12-19), the
/// menus took 38.5–40.2 MB against 29.9–30.1 MB with this button, and bringing the toolbar back took 101–105 ms
/// against 25–28 ms (`Docs/Memory-and-speed-Mac-todo.md` section 5). None of these menus' entries has a keyboard
/// shortcut of its own (the menu bar's commands carry them), so nothing is lost while the menu is not made.
struct ToolbarMenuMadeOnClick<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: () -> Content
    /// Handed to the menu, whose entries read the workspace, the preferences and the rest from it as the toolbar does.
    @Environment(\.self) private var environment
    @Environment(\.toolbarMenuPresentation) private var presentation

    var body: some View {
        Button(title, toolbarSymbol: systemImage) {
            presentation.present(ToolbarMenuOpening.menu(of: content(), in: environment), NSApp.currentEvent)
        }
    }
}

/// What a toolbar button does with the menu it made: opens it (`ToolbarMenuOpening.open`), or hands it to a test.
struct ToolbarMenuPresentation: Sendable {
    let present: @MainActor @Sendable (NSMenu, NSEvent?) -> Void

    static let opening = ToolbarMenuPresentation { menu, event in ToolbarMenuOpening.open(menu, for: event) }
}

private struct ToolbarMenuPresentationKey: EnvironmentKey {
    static let defaultValue = ToolbarMenuPresentation.opening
}

extension EnvironmentValues {
    /// How the toolbar's menus made on click are shown; tests read the menu instead of tracking it on screen.
    var toolbarMenuPresentation: ToolbarMenuPresentation {
        get { self[ToolbarMenuPresentationKey.self] }
        set { self[ToolbarMenuPresentationKey.self] = newValue }
    }
}

/// Makes a toolbar's menu and opens it where a pull-down menu of that toolbar opens.
enum ToolbarMenuOpening {
    /// The room between the bottom of the toolbar button and the top of its menu.
    static let gapBelowTheButton: CGFloat = 4

    /// The menu of `content` with the environment of the toolbar that shows its button.
    @MainActor static func menu<Content: View>(of content: Content, in environment: EnvironmentValues) -> NSMenu {
        NSHostingMenu(rootView: content.environment(\.self, environment))
    }

    /// Opens `menu` under the toolbar item that `event` reached: clicked, or pressed from the keyboard while the item
    /// had the focus. Chosen from the bar's overflow menu (»), the item is not in view, so the menu opens at the pointer.
    @MainActor static func open(_ menu: NSMenu, for event: NSEvent?) {
        if let itemView = toolbarItemView(reachedBy: event) {
            let topOfTheMenu = itemView.isFlipped ? itemView.bounds.maxY + gapBelowTheButton : itemView.bounds.minY - gapBelowTheButton
            menu.popUp(positioning: nil, at: NSPoint(x: itemView.bounds.minX, y: topOfTheMenu), in: itemView)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    /// The view of the toolbar item under the event's location, or holding the keyboard focus for a key press.
    @MainActor static func toolbarItemView(reachedBy event: NSEvent?) -> NSView? {
        guard let event, let window = event.window, let items = window.toolbar?.items else { return nil }
        let itemViews = items.compactMap(\.view).filter { $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            return itemViews.first { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) }
        case .keyDown, .keyUp:
            guard let focusedView = window.firstResponder as? NSView else { return nil }
            return itemViews.first { focusedView.isDescendant(of: $0) }
        default:
            return nil
        }
    }
}
#endif
