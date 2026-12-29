/**
 * File: PastedContentClassifierTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What an item pasted or dropped into a note becomes: photos offered only by their file's address (as
 *              Messages offers them) are files, pictures win over any text form, web links and selections stay text;
 *              and the iPhone's Add menu and its Table entry.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */
import XCTest
import UniformTypeIdentifiers
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PastedContentClassifierTests: XCTestCase {
    private func provider(offering types: [UTType], named suggestedName: String? = nil) -> NSItemProvider {
        let provider = NSItemProvider()
        for type in types {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
                completion(Data("content".utf8), nil)
                return nil
            }
        }
        provider.suggestedName = suggestedName
        return provider
    }

    /// The drag from Messages that inserted `file:///private/var/mobile/…` into a note: the
    /// photo is offered by its file's address, with no image type, and is read as a file.
    func testAPhotoOfferedOnlyByItsFileAddressIsReadAsAFileNotText() {
        let location = URL(fileURLWithPath: "/private/var/mobile/Library/SMS/Attachments/IMG_0001.HEIC")
        let messagesPhoto = NSItemProvider()
        messagesPhoto.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { completion in
            completion(location.dataRepresentation, nil)
            return nil
        }
        XCTAssertEqual(PastedContentClassifier.kind(of: messagesPhoto), .fileAddress)
        XCTAssertTrue(PastedContentClassifier.kind(of: messagesPhoto).isAttachment)

        // Offered with the generic address type and its path as text, under a name: still the file.
        let named = provider(offering: [.fileURL, .url, .utf8PlainText], named: "IMG_0002.HEIC")
        XCTAssertEqual(PastedContentClassifier.kind(of: named), .fileAddress)
    }

    func testAPictureWinsOverAnyTextOrAddressOfferedWithIt() {
        // Photos offers HEIC and JPEG: the JPEG Obsidian shows is taken, whatever the order.
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.heic, .jpeg])), .picture(.jpeg, fileExtension: "jpg"))
        // Safari drags a picture with its address.
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.url, .png, .utf8PlainText])), .picture(.png, fileExtension: "png"))
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.fileURL, .gif])), .picture(.gif, fileExtension: "gif"))
        // A HEIC photo alone becomes a JPEG when it is read.
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.heic])), .convertedPicture(.heic))
    }

    /// Let go in a note, a property, a tab or a page of Graphite's own was saved there as an attachment.
    func testADragThatMeansSomethingOnlyInGraphiteIsNoFile() {
        for type in [UTType.graphitePropertyRow, .graphiteTab, .graphitePDFPage, .graphiteSectionLink] {
            XCTAssertEqual(PastedContentClassifier.kind(offering: [type], isNamed: false), .text, type.identifier)
            XCTAssertEqual(PastedContentClassifier.kind(offering: [type], isNamed: true), .text, type.identifier)
        }
    }

    func testWebLinksAndSelectionsOfTextStayText() {
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.url, .utf8PlainText], named: "Thermodynamics - Wikipedia")), .text)
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.webArchive, .html, .utf8PlainText])), .text)
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.utf8PlainText])), .text)
        XCTAssertFalse(PastedContentClassifier.kind(of: provider(offering: [.utf8PlainText])).isAttachment)
    }

    func testFilesAreFilesByTheirOwnType() throws {
        let folder = try TemporaryVault.make(prefix: "PastedContentClassifier", for: self).root
        let slides = folder.appendingPathComponent("Slides.pdf")
        try Data("%PDF-1.4".utf8).write(to: slides)
        let fromFiles = try XCTUnwrap(NSItemProvider(contentsOf: slides))
        XCTAssertEqual(PastedContentClassifier.kind(of: fromFiles), .file(.pdf), "A file offered by its type and its address is read by its type.")
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.commaSeparatedText])), .file(.commaSeparatedText))
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.utf8PlainText], named: "Notes.txt")), .file(.utf8PlainText))
        XCTAssertEqual(PastedContentClassifier.kind(of: provider(offering: [.graphiteVaultItem, .fileURL])), .vaultItem)
    }

    func testAPictureReadFromAnAddressKeepsAFormatObsidianShowsAndOtherwiseBecomesJPEG() {
        XCTAssertEqual(PastedContentClassifier.pictureExtension(forFileExtension: "png"), "png")
        XCTAssertEqual(PastedContentClassifier.pictureExtension(forFileExtension: "JPEG"), "jpg")
        XCTAssertEqual(PastedContentClassifier.pictureExtension(forFileExtension: "HEIC"), "jpg")
        XCTAssertNil(PastedContentClassifier.pictureExtension(forFileExtension: "pdf"))
        XCTAssertNil(PastedContentClassifier.pictureExtension(forFileExtension: ""))
    }

    // MARK: The Add menu

    func testTheAddMenuIsOneLevelInTheApprovedOrder() {
        var actions = EditorActions()
        actions.choosePhoto = {}
        actions.takePhoto = {}
        actions.scanDocument = {}
        actions.attach = {}
        actions.draw = {}
        XCTAssertEqual(NoteAddMenuEntry.sections(for: actions), [[.photos, .takePhoto, .scanDocument, .files], [.linkToNote, .table, .drawing]])
        // Base joins the written-in entries while the Bases core plugin is on.
        actions.offersBase = true
        XCTAssertEqual(NoteAddMenuEntry.sections(for: actions), [[.photos, .takePhoto, .scanDocument, .files], [.linkToNote, .table, .base, .drawing]])
        XCTAssertEqual(NoteAddMenuEntry.allCases.map(\.title),
                       ["Photos", "Take Photo", "Scan Document", "Files", "Link to Note", "Table", "Base", "Drawing"])
        XCTAssertEqual(NoteAddMenuEntry.allCases.map(\.systemImage),
                       ["photo.on.rectangle", "camera", "doc.viewfinder", "folder", "link", "tablecells", "tablecells.badge.ellipsis",
                        "pencil.tip.crop.circle.badge.plus"])
    }

    /// The simulator has no camera and cannot scan: those entries are not shown, nor Drawing
    /// while Drawings is off.
    func testEntriesWithoutTheirActionAreLeftOut() {
        var actions = EditorActions()
        actions.choosePhoto = {}
        actions.attach = {}
        XCTAssertEqual(NoteAddMenuEntry.sections(for: actions), [[.photos, .files], [.linkToNote, .table]])
        XCTAssertEqual(NoteAddMenuEntry.sections(for: EditorActions()), [[.linkToNote, .table]])
    }

    func testTableInsertsATableOnLinesOfItsOwnWithItsFirstCellSelected() throws {
        let text = "Intro" as NSString
        let edit = try XCTUnwrap(MarkdownEditing.edit(for: .insertTable, in: text, selection: NSRange(location: text.length, length: 0), indentUnit: "\t"))
        let result = text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        // As More › Insert › Table makes it (`MarkdownSession.menuBlockEdit`).
        XCTAssertEqual(edit, MarkdownSession.menuBlockEdit(EditorContextMenuContent.tableBlock, in: text, after: text.length))
        XCTAssertEqual((result as String).components(separatedBy: "\n").filter { line in !line.isEmpty },
                       ["Intro", "| Column | Column |", "| --- | --- |", "|  |  |"])
        XCTAssertEqual(result.substring(with: edit.selectionAfter), "Column")
    }
}
