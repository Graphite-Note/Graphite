/**
 * File: TypingAcrossDisplays.swift
 * --------------------------------
 * Layer: UI
 * Description: Gives a note its keyboard back when iPhone Duo is opened or closed while typing in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit

/// When a note's typing ended, and when its width class last changed. Opening or closing iPhone Duo takes the note's view
/// out of the window and puts it back in the other display's column: UIKit ends the typing on the way (seen in the
/// simulator, 2026-12-24), before or after the view has its new width. The note then goes on where it was.
struct TypingBeforeAMove {
    private var endedAt: TimeInterval?
    private var width: UIUserInterfaceSizeClass = .unspecified
    private var widthChangedAt: TimeInterval?
    /// The longest the system takes to move the view from one display's column to the other's. Short, so a keyboard put away by
    /// hand does not come back when the device is opened a moment later. The hosted tests wait longer: a busy Mac takes its time.
    var longestMove: TimeInterval = 1.5

    mutating func typingEnded(at uptime: TimeInterval) { endedAt = uptime }

    /// The view's width class now. Out of a window it has none, which is no change.
    mutating func widthIs(_ currentWidth: UIUserInterfaceSizeClass, at uptime: TimeInterval) {
        guard currentWidth != .unspecified, currentWidth != width else { return }
        if width != .unspecified { widthChangedAt = uptime }
        width = currentWidth
    }

    /// Whether typing goes on in a view that came into a window: it ended a moment ago, and so did the change to the other
    /// width. A tab chosen again keeps its width, and its note waits for a tap as before.
    func goesOn(at uptime: TimeInterval) -> Bool {
        guard let endedAt, let widthChangedAt else { return false }
        return uptime - endedAt < longestMove && uptime - widthChangedAt < longestMove
    }
}

extension MarkdownTextView {
    func watchWidthForTyping() {
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (view: MarkdownTextView, _: UITraitCollection) in view.noteWidthForTyping() }
    }

    /// Also asked where the typing ends and where the view is back, as the view may have its new width before it is told.
    func noteWidthForTyping() {
        typingBeforeAMove.widthIs(traitCollection.horizontalSizeClass, at: Self.currentUptime)
    }

    /// Asked as the view comes into its window; on the next turn, once the column's views are in place.
    func takeTheKeyboardBackAfterTheMove() {
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil else { return }
            noteWidthForTyping()
            if !isFirstResponder, typingBeforeAMove.goesOn(at: Self.currentUptime) { beginEditing() }
        }
    }
}
#endif
