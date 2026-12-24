/**
 * File: WelcomeTourDuoLayoutHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: On iOS, the iPhone's welcome tour on displays of iPhone Duo's sizes: one page at a time beside the strip the
 *              system keeps at the side, every page whole on the short outer display, two columns beside the fold of the
 *              inner one, and the same page shown when the device is unfolded.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

/// Seen in the iPhone Duo simulator on 2026-12-24: the next page's first letters stood under the clock at the side of the
/// closed display, and each page was cut at the footer. The sizes and the strip's widths are the simulator's (iOS 27.2);
/// the strip is made with a safe area inset and the fold with `standInDisplayFoldDivisions`, so the tests run on any device.
@MainActor
final class WelcomeTourDuoLayoutHostedTests: XCTestCase {
    private var window: UIWindow?
    private var phonePages: [WelcomeTourPage] { WelcomeTourPage.pages(for: .phone) }

    private static let outerDisplaySize = CGSize(width: 466, height: 678)
    private static let outerStripWidth: CGFloat = 63
    private static let innerDisplaySize = CGSize(width: 951, height: 669)
    private static let innerStripWidth: CGFloat = 84
    /// What the outer display shows of a page, between the Skip row and the footer.
    private static let outerPageSize = CGSize(width: 403, height: 517)
    /// The rows of the inner display between the Skip row and the footer, whose dots and buttons may cross the fold.
    private static let innerPageRows = 44..<550

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTheNextPageIsNotSeenBesideThePageOnTheOuterDisplay() async throws {
        for page in phonePages.dropLast() {
            let picture = try await drawTour(at: page, size: Self.outerDisplaySize, stripWidth: Self.outerStripWidth, folds: [])
            let strip = Int(Self.outerDisplaySize.width - Self.outerStripWidth)..<Int(Self.outerDisplaySize.width)
            XCTAssertEqual(picture.drawnPixels(columns: strip, rows: 0..<Int(Self.outerDisplaySize.height)), 0, "\(page)")
            XCTAssertGreaterThan(picture.drawnPixels(columns: 0..<strip.lowerBound, rows: 0..<Int(Self.outerDisplaySize.height)), 1_000, "\(page)")
        }
    }

    func testEveryPageIsWholeOnTheOuterDisplay() {
        let vaultActions = WorkspaceModel().welcomeTourVaultActions
        for page in phonePages {
            let layout = WelcomeTourPhonePageLayout(content: page.content, picture: page.content.phonePage?.picture, vaultActions: vaultActions,
                                                    closeTourForVault: page == phonePages.last ? {} : nil, pageSize: Self.outerPageSize)
                .padding(.horizontal, WelcomeTourPhonePageLayout.sideMargin)
                .padding(.top, WelcomeTourPhonePageLayout.topMargin)
                .padding(.bottom, WelcomeTourPhonePageLayout.bottomMargin)
                .environment(\.dynamicTypeSize, .large)
            let height = UIHostingController(rootView: layout).sizeThatFits(in: CGSize(width: Self.outerPageSize.width, height: 4_000)).height
            XCTAssertLessThanOrEqual(height, Self.outerPageSize.height + 0.5, "\(page)")
        }
    }

    func testTheColumnsStandBesideTheFoldOfTheInnerDisplay() async throws {
        let fold = CGRect(x: 455, y: 0, width: 40, height: 669)
        // Narrower than the fold's band, whose edges the picture's soft shadow reaches.
        let middle = 465..<485
        for page in phonePages {
            let picture = try await drawTour(at: page, size: Self.innerDisplaySize, stripWidth: Self.innerStripWidth, folds: [fold])
            XCTAssertEqual(picture.drawnPixels(columns: middle, rows: Self.innerPageRows), 0, "\(page)")
            XCTAssertGreaterThan(picture.drawnPixels(columns: 0..<Int(fold.minX), rows: Self.innerPageRows), 1_000, "\(page)")
            XCTAssertGreaterThan(picture.drawnPixels(columns: Int(fold.maxX)..<Int(Self.innerDisplaySize.width), rows: Self.innerPageRows), 1_000, "\(page)")
        }
    }

    /// Unfolding makes the pages wider while the tour is open: it shows the page it was on, as if it had opened there.
    func testUnfoldingKeepsThePage() async throws {
        for page in phonePages {
            let opened = try await drawTour(at: page, size: Self.innerDisplaySize, stripWidth: Self.innerStripWidth, folds: [])
            _ = try await drawTour(at: page, size: Self.outerDisplaySize, stripWidth: Self.outerStripWidth, folds: [])
            let window = try XCTUnwrap(window)
            window.frame.size = Self.innerDisplaySize
            try replaceDeviceInsets(in: window, stripWidth: Self.innerStripWidth)
            let image = try await settledPicture(of: window)
            attach(image, named: "Duo unfolded: \(page)")
            let unfolded = try TourPicture(image)
            XCTAssertLessThan(unfolded.differentPixels(from: opened), 200, "\(page)")
        }
    }

    // MARK: - Drawing

    private func drawTour(at page: WelcomeTourPage, size: CGSize, stripWidth: CGFloat, folds: [CGRect]) async throws -> TourPicture {
        let tour = WelcomeTour(pages: phonePages, isPhoneLayout: true, firstPage: page)
            .environment(\.standInDisplayFoldDivisions, folds)
            .environment(\.dynamicTypeSize, .large)
        let controller = UIHostingController(rootView: tour)
        controller.view.backgroundColor = .white
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        window?.isHidden = true
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        try replaceDeviceInsets(in: window, stripWidth: stripWidth)
        self.window = window
        let image = try await settledPicture(of: window)
        attach(image, named: "Duo \(Int(size.width)) points wide: \(page)")
        return try TourPicture(image)
    }

    /// The insets of the device the test runs on give way to the Duo's: nothing but the strip at the side. The device's
    /// depend on the window's size, so they are read again whenever it changes.
    private func replaceDeviceInsets(in window: UIWindow, stripWidth: CGFloat) throws {
        window.layoutIfNeeded()
        let deviceInsets = window.safeAreaInsets
        try XCTUnwrap(window.rootViewController).additionalSafeAreaInsets =
            UIEdgeInsets(top: -deviceInsets.top, left: -deviceInsets.left, bottom: -deviceInsets.bottom, right: stripWidth - deviceInsets.right)
        window.layoutIfNeeded()
    }

    private func attach(_ image: UIImage, named name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The window's picture once the page has scrolled into place and measured itself: four pictures in a row are the same.
    private func settledPicture(of window: UIWindow) async throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var lastData: Data?
        var sameCount = 0
        for _ in 0..<120 {
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let data = image.pngData()
            sameCount = data == lastData ? sameCount + 1 : 0
            if sameCount == 3 { return image }
            lastData = data
            // The main queue's next turn, in which SwiftUI takes in what the last layout measured.
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
        return try XCTUnwrap(nil, "The tour kept changing for 120 pictures.")
    }
}

/// A picture of the window at one pixel a point, and where something is drawn on its white.
private struct TourPicture {
    private let width: Int
    private let pixels: [UInt8]

    init(_ image: UIImage) throws {
        let cgImage = try XCTUnwrap(image.cgImage)
        width = cgImage.width
        var buffer = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        let context = try XCTUnwrap(CGContext(data: &buffer, width: cgImage.width, height: cgImage.height, bitsPerComponent: 8,
                                              bytesPerRow: cgImage.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        pixels = buffer
    }

    /// How many pixels are plainly another color in `other`, a picture of the same size.
    func differentPixels(from other: TourPicture) -> Int {
        guard pixels.count == other.pixels.count else { return pixels.count / 4 }
        return stride(from: 0, to: pixels.count, by: 4).count { offset in
            (offset..<(offset + 3)).contains { component in abs(Int(pixels[component]) - Int(other.pixels[component])) > 40 }
        }
    }

    /// How many pixels in `columns` and `rows` (from the top) are not white.
    func drawnPixels(columns: Range<Int>, rows: Range<Int>) -> Int {
        rows.reduce(0) { count, row in
            count + columns.count { column in
                let offset = (row * width + column) * 4
                return pixels[offset..<(offset + 3)].contains { component in component < 240 }
            }
        }
    }
}
#endif
