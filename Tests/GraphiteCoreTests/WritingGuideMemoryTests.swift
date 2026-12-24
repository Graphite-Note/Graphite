/**
 * File: WritingGuideMemoryTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The writing guides of a vault's PDFs, each PDF's its own, following files that move and bounded in number.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class WritingGuideMemoryTests: XCTestCase {
    private func path(_ rawPath: String) throws -> VaultPath { try VaultPath(rawPath) }
    private let ruled = WritingGuides(pattern: .ruled, spacing: .narrow)

    func testEachPDFHasItsOwnGuidesAndNoneUntilSomeAreChosen() throws {
        var memory = WritingGuideMemory()
        memory.choose(ruled, for: try path("Notebook.pdf"))
        XCTAssertEqual(memory.guides(of: try path("Notebook.pdf")), ruled)
        XCTAssertEqual(memory.guides(of: try path("Slides.pdf")), .plain)
        memory.choose(.plain, for: try path("Notebook.pdf"))
        XCTAssertEqual(memory.guides(of: try path("Notebook.pdf")), .plain)
        XCTAssertEqual(memory.documentCount, 0, "Nothing is kept for a PDF without guides.")
    }

    func testTheGuidesFollowRenamedFilesAndFoldersAndGoWithDeletedOnes() throws {
        var memory = WritingGuideMemory()
        memory.choose(ruled, for: try path("Courses/Week 1/Notebook.pdf"))
        memory.followMove(from: try path("Courses"), to: try path("Archive/Courses"))
        XCTAssertEqual(memory.guides(of: try path("Archive/Courses/Week 1/Notebook.pdf")), ruled)
        XCTAssertEqual(memory.guides(of: try path("Courses/Week 1/Notebook.pdf")), .plain)
        memory.forget(inside: try path("Archive"))
        XCTAssertEqual(memory.documentCount, 0)
    }

    func testThoseChosenLongestAgoMakeWayBeyondTheBound() throws {
        var memory = WritingGuideMemory()
        for index in 0...WritingGuideMemory.maximumDocumentCount {
            memory.choose(ruled, for: try path("Notebook \(index).pdf"))
        }
        XCTAssertEqual(memory.documentCount, WritingGuideMemory.maximumDocumentCount)
        XCTAssertEqual(memory.guides(of: try path("Notebook 0.pdf")), .plain)
        XCTAssertEqual(memory.guides(of: try path("Notebook 1.pdf")), ruled)
    }

    /// Stored by one build and read by the next.
    func testTheStoredFormatIsReadAgain() throws {
        let stored = #"{"guidesByPath":{"Notebook.pdf":{"guides":{"pattern":"ruled","spacing":"narrow"},"choiceNumber":3}}}"#
        let memory = try JSONDecoder().decode(WritingGuideMemory.self, from: Data(stored.utf8))
        XCTAssertEqual(memory.guides(of: try path("Notebook.pdf")), ruled)
        XCTAssertEqual(try JSONDecoder().decode(WritingGuideMemory.self, from: try JSONEncoder().encode(memory)), memory)
    }
}
