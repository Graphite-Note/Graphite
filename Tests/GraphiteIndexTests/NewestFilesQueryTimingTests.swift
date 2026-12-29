/**
 * File: NewestFilesQueryTimingTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The vault's pictures come newest first, a page at a time without one twice or missing, and quickly in a vault
 *              of 30,000 files and 6,000 pictures.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class NewestFilesQueryTimingTests: XCTestCase {
    private static let pictureExtensions = DocumentKind.imageFileExtensions
    /// A page is read as the grid scrolls: longer than a few frames, and its cells would come late.
    private static let pageBudgetSeconds = 0.05

    private func makeIndex(_ files: [IndexedFile]) async throws -> VaultIndex {
        let directory = try TemporaryVault.make(prefix: "NewestFiles", for: self).root
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        for start in stride(from: 0, to: files.count, by: 2_000) {
            try await index.update(Array(files[start..<min(start + 2_000, files.count)]), generation: "newest")
        }
        return index
    }

    private func file(_ path: String, secondsAgo: Double) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: 1_800_000_000 - secondsAgo), markdown: nil)
    }

    func testPicturesComeNewestFirstAndThoseOfOneTimeByTheirPath() async throws {
        let index = try await makeIndex([
            file("old.png", secondsAgo: 900), file("Trips/b.JPG", secondsAgo: 5), file("Trips/a.jpg", secondsAgo: 5), file("new.heic", secondsAgo: 1),
            file("Note.md", secondsAgo: 0), file("paper.pdf", secondsAgo: 0), file("not a png", secondsAgo: 0),
        ])
        let page = try await index.newestFiles(withExtensions: Self.pictureExtensions, limit: 10)
        XCTAssertEqual(page.files.map(\.rawValue), ["new.heic", "Trips/a.jpg", "Trips/b.JPG", "old.png"])
        XCTAssertNil(page.end, "No file comes after them.")
        let first = try await index.newestFiles(withExtensions: Self.pictureExtensions, limit: 2)
        let second = try await index.newestFiles(withExtensions: Self.pictureExtensions, after: try XCTUnwrap(first.end), limit: 2)
        XCTAssertEqual((first.files + second.files).map(\.rawValue), page.files.map(\.rawValue), "A page ends between two files of one time.")
        XCTAssertNil(second.end)
    }

    func testAPageAnswersWithinTheBudgetAmong30000FilesAnd6000Pictures() async throws {
        var files: [IndexedFile] = []
        for number in 0..<30_000 {
            let path = number % 5 == 0 ? "Attachments/IMG_\(number).jpg" : "Course \(number % 40)/Note \(number).md"
            files.append(try file(path, secondsAgo: Double((number * 7_919) % 30_000 / 3))) // Several of one time.
        }
        let index = try await makeIndex(files)
        var seen: [VaultPath] = [], end: NewestFilesPage.End?
        var slowest = 0.0
        repeat {
            let start = ContinuousClock.now
            let page = try await index.newestFiles(withExtensions: Self.pictureExtensions, after: end, limit: 120)
            let elapsed = ContinuousClock.now - start
            slowest = max(slowest, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
            seen += page.files
            end = page.end
        } while end != nil
        print("Newest pictures timing: the slowest of \(seen.count / 120) pages took \(slowest) s")
        XCTAssertEqual(seen.count, 6_000)
        XCTAssertEqual(Set(seen).count, 6_000, "No picture comes twice, and none is missing.")
        // On a shared runner the time is printed, not checked.
        SharedRunner.assertWithinTimingBudget(slowest, isLessThan: Self.pageBudgetSeconds, "A page of the vault's newest pictures")
    }
}
