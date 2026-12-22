import SwiftUI

// MARK: - Overview
//
// Attachments are stored in attributed content as a `Textual.Attachment` attribute, but SwiftUI
// `Text` can’t embed arbitrary views. The rendering pipeline converts these runs into placeholder
// `Text` segments and uses an overlay to draw the real views at the resolved layout positions.
//
// `AttachmentAttribute` is attached to the placeholder runs during `Text` construction. It carries:
// - the original attachment value (type-erased as `AnyAttachment`)
// - the run's `PresentationIntent` (used by formatters and higher-level rendering)
// - Graphite patch: for an attachment that hangs below the baseline, where it goes on its placeholder
// - Graphite patch: the links inside the attachment, with their frames in it
//
// `Text.Layout.Run` exposes lightweight accessors so overlay code can discover attachments without
// reaching back into the original attributed string.

struct AttachmentAttribute: TextAttribute {
  var attachment: AnyAttachment
  var presentationIntent: PresentationIntent?
  var hangingPlacement: HangingAttachmentPlacement?
  var links: [AttachmentLink]

  init(
    _ attachment: AnyAttachment,
    presentationIntent: PresentationIntent?,
    hangingPlacement: HangingAttachmentPlacement?,
    links: [AttachmentLink] = []
  ) {
    self.attachment = attachment
    self.presentationIntent = presentationIntent
    self.hangingPlacement = hangingPlacement
    self.links = links
  }
}

extension Text.Layout.Run {
  var attachment: AnyAttachment? {
    self[AttachmentAttribute.self]?.attachment
  }

  var attachmentPresentationIntent: PresentationIntent? {
    self[AttachmentAttribute.self]?.presentationIntent
  }

  /// Graphite patch: where this run's content is. It is the run's typographic bounds, except for
  /// an attachment that hangs below the baseline, which is not where its placeholder is.
  var contentBounds: CGRect {
    let bounds = typographicBounds.rect
    return self[AttachmentAttribute.self]?.hangingPlacement?.frame(onPlaceholderBounds: bounds) ?? bounds
  }

  /// Graphite patch: the link at `point` of this run and its frame, in the layout's coordinates: one inside the run's
  /// attachment, or the run's own.
  func link(at point: CGPoint) -> (url: URL, frame: CGRect)? {
    let bounds = contentBounds
    guard bounds.contains(point) else { return nil }
    for link in self[AttachmentAttribute.self]?.links.reversed() ?? [] {
      let frame = link.frame.offsetBy(dx: bounds.minX, dy: bounds.minY)
      if frame.contains(point) { return (link.url, frame) }
    }
    return url.map { url in (url, bounds) }
  }
}
