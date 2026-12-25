/**
 * File: NotePDFExportTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: One note's export: made to print with the remembered options, which printing leaves unchanged,
 *              and the words a failure is reported with.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import XCTest
import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NotePDFExportTests: XCTestCase {
    private var vault: TemporaryVault!
    private var index: VaultIndex!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "NotePDFExportVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        defaults = try IsolatedDeviceState.make(prefix: "NotePDFExportTests", for: self).preferences
    }

    override func tearDown() async throws {
        index = nil
        defaults = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    private func makeExport(purpose: NotePDFPurpose, title: String = "Lecture") throws -> NotePDFExport {
        let source = NotePDFSource(text: "# Lecture\n\nThe body of the note.", path: try VaultPath("Lecture.md"),
                                   vault: try XCTUnwrap(ReadingVault(vault.root, index)), readingConfiguration: ReadingConfiguration(), title: title,
                                   appearance: NotePDFAppearance(typography: .standard, codeColorTheme: .obsidian, accent: .blue))
        return NotePDFExport(source: source, defaults: NotePDFExportDefaults(defaults: defaults), purpose: purpose)
    }

    /// A preview that could not be drawn left its spinner turning for good once its message was closed.
    func testAPreviewThatCannotBeDrawnSaysSoUntilItIsTriedAgain() async throws {
        let export = try makeExport(purpose: .save)
        export.startPreview()
        try await waitUntil { !export.previewPages.isEmpty }

        export.finishPreview(.failure(NotePDFExportError.drawnPDFUnreadable))

        XCTAssertTrue(export.hasPreviewFailed)
        XCTAssertFalse(export.isPreparingPreview)
        XCTAssertTrue(export.previewPages.isEmpty, "The pages of the options before would pass for these.")
        guard case .failed = export.phase else { return XCTFail("The reason is said.") }
        export.dismissFailure()
        XCTAssertTrue(export.hasPreviewFailed, "The place of the preview goes on saying it.")

        export.startPreview()
        XCTAssertFalse(export.hasPreviewFailed)
        try await waitUntil { !export.previewPages.isEmpty }
        XCTAssertFalse(export.hasPreviewFailed)
    }

    func testThePDFIsSavedUnderANameWithItsExtension() throws {
        XCTAssertEqual(try makeExport(purpose: .save, title: "Lecture 1.2").fileName, "Lecture 1.2.pdf")
        XCTAssertEqual(try makeExport(purpose: .save).fileName, "Lecture.pdf")
    }

    func testAPDFMadeToPrintUsesTheRememberedOptionsAndLeavesThemAsTheyWere() async throws {
        var remembered = NotePDFOptions()
        remembered.orientation = .landscape
        NotePDFExportDefaults(defaults: defaults).remember(remembered)
        let export = try makeExport(purpose: .print)
        XCTAssertEqual(export.options.orientation, .landscape)
        export.options.pageSize = .a5
        export.export()
        try await waitUntil { if case .printing = export.phase { true } else { false } }
        guard case .printing(let pdf) = export.phase else { return XCTFail("The PDF waits for the print panel.") }
        let page = try XCTUnwrap(PDFDocument(data: pdf.data)?.page(at: 0))
        XCTAssertTrue(page.string?.contains("The body of the note.") ?? false)
        XCTAssertGreaterThan(page.bounds(for: .cropBox).width, page.bounds(for: .cropBox).height, "Printed in the orientation remembered.")
        XCTAssertTrue(export.isFinishedPrinting)
        XCTAssertEqual(NotePDFExportDefaults(defaults: defaults).options, remembered, "Printing does not change the options remembered for exports.")
    }

    func testStoppingAPrintEndsItsProgress() async throws {
        let export = try makeExport(purpose: .print)
        XCTAssertFalse(export.isFinishedPrinting, "Nothing started yet.")
        export.export()
        export.cancelExport()
        try await waitUntil { export.isFinishedPrinting }
        if case .printing = export.phase { XCTFail("A stopped print hands nothing to the print panel.") }
    }

    func testFailuresAreWordedForThePerson() {
        XCTAssertEqual(NotePDFExport.message(for: NotePDFExportError.noteNotText), "The note could not be read, so no PDF was made.")
        XCTAssertEqual(NotePDFExport.message(for: NotePDFExportError.drawingUnavailable), "The PDF could not be made. Try again, or export with other options.")
    }

    /// HUNT-206: a note exported from the file list was printed without the vault's property types.
    func testANoteReadFromItsFileIsPrintedWithTheVaultsPropertyTypes() async throws {
        try vault.writeFile(".obsidian/types.json", text: #"{"types": {"due": "date", "topics": "tags"}}"#)
        try vault.writeFile("Course/Plan.md", text: "---\ndue: 2026-11-01\n---\nText")
        let readingVault = try XCTUnwrap(ReadingVault(vault.root, index, store: VaultStore(root: vault.root)))

        let note = try await NotePDFExportPresentation.printedNote(at: try VaultPath("Course/Plan.md"), in: readingVault, focusedNote: nil)

        XCTAssertEqual(note.declaredPropertyTypes, ["due": .date, "topics": .tags])
        XCTAssertTrue(note.text.contains("Text"))
    }

    /// Export to PDF in the file list, for a note open on the other side of the split: what is typed and not saved yet prints.
    func testANoteOpenInAnotherTabIsPrintedAsItIsNow() async throws {
        try vault.writeFile("Course/Plan.md", text: "Saved")
        let store = VaultStore(root: vault.root), path = try VaultPath("Course/Plan.md")
        let openNote = try MarkdownSession(path: path, snapshot: try await store.read(path, maximumBytes: 1_024), store: store) { _ in }
        openNote.text = "Typed just now"
        let readingVault = try XCTUnwrap(ReadingVault(vault.root, index, store: store))

        let note = try await NotePDFExportPresentation.printedNote(at: path, in: readingVault, focusedNote: nil, openNote: { _ in openNote })

        XCTAssertEqual(note.text, "Typed just now")
    }

    /// A property's field wrote its text into the note only once it was left, and choosing Export or Print leaves no field.
    func testAPropertyBeingTypedIsPrinted() async throws {
        try vault.writeFile("Course/Plan.md", text: "---\nroom: \n---\n")
        let store = VaultStore(root: vault.root), path = try VaultPath("Course/Plan.md")
        let openNote = try MarkdownSession(path: path, snapshot: try await store.read(path, maximumBytes: 1_024), store: store) { _ in }
        let readingVault = try XCTUnwrap(ReadingVault(vault.root, index, store: store))
        openNote.blockViews.setOpenFieldCommit({ openNote.text = "---\nroom: ELA 1\n---\n" }, ofProperty: "room")

        let focusedNote = try await NotePDFExportPresentation.printedNote(at: nil, in: readingVault, focusedNote: openNote)
        XCTAssertEqual(focusedNote.text, "---\nroom: ELA 1\n---\n")

        openNote.blockViews.setOpenFieldCommit({ openNote.text = "---\nroom: ELA 2\n---\n" }, ofProperty: "room")
        let listedNote = try await NotePDFExportPresentation.printedNote(at: path, in: readingVault, focusedNote: nil, openNote: { _ in openNote })
        XCTAssertEqual(listedNote.text, "---\nroom: ELA 2\n---\n")
        openNote.blockViews.setOpenFieldCommit(nil, ofProperty: "room")
    }

    /// HUNT-218: cancelling the Save dialog threw the finished PDF away, and Export made it again from the start.
    func testACancelledSaveKeepsTheFinishedPDFForTheNextExportWithTheSameOptions() async throws {
        let export = try makeExport(purpose: .save)
        export.export()
        try await waitUntil { if case .saving = export.phase { true } else { false } }
        guard case .saving(let firstDocument) = export.phase else { return XCTFail("The finished PDF waits for the saver.") }

        export.finishSaving(nil)
        export.export()

        guard case .saving(let secondDocument) = export.phase else { return XCTFail("The saver is offered again at once, not after another render.") }
        XCTAssertEqual(secondDocument.data, firstDocument.data)
    }

    /// “The PDF could not be made or saved. Try again” gave no reason, and trying again made the whole PDF anew.
    func testAPlaceThatTakesNoFileIsSaidWithItsReasonAndKeepsTheFinishedPDF() async throws {
        let export = try makeExport(purpose: .save)
        export.export()
        try await waitUntil { if case .saving = export.phase { true } else { false } }
        let refusal = CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: "You have no permission to save in “Handouts”."])

        export.finishSaving(.failure(refusal))

        guard case .notSaved("You have no permission to save in “Handouts”.") = export.phase else { return XCTFail("\(export.phase)") }
        export.dismissFailure()
        export.export()
        guard case .saving = export.phase else { return XCTFail("The saver is offered again at once, not after another render.") }
    }

    /// Export pressed before the preview's pages were drawn stopped them, and the sheet it came back to after a cancelled
    /// Save dialog went on showing only a spinner (HUNT-543).
    func testThePreviewIsMadeAgainWhenAnExportThatStoppedItIsNotSaved() async throws {
        let export = try makeExport(purpose: .save)
        export.startPreview()
        export.export()
        try await waitUntil { if case .saving = export.phase { true } else { false } }
        XCTAssertTrue(export.previewPages.isEmpty, "The export stopped the preview.")

        export.finishSaving(nil)

        try await waitUntil("the preview shows its pages") { !export.previewPages.isEmpty && !export.isPreparingPreview }
    }

    func testChangedOptionsOrASavedPDFMakeTheNextExportRenderAgain() async throws {
        let export = try makeExport(purpose: .save)
        export.export()
        try await waitUntil { if case .saving = export.phase { true } else { false } }
        export.finishSaving(nil)
        export.options.pageSize = .a5
        export.export()
        XCTAssertTrue(export.isExporting, "Other options make another PDF.")
        try await waitUntil { if case .saving = export.phase { true } else { false } }
        export.finishSaving(.success(vault.root.appendingPathComponent("Lecture.pdf")))
        export.export()
        XCTAssertTrue(export.isExporting, "A saved PDF is not offered again.")
        export.cancelExport()
    }
}
