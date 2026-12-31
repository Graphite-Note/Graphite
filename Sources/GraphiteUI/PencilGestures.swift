/**
 * File: PencilGestures.swift
 * --------------------------
 * Layer: UI
 * Description: Apple Pencil's double tap and squeeze while the fixed tool bar is on screen: what each does, and the clear
 *              view behind the bar that receives them without ever taking a touch.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// What a double tap or a squeeze of Apple Pencil does while the fixed tool bar is on
/// screen. Apple's palette answers them itself; the fixed bar takes the palette's place,
/// so it answers them, as the person chose in Settings › Apple Pencil.
enum PencilGestureResponse: Equatable {
    case switchToEraser, switchToPreviousTool, showPalette, none

    init(preferredAction: UIPencilPreferredAction) {
        switch preferredAction {
        case .switchEraser: self = .switchToEraser
        case .switchPrevious: self = .switchToPreviousTool
        case .showColorPalette, .showInkAttributes, .showContextualPalette: self = .showPalette
        // Nothing, a shortcut the system runs itself, or an action of a later system.
        default: self = .none
        }
    }
}

/// Receives Apple Pencil's double tap and squeeze for the fixed bar it sits behind.
struct PencilGestureReceiver: UIViewRepresentable {
    let toolbox: PencilToolbox
    let undoAvailability: UndoAvailability?

    func makeUIView(context: Context) -> PencilGestureReceiverView { PencilGestureReceiverView() }

    func updateUIView(_ receiver: PencilGestureReceiverView, context: Context) {
        receiver.toolbox = toolbox
        receiver.undoAvailability = undoAvailability
    }
}

final class PencilGestureReceiverView: UIView, UIPencilInteractionDelegate {
    /// Every bar on screen hears a gesture; one of them answers it (`receiverOfSideInUse`).
    private static let receivers = NSHashTable<PencilGestureReceiverView>.weakObjects()

    var toolbox: PencilToolbox?
    var undoAvailability: UndoAvailability?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addInteraction(UIPencilInteraction(delegate: self))
        Self.receivers.add(self)
    }

    required init?(coder: NSCoder) { fatalError("PencilGestureReceiverView is created in code.") }

    /// Never the view a touch lands on: Apple Pencil's double tap and squeeze reach the interaction without a touch.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        respond(PencilGestureResponse(preferredAction: UIPencilInteraction.preferredTapAction), at: tap.timestamp, hoverLocation: tap.hoverPose?.location,
                barrelDirection: tap.hoverPose?.azimuthUnitVector)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        // Answered once the squeeze ends, as Apple's palette answers it.
        guard squeeze.phase == .ended else { return }
        respond(PencilGestureResponse(preferredAction: UIPencilInteraction.preferredSqueezeAction), at: squeeze.timestamp,
                hoverLocation: squeeze.hoverPose?.location, barrelDirection: squeeze.hoverPose?.azimuthUnitVector)
    }

    /// Answers a gesture made at `timestamp`; `hoverLocation` is where the Pencil's tip
    /// hovered, in this view's coordinates, when it hovered at all, and `barrelDirection`
    /// where its barrel pointed from the tip.
    ///
    /// With a bar on each side of a split, the gesture is the side's last written on, tapped or given a tool: the Pencil
    /// names no side, and the tool of the other side stays as it is.
    func respond(_ response: PencilGestureResponse, at timestamp: TimeInterval, hoverLocation: CGPoint?, barrelDirection: CGVector? = nil) {
        let answeringReceiver = receiverOfSideInUse
        answeringReceiver.answer(response, at: timestamp, hoverLocation: hoverLocation.map { location in answeringReceiver.convert(location, from: self) },
                                 barrelDirection: barrelDirection)
    }

    /// A bar under a presented screen leaves the gesture to the screen's own: a page beside the note, written on last, kept
    /// the gestures made in the drawing editor over it.
    private var receiverOfSideInUse: PencilGestureReceiverView {
        guard let window else { return self }
        func lastUse(_ receiver: PencilGestureReceiverView) -> Int { receiver.toolbox?.lastUse ?? -1 }
        let receiversInWindow = Self.receivers.allObjects.filter { receiver in receiver.window === window }
        let uncoveredReceivers = receiversInWindow.filter { receiver in !receiver.isCoveredByPresentedScreen }
        // Under a popover every bar is covered, and the side in use still answers.
        let answeringReceivers = uncoveredReceivers.isEmpty ? receiversInWindow : uncoveredReceivers
        guard let latestUse = answeringReceivers.max(by: { first, second in lastUse(first) < lastUse(second) }) else { return self }
        return answeringReceivers.contains(self) && lastUse(latestUse) == lastUse(self) ? self : latestUse
    }

    private func answer(_ response: PencilGestureResponse, at timestamp: TimeInterval, hoverLocation: CGPoint?, barrelDirection: CGVector?) {
        guard let toolbox, toolbox.acceptsPencilGesture(at: timestamp) else { return }
        switch response {
        case .switchToEraser: toolbox.switchToEraser()
        case .switchToPreviousTool: toolbox.switchToPreviousTool()
        case .showPalette: togglePalette(at: hoverLocation, barrelDirection: barrelDirection)
        case .none: break
        }
    }

    /// Shows the palette as arcs around the Pencil's tip (`PencilArcPalette`), opening away
    /// from the hand. A squeeze made with the Pencil out of hover range, as when it is held
    /// above the page, has no tip: the palette opens where a page last saw the Pencil, and
    /// below the bar only when no page has seen it in this window (HUNT-403). A second
    /// gesture closes it.
    private func togglePalette(at hoverLocation: CGPoint?, barrelDirection: CGVector?) {
        guard let toolbox, let window else { return }
        if let shownPalette = PencilArcPaletteOverlay.shown(in: window) {
            shownPalette.close()
            return
        }
        let seenLocation = hoverLocation ?? PencilActivity.lastSeenLocation(in: self)
        let tip = convert(seenLocation ?? CGPoint(x: bounds.midX, y: bounds.maxY), to: window)
        PencilArcPaletteOverlay.show(in: window, toolbox: toolbox, undoAvailability: undoAvailability, tip: tip,
                                     barrelDirection: seenLocation == nil ? nil : barrelDirection ?? PencilActivity.lastSeenBarrelDirection,
                                     // Below the bar, the arcs open downward, onto the page.
                                     preferredOpeningAngle: seenLocation == nil ? .pi / 2 : nil)
    }
}
#endif
