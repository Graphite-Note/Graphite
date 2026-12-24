/**
 * File: Typesetter+Moustaches.swift
 * ---------------------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: `\lmoustache` and `\rmoustache`, built from the hooks of the font's braces.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import CoreGraphics
import CoreText
import Foundation

extension Math.Typesetter {
  /// The least height of a moustache, which is the height of the font's other delimiters around a letter.
  private static let smallestMoustacheInEm: CGFloat = 1

  /// `\lmoustache` or `\rmoustache` for `delimiter`, at least `requestedHeight` tall; nil for any other delimiter.
  ///
  /// The font has no such glyph. As in TeX's own fonts each is the lower hook of one brace, the straight piece braces are
  /// lengthened with, and the upper hook of the other brace. The hooks are drawn for the tallest braces, so a moustache
  /// shorter than the two is drawn in a smaller size of the font.
  func moustache(_ delimiter: String, withHeight requestedHeight: CGFloat) -> Math.DisplayGlyphRun? {
    let lowerBrace: String, upperBrace: String
    switch delimiter {
    case Math.AtomFactory.leftMoustache: (lowerBrace, upperBrace) = ("}", "{")
    case Math.AtomFactory.rightMoustache: (lowerBrace, upperBrace) = ("{", "}")
    default: return nil
    }
    let lowerParts = braceParts(lowerBrace), upperParts = braceParts(upperBrace)
    guard let lowerHook = lowerParts.first, let upperHook = upperParts.last,
      let extender = lowerParts.first(where: \.isExtender)
    else { return nil }
    let height = max(requestedHeight, Self.smallestMoustacheInEm * styleFont.font.size)
    let heightOfHooks = lowerHook.fullAdvance + upperHook.fullAdvance - styleFont.metrics.minConnectorOverlap
    let scale = min(1, height / heightOfHooks)
    var glyphs: [CGGlyph] = []
    var offsets: [CGFloat] = []
    var builtHeight: CGFloat = 0
    constructGlyphWithParts(
      [lowerHook, extender, upperHook], glyphHeight: height / scale, glyphs: &glyphs, offsets: &offsets, height: &builtHeight)
    let font = Math.Font(name: styleFont.font.name, size: styleFont.font.size * scale)
    let display = Math.DisplayGlyphRun(glyphs: glyphs, offsets: offsets.map { offset in offset * scale }, font: font)
    var hook = lowerHook.glyph
    display.width = CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, &hook, nil, 1) * scale
    display.ascent = builtHeight * scale
    display.descent = 0
    return display
  }

  /// The pieces the font builds a tall brace of, from the bottom up.
  private func braceParts(_ brace: String) -> [Math.FontMetrics.GlyphPart] {
    styleFont.metrics.verticalAssembly(forGlyph: findGlyphForCharacterAtIndex(brace.startIndex, inString: brace))
  }
}
