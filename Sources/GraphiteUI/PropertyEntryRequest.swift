/**
 * File: PropertyEntryRequest.swift
 * --------------------------------
 * Layer: UI
 * Description: What the Properties panel of a note is asked to do from outside it or across its own rebuilds: open a
 *              new property's name field (Add Details), then put the keyboard on the value of the property just named.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Observation

/// Kept by the note's session, so a request survives the panel being drawn again after the note's text changed.
@MainActor @Observable
final class PropertyEntryRequest {
    /// What Add Details asked the panel for.
    struct NameRequest: Equatable {
        /// Add Details made the frontmatter for this property; it goes again if the name is left unwritten.
        let madeFrontmatter: Bool
    }

    /// Set by Add Details; the panel takes it, opens and shows the name field with the keyboard on it.
    private(set) var nameRequest: NameRequest?
    /// The property whose value takes the keyboard next; the row of that name takes it.
    private(set) var valueKey: String?

    func requestName(madeFrontmatter: Bool) { nameRequest = NameRequest(madeFrontmatter: madeFrontmatter) }

    /// A request no panel will take, as when the property is typed as YAML instead.
    func cancelNameRequest() { nameRequest = nil }

    /// The request, once.
    func takeNameRequest() -> NameRequest? {
        defer { nameRequest = nil }
        return nameRequest
    }

    func requestValue(of key: String) { valueKey = key }

    /// True once, for the row of the property asked for.
    func takeValueRequest(for key: String) -> Bool {
        guard valueKey == key else { return false }
        valueKey = nil
        return true
    }
}
