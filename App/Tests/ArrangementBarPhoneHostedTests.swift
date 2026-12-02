/**
 * File: ArrangementBarPhoneHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The bar that arranges a drawing's pictures, drawn at a phone's width and at an iPad's: the hint has a row
 *              of its own above the buttons on the phone, every button is 44 points tall and the bar fits the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

@MainActor
final class ArrangementBarPhoneHostedTests: XCTestCase {
    private static let hint = "Drag the image to move it, a corner to resize it, or the arrow handle to rotate it."

    private func bar() -> some View {
        ArrangementBar(hint: Self.hint) {
            PictureEditingButtons(isEnabled: true, offeredArrangements: [.bringToFront, .sendToBack], possibleArrangements: [.bringToFront],
                                  rotateRight: {}, crop: {}, arrange: { _ in }, delete: {})
            Button("Done") {}.fontWeight(.semibold).tint(.primary).frame(minWidth: 44, minHeight: 44)
        }
    }

    /// The bar in a window of `width` points, laid out, with a picture of it written where `ARRANGEMENT_BAR_SHOTS` says.
    private func lay(outAt width: CGFloat, named name: String, textSize: DynamicTypeSize = .large) throws -> CGSize {
        let controller = UIHostingController(rootView: bar().frame(width: width).environment(\.dynamicTypeSize, textSize))
        controller.view.backgroundColor = .systemBackground
        let size = controller.sizeThatFits(in: CGSize(width: width, height: 1_000))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let pictureSize = CGSize(width: width, height: max(220, size.height))
        window.frame = CGRect(origin: .zero, size: pictureSize)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        if let folder = ProcessInfo.processInfo.environment["ARRANGEMENT_BAR_SHOTS"] {
            let image = UIGraphicsImageRenderer(size: pictureSize).image { _ in window.drawHierarchy(in: CGRect(origin: .zero, size: pictureSize), afterScreenUpdates: true) }
            try image.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        window.isHidden = true
        return size
    }

    func testOnAPhoneTheHintHasARowOfItsOwnAboveTheButtons() throws {
        let phone = try lay(outAt: 390, named: "phone")
        let pad = try lay(outAt: 1024, named: "pad")
        XCTAssertLessThanOrEqual(phone.width, 390, "the bar fits the screen")
        // Two rows of at least 44 points on the phone; one row at an iPad's width.
        XCTAssertGreaterThan(phone.height, pad.height + 20)
        XCTAssertGreaterThanOrEqual(phone.height, 44 + 20 + 24)
    }

    /// At the largest accessibility text size the bar still fits a phone's width, every button on screen (measured without
    /// the window's frame, which would hide a bar wider than the screen), and is no taller than at the largest standard
    /// size: a bar over the drawing, it stops growing there.
    func testAtTheLargestTextSizeTheBarFitsAPhone() throws {
        let largest = try lay(outAt: 390, named: "phone-largest-text", textSize: .accessibility5)
        let standardLargest = try lay(outAt: 390, named: "phone-xxxl-text", textSize: .xxxLarge)
        XCTAssertEqual(largest.height, standardLargest.height, accuracy: 0.5)
        let unframed = UIHostingController(rootView: bar().environment(\.dynamicTypeSize, .accessibility5))
        let fitting = unframed.sizeThatFits(in: CGSize(width: 390, height: 1_000))
        XCTAssertLessThanOrEqual(fitting.width, 390, "the bar fits the screen at the largest text size")
    }
}
#endif
