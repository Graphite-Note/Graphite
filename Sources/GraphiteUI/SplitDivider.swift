/**
 * File: SplitDivider.swift
 * ------------------------
 * Layer: UI
 * Description: The line between the two sides of the documents area: dragged to resize them, with the finger's speed
 *              when it lets go, double-tapped to even them, adjusted by VoiceOver, and held still on a display's fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The line between the two sides; dragging it resizes them, and a double tap evens them.
/// It runs down between sides side by side and across between sides one above the other.
/// Held on a display's fold, it does neither: the fold decides the sides' sizes until the
/// display opens flat, when the sides take back the sizes they had.
struct SplitDivider: View {
    /// Across the line: its width between sides side by side, its height between sides one
    /// above the other. A mouse needs less room than a finger, and the Mac's own dividers are a line without a handle.
    #if os(macOS)
    static let thickness: CGFloat = 5
    private static let grabOutset: CGFloat = 2
    #else
    static let thickness: CGFloat = 11
    private static let grabOutset: CGFloat = 8
    #endif
    static let coordinateSpaceName = "WorkspacePanes"
    #if !os(macOS)
    private static let handleThickness: CGFloat = 5
    private static let handleLength: CGFloat = 40
    /// The handle's size while it is held, as iPadOS's own Split View handle thickens.
    private static let heldHandleThickness: CGFloat = 7
    private static let heldHandleLength: CGFloat = 56
    #endif
    let direction: SplitDirection
    let fraction: Double
    let isHeldByFold: Bool
    let drag: (CGFloat) -> Void
    /// The finger let go, moving at this speed along the split in points a second, toward the second side when positive.
    let endDrag: (CGFloat) -> Void
    let setFraction: (Double) -> Void
    /// A finger or the pointer is down on the handle, before it has moved; the state goes back by itself if the touch is taken.
    @GestureState private var isHeld = false
    @State private var isPointedAt = false
    /// Counts the double taps that evened the sides, which the finger feels.
    @State private var evenedCount = 0

    private var isSideBySide: Bool { direction == .sideBySide }

    var body: some View {
        line
        .frame(width: isSideBySide ? Self.thickness : nil, height: isSideBySide ? nil : Self.thickness)
        .frame(maxWidth: isSideBySide ? nil : .infinity, maxHeight: isSideBySide ? .infinity : nil)
        // Drawn thin and touched over 27 points, so a finger finds it without taking the
        // text beside it; the pointer, over 9.
        .contentShape(Rectangle().inset(by: -Self.grabOutset))
        .allowsHitTesting(!isHeldByFold)
        .dragCursor(isSideBySide ? .leftRightResize : .upDownResize)
        // Measured in the panes' space: the divider itself moves while it is dragged.
        // A drag whose release went to another app ends where it is: the next one jumped back to where that one had begun.
        .dragThatAlwaysEnds(minimumDistance: 1, coordinateSpace: .named(Self.coordinateSpaceName), changed: { value in
            drag(isSideBySide ? value.translation.width : value.translation.height)
        }, ended: { value in
            endDrag((isSideBySide ? value?.velocity.width : value?.velocity.height) ?? 0)
        })
        .onTapGesture(count: 2) {
            evenedCount += 1
            setFraction(0.5)
        }
        #if !os(macOS)
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isHeld) { _, isHeldNow, _ in isHeldNow = true })
        .onHover { isOver in isPointedAt = isOver }
        .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: evenedCount)
        #endif
        .accessibilityElement()
        .accessibilityLabel("Divider between the two sides")
        .accessibilityValue(isHeldByFold ? "At the fold" : "\(Int((fraction * 100).rounded())) percent for the \(isSideBySide ? "left" : "top") side")
        .accessibilityAdjustableAction { direction in
            guard !isHeldByFold else { return }
            switch direction {
            case .increment: setFraction(fraction + 0.05)
            case .decrement: setFraction(fraction - 0.05)
            @unknown default: break
            }
        }
        // Over both sides: the second side, laid out after it, took the pointer and the finger in the outset on its side.
        .zIndex(1)
    }

    /// The hairline and, where a finger takes it, its handle.
    private var line: some View {
        ZStack {
            Rectangle().fill(.separator)
                .frame(width: isSideBySide ? 1 : nil, height: isSideBySide ? nil : 1)
                // To the screen's edge on a phone, as the notes beside it run there.
                .ignoresSafeArea(.container, edges: isSideBySide && PencilToolbarStyle.isPhone ? .bottom : [])
            #if !os(macOS)
            handle
            #endif
        }
    }

    #if !os(macOS)
    private var handle: some View {
        let thickness = isHeld ? Self.heldHandleThickness : Self.handleThickness
        let length = isHeld ? Self.heldHandleLength : Self.handleLength
        return Capsule()
            .fill(isHeld || isPointedAt ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
            .frame(width: isSideBySide ? thickness : length, height: isSideBySide ? length : thickness)
            .opacity(isHeldByFold ? 0 : 1)
            .animation(GraphiteMotion.animation(for: .control), value: isHeld)
            .animation(GraphiteMotion.animation(for: .control), value: isPointedAt)
    }
    #endif
}
