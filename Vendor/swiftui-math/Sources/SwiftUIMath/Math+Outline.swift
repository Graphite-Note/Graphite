/**
 * File: Math+Outline.swift
 * ------------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: a formula's outline for a host that draws several formulas as one shape.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import SwiftUI

extension Math {
  /// A formula at its natural size, all in one color, as `Math` draws it. Never changed once made.
  @_spi(Textual)
  public final class Outline {
    public let size: CGSize
    /// What `Math` fills.
    public let path: CGPath
    /// The area of the line `Math` strokes around it; nil where glyphs are drawn without one.
    public let thickening: CGPath?

    init(_ displayNode: DisplayNode, font: Font) {
      size = CGSize(width: displayNode.width, height: displayNode.ascent + displayNode.descent)
      let path = CGMutablePath()
      for part in MathOutlines(displayNode, size: size, usesFormulaColors: false).parts { path.addPath(part.path) }
      self.path = path
      let lineWidth = font.size * glyphThickening
      thickening = lineWidth > 0 ? Path(path).strokedPath(StrokeStyle(lineWidth: lineWidth)).cgPath : nil
    }
  }

  /// Made once for each formula, font and style: finding the area of the stroked line was a tenth of the work of a frame
  /// while a window was resized over a text full of formulas.
  @_spi(Textual)
  public static func outline(of latex: String, font: Font, style: TypesettingStyle) -> Outline? {
    DisplayProvider.shared.outline(for: latex, font: font, style: style)
  }
}
