/**
 * File: NoteLinksInspectorPhone.swift
 * -----------------------------------
 * Layer: UI
 * Description: The Links and Outline sheet as the iPhone shows it: at half height with detents, and its panels as
 *              labelled tabs (Outline, Backlinks, Links, Tags, Footnotes, Graph, Map) instead of a row of bare icons.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI

extension NoteLinksInspector.InspectorPanel {
    /// The panel's name in the inspector on every platform: a phone's tab, the tooltip and spoken name of the segmented
    /// control's symbol on the Mac and the iPad. Short, as a phone's width holds about four of them. Settings keeps the
    /// plugins' own names (Outgoing Links, Tags View).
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

/// Where the row of tabs has to scroll for the chosen tab to show whole: not at all while it is clear of the fades at both ends.
enum NoteLinksInspectorTabsReveal {
    /// - Parameters:
    ///   - tabFrame: The tab's frame in the row's content, which does not move as the row scrolls.
    ///   - offset: How far the row is scrolled; 0 at its start.
    ///   - viewportWidth: The width of the row's window.
    ///   - fadeWidth: The width faded at each end that has more beyond it.
    static func needsScroll(tabFrame: CGRect, offset: CGFloat, viewportWidth: CGFloat, fadeWidth: CGFloat) -> Bool {
        guard viewportWidth > 0, tabFrame.width > 0 else { return false }
        let leftLimit = offset > 1 ? offset + fadeWidth : offset
        return tabFrame.minX < leftLimit || tabFrame.maxX > offset + viewportWidth - fadeWidth
    }
}

/// The panels as a row of labelled tabs, the chosen one tinted and always whole. The tabs stand whole beside Done when they
/// fit, with their symbols or, if only that makes them fit, without. More tabs than fit scroll sideways, titles only, and
/// fade out at each end that has more beyond it (before Done on the right, at the screen's edge on the left once
/// scrolled): with their symbols the third tab, Links, faded out under Done and was read as cut off; without them Outline,
/// Backlinks and Links stand whole on an iPhone and the fade falls on Tags (second persona review, 2026-12-11).
struct NoteLinksInspectorPhoneTabs: View {
    let panels: [NoteLinksInspector.InspectorPanel]
    @Binding var selection: NoteLinksInspector.InspectorPanel
    let done: () -> Void
    /// Beside the note the panel closes with a cross, whose room shows a third tab where Done left two and a half.
    var isBesideNote = false
    @Environment(\.accent) private var accent
    /// The width over which the tabs fade out before Done and, scrolled, at the left edge.
    private static let fadeWidth: CGFloat = 28
    private static let contentSpace = "linksTabsContent"
    @State private var tabFrames: [NoteLinksInspector.InspectorPanel: CGRect] = [:]
    @State private var scrollOffset: CGFloat = 0
    @State private var viewportWidth: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                wholeTabs(showsSymbols: true)
                wholeTabs(showsSymbols: false)
                scrollingTabs
            }
            closeButton
                .fontWeight(.semibold)
                .frame(minHeight: 44)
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

    @ViewBuilder private var closeButton: some View {
        if isBesideNote {
            Button("Close", systemImage: "xmark", action: done)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.circle)
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            Button("Done", action: done).buttonStyle(.glass)
        }
    }

    /// Every tab whole in one row that does not scroll, as wide as its tabs.
    private func wholeTabs(showsSymbols: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(panels) { panel in tab(panel, showsSymbol: showsSymbols, reportsFrame: false) }
        }
        .modifier(NoteLinksInspectorSelectedTabCapsule(fill: accent))
        .padding(.leading, 10)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The tabs in a row that scrolls, for more than fit.
    private var scrollingTabs: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(panels) { panel in tab(panel, showsSymbol: false, reportsFrame: true).id(panel) }
                }
                .modifier(NoteLinksInspectorSelectedTabCapsule(fill: accent))
                // Scrolled to its end, the last tab stops clear of the fade.
                .padding(.leading, 10)
                .padding(.trailing, Self.fadeWidth)
                .coordinateSpace(.named(Self.contentSpace))
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { scroll in scroll.contentOffset.x } action: { _, offset in scrollOffset = offset }
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in viewportWidth = width }
            // The tabs fade out instead of being cut at an edge, so a tab half shown reads as more to scroll to, not as a tab
            // under Done or off the screen.
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [scrollOffset > 1 ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Self.fadeWidth)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.fadeWidth)
                }
            }
            // The chosen tab is whole when the sheet opens and when another is chosen.
            .onChange(of: selection) { revealSelection(with: scrollProxy) }
            .onChange(of: tabFrames) { revealSelection(with: scrollProxy) }
            .onChange(of: viewportWidth) { revealSelection(with: scrollProxy) }
        }
    }

    private func revealSelection(with scrollProxy: ScrollViewProxy) {
        guard let selectedTabFrame = tabFrames[selection],
              NoteLinksInspectorTabsReveal.needsScroll(tabFrame: selectedTabFrame, offset: scrollOffset, viewportWidth: viewportWidth,
                                                       fadeWidth: Self.fadeWidth) else { return }
        withAnimation(GraphiteMotion.animation(for: .control)) { scrollProxy.scrollTo(selection, anchor: .center) }
    }

    private func tab(_ panel: NoteLinksInspector.InspectorPanel, showsSymbol: Bool, reportsFrame: Bool) -> some View {
        let isSelected = panel == selection
        return Button {
            withAnimation(GraphiteMotion.animation(for: .control)) { selection = panel }
        } label: {
            Label(panel.tabTitle, systemImage: panel.plugin.systemImage)
                .labelStyle(TabLabelStyle(showsSymbol: showsSymbol))
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                // The chosen tab's accent is the one capsule behind the row, which travels to it.
                .background(isSelected ? AnyShapeStyle(.clear) : AnyShapeStyle(.quaternary.opacity(0.6)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.pressedFeedback)
        .pointerHoverHighlight(in: Capsule())
        .anchorPreference(key: SelectedLinksTabBounds.self, value: .bounds) { bounds in isSelected ? bounds : nil }
        .onGeometryChange(for: CGRect.self) { geometry in geometry.frame(in: .named(Self.contentSpace)) } action: { frame in
            if reportsFrame { tabFrames[panel] = frame }
        }
        .accessibilityShowsLargeContentViewer { Label(panel.tabTitle, systemImage: panel.plugin.systemImage) }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("linksTab-" + panel.rawValue)
    }
}

/// Where the chosen tab is in its row.
private struct SelectedLinksTabBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// One capsule behind a row of tabs, which glides to the chosen tab and takes its width, as the choice's animation moves it.
private struct NoteLinksInspectorSelectedTabCapsule: ViewModifier {
    let fill: Color

    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(SelectedLinksTabBounds.self) { bounds in
            GeometryReader { geometry in
                if let bounds {
                    let frame = geometry[bounds]
                    Capsule().fill(fill)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }
}

/// A tab's title with its symbol, or its title alone where the symbols would make the tabs too wide to stand whole.
private struct TabLabelStyle: LabelStyle {
    let showsSymbol: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsSymbol {
            HStack(spacing: 6) { configuration.icon; configuration.title }
        } else {
            configuration.title
        }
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
