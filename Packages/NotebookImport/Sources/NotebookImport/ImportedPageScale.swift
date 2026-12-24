/**
 * File: ImportedPageScale.swift
 * -----------------------------
 * Layer: Planning
 * Description: Brings a page of a size PDF does not allow into the allowed range, with its ink, pictures and text
 *              boxes scaled as much as the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// How much a page and everything on it is made smaller or larger so that PDF allows the page's size: 1 for nearly
/// every page.
struct ImportedPageScale: Equatable {
    /// The lengths PDF allows a page's sides (ISO 32000 Annex C), in points.
    static let allowedSideLengths = 3.0...14_400.0

    let factor: Double
    /// The page's size after scaling, inside the allowed range.
    let pageSize: CGSize

    /// - Parameter sourceSize: A page's size in points, positive and finite. A side over the range decides the factor. In
    ///   a page so long and thin that the other side then falls under the range, that side alone is made longer: the
    ///   page gets empty room and its ink keeps its shape.
    init(fitting sourceSize: CGSize) {
        let longSide = Double(max(sourceSize.width, sourceSize.height)), shortSide = Double(min(sourceSize.width, sourceSize.height))
        let largestFactor = Self.allowedSideLengths.upperBound / longSide
        let factor = longSide > Self.allowedSideLengths.upperBound ? largestFactor : min(max(Self.allowedSideLengths.lowerBound / shortSide, 1), largestFactor)
        func allowed(_ sideLength: Double) -> Double {
            min(max(sideLength * factor, Self.allowedSideLengths.lowerBound), Self.allowedSideLengths.upperBound)
        }
        self.factor = factor
        pageSize = CGSize(width: allowed(sourceSize.width), height: allowed(sourceSize.height))
    }

    func point(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * factor, y: point.y * factor)
    }

    func stroke(_ stroke: ImportedStroke) -> ImportedStroke {
        let samples = stroke.samples.map { sample in
            ImportedStrokeSample(location: point(sample.location), width: sample.width * factor, force: sample.force,
                                 azimuthRadians: sample.azimuthRadians, altitudeRadians: sample.altitudeRadians)
        }
        return ImportedStroke(ink: stroke.ink, color: stroke.color, samples: samples,
                              outline: stroke.outline.map { subpaths in subpaths.map { subpath in subpath.map(point) } })
    }

    func picture(_ picture: ImportedPicture) -> ImportedPicture {
        let frame = CGRect(origin: point(picture.frame.origin), size: CGSize(width: picture.frame.width * factor, height: picture.frame.height * factor))
        return ImportedPicture(file: picture.file, frame: frame, rotationRadiansClockwise: picture.rotationRadiansClockwise,
                               cropRectangleInPixels: picture.cropRectangleInPixels, isFlippedHorizontally: picture.isFlippedHorizontally,
                               isFlippedVertically: picture.isFlippedVertically)
    }

    func shape(_ shape: ImportedShape) -> ImportedShape {
        let appearance = ImportedShape.Appearance(lineColor: shape.lineColor, lineWidth: shape.lineWidth * factor, fillColor: shape.fillColor,
                                                  dashLengths: shape.dashLengths.map { length in length * factor })
        if shape.kind == .polygon || shape.kind == .polyline {
            return ImportedShape(vertices: shape.vertices.map(point), isClosed: shape.kind == .polygon, appearance: appearance)
        }
        return ImportedShape(kind: shape.kind, start: point(shape.start), end: point(shape.end), appearance: appearance)
    }

    func tape(_ tape: ImportedTape) -> ImportedTape {
        ImportedTape(start: point(tape.start), end: point(tape.end), thickness: tape.thickness * factor, color: tape.color)
    }

    func stacking(_ stacking: ImportedInkStacking.Stacked) -> ImportedInkStacking.Stacked {
        func scaled(_ object: ImportedPageObject) -> ImportedPageObject {
            switch object {
            case .picture(let placedPicture): .picture(picture(placedPicture))
            case .shape(let placedShape): .shape(shape(placedShape))
            case .textBox(let placedBox): .textBox(textBox(placedBox))
            }
        }
        var scaledStacking = stacking
        scaledStacking.strokes = stacking.strokes.map(stroke)
        scaledStacking.objectsUnderInk = stacking.objectsUnderInk.map(scaled)
        scaledStacking.objectsOverInk = stacking.objectsOverInk.map(scaled)
        return scaledStacking
    }

    func textBox(_ textBox: ImportedTextBox) -> ImportedTextBox {
        let content: ImportedTextContent = switch textBox.content {
        case .runs(let runs):
            .runs(runs.map { run in
                ImportedTextRun(text: run.text, font: run.font, sizeInPoints: run.sizeInPoints * factor, color: run.color,
                                isUnderlined: run.isUnderlined, link: run.link)
            })
        case .rtf(let text, let pointsPerUnit): .rtf(text, pointsPerUnit: pointsPerUnit * factor)
        }
        return ImportedTextBox(content: content, origin: point(textBox.origin), width: textBox.width * factor,
                               height: textBox.height.map { height in height * factor }, rotationRadiansClockwise: textBox.rotationRadiansClockwise,
                               padding: textBox.padding * factor, fillColor: textBox.fillColor,
                               heightInSource: textBox.heightInSource.map { height in height * factor })
    }
}
