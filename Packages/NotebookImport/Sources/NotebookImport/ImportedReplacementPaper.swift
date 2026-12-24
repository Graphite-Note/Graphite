/**
 * File: ImportedReplacementPaper.swift
 * ------------------------------------
 * Layer: Planning
 * Description: The colour of the plain paper a page gets when its own background cannot be used, chosen so the page's
 *              ink and typed text stay visible on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// Plain paper for a page whose own background is missing or not readable: the paper colour the notebook records, white
/// when it records none, and black or white instead where most of what is written on the page would not show on that.
public enum ImportedReplacementPaper {
    static let white = NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let black = NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1)
    /// Colours closer than this contrast ratio (1 is none, 21 black on white) cannot be told apart as writing: white,
    /// yellow and pale tints on white paper, black and the darkest blues on black.
    static let lowestVisibleContrast = 1.5

    /// How much of one colour is on the page: the length of its strokes, shape outlines and lines of text, in points.
    private struct Writing {
        let color: NotebookImportColor
        let length: Double
    }

    /// Highlighters do not count: they tint paper of any colour. Nor does what is read against something other than the
    /// paper: ink over a picture, the outline of a filled shape, and text in a box with a fill. Only the platform reads the colours of older Goodnotes
    /// text boxes and lays out text that flows onto later pages: the writer, which can, chooses the paper again with them.
    /// - Parameter flowingText: The runs of flowing text on this page.
    public static func color(recordedPaperColor: NotebookImportColor?, strokes: [ImportedStroke], objects: [ImportedPageObject],
                             flowingText: [ImportedTextRun]) -> NotebookImportColor {
        let preferredColor = recordedPaperColor ?? white
        let pictures = objects.compactMap { object in if case .picture(let picture) = object { picture } else { nil } }
        var writings = strokes.filter { stroke in stroke.ink != .highlighter }.map { stroke in
            Writing(color: stroke.color, length: length(of: stroke, besides: pictures))
        }
        for case .shape(let shape) in objects where shape.fillColor == nil && shape.lineWidth > 0 {
            writings.append(Writing(color: shape.lineColor, length: outlineLength(of: shape)))
        }
        for case .textBox(let textBox) in objects where textBox.fillColor == nil {
            guard case .runs(let runs) = textBox.content else { continue }
            writings += runs.map(writing(of:))
        }
        writings += flowingText.map(writing(of:))
        func hiddenLength(on paperColor: NotebookImportColor) -> Double {
            writings.filter { writing in contrast(writing.color, paperColor) < lowestVisibleContrast }.reduce(0) { sum, writing in sum + writing.length }
        }
        let hiddenOnPreferredColor = hiddenLength(on: preferredColor)
        guard hiddenOnPreferredColor * 2 > writings.reduce(0, { sum, writing in sum + writing.length }) else { return preferredColor }
        return hiddenLength(on: black) < hiddenLength(on: white) ? black : white
    }

    /// Along the samples that are not over a picture, plus the width of the ink, which is all a dot has.
    private static func length(of stroke: ImportedStroke, besides pictures: [ImportedPicture]) -> Double {
        func isOnPaper(_ sample: ImportedStrokeSample) -> Bool {
            !pictures.contains { picture in covers(picture, sample.location) }
        }
        let startLength = stroke.samples.first.map { sample in isOnPaper(sample) ? sample.width : 0 } ?? 0
        return zip(stroke.samples, stroke.samples.dropFirst()).reduce(startLength) { sum, neighbours in
            guard isOnPaper(neighbours.1) else { return sum }
            return sum + hypot(neighbours.1.location.x - neighbours.0.location.x, neighbours.1.location.y - neighbours.0.location.y)
        }
    }

    private static func outlineLength(of shape: ImportedShape) -> Double {
        let box = shape.box
        return switch shape.kind {
        case .line: hypot(box.width, box.height)
        case .rectangle: 2 * (box.width + box.height)
        case .oval: Double.pi * (box.width + box.height) / 2 // Exact for a circle, close enough for an ellipse.
        case .polygon: pathLength(of: shape.vertices + shape.vertices.prefix(1))
        case .polyline: pathLength(of: shape.vertices)
        }
    }

    private static func pathLength(of points: [CGPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { sum, segment in sum + hypot(segment.1.x - segment.0.x, segment.1.y - segment.0.y) }
    }

    /// Whether the point is in the picture's frame as it is turned about its center.
    private static func covers(_ picture: ImportedPicture, _ point: CGPoint) -> Bool {
        let fromCenter = CGPoint(x: point.x - picture.frame.midX, y: point.y - picture.frame.midY)
        let cosine = cos(picture.rotationRadiansClockwise), sine = sin(picture.rotationRadiansClockwise)
        // Turned back by the picture's angle; y runs downwards, where a clockwise turn is the positive one.
        let alongFrame = abs(fromCenter.x * cosine + fromCenter.y * sine), acrossFrame = abs(fromCenter.y * cosine - fromCenter.x * sine)
        return alongFrame <= picture.frame.width / 2 && acrossFrame <= picture.frame.height / 2
    }

    /// A letter is about half as wide as its font is tall; spaces and line breaks show nothing.
    private static func writing(of run: ImportedTextRun) -> Writing {
        let letterCount = run.text.reduce(0) { count, character in character.isWhitespace ? count : count + 1 }
        return Writing(color: run.color, length: run.sizeInPoints.isFinite ? Double(letterCount) * max(run.sizeInPoints, 0) / 2 : 0)
    }

    /// The contrast ratio of WCAG 2.2, 1 to 21.
    private static func contrast(_ firstColor: NotebookImportColor, _ secondColor: NotebookImportColor) -> Double {
        let firstLuminance = relativeLuminance(of: firstColor), secondLuminance = relativeLuminance(of: secondColor)
        return (max(firstLuminance, secondLuminance) + 0.05) / (min(firstLuminance, secondLuminance) + 0.05)
    }

    private static func relativeLuminance(of color: NotebookImportColor) -> Double {
        func linear(_ component: Double) -> Double {
            let limited = component.isFinite ? min(max(component, 0), 1) : 0
            return limited <= 0.04045 ? limited / 12.92 : pow((limited + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }
}
