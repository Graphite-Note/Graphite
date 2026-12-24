/**
 * File: Math+Outline.swift
 * ------------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: a formula's outline for a host that draws several formulas as one shape.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

extension Math {
  /// The outline at the formula's natural size, all in one color, as `Math` fills it.
  @_spi(Textual)
  public static func outline(of latex: String, font: Font, style: TypesettingStyle) -> (path: CGPath, size: CGSize)? {
    guard let displayNode = DisplayProvider.shared.display(for: latex, font: font, style: style, proposedWidth: 0) else { return nil }
    let size = CGSize(width: displayNode.width, height: displayNode.ascent + displayNode.descent)
    let path = CGMutablePath()
    for part in MathOutlines(displayNode, size: size, usesFormulaColors: false).parts { path.addPath(part.path) }
    return (path, size)
  }

  /// The width of the line `Math` strokes around an outline in this font; zero where glyphs are drawn without it.
  @_spi(Textual)
  public static func outlineThickening(of font: Font) -> CGFloat { font.size * glyphThickening }
}
