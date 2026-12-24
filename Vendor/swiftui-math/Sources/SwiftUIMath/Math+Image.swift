/**
 * File: Math+Image.swift
 * ----------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: a formula as a picture, drawn on the processor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics
import SwiftUI

extension Math {
  /// A formula on one line, drawn in `color` where it sets no color of its own, with `scale` pixels to a point.
  ///
  /// The outlines `Math` shows as shapes are filled into a bitmap of the same size. `ImageRenderer` made the same picture
  /// through RenderBox, which starts a Metal device: about 200 MB for a second, and the time of starting it, for the first
  /// formula of a note.
  @_spi(Textual)
  public static nonisolated func image(
    for latex: String,
    font: Font,
    style: TypesettingStyle,
    color: CGColor,
    scale: CGFloat
  ) -> CGImage? {
    guard scale > 0, let displayNode = DisplayProvider.shared.display(for: latex, font: font, style: style, proposedWidth: 0) else { return nil }
    let size = CGSize(width: displayNode.width, height: displayNode.ascent + displayNode.descent)
    let pixelWidth = Int((size.width * scale).rounded(.up))
    let pixelHeight = Int((size.height * scale).rounded(.up))
    guard pixelWidth > 0, pixelHeight > 0, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      )
    else { return nil }

    // The outlines have y down from the picture's top, the context y up from its bottom.
    context.translateBy(x: 0, y: CGFloat(pixelHeight))
    context.scaleBy(x: scale, y: -scale)
    context.setLineWidth(font.size * glyphThickening)
    for part in MathOutlines(displayNode, size: size, usesFormulaColors: true).parts {
      let partColor = part.color ?? color
      context.setFillColor(partColor)
      context.setStrokeColor(partColor)
      context.addPath(part.path)
      context.fillPath()
      if glyphThickening > 0 {
        context.addPath(part.path)
        context.strokePath()
      }
    }
    return context.makeImage()
  }
}
