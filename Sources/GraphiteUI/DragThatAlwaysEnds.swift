/**
 * File: DragThatAlwaysEnds.swift
 * ------------------------------
 * Layer: UI
 * Description: A drag that is told to be over even when the button's release never reaches the window, as happens when
 *              a menu, a panel or another app takes the mouse in the middle of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

/// SwiftUI leaves out `onEnded` for a drag whose release was lost. The next press, a click too, then puts the gesture's
/// own state back, before the drag it may begin: that is when the lost drag ends here.
private struct DragThatAlwaysEnds<Space: CoordinateSpaceProtocol>: ViewModifier {
    let minimumDistance: CGFloat
    let coordinateSpace: Space
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value?) -> Void
    @State private var isUnderWay = false
    @GestureState private var isHeld = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace)
                .updating($isHeld) { _, isHeldNow, _ in isHeldNow = true }
                .onChanged { drag in
                    isUnderWay = true
                    changed(drag)
                }
                .onEnded { drag in
                    isUnderWay = false
                    ended(drag)
                })
            #if os(macOS)
            // Comes after `onEnded` when there is one, as measured on the Mac; touches have not shown the fault.
            .onChange(of: isHeld) { _, isHeldNow in
                guard !isHeldNow, isUnderWay else { return }
                isUnderWay = false
                ended(nil)
            }
            #endif
    }
}

extension View {
    /// A drag from `minimumDistance` on. `ended` is called once for every drag, with nil for one whose release was lost.
    func dragThatAlwaysEnds(minimumDistance: CGFloat, coordinateSpace: some CoordinateSpaceProtocol = .local,
                            changed: @escaping (DragGesture.Value) -> Void, ended: @escaping (DragGesture.Value?) -> Void) -> some View {
        modifier(DragThatAlwaysEnds(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace, changed: changed, ended: ended))
    }
}
