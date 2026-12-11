/**
 * File: NewNotebookDocument.swift
 * -------------------------------
 * Layer: Apple
 * Description: The PDF of a new notebook as the New Notebook sheet's options ask for it: pages of a paper or of a paper
 *              template, with a cover first when one is chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

/// The PDF of a new notebook, as the New Notebook sheet's options ask for it: pages of the
/// chosen paper or of a paper template of the Templates folder, with a cover first when one is asked for.
public enum NewNotebookDocument {
    /// - Parameters:
    ///   - title: The notebook's name, which a cover of a color shows.
    ///   - paperTemplatePageData: The chosen paper template's page (`TemplateLibraryPage.pageData`); needed only when
    ///     `options` choose one.
    ///   - coverTemplatePageData: The chosen cover template's page; needed only when `options` choose one.
    public static func data(for options: NewNotebookOptions, titled title: String, paperTemplatePageData: Data?,
                            coverTemplatePageData: Data? = nil) throws -> Data {
        var notebookData: Data
        if options.paperTemplatePath != nil {
            guard let paperTemplatePageData else { throw MyPaperTemplateError.unreadableTemplate }
            notebookData = try MyPaperTemplateNotebook.documentData(templatePageData: paperTemplatePageData, pageCount: options.pageCount)
        } else {
            notebookData = try PDFTemplateGenerator.documentData(paper: options.paper, pageCount: options.pageCount)
        }
        switch options.cover {
        case .color(let color)?:
            notebookData = try NotebookCoverPage.prepending(coverTitled: title, color: color, to: notebookData)
        case .template?:
            guard let coverTemplatePageData else { throw MyPaperTemplateError.unreadableTemplate }
            notebookData = try NotebookCoverPage.prepending(coverPageData: coverTemplatePageData, to: notebookData)
        case nil:
            break
        }
        return notebookData
    }
}
