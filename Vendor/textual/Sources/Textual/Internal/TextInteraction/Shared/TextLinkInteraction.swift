import SwiftUI

// MARK: - Overview
//
// `TextLinkInteraction` adds lightweight link tapping to a `Text` fragment.
//
// SwiftUI resolves a `Text.Layout` for each fragment and publishes it through the `Text.LayoutKey`
// preference. This modifier reads the anchored layout, converts tap locations to layout-local
// coordinates, and looks for the first run whose typographic bounds contains the tap. When a run
// has a link there, the modifier invokes the environment’s `openURL` action.

struct TextLinkInteraction: ViewModifier {
  @Environment(\.openURL) private var openURL
  /// Graphite patch: whether the text has a link; without one, its layout is not read.
  let isNeeded: Bool

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_LINKS
      // Graphite patch 46: whoever reads the text's layout is updated in every frame the text moves in, so a text with
      // no link makes no reader of it, not only no geometry.
      if isNeeded {
        content
          .overlayPreferenceValue(Text.LayoutKey.self) { value in
            if let anchoredLayout = value.first {
              GeometryReader { geometry in
                let origin = geometry[anchoredLayout.origin]
                Color.clear
                  // Graphite patch: attachments that take their own touches are holes in
                  // the tap area, so their views, drawn under it, receive them.
                  .contentShape(
                    LinkTapArea(holes: Self.framesOfAttachmentsTakingTheirOwnTouches(in: anchoredLayout.layout, origin: origin)),
                    eoFill: true
                  )
                  .gesture(
                    tap(
                      origin: origin,
                      layout: anchoredLayout.layout
                    )
                  )
              }
            }
          }
      } else {
        content
      }
    #else
      content
    #endif
  }

  #if TEXTUAL_ENABLE_LINKS
    /// Graphite patch: where the attachments that take their own touches are drawn, in the
    /// fragment's coordinates.
    static func framesOfAttachmentsTakingTheirOwnTouches(in layout: Text.Layout, origin: CGPoint) -> [CGRect] {
      layout.flatMap(\.self).compactMap { run in
        guard let attachment = run.attachment, attachment.takesItsOwnTouches else { return nil }
        return run.contentBounds.offsetBy(dx: origin.x, dy: origin.y)
      }
    }

    private func tap(origin: CGPoint, layout: Text.Layout) -> some Gesture {
      SpatialTapGesture()
        .onEnded { value in
          let localPoint = CGPoint(
            x: value.location.x - origin.x,
            y: value.location.y - origin.y
          )
          let runs = layout.flatMap(\.self)
          let run = runs.first { run in
            run.contentBounds.contains(localPoint)
          }
          // Graphite patch: a formula may hold links of its own.
          guard let link = run?.link(at: localPoint) else {
            return
          }
          openURL(link.url)
        }
    }
  #endif
}

#if TEXTUAL_ENABLE_LINKS
  /// Graphite patch: the fragment less its holes; filled even-odd, each hole is left out.
  struct LinkTapArea: Shape {
    let holes: [CGRect]

    func path(in rect: CGRect) -> Path {
      var path = Path(rect)
      for hole in holes {
        path.addRect(hole)
      }
      return path
    }
  }
#endif
