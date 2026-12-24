import SwiftUI

/// A rounded background, and optionally a border, for a run of text: a tag's pill or a
/// highlight with rounded ends. A host attaches it to an `AttributedString` run; `TextBuilder`
/// carries it into the text's layout, and the fragment draws it behind the run's bounds,
/// one shape per line the run spans.
public struct RoundedRunBackground: Hashable, Sendable {
  public let color: Color
  public let cornerRadius: CGFloat
  public let horizontalPadding: CGFloat
  public let borderColor: Color?
  public let borderWidth: CGFloat

  public init(color: Color, cornerRadius: CGFloat, horizontalPadding: CGFloat = 2, borderColor: Color? = nil, borderWidth: CGFloat = 0) {
    self.color = color
    self.cornerRadius = cornerRadius
    self.horizontalPadding = horizontalPadding
    self.borderColor = borderColor
    self.borderWidth = borderWidth
  }
}

/// Attaches a `RoundedRunBackground` to a run.
public enum RoundedRunBackgroundAttribute: AttributedStringKey {
  public typealias Value = RoundedRunBackground
  public static let name = "Textual.RoundedRunBackground"
}

struct RoundedRunBackgroundText: TextAttribute {
  let background: RoundedRunBackground
  /// For an attachment, how far its font's text reaches around the baseline: what the background
  /// behind it covers, whatever the attachment's own height. Nil for text, whose run says.
  let attachmentFontExtent: FontVerticalExtent?
}

/// Draws the rounded backgrounds of a fragment's marked runs, behind its text. A background is as
/// tall as its text, as a Web page draws an inline element's background: a formula taller than
/// that stands out of it, rather than making the background taller along the whole line.
struct RoundedRunBackgrounds: ViewModifier {
  /// Whether the text has a run with a rounded background; without one, its layout is not read.
  let isNeeded: Bool
  let mark: TextFragmentMark

  func body(content: Content) -> some View {
    // Graphite patch 46: whoever reads the text's layout is updated in every frame the text moves in, so a text with
    // no such run makes no reader of it, not only no geometry.
    if isNeeded {
      withBackgrounds(content)
    } else {
      content
    }
  }

  private func withBackgrounds(_ content: Content) -> some View {
    // Graphite patch 58: the layout is kept once read, not read in every frame the text moves in.
    Text.LayoutKey._delay { layouts in
      content.background {
        KeptTextLayoutReader(layouts: layouts, mark: mark) { layout, origin in
          let shapes = Self.shapes(in: layout, origin: origin)
          if !shapes.isEmpty {
            // Shapes, not a `Canvas`: a canvas draws through RenderBox, which starts a Metal
            // device that holds about 200 MB while a note scrolls (Graphite patch 19).
            ZStack(alignment: .topLeading) {
              ForEach(shapes.indices, id: \.self) { index in
                let shape = shapes[index]
                let rectangle = RoundedRectangle(cornerRadius: min(shape.background.cornerRadius, shape.frame.height / 2, shape.frame.width / 2))
                rectangle.fill(shape.background.color)
                  .overlay {
                    if let borderColor = shape.background.borderColor, shape.background.borderWidth > 0 {
                      rectangle.stroke(borderColor, lineWidth: shape.background.borderWidth)
                    }
                  }
                  .frame(width: shape.frame.width, height: shape.frame.height)
                  .offset(x: shape.frame.minX, y: shape.frame.minY)
              }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
          }
        }
      }
    }
  }

  /// One frame per line and background: neighbouring runs with the same background (a tag
  /// split by a style change) are joined.
  private static func shapes(in layout: Text.Layout, origin: CGPoint) -> [(frame: CGRect, background: RoundedRunBackground)] {
    var shapes: [(frame: CGRect, background: RoundedRunBackground)] = []
    for line in layout {
      var current: (frame: CGRect, background: RoundedRunBackground)?
      for run in line {
        guard let marked = run[RoundedRunBackgroundText.self] else {
          if let finished = current { shapes.append(finished); current = nil }
          continue
        }
        let background = marked.background
        let bounds = backgroundBounds(of: run, attachmentFontExtent: marked.attachmentFontExtent, baseline: line.typographicBounds.origin.y)
          .offsetBy(dx: origin.x, dy: origin.y)
        if let existing = current, existing.background == background {
          current = (existing.frame.union(bounds), background)
        } else {
          if let finished = current { shapes.append(finished) }
          current = (bounds, background)
        }
      }
      if let finished = current { shapes.append(finished) }
    }
    return shapes.map { shape in (shape.frame.insetBy(dx: -shape.background.horizontalPadding, dy: 0), shape.background) }
  }

  private static func backgroundBounds(of run: Text.Layout.Run, attachmentFontExtent: FontVerticalExtent?, baseline: CGFloat) -> CGRect {
    let bounds = run.contentBounds
    guard let attachmentFontExtent else { return bounds }
    return CGRect(
      x: bounds.minX,
      y: baseline - attachmentFontExtent.ascent,
      width: bounds.width,
      height: attachmentFontExtent.ascent + attachmentFontExtent.descent
    )
  }
}
