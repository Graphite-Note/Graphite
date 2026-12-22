import SwiftUI

/// Determines how text selection affects an attachment.
public enum AttachmentSelectionStyle: Sendable {
  /// Treats the attachment as inline text.
  ///
  /// Use this for glyph-like attachments (for example, custom emoji) that should not be dimmed
  /// when selected.
  case text

  /// Treats the attachment as an embedded object.
  ///
  /// Use this for object-like attachments (for example, images). On macOS, when the attachment is
  /// part of the selected range, Textual dims the rendered attachment view.
  case object
}

/// Provides a view that can be embedded inline in attributed text.
///
/// Attachments are resolved from markup and rendered inline by Textual. Use attachments to
/// display images, custom emoji, or other inline views that should participate in text layout.
public protocol Attachment: Sendable, Hashable, CustomStringConvertible {
  associatedtype Body: View

  /// Controls how text selection affects the attachment.
  ///
  /// The default implementation returns `.object`.
  var selectionStyle: AttachmentSelectionStyle { get }

  /// The view to render for this attachment.
  @ViewBuilder @MainActor var body: Body { get }

  /// Returns a baseline offset for the attachment.
  ///
  /// The default implementation returns `0`.
  func baselineOffset(in environment: TextEnvironmentValues) -> CGFloat

  /// Returns the attachment size for the given proposal.
  func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize

  /// Graphite patch: whether the attachment's view takes its own taps and clicks, as a
  /// player's buttons do. Link tapping then leaves the attachment's frame to it; text
  /// selection does too where the view reports it with `textual.excludedFromTextInteraction()`.
  ///
  /// The default implementation returns `false`: a tap on the attachment follows its link.
  var takesItsOwnTouches: Bool { get }

  /// Graphite patch: whether `links(in:environment:)` may give links.
  ///
  /// The default implementation returns `false`.
  var hasLinks: Bool { get }

  /// Graphite patch: the parts of the attachment that are links, such as the `\href` of a formula,
  /// when it is drawn in `size`. A link inside another comes after it.
  ///
  /// The default implementation returns none.
  func links(in size: CGSize, environment: TextEnvironmentValues) -> [AttachmentLink]

  /// Returns a PNG representation of the attachment, if available.
  ///
  /// Implement this to provide PNG-encoded data for serialization, copy/paste,
  /// or export workflows. The default implementation returns `nil`.
  func pngData() -> Data?
}

/// Graphite patch: a part of an attachment that is a link, and its frame in the attachment.
public struct AttachmentLink: Hashable, Sendable {
  public let url: URL
  public let frame: CGRect

  public init(url: URL, frame: CGRect) {
    self.url = url
    self.frame = frame
  }
}

extension Attachment {
  public var selectionStyle: AttachmentSelectionStyle {
    .object
  }

  public func baselineOffset(in _: TextEnvironmentValues) -> CGFloat {
    0
  }

  public func pngData() -> Data? {
    nil
  }

  public var takesItsOwnTouches: Bool {
    false
  }

  public var hasLinks: Bool {
    false
  }

  public func links(in _: CGSize, environment _: TextEnvironmentValues) -> [AttachmentLink] {
    []
  }
}

/// A type-erased ``Attachment``.
///
/// Textual uses `AnyAttachment` to store heterogeneous attachments in attributed content.
public struct AnyAttachment: Attachment {
  let base: any Attachment

  /// Creates a type-erased attachment from a concrete attachment.
  public init(_ base: some Attachment) {
    if let base = base as? AnyAttachment {
      self = base
    } else {
      self.base = base
    }
  }

  /// Creates a type-erased attachment from an existential value.
  public init(_ base: any Attachment) {
    self.base = base
  }

  public var description: String {
    base.description
  }

  public var selectionStyle: AttachmentSelectionStyle {
    base.selectionStyle
  }

  public var takesItsOwnTouches: Bool {
    base.takesItsOwnTouches
  }

  public var hasLinks: Bool {
    base.hasLinks
  }

  public func links(in size: CGSize, environment: TextEnvironmentValues) -> [AttachmentLink] {
    base.links(in: size, environment: environment)
  }

  public var body: AnyView {
    AnyView(base.body)
  }

  public func baselineOffset(in environment: TextEnvironmentValues) -> CGFloat {
    base.baselineOffset(in: environment)
  }

  public func sizeThatFits(
    _ proposal: ProposedViewSize,
    in environment: TextEnvironmentValues
  ) -> CGSize {
    base.sizeThatFits(proposal, in: environment)
  }

  public func pngData() -> Data? {
    base.pngData()
  }

  public static func == (lhs: Self, rhs: Self) -> Bool {
    AnyHashable(lhs.base) == AnyHashable(rhs.base)
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(base)
  }
}
