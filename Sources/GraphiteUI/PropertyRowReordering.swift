/**
 * File: PropertyRowReordering.swift
 * ---------------------------------
 * Layer: UI
 * Description: A property of the Properties panel is moved by holding its name and dragging it onto
 *              another row, which takes it at its place: on the iPhone and the iPad a press and hold lifts it, on the Mac
 *              it is dragged at once. The drag carries only Graphite's own type, which text fields refuse, so a row
 *              dropped on a value's field inserts no text. A row also takes pictures and files (`PropertyRowDropDelegate`).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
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

    /// On the main actor, as the drop's other readers: item providers are not `Sendable`.
    @MainActor
    static func load(from provider: NSItemProvider) async -> PropertyRowDragItem? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.graphitePropertyRow.identifier) { encoded, _ in
                let item = encoded.flatMap { encoded in try? JSONDecoder().decode(PropertyRowDragItem.self, from: encoded) } // Unreadable: no move.
                continuation.resume(returning: item)
            }
        }
    }
}

/// Makes a row a place to drop other rows on, while `isEnabled` (an editable panel), and pictures and files where its value
/// can link to them (`PropertyRowDropDelegate`), tinted while one is held over it. The row is dragged by its name only
/// (`PropertyRowDragSource`): the value's field keeps its own long press.
struct PropertyRowReordering: ViewModifier {
    let key: String
    let isEnabled: Bool
    /// Where pictures and files dropped on the row go; nil for a value that takes none, which refuses them.
    let files: PropertyRowFileDrop?
    /// Called on the row dropped on, with the dragged property's name.
    let moveHere: (String) -> Void
    @State private var isTargeted = false
    #if os(macOS)
    @Environment(\.dragPasteboard) private var dragPasteboard
    #else
    /// How often the drag moved over the row, counted on iOS 26 only (`untintedOnceTheDragEnds`).
    @State private var dropUpdateCount = 0
    #endif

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
                .onDrop(of: PropertyRowDropDelegate.acceptedTypes(takesFiles: files != nil), delegate: delegate)
                #if canImport(UIKit)
                // Out at the panel's side the drag goes to the note's text, and SwiftUI leaves out `dropExited`: the row stayed tinted.
                .untintedOnceTheDragEnds(isTargeted: $isTargeted, updateCount: dropUpdateCount)
                #endif
        } else {
            content
        }
    }

    private var delegate: PropertyRowDropDelegate {
        #if os(macOS)
        PropertyRowDropDelegate(key: key, files: files, isTargeted: $isTargeted, moveHere: moveHere, dragPasteboard: dragPasteboard)
        #else
        PropertyRowDropDelegate(key: key, files: files, isTargeted: $isTargeted, moveHere: moveHere, updateCount: $dropUpdateCount)
        #endif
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
