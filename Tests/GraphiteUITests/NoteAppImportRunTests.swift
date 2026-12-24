/**
 * File: NoteAppImportRunTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Imports of made-up exports of Evernote, Google Keep, Bear, Logseq and OneNote and of CSV files into a vault: the
 *              folder each goes into, what is written, files no importer knows, and the app told from the files.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteFixtures
import GraphiteTestSupport
import NoteAppImport
import SQLite3
@testable import GraphiteUI

/// An import run as Import from Another App runs it, on a temporary vault: the files tell whose export they are, the
/// notes go into a new folder named after that app, and nothing is written for files no importer knows.
final class NoteAppImportRunTests: XCTestCase {
    /// The import of `files`, the ones named in `picked` chosen as `app`'s export, into the top of `vault`.
    private func importing(_ files: [String: String], picked: [String], as app: ImportableNoteApp, into vault: TemporaryVault) async throws -> (NoteAppImportSummary, [NoteAppImportProgress]) {
        let exportFolder = try TemporaryVault.make(prefix: "NoteAppExport", files: files, for: self)
        return await importing(picked.map { path in exportFolder.location(of: path) }, as: app, into: vault)
    }

    /// The import of the chosen files or folders at `sources` as `app`'s export, into the top of `vault`.
    private func importing(_ sources: [URL], as app: ImportableNoteApp, into vault: TemporaryVault) async -> (NoteAppImportSummary, [NoteAppImportProgress]) {
        let run = NoteAppImportRun(store: VaultStore(root: vault.root), pause: NoteAppImportPause(), filesDidChange: { _ in },
                                   importDate: Date(timeIntervalSince1970: 1_764_115_200), calendar: Calendar(identifier: .gregorian))
        let (progressUpdates, continuation) = AsyncStream.makeStream(of: NoteAppImportProgress.self)
        let summary = await run.run(sources: sources, from: app, into: .root, progress: continuation)
        continuation.finish()
        var updates: [NoteAppImportProgress] = []
        for await update in progressUpdates { updates.append(update) }
        return (summary, updates)
    }

    private static func notebook(_ title: String, _ text: String) -> String {
        "<en-export><note><title>\(title)</title><content><![CDATA[<en-note><div>\(text)</div></en-note>]]></content></note></en-export>"
    }

    func testEvernoteNotebooksGoIntoAFreeEvernoteFolderWithAReport() async throws {
        let vault = try TemporaryVault.make(prefix: "EvernoteImport", files: ["Evernote/Kept.md": "already here"], for: self)
        let (summary, updates) = try await importing(["Garden.enex": Self.notebook("Seeds", "Beans in May"), "Recipes.enex": Self.notebook("Soup", "Leeks")],
                                                     picked: ["Garden.enex", "Recipes.enex"], as: .evernote, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "Evernote 1")
        XCTAssertEqual(summary.noteCount, 2)
        XCTAssertTrue(try vault.readText(at: "Evernote 1/Garden/Seeds.md").contains("Beans in May"))
        XCTAssertTrue(try vault.readText(at: "Evernote 1/Recipes/Soup.md").contains("Leeks"))
        XCTAssertEqual(try vault.readText(at: "Evernote/Kept.md"), "already here")
        XCTAssertEqual(summary.reportPath?.rawValue, "Evernote 1/Evernote import report.md")
        XCTAssertEqual(updates.last, NoteAppImportProgress(finishedPageCount: 2, pageCount: 2, app: .evernote))
    }

    func testTheFilesTellTheAppWhateverWasChosen() async throws {
        let vault = try TemporaryVault.make(prefix: "KeepImport", for: self)
        let (summary, _) = try await importing(["Takeout/Keep/Shopping.json": #"{"title":"Shopping","textContent":"Milk","isTrashed":false}"#],
                                               picked: ["Takeout"], as: .notion, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "Google Keep")
        XCTAssertTrue(try vault.readText(at: "Google Keep/Shopping.md").contains("Milk"))
    }

    func testALogseqGraphIsReadFromItsFolder() async throws {
        let vault = try TemporaryVault.make(prefix: "LogseqImport", for: self)
        let (summary, _) = try await importing(["graph/logseq/config.edn": "{}", "graph/pages/Trip.md": "- Pack the tent"],
                                               picked: ["graph"], as: .logseq, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertTrue(try vault.readText(at: "Logseq/Trip.md").contains("Pack the tent"))
    }

    func testATextBundleIsBearsUnlessItWasChosenAsAFile() async throws {
        let bundle = ["Lake trip.textbundle/text.md": "# Lake trip\n\nBring the map", "Lake trip.textbundle/info.json": #"{"version":2}"#]
        for (app, folder) in [(ImportableNoteApp.bear, "Bear"), (.files, "Imported Files")] {
            let vault = try TemporaryVault.make(prefix: "TextBundleImport", for: self)
            let (summary, _) = try await importing(bundle, picked: ["Lake trip.textbundle"], as: app, into: vault)
            XCTAssertNil(summary.failureMessage)
            XCTAssertTrue(try vault.readText(at: "\(folder)/Lake trip.md").contains("Bring the map"))
        }
    }

    func testACSVFileBecomesABaseWithANoteForEachRow() async throws {
        let vault = try TemporaryVault.make(prefix: "CSVImport", for: self)
        let (summary, _) = try await importing(["Books.csv": "Title,Pages\nEmma,474\nPersuasion,249\n"], picked: ["Books.csv"], as: .files, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.noteCount, 2)
        XCTAssertEqual(summary.baseCount, 1)
        XCTAssertTrue(try vault.readText(at: "Imported Files/Books.base").contains("Imported Files/Books"))
    }

    func testAppleNotesLibraryIsReadFromItsFolderWhichStaysAsItWas() async throws {
        let library = try TemporaryVault.make(prefix: "AppleNotesLibrary", for: self)
        let databaseLocation = library.location(of: "NoteStore.sqlite")
        // The text "Lake trip", in the title's style, and "Bring the map", as Notes keeps a note's text.
        let text = "1f8b08000000000000ff135297521512f749cc4e552829ca2ce0722acacc4b5728c94855c84d2cd062e3e01262e260d062e2e005005c13e9e229000000"
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(databaseLocation.path, &database), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(database, """
            CREATE TABLE Z_PRIMARYKEY (Z_ENT INTEGER PRIMARY KEY, Z_NAME VARCHAR, Z_SUPER INTEGER, Z_MAX INTEGER);
            CREATE TABLE ZICCLOUDSYNCINGOBJECT (Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, ZFOLDER INTEGER, ZIDENTIFIER VARCHAR, ZTITLE1 VARCHAR, ZTITLE2 VARCHAR);
            CREATE TABLE ZICNOTEDATA (Z_PK INTEGER PRIMARY KEY, ZNOTE INTEGER, ZDATA BLOB);
            INSERT INTO Z_PRIMARYKEY VALUES (12, 'ICNote', 0, 1), (15, 'ICFolder', 0, 1);
            INSERT INTO ZICCLOUDSYNCINGOBJECT VALUES (1, 15, NULL, 'F1', NULL, 'Outings'), (2, 12, 1, 'N1', 'Lake trip', NULL);
            INSERT INTO ZICNOTEDATA VALUES (1, 2, X'\(text)');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
        let before = try Data(contentsOf: databaseLocation)
        let vault = try TemporaryVault.make(prefix: "AppleNotesImport", for: self)
        let (summary, _) = await importing([library.root], as: .appleNotes, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "Apple Notes")
        XCTAssertEqual(summary.noteCount, 1)
        XCTAssertTrue(try vault.readText(at: "Apple Notes/Outings/Lake trip.md").contains("Bring the map"))
        XCTAssertEqual(try Data(contentsOf: databaseLocation), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: library.root.path), ["NoteStore.sqlite"])
    }

    func testAOneNoteSectionIsReadWhereItLiesAndStaysAsItWas() async throws {
        // A made-up section, written by the Importer's tests after Microsoft's description of the format, with a page
        // "Lake trip" of two lines, the second with a check box.
        let fixture = FixtureFolders.repositoryRoot.appendingPathComponent("Tests/Fixtures/OneNote/Outings.one.base64")
        let section = try XCTUnwrap(Data(base64Encoded: Data(contentsOf: fixture), options: .ignoreUnknownCharacters))
        let notebook = try TemporaryVault.make(prefix: "OneNoteNotebook", for: self)
        let sectionLocation = notebook.location(of: "Outings.one")
        try section.write(to: sectionLocation)
        let vault = try TemporaryVault.make(prefix: "OneNoteImport", for: self)
        // Chosen as another app's, it is still told from its first bytes.
        let (summary, _) = await importing([sectionLocation], as: .evernote, into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "OneNote")
        XCTAssertEqual(summary.noteCount, 1)
        let note = try vault.readText(at: "OneNote/Outings/Lake trip.md")
        XCTAssertTrue(note.contains("Bring the map"))
        XCTAssertTrue(note.contains("- [ ] Pack the tent"))
        XCTAssertEqual(try Data(contentsOf: sectionLocation), section)
    }

    func testFilesNoImporterKnowsEndInAMessageAndWriteNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "UnknownImport", for: self)
        let (summary, _) = try await importing(["settings.json": #"{"a":1}"#], picked: ["settings.json"], as: .evernote, into: vault)
        XCTAssertEqual(summary.failureMessage, AppImportError.notRecognised.description)
        XCTAssertNil(summary.folder)
        XCTAssertFalse(vault.fileExists(at: "Evernote"))
    }

    func testAnExportChosenAsNotionsWhoseFilesTellNothingIsNotionsToRefuse() {
        XCTAssertEqual(NoteAppExportFiles.format(recognised: nil, chosenApp: .notion), .notion)
        XCTAssertEqual(NoteAppExportFiles.format(recognised: .html, chosenApp: .notion), .notion)
        XCTAssertEqual(NoteAppExportFiles.format(recognised: .html, chosenApp: .files), .html)
        XCTAssertEqual(NoteAppExportFiles.format(recognised: .evernote, chosenApp: .notion), .evernote)
        XCTAssertNil(NoteAppExportFiles.format(recognised: nil, chosenApp: .bear))
    }

    func testTheWordsNameTheAppAndCountNotionsPagesAndOtherAppsNotes() throws {
        XCTAssertEqual(NoteAppImportWording.progressTitle(of: .evernote, isPaused: false, isCancelling: false), "Importing from Evernote")
        XCTAssertEqual(NoteAppImportWording.progressTitle(of: nil, isPaused: false, isCancelling: false), "Importing")
        XCTAssertEqual(NoteAppImportWording.progressDetail(NoteAppImportProgress(finishedPageCount: 3, pageCount: 40, app: .notion)), "3 of 40 pages")
        XCTAssertEqual(NoteAppImportWording.progressDetail(NoteAppImportProgress(finishedPageCount: 3, pageCount: 40, app: .googleKeep)), "3 of 40 notes")
        XCTAssertEqual(NoteAppImportWording.destinationDescription(of: try VaultPath("Archive"), app: .bear), "A new folder “Bear” in “Archive”")
        for app in ImportableNoteApp.allCases { XCTAssertFalse(app.exportSteps.isEmpty, app.name) }
    }
}
