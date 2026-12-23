/**
 * File: HighlightColorDrawingTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A highlight written with a colour emoji after its `==` (`==🔴Important==`, #470) is drawn in that colour
 *              in Live Preview, with the emoji hidden with the `==` away from the cursor, and in the reading view without
 *              the emoji; the Format and context menus list the colours.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import Textual
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class HighlightColorDrawingTests: XCTestCase {
    private let note = "Plain ==🔴Important== and ==🟢Completed== and ==yellow== end\n"

    private func styled(_ note: String, revealedSelection: NSRange? = nil) -> NSTextStorage {
        let textStorage = NSTextStorage(string: note)
        let styler = MarkdownTextStyler(configuration: EditorConfiguration(mode: .livePreview), accentColor: .systemBlue)
        styler.applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true,
                           revealedMarkup: revealedSelection.map { selection in RevealedMarkup(selection: selection, in: note as NSString) }, concealedBlocks: [])
        return textStorage
    }

    private func background(at location: Int, in textStorage: NSTextStorage) -> NSColor? {
        textStorage.attribute(.backgroundColor, at: location, effectiveRange: nil) as? NSColor
    }

    /// A blue highlight was replaced by Graphite's yellow while Read Aloud marked words in blue, until 2026-12-22.
    func testAThemesBlueHighlightIsDrawnInItsOwnBlueWithItsOwnTextColour() throws {
        var light = ThemeModeTokens()
        light.highlightBackground = ThemeColor(red: 0.1, green: 0.3, blue: 0.9)
        light.highlightTextColor = ThemeColor(red: 1, green: 1, blue: 1)
        let theme = NoteThemeStyle(tokens: VaultThemeTokens(fingerprint: "test", themeName: "Test", light: light, dark: ThemeModeTokens()))
        var background: NSColor?
        var text: NSColor?
        try XCTUnwrap(NSAppearance(named: .aqua)).performAsCurrentDrawingAppearance {
            background = theme.highlightBackground?.usingColorSpace(.sRGB)
            text = theme.highlightTextColor?.usingColorSpace(.sRGB)
        }
        let drawnBackground = try XCTUnwrap(background), drawnText = try XCTUnwrap(text)
        XCTAssertGreaterThan(drawnBackground.blueComponent, drawnBackground.redComponent + 0.5, "The theme's blue, not Graphite's yellow.")
        XCTAssertGreaterThan(drawnText.redComponent, 0.95, "White on that blue is readable, so it stays white.")
    }

    func testLivePreviewDrawsEachHighlightOnItsEmojisColour() {
        let textStorage = styled(note)
        let source = note as NSString
        XCTAssertEqual(background(at: source.range(of: "Important").location, in: textStorage), HighlightColor.red.background)
        XCTAssertEqual(background(at: source.range(of: "Completed").location, in: textStorage), HighlightColor.green.background)
        XCTAssertEqual(background(at: source.range(of: "yellow").location, in: textStorage), MarkdownTextStyler.highlightBackgroundColor,
                       "A highlight without an emoji keeps the plain highlight colour.")
        XCTAssertNil(background(at: source.range(of: "Plain").location, in: textStorage))
    }

    func testTheEmojiIsHiddenWithTheEqualsSignsAwayFromTheCursorAndShownInsideTheHighlight() {
        let source = note as NSString
        let emoji = source.range(of: "🔴")
        let away = styled(note, revealedSelection: NSRange(location: source.range(of: "end").location, length: 0))
        XCTAssertTrue(MarkdownTextStyler.touchesConcealedMarkup(emoji, in: away), "A colour emoji ignores the text colour: it is hidden by its size.")
        let inside = styled(note, revealedSelection: NSRange(location: source.range(of: "Important").location + 3, length: 0))
        XCTAssertFalse(MarkdownTextStyler.touchesConcealedMarkup(emoji, in: inside))
    }

    func testTheReadingViewDrawsTheColourAndNotTheEmoji() throws {
        let readingText = ReadingBlockText.readingText(note, colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: true)
        let drawn = try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: readingText)
        XCTAssertEqual(String(drawn.characters).trimmingCharacters(in: .whitespacesAndNewlines), "Plain Important and Completed and yellow end")
        var backgrounds: [String: Color] = [:]
        for run in drawn.runs {
            guard let background = run[RoundedRunBackgroundAttribute.self] else { continue }
            backgrounds[String(drawn[run.range].characters)] = background.color
        }
        XCTAssertEqual(backgrounds["Important"], Color(HighlightColor.red.background))
        XCTAssertEqual(backgrounds["Completed"], Color(HighlightColor.green.background))
        XCTAssertNotNil(backgrounds["yellow"])
        XCTAssertNotEqual(backgrounds["yellow"], backgrounds["Important"])
    }

    func testFormatAndTheContextMenuListTheHighlightColours() throws {
        var ran: [EditorCommand] = []
        let text = "a ==🔴b== c" as NSString
        let actions = EditorContextMenuActions(run: { command in ran.append(command) }, noteState: { (text, NSRange(location: 5, length: 0)) }, apply: { _ in },
                                               insertBlock: { _ in }, colors: nil, insertColor: { _, _ in }, linkToNote: {}, template: nil)
        func highlightColorEntries(_ entries: [EditorContextMenuEntry]) throws -> [EditorContextMenuEntry] {
            let flattened = entries.flatMap { entry -> [EditorContextMenuEntry] in
                if case .group(let group) = entry.content { return group }
                return [entry]
            }
            let menu = try XCTUnwrap(flattened.first { entry in entry.title == "Highlight Color" })
            guard case .submenu(let submenuEntries) = menu.content else {
                XCTFail("Highlight Color is a submenu.")
                return []
            }
            return submenuEntries.flatMap { entry -> [EditorContextMenuEntry] in
                if case .group(let group) = entry.content { return group }
                return [entry]
            }
        }
        let format = try highlightColorEntries(EditorContextMenuContent.formatMenuEntries(actions: actions))
        XCTAssertEqual(format.map(\.title), ["Default", "Red", "Orange", "Yellow", "Green", "Blue", "Purple"])
        XCTAssertEqual(format.compactMap(\.highlightSwatch), HighlightColor.allCases)
        let context = try highlightColorEntries(EditorContextMenuContent.entries(actions: actions, editorActions: EditorActions()))
        XCTAssertEqual(context.map(\.title).last, "Remove Highlight")
        guard case .action(let isEnabled, let perform) = try XCTUnwrap(context.first { entry in entry.title == "Blue" }).content else {
            return XCTFail("Blue is an action.")
        }
        XCTAssertTrue(isEnabled)
        perform()
        guard case .highlightColor(let color) = try XCTUnwrap(ran.last) else { return XCTFail("Blue highlights in blue.") }
        XCTAssertEqual(color, .blue)
        guard case .action(let canRemove, _) = try XCTUnwrap(context.last).content else { return XCTFail("Remove Highlight is an action.") }
        XCTAssertTrue(canRemove, "The cursor is in a highlight.")
    }
}
#endif
