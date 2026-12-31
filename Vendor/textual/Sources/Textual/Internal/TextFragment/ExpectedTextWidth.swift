/**
 * File: ExpectedTextWidth.swift
 * -----------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 71: the width a host expects its texts to have, which sizes a text's attachments the
 *              first time, before the text is laid out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI

/// Holds the width of a host's column. Not observed: a text reads it as it is made, and follows its container's size after.
@MainActor public final class TextColumnWidth {
  public var width: CGFloat?

  public init() {}
}

/// A column's width, less what the views between the column and the text take of it.
struct ExpectedTextWidth: Equatable {
  let column: TextColumnWidth
  var inset: CGFloat = 0

  @MainActor var width: CGFloat? {
    column.width.map { width in max(width - inset, 0) }
  }

  static func == (first: ExpectedTextWidth, second: ExpectedTextWidth) -> Bool {
    first.column === second.column && first.inset == second.inset
  }
}

extension EnvironmentValues {
  /// Nil where no host tells: the attachments then have their own sizes until the text is laid out.
  @Entry var expectedTextWidth: ExpectedTextWidth? = nil
}

extension TextualNamespace where Base: View {
  /// Graphite patch 71: the attachments of the texts inside are sized for `column` from the start.
  public func expectedWidth(of column: TextColumnWidth) -> some View {
    base.environment(\.expectedTextWidth, ExpectedTextWidth(column: column))
  }

  /// Graphite patch 71: the texts inside are narrower than those around them by `inset`.
  public func expectedWidthInset(by inset: CGFloat) -> some View {
    base.transformEnvironment(\.expectedTextWidth) { expected in expected?.inset += inset }
  }
}
