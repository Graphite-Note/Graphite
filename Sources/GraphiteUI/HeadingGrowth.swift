/**
 * File: HeadingGrowth.swift
 * -------------------------
 * Layer: UI
 * Description: How far a note's headings and inline title grow past its text: in full on the iPad and the Mac, a
 *              step smaller on the phone (the title at 1.5 times the text), and on the phone at the accessibility text
 *              sizes held to about 1.4 times the text so a heading does not fill the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI

/// How much larger than the note's text its headings and inline title are drawn. The text itself always follows the
/// chosen size; only the step from the text to a heading is held back.
enum HeadingGrowth: Equatable, Sendable {
    /// The heading's own scale (`HeadingTypography`, `InlineTitleStyle`), as on the iPad, the Mac, in a printed PDF
    /// and on a slide.
    case full
    /// The phone at the ordinary text sizes: each of Graphite's own steps above the text is two thirds as large, so the
    /// title is 1.5 times the text and stays above the first-level heading at 1.4. Sizes a theme sets are kept.
    case compact
    /// The phone at the accessibility text sizes: each heading's step above the text is a little over half as large,
    /// so the levels still differ, and none is more than `restrainedMaximumScale` times the text. At the largest size
    /// "Welcome to the Graphite Guide" took four lines of a phone's screen as a first-level heading.
    case restrained

    /// The largest a heading or the inline title is drawn while restrained, as a multiple of the note's text size.
    static let restrainedMaximumScale: CGFloat = 1.4
    /// The share of a heading's step above the text kept while restrained.
    static let restrainedStepShare: CGFloat = 0.55
    /// The share of the step of Graphite's own sizes kept while compact: the title's 0.75 becomes 0.5.
    static let compactStepShare: CGFloat = 2.0 / 3.0

    /// The growth for a note shown at `dynamicTypeSize`: full on the iPad and the Mac; on a phone compact, and
    /// restrained at the accessibility sizes.
    static func shown(isPhone: Bool, dynamicTypeSize: DynamicTypeSize) -> HeadingGrowth {
        guard isPhone else { return .full }
        return dynamicTypeSize.isAccessibilitySize ? .restrained : .compact
    }

    /// The growth a view draws with: the one set for it (`headingGrowth`), else this device's at `dynamicTypeSize`, so
    /// the blocks Live Preview hosts, which inherit nothing from the pane, size their headings as the note does.
    @MainActor
    static func shown(setFor setGrowth: HeadingGrowth?, dynamicTypeSize: DynamicTypeSize) -> HeadingGrowth {
        setGrowth ?? shown(isPhone: SettingsDevice.current == .phone, dynamicTypeSize: dynamicTypeSize)
    }

    /// `scale` (a multiple of the text size) as drawn: unchanged in full; a step smaller while compact, unless a theme
    /// set it; held back while restrained, a theme's too. A scale not above the text stays as it is.
    func scale(_ scale: CGFloat, isSetByTheme: Bool = false) -> CGFloat {
        switch self {
        case .full:
            return scale
        case .compact:
            guard !isSetByTheme, scale > 1 else { return scale }
            return 1 + (scale - 1) * Self.compactStepShare
        case .restrained:
            guard scale > 1 else { return scale }
            return min(1 + (scale - 1) * Self.restrainedStepShare, Self.restrainedMaximumScale)
        }
    }
}

extension EnvironmentValues {
    /// The growth of headings in the reading view and the blocks it draws: set by the note's pane, and to full by a
    /// printed page and a slide; nil leaves it to the device and the text size (`HeadingGrowth.shown(setFor:)`).
    @Entry var headingGrowth: HeadingGrowth? = nil
}
