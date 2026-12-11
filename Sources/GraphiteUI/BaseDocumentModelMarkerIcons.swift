/**
 * File: BaseDocumentModelMarkerIcons.swift
 * ----------------------------------------
 * Layer: UI
 * Description: An icon chosen on a base's map written into the note: whether the selected map view lets a note take
 *              one, and the revision-checked write into the property its markers read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

extension BaseDocumentModel {
    /// Whether an icon chosen on the selected map view can be written into this note: the view takes icons from a note
    /// property (its `markerIcon`, or the note's own `icon`), and the note is one the base may edit.
    func canSetMarkerIcon(of path: VaultPath) -> Bool {
        guard case .noteProperty(let key) = BaseMarkerIconTarget(markerIconProperty: selectedView?.map.markerIconProperty) else { return false }
        return canEdit(.note(key), of: path)
    }

    /// Writes an icon chosen on the map into the note, as the text `BaseMarkerIconTarget` gives for the property, or
    /// removes the property for no icon; the same revision-checked edit as any value of the base.
    /// - Returns: Whether the note was saved (or already had this icon).
    @discardableResult
    func setMarkerIcon(_ icon: NoteIcon?, of path: VaultPath) async -> Bool {
        guard canSetMarkerIcon(of: path),
              case .noteProperty(let key) = BaseMarkerIconTarget(markerIconProperty: selectedView?.map.markerIconProperty) else { return false }
        let value = icon.map { chosenIcon in PropertyValue.text(BaseMarkerIconTarget.propertyText(for: chosenIcon, key: key)) }
        return await setProperty(.note(key), of: path, to: value)
    }
}

/// Changing a marker's icon from a base's map (Docs/Map-view-todo.md section 2): whether a note can take one from here,
/// and the write into the property `BaseMarkerIconTarget` names.
struct BaseMapMarkerIconChange {
    let canChange: (VaultPath) -> Bool
    let change: (VaultPath, NoteIcon?) -> Void

    init(canChange: @escaping (VaultPath) -> Bool, change: @escaping (VaultPath, NoteIcon?) -> Void) {
        self.canChange = canChange
        self.change = change
    }

    /// The change a base's map offers, written through the base's own model.
    @MainActor
    init(writingInto model: BaseDocumentModel) {
        self.init(canChange: { path in model.canSetMarkerIcon(of: path) },
                  change: { path, icon in Task { await model.setMarkerIcon(icon, of: path) } })
    }
}
