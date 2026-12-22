import XCTest
@testable import GraphiteCore

final class KeyCombinationTests: XCTestCase {
    func testReadsObsidiansModifierNamesWithModAndMetaBothCommand() {
        XCTAssertEqual(KeyCombination(obsidianModifiers: ["Mod", "Shift"], key: "h"), KeyCombination([.command, .shift], .character("H")))
        XCTAssertEqual(KeyCombination(obsidianModifiers: ["Meta"], key: "B"), KeyCombination(.command, .character("B")))
        XCTAssertEqual(KeyCombination(obsidianModifiers: ["Ctrl", "Alt"], key: "ArrowUp"), KeyCombination([.control, .option], .named(.arrowUp)))
        XCTAssertNil(KeyCombination(obsidianModifiers: ["Hyper"], key: "B"), "A modifier Obsidian does not write is not guessed.")
        XCTAssertNil(KeyCombination(obsidianModifiers: ["Mod"], key: ""))
    }

    func testWritesObsidiansNamesInOneOrder() {
        XCTAssertEqual(KeyCombination([.shift, .option, .control, .command], .character("K")).obsidianModifierNames, ["Mod", "Ctrl", "Alt", "Shift"])
    }

    func testReadsEveryKeyNameObsidianWritesAndKeepsUnknownOnes() {
        for namedKey in NamedKey.allCases {
            XCTAssertEqual(ShortcutKey(obsidianName: namedKey.rawValue), .named(namedKey))
            XCTAssertEqual(ShortcutKey(obsidianName: namedKey.rawValue).obsidianName, namedKey.rawValue)
        }
        XCTAssertEqual(ShortcutKey(obsidianName: "Space"), .named(.space))
        XCTAssertEqual(ShortcutKey(obsidianName: "F5"), .function(5))
        XCTAssertEqual(ShortcutKey(obsidianName: "F"), .character("F"))
        XCTAssertEqual(ShortcutKey(obsidianName: "/"), .character("/"))
        // The capital of ß is two letters, which name no key: a recorded ⌘ß was never found again.
        XCTAssertEqual(ShortcutKey(typedCharacter: "ß")?.obsidianName, "ß")
        XCTAssertEqual(ShortcutKey(typedCharacter: "ß"), ShortcutKey(obsidianName: "ß"))
        XCTAssertEqual(ShortcutKey(typedCharacter: "ü"), .character("Ü"))
        XCTAssertEqual(ShortcutKey(obsidianName: "NumpadEnter"), .unknown("NumpadEnter"))
        XCTAssertEqual(ShortcutKey(obsidianName: "NumpadEnter").obsidianName, "NumpadEnter")
    }

    /// On an iPad a Russian keyboard's ⌘B was recorded as ⌘И. The usages are the keys' places: 5 is B, 20 Q, 30 the 1, 54 the comma.
    func testAKeyOfAnotherScriptIsTheLatinKeyInItsPlace() {
        XCTAssertEqual(ShortcutKey(typedCharacter: "и", keyboardUsage: 5), .character("B"))
        XCTAssertEqual(ShortcutKey(typedCharacter: "ใ", keyboardUsage: 55), .character("."))
        XCTAssertEqual(ShortcutKey(typedCharacter: "б", keyboardUsage: 54), .character(","))
        XCTAssertEqual(ShortcutKey(typedCharacter: "١", keyboardUsage: 30), .character("1"))
        XCTAssertEqual(ShortcutKey(typedCharacter: "ъ", keyboardUsage: 0x30), .character("]"))
        XCTAssertEqual(ShortcutKey(typedCharacter: "\\", keyboardUsage: 0x31), .character("\\"))
        // Latin layouts keep the character their key types: French, Swiss French, German, Dvorak, Vietnamese.
        for (character, usage) in [("a", 20), ("é", 31), ("z", 28), ("ß", 45), ("x", 5), (";", 54), ("ớ", 48)] {
            XCTAssertEqual(ShortcutKey(typedCharacter: character, keyboardUsage: usage), ShortcutKey(typedCharacter: character), character)
        }
        XCTAssertEqual(ShortcutKey(typedCharacter: "ё", keyboardUsage: 100), .character("Ё"), "A key the U.S. keyboard lacks keeps its letter.")
        XCTAssertNil(ShortcutKey(typedCharacter: "", keyboardUsage: 5))
    }

    func testOnlyACombinationWithCommandControlOrOptionOrAFunctionKeyCanBeRecorded() {
        XCTAssertTrue(KeyCombination(.command, .character("B")).isRecordable)
        XCTAssertTrue(KeyCombination(.control, .named(.tab)).isRecordable)
        XCTAssertTrue(KeyCombination(.option, .character("X")).isRecordable)
        XCTAssertTrue(KeyCombination([], .function(5)).isRecordable)
        XCTAssertFalse(KeyCombination([], .character("B")).isRecordable)
        XCTAssertFalse(KeyCombination(.shift, .character("B")).isRecordable)
        XCTAssertFalse(KeyCombination(.shift, .named(.tab)).isRecordable)
    }
}
