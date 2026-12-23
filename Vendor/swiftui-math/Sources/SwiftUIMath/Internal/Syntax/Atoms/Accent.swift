import Foundation

extension Math {
  final class Accent: Atom {
    var innerList: AtomList?
    /// Graphite patch 27: `\widehat` and `\widetilde` are as wide as their list; the others keep their size.
    var isStretchy = false

    override var finalized: Math.Atom {
      let finalized = super.finalized

      if let accent = finalized as? Accent {
        accent.innerList = accent.innerList?.finalized
      }

      return finalized
    }

    init(_ accent: Accent) {
      self.innerList = accent.innerList.map { AtomList($0) }
      self.isStretchy = accent.isStretchy
      super.init(accent)
    }

    init(value: String = "", innerList: AtomList? = nil) {
      self.innerList = innerList
      super.init(type: .accent, nucleus: value)
    }
  }
}
