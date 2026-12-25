/**
 * File: PlainInlineFormulas.swift
 * -------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 61: the formulas in a text's lines that take the text's color, drawn as one shape.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import SwiftUI
@_spi(Textual) internal import SwiftUIMath

// MARK: - Overview
//
// As attachments each formula was a view with about six more in it, and SwiftUI placed all of them again in every frame
// the text moved in: with four formulas a line, two thirds of a frame's work while a note scrolled. A shape has no state,
// so it may be drawn from the text's kept layout (`KeptTextLayoutReader`), and it stays a vector on paper and in a PDF.

extension AnyAttachment {
  /// Whether this is a formula in a line of text, without colors or links of its own.
  var isPlainInlineFormula: Bool { plainInlineFormula != nil }

  fileprivate var plainInlineFormula: MathAttachment? {
    guard let formula = base as? MathAttachment, formula.displayStyle == .inline, !formula.hasLinks,
      !MathAttachment.hasColors(formula.latex)
    else { return nil }
    return formula
  }
}

struct PlainInlineFormulas: View {
  let layout: Text.Layout
  let origin: CGPoint

  @Environment(\.textEnvironment) private var environment
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    let (outline, thickening) = outlines(font: MathAttachment.font(in: environment))
    Path(outline).fill(.foreground)
      .overlay {
        // Filled, not stroked: SwiftUI finds the area of a stroked line again whenever the shape moves.
        if !thickening.isEmpty { Path(thickening).fill(.foreground) }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  /// The formulas' outlines, and the lines around them.
  private func outlines(font: Math.Font) -> (outline: CGPath, thickening: CGPath) {
    let outline = CGMutablePath(), thickening = CGMutablePath()
    for run in layout.lazy.joined() {
      guard let formula = run.attachment?.plainInlineFormula, let drawn = Math.outline(of: formula.latex, font: font, style: .text)
      else { continue }
      // In the middle of its room in the line, which is its size, rounded.
      let room = run.contentBounds
      let position = CGAffineTransform(
        translationX: onWholePixels(origin.x + room.midX - drawn.size.width / 2),
        y: onWholePixels(origin.y + room.midY - drawn.size.height / 2))
      outline.addPath(drawn.path, transform: position)
      if let line = drawn.thickening { thickening.addPath(line, transform: position) }
    }
    return (outline, thickening)
  }

  /// As SwiftUI places a view, so the line of a fraction is as sharp as it is in one.
  private func onWholePixels(_ length: CGFloat) -> CGFloat { (length * displayScale).rounded() / displayScale }
}
