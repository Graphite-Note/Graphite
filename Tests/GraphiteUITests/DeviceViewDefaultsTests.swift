/**
 * File: DeviceViewDefaultsTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The choices behind the persona review's fixes (Docs/Persona-review-fixes-todo.md): names that wrap at the
 *              accessibility text sizes, the iPad's folded properties and hidden `.md`, and a phone's canvas opening
 *              where its text can be read, and a finger that draws on a phone, where a PDF opens to read.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import XCTest
import SwiftUI
import GraphiteTestSupport
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class DeviceViewDefaultsTests: XCTestCase {
    /// At the largest text size every name of the Guide's file list ended in "…" on an iPhone.
    func testFileListNamesWrapOnlyAtTheAccessibilityTextSizes() {
        typealias Row = FileTreeRowLabel<EmptyView, EmptyView>
        for size in [DynamicTypeSize.xSmall, .large, .xxxLarge] {
            XCTAssertEqual(Row.nameLineLimit(at: size), 1, "\(size): one line, as before")
        }
        for size in [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5] {
            XCTAssertEqual(Row.nameLineLimit(at: size), 3, "\(size): the name wraps")
        }
    }

    /// The iPad's open panel took about a quarter of the screen above every note's text.
    func testPropertiesStartFoldedWhileEditingOnThePhoneAndTheIPadButNotOnTheMac() {
        XCTAssertTrue(PropertiesPanel.startsFoldedWhileEditing(on: .phone))
        XCTAssertTrue(PropertiesPanel.startsFoldedWhileEditing(on: .pad))
        XCTAssertFalse(PropertiesPanel.startsFoldedWhileEditing(on: .mac))
    }

    /// The iPad's tree, title and tab ended every note's name in `.md`, and the Mac's tree did too, where Obsidian and Notes
    /// list notes by name.
    func testNotesAreListedWithoutTheirExtensionOnEveryDeviceUntilSettingsSaysOtherwise() throws {
        XCTAssertFalse(GraphitePreferences.showsFileExtensionsByDefault)
        let defaults = try IsolatedDeviceState.make(prefix: "DeviceViewDefaultsTests", for: self).preferences
        XCTAssertFalse(GraphitePreferences(defaults: defaults).showsFileExtensions)
    }

    /// The phone opens a large board where its cards draw their text, never below the scale that draws them as shapes.
    func testAPhoneOpensALargeBoardWhereItsCardsShowTheirText() {
        XCTAssertGreaterThanOrEqual(CanvasSession.phoneOpeningScale, CanvasSession.minimumDetailScale * 2)
        XCTAssertLessThanOrEqual(CanvasSession.phoneOpeningScale, CanvasViewport.maximumFittingScale)
    }
}
