/**
 * File: WelcomeTourPhonePageView.swift
 * ------------------------------------
 * Layer: UI
 * Description: One page of the iPhone's welcome tour, laid out to the screen's width at every width and text size: the
 *              drawn picture scaled down to fit, the heading, the points and, on the last page, the buttons to go on. One
 *              column, or two on a wide screen such as iPhone Duo's inner display.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The words and picture of an iPhone page, without the scrolling around them. Nothing in it is wider than what it is
/// offered: the picture shrinks to the width (it is drawn at one size, as a screenshot is), and every text wraps. An
/// iPhone on TestFlight showed the tour wider than its screen on 2026-12-02 (the footer was; see `WelcomeTour.footer`);
/// `WelcomeTourPhoneLayoutTests` lay each page out at the iPhones' widths and check that it fits.
///
/// The page also follows iPhone Duo's two displays (2026-12-24): on the short outer one the picture gives up height so the
/// points stay above the footer, and on the wide inner one the page is two columns, one on each side of the fold.
struct WelcomeTourPhonePageLayout: View {
    let content: WelcomeTourPageContent
    let picture: WelcomeTourPhonePicture?
    /// What the last page's buttons create a vault or open a folder with.
    var vaultActions: WelcomeTourVaultActions?
    /// Set on the last page: what its buttons call once a vault opens.
    var closeTourForVault: (() -> Void)?
    /// The part of the screen the page is seen through; zero until it is measured, which lays the page out as one column. Its
    /// width can count the side of the screen the system keeps for itself, so it only picks between one column and two.
    var pageSize = CGSize.zero
    /// The part of the page's width before the fold of a partly folded display; nil without a fold.
    var foldFraction: Double?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The side margin of a phone page, the system's standard margin of a large iPhone.
    nonisolated static let sideMargin: CGFloat = 20
    nonisolated static let topMargin: CGFloat = 12
    nonisolated static let bottomMargin: CGFloat = 8
    /// How wide one column grows.
    nonisolated static let maximumWidth: CGFloat = 600
    /// From this width on a page is two columns: iPhone Duo's inner display on its side, or a phone held sideways.
    nonisolated static let twoColumnMinimumWidth: CGFloat = 720
    /// The room between the two columns.
    nonisolated static let columnSpacing: CGFloat = 40
    /// A page shorter than this, as on iPhone Duo's outer display, has less room between its parts, and its symbol beside
    /// its title.
    nonisolated static let shortPageHeight: CGFloat = 600

    /// How much of a page's width is before the fold that runs down it, less half the room between its columns, so the
    /// middle of that room falls on the fold; nil when no fold does.
    nonisolated static func foldFraction(dividingAt divisions: [CGRect], pageWidth: CGFloat) -> Double? {
        DisplayFoldLayout.splitFraction(dividingAt: divisions, splitLengthPoints: pageWidth, dividerThicknessPoints: columnSpacing,
                                        direction: .sideBySide, allowedRange: 0.35...0.65)
    }

    /// At the accessibility text sizes half a page is too narrow for its words, so those pages stay one column.
    private var hasTwoColumns: Bool { pageSize.width >= Self.twoColumnMinimumWidth && !dynamicTypeSize.isAccessibilitySize }
    private var isShort: Bool { !hasTwoColumns && pageSize.height > 0 && pageSize.height < Self.shortPageHeight }

    var body: some View {
        if hasTwoColumns { twoColumns } else { oneColumn }
    }

    private var oneColumn: some View {
        WelcomeTourPhonePageColumn(spacing: isShort ? 14 : 22, availableHeight: pageSize.height - Self.topMargin - Self.bottomMargin) {
            if let picture { WelcomeTourPhonePictureView(picture: picture) }
            VStack(alignment: .leading, spacing: isShort ? 14 : 22) {
                if picture == nil && !isShort { WelcomeTourHeadingSymbol(systemImage: content.systemImage) }
                heading(showsSymbol: picture == nil && isShort)
                points
                startChoices
            }
        }
        // A wider page keeps a column that reads as one, centered by the page.
        .frame(maxWidth: Self.maximumWidth, alignment: .leading)
    }

    /// The picture beside the words or, on the last page, the words beside the buttons to go on.
    private var twoColumns: some View {
        WelcomeTourPhonePageColumns(leadingFraction: foldFraction ?? 0.5) {
            Group {
                if let picture {
                    WelcomeTourPhonePictureView(picture: picture, maximumWidth: .infinity)
                        .frame(maxHeight: max(pageSize.height - Self.topMargin - Self.bottomMargin, WelcomeTourPhonePageColumn.minimumPictureHeight))
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        WelcomeTourHeadingSymbol(systemImage: content.systemImage)
                        heading(showsSymbol: false)
                        points
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 22) {
                if picture != nil {
                    heading(showsSymbol: false)
                    points
                }
                startChoices
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heading(showsSymbol: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if showsSymbol { WelcomeTourHeadingSymbol(systemImage: content.systemImage, size: 40) }
                Text(content.title)
                    .font(.title.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(content.summary)
                .font(.body)
                .foregroundStyle(GraphiteChrome.explanatoryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: isShort ? 10 : 14) {
            ForEach(content.points) { point in WelcomeTourPointRow(point: point, largestIconSize: .xLarge) }
        }
    }

    @ViewBuilder private var startChoices: some View {
        if let closeTourForVault { WelcomeTourStartChoices(vaultActions: vaultActions, closeTour: closeTourForVault, isShort: isShort) }
    }
}

/// A page of one column: its picture above its words, the picture no taller than what the words leave of the page, down
/// to a size its drawing still reads at. Below that the page scrolls. The words come last and are the only child of a page
/// without a picture.
struct WelcomeTourPhonePageColumn: Layout {
    let spacing: CGFloat
    /// The height the page is seen through, without its margins; zero or less while it is not known, for a picture at its full size.
    let availableHeight: CGFloat

    /// The least height a picture is shrunk to.
    static let minimumPictureHeight: CGFloat = 110

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(of: subviews, width: proposal.width)
        let height = sizes.reduce(0) { sum, size in sum + size.height } + spacing * CGFloat(max(sizes.count - 1, 0))
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top = bounds.minY
        for (subview, size) in zip(subviews, sizes(of: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX, y: top), proposal: ProposedViewSize(width: bounds.width, height: size.height))
            top += size.height + spacing
        }
    }

    private func sizes(of subviews: Subviews, width: CGFloat?) -> [CGSize] {
        let naturalSizes = subviews.map { subview in subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        guard naturalSizes.count == 2, availableHeight > 0 else { return naturalSizes }
        let roomForPicture = max(availableHeight - naturalSizes[1].height - spacing, Self.minimumPictureHeight)
        return [CGSize(width: naturalSizes[0].width, height: min(naturalSizes[0].height, roomForPicture)), naturalSizes[1]]
    }
}

/// A page of two columns, each centered in the page's height. The widths come from the width the page is given, not from a
/// measured one: the page's scroll view measures itself with the strip iPhone Duo keeps at the side of the screen.
struct WelcomeTourPhonePageColumns: Layout {
    /// The part of the page's width, less the room between the columns, that the first column ends at.
    let leadingFraction: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? WelcomeTourPhonePageLayout.twoColumnMinimumWidth
        let heights = zip(subviews, columnWidths(inWidth: width)).map { subview, columnWidth in
            subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var leadingEdge = bounds.minX
        for (subview, columnWidth) in zip(subviews, columnWidths(inWidth: bounds.width)) {
            subview.place(at: CGPoint(x: leadingEdge, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: columnWidth, height: nil))
            leadingEdge += columnWidth + WelcomeTourPhonePageLayout.columnSpacing
        }
    }

    /// The two columns' widths in `width`, which is the page's without its side margins; the fraction counts the margins in.
    func columnWidths(inWidth width: CGFloat) -> [CGFloat] {
        let margin = WelcomeTourPhonePageLayout.sideMargin
        let sharedWidth = width + 2 * margin - WelcomeTourPhonePageLayout.columnSpacing
        let leadingWidth = max(sharedWidth * leadingFraction - margin, 0)
        return [leadingWidth, max(sharedWidth - 2 * margin - leadingWidth, 0)]
    }
}

/// The page's symbol in a tinted rounded square, above a page's heading when it has no picture.
struct WelcomeTourHeadingSymbol: View {
    let systemImage: String
    /// The side of the square.
    var size: CGFloat = 52

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size / 2, weight: .medium))
            .foregroundStyle(.tint)
            .frame(width: size, height: size)
            .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}
