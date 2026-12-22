/**
 * File: WindowCover.swift
 * -----------------------
 * Layer: UI
 * Description: What lies over a window's tabs, so that Close Tab never closes the tab behind it, and ⌘W for the sheets
 *              that only have a Done.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// What lies over one window's tabs. The menu bar's commands go on acting on the window behind a sheet, an alert or a
/// presentation, and their shortcuts with them.
@MainActor @Observable
final class WindowCover {
    #if os(macOS)
    /// Whether a sheet or an alert is on the window, which dims the menu items that close tabs.
    private(set) var hasSheet = false
    /// The window the views it covers are in.
    @ObservationIgnored private(set) weak var window: NSWindow?

    /// What Close Tab closes, by the window that has the keyboard.
    enum CloseTarget: Equatable {
        case tab
        /// A panel beside the window, as the system's Colors.
        case panel
        case nothing
    }

    /// Stands for the tabs of `window`, the one the views it covers are in; nil once they have left it.
    func follow(_ window: NSWindow?) {
        self.window = window
        sheetChanged(isShown: window?.attachedSheet != nil)
    }

    /// A sheet begins or ends on the window.
    func sheetChanged(isShown: Bool) {
        if hasSheet != isShown { hasSheet = isShown }
    }

    /// What Close Tab closes while `keyWindow` has the keyboard, for the tabs of `window`.
    static func closeTarget(keyWindow: NSWindow?, window: NSWindow?) -> CloseTarget {
        if window?.attachedSheet != nil || keyWindow?.sheetParent != nil { return .nothing }
        guard let window, let keyWindow, keyWindow !== window else { return .tab }
        if keyWindow is NSPanel, keyWindow.styleMask.contains(.closable) { return .panel }
        // A popover of the window goes with its tab, but not with words being typed in it. Any other window, as a
        // presentation, hides the tabs.
        guard keyWindow.parent === window else { return .nothing }
        let field = keyWindow.firstResponder as? NSText
        return field?.isEditable == true && field?.string.isEmpty == false ? .nothing : .tab
    }

    /// Whether no sheet or alert covers the tabs.
    func leavesTabsInFront() -> Bool { !hasSheet }

    /// Whether Close Tab, asked for now, is for the window's tabs. A panel that has the keyboard closes instead.
    func leavesTabsToClose() -> Bool {
        switch Self.closeTarget(keyWindow: NSApp?.keyWindow, window: window) {
        case .tab: return true
        case .panel:
            NSApp.keyWindow?.performClose(nil)
            return false
        case .nothing: return false
        }
    }
    #else
    /// The iPad's items are not dimmed; they do nothing while the window is covered (`leavesTabsInFront`).
    let hasSheet = false
    @ObservationIgnored private weak var window: UIWindow?

    func follow(_ window: UIWindow?) { self.window = window }

    /// Whether Close Tab, asked for now, is for the window's tabs.
    func leavesTabsToClose() -> Bool { leavesTabsInFront() }

    /// Whether neither a sheet, a full-screen view nor an alert covers the tabs.
    func leavesTabsInFront() -> Bool {
        guard let presented = window?.rootViewController?.presentedViewController, !presented.isBeingDismissed else { return true }
        return presented.modalPresentationStyle == .popover
    }
    #endif
}

#if os(macOS)
/// Tells a window's cover which window it is in.
struct WindowCoverReader: NSViewRepresentable {
    let cover: WindowCover

    func makeNSView(context: Context) -> WindowCoverView { WindowCoverView(cover: cover) }

    func updateNSView(_ view: WindowCoverView, context: Context) {}
}

/// Tells a window's cover of the sheets that begin and end on the window it is in.
final class WindowCoverView: NSView {
    private let cover: WindowCover

    init(cover: WindowCover) {
        self.cover = cover
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let notificationCenter = NotificationCenter.default
        notificationCenter.removeObserver(self, name: NSWindow.willBeginSheetNotification, object: nil)
        notificationCenter.removeObserver(self, name: NSWindow.didEndSheetNotification, object: nil)
        cover.follow(window)
        guard let window else { return }
        notificationCenter.addObserver(self, selector: #selector(sheetWillBegin), name: NSWindow.willBeginSheetNotification, object: window)
        notificationCenter.addObserver(self, selector: #selector(sheetDidEnd), name: NSWindow.didEndSheetNotification, object: window)
    }

    @objc private func sheetWillBegin(_ notification: Notification) { cover.sheetChanged(isShown: true) }

    @objc private func sheetDidEnd(_ notification: Notification) { cover.sheetChanged(isShown: false) }
}
#else
/// Tells a window's cover which window it is in.
struct WindowCoverReader: UIViewRepresentable {
    let cover: WindowCover

    func makeUIView(context: Context) -> UIView {
        let view = WindowFollowingView(cover: cover)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private final class WindowFollowingView: UIView {
        private let cover: WindowCover

        init(cover: WindowCover) {
            self.cover = cover
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { return nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            cover.follow(window)
        }
    }
}
#endif

extension View {
    /// Close Tab's shortcut closes the sheet this view fills, on the Mac, where the tab behind it stays. Only for a sheet
    /// whose way out is Done and that holds no typed words.
    func closesSheetWithCommandW() -> some View { modifier(SheetClosingShortcut()) }
}

private struct SheetClosingShortcut: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(VaultKeyboardShortcuts.self) private var keyboardShortcuts: VaultKeyboardShortcuts?

    func body(content: Content) -> some View {
        #if os(macOS)
        content.background {
            // A sheet's own shortcut is found before the menu bar's.
            Button("Close") { dismiss() }
                .keyboardShortcut(keyboardShortcuts.map { shortcuts in shortcuts.menuShortcut(for: .closeTab) } ?? KeyboardShortcut("w"))
                .opacity(0)
                .accessibilityHidden(true)
        }
        #else
        content
        #endif
    }
}
