/**
 * File: LargeOperator.swift
 * -------------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: The atom of a large operator and how its limits are set.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 02/11/2026
 */

import Foundation

extension Math {
  final class LargeOperator: Atom {
    var limits: Bool
    /// Graphite patch: `\limits` was written. Without it, `limits` stacks them in display style only.
    var stacksLimitsInEveryStyle = false
    /// Graphite patch: what `\mathop{…}` makes an operator of, in place of a symbol or a name.
    var base: AtomList?

    override var finalized: Math.Atom {
      let finalized = super.finalized
      if let largeOperator = finalized as? LargeOperator {
        largeOperator.base = largeOperator.base?.finalized
      }
      return finalized
    }

    init(_ largeOperator: LargeOperator) {
      self.limits = largeOperator.limits
      self.stacksLimitsInEveryStyle = largeOperator.stacksLimitsInEveryStyle
      self.base = largeOperator.base.map { AtomList($0) }
      super.init(largeOperator)
    }

    init(limits: Bool = false) {
      self.limits = limits
      super.init(type: .largeOperator)
    }

    convenience init(base: AtomList) {
      self.init(limits: true)
      self.base = base
    }
  }
}
