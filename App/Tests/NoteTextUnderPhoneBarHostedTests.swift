/**
 * File: NoteTextUnderPhoneBarHostedTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: The note's text view under the iPhone's bottom bar: its text fades out under the bar (the soft bottom
 *              edge effect) on the iPhone, set as the editor makes it, and keeps UIKit's automatic edge elsewhere.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 05/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class NoteTextUnderPhoneBarHostedTests: XCTestCase {
    /// The editor sets the style as it makes the text view, before it is shown (`NativeMarkdownEditor.makeTextView`).
    func testTheTextFadesUnderTheBottomBarOnlyOnTheIPhone() {
        XCTAssertEqual(MarkdownTextView.bottomEdgeStyle(on: .phone), .soft)
        XCTAssertEqual(MarkdownTextView.bottomEdgeStyle(on: .pad), .automatic)
    }

}
#endif
