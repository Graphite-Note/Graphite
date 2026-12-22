/**
 * File: Math+Links.swift
 * ----------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: the links `\href` makes in a formula, and where they are drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

extension Math {
  /// A part of a formula that `\href` makes a link.
  @_spi(Textual)
  public struct Link: Sendable {
    /// The address as the formula writes it.
    @_spi(Textual)
    public let address: String

    /// The link's room, from the top left corner of the formula's.
    @_spi(Textual)
    public let frame: CGRect
  }

  /// The links of a formula measured as `typographicBounds(for:fitting:font:style:)` measures it, one
  /// inside another after the outer one.
  @_spi(Textual)
  public static nonisolated func links(
    for latex: String,
    fitting proposal: ProposedViewSize,
    font: Font,
    style: TypesettingStyle
  ) -> [Link] {
    guard latex.contains("\\href"),
      let displayNode = DisplayProvider.shared.display(for: latex, font: font, style: style, proposedWidth: proposal.width ?? 0)
    else { return [] }
    let size = CGSize(width: displayNode.width, height: displayNode.ascent + displayNode.descent)
    return MathOutlines(displayNode, size: size, usesFormulaColors: false).links.map { link in
      Link(address: link.address, frame: link.frame)
    }
  }
}
