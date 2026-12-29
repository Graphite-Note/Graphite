/**
 * File: DropTintFallback.swift
 * ----------------------------
 * Layer: UI
 * Description: Takes the tint of a place to drop on away when the drag ended elsewhere, which SwiftUI leaves out for one that
 *              went over to a UIKit view; on iOS 26, which does not tell the end, a while after the drag was last over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import SwiftUI

extension View {
    /// - Parameter updateCount: Goes up as the drag moves over the view (`DropDelegate.dropUpdated`), which tints it again.
    @ViewBuilder func untintedOnceTheDragEnds(isTargeted: Binding<Bool>, updateCount: Int) -> some View {
        if #available(iOS 27, *) {
            onDropSessionUpdated { session in
                if case .ended = session.phase, isTargeted.wrappedValue { isTargeted.wrappedValue = false }
            }
        } else {
            modifier(UntintedAfterAWhile(isTargeted: isTargeted, updateCount: updateCount))
        }
    }
}

private struct UntintedAfterAWhile: ViewModifier {
    @Binding var isTargeted: Bool
    let updateCount: Int

    /// Longer than a finger rests on a row before it lets go.
    private static let longestRest = Duration.seconds(3)

    private struct Stay: Equatable {
        let isTargeted: Bool
        let updateCount: Int
    }

    func body(content: Content) -> some View {
        content.task(id: Stay(isTargeted: isTargeted, updateCount: updateCount)) {
            guard isTargeted else { return }
            do { try await ContinuousClock().sleep(for: Self.longestRest) } catch { return } // Cancelled: it moved on over the row, or left.
            isTargeted = false
        }
    }
}
#endif
