/**
 * File: SideBars.swift
 * --------------------
 * Layer: UI
 * Description: Where the system stands the window's bars: at the top and the bottom, or in a column on one side, as on
 *              iPhone Duo's closed display and on its open one held in landscape.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension EnvironmentValues {
    /// The side of the window the system stands its bars on (`toolbarVerticalEdge`), nil while they are at the top and the
    /// bottom: every iPad and Mac, every iPhone but the Duo, and the Duo open and upright. No view asks which device it is
    /// on or how the device is held. The left side is one too: closed with the camera on the left, and the left one of two
    /// apps side by side.
    var sideBarsEdge: HorizontalEdge? {
        #if os(iOS)
        if #available(iOS 27.1, *) { return toolbarVerticalEdge }
        #endif
        return nil
    }
}

#if canImport(UIKit)
extension UITraitCollection {
    /// `sideBarsEdge` for UIKit's views: whether the system stands the window's bars on a side.
    var standsBarsOnSide: Bool {
        if #available(iOS 27.1, *) { return verticalBarEdge != .unspecified }
        return false
    }
}
#endif
