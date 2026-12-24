import Foundation

extension Math {
  final class Inner: Atom {
    var innerList: AtomList?

    var leftBoundary: Atom? {
      didSet {
        if let leftBoundary, leftBoundary.type != .boundary {
          assertionFailure("Left boundary must be of type 'boundary'")
          self.leftBoundary = nil
        }
      }
    }

    var rightBoundary: Atom? {
      didSet {
        if let rightBoundary, rightBoundary.type != .boundary {
          assertionFailure("Right boundary must be of type 'boundary'")
          self.rightBoundary = nil
        }
      }
    }

    override var description: String {
      [
        "\\inner",
        leftBoundary.map { "[\($0.nucleus)]" },
        innerList.map { "{\($0)}" },
        rightBoundary.map { "[\($0.nucleus)]" },
        superscript.map { "^{\($0)}" },
        `subscript`.map { "_{\($0)}" },
      ]
      .compactMap(\.self)
      .joined()
    }

    override var finalized: Math.Atom {
      let finalized = super.finalized

      if let inner = finalized as? Inner {
        inner.innerList = inner.innerList?.finalized
      }

      return finalized
    }

    /// Graphite patch 28: how many pairs stand inside one another, this one included, counted up to `limit`.
    func pairDepth(upTo limit: Int) -> Int {
      Self.pairDepth(of: innerList, upTo: limit - 1) + 1
    }

    private static func pairDepth(of list: AtomList?, upTo limit: Int) -> Int {
      guard limit > 0, let list else { return 0 }
      return list.atoms.reduce(0) { deepest, atom in
        let depth =
          switch atom {
          case let inner as Inner: inner.pairDepth(upTo: limit)
          case let color as Color: pairDepth(of: color.innerList, upTo: limit)
          case let color as TextColor: pairDepth(of: color.innerList, upTo: limit)
          case let box as ColorBox: pairDepth(of: box.innerList, upTo: limit)
          default: 0
          }
        return max(deepest, depth)
      }
    }

    init(_ inner: Inner) {
      self.innerList = inner.innerList.map { AtomList($0) }
      self.leftBoundary = inner.leftBoundary.map { $0.copy() }
      self.rightBoundary = inner.rightBoundary.map { $0.copy() }

      super.init(inner)
    }

    init(
      innerList: AtomList? = nil,
      leftBoundary: Atom? = nil,
      rightBoundary: Atom? = nil
    ) {
      self.innerList = innerList
      self.leftBoundary = leftBoundary
      self.rightBoundary = rightBoundary

      super.init(type: .inner)
    }
  }
}
