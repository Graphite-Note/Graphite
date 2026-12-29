/**
 * File: MarkdownSessionPropertyFiles.swift
 * ----------------------------------------
 * Layer: UI
 * Description: A note's property as its text has it now, and links to files written into it as one edit that can be undone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownSession {
    /// The value of a property in the note's text as it stands; nil when the note does not have it.
    func propertyValue(of key: String) -> PropertyValue? {
        guard let yaml = BasePropertyEditing.frontmatterYAML(in: text),
              let properties = NoteProperties.parse(yaml, declaredTypes: declaredPropertyTypes) else { return nil }
        return (properties.first { property in property.key == key }
            ?? properties.first { property in property.key.caseInsensitiveCompare(key) == .orderedSame })?.value
    }

    /// Writes `links` into a property, whose value was read when it was chosen for: it is read again here, and a property
    /// removed since is written again. See `PropertyPictures.value` for the parameters.
    /// - Returns: Whether a value that was not a list is one now.
    @discardableResult
    func linkFiles(_ links: [String], inProperty key: String, addsToList: Bool, startsList: Bool = false) throws -> Bool {
        let presentValue = propertyValue(of: key) ?? .empty
        guard let newValue = PropertyPictures.value(presentValue, taking: links, addsToList: addsToList, startsList: startsList) else { return false }
        let editedText = try BasePropertyEditing.settingProperty(key, to: newValue, in: text, declaredTypes: declaredPropertyTypes)
        if !editedText.isExactly(text) { text = editedText }
        guard case .list = newValue else { return false }
        if case .list = presentValue { return false }
        return true
    }

    /// Takes away a property the panel just added, while it is still empty.
    func removePropertyIfJustAdded(_ key: String) {
        guard propertyEntry.takeNewlyAdded(key), propertyValue(of: key)?.displayText.isEmpty == true,
              let editedText = try? BasePropertyEditing.settingProperty(key, to: nil, in: text, declaredTypes: declaredPropertyTypes) // Kept, empty, if not.
        else { return }
        text = editedText
    }
}
