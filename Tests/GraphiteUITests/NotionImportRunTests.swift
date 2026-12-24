/**
 * File: NotionImportRunTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: An import of a made-up Notion HTML export into a vault through Graphite's coordinated writes: where it
 *              goes, what it writes, the property types, Pause, Cancel, the report, and an export that is not one.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
import GraphiteFixtures
@testable import GraphiteUI

/// An import of Notion's export run as the workspace runs it, on a temporary vault: the export goes into a new folder
/// "Notion" (a free name), notes, a base, an attachment and the report note are written through the vault's store,
/// property types join `.obsidian/types.json` without changing the vault's own, nothing already there is replaced, the
/// files written reach the vault in batches, Pause holds every write until Resume, and Cancel leaves a usable part.
final class NotionImportRunTests: XCTestCase {
    private static let courseIdentifier = "1111111111111111aaaaaaaaaaaaaaaa"
    private static let weekIdentifier = "2222222222222222aaaaaaaaaaaaaaaa"
    private static let lecturesIdentifier = "3333333333333333aaaaaaaaaaaaaaaa"
    private static let introIdentifier = "4444444444444444aaaaaaaaaaaaaaaa"

    /// The files the run handed to the vault, as the workspace hears them on the main actor.
    @MainActor private final class DeliveredFiles {
        var batches: [[VaultPath]] = []
        var paths: [String] { batches.flatMap { batch in batch.map(\.rawValue) } }
    }

    private static func hyphenated(_ identifier: String) -> String {
        let characters = Array(identifier)
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { range in String(characters[range]) }.joined(separator: "-")
    }

    /// A page as Notion's HTML export writes one.
    private static func page(_ identifier: String, title: String, header: String = "", body: String) -> String {
        """
        <html><head><meta http-equiv="Content-Type" content="text/html; charset=utf-8"/><title>\(title)</title></head><body>\
        <article id="\(hyphenated(identifier))" class="page sans"><header>\(header)<h1 class="page-title">\(title)</h1></header>\
        <div class="page-body">\(body)</div></article></body></html>
        """
    }

    /// A made-up export, unzipped: a course page linking a week page and a picture, and a database of lectures whose
    /// row has a date and a checkbox.
    static func writeExport(in folder: TemporaryVault) throws -> URL {
        let course = "Course \(courseIdentifier)"
        let lectures = "Lectures \(lecturesIdentifier)"
        let table = """
            <table class="collection-content"><thead><tr><th>Name</th><th><span class="icon property-icon"><svg class="typesDate"></svg></span>Date</th>\
            <th><span class="icon property-icon"><svg class="typesCheckbox"></svg></span>Done</th></tr></thead><tbody>\
            <tr id="\(hyphenated(introIdentifier))"><td class="cell-title"><a href="\(lectures)/Intro%20\(introIdentifier).html">Intro</a></td>\
            <td class="cell-a"><time>@March 4, 2024</time></td><td class="cell-b"><div class="checkbox checkbox-on"></div></td></tr></tbody></table>
            """
        try folder.writeFile("Export/\(course).html", text: page(courseIdentifier, title: "Course", body: """
            <p id="a1" class="">See <a href="Course%20\(courseIdentifier)/Week%201%20\(weekIdentifier).html">Week 1</a>.</p>\
            <figure id="a2" class="image"><a href="Course%20\(courseIdentifier)/diagram.png"><img src="Course%20\(courseIdentifier)/diagram.png"/></a></figure>
            """))
        try folder.writeFile("Export/\(course)/Week 1 \(weekIdentifier).html",
                             text: page(weekIdentifier, title: "Week 1", body: "<p id=\"b1\" class=\"\">Back to <a href=\"../Course%20\(courseIdentifier).html\">the course</a>.</p>"))
        try folder.writeFile("Export/\(course)/diagram.png", data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + Array(repeating: 7, count: 200_000)))
        try folder.writeFile("Export/\(lectures).html", text: page(lecturesIdentifier, title: "Lectures", body: table))
        try folder.writeFile("Export/\(lectures)/Intro \(introIdentifier).html", text: page(introIdentifier, title: "Intro", header: """
            <table class="properties"><tbody><tr class="property-row property-row-date"><th>Date</th><td><time>@March 4, 2024</time></td></tr>\
            <tr class="property-row property-row-checkbox"><th>Done</th><td><div class="checkbox checkbox-on"></div></td></tr></tbody></table>
            """, body: "<p id=\"c1\" class=\"\">The first lecture.</p>"))
        return folder.location(of: "Export")
    }

    private static func makeRun(vault: TemporaryVault, pause: NoteAppImportPause = NoteAppImportPause(), delivered: DeliveredFiles) -> NoteAppImportRun {
        NoteAppImportRun(store: VaultStore(root: vault.root), pause: pause, filesDidChange: { paths in delivered.batches.append(paths) },
                        importDate: Date(timeIntervalSince1970: 1_764_115_200), calendar: Calendar(identifier: .gregorian))
    }

    private static func run(_ run: NoteAppImportRun, sources: [URL], from app: ImportableNoteApp = .notion,
                            into directory: VaultPath) async -> (NoteAppImportSummary, [NoteAppImportProgress]) {
        let (progressUpdates, continuation) = AsyncStream.makeStream(of: NoteAppImportProgress.self)
        let summary = await run.run(sources: sources, from: app, into: directory, progress: continuation)
        continuation.finish()
        var updates: [NoteAppImportProgress] = []
        for await update in progressUpdates { updates.append(update) }
        return (summary, updates)
    }

    func testTheExportGoesIntoAFreeNotionFolderWithItsNotesBaseAttachmentTypesAndReport() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportRun", files: [
            "Courses/Notion/Kept.md": "already here",
            ".obsidian/types.json": "{\n  \"types\": {\n    \"done\": \"text\"\n  }\n}"
        ], for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: exportFolder)
        let delivered = DeliveredFiles()
        let (summary, updates) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [export], into: try VaultPath("Courses"))

        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "Courses/Notion 1")
        XCTAssertEqual(summary.noteCount, 3)
        XCTAssertEqual(summary.baseCount, 1)
        XCTAssertEqual(summary.attachmentCount, 1)
        XCTAssertFalse(summary.wasCancelled)
        XCTAssertEqual(summary.reportPath?.rawValue, "Courses/Notion 1/Notion import report.md")
        XCTAssertEqual(try vault.readText(at: "Courses/Notion/Kept.md"), "already here")
        XCTAssertTrue(try vault.readText(at: "Courses/Notion 1/Course.md").contains("[[Week 1]]"))
        XCTAssertTrue(try vault.readText(at: "Courses/Notion 1/Lectures.base").contains("file.folder"))
        XCTAssertEqual(try Data(contentsOf: vault.location(of: "Courses/Notion 1/Course/diagram.png")).count, 200_008)
        XCTAssertTrue(try vault.readText(at: "Courses/Notion 1/Notion import report.md").contains("Notion import"))
        // The vault's own type of "done" is kept; the date the import found is added.
        let types = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: vault.location(of: ".obsidian/types.json"))) as? [String: [String: String]])
        XCTAssertEqual(types["types"]?["done"], "text")
        XCTAssertEqual(types["types"]?["Date"], "date")
        // Every file written reached the vault, the folder last, and the progress counted every page.
        let deliveredPaths = await delivered.paths
        XCTAssertTrue(deliveredPaths.contains("Courses/Notion 1/Course.md"))
        XCTAssertTrue(deliveredPaths.contains("Courses/Notion 1/Course/diagram.png"))
        XCTAssertEqual(deliveredPaths.last, "Courses/Notion 1")
        XCTAssertEqual(updates.last, NoteAppImportProgress(finishedPageCount: 4, pageCount: 4, app: .notion))
        // The source is never changed.
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.appendingPathComponent("Course \(Self.courseIdentifier).html").path))
    }

    /// The Importer writes an error it does not know as Swift describes it: "Error Domain=NSCocoaErrorDomain Code=257 …".
    func testTheReportSaysInWordsWhyAFileOfTheExportWasNotCopied() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportRun", files: [".obsidian/types.json": "not the types"], for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: exportFolder)
        // Listed with the export's files, but the system refuses to open it.
        let picture = export.appendingPathComponent("Course \(Self.courseIdentifier)/diagram.png")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: picture.path)
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: DeliveredFiles()), sources: [export], into: .root)

        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.noteCount, 3)
        XCTAssertEqual(summary.attachmentCount, 0)
        let report = try vault.readText(at: try XCTUnwrap(summary.reportPath).rawValue)
        XCTAssertTrue(report.contains("could not be copied: "), report)
        XCTAssertTrue(report.contains("the property types could not be written: "), report)
        for systemWording in ["Error Domain", "NSCocoaErrorDomain", "UserInfo", "GraphiteError"] { XCTAssertFalse(report.contains(systemWording), report) }
    }

    func testPauseHoldsEveryWriteUntilResume() async throws {
        let vault = try TemporaryVault.make(prefix: "NoteAppImportPause", for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: exportFolder)
        let delivered = DeliveredFiles()
        let pause = NoteAppImportPause()
        pause.pause()
        let run = Self.makeRun(vault: vault, pause: pause, delivered: delivered)
        let importTask = Task.detached { await Self.run(run, sources: [export], into: .root) }
        try await waitUntil("the import waits to write") { pause.waitingWriteCount > 0 }
        XCTAssertFalse(vault.fileExists(at: "Notion"), "nothing is written while the import is paused")
        pause.resume()
        let (summary, _) = await importTask.value
        XCTAssertEqual(summary.noteCount, 3)
        XCTAssertTrue(vault.fileExists(at: "Notion/Course.md"))
    }

    func testCancelLeavesWhatWasWrittenAndAReportThatSaysSo() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportCancel", for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: exportFolder)
        let delivered = DeliveredFiles()
        let pause = NoteAppImportPause()
        pause.pause()
        let run = Self.makeRun(vault: vault, pause: pause, delivered: delivered)
        let importTask = Task.detached { await Self.run(run, sources: [export], into: .root) }
        try await waitUntil("the import waits to write") { pause.waitingWriteCount > 0 }
        // As the session's Cancel does: the task is cancelled, then a paused import is let go.
        importTask.cancel()
        pause.resume()
        let (summary, _) = await importTask.value
        XCTAssertTrue(summary.wasCancelled)
        XCTAssertNil(summary.failureMessage)
        let report = try vault.readText(at: "Notion/Notion import report.md")
        XCTAssertTrue(report.contains("stopped"), report)
        XCTAssertFalse(vault.fileExists(at: "Notion/Course/diagram.png"), "attachments come after the pages and are not started")
    }

    func testAFolderWithNoNotionPageEndsInAMessageAndWritesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportRefusal", for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", files: ["Export/Readme.txt": "not an export"], for: self)
        let delivered = DeliveredFiles()
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [exportFolder.location(of: "Export")], into: .root)
        XCTAssertEqual(summary.failureMessage?.hasPrefix("This file holds no Notion page."), true, summary.failureMessage ?? "")
        XCTAssertEqual(summary.noteCount, 0)
        XCTAssertFalse(vault.fileExists(at: "Notion"))
        let deliveredPaths = await delivered.paths
        XCTAssertEqual(deliveredPaths, [])
    }

    func testAFileThatIsNotAZipEndsInAMessage() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportNotAZip", for: self)
        let exportFolder = try TemporaryVault.make(prefix: "NotionExport", files: ["Export.zip": "truncated"], for: self)
        let delivered = DeliveredFiles()
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [exportFolder.location(of: "Export.zip")], into: .root)
        XCTAssertEqual(summary.failureMessage?.hasPrefix("The export could not be read as a zip file"), true, summary.failureMessage ?? "")
        XCTAssertFalse(vault.fileExists(at: "Notion"))
        let (otherSummary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [exportFolder.location(of: "Export.zip")],
                                               from: .googleKeep, into: .root)
        XCTAssertEqual(otherSummary.failureMessage, summary.failureMessage, "Also when another app was chosen.")
    }

    private static let madeUpExports = FixtureFolders.repositoryRoot.appendingPathComponent("Tests/Fixtures/NotionExports", isDirectory: true)

    func testADownloadCutShortEndsInAMessageAndWritesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportTruncated", for: self)
        let delivered = DeliveredFiles()
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered),
                                          sources: [Self.madeUpExports.appendingPathComponent("made-up-export-truncated.zip")], into: .root)
        XCTAssertEqual(summary.failureMessage?.hasPrefix("The export could not be read as a zip file"), true, summary.failureMessage ?? "")
        XCTAssertFalse(vault.fileExists(at: "Notion"))
    }

    /// Unzipping a large export leaves a folder of its parts; unzipping those leaves a folder for each.
    func testAFolderOfPartsAndSeveralFoldersAreReadAsOneExport() async throws {
        let part = try Data(contentsOf: Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip"))
        let downloads = try TemporaryVault.make(prefix: "NotionExport", for: self)
        try downloads.writeFile("Unzipped/Export-1111-Part-2.zip", data: part)
        let vault = try TemporaryVault.make(prefix: "NotionImportFolderOfParts", for: self)
        let delivered = DeliveredFiles()
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [downloads.location(of: "Unzipped")], into: .root)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.noteCount, 2)
        XCTAssertEqual(summary.attachmentCount, 0, "the part is read, not copied")

        let export = try Self.writeExport(in: downloads)
        let (bothSummary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [export, downloads.location(of: "Unzipped")],
                                              into: .root)
        XCTAssertNil(bothSummary.failureMessage)
        XCTAssertEqual(bothSummary.folder?.rawValue, "Notion 1")
        XCTAssertEqual(bothSummary.noteCount, 5)
    }

    /// A browser names a second download of a part "…-Part-2 (1).zip" or "…-Part-2 2.zip".
    func testAPartDownloadedAgainUnderAnotherNameIsReadOnce() async throws {
        let part = try Data(contentsOf: Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip"))
        let downloads = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let vault = try TemporaryVault.make(prefix: "NotionImportSecondDownload", for: self)
        let delivered = DeliveredFiles()
        for (folder, name) in [("Named by Chrome", "Export-1111-Part-2 (1).zip"), ("Named by Finder", "Export-1111-Part-2 2.zip")] {
            try downloads.writeFile("\(folder)/\(name)", data: part)
            let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [downloads.location(of: folder)], into: .root)
            XCTAssertNil(summary.failureMessage, name)
            XCTAssertEqual(summary.noteCount, 2, name)
            XCTAssertEqual(summary.attachmentCount, 0, name)
        }
        for name in ["Export-1111-Part-2.zip", "Export-1111-Part-2 (1).zip", "Export-1111-Part-2 2.zip"] {
            try downloads.writeFile("Together/\(name)", data: part)
        }
        let (folderSummary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: [downloads.location(of: "Together")], into: .root)
        XCTAssertNil(folderSummary.failureMessage)
        XCTAssertEqual(folderSummary.noteCount, 2, "one part in a folder under three names")
        let chosenZips = [downloads.location(of: "Together/Export-1111-Part-2.zip"), downloads.location(of: "Together/Export-1111-Part-2 (1).zip")]
        let (chosenSummary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered), sources: chosenZips, into: .root)
        XCTAssertNil(chosenSummary.failureMessage)
        XCTAssertEqual(chosenSummary.noteCount, 2, "one part chosen under two names")
        XCTAssertFalse(try vault.readText(at: "Notion 3/Notion import report.md").contains("second copy"), "a second download is not worth a word")
    }

    /// The Importer itself keeps one of two copies of a page, but not of a picture: it was "diagram 2.png", and the
    /// report listed it as failed too.
    func testAZipChosenWithTheFolderItWasUnzippedToBringsNothingInTwice() async throws {
        let downloads = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: downloads)
        let paths = try FileManager.default.subpathsOfDirectory(atPath: export.path).filter { path in path.contains(".") }
        let entries = try paths.map { path in
            (name: "Export-11112222-3333-4444-5555-666677778888/" + path, contents: try Data(contentsOf: export.appendingPathComponent(path)))
        }
        try downloads.writeFile("Export-1111-Part-1.zip", data: StoredZipArchive.bytes(of: entries))
        try downloads.writeFile("Export-1111-Part-1 (1).zip", data: StoredZipArchive.bytes(of: entries))
        let zips = [downloads.location(of: "Export-1111-Part-1.zip"), downloads.location(of: "Export-1111-Part-1 (1).zip")]
        let vault = try TemporaryVault.make(prefix: "NotionImportNothingTwice", for: self)
        for (sources, folder) in [(zips, "Notion"), ([export, zips[0]], "Notion 1")] {
            let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: DeliveredFiles()), sources: sources, into: .root)
            XCTAssertNil(summary.failureMessage, folder)
            XCTAssertEqual(summary.noteCount, 3, folder)
            XCTAssertEqual(summary.attachmentCount, 1, folder)
            XCTAssertTrue(vault.fileExists(at: "\(folder)/Course/diagram.png"), folder)
            XCTAssertFalse(try vault.readText(at: "\(folder)/Notion import report.md").contains("Failed"), folder)
        }
        XCTAssertTrue(try vault.readText(at: "Notion 1/Notion import report.md").contains("a second copy of 5 files was not read"))
    }

    /// Unzipping the parts where they were downloaded leaves the zips beside the pages.
    func testAPartBesideUnzippedPagesIsNamedInTheReportAndNotCopied() async throws {
        let downloads = try TemporaryVault.make(prefix: "NotionExport", for: self)
        let export = try Self.writeExport(in: downloads)
        try downloads.writeFile("Export/Export-1111-Part-2.zip", data: Data(contentsOf: Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip")))
        let vault = try TemporaryVault.make(prefix: "NotionImportPartBesidePages", for: self)
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: DeliveredFiles()), sources: [export], into: .root)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.noteCount, 3)
        XCTAssertEqual(summary.attachmentCount, 1, "the picture alone, not the zip")
        XCTAssertTrue(try vault.readText(at: "Notion/Notion import report.md").contains("Part-2.zip was not read"))
    }

    /// The parts share the folder "Export-…", which a chosen folder can be, or hold a second time under Finder's name.
    func testAnUnzippedPartAndAnotherPartsZipHaveTheirPagesInOneTree() async throws {
        let exportFolder = "Export-11112222-3333-4444-5555-666677778888"
        let semester = "Semester 0000000000000001dddddddddddddddd"
        let partOne = Self.page("0000000000000001dddddddddddddddd", title: "Semester", body: """
            <p id="a1" class="">See <a href="Semester%200000000000000001dddddddddddddddd/Algebra%200000000000000002dddddddddddddddd.html">Algebra</a>.</p>
            """)
        let analysis = Self.page("0000000000000004dddddddddddddddd", title: "Analysis", body: "<p id=\"b1\" class=\"\">Limits.</p>")
        let partTwo = Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip")
        let downloads = try TemporaryVault.make(prefix: "NotionExport", files: [
            "\(exportFolder)/\(semester).html": partOne,
            "Both/\(exportFolder)/\(semester).html": partOne,
            "Both/\(exportFolder) 2/\(semester)/Analysis 0000000000000004dddddddddddddddd.html": analysis
        ], for: self)
        let vault = try TemporaryVault.make(prefix: "NotionImportOneTree", for: self)
        for (sources, folder, note) in [([downloads.location(of: exportFolder), partTwo], "Notion", "Algebra"),
                                        ([downloads.location(of: "Both")], "Notion 1", "Analysis")] {
            let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: DeliveredFiles()), sources: sources, into: .root)
            XCTAssertNil(summary.failureMessage, folder)
            XCTAssertTrue(vault.fileExists(at: "\(folder)/Semester.md"), folder)
            XCTAssertTrue(vault.fileExists(at: "\(folder)/Semester/\(note).md"), folder)
        }
        let semesterNote = try vault.readText(at: "Notion/Semester.md")
        XCTAssertTrue(semesterNote.contains("[[Algebra]]"), semesterNote)
    }

    func testCancelWhileTheExportIsReadLeavesNothingInTheVault() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportCancelledReading", for: self)
        let run = Self.makeRun(vault: vault, delivered: DeliveredFiles())
        let importTask = Task.detached {
            while !Task.isCancelled { await Task.yield() }
            return await Self.run(run, sources: [Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip")], into: .root)
        }
        importTask.cancel()
        let (summary, _) = await importTask.value
        XCTAssertTrue(summary.wasCancelled)
        XCTAssertNil(summary.failureMessage)
        XCTAssertNil(summary.folder)
        XCTAssertFalse(vault.fileExists(at: "Notion"))
        XCTAssertEqual(NoteAppImportWording.details(of: summary), ["The import was stopped. Nothing in the vault was changed."])
    }

    func testAPartOfALargeExportAloneImportsItsPagesAndReportsTheLinkToAPageItLacks() async throws {
        let vault = try TemporaryVault.make(prefix: "NotionImportPartAlone", for: self)
        let delivered = DeliveredFiles()
        let (summary, _) = await Self.run(Self.makeRun(vault: vault, delivered: delivered),
                                          sources: [Self.madeUpExports.appendingPathComponent("made-up-export-Part-2.zip")], into: .root)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.noteCount, 2)
        XCTAssertTrue(vault.fileExists(at: "Notion/Semester/Algebra.md") || vault.fileExists(at: "Notion/Algebra.md"))
        XCTAssertGreaterThan(summary.findingCount, 0, "The link to Semester, which this part lacks, is reported.")
    }

    func testTheSummaryWordingSaysWhatWasWrittenAndWhatTheReportLists() throws {
        var summary = NoteAppImportSummary(folder: try VaultPath("Notion"), reportPath: try VaultPath("Notion/Notion import report.md"),
                                          noteCount: 12, baseCount: 1, attachmentCount: 0, findingCount: 3)
        XCTAssertEqual(NoteAppImportWording.title(of: summary), "Import Finished")
        XCTAssertEqual(NoteAppImportWording.headline(of: summary), "Imported 12 notes and 1 base into “Notion”.")
        XCTAssertEqual(NoteAppImportWording.details(of: summary), ["The report lists 3 things that were simplified or left out."])
        summary.wasCancelled = true
        XCTAssertEqual(NoteAppImportWording.title(of: summary), "Import Stopped")
        XCTAssertEqual(NoteAppImportWording.details(of: summary).count, 2)
        summary.wasCancelled = false
        summary.stoppedBecause = "Notion could not be reached."
        XCTAssertEqual(NoteAppImportWording.title(of: summary), "Import Stopped", "an import that ended early did not finish")
        let stoppedAtOnce = NoteAppImportSummary(wasCancelled: true)
        XCTAssertEqual(NoteAppImportWording.headline(of: stoppedAtOnce), "Nothing was imported.")
        XCTAssertEqual(NoteAppImportWording.details(of: stoppedAtOnce), ["The import was stopped. Nothing in the vault was changed."])
        let failedHalfway = NoteAppImportSummary(folder: try VaultPath("Notion"), failureMessage: NoteAppImportRun.failureMessage(for: CocoaError(.fileWriteOutOfSpace)),
                                                writtenFileCount: 12)
        XCTAssertEqual(NoteAppImportWording.details(of: failedHalfway), ["What was written before stays in the vault: 12 files."])
        XCTAssertFalse(NoteAppImportWording.headline(of: failedHalfway).contains("Domain"), NoteAppImportWording.headline(of: failedHalfway))
        XCTAssertEqual(NoteAppImportWording.progressDetail(NoteAppImportProgress(finishedPageCount: 3, pageCount: 40, app: .notion)), "3 of 40 pages")
        XCTAssertEqual(NoteAppImportWording.progressDetail(NoteAppImportProgress()), "Reading the export…")
    }
}
