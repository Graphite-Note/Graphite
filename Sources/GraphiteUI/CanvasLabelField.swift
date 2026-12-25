/**
 * File: CanvasLabelField.swift
 * ----------------------------
 * Layer: UI
 * Description: A canvas group's name and a connection's label are edited on the board, where they are drawn, in place of
 *              an alert with a text field.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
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

extension CanvasNameRequest {
    /// The group or connection named on the board; nil for a web address, which an alert asks for.
    var target: CanvasHitTarget? {
        switch self {
        case .groupLabel(let nodeIdentifier): .node(nodeIdentifier)
        case .edgeLabel(let edgeIdentifier): .edge(edgeIdentifier)
        case .webAddress: nil
        }
    }

    /// The card or connection named on the board, as `CanvasFile` knows it.
    var namedIdentifier: String? {
        switch self {
        case .groupLabel(let identifier), .edgeLabel(let identifier): identifier
        case .webAddress: nil
        }
    }

    /// Whether what is named is still on the board.
    func isAnswerable(in file: CanvasFile) -> Bool {
        switch self {
        case .groupLabel(let nodeIdentifier): file.node(withIdentifier: nodeIdentifier) != nil
        case .edgeLabel(let edgeIdentifier): file.edge(withIdentifier: edgeIdentifier) != nil
        case .webAddress: true
        }
    }
}

extension CanvasSession {
    /// Ends the naming of a group or connection on the board, keeping the name typed so far.
    func endNaming() {
        guard let request = nameRequest, request.target != nil else { return }
        let typedName = self.typedName
        nameRequest = nil
        guard let typedName else { return }
        switch request {
        case .groupLabel(let nodeIdentifier): setGroupLabel(typedName, nodeIdentifier: nodeIdentifier)
        case .edgeLabel(let edgeIdentifier): setEdgeLabel(typedName, edgeIdentifier: edgeIdentifier)
        case .webAddress: break
        }
    }
}

/// The field over the board while a group's name or a connection's label is edited. Return or a click elsewhere keeps the
/// text typed, an empty one taking the label away; Escape keeps the label as it was. Turning Write off or going to
/// another tab keeps the text typed too, and so does closing its tab or window; a save by itself leaves the field alone.
struct CanvasLabelField: View {
    let session: CanvasSession

    var body: some View {
        if let request = session.nameRequest, let center = CanvasLabelFieldPlace.center(for: request, on: session) {
            let nameNow = currentText(for: request)
            InPlaceNameField(initialText: nameNow, prompt: prompt(for: request), rename: { text in
                guard session.nameRequest == request else { return }
                session.typedName = text
                session.endNaming()
            }, cancel: { if session.nameRequest == request { session.nameRequest = nil } }, textChanged: { text in
                if session.nameRequest == request { session.typedName = text == nameNow ? nil : text }
            })
            .onDisappear { if session.nameRequest == request { session.endNaming() } }
            .frame(width: CanvasLabelFieldPlace.width)
            .position(center)
            .id(request.id)
            // Goes at once, as a text card's editor does: faded out by a drag that ended the naming, it was still there for
            // the next one of the same group or connection, which it ended.
            .transition(.identity)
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
}
