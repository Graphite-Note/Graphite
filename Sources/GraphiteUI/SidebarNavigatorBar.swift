/**
 * File: SidebarNavigatorBar.swift
 * -------------------------------
 * Layer: UI
 * Description: The Mac sidebar's row of panels, drawn as Xcode draws its navigator bar: one plain icon per panel, spread
 *              across the sidebar's width, the chosen one in the accent colour, and the shown panel's options (•••) at the
 *              trailing end, in line with the filter field's edges. The note's inspector draws its panels the same way.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI

/// The measures of the Mac sidebar's top: the row of panels and the filter field under it share one inset, so the first
/// icon starts where the field starts and ••• ends where it ends.
enum SidebarNavigatorBarLayout {
    /// The inset of the row of panels and of the filter field from the sidebar's edges.
    static let horizontalInset: CGFloat = 10
    /// The height of the row: a Mac control's height (Xcode's navigator bar is 28 pt), not a segmented control's track with
    /// padding above and below it.
    static let rowHeight: CGFloat = 28
    /// The size of the icons, as the Mac's sidebar symbols.
    static let iconPointSize: CGFloat = 13
}

/// One panel or plugin view of the row.
struct SidebarNavigatorTab<Choice: Hashable>: Identifiable {
    let choice: Choice
    let title: String
    let systemImage: String
    var id: Choice { choice }
}

/// One plain icon per panel or plugin view, as wide as each other, then ••• (`options`). A segmented control centred in
/// its own row, with ••• floating beside it, lined up with neither the filter field nor the list (2026-12-12).
struct SidebarNavigatorBar<Choice: Hashable, Options: View>: View {
    let tabs: [SidebarNavigatorTab<Choice>]
    @Binding var selection: Choice
    /// What VoiceOver names the row: "Sidebar", or "Inspector" over the note's inspector.
    var accessibilityName = "Sidebar"
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabs) { tab in button(for: tab) }
            }
            // With one panel there are no icons, and ••• still stands at the row's end.
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilityName)
            if Options.self != EmptyView.self {
                options()
                    .frame(width: SidebarNavigatorBarLayout.rowHeight, height: SidebarNavigatorBarLayout.rowHeight)
            }
        }
        .frame(height: SidebarNavigatorBarLayout.rowHeight)
        .padding(.horizontal, SidebarNavigatorBarLayout.horizontalInset)
    }

    private func button(for tab: SidebarNavigatorTab<Choice>) -> some View {
        let isChosen = tab.choice == selection
        return Button {
            selection = tab.choice
        } label: {
            Image(systemName: tab.systemImage)
                .font(.system(size: SidebarNavigatorBarLayout.iconPointSize, weight: isChosen ? .semibold : .regular))
                .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isChosen ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("sidebarPanel-\(tab.title)")
    }
}

extension SidebarNavigatorBar where Options == EmptyView {
    /// A row of panels with no ••• at its end, as over the note's inspector.
    init(tabs: [SidebarNavigatorTab<Choice>], selection: Binding<Choice>, accessibilityName: String) {
        self.init(tabs: tabs, selection: selection, accessibilityName: accessibilityName) { EmptyView() }
    }
}
