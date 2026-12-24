/**
 * File: VaultStoreTemplateLibraryTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Listing the Templates folder of a vault, saving, renaming and moving templates in it, and the move of My
 *              Templates' paper out of `.obsidian/graphite-templates`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class VaultStoreTemplateLibraryTests: XCTestCase {
    private let pdfBytes = Data("%PDF-1.4 a page".utf8)

    private func makeStore(files: [String: String] = [:]) throws -> (VaultStore, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "TemplateLibrary", files: files, for: self)
        return (VaultStore(root: vault.root), vault)
    }

    private func exists(_ relativePath: String, in vault: TemporaryVault) -> Bool {
        FileManager.default.fileExists(atPath: vault.location(of: relativePath).path)
    }

    func testAVaultWithoutTheFolderHasAnEmptyLibrary() async throws {
        let (store, _) = try makeStore(files: ["Note.md": "text"])
        let folder = try await store.templateLibraryFolder()
        XCTAssertEqual(folder.rawValue, "Templates")
        let contents = try await store.templateLibrary(in: folder)
        XCTAssertTrue(contents.templates.isEmpty)
        XCTAssertFalse(contents.isIncomplete)
    }

    func testAFileThatHasTheFoldersNameIsAnEmptyLibraryAndALockedFolderAFailure() async throws {
        let (storeWithFile, _) = try makeStore(files: ["Templates": "text"])
        let contents = try await storeWithFile.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertTrue(contents.templates.isEmpty)

        let (store, vault) = try makeStore(files: ["Templates/Daily note.md": "# {{date}}"])
        let folder = vault.location(of: "Templates")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // So the vault can be removed.
        do {
            _ = try await store.templateLibrary(in: try VaultPath("Templates"))
            XCTFail("A locked folder read as an empty library.")
        } catch {}
    }

    /// Files put in the folder with Files, the Finder or Obsidian are listed by kind and group; hidden files are not.
    func testFilesPutInTheFolderByHandAreListed() async throws {
        let (store, _) = try makeStore(files: [
            "Templates/Daily note.md": "# {{date}}",
            "Templates/Courses/Lecture.md": "# {{title}}",
            "Templates/Covers/Linen.png": "png",
            "Templates/Covers/School/Maths.pdf": "pdf",
            "Templates/Paper/Cornell.pdf": "pdf",
            "Templates/Paper/Planners/Week.pdf": "pdf",
            "Templates/Paper/.Hidden.pdf": "pdf",
            "Templates/Paper/Read me.txt": "text",
            "Other/Not a template.pdf": "pdf",
        ])
        let contents = try await store.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertEqual(contents.templates(of: .note).map(\.path.rawValue), ["Templates/Daily note.md", "Templates/Courses/Lecture.md"])
        XCTAssertEqual(contents.templates(of: .cover).map(\.path.rawValue), ["Templates/Covers/Linen.png", "Templates/Covers/School/Maths.pdf"])
        XCTAssertEqual(contents.groups(of: .paper).map(\.name), ["", "Planners"])
        XCTAssertEqual(contents.groupNames[.cover], ["School"])
        XCTAssertEqual(contents.groupNames[.note], ["Courses"], "Covers and Paper are no note groups.")
    }

    func testObsidiansTemplatesFolderSettingIsTheLibrary() async throws {
        let (store, _) = try makeStore(files: [".obsidian/templates.json": #"{"folder": "Meta/Templates"}"#, "Meta/Templates/Paper/Grid.pdf": "pdf"])
        let folder = try await store.templateLibraryFolder()
        XCTAssertEqual(folder.rawValue, "Meta/Templates")
        let contents = try await store.templateLibrary(in: folder)
        XCTAssertEqual(contents.templates(of: .paper).map(\.name), ["Grid"])
    }

    func testFoldersDeeperThanTheBoundAreLeftOutAndSaidSo() async throws {
        let deepPath = (1...(TemplateLibraryContents.maximumFolderDepth + 2)).map { level in "Level \(level)" }.joined(separator: "/")
        let (store, _) = try makeStore(files: ["Templates/Paper/Top.pdf": "pdf", "Templates/Paper/\(deepPath)/Deep.pdf": "pdf"])
        let contents = try await store.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertEqual(contents.templates(of: .paper).map(\.name), ["Top"])
        XCTAssertTrue(contents.isIncomplete)
    }

    func testASymbolicLinkIsNotFollowed() async throws {
        let (store, vault) = try makeStore(files: ["Templates/Paper/Grid.pdf": "pdf", "Outside/Secret.pdf": "pdf"])
        try FileManager.default.createSymbolicLink(at: vault.location(of: "Templates/Paper/Linked"), withDestinationURL: vault.location(of: "Outside"))
        let contents = try await store.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertEqual(contents.templates.map(\.name), ["Grid"])
    }

    /// The first template saved names the folder in Obsidian's Templates settings, keeping the settings' other keys, so
    /// Obsidian's Insert Template lists the notes saved there.
    func testTheFirstSaveNamesTheFolderInObsidiansSettings() async throws {
        let (store, vault) = try makeStore(files: [".obsidian/templates.json": #"{"dateFormat": "DD.MM.YYYY"}"#])
        let saved = try await store.saveTemplate(Data("# {{title}}".utf8), kind: .note, group: "Courses", named: "Lab", fileExtension: "md")
        XCTAssertEqual(saved.rawValue, "Templates/Courses/Lab.md")
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: vault.location(of: ".obsidian/templates.json"))) as? [String: Any])
        XCTAssertEqual(settings["folder"] as? String, "Templates")
        XCTAssertEqual(settings["dateFormat"] as? String, "DD.MM.YYYY")
    }

    func testAFolderAlreadyNamedIsKept() async throws {
        let (store, vault) = try makeStore(files: [".obsidian/templates.json": #"{"folder": "Meta/Templates"}"#])
        let saved = try await store.saveTemplate(pdfBytes, kind: .cover, group: "", named: "Linen", fileExtension: "pdf")
        XCTAssertEqual(saved.rawValue, "Meta/Templates/Covers/Linen.pdf")
        XCTAssertEqual(try String(contentsOf: vault.location(of: ".obsidian/templates.json"), encoding: .utf8), #"{"folder": "Meta/Templates"}"#)
    }

    func testTheSameNameGetsAFreeNameAndAnUnusableOneIsRefused() async throws {
        let (store, _) = try makeStore()
        _ = try await store.saveTemplate(pdfBytes, kind: .paper, group: "", named: "Grid", fileExtension: "pdf")
        let second = try await store.saveTemplate(pdfBytes, kind: .paper, group: "", named: "Grid", fileExtension: "pdf")
        XCTAssertEqual(second.rawValue, "Templates/Paper/Grid 1.pdf")
        do {
            _ = try await store.saveTemplate(pdfBytes, kind: .paper, group: "", named: "a/b", fileExtension: "pdf")
            XCTFail("A name with a slash is refused.")
        } catch {}
    }

    func testAGroupIsAFolderOfItsKind() async throws {
        let (store, vault) = try makeStore()
        let group = try await store.createTemplateGroup(named: "Planners", kind: .paper)
        XCTAssertEqual(group, "Planners")
        XCTAssertTrue(exists("Templates/Paper/Planners", in: vault))
        let contents = try await store.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertEqual(contents.groupNames[.paper], ["Planners"])
    }

    func testRenamingAndMovingKeepTheFile() async throws {
        let (store, vault) = try makeStore(files: ["Templates/Paper/Grid.pdf": "pdf", "Templates/Paper/Planners/Grid.pdf": "other"])
        let template = TemplateLibraryEntry(path: try VaultPath("Templates/Paper/Grid.pdf"), kind: .paper, group: "")
        let renamed = try store.destination(ofRenaming: template, to: " Fine grid ")
        try await store.move(template.path, to: renamed)
        XCTAssertEqual(renamed.rawValue, "Templates/Paper/Fine grid.pdf")
        let folder = try VaultPath("Templates")
        let moved = try await store.destination(ofMoving: TemplateLibraryEntry(path: renamed, kind: .paper, group: ""), toGroup: "Planners", in: folder)
        try await store.move(renamed, to: moved)
        XCTAssertEqual(moved.rawValue, "Templates/Paper/Planners/Fine grid.pdf")
        XCTAssertEqual(try String(contentsOf: vault.location(of: moved.rawValue), encoding: .utf8), "pdf")
        let secondGrid = try await store.destination(ofMoving: TemplateLibraryEntry(path: try VaultPath("Templates/Paper/Grid.pdf"), kind: .paper, group: ""),
                                                     toGroup: "Planners", in: folder)
        XCTAssertEqual(secondGrid.rawValue, "Templates/Paper/Planners/Grid 1.pdf", "A move never replaces another template.")
        XCTAssertThrowsError(try store.destination(ofRenaming: template, to: "a/b"))
    }

    // MARK: My Templates

    /// My Templates' paper moves into `Templates/Paper`, the hidden ones into `Paper/Hidden`; the arrangement file and the
    /// empty folder go, and the folder is named in Obsidian's settings.
    func testMyTemplatesMoveIntoThePaperFolder() async throws {
        let (store, vault) = try makeStore(files: [
            ".obsidian/graphite-templates/Lecture grid.pdf": "grid",
            ".obsidian/graphite-templates/Old planner.pdf": "planner",
            ".obsidian/graphite-templates/templates.json": #"{"order": ["Old planner.pdf"], "hidden": ["Old planner.pdf"]}"#,
        ])
        let movedCount = try await store.moveLegacyPaperTemplatesIntoLibrary()
        XCTAssertEqual(movedCount, 2)
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Templates/Paper/Lecture grid.pdf"), encoding: .utf8), "grid")
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Templates/Paper/Hidden/Old planner.pdf"), encoding: .utf8), "planner")
        XCTAssertFalse(exists(".obsidian/graphite-templates", in: vault))
        XCTAssertTrue(try String(contentsOf: vault.location(of: ".obsidian/templates.json"), encoding: .utf8).contains("Templates"))
        let movedAgain = try await store.moveLegacyPaperTemplatesIntoLibrary()
        XCTAssertEqual(movedAgain, 0, "Nothing is left to move.")
    }

    /// Another device that moved the same template first left its copy: the same bytes are not copied twice, and a
    /// different file of the same name is kept under a free name.
    func testATemplateAlreadyMovedIsNotCopiedTwice() async throws {
        let (store, vault) = try makeStore(files: [
            ".obsidian/graphite-templates/Grid.pdf": "grid",
            ".obsidian/graphite-templates/Cornell.pdf": "mine",
            "Templates/Paper/Grid.pdf": "grid",
            "Templates/Paper/Cornell.pdf": "theirs",
        ])
        try await store.moveLegacyPaperTemplatesIntoLibrary()
        let contents = try await store.templateLibrary(in: try VaultPath("Templates"))
        XCTAssertEqual(contents.templates(of: .paper).map(\.name), ["Cornell", "Cornell 1", "Grid"])
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Templates/Paper/Cornell 1.pdf"), encoding: .utf8), "mine")
        XCTAssertFalse(exists(".obsidian/graphite-templates", in: vault))
    }

    /// An arrangement this build cannot read hides nothing and is left in place, with the folder that holds it.
    func testAnUnreadableArrangementIsLeftInPlace() async throws {
        let (store, vault) = try makeStore(files: [
            ".obsidian/graphite-templates/Grid.pdf": "grid",
            ".obsidian/graphite-templates/templates.json": "not json",
        ])
        try await store.moveLegacyPaperTemplatesIntoLibrary()
        XCTAssertTrue(exists("Templates/Paper/Grid.pdf", in: vault))
        XCTAssertTrue(exists(".obsidian/graphite-templates/templates.json", in: vault))
    }
}
