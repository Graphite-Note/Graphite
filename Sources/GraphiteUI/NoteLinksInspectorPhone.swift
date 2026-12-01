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

/// The panels as a row of labelled tabs that scrolls sideways, the chosen one tinted, with Done at its end.
struct NoteLinksInspectorPhoneTabs: View {
    let panels: [NoteLinksInspector.InspectorPanel]
    @Binding var selection: NoteLinksInspector.InspectorPanel
    let done: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(panels) { panel in tab(panel).id(panel) }
                    }
                    .padding(.horizontal, 10)
                }
                .scrollIndicators(.hidden)
                .onAppear { scrollProxy.scrollTo(selection, anchor: .center) }
            }
            Button("Done", action: done)
                .fontWeight(.semibold)
                .frame(minHeight: 44)
                .padding(.trailing, 14)
        }
        .padding(.top, 10)
        .padding(.bottom, 4)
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
