/**
 * File: MessageAlertTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: How a message is split into an alert's title and text: at its first sentence's end, never inside a name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteUI

@MainActor
final class MessageAlertTests: XCTestCase {
    func testTheFirstSentenceIsTheTitle() {
        assertParts(of: "“Lecture.md” could not be saved. Check the disk.",
                    title: "“Lecture.md” could not be saved.", detail: "Check the disk.")
        assertParts(of: "  Nothing was copied.  ", title: "Nothing was copied.", detail: "")
        assertParts(of: "", title: "", detail: "")
    }

    func testANumberedOrTitledNameIsNotCutInTheTitle() {
        assertParts(of: "“1. Introduction.md” could not be put back from the trash. It is still there.",
                    title: "“1. Introduction.md” could not be put back from the trash.", detail: "It is still there.")
        assertParts(of: "“What is a cache? Part 2.md” is not UTF-8 text", title: "“What is a cache? Part 2.md” is not UTF-8 text", detail: "")
        assertParts(of: "Graphite could not read “Dr. Smith.pdf”, so it was not imported.",
                    title: "Graphite could not read “Dr. Smith.pdf”, so it was not imported.", detail: "")
    }

    func testAQuotationMarkLeftOpenDoesNotTakeTheWholeMessage() {
        assertParts(of: "“The “odd name.md” could not be saved. Check the disk.",
                    title: "“The “odd name.md” could not be saved.", detail: "Check the disk.")
    }

    func testAListBelowTheFirstLineIsTheText() {
        assertParts(of: "“status” was not renamed in 2 notes:\n1. Plan\n2. Report",
                    title: "“status” was not renamed in 2 notes:", detail: "1. Plan\n2. Report")
    }

    private func assertParts(of message: String, title: String, detail: String, file: StaticString = #filePath, line: UInt = #line) {
        let parts = MessageAlert.parts(of: message)
        XCTAssertEqual(parts.title, title, file: file, line: line)
        XCTAssertEqual(parts.detail, detail, file: file, line: line)
    }
}
