/**
 * File: TemplateLibraryModelTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A window's Templates folder: listing, saving a chosen page into a group, renaming, moving and deleting,
 *              the pictures of the tiles, the move of My Templates, and a page chosen of a PDF or a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import XCTest
import CoreGraphics
import CoreText
import GraphiteCore
import GraphiteApple
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class TemplateLibraryModelTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func textPDF(_ pageTexts: [String]) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try XCTUnwrap(CGDataConsumer(data: output))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for text in pageTexts {
            context.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 24, nil)]))
            context.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(line, context)
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    /// A vault's templates with no window open, for what does not rename, move or delete one.
    private func source(of vault: TemporaryVault, vaultIdentifier: UUID = UUID()) -> TemplateLibraryModel.Source {
        TemplateLibraryModel.Source(vaultIdentifier: vaultIdentifier, store: VaultStore(root: vault.root), fileChanges: TemplateFileChanges(
            move: { _, _, _ in "No window has the vault open." }, answer: { _, _, _ in nil },
            delete: { _ in "No window has the vault open." }, askInWindow: { _ in }, tellInWindow: { _ in }))
    }

    private func makeModel(files: [String: String] = [:]) throws -> (TemplateLibraryModel, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "TemplateLibraryModel", files: files, for: self)
        let model = TemplateLibraryModel()
        model.use(source(of: vault))
        return (model, vault)
    }

    private func add(_ pdf: Data, pageIndex: Int = 0, as kind: TemplateKind = .paper, group: String = "", named name: String,
                     to model: TemplateLibraryModel) async throws {
        let draft = try await MyTemplateDraft.make(from: pdf, sourceName: "Source")
        draft.selectPage(pageIndex)
        model.add(draft, as: kind, group: group, named: name)
    }

    private func paperPaths(_ model: TemplateLibraryModel) -> [String] { model.templates(of: .paper).map(\.path.rawValue) }

    func testAChosenPageIsKeptInItsGroupAndListed() async throws {
        let (model, vault) = try makeModel()
        try await add(try textPDF(["One", "Two"]), pageIndex: 1, group: "Planners", named: "Lecture grid", to: model)
        await model.waitForChanges()
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Planners/Lecture grid.pdf"])
        XCTAssertEqual(model.groups(of: .paper).map(\.title), ["Planners"])
        XCTAssertEqual(PDFPageCount.of(vault.location(of: "Templates/Paper/Planners/Lecture grid.pdf")), 1, "Only the chosen page is kept.")
        XCTAssertNil(model.failure)
    }

    /// A vault whose folder was moved or renamed opens again under the same identifier: the templates are read there, and
    /// new ones go there, not to the place the folder left.
    func testTheTemplatesAreReadWhereTheVaultsFolderIsAfterItMoved() async throws {
        let identifier = UUID()
        let formerPlace = try TemporaryVault.make(prefix: "TemplateLibraryFormerPlace", files: ["Templates/Before.md": "# Before"], for: self)
        let newPlace = try TemporaryVault.make(prefix: "TemplateLibraryNewPlace", files: ["Templates/After.md": "# After"], for: self)
        let model = TemplateLibraryModel()
        model.use(source(of: formerPlace, vaultIdentifier: identifier))
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["Before"])

        model.use(source(of: newPlace, vaultIdentifier: identifier))
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["After"])
        _ = await model.save(Data("# Lab".utf8), as: .note, group: "", named: "Lab")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newPlace.location(of: "Templates/Lab.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: formerPlace.location(of: "Templates/Lab.md").path))
    }

    func testACoverIsKeptInTheCoversFolder() async throws {
        let (model, vault) = try makeModel()
        try await add(try textPDF(["Cover"]), as: .cover, named: "Linen", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .cover).map(\.name), ["Linen"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.location(of: "Templates/Covers/Linen.pdf").path))
    }

    func testChangesHappenInTheOrderAsked() async throws {
        let (model, _) = try makeModel()
        let pdf = try textPDF(["Page"])
        try await add(pdf, named: "C", to: model)
        try await add(pdf, named: "A", to: model)
        try await add(pdf, named: "B", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).map(\.name), ["A", "B", "C"], "Listed by name, not in the order kept.")
    }

    // MARK: Changing files that are open

    /// A window with `files` and the paper `Templates/Paper/Grid.pdf`, and its library, listed in an open sheet. Deleted files go to `.trash`.
    private func openedLibrary(files: [String: String] = [:]) async throws -> (window: WorkspaceModel, model: TemplateLibraryModel, vault: URL) {
        let settings = [".obsidian/app.json": #"{"trashOption": "local", "alwaysUpdateLinks": false}"#]
        let vault = try testBed.makeVault(files: files.merging(settings) { file, _ in file })
        let paperFolder = vault.appendingPathComponent("Templates/Paper")
        try FileManager.default.createDirectory(at: paperFolder, withIntermediateDirectories: true)
        try textPDF(["Grid"]).write(to: paperFolder.appendingPathComponent("Grid.pdf"))
        let window = try testBed.isolatedDevice().makeWorkspace()
        try await window.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { window.indexScan.hasFinished }
        let model = TemplateLibraryModel()
        model.use(try XCTUnwrap(window.templateLibrarySource))
        model.sheetOpened()
        await model.waitForChanges()
        return (window, model, vault)
    }

    private func grid(in model: TemplateLibraryModel) throws -> TemplateLibraryEntry { try XCTUnwrap(model.templates(of: .paper).first) }

    /// Shows the paper in a tab of `window` and adds a page to it that is not in its file yet.
    private func openGridWithAnUnsavedPage(in window: WorkspaceModel, vault: URL) async throws -> UUID {
        let tabID = try await testBed.open("Templates/Paper/Grid.pdf", in: window)
        let session = try XCTUnwrap(window.tabDocuments[tabID]?.pdfSession)
        try await session.importPages(from: vault.appendingPathComponent("Templates/Paper/Grid.pdf"), at: 1)
        XCTAssertTrue(session.hasUnsavedChanges)
        return tabID
    }

    /// The library moved the file by itself: the tab kept the old place, where its next save made the template again.
    func testATemplateOpenInATabIsFollowedWhenItIsRenamedAndMovedWithItsUnsavedEdits() async throws {
        let (window, model, vault) = try await openedLibrary()
        let tabID = try await openGridWithAnUnsavedPage(in: window, vault: vault)

        model.rename(try grid(in: model), to: "Weekly")
        await model.waitForChanges()

        XCTAssertNil(model.failure)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Weekly.pdf"])
        XCTAssertEqual(window.layout.tab(withID: tabID)?.path?.rawValue, "Templates/Paper/Weekly.pdf")
        XCTAssertEqual(PDFPageCount.of(vault.appendingPathComponent("Templates/Paper/Weekly.pdf")), 2, "The page added before is saved first.")

        model.move(try grid(in: model), toGroup: "Planners")
        await model.waitForChanges()

        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Planners/Weekly.pdf"])
        XCTAssertEqual(window.layout.tab(withID: tabID)?.path?.rawValue, "Templates/Paper/Planners/Weekly.pdf")
    }

    func testADeletedTemplateLeavesItsTabAndIsKeptWithTheEditsOfEveryWindow() async throws {
        let (window, model, vault) = try await openedLibrary()
        let otherWindow = WorkspaceModel(processServices: window.processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        _ = try await openGridWithAnUnsavedPage(in: otherWindow, vault: vault)
        let tabID = try await testBed.open("Templates/Paper/Grid.pdf", in: window)

        model.delete(try grid(in: model))
        await model.waitForChanges()

        XCTAssertNil(model.failure)
        XCTAssertTrue(model.templates(of: .paper).isEmpty)
        XCTAssertNotEqual(window.layout.tab(withID: tabID)?.path?.rawValue, "Templates/Paper/Grid.pdf")
        XCTAssertEqual(PDFPageCount.of(vault.appendingPathComponent(".trash/Grid.pdf")), 2, "The other window's page is in the copy kept.")
    }

    /// The question is the sheet's to ask: the window's own would stay behind it.
    func testARenameThatChangesLinksIsAskedAboutInTheLibrary() async throws {
        let (window, model, vault) = try await openedLibrary(files: ["Lecture.md": "[[Templates/Paper/Grid.pdf]]\n"])

        model.rename(try grid(in: model), to: "Weekly")
        await model.waitForChanges()

        let question = try XCTUnwrap(model.linkQuestion)
        XCTAssertNil(window.linkUpdateQuestions.current)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Grid.pdf"], "Nothing moves before the answer.")
        model.linkQuestion = nil // As the dialog closes.
        model.answer(question, .updatesLinks)
        await model.waitForChanges()
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Weekly.pdf"])
        XCTAssertFalse(try testBed.text(of: "Lecture.md", in: vault).contains("Grid"))
    }

    /// The second question replaced the first, whose rename then never happened.
    func testRenamesThatEachChangeLinksAreAskedAboutOneAfterTheOther() async throws {
        let (window, model, vault) = try await openedLibrary(files: ["Lecture.md": "[[Templates/Paper/Grid.pdf]] [[Templates/Paper/Lines.pdf]]\n"])
        try textPDF(["Lines"]).write(to: vault.appendingPathComponent("Templates/Paper/Lines.pdf"))
        model.refresh()
        await model.waitForChanges()
        let templates = Dictionary(uniqueKeysWithValues: model.templates(of: .paper).map { template in (template.name, template) })

        model.rename(try XCTUnwrap(templates["Grid"]), to: "Weekly")
        model.rename(try XCTUnwrap(templates["Lines"]), to: "Ruled")
        await model.waitForChanges()
        for name in ["Weekly", "Ruled"] {
            let question = try XCTUnwrap(model.linkQuestion)
            XCTAssertEqual(question.destination.name, name + ".pdf")
            model.linkQuestion = nil // As the dialog closes.
            model.answer(question, .updatesLinks)
            await model.waitForChanges()
        }

        XCTAssertNil(model.linkQuestion)
        XCTAssertNil(model.failure)
        XCTAssertNil(window.linkUpdateQuestions.current)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Ruled.pdf", "Templates/Paper/Weekly.pdf"])
        let text = try testBed.text(of: "Lecture.md", in: vault)
        XCTAssertTrue(text.contains("Weekly") && text.contains("Ruled"), text)
    }

    /// A question that came after the sheet was closed, or was left open in it, was shown by nothing.
    func testTheWindowAsksAQuestionTheClosedSheetLeft() async throws {
        let (window, model, _) = try await openedLibrary(files: ["Lecture.md": "[[Templates/Paper/Grid.pdf]]\n"])
        model.rename(try grid(in: model), to: "Weekly")
        await model.waitForChanges()
        XCTAssertNotNil(model.linkQuestion)

        model.sheetClosed()

        XCTAssertNil(model.linkQuestion)
        XCTAssertEqual(window.linkUpdateQuestions.current?.destination.name, "Weekly.pdf")

        window.linkUpdateQuestions.current = nil // Cancel.
        model.rename(try grid(in: model), to: "Monthly")
        await model.waitForChanges()
        XCTAssertNil(model.linkQuestion)
        XCTAssertEqual(window.linkUpdateQuestions.current?.destination.name, "Monthly.pdf")
    }

    func testAPageAddedInAnotherWindowWhileTheQuestionIsOpenMovesWithTheTemplate() async throws {
        let (window, model, vault) = try await openedLibrary(files: ["Lecture.md": "[[Templates/Paper/Grid.pdf]]\n"])
        let otherWindow = WorkspaceModel(processServices: window.processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        model.rename(try grid(in: model), to: "Weekly")
        await model.waitForChanges()
        let question = try XCTUnwrap(model.linkQuestion)

        _ = try await openGridWithAnUnsavedPage(in: otherWindow, vault: vault)
        model.linkQuestion = nil // As the dialog closes.
        model.answer(question, .leavesLinks)
        await model.waitForChanges()

        XCTAssertNil(model.failure)
        XCTAssertEqual(PDFPageCount.of(vault.appendingPathComponent("Templates/Paper/Weekly.pdf")), 2)
    }

    /// What another window holds would be missing from the copy in the trash.
    func testATemplateAnotherWindowCannotSaveIsNotDeleted() async throws {
        let (window, model, vault) = try await openedLibrary()
        let otherWindow = WorkspaceModel(processServices: window.processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        _ = try await openGridWithAnUnsavedPage(in: otherWindow, vault: vault)
        // Another app changes the file meanwhile, so the page added in Graphite is not written over it.
        try textPDF(["Changed", "Elsewhere", "Today"]).write(to: vault.appendingPathComponent("Templates/Paper/Grid.pdf"))

        model.delete(try grid(in: model))
        await model.waitForChanges()

        XCTAssertNotNil(model.failure)
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Grid.pdf"])
    }

    func testARenameToATakenNameIsToldInTheLibraryAndNotBehindItsSheet() async throws {
        let (window, model, vault) = try await openedLibrary()
        try textPDF(["Other"]).write(to: vault.appendingPathComponent("Templates/Paper/Weekly.pdf"))

        model.rename(try grid(in: model), to: "Weekly")
        await model.waitForChanges()

        XCTAssertEqual(model.failure, .fileChange(message: "“Templates/Paper/Weekly.pdf” already exists."))
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(PDFPageCount.of(vault.appendingPathComponent("Templates/Paper/Grid.pdf")), 1)
    }

    func testANoteTemplateIsSavedAndAGroupMade() async throws {
        let (model, vault) = try makeModel()
        let group = await model.createGroup(named: "Courses", for: .note)
        XCTAssertEqual(group, "Courses")
        XCTAssertEqual(model.groupNames(of: .note), ["", "Courses"])
        let saved = await model.save(Data("# {{title}}".utf8), as: .note, group: "Courses", named: "Lab")
        XCTAssertEqual(saved?.rawValue, "Templates/Courses/Lab.md")
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Templates/Courses/Lab.md"), encoding: .utf8), "# {{title}}")
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["Lab"])
    }

    func testAPictureIsDrawnForATileAndGivenBackWhenTheSheetCloses() async throws {
        let (model, _) = try makeModel()
        try await add(try textPDF(["Page"]), named: "A", to: model)
        await model.waitForChanges()
        let template = try XCTUnwrap(model.templates(of: .paper).first)
        model.requestPreview(of: template)
        try await waitUntil { model.previews[template.path] != nil }
        XCTAssertEqual(model.previews[template.path]?.pageSize, CGSize(width: 595, height: 842))
        model.forgetPreviews()
        XCTAssertTrue(model.previews.isEmpty)
    }

    func testNoMorePicturesAreKeptThanTheBudget() async throws {
        let (model, vault) = try makeModel()
        let pdf = try textPDF(["Page"])
        for number in 0..<(TemplateLibraryModel.maximumPreviewCount + 5) { try vault.writeFile("Templates/Paper/T\(number).pdf", data: pdf) }
        model.refresh()
        await model.waitForChanges()
        for template in model.templates(of: .paper) { model.requestPreview(of: template) }
        try await waitUntil { model.previews.count == TemplateLibraryModel.maximumPreviewCount }
        XCTAssertLessThanOrEqual(model.previews.count, TemplateLibraryModel.maximumPreviewCount)
    }

    /// Opening a vault moves My Templates' paper into the Templates folder once, and lists it there.
    func testMyTemplatesAreMovedWhenTheVaultOpens() async throws {
        let vault = try TemporaryVault.make(prefix: "TemplateLibraryModel", files: [
            ".obsidian/graphite-templates/templates.json": #"{"hidden": ["Old.pdf"]}"#,
        ], for: self)
        try vault.writeFile(".obsidian/graphite-templates/Grid.pdf", data: try textPDF(["Grid"]))
        try vault.writeFile(".obsidian/graphite-templates/Old.pdf", data: try textPDF(["Old"]))
        let model = TemplateLibraryModel()
        model.use(source(of: vault))
        await model.waitForChanges()
        XCTAssertNil(model.failure)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Grid.pdf", "Templates/Paper/Hidden/Old.pdf"])
    }

    func testAnotherVaultStartsWithItsOwnTemplates() async throws {
        let (model, _) = try makeModel()
        try await add(try textPDF(["Page"]), named: "A", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).count, 1)
        let other = try TemporaryVault.make(prefix: "OtherVault", for: self)
        model.use(source(of: other))
        XCTAssertTrue(model.templates(of: .paper).isEmpty)
        await model.waitForChanges()
        XCTAssertTrue(model.isListed)
        XCTAssertTrue(model.templates(of: .paper).isEmpty)
    }

    func testADraftOfAPDFOffersItsPagesAndNamesThemByNumber() async throws {
        let draft = try await MyTemplateDraft.make(from: try textPDF(["One", "Two", "Three"]), sourceName: "Slides")
        XCTAssertEqual(draft.kind, .pdf(pageCount: 3))
        XCTAssertEqual(draft.name, "Slides page 1")
        draft.selectPage(2)
        XCTAssertEqual(draft.name, "Slides page 3")
        draft.rename(to: "Mine")
        draft.selectPage(1)
        XCTAssertEqual(draft.name, "Mine", "A name the person typed is kept when another page is chosen.")
        draft.selectPage(7)
        XCTAssertEqual(draft.selectedPageIndex, 1, "A page that is not there is not chosen.")
    }

    /// Scrolling on through a long PDF emptied the large picture of the page already chosen.
    func testTheChosenPageKeepsItsPictureWhileTheOthersAreScrolled() async throws {
        let lastPage = MyTemplateDraft.maximumPagePreviewCount + 1
        let draft = try await MyTemplateDraft.make(from: try textPDF((0...lastPage).map { page in "Page \(page)" }), sourceName: "Slides")
        for page in 0...lastPage { await draft.drawPagePreview(of: page) }
        XCTAssertNotNil(draft.pagePreviews[draft.selectedPageIndex])
        XCTAssertNotNil(draft.pagePreviews[lastPage])
        XCTAssertEqual(draft.pagePreviews.count, MyTemplateDraft.maximumPagePreviewCount)
    }

    func testADraftOfAFileThatIsNeitherAPDFNorAPictureIsRefused() async throws {
        do {
            _ = try await MyTemplateDraft.make(from: Data("just words".utf8), sourceName: "Notes")
            XCTFail("Text is not paper.")
        } catch {
            XCTAssertEqual(error as? MyTemplateDraftError, .unsupported)
        }
    }

    /// The sheet enlarged the page's small picture, in which the dots of dotted paper are thinner than a pixel: the page
    /// looked blank.
    func testTheChosenPageOfDottedPaperShowsItsDots() async throws {
        let draft = try await MyTemplateDraft.make(from: try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .dotted)), sourceName: "Dots")
        await draft.drawPagePreview(of: 0)
        let small = try XCTUnwrap(draft.chosenPagePicture, "The small picture stands in until the large one is drawn.")
        XCTAssertEqual(max(small.width, small.height), MyTemplateDraft.pagePreviewPixels)
        await draft.drawChosenPage()
        let large = try XCTUnwrap(draft.chosenPagePicture)
        XCTAssertEqual(max(large.width, large.height), MyTemplateDraft.chosenPagePixels)
        let darkestSmall = try darkestGray(of: small), darkestLarge = try darkestGray(of: large)
        XCTAssertLessThan(darkestLarge, 225, "The dots are seen (the small picture's darkest is \(darkestSmall)).")
    }

    /// The darkest pixel's gray, 0 to 255, away from the page's edges.
    private func darkestGray(of image: CGImage) throws -> UInt8 {
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: image.width * image.height)
        var darkest = UInt8.max
        for row in 4..<(image.height - 4) {
            for column in 4..<(image.width - 4) { darkest = min(darkest, bytes[row * context.bytesPerRow + column]) }
        }
        return darkest
    }

    func testADraftOfAOnePagePDFKeepsTheFilesName() async throws {
        let draft = try await MyTemplateDraft.make(from: try textPDF(["Only"]), sourceName: "Planner")
        XCTAssertEqual(draft.name, "Planner")
        XCTAssertEqual(draft.pageCount, 1)
    }
}

/// How many pages a PDF file has, for the tests above.
private enum PDFPageCount {
    static func of(_ location: URL) -> Int {
        CGPDFDocument(location as CFURL)?.numberOfPages ?? 0
    }
}
