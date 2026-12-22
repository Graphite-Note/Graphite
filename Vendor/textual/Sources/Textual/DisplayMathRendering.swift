import SwiftUI
@_spi(Textual) private import SwiftUIMath

/// Graphite addition: measures display math for views that lay out a formula themselves
/// (an equation with its number at the edge of the column). Uses the same font and
/// typesetting as block math in ``StructuredText``.
public enum DisplayMathRendering {
  /// The size of a typeset formula. The baseline is `ascent` below its top.
  public typealias Metrics = InlineMathRendering.Metrics

  /// The formula's size on one line, or broken into lines no wider than `width` when
  /// one is given; nil when the LaTeX cannot be typeset.
  public static func metrics(for latex: String, fontSize: CGFloat, fittingWidth width: CGFloat? = nil) -> Metrics? {
    let bounds = Math.typographicBounds(
      for: latex,
      fitting: ProposedViewSize(width: width, height: nil),
      font: font(size: fontSize),
      style: .display
    )
    guard bounds.width > 0 else { return nil }
    return Metrics(width: bounds.width, ascent: bounds.ascent, descent: bounds.descent)
  }

  /// Where the links of the formula's `\href` commands lead, for a host whose view is one accessibility element.
  public static func linkAddresses(in latex: String, fontSize: CGFloat) -> [URL] {
    Math.links(for: latex, fitting: .unspecified, font: font(size: fontSize), style: .display).compactMap { link in
      MathAttachment.url(ofLinkTo: link.address)
    }
  }

  fileprivate static func font(size: CGFloat) -> Math.Font {
    Math.Font(name: .latinModern, size: size)
  }
}

/// Graphite addition: a formula drawn as block math in ``StructuredText`` is: on one line
/// at its natural width, or broken into lines when it is given less.
public struct DisplayMathView: View {
  private let latex: String
  private let fontSize: CGFloat

  public init(latex: String, fontSize: CGFloat) {
    self.latex = latex
    self.fontSize = fontSize
  }

  public var body: some View {
    // `Math` draws its outlines as shapes, not into a `Canvas` (Graphite patch 19); its
    // typesetter keeps a formula on one line in a frame a fraction of a point narrower than
    // it (`DisplayProvider.lineBreakTolerance`), which the canvas symbol was there for.
    DisplayMathSize(latex: latex, fontSize: fontSize) {
      NaturalWidthWhenItFits {
        Math(latex)
          .mathFont(DisplayMathRendering.font(size: fontSize))
          .mathTypesettingStyle(.display)
          // Explicit LaTeX colors take precedence; ordinary formulas keep the surrounding style.
          .mathRenderingMode(latex.contains("\\color") || latex.contains("\\textcolor") ? .multicolor : .monochrome)
      }
    }
    .overlay {
      if latex.contains("\\href") { DisplayMathLinks(latex: latex, fontSize: fontSize) }
    }
  }
}

/// The links `\href` makes in a display formula, over the parts of it they are, opened as a link of the text is.
private struct DisplayMathLinks: View {
  let latex: String
  let fontSize: CGFloat
  @Environment(\.openURL) private var openURL

  var body: some View {
    GeometryReader { geometry in
      let links = Math.links(
        for: latex,
        fitting: ProposedViewSize(geometry.size),
        font: DisplayMathRendering.font(size: fontSize),
        style: .display
      )
      ForEach(links.indices, id: \.self) { index in
        if let url = MathAttachment.url(ofLinkTo: links[index].address) {
          Button {
            openURL(url)
          } label: {
            Color.clear.contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(url.absoluteString)
          .accessibilityRemoveTraits(.isButton)
          .accessibilityAddTraits(.isLink)
          .frame(width: links[index].frame.width, height: links[index].frame.height)
          .offset(x: links[index].frame.minX, y: links[index].frame.minY)
        }
      }
    }
  }
}

/// Gives its subview the size of a display formula: its natural size, or the size it has
/// broken into lines when it is wider than the width offered, as ``MathAttachment`` is sized.
private struct DisplayMathSize: Layout {
  let latex: String
  let fontSize: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let naturalMetrics = DisplayMathRendering.metrics(for: latex, fontSize: fontSize) else { return .zero }
    guard let width = proposal.width, naturalMetrics.width > width + MathAttachment.naturalWidthTolerance,
      let fittedMetrics = DisplayMathRendering.metrics(for: latex, fontSize: fontSize, fittingWidth: width)
    else { return CGSize(width: naturalMetrics.width, height: naturalMetrics.ascent + naturalMetrics.descent) }
    return CGSize(width: fittedMetrics.width, height: fittedMetrics.ascent + fittedMetrics.descent)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}
