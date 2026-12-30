import SwiftUI
#if canImport(UIKit)
import UIKit
private typealias DrawingPath = UIBezierPath
#else
import AppKit
private typealias DrawingPath = NSBezierPath
#endif

/// Draws one line's slice of a code block's box: the rounded gray, its thin border, the
/// indentation guides and, on the first line, the language at the right. Each line of a
/// block is its own paragraph, so every slice reaches half a point into the next and the
/// box shows no seam. Called by `ConcealedReplacementLayoutFragment` behind the text.
enum CodeBlockBoxDrawing {
    /// Draws the slice for a paragraph at `point`.
    /// - Parameters:
    ///   - columnWidth: The width of the text column the box reaches across.
    ///   - indentationFromColumn: How far the paragraph's text is indented from the column's
    ///     edge; the box starts that far left of `point`.
    ///   - height: The paragraph's height.
    ///   - firstLine: The paragraph's first line, whose characters the guides sit at.
    static func draw(_ decoration: CodeBlockLineDecoration, at point: CGPoint, columnWidth: CGFloat, indentationFromColumn: CGFloat,
                     height: CGFloat, firstLine: NSTextLineFragment?) {
        // Each slice reaches half a point into the next, so no seam shows between lines.
        let box = CGRect(x: point.x - indentationFromColumn, y: point.y, width: columnWidth + indentationFromColumn,
                         height: height + (decoration.isLastLine ? 0 : 0.5))
        drawBox(box, of: decoration)
        if let firstLine { drawIndentationGuides(of: decoration, at: point, height: height, firstLine: firstLine) }
        if let label = decoration.languageLabel { drawLanguageLabel(label, of: decoration, at: point, columnWidth: columnWidth, height: height) }
    }

    private static func drawIndentationGuides(of decoration: CodeBlockLineDecoration, at point: CGPoint, height: CGFloat, firstLine: NSTextLineFragment) {
        guard !decoration.guideOffsets.isEmpty else { return }
        decoration.guideColor.setFill()
        let lineOriginX = point.x + firstLine.typographicBounds.minX
        for offset in decoration.guideOffsets where offset < firstLine.attributedString.length {
            let guideX = (lineOriginX + firstLine.locationForCharacter(at: offset).x + 1).rounded()
            DrawingPath(rect: CGRect(x: guideX, y: point.y, width: 1, height: height + 0.5)).fill()
        }
    }

    private static func drawLanguageLabel(_ label: String, of decoration: CodeBlockLineDecoration, at point: CGPoint, columnWidth: CGFloat, height: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [.font: decoration.labelFont, .foregroundColor: decoration.labelColor]
        let size = (label as NSString).size(withAttributes: attributes)
        let origin = CGPoint(x: point.x + columnWidth - decoration.horizontalPadding - size.width, y: point.y + max(0, height - size.height) * 0.6)
        (label as NSString).draw(at: origin, withAttributes: attributes)
    }

    /// This slice's part of the box: the fill and the border of the whole box's outline, cut to the slice. The corners
    /// are the system's continuous ones, as the reading view's block has them.
    private static func drawBox(_ box: CGRect, of decoration: CodeBlockLineDecoration) {
        #if canImport(UIKit)
        guard let context = UIGraphicsGetCurrentContext() else { return }
        #else
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        #endif
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: box)
        let outline = CodeBlockBoxOutline(slice: box, cornerRadius: decoration.cornerRadius,
                                          isFirstLine: decoration.isFirstLine, isLastLine: decoration.isLastLine)
        decoration.background.setFill()
        DrawingPath(cgPath: outline.fillPath).fill()
        decoration.border.setStroke()
        let border = DrawingPath(cgPath: outline.borderPath)
        border.lineWidth = 1
        border.stroke()
    }
}

/// The outline of a code block's box as one line's slice draws it: the whole rounded rectangle, reaching far past every
/// edge of the slice where the box goes on, so only the slice's own sides, and its corners on the first and last line,
/// are left once it is cut to the slice.
struct CodeBlockBoxOutline {
    let fillRect: CGRect
    /// Half a point inside the box, so the one point line stays crisp and within the slice.
    let borderRect: CGRect
    let radius: CGFloat

    init(slice: CGRect, cornerRadius: CGFloat, isFirstLine: Bool, isLastLine: Bool) {
        // A continuous corner's curve reaches about one and a half radii along each side.
        let reach = 3 * cornerRadius + 2
        let top = isFirstLine ? slice.minY : slice.minY - reach
        let bottom = isLastLine ? slice.maxY : slice.maxY + reach
        fillRect = CGRect(x: slice.minX, y: top, width: slice.width, height: bottom - top)
        borderRect = fillRect.insetBy(dx: 0.5, dy: 0.5)
        radius = max(0, min(cornerRadius, fillRect.height / 2, fillRect.width / 2))
    }

    var fillPath: CGPath { RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: fillRect).cgPath }
    var borderPath: CGPath { RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: borderRect).cgPath }
}
