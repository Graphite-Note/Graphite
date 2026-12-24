/**
 * File: PlainInlineFormulas.swift
 * -------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 61: the formulas in a text's lines that take the text's color, drawn as one shape.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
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
    let font = MathAttachment.font(in: environment)
    let outline = Path(outline(font: font))
    let thickening = Math.outlineThickening(of: font)
    outline.fill(.foreground)
      .overlay {
        if thickening > 0 { outline.stroke(.foreground, lineWidth: thickening) }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  private func outline(font: Math.Font) -> CGPath {
    let outline = CGMutablePath()
    for run in layout.lazy.joined() {
      guard let formula = run.attachment?.plainInlineFormula, let drawn = Math.outline(of: formula.latex, font: font, style: .text)
      else { continue }
      // In the middle of its room in the line, which is its size, rounded.
      let room = run.contentBounds
      let position = CGAffineTransform(
        translationX: onWholePixels(origin.x + room.midX - drawn.size.width / 2),
        y: onWholePixels(origin.y + room.midY - drawn.size.height / 2))
      outline.addPath(drawn.path, transform: position)
    }
    return outline
  }

  /// As SwiftUI places a view, so the line of a fraction is as sharp as it is in one.
  private func onWholePixels(_ length: CGFloat) -> CGFloat { (length * displayScale).rounded() / displayScale }
}
