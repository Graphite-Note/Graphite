/**
 * File: DisplayFoldOverlaysHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The notice banner beside a book fold of iPhone Duo's inner display, drawn with a made-up fold in place
 *              of the system's, and with the system's own where the display is partly folded.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The notice banner drawn over a document of the size of iPhone Duo's inner display held like a book (951 by 669
/// points), with a made-up fold down its middle standing in for the system's division (`standInDisplayFoldDivisions`),
/// as the root view places it (`placedBesideDisplayFold`). The fold's band must stay clear of it; flat, it sits at the
/// top centre, across where the fold would be.
@MainActor
final class DisplayFoldOverlaysHostedTests: XCTestCase {
    private var window: UIWindow?

    /// The inner display held like a book, and its fold, as in `DisplayFoldLayoutTests`.
    private static let innerDisplaySize = CGSize(width: 951, height: 669)
    private static let bookFold = CGRect(x: 455, y: 0, width: 40, height: 669)
    private static let documentColor = UIColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 1)

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testNoticeBannerStaysBesideABookFold() async throws {
        let picture = try await draw(standInFolds: [Self.bookFold], named: "Duo book fold: notice")
        let leading = 0..<Int(Self.bookFold.minX), band = Int(Self.bookFold.minX)..<Int(Self.bookFold.maxX)
        let trailing = Int(Self.bookFold.maxX)..<Int(Self.innerDisplaySize.width)
        XCTAssertEqual(picture.coveredPixels(columns: band), 0, "Nothing is drawn on the fold.")
        XCTAssertEqual(picture.coveredPixels(columns: trailing), 0, "The banner keeps to the leading side.")
        XCTAssertGreaterThan(picture.coveredPixels(columns: leading, rows: 0..<120), 500, "The banner is drawn at the top of the leading side.")
    }

    /// The system's own fold, on an iPhone Duo held partly folded; any other display has nothing to check. The simulator's hinge is
    /// moved only by the simulator panel, so this runs with the display half open and held like a book.
    func testOnAPartlyFoldedDisplayTheBannerStaysBesideTheSystemsFold() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let size = scene.effectiveGeometry.coordinateSpace.bounds.size
        let folds = FoundFolds()
        let picture = try await draw(standInFolds: nil, size: size, folds: folds, named: "Duo partly folded: notice")
        guard let fold = folds.divisions.first(where: { division in division.height > division.width }) else {
            return print("Not checked: the display is not held partly folded like a book: \(size), folds \(folds.divisions).")
        }
        // The band the system reports, or the points on each side of a fold without a width.
        let band = Int(fold.minX.rounded(.down)) - 1..<Int(fold.maxX.rounded(.up)) + 1
        XCTAssertEqual(picture.coveredPixels(columns: band), 0, "Nothing is drawn on the fold \(fold).")
        XCTAssertGreaterThan(picture.coveredPixels(columns: 0..<picture.width), 500, "The banner is drawn.")
    }

    /// The folds the system reports to the window's content.
    private final class FoundFolds { var divisions: [CGRect] = [] }

    /// Flat, with no fold, the same banner crosses the middle: the check above sees it.
    func testFlatTheSameBannerCrossesTheMiddle() async throws {
        let picture = try await draw(standInFolds: [], named: "Duo flat: notice")
        XCTAssertGreaterThan(picture.coveredPixels(columns: Int(Self.bookFold.minX)..<Int(Self.bookFold.maxX)), 1_000)
    }

    // MARK: - Drawing

    private func draw(standInFolds: [CGRect]?, size: CGSize = innerDisplaySize, folds: FoundFolds? = nil, named name: String) async throws -> DrawnPicture {
        let rootView = Color(uiColor: Self.documentColor)
            .ignoresSafeArea()
            .onGeometryChange(for: [CGRect].self) { geometry in DisplayFolds.activeDivisions(in: geometry) } action: { found in folds?.divisions = found }
            .overlay { NoticeBanner(notice: .constant("This storage has no system trash, so “Old draft.md” was moved to the vault's .trash folder instead."))
                .placedBesideDisplayFold(alignment: .top) }
            .environment(\.standInDisplayFoldDivisions, standInFolds)
            .environment(\.horizontalSizeClass, .regular)
        let controller = UIHostingController(rootView: rootView)
        controller.safeAreaRegions = []
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        XCTAssertEqual(window.bounds.size, size)
        // The banner's transition ends.
        try await Task.sleep(for: .milliseconds(600))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return try DrawnPicture(image, documentColor: Self.documentColor)
    }
}

/// A picture of the window at one pixel a point, and where something other than the plain
/// document colour is drawn on it.
private struct DrawnPicture {
    let width: Int
    let height: Int
    private let pixels: [UInt8]
    private let documentComponents: [Int]

    init(_ image: UIImage, documentColor: UIColor) throws {
        let cgImage = try XCTUnwrap(image.cgImage)
        width = cgImage.width
        height = cgImage.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = try XCTUnwrap(CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        pixels = buffer
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        documentColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        documentComponents = [red, green, blue].map { component in Int((component * 255).rounded()) }
    }

    /// How many pixels in `columns` and `rows` (from the top) are not the document's colour.
    func coveredPixels(columns: Range<Int>, rows: Range<Int>? = nil) -> Int {
        let rows = rows ?? 0..<height
        var covered = 0
        for row in max(rows.lowerBound, 0)..<min(rows.upperBound, height) {
            for column in max(columns.lowerBound, 0)..<min(columns.upperBound, width) {
                let offset = (row * width + column) * 4
                let differs = (0..<3).contains { channel in abs(Int(pixels[offset + channel]) - documentComponents[channel]) > 12 }
                if differs { covered += 1 }
            }
        }
        return covered
    }
}
#endif
