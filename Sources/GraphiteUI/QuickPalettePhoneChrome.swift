/**
 * File: QuickPalettePhoneChrome.swift
 * -----------------------------------
 * Layer: UI
 * Description: What makes the iPhone's find panel easy to leave and to read: a Cancel button beside its field, a downward swipe
 *              that closes it (decided from where the finger was going), the room kept above the panel to tap, a soft top edge
 *              where rows are scrolled out of sight, and the rows of the opening list dropped until its first heading fits.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 04/12/2026
 */

import SwiftUI

/// Whether a swipe down on the panel closes it: from where the finger would have taken the panel, not from where it stopped, so a
/// quick flick closes as surely as a long pull, and a slow pull that comes back keeps it.
enum PaletteSwipeToClose {
    /// The distance the swipe has to reach, projected.
    static let closingDistance: Double = 90
    /// Below this the finger has hardly moved, whatever its speed.
    static let minimumTranslation: Double = 16

    static func closes(translation: Double, velocity: Double) -> Bool {
        guard translation >= minimumTranslation else { return false }
        let projectedEnd = translation + GestureMotion.projectedDistance(velocity: velocity)
        return projectedEnd >= closingDistance
    }

    /// Where the panel follows the finger: down only, and less than the finger past the closing distance.
    static func followedOffset(translation: Double) -> Double {
        guard translation > 0 else { return 0 }
        return GestureMotion.rubberBanded(translation, lower: 0, upper: closingDistance, ceiling: closingDistance)
    }
}

/// How the find panel's results are sized on a phone.
enum PalettePhoneLayout {
    /// The room kept clear under the status bar, above the panel, which a tap there closes the panel from.
    static let tapOutsideStrip: CGFloat = 44

    /// How many of the farthest rows to drop from a list that is `contentHeight` tall in room for `maximumHeight`, from
    /// the rows' average height; at least one while it overflows, and never so many that fewer than one row stays.
    static func rowsToDrop(contentHeight: CGFloat, maximumHeight: CGFloat, rowCount: Int) -> Int {
        guard rowCount > 1, contentHeight > maximumHeight + 0.5 else { return 0 }
        let averageRowHeight = contentHeight / CGFloat(rowCount)
        let overflowingRows = Int(((contentHeight - maximumHeight) / averageRowHeight).rounded(.down))
        return min(max(overflowingRows, 1), rowCount - 1)
    }
}

/// A swipe down on the panel that follows the finger and closes it, as a sheet does.
struct PaletteSwipeHandle: ViewModifier {
    let isEnabled: Bool
    /// True over the list of rows, whose own taps and long presses would otherwise take the drag.
    var winsOverRows = false
    /// How far the panel has followed the finger, kept by the panel.
    @Binding var offset: CGFloat
    let close: () -> Void

    // In the screen's space: the panel moves with the finger, so its own space would cancel the movement out.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in offset = PaletteSwipeToClose.followedOffset(translation: value.translation.height) }
            .onEnded { value in
                if PaletteSwipeToClose.closes(translation: value.translation.height, velocity: value.velocity.height) {
                    close()
                } else {
                    withAnimation(GraphiteMotion.animation(for: .control)) { offset = 0 }
                }
            }
    }

    // One view tree whatever the state: switching between `if` branches gave the scrolling list a new identity each time
    // it reached its top, which sent it back to its bottom. The masks turn each gesture on or off instead.
    func body(content: Content) -> some View {
        content
            .highPriorityGesture(swipe, including: isEnabled && winsOverRows ? .all : .subviews)
            .simultaneousGesture(swipe, including: isEnabled && !winsOverRows ? .all : .subviews)
    }
}

/// Fades the top edge of a scrolling list where rows lie above what is shown, so a row half shown there reads as scrolled
/// away, not as cut off.
struct PaletteTopEdgeFade: ViewModifier {
    let hasRowsAbove: Bool
    private static let fadeHeight: CGFloat = 14

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [hasRowsAbove ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fadeHeight)
                Color.black
            }
        }
    }
}

/// The Cancel button beside the phone's find field: the way out the panel shows, 44 points tall.
struct PaletteCancelButton: View {
    let close: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button("Cancel", action: close)
            .font(.body)
            // In light appearance the vault's accent, as the panel's other controls: the system blue on the glass was 3:1. The
            // palette's accent is not lightened for dark grounds (2.4:1 there), where the system blue reads (measured 2026-12-04).
            .tint(colorScheme == .light ? accent : nil)
            .frame(minHeight: 44)
            // One word on one line at every text size: it wrapped to "Can-cel" at the accessibility sizes.
            .fixedSize()
            .accessibilityLabel("Cancel")
            .accessibilityIdentifier("findCancel")
            .accessibilityShowsLargeContentViewer { Label("Cancel", systemImage: "xmark") }
    }
}
