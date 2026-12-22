/**
 * File: OverlayScrollArea.swift
 * -----------------------------
 * Layer: UI
 * Description: Marks what a palette or a zoomed picture covers of a Mac window, so a view behind it that watches the
 *              window's scrolls, as the canvas board does, leaves the scrolls made over it alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
import SwiftUI

extension View {
    /// Keeps scrolls made over this view from the views behind it that watch the window's scrolls. Only the Mac's do.
    func keepsScrollsFromViewsBehind() -> some View {
        #if os(macOS)
        background { OverlayScrollArea() }
        #else
        self
        #endif
    }
}

#if os(macOS)
import AppKit

private struct OverlayScrollArea: NSViewRepresentable {
    func makeNSView(context: Context) -> OverlayScrollAreaView { OverlayScrollAreaView() }
    func updateNSView(_ view: OverlayScrollAreaView, context: Context) {}
}

/// An invisible view as large as the overlay, which takes no clicks.
final class OverlayScrollAreaView: NSView {
    /// The areas now in a window. Weak: an area leaves with its overlay.
    private static let areas = NSHashTable<OverlayScrollAreaView>.weakObjects()

    /// Whether an overlay of the event's window covers the place of the scroll.
    static func covers(_ locationInWindow: CGPoint, of window: NSWindow?) -> Bool {
        areas.allObjects.contains { area in
            area.window != nil && area.window === window && !area.isHiddenOrHasHiddenAncestor
                && area.bounds.contains(area.convert(locationInWindow, from: nil))
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.areas.remove(self) } else { Self.areas.add(self) }
    }
}
#endif
