/**
 * File: LassoSelectionKindsTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The Lasso panel's "Included in Selection" switches: what each lets the lasso take, that the last one
 *              on stays on, and how they are kept on the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import XCTest
@testable import GraphiteUI

final class LassoSelectionKindsTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let suiteName = "LassoSelectionKindsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    func testEveryKindIsOnUntilOneIsSwitchedOffAndTheChoiceIsKept() throws {
        let defaults = try defaults()
        XCTAssertEqual(LassoSelectionKinds.stored(in: defaults), .all)
        LassoSelectionKinds.all.setting(.images, included: false).store(in: defaults)
        XCTAssertEqual(LassoSelectionKinds.stored(in: defaults), [.handwriting, .textBoxes])
    }

    func testAKeptValueWithNoKnownKindReadsAsEveryKind() throws {
        let defaults = try defaults()
        defaults.set(1 << 9, forKey: LassoSelectionKinds.preferenceKey)
        XCTAssertEqual(LassoSelectionKinds.stored(in: defaults), .all)
    }

    func testTheLastKindOnCannotBeSwitchedOff() {
        let handwritingOnly: LassoSelectionKinds = [.handwriting]
        XCTAssertFalse(handwritingOnly.canExclude(.handwriting))
        XCTAssertEqual(handwritingOnly.setting(.handwriting, included: false), handwritingOnly)
        XCTAssertTrue(LassoSelectionKinds.all.canExclude(.handwriting))
        XCTAssertFalse(handwritingOnly.canExclude(.images), "a kind that is off has nothing to switch off")
    }

    /// A drawing's panel has no Text Boxes switch: with Handwriting and Images both off there, the lasso took nothing.
    func testTheLastKindOnOfTheSwitchesShownCannotBeSwitchedOff() {
        let shownOnADrawing: [LassoSelectionKinds.Kind] = [.handwriting, .images]
        let withoutImages = LassoSelectionKinds.all.setting(.images, included: false, shownKinds: shownOnADrawing)
        XCTAssertEqual(withoutImages, [.handwriting, .textBoxes])
        XCTAssertFalse(withoutImages.canExclude(.handwriting, shownKinds: shownOnADrawing))
        XCTAssertEqual(withoutImages.setting(.handwriting, included: false, shownKinds: shownOnADrawing), withoutImages)
        XCTAssertTrue(withoutImages.canExclude(.handwriting), "On a PDF page Text Boxes is shown, and still on.")
    }

    /// Text Boxes alone, chosen on a PDF page, left the lasso nothing to take in a drawing, whose panel has no such switch.
    func testAKindWithoutASwitchDoesNotCountAsTheOneOn() {
        let shownOnADrawing: [LassoSelectionKinds.Kind] = [.handwriting, .images]
        let textBoxesOnly: LassoSelectionKinds = [.textBoxes]
        XCTAssertEqual(textBoxesOnly.effective(among: shownOnADrawing), .all)
        XCTAssertEqual(textBoxesOnly.effective(among: LassoSelectionKinds.Kind.allCases), textBoxesOnly, "On a PDF page the choice stands.")
        let handwritingOnly: LassoSelectionKinds = [.handwriting]
        XCTAssertEqual(handwritingOnly.effective(among: shownOnADrawing), handwritingOnly)
    }

    func testTextBoxesAndImagesAreToldApartByTheTextBoxPrefix() {
        let textBox = LassoSelectionKinds.textBoxIdentifierPrefix + "Box 1"
        let imagesOnly: LassoSelectionKinds = [.images]
        XCTAssertTrue(imagesOnly.takesPicture(identifiedAs: "Picture 1"))
        XCTAssertFalse(imagesOnly.takesPicture(identifiedAs: textBox))
        let textBoxesOnly: LassoSelectionKinds = [.textBoxes]
        XCTAssertTrue(textBoxesOnly.takesPicture(identifiedAs: textBox))
        XCTAssertFalse(textBoxesOnly.takesPicture(identifiedAs: "Picture 1"))
    }
}
