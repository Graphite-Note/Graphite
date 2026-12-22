/**
 * File: DragThatAlwaysEnds.swift
 * ------------------------------
 * Layer: UI
 * Description: A drag that is told to be over, once, even when its end never reaches the view: a menu, a panel or another
 *              app takes the mouse in the middle of it, a second finger takes the touch, or the view goes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI

/// SwiftUI leaves out `onEnded` for a drag whose release was lost. The pointer moving with no button held, or a press
/// anywhere in the app, shows that it was, and ends the drag here. A press on the view itself also puts the gesture's own
/// state back, before the drag it may begin.
///
/// On the iPhone and the iPad a drag taken over by another touch or by the system has no `onEnded` either; there the
/// gesture's own state going back tells it at once.
private struct DragThatAlwaysEnds<Space: CoordinateSpaceProtocol>: ViewModifier {
    let minimumDistance: CGFloat
    let coordinateSpace: Space
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value?) -> Void
    @State private var isUnderWay = false
    @GestureState private var isHeld = false
    #if os(macOS)
    @State private var releaseWatch = LostReleaseWatch()
    #endif

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace)
                .updating($isHeld) { _, isHeldNow, _ in isHeldNow = true }
                .onChanged { drag in
                    if !isUnderWay {
                        isUnderWay = true
                        #if os(macOS)
                        releaseWatch.begin(whenLost: endLostDrag)
                        #endif
                    }
                    changed(drag)
                }
                .onEnded { drag in
                    guard isUnderWay else { return } // Told as lost already.
                    isUnderWay = false
                    #if os(macOS)
                    releaseWatch.end()
                    #endif
                    ended(drag)
                })
            .onChange(of: isHeld) { _, isHeldNow in
                guard !isHeldNow else { return }
                #if os(macOS)
                endLostDrag() // Comes after `onEnded` when there is one, as measured.
                #else
                Task { endLostDrag() } // After `onEnded`, whichever SwiftUI tells first.
                #endif
            }
            // The view gone in the middle of a drag, as with the block or the side of a split it is in.
            .onDisappear(perform: endLostDrag)
    }

    private func endLostDrag() {
        guard isUnderWay else { return }
        isUnderWay = false
        #if os(macOS)
        releaseWatch.end()
        #endif
        ended(nil)
    }
}

#if os(macOS)
/// Watches the app's events while a drag is under way, and only then, for one that comes only with the button up: the
/// pointer moving, which is a drag event while it is held, or a new press. A release that comes ends the watch, as SwiftUI
/// tells the end of that drag.
@MainActor
private final class LostReleaseWatch {
    private var monitor: Any?

    func begin(whenLost: @escaping () -> Void) {
        end()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseUp]) { [weak self] event in
            // AppKit may send a move of its own while the button is held, as when a window moves under the pointer.
            if event.type == .mouseMoved, NSEvent.pressedMouseButtons & 1 != 0 { return event }
            self?.end()
            if event.type != .leftMouseUp { whenLost() }
            return event
        }
    }

    func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif

extension View {
    /// A drag from `minimumDistance` on. `ended` is called once for every drag, with nil for one whose release was lost.
    func dragThatAlwaysEnds(minimumDistance: CGFloat, coordinateSpace: some CoordinateSpaceProtocol = .local,
                            changed: @escaping (DragGesture.Value) -> Void, ended: @escaping (DragGesture.Value?) -> Void) -> some View {
        modifier(DragThatAlwaysEnds(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace, changed: changed, ended: ended))
    }
}
