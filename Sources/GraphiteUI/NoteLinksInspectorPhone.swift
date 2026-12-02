/**
 * File: NoteLinksInspectorPhone.swift
 * -----------------------------------
 * Layer: UI
 * Description: The Links and Outline sheet as the iPhone shows it: at half height with detents, and its panels as
 *              labelled tabs (Outline, Backlinks, Links, Tags, Footnotes, Graph, Map) instead of a row of bare icons.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

extension NoteLinksInspector.InspectorPanel {
    /// The panel's name on its tab: short, as a phone's width holds about four of them.
    var tabTitle: String {
        switch self {
        case .outline: "Outline"
        case .backlinks: "Backlinks"
        case .outgoingLinks: "Links"
        case .tags: "Tags"
        case .footnotes: "Footnotes"
        case .graph: "Graph"
        case .map: "Map"
        }
    }
}

/// The panels as a row of labelled tabs that scrolls sideways and fades out before Done, the chosen one tinted.
struct NoteLinksInspectorPhoneTabs: View {
    let panels: [NoteLinksInspector.InspectorPanel]
    @Binding var selection: NoteLinksInspector.InspectorPanel
    let done: () -> Void
    @Environment(\.accent) private var accent
    /// The width over which the tabs fade out before Done.
    private static let fadeWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(panels) { panel in tab(panel).id(panel) }
                    }
                    // Scrolled to its end, the last tab stops clear of the fade.
                    .padding(.leading, 10)
                    .padding(.trailing, Self.fadeWidth)
                }
                .scrollIndicators(.hidden)
                // The tabs fade out before Done instead of being cut at its edge, so a tab half shown reads as more to
                // scroll to, not as a tab under Done.
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.fadeWidth)
                    }
                }
                .onAppear { scrollProxy.scrollTo(selection, anchor: .center) }
            }
            Button("Done", action: done)
                .fontWeight(.semibold)
                .frame(minHeight: 44)
                .buttonStyle(.glass)
                .fixedSize()
                .padding(.trailing, 12)
                .accessibilityShowsLargeContentViewer()
        }
        .padding(.top, 10)
        .padding(.bottom, 4)
        // A bar, kept to the largest standard text size as the bottom bar is, with the Large Content Viewer on a long press:
        // at the accessibility sizes Done took half the row and less than one tab showed beside it (checked 2026-12-02).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(HapticMoment.selection.sensoryFeedback, trigger: selection)
    }

    private func tab(_ panel: NoteLinksInspector.InspectorPanel) -> some View {
        let isSelected = panel == selection
        return Button {
            withAnimation(GraphiteMotion.animation(for: .control)) { selection = panel }
        } label: {
            Label(panel.tabTitle, systemImage: panel.plugin.systemImage)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(isSelected ? AnyShapeStyle(accent) : AnyShapeStyle(.quaternary.opacity(0.6)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer { Label(panel.tabTitle, systemImage: panel.plugin.systemImage) }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("linksTab-" + panel.rawValue)
    }
}

/// On the iPhone the sheet opens at half height over the note and can be pulled to full height or down to close; the
/// iPad and the Mac show the panels in a sidebar and are left as they are.
struct NoteLinksInspectorPhoneDetents: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationContentInteraction(.scrolls)
        } else {
            content
        }
    }
}
