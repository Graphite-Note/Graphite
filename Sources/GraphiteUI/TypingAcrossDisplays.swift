/**
 * File: TypingAcrossDisplays.swift
 * --------------------------------
 * Layer: UI
 * Description: Gives a note its keyboard back when iPhone Duo is closed while typing in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit

/// When a note's typing ended, and in which width. Closing iPhone Duo folds the split view into one column, which takes
/// the note's view out of the window and puts it back, narrower: UIKit ends the typing on the way (seen in the simulator,
/// 2026-12-24). The note then goes on where it was; opened again, the view stays in the window and nothing is needed.
struct TypingBeforeAMove {
    private var endedAt: TimeInterval?
    private var endedInWidth: UIUserInterfaceSizeClass = .unspecified
    /// The longest the system takes to move the view from one display's column to the other's.
    static let longestMove: TimeInterval = 1.5

    mutating func typingEnded(at uptime: TimeInterval, width: UIUserInterfaceSizeClass) {
        endedAt = uptime
        endedInWidth = width
    }

    /// Whether typing goes on in a view that came into a window in `width`: it ended a moment ago, in the other width. A
    /// tab chosen again keeps its width, and its note waits for a tap as before.
    func goesOn(at uptime: TimeInterval, width: UIUserInterfaceSizeClass) -> Bool {
        guard let endedAt, endedInWidth != .unspecified, width != .unspecified, width != endedInWidth else { return false }
        return uptime - endedAt < Self.longestMove
    }
}

extension MarkdownTextView {
    /// Asked as the view comes into its window; on the next turn, once the column's views are in place.
    func takeTheKeyboardBackAfterTheDeviceClosed() {
        guard typingBeforeAMove.goesOn(at: Self.currentUptime, width: traitCollection.horizontalSizeClass) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil else { return }
            beginEditing()
        }
    }
}
#endif
