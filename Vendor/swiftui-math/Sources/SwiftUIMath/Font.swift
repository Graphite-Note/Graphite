import SwiftUI

extension Math {
  /// Identifies a math font and size used for typesetting.
  public struct Font: Hashable, Sendable {
    /// Known math font names bundled with the package.
    public struct Name: Hashable, Sendable, RawRepresentable, ExpressibleByStringLiteral {
      /// The raw font name used in the bundle.
      public let rawValue: String

      /// Creates a name from a raw font string.
      public init(rawValue: String) {
        self.rawValue = rawValue
      }

      /// Creates a name from a string literal.
      public init(stringLiteral value: StringLiteralType) {
        self.rawValue = value
      }
    }

    /// The bundled font name.
    public let name: Name
    /// The font size in points.
    public let size: CGFloat

    /// Creates a font configuration.
    public init(name: Name, size: CGFloat) {
      self.name = name
      self.size = size
    }
  }
}

extension Math.Font.Name {
  /// Latin Modern Math.
  public static let latinModern: Self = "latinmodern-math"
  // GRAPHITE PATCH 25: the other eleven fonts are not bundled.
}

extension View {
  /// Sets the math font used by ``Math`` views in this hierarchy.
  public func mathFont(_ font: Math.Font) -> some View {
    environment(\.mathFont, font)
  }
}

extension EnvironmentValues {
  @Entry var mathFont = Math.Font(name: .latinModern, size: 20)
}
