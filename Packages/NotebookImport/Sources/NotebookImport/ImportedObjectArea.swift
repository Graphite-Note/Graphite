/**
 * File: ImportedObjectArea.swift
 * ------------------------------
 * Layer: Planning
 * Description: The part of a page a picture, shape or text box covers, and how much of a stroke lies in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// The part of a page a picture, a shape or a text box covers: a picture's or a text box's turned frame, the whole of a
/// filled shape, and only the line of anything else.
struct ImportedObjectArea {
    private enum Form {
        case turnedBox(box: CGRect, cosine: Double, sine: Double)
        case oval(box: CGRect)
        case rectangleLine(box: CGRect, halfWidth: Double)
        case ovalLine(box: CGRect, halfWidth: Double)
        case line(start: CGPoint, end: CGPoint, halfWidth: Double)
        /// A polygon's or polyline's border, and a filled polygon's inside.
        case path(border: CGPath, inside: CGPath?)
    }

    /// How far apart a stroke is looked at, in points; a stroke's own samples can be farther apart on a straight line.
    private static let stepInPoints = 1.0
    private static let mostStepsPerPiece = 4_096.0

    /// The upright rectangle around the area.
    let bounds: CGRect
    /// Whether the area is more than a line.
    let isFilled: Bool
    private let form: Form

    init(_ object: ImportedPageObject) {
        switch object {
        case .picture(let picture):
            let frame = picture.frame, angle = picture.rotationRadiansClockwise
            let width = abs(frame.width * cos(angle)) + abs(frame.height * sin(angle))
            let height = abs(frame.width * sin(angle)) + abs(frame.height * cos(angle))
            bounds = CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
            isFilled = true
            form = .turnedBox(box: frame, cosine: cos(angle), sine: sin(angle))
        case .textBox(let textBox):
            let angle = textBox.rotationRadiansClockwise
            let size = CGSize(width: textBox.width, height: textBox.height ?? textBox.heightInSource ?? 0)
            // A text box is turned about its top-left corner.
            let center = CGPoint(x: textBox.origin.x + (size.width * cos(angle) - size.height * sin(angle)) / 2,
                                 y: textBox.origin.y + (size.width * sin(angle) + size.height * cos(angle)) / 2)
            let width = abs(size.width * cos(angle)) + abs(size.height * sin(angle))
            let height = abs(size.width * sin(angle)) + abs(size.height * cos(angle))
            bounds = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
            isFilled = textBox.fillColor != nil
            form = .turnedBox(box: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                              cosine: cos(angle), sine: sin(angle))
        case .shape(let shape):
            let halfWidth = shape.lineWidth / 2
            let outerBox = shape.box.insetBy(dx: -halfWidth, dy: -halfWidth)
            bounds = outerBox
            isFilled = shape.fillColor != nil
            form = switch (shape.kind, shape.fillColor != nil) {
            case (.line, _): .line(start: shape.start, end: shape.end, halfWidth: halfWidth)
            case (.rectangle, true): .turnedBox(box: outerBox, cosine: 1, sine: 0)
            case (.rectangle, false): .rectangleLine(box: shape.box, halfWidth: halfWidth)
            case (.oval, true): .oval(box: outerBox)
            case (.oval, false): .ovalLine(box: shape.box, halfWidth: halfWidth)
            case (.polygon, _), (.polyline, _): Self.path(of: shape)
            }
        }
    }

    private static func path(of shape: ImportedShape) -> Form {
        let outline = CGMutablePath()
        if let first = shape.vertices.first {
            outline.move(to: first)
            for vertex in shape.vertices.dropFirst() { outline.addLine(to: vertex) }
        }
        if shape.kind == .polygon { outline.closeSubpath() }
        let border = outline.copy(strokingWithWidth: shape.lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
        return .path(border: border, inside: shape.fillColor == nil ? nil : outline)
    }

    /// The upright rectangle around a stroke, its width included.
    static func bounds(of stroke: ImportedStroke) -> CGRect {
        var left = Double.infinity, right = -Double.infinity, top = Double.infinity, bottom = -Double.infinity
        for sample in stroke.samples {
            // At least a point wide, so that `intersects` never sees an empty rectangle.
            let reach = max(sample.width, 1) / 2
            left = min(left, sample.location.x - reach)
            right = max(right, sample.location.x + reach)
            top = min(top, sample.location.y - reach)
            bottom = max(bottom, sample.location.y + reach)
        }
        return left <= right && top <= bottom ? CGRect(x: left, y: top, width: right - left, height: bottom - top) : .null
    }

    /// The length of the stroke's middle line inside the area, in points. A dot counts as long as it is wide.
    func inkLength(of stroke: ImportedStroke) -> Double {
        guard let first = stroke.samples.first else { return 0 }
        var length = 0.0, strokeLength = 0.0
        for (start, end) in zip(stroke.samples, stroke.samples.dropFirst()) {
            let pieceLength = hypot(end.location.x - start.location.x, end.location.y - start.location.y)
            guard pieceLength > 0 else { continue }
            strokeLength += pieceLength
            let stepCount = min(Self.mostStepsPerPiece, max(1, (pieceLength / Self.stepInPoints).rounded(.up)))
            for step in 0..<Int(stepCount) {
                let fraction = (Double(step) + 0.5) / stepCount
                let point = CGPoint(x: start.location.x + (end.location.x - start.location.x) * fraction,
                                    y: start.location.y + (end.location.y - start.location.y) * fraction)
                if contains(point) { length += pieceLength / stepCount }
            }
        }
        guard strokeLength < first.width else { return length }
        return contains(first.location) ? max(first.width, 1) : 0
    }

    private func contains(_ point: CGPoint) -> Bool {
        switch form {
        case .turnedBox(let box, let cosine, let sine):
            let horizontal = point.x - box.midX, vertical = point.y - box.midY
            let across = horizontal * cosine + vertical * sine, down = vertical * cosine - horizontal * sine
            return abs(across) <= box.width / 2 && abs(down) <= box.height / 2
        case .oval(let box): return Self.isInside(box, point)
        case .rectangleLine(let box, let halfWidth):
            return box.insetBy(dx: -halfWidth, dy: -halfWidth).contains(point) && !box.insetBy(dx: halfWidth, dy: halfWidth).contains(point)
        case .ovalLine(let box, let halfWidth):
            return Self.isInside(box.insetBy(dx: -halfWidth, dy: -halfWidth), point) && !Self.isInside(box.insetBy(dx: halfWidth, dy: halfWidth), point)
        case .line(let start, let end, let halfWidth):
            let along = CGVector(dx: end.x - start.x, dy: end.y - start.y)
            let lengthSquared = along.dx * along.dx + along.dy * along.dy
            guard lengthSquared > 0 else { return false }
            let place = min(1, max(0, ((point.x - start.x) * along.dx + (point.y - start.y) * along.dy) / lengthSquared))
            return hypot(point.x - start.x - along.dx * place, point.y - start.y - along.dy * place) <= halfWidth
        case .path(let border, let inside):
            return border.contains(point) || inside?.contains(point) == true
        }
    }

    /// Whether a point is in the ellipse a rectangle holds; an inset past nothing holds none (`CGRect.null`).
    private static func isInside(_ box: CGRect, _ point: CGPoint) -> Bool {
        guard box.width > 0, box.height > 0, !box.isNull else { return false }
        let horizontal = (point.x - box.midX) / (box.width / 2), vertical = (point.y - box.midY) / (box.height / 2)
        return horizontal * horizontal + vertical * vertical <= 1
    }
}
