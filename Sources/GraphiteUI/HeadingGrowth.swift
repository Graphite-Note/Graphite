/**
 * File: HeadingGrowth.swift
 * -------------------------
 * Layer: UI
 * Description: How far a note's headings and inline title grow past its text: in full, or, on the phone at the
 *              accessibility text sizes, held to about 1.4 times the text so a heading does not fill the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import SwiftUI

/// How much larger than the note's text its headings and inline title are drawn. The text itself always follows the
/// chosen size; only the step from the text to a heading is held back.
enum HeadingGrowth: Equatable, Sendable {
    /// The heading's own scale (`HeadingTypography`, `InlineTitleStyle`), as on the iPad, the Mac and the phone at the
    /// ordinary text sizes.
    case full
    /// The phone at the accessibility text sizes: each heading's step above the text is a little over half as large,
    /// so the levels still differ, and none is more than `restrainedMaximumScale` times the text. At the largest size
    /// "Welcome to the Graphite Guide" took four lines of a phone's screen as a first-level heading.
    case restrained

    /// The largest a heading or the inline title is drawn while restrained, as a multiple of the note's text size.
    static let restrainedMaximumScale: CGFloat = 1.4
    /// The share of a heading's step above the text kept while restrained.
    static let restrainedStepShare: CGFloat = 0.55

    /// The growth for a note shown at `dynamicTypeSize`: restrained on a phone at the accessibility sizes, full elsewhere.
    static func shown(isPhone: Bool, dynamicTypeSize: DynamicTypeSize) -> HeadingGrowth {
        isPhone && dynamicTypeSize.isAccessibilitySize ? .restrained : .full
    }

    /// `scale` (a multiple of the text size) as drawn: unchanged in full, held back while restrained. A theme's scale
    /// smaller than the text stays as it is.
    func scale(_ scale: CGFloat) -> CGFloat {
        switch self {
        case .full:
            return scale
        case .restrained:
            guard scale > 1 else { return scale }
            return min(1 + (scale - 1) * Self.restrainedStepShare, Self.restrainedMaximumScale)
        }
    }
}

extension EnvironmentValues {
    /// The growth of headings in the reading view and the blocks it draws; set by the note's pane.
    @Entry var headingGrowth: HeadingGrowth = .full
}
