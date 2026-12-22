/**
 * File: VaultPathNamePartsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A path's extension, its name without one, and whether it is hidden: read from the path's bytes for plain
 *              names, and the same as Foundation tells for every name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class VaultPathNamePartsTests: XCTestCase {
    /// The parts as Foundation and the path's components tell them, which the quick ways must repeat.
    private func assertPartsMatchFoundation(_ path: VaultPath, file: StaticString = #filePath, line: UInt = #line) {
        let name = path.name as NSString
        XCTAssertEqual(path.fileExtension, name.pathExtension.lowercased(), "Extension of \(path.rawValue.debugDescription)", file: file, line: line)
        XCTAssertEqual(path.stem, name.deletingPathExtension, "Stem of \(path.rawValue.debugDescription)", file: file, line: line)
        let isHidden = VaultPath.components(of: path.rawValue).contains { component in component.hasPrefix(".") }
        XCTAssertEqual(path.isHidden, isHidden, "Whether \(path.rawValue.debugDescription) is hidden", file: file, line: line)
    }

    func testPlainNamesAndNamesWithUnusualDots() throws {
        let names = ["Note.md", "Note.MD", "Note", ".md", ".hidden.md", "a..md", "...md", "..md", "a.", "a. md", "a.m d", "a .md", "archive.tar.gz", "1.2", "Été.md", "a.é",
                     "e\u{301}.md", "a.\u{301}md", "a.md\u{301}", ".\u{301}a.md", "a.ｍｄ", "~a.md", "~.md", "a\\b.md", "a:b.md", " .md", "👩‍👩‍👧.md", "a.m_d", "a.m-d", "md", "0"]
        for name in names {
            for folder in ["", "Folder/", "Folder.md/", ".obsidian/", "A/.trash/", "A/b.c/", "Été/"] { assertPartsMatchFoundation(try VaultPath(folder + name)) }
        }
        assertPartsMatchFoundation(.root)
        XCTAssertEqual(try VaultPath("Folder.md/Note").fileExtension, "", "A dot in a folder's name starts no extension.")
    }

    func testRandomNames() throws {
        var generator = SplitMix(state: 20_261_222)
        let pieces = [".", ".", "/", "a", "Z", "9", " ", "md", "é", "\u{301}", "~", "-", "日"]
        for _ in 0..<20_000 {
            let text = (0..<Int.random(in: 1...7, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
            guard let path = try? VaultPath(text) else { continue } // No path of a vault: nothing to compare.
            assertPartsMatchFoundation(path)
        }
    }

    /// The same names at every run, so a failure can be repeated.
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
