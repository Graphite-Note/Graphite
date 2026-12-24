import SwiftUI

// MARK: - Overview
//
// `AttachmentOverlay` renders attachment views using resolved `Text.Layout` geometry.
//
// It’s applied at the text fragment level. The fragment exposes the resolved layout through the
// `Text.LayoutKey` preference; this modifier reads the anchored layout, converts its anchor to a
// concrete origin using `GeometryReader`, and installs an `AttachmentView` that draws attachments
// at their run bounds.

struct AttachmentOverlay: ViewModifier {
  let attachments: Set<AnyAttachment>
  let mark: TextFragmentMark

  func body(content: Content) -> some View {
    // Graphite patch 61: plain formulas are one shape, drawn from the kept layout; the others are views.
    let attachmentsShownAsViews = attachments.filter { attachment in !attachment.isPlainInlineFormula }
    content
      .modifier(PlainInlineFormulasOverlay(isNeeded: attachmentsShownAsViews.count < attachments.count, mark: mark))
      .modifier(AttachmentViewsOverlay(attachments: attachmentsShownAsViews))
  }
}

private struct PlainInlineFormulasOverlay: ViewModifier {
  let isNeeded: Bool
  let mark: TextFragmentMark

  func body(content: Content) -> some View {
    if isNeeded {
      Text.LayoutKey._delay { layouts in
        content.overlay {
          KeptTextLayoutReader(layouts: layouts, mark: mark) { layout, origin in PlainInlineFormulas(layout: layout, origin: origin) }
        }
      }
    } else {
      content
    }
  }
}

private struct AttachmentViewsOverlay: ViewModifier {
  let attachments: Set<AnyAttachment>

  func body(content: Content) -> some View {
    // Graphite patch 46: whoever reads the text's layout is updated in every frame the text moves in, so a text with
    // no attachment makes no reader of it, not only no geometry.
    if !attachments.isEmpty {
      content
        .overlayPreferenceValue(Text.LayoutKey.self) { value in
          if let anchoredLayout = value.first {
            GeometryReader { geometry in
              AttachmentView(
                attachments: attachments,
                origin: geometry[anchoredLayout.origin],
                layout: anchoredLayout.layout
              )
            }
            .placedFromTheLeft()
          }
        }
    } else {
      content
    }
  }
}
