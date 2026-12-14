/**
 * File: PropertyRowReordering.swift
 * ---------------------------------
 * Layer: UI
 * Description: A property of the Properties panel is moved by holding its name and dragging it onto
 *              another row, which takes it at its place: on the iPhone and the iPad a press and hold lifts it, on the Mac
 *              it is dragged at once. The drag carries only Graphite's own type, which text fields refuse, so a row
 *              dropped on a value's field inserts no text.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 14/12/2026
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

/// Makes a row a place to drop other rows on, while `isEnabled` (an editable panel), tinted while a property is held
/// over it. The row is dragged by its name only (`PropertyRowDragSource`): the value's field keeps its own long press.
struct PropertyRowReordering: ViewModifier {
    let key: String
    let isEnabled: Bool
    /// Called on the row dropped on, with the dragged property's name.
    let moveHere: (String) -> Void
    @State private var isTargeted = false

    /// `isEnabled` stays the same for a panel's whole life (editable or only shown), so the row is never rebuilt by
    /// switching between the two branches.
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(isTargeted ? 0.14 : 0))
                        .padding(.horizontal, -6)
                )
                .dropDestination(for: PropertyRowDragItem.self) { items, _ in
                    guard let dragged = items.first, dragged.key != key else { return false }
                    moveHere(dragged.key)
                    return true
                } isTargeted: { isOver in
                    withAnimation(GraphiteMotion.animation(for: .control)) { isTargeted = isOver }
                }
        } else {
            content
        }
    }
}

/// The name as the handle a property is moved by, while `isEnabled`. On the iPhone and the iPad a press and hold lifts
/// it; on the Mac a drag moves it.
struct PropertyRowDragSource: ViewModifier {
    let key: String
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.draggable(PropertyRowDragItem(key: key)) { dragPreview }
        } else {
            content
        }
    }

    /// The property's name, as the row lifts.
    private var dragPreview: some View {
        Text(key).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
    }
}
