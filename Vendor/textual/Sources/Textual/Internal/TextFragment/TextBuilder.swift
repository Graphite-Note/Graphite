import SwiftUI

// MARK: - Overview
//
// TextBuilder constructs SwiftUI.Text from attributed content with inline attachments.
// It caches Text values keyed by attachment sizes to avoid unnecessary rebuilds during
// resize. When the container size changes, attachment sizes are recomputed and the cache
// is consulted. If the new sizes hash to the same key, the cached Text is reused.
//
// The cache key is derived from the hash of [AttachmentKey: CGSize]. Since attachment
// sizes often remain constant or repeat during incremental resize (e.g., window resizing),
// this compact key enables effective caching without storing the full proposal or
// attributed string. The cache has a count limit of 10 to prevent unbounded growth.
//
// Runs with attachments are converted to placeholder images sized by the attachment's
// sizeThatFits(_:in:) result, or for one that hangs below the baseline by its
// HangingAttachmentPlacement (Graphite patch 22). Placeholders are tagged with AttachmentAttribute
// so overlays can identify and render the actual attachment views at the resolved layout positions.

extension TextFragment {
  @MainActor @Observable final class TextBuilder {
    var text: Text
    /// Graphite patch 58: how often the text was built again for other sizes of its attachments (`TextFragmentMark`).
    @ObservationIgnored private(set) var buildCount = 0

    @ObservationIgnored private let content: Content
    // Graphite patch 42: the cache is made the first time the attachments' sizes change; a text
    // without attachments, as most are, never needs it.
    @ObservationIgnored private var madeCache: NSCache<KeyBox<[AttachmentKey: CGSize]>, Box<Text>>?
    @ObservationIgnored private let builtText: Text
    @ObservationIgnored private let builtSizes: [AttachmentKey: CGSize]
    // Graphite patch: the attachment sizes `text` was built with. The container's size reported
    // with sizes the text already has set `text` again, which, observed, drew it again.
    @ObservationIgnored private var attachmentSizes: [AttachmentKey: CGSize]

    // Graphite patch: `attachmentProposal` sizes the attachments from the start, so a
    // fragment built again inside a table cell keeps the sizes its column gives them.
    init(
      _ content: Content,
      attachmentProposal: ProposedViewSize = .unspecified,
      environment: TextEnvironmentValues
    ) {
      let attachmentSizes = content.attachmentSizes(for: attachmentProposal, in: environment)

      let text = Text(
        attributedString: content,
        attachmentSizes: attachmentSizes,
        in: environment
      )
      self.text = text
      self.content = content
      self.attachmentSizes = attachmentSizes
      self.builtText = text
      self.builtSizes = attachmentSizes
      self.madeCache = nil
    }

    private var cache: NSCache<KeyBox<[AttachmentKey: CGSize]>, Box<Text>> {
      if let madeCache { return madeCache }
      let cache = NSCache<KeyBox<[AttachmentKey: CGSize]>, Box<Text>>()
      cache.countLimit = 10
      cache.setObject(Box(builtText), forKey: KeyBox(builtSizes))
      madeCache = cache
      return cache
    }

    func sizeChanged(_ size: CGSize, environment: TextEnvironmentValues) {
      proposalChanged(.init(size), environment: environment)
    }

    func proposalChanged(_ proposal: ProposedViewSize, environment: TextEnvironmentValues) {
      let attachmentSizes = content.attachmentSizes(for: proposal, in: environment)
      guard attachmentSizes != self.attachmentSizes else { return }
      self.attachmentSizes = attachmentSizes
      buildCount += 1
      let cacheKey = KeyBox(attachmentSizes)

      if let text = cache.object(forKey: cacheKey) {
        self.text = text.wrappedValue
      } else {
        let text = Text(
          attributedString: content,
          attachmentSizes: attachmentSizes,
          in: environment
        )
        cache.setObject(Box(text), forKey: cacheKey)

        self.text = text
      }
    }
  }
}

extension Text {
  /// Graphite patch: text whose attachments have the sizes they take for `attachmentProposal`.
  /// A table measures it to learn how wide a cell's content is; it is never shown, so it
  /// carries no layout for selection, links, or drawing attachments.
  init(
    attributedString: some AttributedStringProtocol,
    attachmentProposal: ProposedViewSize,
    in environment: TextEnvironmentValues
  ) {
    self.init(
      attributedString: attributedString,
      attachmentSizes: attributedString.attachmentSizes(for: attachmentProposal, in: environment),
      in: environment
    )
  }

  fileprivate init(
    attributedString: some AttributedStringProtocol,
    attachmentSizes: [AttachmentKey: CGSize],
    in environment: TextEnvironmentValues
  ) {
    // The font of the fragment, not of the run: a placeholder sets no font of its own.
    let fontLineDescent = attachmentSizes.isEmpty ? 0 : environment.fontLineDescent

    // Graphite patch 63: whether the pieces of a formula need to be kept in their order.
    let isolatesFormulas = attributedString.needsFormulaIsolates(in: environment.layoutDirection)
    var isInsideFormula = false

    let textValues = attributedString.runs.map { run in
      var text: Text

      var runEnvironment = environment
      runEnvironment.font = run.font ?? environment.font

      let key = run.textual.attachment.map {
        AttachmentKey(attachment: $0, font: runEnvironment.font)
      }

      if let key, let size = attachmentSizes[key] {
        // Create placeholder
        let baselineOffset = key.attachment.baselineOffset(in: runEnvironment)
        let hangingPlacement = key.attachment.isSetInALineOfText
          ? HangingAttachmentPlacement(
            attachmentSize: size,
            baselineOffset: baselineOffset,
            fontLineDescent: fontLineDescent
          )
          : nil
        text = Text(placeholderSize: hangingPlacement?.placeholderSize ?? size)
          .baselineOffset(hangingPlacement?.placeholderBaselineOffset ?? baselineOffset)
          .customAttribute(
            AttachmentAttribute(
              key.attachment,
              presentationIntent: run.presentationIntent,
              hangingPlacement: hangingPlacement,
              links: key.attachment.links(in: size, environment: runEnvironment)
            )
          )
      } else {
        text = Text(AttributedString(attributedString[run.range]))
      }

      // Add link attribute for TextLinkInteraction
      if let link = run.link {
        text = text.customAttribute(LinkAttribute(link))
      }

      if let roundedBackground = run[RoundedRunBackgroundAttribute.self] {
        text = text.customAttribute(
          RoundedRunBackgroundText(
            background: roundedBackground,
            attachmentFontExtent: key == nil ? nil : runEnvironment.fontVerticalExtent
          )
        )
      }

      guard isolatesFormulas, key?.attachment.continuesFormula != true else { return text }
      if isInsideFormula { text = Text(verbatim: FormulaDirectionIsolate.end) + text }
      isInsideFormula = key?.attachment.isMathematics == true
      return isInsideFormula
        ? Text(verbatim: FormulaDirectionIsolate.leftToRightStart) + text
        : text
    }

    self = textValues.reduce(Text(verbatim: "")) { partialResult, text in
      partialResult + text
    }
  }

  private init(placeholderSize size: CGSize) {
    self.init(SwiftUI.Image.emptyPlaceholder(size: size))
  }
}

extension SwiftUI.Image {
  /// Graphite patch 62: a picture of `size` with nothing in it, the room an attachment takes in its line.
  ///
  /// `Image(size:renderer:)` is resolved through RenderBox, which starts a Metal device for the first one: about 200 MB
  /// for a second in a note with one formula. On the Mac a mask of one bit for each pixel, none of them painted, takes the
  /// same room, rounded up to half points as SwiftUI rounds it. One clear pixel does not: SwiftUI takes a picture's
  /// proportions from its pixels.
  static func emptyPlaceholder(size: CGSize) -> SwiftUI.Image {
    #if os(macOS)
      if let mask = CGImage.clearMask(size: size, scale: 2) { return SwiftUI.Image(decorative: mask, scale: 2) }
    #endif
    return SwiftUI.Image(size: size) { _ in }
  }
}

#if os(macOS)
  extension CGImage {
    /// A mask that paints nothing, `scale` pixels to a point; nil for an empty size.
    fileprivate static func clearMask(size: CGSize, scale: CGFloat) -> CGImage? {
      let width = Int((size.width * scale).rounded(.up))
      let height = Int((size.height * scale).rounded(.up))
      let bytesPerRow = (width + 7) / 8
      guard width > 0, height > 0, let provider = CGDataProvider(data: Data(count: bytesPerRow * height) as CFData) else { return nil }
      return CGImage(
        maskWidth: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: bytesPerRow, provider: provider,
        decode: [1, 0], shouldInterpolate: false)
    }
  }
#endif

extension AttributedStringProtocol {
  fileprivate func attachmentSizes(
    for proposal: ProposedViewSize, in environment: TextEnvironmentValues
  ) -> [AttachmentKey: CGSize] {
    Dictionary(
      self.runs.compactMap { run in
        guard let attachment = run.textual.attachment else {
          return nil
        }
        var environment = environment
        environment.font = run.font ?? environment.font
        return (
          AttachmentKey(
            attachment: attachment,
            font: environment.font
          ),
          attachment.sizeThatFits(proposal, in: environment)
        )
      },
      uniquingKeysWith: { existing, _ in existing }
    )
  }
}

private struct AttachmentKey: Hashable {
  let attachment: AnyAttachment
  let font: Font?
}
