/**
 * File: ToolbarSearchLaunchFocus.swift
 * ------------------------------------
 * Layer: UI
 * Description: Keeps the Mac's toolbar search field from taking the keyboard when a vault window first shows. AppKit gives
 *              a new window's first key view the keyboard, and in a vault window that is the toolbar's search field, so the
 *              search operators' suggestions opened over the window at launch. The window's first time as key window
 *              takes the keyboard back from the field once; a search asked for later (⌘F, a click) is left alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI

/// Placed in the sidebar's background: when its window first becomes the key window, the search field gives up the keyboard
/// it was handed by AppKit rather than asked for.
struct ToolbarSearchLaunchFocus: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowWatchingView { WindowWatchingView() }
    func updateNSView(_ nsView: WindowWatchingView, context: Context) {}

    final class WindowWatchingView: NSView {
        private var hasWatchedAWindow = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !hasWatchedAWindow, let window else { return }
            hasWatchedAWindow = true
            // A window already key when the sidebar arrives: the field AppKit chose is seen on the next turn of the run loop.
            if window.isKeyWindow {
                releaseOnTheNextTurn(in: window)
                return
            }
            NotificationCenter.default.addObserver(self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
        }

        /// AppKit hands the window's first key view the keyboard as the window is ordered in; the next turn of the main run
        /// loop after the window first becomes key sees the field it chose.
        @objc private func windowDidBecomeKey(_ notification: Notification) {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: notification.object)
            if let window = notification.object as? NSWindow { releaseOnTheNextTurn(in: window) }
        }

        private func releaseOnTheNextTurn(in window: NSWindow) {
            DispatchQueue.main.async { [weak window] in
                if let window { ToolbarSearchLaunchFocus.releaseSearchField(in: window) }
            }
        }
    }

    /// Takes the keyboard from a search field the window's first responder edits, leaving every other first responder.
    /// - Returns: Whether a search field gave up the keyboard.
    @discardableResult
    static func releaseSearchField(in window: NSWindow) -> Bool {
        guard let fieldEditor = window.firstResponder as? NSText, fieldEditor.delegate is NSSearchField else { return false }
        return window.makeFirstResponder(nil)
    }
}
#endif
