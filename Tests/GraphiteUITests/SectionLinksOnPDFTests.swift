/**
 * File: SectionLinksOnPDFTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Sections of notes placed on PDF pages through the workspace: the picture drawn from the note, a section
 *              dropped where it landed with the link the file keeps, the picture drawn again when the note changes,
 *              the block a drag names given its identifier, a reading view's heading handed over while the main thread
 *              waits, the link opening the section beside the PDF, and a long section placed whole, smaller, on the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */

#if os(macOS)
import XCTest
import PDFKit
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class SectionLinksOnPDFTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private static let note = "# Lecture 1\n\n## Entropy\n\nEntropy counts the microstates of a system.\n\n## Second law\n\n- It never decreases.\n"

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// A vault with the lecture note and a blank one-page PDF beside it.
    private func workspaceWithNoteAndPDF() async throws -> (workspace: WorkspaceModel, vault: URL, session: PDFSession) {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture 1.md": Self.note, "Archive/Contents.md": "# Archive\n"])
        let pageData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        try (pageData as Data).write(to: vault.appendingPathComponent("Slides.pdf"))
        let tabID = try await testBed.open("Slides.pdf", in: workspace)
        // A move before that is refused: Graphite does not know yet which files link to the note.
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        return (workspace, vault, try XCTUnwrap(workspace.document(for: tabID).pdfSession))
    }

    private func actions(of workspace: WorkspaceModel, opened: @escaping @MainActor (SectionLink) -> Void = { _ in }) -> PDFSectionLinkActions {
        PDFSectionLinkActions(vaultRoot: workspace.folderAccess?.root,
                              prepare: { link in try await workspace.preparedSectionPicture(for: link) },
                              currentDigest: { link in await workspace.currentSectionTextDigest(for: link) },
                              open: opened, openAddress: { url in SectionLink(openingURL: url).map(opened) })
    }

    private func dropLocation(in session: PDFSession) throws -> PDFDropLocation {
        let page = try XCTUnwrap(session.document.page(at: 0))
        let cropBox = page.bounds(for: .cropBox)
        let shownPage = PDFShownPage(cropBox: cropBox, rotationDegrees: 0, frameInView: cropBox, viewIsFlipped: false)
        return PDFDropLocation(pageIndex: 0, shownPage: shownPage, pagePoint: CGPoint(x: cropBox.midX, y: cropBox.midY))
    }

    func testASectionIsDrawnAsThePageShowsItAndItsDigestFollowsTheNote() async throws {
        let (workspace, _, _) = try await workspaceWithNoteAndPDF()
        let link = SectionLink(note: "Lecture 1", subpath: "Entropy")
        let prepared = try await workspace.preparedSectionPicture(for: link)
        let size = try XCTUnwrap(PictureNaturalSize.measure(ofImageData: prepared.imageData)?.shownPixelSize)
        XCTAssertEqual(prepared.widthInPoints, 420, accuracy: 1, "An A5 page's width: \(size)")
        XCTAssertLessThan(size.height, size.width, "Cut below the section's last line, not a whole page: \(size)")
        XCTAssertTrue(prepared.address.hasPrefix("obsidian://open?vault="))
        XCTAssertTrue(prepared.address.hasSuffix("&file=Lecture%201%23Entropy"), prepared.address)
        XCTAssertEqual(prepared.textDigest, SectionLink.textDigest(of: "## Entropy\n\nEntropy counts the microstates of a system.\n"))

        // A picture for a person to look at, when `GRAPHITE_SNAPSHOT_DIRECTORY` names a folder.
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SNAPSHOT_DIRECTORY"] {
            try prepared.imageData.write(to: URL(fileURLWithPath: directory).appendingPathComponent("section-link-entropy.png"))
        }
        let missing = try await workspace.preparedSectionPicture(for: SectionLink(note: "Lecture 1", subpath: "Third law"))
        XCTAssertEqual(missing.textDigest, "missing", "A section the note lacks is drawn as Obsidian's message for it.")
        let missingSize = try XCTUnwrap(PictureNaturalSize.measure(ofImageData: missing.imageData)?.shownPixelSize)
        XCTAssertGreaterThan(missingSize.height, 0)
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SNAPSHOT_DIRECTORY"] {
            try missing.imageData.write(to: URL(fileURLWithPath: directory).appendingPathComponent("section-link-missing.png"))
        }
    }

    func testADroppedSectionIsPlacedWhereItLandedAndTheFileLinksToIt() async throws {
        let (workspace, vault, session) = try await workspaceWithNoteAndPDF()
        let placed = await session.placeDroppedSectionLink(SectionLink(note: "Lecture 1", subpath: "Entropy"), actions: actions(of: workspace),
                                                           at: try dropLocation(in: session))
        XCTAssertTrue(placed)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let picture = try XCTUnwrap(session.pictures(on: page).first)
        XCTAssertNotNil(picture.sectionLinkAddress)
        XCTAssertEqual(picture.bounds.midX, 297.5, accuracy: 1, "Its middle where it was dropped.")
        XCTAssertEqual(session.undoManager.undoActionName, "Add Section Link")
        try await session.save()
        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent("Slides.pdf"))?.page(at: 0))
        XCTAssertEqual(saved.annotations.filter { annotation in annotation.type == "Link" }.compactMap(\.url).map(\.absoluteString),
                       [try XCTUnwrap(picture.sectionLinkAddress)], "The saved file has a link over the picture.")
    }

    func testTheSectionIsDrawnAgainWhenTheNoteChangesAndNotOtherwise() async throws {
        let (workspace, vault, session) = try await workspaceWithNoteAndPDF()
        let sectionActions = actions(of: workspace)
        _ = await session.placeDroppedSectionLink(SectionLink(note: "Lecture 1", subpath: "Entropy"), actions: sectionActions, at: try dropLocation(in: session))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let before = try XCTUnwrap(session.pictures(on: page).first)
        let unchanged = await session.refreshSectionPictures(onPages: [0], actions: sectionActions)
        XCTAssertEqual(unchanged, 0, "An unchanged section is not drawn again.")

        try (Self.note.replacingOccurrences(of: "of a system.", with: "of a system, and much more: a second sentence that makes the section taller.\n\nAnd a second paragraph."))
            .write(to: vault.appendingPathComponent("Lecture 1.md"), atomically: true, encoding: .utf8)
        let refreshed = await session.refreshSectionPictures(onPages: [0], actions: sectionActions)
        XCTAssertEqual(refreshed, 1)
        let after = try XCTUnwrap(session.pictures(on: page).first)
        XCTAssertEqual(after.name, before.name)
        XCTAssertNotEqual(after.sectionTextDigest, before.sectionTextDigest)
        XCTAssertEqual(after.bounds.width, before.bounds.width, accuracy: 0.01, "The width is kept.")
        XCTAssertEqual(after.bounds.maxY, before.bounds.maxY, accuracy: 0.01, "The top edge is kept.")
        XCTAssertGreaterThan(after.bounds.height, before.bounds.height, "The taller section's picture is taller.")
        XCTAssertEqual(page.annotations.filter { annotation in annotation.type == "Link" }.map(\.bounds), [after.annotationBounds],
                       "The link follows the picture.")
    }

    /// A picture placed before HUNT-904 links to `C#/Pointers#Arrays` without saying where the note's name ends, which was
    /// read as a section of a note `C`: a tap opened that note, and the picture was drawn again from it.
    func testAPicturePlacedByAnEarlierVersionFromAFolderWithANumberSignLeadsToItsNote() async throws {
        let (workspace, vault, session) = try await workspaceWithNoteAndPDF()
        let notePath = try VaultPath("C#/Pointers.md")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("C#"), withIntermediateDirectories: true)
        try Data("# Pointers\n\n## Arrays\n\nAn array is a pointer.\n".utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
        try Data("# The letter\n\nNo section of that name.\n".utf8).write(to: vault.appendingPathComponent("C.md"))
        await workspace.refreshIndexAndRecordChange(for: [notePath, try VaultPath("C.md")])
        let section = SectionLink(notePath: notePath, subpath: "Arrays")
        let addressWrittenBefore = "obsidian://open?vault=Study&file=C%23%2FPointers%23Arrays"
        let linkReadBefore = try XCTUnwrap(URL(string: addressWrittenBefore).flatMap(SectionLink.init(openingURL:)))
        XCTAssertEqual(linkReadBefore.note, "C")

        let sectionActions = actions(of: workspace)
        let earlierActions = PDFSectionLinkActions(vaultRoot: sectionActions.vaultRoot, prepare: { link in
            let prepared = try await workspace.preparedSectionPicture(for: link)
            return PreparedSectionPicture(imageData: prepared.imageData, widthInPoints: prepared.widthInPoints, address: addressWrittenBefore,
                                          textDigest: prepared.textDigest)
        }, currentDigest: sectionActions.currentDigest, open: { _ in }, openAddress: { _ in })
        let placed = await session.placeDroppedSectionLink(section, actions: earlierActions, at: try dropLocation(in: session))
        XCTAssertTrue(placed)
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(session.pictures(on: page).first?.sectionLinkAddress, addressWrittenBefore)
        let unchanged = await session.refreshSectionPictures(onPages: [0], actions: sectionActions)
        XCTAssertEqual(unchanged, 0, "Its note did not change; the note C is not drawn in its place.")

        let changedText = "# Pointers\n\n## Arrays\n\nAn array is no pointer.\n"
        try Data(changedText.utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
        let refreshed = await session.refreshSectionPictures(onPages: [0], actions: sectionActions)
        XCTAssertEqual(refreshed, 1)
        let picture = try XCTUnwrap(session.pictures(on: page).first)
        XCTAssertEqual(picture.sectionTextDigest, SectionLink.textDigest(of: section.sectionText(inNoteText: changedText)))
        XCTAssertEqual(picture.sectionLinkAddress.flatMap(URL.init(string:)).flatMap(SectionLink.init(openingURL:)), section,
                       "Drawn again, it names its note for certain.")

        await workspace.openSection(linkReadBefore)
        XCTAssertEqual(workspace.selection, notePath)
        XCTAssertNil(workspace.errorMessage)
    }

    /// A link that leads to its section is never read another way, whatever other notes are named.
    func testALinkThatLeadsToItsSectionStaysWhereANoteHasTheWholeLinkAsItsName() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture 1.md": Self.note, "Lecture 1#Entropy.md": "Another note.\n",
                                                                       "Lecture 1#Third law.md": "The third law.\n"])
        let link = SectionLink(note: "Lecture 1", subpath: "Entropy")
        let linkAsPlaced = await workspace.sectionLinkAsPlaced(link)
        XCTAssertEqual(linkAsPlaced, link)
        let digest = await workspace.currentSectionTextDigest(for: link)
        XCTAssertEqual(digest, SectionLink.textDigest(of: link.sectionText(inNoteText: Self.note)))
        let linkToNoSection = await workspace.sectionLinkAsPlaced(SectionLink(note: "Lecture 1", subpath: "Third law"))
        XCTAssertEqual(linkToNoSection, SectionLink(note: "Lecture 1#Third law", subpath: nil))
        let linkToNothing = await workspace.sectionLinkAsPlaced(SectionLink(note: "Lecture 1", subpath: "Fourth law"))
        XCTAssertEqual(linkToNothing, SectionLink(note: "Lecture 1", subpath: "Fourth law"), "No other note: it stays as it was.")
    }

    /// A section longer than a page is drawn whole and placed smaller, wholly on the page, where it showed only
    /// its first A5 page; grown longer, it is drawn again narrower rather than running past the page's foot (HUNT-409).
    func testALongSectionIsPlacedWholeAndSmallerToFitThePage() async throws {
        let (workspace, vault, session) = try await workspaceWithNoteAndPDF()
        let paragraphs = (1...60).map { number in "Paragraph \(number) of the long section, with enough words to fill a line or two." }
        let longNote = "# Lecture 1\n\n## Entropy\n\n" + paragraphs.joined(separator: "\n\n") + "\n\n## Second law\n\nShort.\n"
        try longNote.write(to: vault.appendingPathComponent("Lecture 1.md"), atomically: true, encoding: .utf8)
        let sectionActions = actions(of: workspace)
        let link = SectionLink(note: "Lecture 1", subpath: "Entropy")
        let prepared = try await workspace.preparedSectionPicture(for: link)
        let size = try XCTUnwrap(PictureNaturalSize.measure(ofImageData: prepared.imageData)?.shownPixelSize)
        XCTAssertEqual(prepared.widthInPoints, 420, accuracy: 1, "An A5 page's width, whatever its pixels per point")
        XCTAssertGreaterThan(size.height / size.width * 420, 595 * 2, "Drawn whole: taller than two A5 pages, not cut at the first")

        // Dropped near the page's foot.
        let page = try XCTUnwrap(session.document.page(at: 0))
        let cropBox = page.bounds(for: .cropBox)
        var location = try dropLocation(in: session)
        location = PDFDropLocation(pageIndex: 0, shownPage: location.shownPage, pagePoint: CGPoint(x: cropBox.midX, y: cropBox.minY + 40))
        let placed = await session.placeDroppedSectionLink(link, actions: sectionActions, at: location)
        XCTAssertTrue(placed)
        let picture = try XCTUnwrap(session.pictures(on: page).first)
        XCTAssertEqual(picture.bounds.height, cropBox.height * PDFSession.maximumPictureHeightFraction, accuracy: 1, "Made smaller to 90% of the page")
        XCTAssertEqual(picture.bounds.width / picture.bounds.height, size.width / size.height, accuracy: 0.01, "In its own proportions")
        XCTAssertTrue(cropBox.insetBy(dx: -0.5, dy: -0.5).contains(picture.bounds), "Wholly on the page: \(picture.bounds)")

        // Made shorter by hand, then grown: drawn again at most 90% of the page tall and on it.
        try session.movePicture(PDFPictureSelection(pictureName: picture.name, page: try XCTUnwrap(session.selectedPicture?.page)),
                                to: CGRect(x: picture.bounds.minX, y: cropBox.minY + 300, width: picture.bounds.width / 2, height: picture.bounds.height / 2))
        try (longNote.replacingOccurrences(of: "## Second law", with: paragraphs.joined(separator: "\n\n") + "\n\n## Second law"))
            .write(to: vault.appendingPathComponent("Lecture 1.md"), atomically: true, encoding: .utf8)
        let refreshed = await session.refreshSectionPictures(onPages: [0], actions: sectionActions)
        XCTAssertEqual(refreshed, 1)
        let grown = try XCTUnwrap(session.pictures(on: page).first)
        XCTAssertLessThanOrEqual(grown.bounds.height, cropBox.height * PDFSession.maximumPictureHeightFraction + 1, "\(grown.bounds)")
        XCTAssertGreaterThanOrEqual(grown.bounds.minY, cropBox.minY - 0.5, "Not past the page's foot: \(grown.bounds)")
    }

    func testRenamingANoteRelinksAClosedPDFThatShowsItsSection() async throws {
        let (workspace, vault, session) = try await workspaceWithNoteAndPDF()
        _ = await session.placeDroppedSectionLink(SectionLink(note: "Lecture 1", subpath: "Entropy"), actions: actions(of: workspace),
                                                  at: try dropLocation(in: session))
        try await session.save()
        let pdfPath = try VaultPath("Slides.pdf")
        let tabID = try XCTUnwrap(workspace.layout.tabID(showing: pdfPath))
        await workspace.closeTab(tabID)
        await workspace.refreshIndexAndRecordChange(for: [pdfPath])
        let index = try XCTUnwrap(workspace.index)
        let backlinks = try await index.linkingNotes(to: try VaultPath("Lecture 1.md"))
        XCTAssertEqual(backlinks, [pdfPath], "The index knows the PDF links to the note.")

        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.rename(try VaultPath("Lecture 1.md"), to: "Thermodynamics")
        XCTAssertNil(workspace.errorMessage)
        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent("Slides.pdf"))?.page(at: 0))
        let address = try XCTUnwrap(PDFPageManager.pictures(on: saved).first?.sectionLinkAddress)
        XCTAssertTrue(address.hasSuffix("&file=Thermodynamics%23Entropy"), address)
        XCTAssertEqual(saved.annotations.filter { annotation in annotation.type == "Link" }.compactMap(\.url?.absoluteString), [address])
        let link = try XCTUnwrap(URL(string: address).flatMap(SectionLink.init(openingURL:)))
        let digest = await workspace.currentSectionTextDigest(for: link)
        XCTAssertNotEqual(digest, nil, "The renamed note is found by the new address.")
    }

    func testRenamingANoteRelinksAnOpenPDFInPlace() async throws {
        let (workspace, _, session) = try await workspaceWithNoteAndPDF()
        _ = await session.placeDroppedSectionLink(SectionLink(note: "Lecture 1", subpath: "Entropy"), actions: actions(of: workspace),
                                                  at: try dropLocation(in: session))
        try await session.save()
        let pdfPath = try VaultPath("Slides.pdf")
        await workspace.refreshIndexAndRecordChange(for: [pdfPath])
        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.move(try VaultPath("Lecture 1.md"), into: try VaultPath("Archive"))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let address = try XCTUnwrap(session.pictures(on: page).first?.sectionLinkAddress)
        XCTAssertTrue(address.hasSuffix("&file=Archive%2FLecture%201%23Entropy"), address)
        XCTAssertTrue(session.hasUnsavedChanges || session.changeVersion > 0, "The open PDF took the change and saves it as an edit.")
    }

    /// The PDF moves with the note it links to, and its tab reads it again while its file gets the new links: the tab kept
    /// the version before them, and the next stroke met a conflict nobody made.
    func testAPDFMovedWithTheNoteItLinksToIsReadAgainWithItsNewLinks() async throws {
        let (workspace, vault, firstSession) = try await workspaceWithNoteAndPDF()
        _ = await firstSession.placeDroppedSectionLink(SectionLink(note: "Lecture 1", subpath: "Entropy"), actions: actions(of: workspace),
                                                       at: try dropLocation(in: firstSession))
        try await firstSession.save()
        let pdfPath = try VaultPath("Archive/Slides.pdf")
        let tabID = try XCTUnwrap(workspace.layout.tabID(showing: try VaultPath("Slides.pdf")))
        await workspace.refreshIndexAndRecordChange(for: [try VaultPath("Slides.pdf")])
        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.move(try VaultPath("Slides.pdf"), into: try VaultPath("Archive"))
        await workspace.loadDocumentIfNeeded(for: tabID)

        // The state a move leaves when the tab read the PDF before its file was given new links.
        let location = vault.appendingPathComponent(pdfPath.rawValue)
        let service = PDFFileService()
        let document = try XCTUnwrap(PDFDocument(url: location))
        let edits = PDFPageManager.sectionLinkEdits(in: document) { address in address.replacingOccurrences(of: "Lecture%201", with: "Thermodynamics") }
        XCTAssertFalse(edits.isEmpty)
        _ = try await service.save(url: location, revision: try FileRevision.read(location), edits: edits)
        await workspace.readAgainRelinkedPDFs([pdfPath])

        let session = try XCTUnwrap(workspace.document(for: tabID).pdfSession)
        let hasChangedExternally = try await session.hasChangedExternally()
        XCTAssertFalse(hasChangedExternally, "The tab holds the version with the new links, so its next save meets no conflict.")
        let address = try XCTUnwrap(session.pictures(on: try XCTUnwrap(session.document.page(at: 0))).first?.sectionLinkAddress)
        XCTAssertTrue(address.contains("Thermodynamics"), address)
    }

    /// HUNT-932: a note opened in the PDF's tab just as the PDF got its new links did not open; the PDF was read again instead.
    func testANoteBeingOpenedInTheTabOfARelinkedPDFStillOpens() async throws {
        let (workspace, vault, _) = try await workspaceWithNoteAndPDF()
        let readStarted = expectation(description: "The note is being read")
        readStarted.assertForOverFulfill = false
        let presenter = PausingNotePresenter(location: vault.appendingPathComponent("Archive/Contents.md"), readStarted: readStarted)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { presenter.resumeRead(); NSFileCoordinator.removeFilePresenter(presenter) }
        let notePath = try VaultPath("Archive/Contents.md")

        let opening = Task { await workspace.open(notePath) }
        await fulfillment(of: [readStarted], timeout: 5)
        await workspace.readAgainRelinkedPDFs([try VaultPath("Slides.pdf")])
        presenter.resumeRead()
        _ = await opening.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection, notePath)
        XCTAssertEqual(workspace.markdownSession?.path, notePath)
    }

    func testAHeadingDraggedFromTheReadingViewCarriesItsSectionAndALinkAsText() async throws {
        let notePath = try VaultPath("Physics/Lecture 1.md")
        let headingOffset = (Self.note as NSString).range(of: "## Second law").location
        let drags = ReadingSectionDrags(notePath: notePath, noteText: Self.note, vaultRoot: URL(fileURLWithPath: "/Vault"),
                                        blockOffsets: ["heading-2": headingOffset])
        XCTAssertNil(drags.itemProvider(forBlock: "embedded-heading"), "A block that is not the note's own is not dragged.")
        let provider = try XCTUnwrap(drags.itemProvider(forBlock: "heading-2"))
        let transfer = await SectionLinkTransfer.load(from: provider)
        XCTAssertEqual(transfer?.link, SectionLink(note: "Physics/Lecture 1", subpath: "Second law"))
        XCTAssertTrue(transfer?.isInVault(at: URL(fileURLWithPath: "/Vault")) == true)
        let text: String? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in continuation.resume(returning: object as? String) }
        }
        XCTAssertEqual(text, "[[Physics/Lecture 1#Second law]]", "Dropped into a note, it is a link to the section.")
        // HUNT-877: `[[C#/Topic#Second law]]` names a note `C`.
        let folderNoWikilinkCanName = try VaultPath("C#/Topic.md")
        XCTAssertEqual(ReadingSectionDrags.writtenLink(to: SectionLink(notePath: folderNoWikilinkCanName, subpath: "Second law"), in: folderNoWikilinkCanName),
                       "[Topic > Second law](C%23/Topic.md#Second%20law)")
    }

    /// On the Mac, SwiftUI's pasteboard reads a dragged heading's section while the main thread
    /// waits for it, as a PDF page does to decide whether it takes the drag: the section must
    /// come without the main thread, or the app freezes with the drag over the page.
    func testAHeadingDraggedFromTheReadingViewGivesItsSectionWhileTheMainThreadWaits() throws {
        let notePath = try VaultPath("Physics/Lecture 1.md")
        let headingOffset = (Self.note as NSString).range(of: "## Entropy").location
        let drags = ReadingSectionDrags(notePath: notePath, noteText: Self.note, vaultRoot: URL(fileURLWithPath: "/Vault"),
                                        blockOffsets: ["heading-1": headingOffset])
        let provider = try XCTUnwrap(drags.itemProvider(forBlock: "heading-1"))
        let received = ReceivedSectionData()
        _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.graphiteSectionLink.identifier) { encoded, _ in
            received.store(encoded)
        }
        XCTAssertEqual(received.arrived.wait(timeout: .now() + 5), .success, "The section came while the main thread waited.")
        let transfer = try JSONDecoder().decode(SectionLinkTransfer.self, from: try XCTUnwrap(received.encoded))
        XCTAssertEqual(transfer.link, SectionLink(note: "Physics/Lecture 1", subpath: "Entropy"))
    }

    func testADraggedBlockGetsItsIdentifierOnlyWhenAPageTakesItAndTheCursorStays() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture 1.md": Self.note])
        let tabID = try await testBed.open("Lecture 1.md", in: workspace)
        let session = try XCTUnwrap(workspace.document(for: tabID).markdownSession)
        session.selection = NSRange(location: (Self.note as NSString).length, length: 0)
        let location = (Self.note as NSString).range(of: "counts").location
        let (transfer, identifierEdit) = MarkdownEditorSectionDrag.transfer(startingAt: location, in: session)
        let subpath = try XCTUnwrap(transfer.subpath)
        XCTAssertTrue(subpath.hasPrefix("^"))
        XCTAssertEqual(session.text, Self.note, "Dragging alone leaves the note as it was.")

        MarkdownEditorSectionDrag.addIdentifier(identifierEdit, to: session, expectingText: Self.note)
        XCTAssertTrue(session.text.contains("of a system. " + subpath), session.text)
        XCTAssertEqual(session.selection.location, (session.text as NSString).length, "The cursor stays at the end, past the new identifier.")
        XCTAssertTrue(transfer.isInVault(at: workspace.folderAccess?.root))
        let decoded = try JSONDecoder().decode(SectionLinkTransfer.self, from: try JSONEncoder().encode(transfer))
        XCTAssertEqual(decoded, transfer)
    }

    func testALinkClickedOnThePageOpensTheSectionAndOtherAddressesAreLeftToTheSystem() throws {
        var opened: [SectionLink] = []
        let clicks = PDFLinkClicks()
        clicks.sectionLinks = PDFSectionLinkActions(vaultRoot: nil, prepare: { _ in throw CancellationError() }, currentDigest: { _ in nil },
                                                    open: { link in opened.append(link) },
                                                    openAddress: { url in SectionLink(openingURL: url).map { link in opened.append(link) } })
        clicks.pdfViewWillClick(onLink: PDFView(), with: try XCTUnwrap(URL(string: "obsidian://open?vault=Study&file=Lecture%201%23Entropy")))
        XCTAssertEqual(opened, [SectionLink(note: "Lecture 1", subpath: "Entropy")])
    }
}
/// The section a provider handed over, kept for the waiting main thread.
private final class ReceivedSectionData: @unchecked Sendable {
    let arrived = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedData: Data?

    var encoded: Data? { lock.withLock { storedData } }

    func store(_ data: Data?) {
        lock.withLock { storedData = data }
        arrived.signal()
    }
}
#endif
