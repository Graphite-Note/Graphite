/**
 * File: FirstViewInTree.swift
 * ---------------------------
 * Layer: Tests
 * Description: Finds the first view of a kind in a window's views, visiting each view at most once, so a benchmark
 *              that looks for one while it measures adds as little work as it can.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(macOS)
import AppKit

extension NSView {
    /// This view or the first one below it of the kind asked for, depth first. A plain loop on purpose: `first` of a
    /// `lazy.compactMap` asks for its element twice, so a search written with it does its work twice again at every
    /// level above the view it finds.
    func firstView<Wanted: NSView>(of kind: Wanted.Type) -> Wanted? {
        if let wanted = self as? Wanted { return wanted }
        for subview in subviews {
            if let wanted = subview.firstView(of: kind) { return wanted }
        }
        return nil
    }
}
#endif
