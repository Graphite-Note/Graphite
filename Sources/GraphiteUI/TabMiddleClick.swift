/**
 * File: TabMiddleClick.swift
 * --------------------------
 * Layer: UI
 * Description: The mouse's middle button over a tab, which closes it on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import SwiftUI

/// Takes the middle button over the view it lies on and nothing else: every other event goes to what is under it.
struct TabMiddleClickArea: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> TabMiddleClickView {
        let view = TabMiddleClickView()
        view.action = action
        return view
    }

    func updateNSView(_ view: TabMiddleClickView, context: Context) { view.action = action }
}

final class TabMiddleClickView: NSView {
    var action: (() -> Void)?
    /// The button number AppKit gives the middle button; the ones above are a mouse's side buttons.
    private static let middleButtonNumber = 2
    /// The event being delivered; a test, whose window has no application to ask, gives its own.
    var currentEvent: () -> NSEvent? = { NSApplication.shared.currentEvent }

    override func hitTest(_ point: NSPoint) -> NSView? {
        switch currentEvent()?.type {
        case .otherMouseDown, .otherMouseDragged, .otherMouseUp: super.hitTest(point)
        default: nil
        }
    }

    /// AppKit sends the release only to a view that took the press.
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber != Self.middleButtonNumber { super.otherMouseDown(with: event) }
    }

    /// Released over the tab it was pressed on, as a button acts.
    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == Self.middleButtonNumber else { return super.otherMouseUp(with: event) }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
    }
}
#endif
