/**
 * File: PencilInkSample.swift
 * ---------------------------
 * Layer: UI
 * Description: A short stroke in an ink for the ink options, drawn by PencilKit away from the main thread.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

#if canImport(UIKit)
import UIKit
import PencilKit

/// A short stroke in an ink, drawn by PencilKit itself, so the inks are told apart by how
/// they draw rather than by a symbol.
///
/// PencilKit takes a while over the first stroke of each ink: the eight of them took 2.9 seconds on an iPad simulator,
/// and 0.3 seconds again in another color. Drawn on the main thread as the options opened, or as an ink was chosen
/// whose color differs (the pencil's), they froze the app for as long (issue #403).
struct PencilInkSample: Hashable, Sendable {
    static let size = CGSize(width: 68, height: 30)

    let ink: PencilInk
    let colorHex: String
    let isDark: Bool
    let displayScale: CGFloat

    @MainActor private static let cache = NSCache<NSString, UIImage>()
    private var cacheKey: NSString { "\(ink.rawValue)|\(colorHex)|\(isDark)|\(displayScale)" as NSString }

    /// The sample when it was drawn before.
    @MainActor var drawnImage: UIImage? { Self.cache.object(forKey: cacheKey) }

    /// The sample, drawn away from the main thread the first time.
    @MainActor func image() async -> UIImage {
        if let drawnImage { return drawnImage }
        let image = await Task.detached(priority: .userInitiated) { draw() }.value
        Self.cache.setObject(image, forKey: cacheKey)
        return image
    }

    private func draw() -> UIImage {
        // Broad inks are drawn narrower than on a page, to fit the sample, and the finest
        // ones broader, to be seen in it.
        let sampleWidth = CGFloat(min(max(ink.mediumWidth, 2.5), 11))
        let strokeBounds = CGRect(origin: .zero, size: Self.size).insetBy(dx: 9, dy: 0)
        let pointCount = 28
        let points = (0..<pointCount).map { pointIndex in
            let progress = CGFloat(pointIndex) / CGFloat(pointCount - 1)
            let location = CGPoint(x: strokeBounds.minX + strokeBounds.width * progress, y: Self.size.height / 2 - sin(progress * 2 * .pi) * 6)
            // Pressed harder in the middle, as a hand would, which the pen and the pencil show.
            return PKStrokePoint(location: location, timeOffset: TimeInterval(pointIndex) * 0.02, size: CGSize(width: sampleWidth, height: sampleWidth),
                                 opacity: 1, force: 0.6 + 0.8 * sin(progress * .pi), azimuth: .pi / 4, altitude: .pi / 3)
        }
        let stroke = PKStroke(ink: PKInk(ink.inkType, color: UIColor(graphiteHex: colorHex) ?? .black),
                              path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 0)))
        var sampleImage = UIImage()
        // PencilKit lightens dark inks on a dark background, as the popover's is in dark mode.
        UITraitCollection(userInterfaceStyle: isDark ? .dark : .light).performAsCurrent {
            sampleImage = PKDrawing(strokes: [stroke]).image(from: CGRect(origin: .zero, size: Self.size), scale: displayScale)
        }
        return sampleImage
    }
}
#endif
