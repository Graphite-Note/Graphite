/**
 * File: SidePencilToolboxes.swift
 * -------------------------------
 * Layer: UI
 * Description: The Pencil toolbox of each side of a window's split, so a tool chosen on one side is not taken up on the
 *              other.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI

/// The Pencil toolboxes of a window's sides, each known by its tab group.
///
/// Every toolbox is over the same presets and eraser (`PencilToolSet`). A side opened starts with the tool last taken
/// up, and keeps its own from then on, also while the other side closes or its tabs change.
@MainActor
final class SidePencilToolboxes {
    private var toolboxesBySide: [UUID: PencilToolbox] = [:]

    /// The toolbox of a side, made when it is first asked for. The first side of the first window has
    /// `PencilToolbox.shared`, the toolbox of whatever is not in a side, such as the drawing editor, and every other side
    /// one of its own. Those of sides no longer open are let go.
    func toolbox(ofSide side: UUID, amongOpenSides openSides: [UUID]) -> PencilToolbox {
        if let toolbox = toolboxesBySide[side] { return toolbox }
        toolboxesBySide = toolboxesBySide.filter { knownSide, _ in openSides.contains(knownSide) }
        let toolbox: PencilToolbox
        if PencilToolbox.shared.window == nil {
            toolbox = .shared
            toolbox.window = self
        } else {
            toolbox = PencilToolbox(toolSet: PencilToolbox.shared.toolSet)
        }
        toolboxesBySide[side] = toolbox
        return toolbox
    }
}

extension EnvironmentValues {
    /// The Pencil toolbox of the side a view is in; nil outside a window's sides, where `PencilToolbox.shared` is used.
    @Entry var sidePencilToolbox: PencilToolbox? = nil
}

#if os(iOS)
extension PDFAnnotationCoordinator {
    /// Hears each change of the tools on this view's side, to give the pages' canvases the tool in use.
    func followToolbox() {
        if let toolboxObserver { NotificationCenter.default.removeObserver(toolboxObserver) }
        toolboxObserver = NotificationCenter.default.addObserver(forName: PencilToolbox.selectionDidChange, object: toolbox, queue: nil) { [weak self] _ in
            // Posted by the toolbox, on the main actor, and heard in the same turn.
            MainActor.assumeIsolated { self?.takeFixedToolFromToolbox() }
        }
    }
}
#endif
