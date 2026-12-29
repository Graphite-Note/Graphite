/**
 * File: NoteFileLinkTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: The files a note names, embedded or linked, in reading order and each once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteFileLinkTests: XCTestCase {
    func testLinksAndEmbedsComeOnceInReadingOrderWithoutCommentsAndWebAddresses() {
        let text = """
        ---
        cover: "[[cover.png]]"
        ---
        ![[first.jpg|200]] and [[Bern#Old Town]], [the fifth](attachments/fifth%20photo.png).
        %% [[hidden.png]] %% [web](https://example.com/photo.png) again [[first.jpg]] and `[[code.png]]`.
        """
        let links = NoteFileLink.links(inNoteText: text)
        XCTAssertEqual(links.map(\.target), ["cover.png", "first.jpg", "Bern", "attachments/fifth%20photo.png"])
        XCTAssertEqual(links.map(\.isPicture), [true, true, false, true])
        XCTAssertEqual(links.last?.isWiki, false)
    }
}
