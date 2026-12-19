/**
 * File: PictureCommandTapHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Hosted tests of the keys a picture notes as a touch begins on the iPad, so that a ⌘-tap with a keyboard
 *              opens a picture drawn by EmbeddedImageView or a table's editing layer in a new tab, as for a link.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import UIKit
@testable import GraphiteUI

/// Found 2026-12-19 checking issue #279 in an iPad simulator with a keyboard's ⌘ held through the simulator's HID: in
/// the reading view a ⌘-tap on a picture inside text opened it in a new tab, but in Live Preview the same picture,
/// drawn by `EmbeddedImageView`, zoomed, because SwiftUI's taps carry no modifier keys on iOS. The picture now notes
/// the keys held as a touch begins (`HeldKeysRecognizer`) and its tap reads them. SwiftUI puts the recognizer on its
/// hosting view only once a touch arrives, which a hosted test cannot send, so the whole ⌘-tap was checked with real
/// keyboard and touch input on the simulator (Docs/Image-zoom-and-new-tab-todo.md section 3).
@MainActor
final class PictureCommandTapHostedTests: XCTestCase {
    /// A touch event as UIKit delivers one while keyboard keys are held.
    private final class TouchEventWithKeysHeld: UIEvent {
        let heldFlags: UIKeyModifierFlags
        init(heldFlags: UIKeyModifierFlags) {
            self.heldFlags = heldFlags
            super.init()
        }
        override var modifierFlags: UIKeyModifierFlags { heldFlags }
        override var type: UIEvent.EventType { .touches }
    }

    /// The recognizer notes the keys of each touch as it begins, and neither cancels nor delays the touch, so the
    /// picture's tap, menu and drags still get it.
    func testTheRecognizerNotesTheKeysHeldAsEachTouchBegins() {
        let heldKeys = HeldKeysAtTouch()
        let recognizer = HeldKeysRecognizer(target: nil, action: nil)
        recognizer.heldKeys = heldKeys
        XCTAssertFalse(recognizer.cancelsTouchesInView)
        XCTAssertFalse(recognizer.delaysTouchesBegan)

        recognizer.touchesBegan([], with: TouchEventWithKeysHeld(heldFlags: [.command]))
        XCTAssertEqual(heldKeys.modifiers, [.command])

        let nextRecognizer = HeldKeysRecognizer(target: nil, action: nil)
        nextRecognizer.heldKeys = heldKeys
        nextRecognizer.touchesBegan([], with: TouchEventWithKeysHeld(heldFlags: []))
        XCTAssertEqual(heldKeys.modifiers, [], "A touch without keys forgets the ⌘ of the one before.")
    }

    /// The keys map to the placements a link's ⌘-click has: ⌘ a new tab, ⌥⌘ the other side, ⇧⌥⌘ a new window.
    func testTheHeldKeysOpenThePictureWhereTheyOpenALink() {
        let cases: [(UIKeyModifierFlags, GraphiteUI.TabPlacement?)] = [
            ([], nil), ([.shift], nil), ([.command], .newTab), ([.command, .alternate], .otherGroup),
            ([.command, .alternate, .shift], .newWindow),
        ]
        for (flags, expectedPlacement) in cases {
            XCTAssertEqual(PictureTabOpening.placement(forClickWith: HeldKeysAtTouch.eventModifiers(of: flags)), expectedPlacement, "\(flags)")
        }
    }
}
#endif
