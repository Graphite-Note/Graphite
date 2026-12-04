/**
 * File: WelcomeTourPhonePageView.swift
 * ------------------------------------
 * Layer: UI
 * Description: One page of the iPhone's welcome tour, laid out to the screen's width at every width and text size: the
 *              drawn picture scaled down to fit, the heading, the points and, on the last page, the buttons to go on.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

import SwiftUI

/// The words and picture of an iPhone page, without the scrolling around them. Nothing in it is wider than what it is
/// offered: the picture shrinks to the width (it is drawn at one size, as a screenshot is), and every text wraps. An
/// iPhone on TestFlight showed the tour wider than its screen on 2026-12-02 (the footer was; see `WelcomeTour.footer`);
/// `WelcomeTourPhoneLayoutTests` lay each page out at the iPhones' widths and check that it fits.
struct WelcomeTourPhonePageLayout: View {
    let content: WelcomeTourPageContent
    let picture: WelcomeTourPhonePicture?
    /// What the last page's buttons create a vault or open a folder with.
    var vaultActions: WelcomeTourVaultActions?
    /// Set on the last page: what its buttons call once a vault opens.
    var closeTourForVault: (() -> Void)?

    /// The side margin of a phone page, the system's standard margin of a large iPhone.
    static let sideMargin: CGFloat = 20
    /// How wide the column grows on a phone held sideways.
    static let maximumWidth: CGFloat = 600

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let picture { WelcomeTourPhonePictureView(picture: picture) } else { WelcomeTourHeadingSymbol(systemImage: content.systemImage) }
            VStack(alignment: .leading, spacing: 8) {
                Text(content.title)
                    .font(.title.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(content.summary)
                    .font(.body)
                    .foregroundStyle(GraphiteChrome.explanatoryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(content.points) { point in WelcomeTourPointRow(point: point, largestIconSize: .xLarge) }
            }
            if let closeTourForVault { WelcomeTourStartChoices(vaultActions: vaultActions, closeTour: closeTourForVault) }
        }
        // A phone held sideways keeps a column that reads as one, centered by the page.
        .frame(maxWidth: Self.maximumWidth, alignment: .leading)
    }
}

/// The page's symbol in a tinted rounded square, above a page's heading when it has no picture.
struct WelcomeTourHeadingSymbol: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(.tint)
            .frame(width: 52, height: 52)
            .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }
}
