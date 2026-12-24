/**
 * File: CanvasBoardMenu.swift
 * ---------------------------
 * Layer: UI
 * Description: The Mac's right-click menu of a canvas beside its cards: on a group, on a connection and on the empty board, with
 *              the commands the selection bar, the More menu and a double click have. A card has a menu of its own
 *              (`CanvasCardMenuItems`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

@MainActor
enum CanvasBoardMenu {
    /// The menu for a right click at `point` of the board's view; nil on a card. While arranging, a group or a connection
    /// clicked becomes the selection its commands act on, as in Obsidian, unless it is part of it.
    static func menu(at point: CGPoint, in session: CanvasSession) -> NSMenu? {
        let target = session.target(atViewPoint: point)
        var chosenGroup: CanvasNode?
        if case .node(let identifier)? = target {
            guard let node = session.file.node(withIdentifier: identifier), node.isGroup else { return nil }
            chosenGroup = node
        }
        var sections: [[CanvasBoardMenuItem]] = []
        if session.isWriting {
            if let target {
                if !session.isSelected(target) { session.tap(atViewPoint: point) }
                sections = selectionSections(for: target, in: session)
            } else {
                let boardPoint = session.viewport.boardPoint(forViewPoint: point)
                sections = [[CanvasBoardMenuItem("Add Text Card", "note.text.badge.plus") { session.addTextCard(centeredAt: boardPoint) }],
                            [CanvasBoardMenuItem("Select All", "checkmark.circle") { session.selectAll() }]]
            }
        } else if let chosenGroup {
            sections = [[CanvasBoardMenuItem("Zoom to Group", "arrow.up.left.and.arrow.down.right") { session.zoom(toNodeWithIdentifier: chosenGroup.id) }]]
        }
        if target == nil || sections.isEmpty {
            sections.append([CanvasBoardMenuItem("Zoom to Fit", "arrow.up.left.and.arrow.down.right") { session.zoomToFit() },
                             CanvasBoardMenuItem("Actual Size", "1.magnifyingglass") { session.resetZoom() }])
        }
        let menu = NSMenu()
        for section in sections {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            for item in section { menu.addItem(item) }
        }
        return menu
    }

    /// What the selection bar offers for the group or the connection clicked.
    private static func selectionSections(for target: CanvasHitTarget, in session: CanvasSession) -> [[CanvasBoardMenuItem]] {
        let zoom = CanvasBoardMenuItem("Zoom to Selection", "arrow.up.left.and.arrow.down.right") { session.zoomToSelection() }
        let delete = CanvasBoardMenuItem("Delete", "trash") { session.deleteSelection() }
        switch target {
        case .node(let identifier):
            return [[CanvasBoardMenuItem("Rename Group", "pencil") { session.nameRequest = .groupLabel(nodeIdentifier: identifier) }, zoom],
                    [CanvasBoardMenuItem("Duplicate", "plus.square.on.square") { session.duplicateSelection() },
                     CanvasBoardMenuItem("Bring to Front", "square.3.layers.3d.top.filled") { session.bringSelectionToFront() },
                     CanvasBoardMenuItem("Send to Back", "square.3.layers.3d.bottom.filled") { session.sendSelectionToBack() }], [delete]]
        case .edge(let identifier):
            let editLabel = CanvasBoardMenuItem("Edit Label", "character.cursor.ibeam") { session.nameRequest = .edgeLabel(edgeIdentifier: identifier) }
            return [[editLabel, zoom], [delete]]
        }
    }
}

private extension CanvasSession {
    func isSelected(_ target: CanvasHitTarget) -> Bool {
        switch target {
        case .node(let identifier): selectedNodeIdentifiers.contains(identifier)
        case .edge(let identifier): selectedEdgeIdentifiers.contains(identifier)
        }
    }
}

/// An item that runs its own action.
private final class CanvasBoardMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(_ title: String, _ symbolName: String, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(runAction), keyEquivalent: "")
        target = self
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Made in code only.") }

    @objc private func runAction() { perform() }
}
#endif
