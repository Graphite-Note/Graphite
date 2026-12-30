/**
 * File: PropertyRowSwipe.swift
 * ----------------------------
 * Layer: UI
 * Description: A property's row swiped to the left on the iPhone and the iPad, as a row of a system list: a short swipe
 *              shows Remove, a long one removes the property at once. Undo brings it back, as after Remove in its menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// Where a swiped row goes when the finger lifts, from plain numbers. Positions are measured toward the row's trailing
/// edge being uncovered: 0 is the row in its place, and -84 the row moved 84 points aside.
enum PropertyRowSwipeMotion {
    enum Rest: Equatable { case closed, open, removed }

    /// The room Remove takes beside a row left open.
    static let buttonWidth: Double = 84
    /// The share of the row's width a finger crosses to remove without a second tap.
    private static let removingShare = 0.6

    /// Whether letting go here removes the property. Only where the finger is counts, not its speed: a quick flick shows
    /// the button and removes nothing.
    static func removes(position: Double, rowWidth: Double) -> Bool {
        rowWidth > 0 && position <= -max(rowWidth * removingShare, buttonWidth * 1.5)
    }

    static func rest(position: Double, velocity: Double, rowWidth: Double) -> Rest {
        if removes(position: position, rowWidth: rowWidth) { return .removed }
        return position + GestureMotion.projectedDistance(velocity: velocity) <= -buttonWidth / 2 ? .open : .closed
    }

    /// Where the row follows the finger to: no farther than its own width, and past its place only a little.
    static func followedPosition(_ position: Double, rowWidth: Double) -> Double {
        max(GestureMotion.rubberBanded(position, lower: -.infinity, upper: 0, ceiling: 12), -rowWidth)
    }
}

/// Which of the panel's rows is swiped open: one at a time, as in a system list.
struct PropertyRowSwipeState {
    let isOpen: Bool
    /// How many properties the panel removed: a removed row that an Undo brings back before it has faded finds a new number.
    let removalCount: Int
    let open: () -> Void
    /// Closes whichever row is open.
    let close: () -> Void
    /// Closes the open row as another row's field takes the keyboard, and leaves that row being edited.
    let closeForTyping: () -> Void

    /// The swipe of the row of `key`, whose open row the editor's `entry` keeps, or else the reading view's page; nil in a
    /// panel with neither.
    @MainActor static func ofRow(_ key: String, entry: PropertyEntryRequest?, readingPage: ReadingSwipedProperty?,
                                 removalCount: Int) -> PropertyRowSwipeState? {
        if let entry {
            return PropertyRowSwipeState(isOpen: entry.rowsMode.swipedOpenKey == key, removalCount: removalCount) {
                entry.openSwipedRow(key)
            } close: { entry.calmRows() } closeForTyping: { entry.closeSwipedRow() }
        }
        return readingPage.map { page in
            PropertyRowSwipeState(isOpen: page.openKey == key, removalCount: removalCount) {
                page.openKey = key
            } close: { page.openKey = nil } closeForTyping: { page.openKey = nil }
        }
    }
}

/// The row swiped open in the reading view, whose panel has no `PropertyEntryRequest` to say so. The page holds it, so a tap
/// anywhere on the page closes the row, as a tap in the note's text does in the editor.
@MainActor @Observable final class ReadingSwipedProperty {
    var openKey: String?
}

extension EnvironmentValues {
    /// Nil in a panel drawn outside a reading page, whose rows take no swipe.
    @Entry var readingSwipedProperty: ReadingSwipedProperty?
}

/// Put on the reading view's page. It holds the open row itself, so opening one does not evaluate the page again.
struct ReadingPropertySwipePage: ViewModifier {
    @State private var swipedProperty = ReadingSwipedProperty()

    func body(content: Content) -> some View {
        content
            .environment(\.readingSwipedProperty, swipedProperty)
            .simultaneousGesture(TapGesture().onEnded { withAnimation(GraphiteMotion.animation(for: .control)) { swipedProperty.openKey = nil } },
                                 including: swipedProperty.openKey == nil ? .subviews : .all)
    }
}

/// Put on the editor's panel: a tap anywhere in it closes the open row, and so does the panel going away with its tab or for
/// the reading view. The reading page has its own (`ReadingPropertySwipePage`).
struct SwipedRowClosing: ViewModifier {
    let entry: PropertyEntryRequest?

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded { withAnimation(GraphiteMotion.animation(for: .control)) { entry?.closeSwipedRow() } },
                                 including: entry?.rowsMode.swipedOpenKey == nil ? .subviews : .all)
            .onDisappear { entry?.closeSwipedRow() }
    }
}

/// Gives a row its swipe where there is a finger to swipe it. `state` is nil in a panel that only shows the note, for its
/// whole life, so a row is never rebuilt by switching between the two branches.
struct PropertyRowSwipe: ViewModifier {
    let state: PropertyRowSwipeState?
    /// Off while a field of the row has the keyboard: a finger moving sideways there moves the cursor.
    let isEnabled: Bool
    let remove: () -> Void

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        if let state {
            content.modifier(SwipedPropertyRow(state: state, isEnabled: isEnabled, remove: remove))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(UIKit)
private struct SwipedPropertyRow: ViewModifier {
    let state: PropertyRowSwipeState
    let isEnabled: Bool
    let remove: () -> Void
    /// Where the finger has the row, or where it leaves from as it is removed; nil at rest.
    @State private var heldPosition: Double?
    @State private var rowWidth: Double = 0
    @State private var removesIfLetGo = false
    /// The property is removed, and the row stays aside while it fades.
    @State private var isLeaving = false
    @Environment(\.layoutDirection) private var layoutDirection

    private var position: Double { heldPosition ?? restPosition }
    private var restPosition: Double { state.isOpen ? -PropertyRowSwipeMotion.buttonWidth : 0 }
    /// Right to left the trailing edge is the left one, and the swipe goes to the right.
    private var direction: Double { layoutDirection == .rightToLeft ? -1 : 1 }
    /// How far past the row's sides its own drawing may reach (its tint under a drop) while it is in its place.
    private static let reachAtRest: CGFloat = 40

    func body(content: Content) -> some View {
        content
            // A tap on an open row closes it and does nothing else.
            .overlay { if state.isOpen { Color.clear.contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true) } }
            .offset(x: position * direction)
            .overlay(alignment: .trailing) { if position < 0 { removeButton } }
            // The row leaves at the panel's edge, not over the page beside it.
            .clipShape(Rectangle().inset(by: position < 0 ? 0 : -Self.reachAtRest))
            .animation(GraphiteMotion.animation(for: .control), value: state.isOpen)
            .onGeometryChange(for: Double.self) { geometry in geometry.size.width } action: { width in rowWidth = width }
            .gesture(SidewaysPanGesture(isEnabled: isEnabled, touchTypes: [.direct],
                                        begins: { velocity in state.isOpen || velocity * direction < 0 }, changed: follow, ended: letGo))
            .onChange(of: isEnabled) { if !isEnabled { withAnimation(GraphiteMotion.animation(for: .control)) { state.closeForTyping() } } }
            // Still listed after its removal: an Undo was quicker than the fade, or the note refused the edit.
            .onChange(of: state.removalCount) { if isLeaving { withAnimation(GraphiteMotion.animation(for: .control), returnToPlace) } }
            .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: removesIfLetGo)
    }

    private var removeButton: some View {
        Button(role: .destructive, action: removeProperty) {
            Image(systemName: "trash")
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: PropertyRowSwipeMotion.buttonWidth - Self.gap)
                // Past the point where letting go removes, the symbol goes with the finger, as in a system list.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: removesIfLetGo ? .leading : .trailing)
                .background(.red)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .frame(width: max(-position - Self.gap, 0))
        .clipped()
        .animation(GraphiteMotion.animation(for: .control), value: removesIfLetGo)
        .accessibilityLabel("Remove")
    }

    /// Between the row and the button.
    private static let gap: Double = 8

    private func follow(_ translation: CGFloat) {
        if heldPosition == nil, !state.isOpen { state.close() }
        let followed = PropertyRowSwipeMotion.followedPosition(restPosition + translation * direction, rowWidth: rowWidth)
        heldPosition = followed
        let removes = PropertyRowSwipeMotion.removes(position: followed, rowWidth: rowWidth)
        if removesIfLetGo != removes { removesIfLetGo = removes }
    }

    private func letGo(_ translation: CGFloat, _ velocity: CGFloat) {
        let start = position
        let rest = PropertyRowSwipeMotion.rest(position: restPosition + translation * direction, velocity: velocity * direction, rowWidth: rowWidth)
        switch rest {
        case .removed:
            // No bounce: nothing is there to be seen settling, and the property goes once the row has left.
            withAnimation(GraphiteMotion.animation(for: .control)) { heldPosition = -rowWidth } completion: { removeProperty() }
        case .open, .closed:
            let end = rest == .open ? -PropertyRowSwipeMotion.buttonWidth : 0
            let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity * direction, dy: 0),
                                                                  from: CGPoint(x: start, y: 0), to: CGPoint(x: end, y: 0))
            withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity)) {
                heldPosition = nil
                if rest == .open { state.open() } else if state.isOpen { state.close() }
            }
            removesIfLetGo = false
        }
    }

    private func close() { withAnimation(GraphiteMotion.animation(for: .control)) { state.close() } }

    /// The row stays aside while it fades, and no row is open afterwards: Undo brings the property back in its place.
    private func removeProperty() {
        heldPosition = position
        isLeaving = true
        state.close()
        remove()
    }

    private func returnToPlace() {
        heldPosition = nil
        removesIfLetGo = false
        isLeaving = false
    }
}
#endif
