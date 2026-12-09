/**
 * File: WindowsMenuTitle.swift
 * ----------------------------
 * Layer: UI
 * Description: The Mac's Window menu names a window after its document alone: the word count the toolbar shows under the
 *              name is not part of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI

/// AppKit lists a window in the Window menu as its title with its subtitle in brackets ("Welcome.md (70 words · 464
/// characters)"). Each time the subtitle changes, the entry is set back to the title alone.
struct WindowsMenuTitle: NSViewRepresentable {
    /// The window's subtitle, whose changes AppKit writes into the Window menu.
    let subtitle: String

    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ view: NSView, context: Context) {
        // After SwiftUI has given the window its new subtitle, which rewrites the entry.
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window, !window.title.isEmpty, !window.isExcludedFromWindowsMenu else { return }
            NSApp.changeWindowsItem(window, title: window.title, filename: false)
        }
    }
}
#endif
