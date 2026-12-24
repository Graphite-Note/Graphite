/**
 * File: MacMenuBarItems.swift
 * ---------------------------
 * Layer: UI
 * Description: When the Mac's menus get their items. SwiftUI makes every menu's items, with their pictures and shortcuts,
 *              before the first window. The menus of notes start with one item each, and get the rest once the window shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// Whether the menu bar offers its items, and whether macOS holds them. SwiftUI hands a menu its items when the menu opens,
/// so a menu is right whenever it is seen. A shortcut works only once macOS holds its item: the first press that may be one
/// has every menu filled before it is looked up.
@MainActor @Observable
final class MacMenuBarItems: NSObject {
    /// False until the application has finished launching, when its window is on screen. No key and no click is handled earlier.
    private(set) var areOffered = false
    /// Whether macOS holds the items of every menu, as looking up a shortcut needs.
    private(set) var areMade = false
    @ObservationIgnored private var keyMonitor: Any?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(offer), name: NSApplication.didFinishLaunchingNotification, object: nil)
    }

    /// Has the menus offer their items, and waits for the first press that may be a shortcut.
    @objc func offer() {
        guard !areOffered else { return }
        areOffered = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            if Self.mayBeShortcut(event) { self?.makeAll(in: NSApplication.shared.mainMenu) }
            return event
        }
    }

    /// Fills every menu of `menuBar` as opening it does, once.
    func makeAll(in menuBar: NSMenu?) {
        guard areOffered, !areMade, let menuBar else { return }
        Self.fill(menuBar)
        areMade = true
        stopWatchingKeys()
    }

    /// Fills the menus of `menuBar` as opening each of them does. Their submenus are filled with them.
    static func fill(_ menuBar: NSMenu) {
        for menu in menuBar.items.compactMap(\.submenu) { menu.delegate?.menuNeedsUpdate?(menu) }
    }

    /// Whether `event` is a press that a menu item may answer: ⌘ or ⌃ going down, a function key, or a key held with ⌘, ⌃ or ⌥.
    static func mayBeShortcut(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged { return !event.modifierFlags.isDisjoint(with: [.command, .control]) }
        // Typing never gets further than this.
        guard !event.heldModifierKeys.isDisjoint(with: [.command, .control, .option]) || event.modifierFlags.contains(.function) else { return false }
        return KeyCombination(event: event)?.isRecordable == true
    }

    private func stopWatchingKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    isolated deinit { stopWatchingKeys() }
}
#endif
