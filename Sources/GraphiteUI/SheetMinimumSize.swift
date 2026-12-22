/**
 * File: SheetMinimumSize.swift
 * ----------------------------
 * Layer: UI
 * Description: The one way a sheet asks for a minimum size: on the Mac only, where a sheet fits its content, and never
 *              on an iPhone, in Slide Over or in a narrow split, where it takes the width it is given. A Mac sheet's
 *              least height is never more than its screen shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/11/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif

extension View {
    /// Gives a sheet the least size it is laid out at on the Mac. An iOS sheet is 375 to 440 points wide on a phone
    /// and as narrow in Slide Over, and a minimum of 340 to 520 points pushed its Cancel and title bar off the screen
    /// (HUNT-271, HUNT-272); the iPad's form sheet and a phone's page sheet size themselves.
    func sheetMinimumSize(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width, minHeight: MacSheetHeight.fitting(height))
        #else
        self
        #endif
    }

    /// The least and the first size of a sheet on the Mac, which opens a sheet at its ideal size. An iOS sheet takes
    /// the room it is given: a minimum of 420 to 480 points of height was taller than a phone held sideways (HUNT-272).
    func sheetSize(minimumWidth: CGFloat, idealWidth: CGFloat, minimumHeight: CGFloat, idealHeight: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: minimumWidth, idealWidth: idealWidth, minHeight: MacSheetHeight.fitting(minimumHeight), idealHeight: idealHeight)
        #else
        self
        #endif
    }
}

#if os(macOS)
/// The least height a Mac sheet may ask for. The system makes a sheet no taller than its screen shows between the menu bar
/// and the Dock, and cuts what asks for more at its top and bottom, where a sheet has its buttons: at the display size for
/// larger text a small MacBook shows about 550 points.
enum MacSheetHeight {
    @MainActor static func fitting(_ height: CGFloat) -> CGFloat {
        fitting(height, visibleScreenHeight: NSScreen.main?.visibleFrame.height)
    }

    /// `height`, or what the screen shows when that is less; as it is when no screen is connected.
    static func fitting(_ height: CGFloat, visibleScreenHeight: CGFloat?) -> CGFloat {
        guard let visibleScreenHeight, visibleScreenHeight > 0 else { return height }
        return min(height, visibleScreenHeight)
    }
}
#endif
