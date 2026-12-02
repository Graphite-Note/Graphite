/**
 * File: FileListPhoneTabs.swift
 * -----------------------------
 * Layer: UI
 * Description: The tabs at the top of the phone's file list (Files, Tags, Properties, Bookmarks, Daily Notes and plugins'
 *              views): the chosen one shows its name beside its icon, the others their icon, so the row says what is
 *              shown and still fits a 320-point screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import SwiftUI

/// One tab of the phone's file list.
struct FileListPhoneTab<Choice: Hashable>: Identifiable {
    let choice: Choice
    let title: String
    let systemImage: String
    var id: Choice { choice }
}

extension SidebarPanel {
    /// The phone's tab names: the calendar panel lists the daily notes, which is what the phone calls it.
    var phoneTabTitle: String { self == .calendar ? "Daily Notes" : title }

    /// The phone's tab symbols. Properties takes Obsidian's symbol for its All Properties view, a box, where the shared
    /// symbol (a list in a rectangle) read as a document beside the Files tab (iPhone review, 2026-12-02).
    var phoneTabSystemImage: String { self == .properties ? "archivebox" : systemImage }
}

/// How the tabs share the row: the chosen tab is as wide as its icon and name, the others share the rest, at least a
/// touch target each.
enum FileListPhoneTabLayout {
    /// The narrowest a tab that shows its icon only may be.
    static let iconTabWidth: CGFloat = 44
    /// Room around the chosen tab's icon and name.
    static let labelPadding: CGFloat = 24
}

/// The row of tabs. The chosen tab's capsule slides to the tab tapped; with no tab chosen (search results shown) every tab
/// is an icon. Where the name does not fit (many plugins' views, the largest text sizes), every tab is an icon, as before.
struct FileListPhoneTabs<Choice: Hashable>: View {
    let tabs: [FileListPhoneTab<Choice>]
    @Binding var selection: Choice
    @Namespace private var capsuleSpace

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(namesChosenTab: true)
            row(namesChosenTab: false)
        }
        // The track is drawn as tall as the system's segmented control; each tab's touch area is 44 points tall around it.
        .background { Capsule().fill(.fill.tertiary).frame(height: 40) }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    private func row(namesChosenTab: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isChosen = tab.choice == selection
                Button {
                    withAnimation(GraphiteMotion.animation(for: .control)) { selection = tab.choice }
                } label: {
                    label(of: tab, showsName: namesChosenTab && isChosen)
                        .frame(minWidth: FileListPhoneTabLayout.iconTabWidth, maxWidth: namesChosenTab && isChosen ? nil : .infinity, minHeight: 34)
                        .background {
                            if isChosen {
                                Capsule().fill(.background).shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "chosenTab", in: capsuleSpace)
                            }
                        }
                        .padding(.horizontal, 3)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: namesChosenTab && isChosen, vertical: false)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isChosen ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("fileListTab-\(tab.title)")
            }
        }
    }

    private func label(of tab: FileListPhoneTab<Choice>, showsName: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: tab.systemImage)
            if showsName {
                Text(tab.title).lineLimit(1).fixedSize()
            }
        }
        .font(.subheadline.weight(showsName ? .semibold : .regular))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, showsName ? FileListPhoneTabLayout.labelPadding / 2 : 0)
    }
}
