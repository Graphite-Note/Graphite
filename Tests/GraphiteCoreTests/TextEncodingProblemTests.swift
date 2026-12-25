/**
 * File: TextEncodingProblemTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A file in UTF-16 is told as that, with and without its byte order mark, and no other file is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class TextEncodingProblemTests: XCTestCase {
    func testUTF16IsToldApartFromBytesThatAreNoText() throws {
        for encoding in [String.Encoding.utf16, .utf16LittleEndian, .utf16BigEndian] {
            let data = try XCTUnwrap("Notes of week 1\r\nCaf\u{E9}".data(using: encoding))
            XCTAssertTrue(TextEncodingProblem.isUTF16(data), "\(encoding)")
            XCTAssertEqual(TextEncodingProblem.description(of: data), "is text in UTF-16, and Graphite reads only UTF-8")
        }
        let otherFiles = [Data(), Data("Caf\u{E9}".utf8), Data([0x43, 0x61, 0x66, 0xE9]), Data("ab\0c".utf8), Data(count: 64),
                          Data([0xEF, 0xBB, 0xBF]) + Data("text".utf8)]
        for data in otherFiles { XCTAssertFalse(TextEncodingProblem.isUTF16(data), "\(Array(data))") }
        XCTAssertEqual(TextEncodingProblem.description(of: Data([0x43, 0xE9])), "is not UTF-8 text")
    }

    /// Nothing is converted: the canvas and the daily note stay as they are.
    func testACanvasAndADailyNoteInUTF16SayWhatTheyAre() async throws {
        let canvas = try XCTUnwrap(#"{"nodes":[]}"#.data(using: .utf16))
        XCTAssertThrowsError(try CanvasFile(data: canvas)) { error in XCTAssertEqual(error as? CanvasFileError, .isUTF16) }

        let vault = try TemporaryVault.make(prefix: "TextEncoding", for: self)
        let note = try VaultPath("Today.md"), bytes = try XCTUnwrap("Monday".data(using: .utf16))
        try bytes.write(to: vault.location(of: "Today.md"))
        do {
            _ = try await DailyNoteCapture.append("milk", to: VaultStore(root: vault.root), date: Date(timeIntervalSince1970: 0), dailyNotes: DailyNoteSettings(),
                                                  templates: TemplateSettings(), path: note)
            XCTFail("The note is not in UTF-8.")
        } catch {
            XCTAssertEqual((error as? any LocalizedError)?.errorDescription, "“Today.md” is text in UTF-16, and Graphite reads only UTF-8, so nothing was added to it.")
        }
        XCTAssertEqual(try Data(contentsOf: vault.location(of: "Today.md")), bytes)
    }
}
