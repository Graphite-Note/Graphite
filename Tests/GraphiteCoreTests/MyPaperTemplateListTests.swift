/**
 * File: MyPaperTemplateListTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Reading which paper templates My Templates hid, before they move into the Templates folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MyPaperTemplateListTests: XCTestCase {
    private func list(_ json: String) throws -> MyPaperTemplateList {
        try MyPaperTemplateList(configurationData: Data(json.utf8))
    }

    func testTheHiddenTemplatesAreRead() throws {
        XCTAssertEqual(try list(#"{"order": ["A.pdf", "B.pdf"], "hidden": ["B.pdf", 7, null, ""]}"#).hiddenFileNames, ["B.pdf"])
    }

    func testNoFileOrAnEmptyOneHidesNothing() throws {
        XCTAssertEqual(try MyPaperTemplateList(configurationData: nil), MyPaperTemplateList())
        XCTAssertEqual(try MyPaperTemplateList(configurationData: Data()), MyPaperTemplateList())
        XCTAssertTrue(try list(#"{"order": ["A.pdf"]}"#).hiddenFileNames.isEmpty)
    }

    func testAFileThatIsNotThisFormatIsRefused() {
        XCTAssertThrowsError(try list("not json")) { error in XCTAssertEqual(error as? MyPaperTemplateListError, .notAJSONObject) }
        XCTAssertThrowsError(try list("[1, 2]")) { error in XCTAssertEqual(error as? MyPaperTemplateListError, .notAJSONObject) }
        XCTAssertThrowsError(try list(#"{"hidden": "A.pdf"}"#)) { error in XCTAssertEqual(error as? MyPaperTemplateListError, .fieldNotAnArray("hidden")) }
    }
}
