/**
 * File: TabPictureHostedTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: On the iPhone and the iPad, the picture of a tab is taken from the screen at once and kept small and light
 *              once it was made smaller off the main actor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class TabPictureHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// A page of thin dark lines on white, with a red band at its top and a blue one at its bottom.
    private struct Page: View {
        let thumbnails: TabThumbnails
        let groupID: UUID

        var body: some View {
            VStack(spacing: 0) {
                Color.red.frame(height: 120)
                // As tall as the room between the bands, whatever the lines take.
                Color.white
                    .overlay(alignment: .top) { VStack(spacing: 1) { ForEach(0..<700, id: \.self) { _ in Color.black.frame(height: 1) } } }
                    .clipped()
                Color.blue.frame(height: 120)
            }
            .background(Color.white)
            .background(TabThumbnailArea(groupID: groupID, thumbnails: thumbnails))
            .ignoresSafeArea()
        }
    }

    private func shownPage() async throws -> (TabThumbnails, UUID) {
        let thumbnails = TabThumbnails(), groupID = UUID()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Page(thumbnails: thumbnails, groupID: groupID))
        window.makeKeyAndVisible()
        self.window = window
        try await waitUntil("the page is on screen") { thumbnails.aspectRatio(ofGroup: groupID) != nil }
        return (thumbnails, groupID)
    }

    func testAPictureIsThereAtOnceAndKeptSmallSoonAfter() async throws {
        let (thumbnails, groupID) = try await shownPage()
        let tabID = UUID(), file = try VaultPath("Page.md")
        var kept: CGImage?
        // The window's first frames can still be empty.
        try await waitUntil("the picture is made small and shows the page") {
            if thumbnails.thumbnail(of: tabID) == nil || kept != nil {
                kept = nil
                guard thumbnails.captureActiveTab(ofGroup: groupID, tabID: tabID, showing: file) else { return false }
                XCTAssertNotNil(thumbnails.thumbnail(of: tabID), "A card has a picture as soon as it is taken.")
            }
            guard let picture = thumbnails.thumbnail(of: tabID), CGFloat(max(picture.width, picture.height)) <= TabThumbnails.longestSidePixels else { return false }
            kept = picture
            return (try? Self.color(in: picture, atHeight: 0.03))?.red ?? 0 > 200
        }
        let picture = try XCTUnwrap(kept)
        XCTAssertEqual(CGFloat(max(picture.width, picture.height)), TabThumbnails.longestSidePixels)
        XCTAssertEqual(picture.bitsPerPixel, 32, "Four bytes a pixel, not the eight of the picture UIKit makes.")
        let aspectRatio = try XCTUnwrap(thumbnails.aspectRatio(ofGroup: groupID))
        XCTAssertEqual(CGFloat(picture.width) / CGFloat(picture.height), aspectRatio, accuracy: 0.01)

        let top = try Self.color(in: picture, atHeight: 0.03), bottom = try Self.color(in: picture, atHeight: 0.97)
        XCTAssertGreaterThan(top.red, top.blue + 100, "the red band is at the top")
        XCTAssertGreaterThan(bottom.blue, bottom.red + 100, "the blue band is at the bottom")
        // Half of the ruled page is black. Read without averaging and then made smaller, it still comes out half dark.
        let rows = try (0..<100).map { step in try Self.color(in: picture, atHeight: 0.3 + 0.3 * Double(step) / 100).red }
        XCTAssertEqual(rows.reduce(0, +) / rows.count, 128, accuracy: 30)
    }

    func testAPictureOfAClosedTabIsNotBroughtBack() async throws {
        let (thumbnails, groupID) = try await shownPage()
        let tabID = UUID()
        XCTAssertTrue(thumbnails.captureActiveTab(ofGroup: groupID, tabID: tabID, showing: nil))
        thumbnails.removeAllThumbnails()
        try await expectThroughout(seconds: 0.5, "the closed tab has no picture") { thumbnails.thumbnail(of: tabID) == nil }
    }

    private struct ScreenColor { let red: Int, green: Int, blue: Int }

    /// The color at the picture's middle, `height` of the way down.
    private static func color(in picture: CGImage, atHeight height: Double) throws -> ScreenColor {
        let middle = CGRect(x: picture.width / 2, y: Int(Double(picture.height) * height), width: 1, height: 1)
        let pixel = try XCTUnwrap(picture.cropping(to: middle)), colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return ScreenColor(red: Int(bytes[0]), green: Int(bytes[1]), blue: Int(bytes[2]))
    }
}
#endif
