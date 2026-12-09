/**
 * File: CanvasLabelField.swift
 * ----------------------------
 * Layer: UI
 * Description: A canvas group's name and a connection's label are edited on the board, where they are drawn, in place of
 *              an alert with a text field.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore

/// Where a label's field goes on the board view. Pure values.
enum CanvasLabelFieldPlace {
    /// The field's width, in view points: a few words, whatever the board's zoom.
    static let width: CGFloat = 220
    /// The room between a group's top edge and the field's middle, where the group's name is drawn.
    static let heightAboveGroup: CGFloat = 20

    /// The middle of the field for a group shown at `groupViewFrame`: above its top-left corner, where its name is drawn.
    static func center(aboveGroupAt groupViewFrame: CGRect) -> CGPoint {
        CGPoint(x: groupViewFrame.minX + width / 2, y: groupViewFrame.minY - heightAboveGroup)
    }

    /// The middle of the field for `request` on `session`'s board, in view points; nil for a request that is not a label,
    /// or whose group or connection is gone.
    @MainActor static func center(for request: CanvasNameRequest, on session: CanvasSession) -> CGPoint? {
        switch request {
        case .groupLabel(let nodeIdentifier):
            guard let group = session.file.node(withIdentifier: nodeIdentifier) else { return nil }
            return center(aboveGroupAt: session.viewport.viewFrame(forBoardFrame: group.frame))
        case .edgeLabel(let edgeIdentifier):
            guard let edge = session.file.edge(withIdentifier: edgeIdentifier), let route = session.route(of: edge) else { return nil }
            return session.viewport.viewPoint(forBoardPoint: route.midpoint)
        case .webAddress:
            return nil
        }
    }
}

/// The field over the board while a group's name or a connection's label is edited. Return or a click elsewhere keeps the
/// text typed, an empty one taking the label away; Escape keeps the label as it was.
struct CanvasLabelField: View {
    let session: CanvasSession

    var body: some View {
        if let request = session.nameRequest, let center = CanvasLabelFieldPlace.center(for: request, on: session) {
            InPlaceNameField(initialText: currentText(for: request), prompt: prompt(for: request), rename: { text in
                session.nameRequest = nil
                apply(text, to: request)
            }, cancel: { session.nameRequest = nil })
            .frame(width: CanvasLabelFieldPlace.width)
            .position(center)
            .id(request.id)
        }
    }

    private func prompt(for request: CanvasNameRequest) -> String {
        if case .edgeLabel = request { return "Label" }
        return "Group Name"
    }

    private func currentText(for request: CanvasNameRequest) -> String {
        switch request {
        case .groupLabel(let nodeIdentifier):
            if case .group(let label, _, _)? = session.file.node(withIdentifier: nodeIdentifier)?.content { return label ?? "" }
            return ""
        case .edgeLabel(let edgeIdentifier): return session.file.edge(withIdentifier: edgeIdentifier)?.label ?? ""
        case .webAddress: return ""
        }
    }

    private func apply(_ text: String, to request: CanvasNameRequest) {
        switch request {
        case .groupLabel(let nodeIdentifier): session.setGroupLabel(text, nodeIdentifier: nodeIdentifier)
        case .edgeLabel(let edgeIdentifier): session.setEdgeLabel(text, edgeIdentifier: edgeIdentifier)
        case .webAddress: break
        }
    }
}
