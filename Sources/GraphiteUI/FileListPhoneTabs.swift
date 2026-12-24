/**
 * File: FileListPhoneTabs.swift
 * -----------------------------
 * Layer: UI
 * Description: The tabs at the top of the phone's file list (Files, Tags, Properties, Bookmarks, Daily Notes and plugins'
 *              views): every tab shows its name under its icon, as a tab bar does, in a shorter name or as an icon alone
 *              where the names do not fit, and each offers the Large Content Viewer.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import SwiftUI

/// One tab of the phone's file list.
struct FileListPhoneTab<Choice: Hashable>: Identifiable {
    let choice: Choice
    let title: String
    /// What the tab says under its icon where `title` does not fit five tabs in a phone's width; `title` when it is short.
    let shortTitle: String
    let systemImage: String
    var id: Choice { choice }

    init(choice: Choice, title: String, shortTitle: String? = nil, systemImage: String) {
        self.choice = choice
        self.title = title
        self.shortTitle = shortTitle ?? title
        self.systemImage = systemImage
    }

    /// The tab of one of Graphite's panels, with the name and symbol the Mac and the iPad give it: the calendar panel is
    /// Calendar on every platform (it was Daily Notes on the phone until 2026-12-10).
    init(choice: Choice, panel: SidebarPanel) {
        self.init(choice: choice, title: panel.title, systemImage: panel.systemImage)
    }
}

/// How the tabs share the row: as wide as each other where their names allow it, and at least a touch target each.
enum FileListPhoneTabLayout {
    /// The narrowest a tab may be.
    static let minimumTabWidth: CGFloat = 44
    /// The height of a tab: the icon over its name, with room for a finger.
    static let tabHeight: CGFloat = 48
    /// The size of the tab names: they follow the text size up to this one, as a tab bar's names stay small, so five names
    /// fit a phone's width at every size the row grows to (`maximumTextSize`) and stand clear of each other.
    static let nameTextSizeLimit = DynamicTypeSize.large
    /// The largest text size the row grows to; past it the Large Content Viewer shows a held tab large.
    static let maximumTextSize = DynamicTypeSize.xxxLarge
    /// The room a name keeps on each side, so two names beside each other stand 8 points apart with the capsules' own room.
    /// Five names then need about 283 points, and iPhone Duo's sidebar has 287.
    static let nameMargin: CGFloat = 2

    /// The tabs as wide as each other in `available`, but none narrower than it needs: what a wide one takes beyond its
    /// share comes off all the others alike.
    static func tabWidths(needed: [CGFloat], available: CGFloat) -> [CGFloat] {
        var widths = needed
        var remainingWidth = available
        var remainingCount = CGFloat(needed.count)
        for index in needed.indices.sorted(by: { first, second in needed[first] > needed[second] }) {
            widths[index] = max(needed[index], remainingWidth / remainingCount)
            remainingWidth -= widths[index]
            remainingCount -= 1
        }
        return widths
    }
}

/// Lays the tabs side by side with the widths of `FileListPhoneTabLayout.tabWidths`. A horizontal stack gives the first tabs
/// their even share before it asks the wide ones: in the 287 points of iPhone Duo's sidebar "Calendar", the last, was
/// pushed over the row's end (seen 2026-12-24).
private struct FileListPhoneTabRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let sizes = subviews.map { subview in subview.sizeThatFits(.unspecified) }
        let neededWidth = sizes.reduce(0) { sum, size in sum + size.width }
        let offeredWidth = proposal.width.flatMap { width in width.isFinite ? width : nil } ?? neededWidth
        return CGSize(width: max(offeredWidth, neededWidth), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let needed = subviews.map { subview in subview.sizeThatFits(.unspecified).width }
        var leadingEdge = bounds.minX
        for (subview, width) in zip(subviews, FileListPhoneTabLayout.tabWidths(needed: needed, available: bounds.width)) {
            subview.place(at: CGPoint(x: leadingEdge, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            leadingEdge += width
        }
    }
}

/// The row of tabs, each with its name under its icon. The chosen tab's capsule slides to the tab tapped; with no tab chosen
/// (search results shown) none has a capsule. Where the full names do not fit (a long plugin view's name, the largest text
/// sizes) the row tries the short names, and then icons alone, which the Large Content Viewer and VoiceOver name.
struct FileListPhoneTabs<Choice: Hashable>: View {
    let tabs: [FileListPhoneTab<Choice>]
    @Binding var selection: Choice
    @Namespace private var capsuleSpace

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(names: .full)
            row(names: .short)
            row(names: .none)
        }
        // The track is drawn as tall as the system's segmented control; each tab's touch area is the row's height.
        .background { Capsule().fill(.fill.tertiary) }
        .dynamicTypeSize(...FileListPhoneTabLayout.maximumTextSize)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    /// Which of a tab's names the row draws.
    private enum Names { case full, short, none }

    private func row(names: Names) -> some View {
        FileListPhoneTabRow {
            ForEach(tabs) { tab in
                let isChosen = tab.choice == selection
                Button {
                    withAnimation(GraphiteMotion.animation(for: .control)) { selection = tab.choice }
                } label: {
                    label(of: tab, names: names)
                        .padding(.horizontal, names == .none ? 0 : FileListPhoneTabLayout.nameMargin)
                        // At least as wide as its name: in the sidebar of iPhone Duo's inner display five even tabs were
                        // narrower than "Properties" and "Bookmarks", which touched (2026-12-24).
                        .frame(minWidth: FileListPhoneTabLayout.minimumTabWidth, minHeight: FileListPhoneTabLayout.tabHeight - 8)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .background {
                            if isChosen {
                                Capsule().fill(.background).shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "chosenTab", in: capsuleSpace)
                            }
                        }
                        .padding(.horizontal, 2)
                        .frame(minHeight: FileListPhoneTabLayout.tabHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isChosen ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("fileListTab-\(tab.title)")
                // The row keeps its size past the largest standard text size; a long press shows the tab large.
                .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.systemImage) }
            }
        }
    }

    /// The icon, and under it the name where the row draws names. Both are decoration for VoiceOver, which reads the
    /// button's own label: an image left alone is read by its symbol's default name ("Move" for a folder).
    private func label(of tab: FileListPhoneTab<Choice>, names: Names) -> some View {
        VStack(spacing: 1) {
            Image(systemName: tab.systemImage)
                .font(.subheadline.weight(tab.choice == selection ? .semibold : .regular))
                // One height for every symbol, so the names under them stand on one line.
                .frame(height: 20)
                .accessibilityHidden(true)
            switch names {
            case .full: nameText(tab.title)
            case .short: nameText(tab.shortTitle)
            case .none: EmptyView()
            }
        }
        .foregroundStyle(Color.primary)
    }

    private func nameText(_ name: String) -> some View {
        Text(name)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .dynamicTypeSize(...FileListPhoneTabLayout.nameTextSizeLimit)
            .accessibilityHidden(true)
    }
}
