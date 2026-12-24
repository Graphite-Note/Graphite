/**
 * File: PenLineStrokes.swift
 * --------------------------
 * Layer: Apple
 * Description: Lines given as points and widths made into pen strokes of a drawing, as wide on the page as given.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import PencilKit
import GraphiteCore

/// A line drawn by hand: its points, how wide it is at each, and its color's sRGB components from 0 to 1.
public struct PenLine: Equatable, Sendable {
    public let points: [CGPoint]
    public let widths: [CGFloat]
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(points: [CGPoint], widths: [CGFloat], red: Double, green: Double, blue: Double) {
        self.points = points
        self.widths = widths
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public enum PenLineStrokes {
    /// The points of a line had no times of their own: even timing, as if it were drawn at a steady speed.
    private static let secondsBetweenPoints = 0.008

    /// The stroke data of a drawing with `lines` in pen ink, which a drawing file keeps editable.
    public static func strokeData(of lines: [PenLine], creationDate: Date) -> Data {
        PKDrawing(strokes: lines.compactMap { line in stroke(for: line, creationDate: creationDate) }).dataRepresentation()
    }

    /// Nil for a line without points, which PencilKit cannot hold.
    static func stroke(for line: PenLine, creationDate: Date) -> PKStroke? {
        let controlPoints = zip(line.points, line.widths).enumerated().compactMap { pointIndex, sample -> PKStrokePoint? in
            let (point, width) = sample
            guard point.x.isFinite, point.y.isFinite, width.isFinite else { return nil }
            let pointSize = PencilInkRenderedWidth.pointSize(forDrawnWidth: width, inkType: .pen)
            return PKStrokePoint(location: point, timeOffset: Double(pointIndex) * secondsBetweenPoints, size: CGSize(width: pointSize, height: pointSize),
                                 opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        guard !controlPoints.isEmpty else { return nil }
        #if canImport(UIKit)
        let color = UIColor(red: line.red, green: line.green, blue: line.blue, alpha: 1)
        #else
        let color = NSColor(srgbRed: line.red, green: line.green, blue: line.blue, alpha: 1)
        #endif
        return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: controlPoints, creationDate: creationDate))
    }
}
