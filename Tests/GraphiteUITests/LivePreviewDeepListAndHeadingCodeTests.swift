/**
 * File: LivePreviewDeepListAndHeadingCodeTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: Live Preview sets in a list of many levels all the way, writes code and formulas in a heading as large as the
 *              heading, and comments fainter than the text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LivePreviewDeepListAndHeadingCodeTests: XCTestCase {
    private func styled(_ text: String, mode: EditingMode = .livePreview, drawsConcealedReplacements: Bool = false) -> NSTextStorage {
        let textStorage = NSTextStorage(string: text)
        MarkdownTextStyler(configuration: EditorConfiguration(mode: mode), accentColor: .systemBlue, drawsConcealedReplacements: drawsConcealedReplacements)
            .applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
        return textStorage
    }

    private func value<Value>(_ key: NSAttributedString.Key, at word: String, of textStorage: NSTextStorage) throws -> Value {
        let location = (textStorage.string as NSString).range(of: word).location
        XCTAssertNotEqual(location, NSNotFound, word)
        return try XCTUnwrap(textStorage.attribute(key, at: location, effectiveRange: nil) as? Value, word)
    }

    /// A paragraph has twelve tab stops unless told otherwise: the thirteenth tab began a new line at the left.
    func testEveryTabOfAListOfManyLevelsSetsItIn() {
        func indentation(ofTabs tabCount: Int) -> CGFloat {
            styled(String(repeating: "\t", count: tabCount) + "- item").attributedSubstring(from: NSRange(location: 0, length: tabCount)).size().width
        }
        let step = indentation(ofTabs: 2) - indentation(ofTabs: 1)
        XCTAssertEqual(step, 28, accuracy: 0.5)
        for tabCount in [12, 13, 14, 25] {
            XCTAssertEqual(indentation(ofTabs: tabCount), CGFloat(tabCount) * step, accuracy: 1, "\(tabCount) tabs")
        }
    }

    func testCodeAndAFormulaInAHeadingAreAsLargeAsTheHeading() throws {
        for mode in [EditingMode.livePreview, .source] {
            let textStorage = styled("body `plain` $y$\n\n# Title `code` $x$\n", mode: mode)
            let bodyFont: NSFont = try value(.font, at: "body", of: textStorage), plainCodeFont: NSFont = try value(.font, at: "plain", of: textStorage)
            let headingFont: NSFont = try value(.font, at: "Title", of: textStorage), codeFont: NSFont = try value(.font, at: "code", of: textStorage)
            let formulaFont: NSFont = try value(.font, at: "x$", of: textStorage)
            XCTAssertGreaterThan(headingFont.pointSize, bodyFont.pointSize * 1.2)
            XCTAssertEqual(codeFont.pointSize / headingFont.pointSize, plainCodeFont.pointSize / bodyFont.pointSize, accuracy: 0.01)
            XCTAssertEqual(formulaFont.pointSize, codeFont.pointSize, accuracy: 0.01)
            XCTAssertTrue(codeFont.isFixedPitch)
            XCTAssertTrue(codeFont.fontDescriptor.symbolicTraits.contains(.bold), "Code is as bold as the heading it is in.")
            XCTAssertFalse(plainCodeFont.fontDescriptor.symbolicTraits.contains(.bold))
        }
    }

    func testACommentIsFainterThanTheTextAndItsLinkKeepsItsColor() throws {
        let textStorage = styled("text %%hidden [[Note]] part%% after `50%% off` and rest\n")
        let textColor: NSColor = try value(.foregroundColor, at: "text", of: textStorage), commentColor: NSColor = try value(.foregroundColor, at: "hidden", of: textStorage)
        XCTAssertNotEqual(commentColor, textColor)
        for word in ["%%hidden", "part", "%% after"] {
            XCTAssertEqual(try value(.foregroundColor, at: word, of: textStorage) as NSColor, commentColor, word)
        }
        for word in ["after", "and", "rest"] {
            XCTAssertEqual(try value(.foregroundColor, at: word, of: textStorage) as NSColor, textColor, word)
        }
        XCTAssertNotEqual(try value(.foregroundColor, at: "Note", of: textStorage) as NSColor, commentColor)
    }
}
#endif
