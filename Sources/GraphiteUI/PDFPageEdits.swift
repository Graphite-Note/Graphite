/**
 * File: PDFPageEdits.swift
 * ------------------------
 * Layer: UI
 * Description: The edits each page of an open PDF has had, for its thumbnail, its views and the list of its marks.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import Observation
import PDFKit

/// One page's appearance version. Each page has its own observable object, so a stroke
/// redraws only the thumbnail of the page it changed instead of every visible row.
@MainActor @Observable
private final class PDFPageAppearance {
    var version = 0
    @ObservationIgnored var editCount = 0
}

/// Which pages of an open PDF were edited, and how often.
@MainActor
final class PDFPageEdits {
    /// The changes to highlights, underlines and strikethroughs.
    let textMarks = PDFTextMarkChanges()
    private var appearances: [ObjectIdentifier: PDFPageAppearance] = [:]

    func record(_ edit: PDFEdit, on page: PDFPage) {
        let appearance = appearance(of: page)
        appearance.version += 1
        appearance.editCount += 1
        textMarks.record(edit, on: page)
    }

    private func appearance(of page: PDFPage) -> PDFPageAppearance {
        if let existingAppearance = appearances[ObjectIdentifier(page)] { return existingAppearance }
        let newAppearance = PDFPageAppearance()
        appearances[ObjectIdentifier(page)] = newAppearance
        return newAppearance
    }

    fileprivate func version(of page: PDFPage) -> Int { appearance(of: page).version }
    fileprivate func editCount(of page: PDFPage) -> Int { appearance(of: page).editCount }
}

extension PDFSession {
    /// Increases whenever the page's visible content changes; thumbnails redraw on it.
    func appearanceVersion(of page: PDFPage) -> Int { pageEdits.version(of: page) }

    /// How many edits the page has had, for what must notice one and is no view: reading it
    /// from a view's update does not tie that view to every stroke, as `appearanceVersion(of:)` does.
    func editCount(of page: PDFPage) -> Int { pageEdits.editCount(of: page) }
}
