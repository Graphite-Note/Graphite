/**
 * File: MapMarkerDragging.swift
 * -----------------------------
 * Layer: UI
 * Description: Dragging a note's marker to another place on the vault's map on iOS. A touch and hold on a marker shows
 *              its menu; moving the finger then lifts the marker instead, as a held row in Files turns into a drag, and
 *              letting go on the map puts the marker's tip there. The drag stays in Graphite and only the map it came
 *              from takes it. The Mac drags markers with MapKit's own dragging (NotesMapView.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 27/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The drag of a note's marker and its drop on the map. The map's MapKit code tells it the note of a marker view and the
/// point of a marker's tip, and is told where a marker's tip was let go.
@MainActor final class MapMarkerDragging: NSObject, UIDragInteractionDelegate, UIDropInteractionDelegate {
    /// The note a marker view stands for; nil for a view that is no note's marker.
    var noteOfMarker: (UIView) -> PlacedNote.Identifier? = { _ in nil }
    /// The point of a marker's tip, the note's place, in the map view.
    var tipOfMarker: (UIView) -> CGPoint? = { _ in nil }
    /// The marker of `note` was let go with its tip at the point, in the map view.
    var drop: (_ note: PlacedNote.Identifier, _ tip: CGPoint) -> Void = { _, _ in }
    private weak var mapView: UIView?
    /// The marker being dragged and how far its tip is from the finger, so the tip lands where it is seen, not the finger.
    private var dragged: (note: PlacedNote.Identifier, fingerToTip: CGVector, markerView: UIView)?

    /// Lets the map take a marker's drag.
    func acceptDrops(on mapView: UIView) {
        self.mapView = mapView
        mapView.addInteraction(UIDropInteraction(delegate: self))
    }

    /// Lets a marker view be dragged, once.
    func allowDragging(of markerView: UIView) {
        guard !markerView.interactions.contains(where: { interaction in interaction is UIDragInteraction }) else { return }
        let interaction = UIDragInteraction(delegate: self)
        // The iPhone turns a view's drag interaction off unless asked.
        interaction.isEnabled = true
        markerView.addInteraction(interaction)
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let markerView = interaction.view, let mapView, let note = noteOfMarker(markerView),
              let tip = tipOfMarker(markerView) else { return [] }
        let finger = session.location(in: mapView)
        dragged = (note, CGVector(dx: tip.x - finger.x, dy: tip.y - finger.y), markerView)
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = note
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: any UIDragSession) -> Bool {
        true
    }

    /// The marker leaves its old place while it is lifted, and comes back if the drag ends anywhere but the map.
    func dragInteraction(_ interaction: UIDragInteraction, willAnimateLiftWith animator: any UIDragAnimating, session: any UIDragSession) {
        animator.addCompletion { [weak self] position in
            if position == .end { self?.dragged?.markerView.alpha = 0 }
        }
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
        dragged?.markerView.alpha = 1
        dragged = nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        guard let dragged, let item = session.localDragSession?.items.first else { return false }
        return item.localObject as? PlacedNote.Identifier == dragged.note
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .move)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let dragged, let mapView else { return }
        let finger = session.location(in: mapView)
        drop(dragged.note, CGPoint(x: finger.x + dragged.fingerToTip.dx, y: finger.y + dragged.fingerToTip.dy))
    }

    /// The lifted marker settles on the marker, which the drop has already moved, instead of flying back.
    func dropInteraction(_ interaction: UIDropInteraction, previewForDropping item: UIDragItem,
                         withDefault defaultPreview: UITargetedDragPreview) -> UITargetedDragPreview? {
        guard let markerView = dragged?.markerView, let container = markerView.superview else { return nil }
        return defaultPreview.retargetedPreview(with: UIDragPreviewTarget(container: container, center: markerView.center))
    }
}
#endif
