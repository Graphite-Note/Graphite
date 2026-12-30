/**
 * File: CanvasFilePickerTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The files a canvas offers for a new card (`CanvasFilePicker`) are of the kind asked for, whatever else
 *              matches the words typed, and none is said to be missing before it was looked for (`CanvasFileSearch`).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

final class CanvasFilePickerTests: XCTestCase {
    /// With 200 notes that match the words better, Add Media from Vault said there were no results.
    func testMediaIsFoundAmongManyNotesThatMatchBetter() async throws {
        let folder = try TemporaryVault.make(prefix: "CanvasFilePicker", for: self).root
        let index = try VaultIndex(databaseURL: folder.appendingPathComponent("index.sqlite"))
        var files = try (1...250).map { number in try file("Notes/course \(number).md", markdown: "x") }
        let mediaPaths = ["Media/a course film.mp4", "Media/a course handout.pdf", "Media/a course scan.PNG", "Media/a course talk.m4a"]
        files += try mediaPaths.map { path in try file(path) }
        files.append(try file("Notes/Syllabus.md", markdown: "---\naliases: [Handbook]\n---\n"))
        files.append(try file("Media/course.zip"))
        try await index.update(files, generation: "test")

        let media = try await CanvasFilePicker.Kind.media.files(matching: "course", in: index)
        XCTAssertEqual(media.map(\.rawValue).sorted(), mediaPaths)
        let notes = try await CanvasFilePicker.Kind.note.files(matching: "handbook", in: index)
        XCTAssertEqual(notes.map(\.rawValue), ["Notes/Syllabus.md"], "A note is still found by its alias.")
    }

    /// The other way around: with 200 pictures that match the words better, Add Note missed notes, by name and by alias.
    func testNotesAreFoundAmongManyPicturesThatMatchBetter() async throws {
        let folder = try TemporaryVault.make(prefix: "CanvasFilePicker", for: self).root
        let index = try VaultIndex(databaseURL: folder.appendingPathComponent("index.sqlite"))
        var files = try (1...250).map { number in try file("Media/course \(number).png") }
        files.append(try file("Notes/a scanned coursebook, outlined in rather serious extent.md", markdown: "x"))
        files.append(try file("Notes/c o u r s e.md", markdown: "x"))
        files.append(try file("Notes/Syllabus.md", markdown: "---\naliases: [\"c o u r s e plan\"]\n---\n"))
        try await index.update(files, generation: "test")

        let notes = try await CanvasFilePicker.Kind.note.files(matching: "course", in: index)
        XCTAssertEqual(notes.map(\.rawValue).sorted(), [
            "Notes/Syllabus.md", "Notes/a scanned coursebook, outlined in rather serious extent.md", "Notes/c o u r s e.md",
        ])
    }

    /// With no recent file of the kind, the first letter said there were no results until the index had answered.
    @MainActor func testTheFirstLetterNeverSaysThatAnExistingFileIsMissing() async throws {
        let folder = try TemporaryVault.make(prefix: "CanvasFilePicker", for: self).root
        let index = try VaultIndex(databaseURL: folder.appendingPathComponent("index.sqlite"))
        try await index.update([file("Notes/Course.md", markdown: "x")], generation: "test")
        let search = CanvasFileSearch()
        search.showRecentFiles([])
        XCTAssertNil(search.wordsWithoutAnyFile, "Nothing was looked for yet.")

        try await search.look(for: "c") { words in
            XCTAssertNil(search.wordsWithoutAnyFile, "The search has not answered yet.")
            return try await CanvasFilePicker.Kind.note.files(matching: words, in: index)
        }
        XCTAssertEqual(search.paths.map(\.rawValue), ["Notes/Course.md"])
        XCTAssertNil(search.wordsWithoutAnyFile)

        try await search.look(for: "cz") { words in
            XCTAssertEqual(search.paths.map(\.rawValue), ["Notes/Course.md"], "The list stays until the answer is there.")
            return try await CanvasFilePicker.Kind.note.files(matching: words, in: index)
        }
        XCTAssertEqual(search.wordsWithoutAnyFile, "cz", "A name nobody has is said to be missing, once it was looked for.")
        search.showRecentFiles([])
        XCTAssertNil(search.wordsWithoutAnyFile, "An emptied field has no words to be missing.")
    }

    @MainActor func testALateAnswerForOlderWordsDoesNotReplaceTheNewerOne() async throws {
        let search = CanvasFileSearch()
        let older = try VaultPath("Notes/Older.md"), newer = try VaultPath("Notes/Newer.md")
        try await search.look(for: "o") { _ in
            // The next letter is typed and answered while the first answer is still on its way.
            try await search.look(for: "on") { _ in [newer] }
            return [older]
        }
        XCTAssertEqual(search.paths, [newer])
        XCTAssertEqual(search.answeredWords, "on")

        try await search.look(for: "x") { _ in
            search.showRecentFiles([older])
            return []
        }
        XCTAssertEqual(search.paths, [older], "The recent files of an emptied field stay.")
        XCTAssertNil(search.wordsWithoutAnyFile)
    }

    @MainActor func testASearchThatFailsSaysNothingIsMissing() async throws {
        struct UnreadableIndex: Error {}
        let search = CanvasFileSearch()
        do {
            try await search.look(for: "c") { _ in throw UnreadableIndex() }
            XCTFail("The failure is reported by the picker.")
        } catch is UnreadableIndex {}
        XCTAssertNil(search.wordsWithoutAnyFile)
        XCTAssertTrue(search.paths.isEmpty)
    }

    private func file(_ path: String, markdown: String? = nil) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: 100), markdown: markdown)
    }
}
