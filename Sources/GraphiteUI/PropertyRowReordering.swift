/**
 * File: PropertyRowReordering.swift
 * ---------------------------------
 * Layer: UI
 * Description: On the phone a property of the Properties panel is dragged by its reorder grip and dropped on another
 *              row to take its place. The drag carries only Graphite's own type, which text fields refuse, so a row dropped
 *              on a value's field inserts no text.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A property row of the Properties panel being dragged. It conforms to no text type, so no text field takes it.
    static let graphitePropertyRow = UTType(exportedAs: "com.graphite.study.property-row", conformingTo: .data)
}

/// What a dragged property row carries: the property's name.
struct PropertyRowDragItem: Codable, Transferable {
    let key: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .graphitePropertyRow)
    }
}

/// Makes a row a place to drop other rows on, while `isEnabled` (the phone's editable panel). The row is dragged by its
/// grip only (`PropertyRowReorderGrip`): the name keeps its menu and the value's field its own long press.
struct PropertyRowReordering: ViewModifier {
    let key: String
    let isEnabled: Bool
    /// Called on the row dropped on, with the dragged property's name.
    let moveHere: (String) -> Void

    /// `isEnabled` stays the same for a panel's whole life (the phone's editing views), so the row is never rebuilt by
    /// switching between the two branches.
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .dropDestination(for: PropertyRowDragItem.self) { items, _ in
                    guard let dragged = items.first, dragged.key != key else { return false }
                    moveHere(dragged.key)
                    return true
                }
        } else {
            content
        }
    }

}

/// The reorder grip at the end of a phone row, iOS's own sign for "drag to move": the only place a row is dragged from.
/// VoiceOver reads it as "Reorder name" and offers Move Up and Move Down as its actions.
struct PropertyRowReorderGrip: View {
    let key: String
    let controls: PropertyRowPhoneControls

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
            .draggable(PropertyRowDragItem(key: key)) { dragPreview }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reorder \(key)")
            .accessibilityAction(named: "Move Up") { controls.moveUp?() }
            .accessibilityAction(named: "Move Down") { controls.moveDown?() }
    }

    /// The property's name, as the row lifts.
    private var dragPreview: some View {
        Text(key).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
    }
}
