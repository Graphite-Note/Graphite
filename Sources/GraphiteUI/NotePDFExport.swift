/**
 * File: NotePDFExport.swift
 * -------------------------
 * Layer: UI
 * Description: One note's Export to PDF: the options chosen, a preview of the first pages, the export with its
 *              progress and cancellation, and the finished PDF handed to the file exporter.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore

/// A preview page of the PDF, drawn off the main thread.
struct NotePDFPreviewPage: Identifiable, Sendable {
    let pageIndex: Int
    let image: CGImage

    var id: Int { pageIndex }
}

/// What the Export to PDF sheet shows and does for one note. The note's file is only read;
/// the PDF exists in memory until the person saves it where they choose.
@MainActor @Observable
final class NotePDFExport {
    enum Phase {
        /// Choosing options, with a preview.
        case choosing
        case exporting(fractionDone: Double)
        /// The PDF is made and waits for the person to pick where it goes.
        case saving(PDFExportDocument)
        /// The PDF is made and waits for the print panel.
        case printing(NotePDF)
        case failed(message: String)
        /// The PDF is made, and the place chosen for it did not take it.
        case notSaved(message: String)
    }

    private(set) var phase = Phase.choosing
    private(set) var previewPages: [NotePDFPreviewPage] = []
    private(set) var isPreparingPreview = false
    /// Counts the previews drawn, so the pages of one cross-fade into those of the next.
    private(set) var previewDrawingCount = 0
    /// Whether the first pages could not be drawn with the options shown.
    private(set) var hasPreviewFailed = false
    /// The options shown; changing one makes a new preview.
    var options: NotePDFOptions {
        didSet { if options != oldValue { startPreview() } }
    }

    let purpose: NotePDFPurpose
    private let source: NotePDFSource
    private let defaults: NotePDFExportDefaults
    private var previewTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    /// A finished PDF whose saving was cancelled or failed, with the options it was made with: exporting again with the same
    /// options offers it to the saver again, where making it again would repeat the whole render.
    private var unsavedPDF: (document: PDFExportDocument, options: NotePDFOptions)?

    /// Pages the preview shows.
    nonisolated static let previewPageCount = 2
    /// The preview pages' height, in points, which they are drawn for.
    nonisolated static let previewPageHeight: CGFloat = 240

    init(source: NotePDFSource, defaults: NotePDFExportDefaults, purpose: NotePDFPurpose) {
        self.source = source
        self.defaults = defaults
        self.purpose = purpose
        options = defaults.options
    }

    var title: String { source.title }

    /// The name the PDF is saved under, with its extension: of "Lecture 1.2" alone, ".2" could be taken for one.
    var fileName: String { title + ".pdf" }

    var isExporting: Bool {
        if case .exporting = phase { return true }
        return false
    }

    /// Whether a PDF made to print is ready, or stopped: the progress sheet then closes.
    var isFinishedPrinting: Bool {
        switch phase {
        case .printing: true
        case .choosing: purpose == .print && exportTask != nil
        case .exporting, .saving, .failed, .notSaved: false
        }
    }

    /// Draws the first pages again with the current options, replacing a preview in progress.
    func startPreview() {
        previewTask?.cancel()
        let renderer = NotePDFRenderer(source: source, options: options)
        isPreparingPreview = true
        hasPreviewFailed = false
        previewTask = Task { [weak self] in
            do {
                let pdf = try await renderer.render(pageLimit: Self.previewPageCount) { _ in }
                let pages = await Self.previewPages(of: pdf.data)
                guard !Task.isCancelled else { return }
                self?.finishPreview(pages.isEmpty ? .failure(NotePDFExportError.drawnPDFUnreadable) : .success(pages))
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.finishPreview(.failure(error))
            }
        }
    }

    /// Shows the pages drawn, or says why there are none: the pages of the options before would pass for these.
    func finishPreview(_ result: Result<[NotePDFPreviewPage], any Error>) {
        isPreparingPreview = false
        switch result {
        case .success(let pages):
            previewPages = pages
            previewDrawingCount += 1
        case .failure(let error):
            previewPages = []
            hasPreviewFailed = true
            if case .choosing = phase { phase = .failed(message: Self.message(for: error)) }
        }
    }

    /// Makes the whole PDF: to save, remembering the options for the next export on this
    /// device; to print, with the options last remembered.
    func export() {
        guard !isExporting else { return }
        if purpose == .save { defaults.remember(options) }
        if let unsavedPDF, unsavedPDF.options == options {
            phase = .saving(unsavedPDF.document)
            return
        }
        unsavedPDF = nil
        previewTask?.cancel()
        let exportedOptions = options
        let renderer = NotePDFRenderer(source: source, options: exportedOptions)
        phase = .exporting(fractionDone: 0)
        exportTask = Task { [weak self] in
            do {
                let pdf = try await renderer.render { fraction in self?.phase = .exporting(fractionDone: fraction) }
                switch self?.purpose {
                case .save:
                    let document = PDFExportDocument(data: pdf.data)
                    self?.unsavedPDF = (document, exportedOptions)
                    self?.phase = .saving(document)
                case .print: self?.phase = .printing(pdf)
                case nil: break
                }
            } catch is CancellationError {
                self?.returnToChoosing()
            } catch {
                self?.phase = .failed(message: Self.message(for: error))
            }
        }
    }

    /// Shows the options again, with the preview made again if the export stopped it before its pages were drawn.
    private func returnToChoosing() {
        phase = .choosing
        if isPreparingPreview { startPreview() }
    }

    /// Stops the export; nothing was written, so nothing is left behind.
    func cancelExport() {
        exportTask?.cancel()
    }

    /// The file exporter closed: saved, cancelled or failed.
    func finishSaving(_ result: Result<URL, Error>?) {
        switch result {
        case .failure(let error):
            // Kept as well, for another place: a full disk, or a folder that takes no files.
            phase = .notSaved(message: error.messageForPerson)
        case .success:
            unsavedPDF = nil
            phase = .choosing
        case nil:
            // Cancelled: the finished PDF is kept for the next Export.
            returnToChoosing()
        }
    }

    func dismissFailure() {
        returnToChoosing()
    }

    /// Ends the preview and the export, as when the sheet closes.
    func stopAllWork() {
        isPreparingPreview = false
        previewTask?.cancel()
        exportTask?.cancel()
    }

    /// What the person is told when the PDF could not be made.
    static func message(for error: any Error) -> String {
        switch error as? NotePDFExportError {
        case .drawingUnavailable, .drawnPDFUnreadable, .finishedPDFUnwritable:
            "The PDF could not be made. Try again, or export with other options."
        case .noNoteInFront, .noteNotText:
            "The note could not be read, so no PDF was made."
        case nil:
            (error as? LocalizedError)?.errorDescription ?? "The PDF could not be made. Try again."
        }
    }

    /// Pictures of the PDF's first pages, drawn off the main thread.
    private nonisolated static func previewPages(of data: Data) async -> [NotePDFPreviewPage] {
        await Task.detached(priority: .userInitiated) {
            guard let document = PDFDocument(data: data) else { return [] }
            return (0..<min(document.pageCount, previewPageCount)).compactMap { pageIndex in
                guard let page = document.page(at: pageIndex) else { return nil }
                let pageSize = page.bounds(for: .cropBox).size
                guard pageSize.height > 0 else { return nil }
                let pictureSize = CGSize(width: pageSize.width / pageSize.height * previewPageHeight * 2, height: previewPageHeight * 2)
                return page.thumbnail(of: pictureSize, for: .cropBox).graphiteCGImage.map { image in NotePDFPreviewPage(pageIndex: pageIndex, image: image) }
            }
        }.value
    }
}

#if canImport(UIKit)
import UIKit

private extension UIImage {
    var graphiteCGImage: CGImage? { cgImage }
}
#else
import AppKit

private extension NSImage {
    var graphiteCGImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
#endif
