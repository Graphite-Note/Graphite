/**
 * File: TabOverview.swift
 * -----------------------
 * Layer: UI
 * Description: Every open tab as a card, as Safari's tab overview, with each tab's thumbnail, name and the note's icon.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.9
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Every open tab as a card, as Safari's tab overview: a thumbnail of the tab as it was last
/// seen, or the preview its file has in the library until it has one, its name below, and a
/// close button on the card. The tab in use is outlined in the accent; a side of a split has
/// a section of its own. A floating bar in Liquid Glass (on the Mac, the window's toolbar) opens a new tab, searches the
/// tabs by name and folder, and leaves the overview (Done, or Esc). Choosing a card shows its tab.
struct TabOverview: View {
    let model: TabOverviewModel
    let actions: TabOverviewActions
    @State private var searchText = ""
    @FocusState private var isSearchFieldFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accent) private var accent

    private var isCompactWidth: Bool { horizontalSizeClass == .compact }
    /// The iPhone shows one list of tabs, as it has no sides.
    private var isPhone: Bool { SettingsDevice.current == .phone }
    /// A touch screen (the iPad and the iPhone) closes a card by a swipe and offers Close All Tabs from a long press on Done.
    /// A drag moves cards and a card's menu offers Close All Tabs on every platform.
    private var isTouchScreen: Bool {
        #if canImport(UIKit)
        true
        #else
        false
        #endif
    }

    var body: some View {
        let layout = actions.layout()
        let sections = TabOverviewSection.sections(of: layout, matching: searchText, title: actions.title, mergesSides: isPhone)
        GeometryReader { proxy in
            let cardAspectRatio = Self.cardAspectRatio(documentArea: model.thumbnails.aspectRatio(ofGroup: layout.focusedGroupID),
                                                       overview: proxy.size)
            let divisions = DisplayFolds.activeDivisions(in: proxy)
            let columnsBesideFold = Self.columnsBesideFold(in: divisions, widthPoints: proxy.size.width, isCompactWidth: isCompactWidth)
            ScrollViewReader { scrollProxy in
                ScrollView { cardGrid(sections: sections, layout: layout, aspectRatio: cardAspectRatio, columnsBesideFold: columnsBesideFold) }
                    #if canImport(UIKit)
                    .scrollDismissesKeyboard(.immediately)
                    #endif
                    .onAppear { scrollProxy.scrollTo(layout.activeTab.id, anchor: .center) }
            }
            #if canImport(UIKit)
            // The cards scroll on under the bar, which lets them show through its glass.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar(tabCount: layout.allTabs.count)
                    .modifier(WholeSideOfFold(region: DisplayFoldLayout.largestUndividedRegion(of: CGRect(origin: .zero, size: proxy.size),
                                                                                              divisions: divisions), widthPoints: proxy.size.width))
            }
            #endif
        }
        #if os(macOS)
        // As Safari's tab overview on the Mac: its controls are the window toolbar's, at the toolbar's size.
        .toolbar { macToolbarItems(tabCount: layout.allTabs.count) }
        #endif
        .background { Rectangle().fill(.regularMaterial).ignoresSafeArea() }
        #if canImport(UIKit)
        // Done is a menu on a touch screen, which takes no shortcut.
        .background { EscapeKeyButton(title: "Done", action: model.dismiss) }
        .borrowsEditorKeyboard()
        #else
        .background { PaletteKeyboardReturn { [model] in model.isPresented } }
        #endif
        .onAppear { takeTheKeyboard() }
        .accessibilityAddTraits(.isModal)
    }

    /// Keys typed now go to the overview's search, not to a note behind it.
    private func takeTheKeyboard() {
        #if canImport(UIKit)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #else
        isSearchFieldFocused = true
        #endif
    }

    // The grid's measures, which a card's place follows.
    static func horizontalPaddingPoints(isCompactWidth: Bool) -> CGFloat { isCompactWidth ? 16 : 28 }
    static func minimumCardWidthPoints(isCompactWidth: Bool) -> CGFloat { isCompactWidth ? 150 : 220 }
    static let maximumCardWidthPoints: CGFloat = 360
    static let topPaddingPoints: CGFloat = 24
    static let cardSpacingPoints: CGFloat = 20
    static let rowSpacingPoints: CGFloat = 24
    static let sectionSpacingPoints: CGFloat = 28

    /// Cards take the shape of the focused side's document area, which their thumbnails show,
    /// kept between a tall phone page and a wide window.
    static func cardAspectRatio(documentArea: CGFloat?, overview: CGSize) -> CGFloat {
        let shape = documentArea ?? (overview.height > 0 ? overview.width / overview.height : 0.75)
        return min(max(shape, 0.62), 1.6)
    }

    /// The cards' columns on either side of a display's fold, nil when no fold runs down the overview.
    static func columnsBesideFold(in divisions: [CGRect], widthPoints: CGFloat, isCompactWidth: Bool) -> [FoldedGridColumn]? {
        DisplayFoldLayout.gridColumns(besidesFoldIn: divisions, viewWidthPoints: widthPoints,
                                      paddingPoints: horizontalPaddingPoints(isCompactWidth: isCompactWidth),
                                      columnWidthPoints: minimumCardWidthPoints(isCompactWidth: isCompactWidth)...maximumCardWidthPoints,
                                      spacingPoints: cardSpacingPoints)
    }

    private func cardGrid(sections: [TabOverviewSection], layout: TabLayout, aspectRatio: CGFloat, columnsBesideFold: [FoldedGridColumn]?) -> some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacingPoints) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 12) {
                    if let sectionTitle = section.title {
                        Text(sectionTitle)
                            .interfaceFont(.title3)
                            .fontWeight(.semibold)
                            .padding(.leading, 4)
                    }
                    LazyVGrid(columns: columnsBesideFold.map(GridItem.columns) ?? [cardColumn], alignment: .leading, spacing: Self.rowSpacingPoints) {
                        ForEach(section.tabs) { tab in
                            card(for: tab, in: section, isActive: tab.id == layout.activeTab.id, aspectRatio: aspectRatio).id(tab.id)
                                .transition(GraphiteMotion.isReduced ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                }
            }
            if sections.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
            }
        }
        // A closed card's neighbours move to its place; the cards a search finds change at once.
        .animation(GraphiteMotion.animation(for: .control), value: layout.allTabs.map(\.id))
        .padding(.horizontal, Self.horizontalPaddingPoints(isCompactWidth: isCompactWidth))
        .padding(.top, Self.topPaddingPoints)
        .padding(.bottom, 24)
    }

    private var cardColumn: GridItem {
        GridItem(.adaptive(minimum: Self.minimumCardWidthPoints(isCompactWidth: isCompactWidth), maximum: Self.maximumCardWidthPoints),
                 spacing: Self.cardSpacingPoints, alignment: .top)
    }

    private func card(for tab: WorkspaceTab, in section: TabOverviewSection, isActive: Bool, aspectRatio: CGFloat) -> some View {
        TabOverviewCard(tab: tab, title: actions.title(tab), folder: tab.path?.parent.rawValue,
                        thumbnail: model.thumbnails.thumbnail(of: tab.id), filePreview: tab.path.flatMap { path in model.filePreviews[path] },
                        aspectRatio: aspectRatio, isActive: isActive, swipesToClose: isTouchScreen,
                        show: { actions.showTab(tab.id) }, close: { actions.closeTab(tab.id) },
                        closeBySwipe: { await actions.closeTabAndWait(tab.id) })
            .contextMenu {
                Button("Close", systemImage: "xmark") { actions.closeTab(tab.id) }
                Button("Close Other Tabs", systemImage: "xmark.square") { actions.closeOtherTabs(tab.id) }
                    .disabled(section.tabCount == 1)
                closeAllTabsButton
                Button(tab.isPinned ? "Unpin" : "Pin", systemImage: tab.isPinned ? "pin.slash" : "pin") { actions.togglePin(tab.id) }
                if let path = tab.path { OpenInNewWindowButton { actions.openInNewWindow(path) } }
            }
            .modifier(TabCardReordering(tabID: tab.id, moveTab: actions.moveTab))
    }

    private var closeAllTabsButton: some View {
        let layout = actions.layout()
        return Button(Self.closeAllTabsTitle(in: layout), systemImage: "xmark.square.fill", role: .destructive, action: actions.closeAllTabs)
            .disabled(layout.allTabs.allSatisfy(\.isPinned))
    }

    /// Names how many tabs Close All Tabs closes: those of both sides of a split, and no pinned one.
    static func closeAllTabsTitle(in layout: TabLayout) -> String {
        let tabs = layout.allTabs
        let unpinnedTabCount = tabs.filter { tab in !tab.isPinned }.count
        if unpinnedTabCount == 0 { return "Close All Tabs" }
        if unpinnedTabCount == tabs.count { return tabs.count == 1 ? "Close Tab" : "Close All \(tabs.count) Tabs" }
        return unpinnedTabCount == 1 ? "Close 1 Unpinned Tab" : "Close \(unpinnedTabCount) Unpinned Tabs"
    }

    // MARK: Bar

    #if os(macOS)
    /// New Tab, the search of the tabs and Done at the toolbar's end while the overview shows.
    @ToolbarContentBuilder private func macToolbarItems(tabCount: Int) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("New Tab", systemImage: "plus", action: actions.openNewTab)
                .help("New Tab", command: .newTab)
            TextField(tabCount == 1 ? "Search 1 Tab" : "Search \(tabCount) Tabs", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 200)
                .focused($isSearchFieldFocused)
                .autocorrectionDisabled()
                .onSubmit(showFirstMatch)
                .onExitCommand(perform: model.dismiss)
            Button("Done", action: model.dismiss)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
        }
    }
    #endif

    private func bottomBar(tabCount: Int) -> some View {
        TabOverviewGlassGroup {
            HStack(spacing: 12) {
                Button(action: actions.openNewTab) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .tabOverviewGlass(in: Circle(), isInteractive: true)
                .accessibilityLabel("New Tab")
                .accessibilityShowsLargeContentViewer { Label("New Tab", systemImage: "plus") }
                .help("New Tab", command: .newTab)
                searchField(tabCount: tabCount)
                doneButton
            }
            .frame(maxWidth: 600)
        }
        // On a phone a bar, kept to the largest standard text size as the note's bottom bar is: at the accessibility sizes
        // Done read "Do…" and the search field's icon filled it (checked 2026-12-02). A long press on New Tab shows it larger.
        .dynamicTypeSize(isPhone ? ...DynamicTypeSize.xxxLarge : ...DynamicTypeSize.accessibility5)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// Done leaves the overview; on a touch screen a long press on it offers Close All Tabs, as Safari's Done does.
    @ViewBuilder private var doneButton: some View {
        let label = Text("Done")
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(height: 44)
            .contentShape(Capsule())
        if isTouchScreen {
            Menu { closeAllTabsButton } label: { label } primaryAction: { model.dismiss() }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .tabOverviewGlass(in: Capsule(), tint: accent, isInteractive: true)
                .accessibilityIdentifier("tabOverviewDone")
        } else {
            Button(action: model.dismiss) { label }
                .buttonStyle(.plain)
                .tabOverviewGlass(in: Capsule(), tint: accent, isInteractive: true)
                .keyboardShortcut(.cancelAction)
        }
    }

    private func searchField(tabCount: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            let prompt = tabCount == 1 ? "Search 1 Tab" : "Search \(tabCount) Tabs"
            // The prompt in the explanatory grey: the field's own placeholder grey was 1.7:1 (measured 2026-12-04).
            TextField(prompt, text: $searchText, prompt: Text(prompt).foregroundStyle(GraphiteChrome.explanatoryText))
                .textFieldStyle(.plain)
                .focused($isSearchFieldFocused)
                .autocorrectionDisabled()
                .onSubmit(showFirstMatch)
                #if canImport(UIKit)
                .submitLabel(.go)
                #else
                .onExitCommand(perform: model.dismiss)
                #endif
            if !searchText.isEmpty {
                Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .tabOverviewGlass(in: Capsule())
    }

    /// Return in the search field shows the first tab found.
    private func showFirstMatch() {
        guard !searchText.isEmpty,
              let tab = TabOverviewSection.sections(of: actions.layout(), matching: searchText, title: actions.title).first?.tabs.first else { return }
        actions.showTab(tab.id)
    }
}

/// Every open tab as a card, as Safari's tab overview, over the whole window while the
/// window's overview model is presented.
struct TabOverviewOverlay: View {
    let model: TabOverviewModel
    @Bindable var workspace: WorkspaceModel

    var body: some View {
        if model.isPresented && workspace.store != nil {
            TabOverview(model: model, actions: workspace.tabOverviewActions(dismiss: model.dismiss))
                .tint(workspace.preferences.accentColor)
                .environment(\.accent, workspace.preferences.accentColor)
                .transition(Self.transition)
        }
    }

    /// Zooms out of the page as it opens and back into it as it closes; on the Mac, where a whole window is large and the
    /// pointer far from it, it only fades.
    private static var transition: AnyTransition {
        #if os(macOS)
        .opacity
        #else
        GraphiteMotion.isReduced ? .opacity : .opacity.combined(with: .scale(scale: 1.06))
        #endif
    }
}

/// The tab overview over the window, with the window hidden from VoiceOver while the overview shows: drawn over it, the
/// open note under it stayed in VoiceOver's reach and in the accessibility check (2026-12-04). Only this modifier reads
/// the model, so presenting the overview does not evaluate the root view again. It takes the overlay rather than the
/// workspace, which it does not need to keep (FR-02).
struct TabOverviewLayer<Overview: View>: ViewModifier {
    let model: TabOverviewModel
    let overview: Overview
    /// The overview was left, also with Escape or Done: the note in front takes the Mac's keyboard, which nobody had.
    var dismissed: @MainActor () -> Void = {}

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(model.isPresented)
            .onChange(of: model.isPresented) { _, isPresented in if !isPresented { dismissed() } }
            .overlay { overview }
    }
}

/// What the tab overview reads from the window's tabs and asks of them. Showing a tab or
/// opening a new one also leaves the overview.
struct TabOverviewActions {
    /// The tabs and sides now, read while the overview is drawn.
    let layout: () -> TabLayout
    let title: (WorkspaceTab) -> String
    let showTab: (UUID) -> Void
    let closeTab: (UUID) -> Void
    /// Closes a tab and returns once its file is saved and the tab closed, or the close was refused.
    let closeTabAndWait: (UUID) async -> Void
    let closeOtherTabs: (UUID) -> Void
    let togglePin: (UUID) -> Void
    /// Moves the first tab to the place of the second, as a card dropped on another.
    let moveTab: (_ tabID: UUID, _ targetTabID: UUID) -> Void
    /// Closes every tab that is not pinned.
    let closeAllTabs: () -> Void
    let openInNewWindow: (VaultPath) -> Void
    let openNewTab: () -> Void
}

/// Shows the tab overview of the window. Any two values are equal, as for
/// `TemplatePickerAction`, so the views that read it do not update needlessly.
struct TabOverviewAction: Equatable {
    let show: () -> Void
    static func == (leftAction: TabOverviewAction, rightAction: TabOverviewAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Nil outside a window that shows the overview.
    @Entry var showTabOverview: TabOverviewAction? = nil
}

/// A side's tabs in the overview: those whose name or folder holds every word searched for.
struct TabOverviewSection: Identifiable {
    /// The tab group's identifier.
    let id: UUID
    /// "Left" or "Right" when the layout is split, "Top" or "Bottom" when it is split one above the other; nil otherwise.
    let title: String?
    let tabs: [WorkspaceTab]
    /// How many tabs the side has, found or not.
    let tabCount: Int

    /// - Parameter mergesSides: Lists every tab in one section with no title, as the iPhone does: it shows no split, and
    ///   a side left from an iPad's layout is not its own place there.
    static func sections(of layout: TabLayout, matching search: String, title: (WorkspaceTab) -> String,
                     mergesSides: Bool = false) -> [TabOverviewSection] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        if mergesSides, let firstGroup = layout.groups.first {
            let tabs = layout.allTabs.filter { tab in matches(tab, words: words, title: title) }
            return tabs.isEmpty ? [] : [TabOverviewSection(id: firstGroup.id, title: nil, tabs: tabs, tabCount: layout.allTabs.count)]
        }
        let sideTitles = layout.splitDirection == .sideBySide ? ["Left", "Right"] : ["Top", "Bottom"]
        return zip(layout.groups, sideTitles).compactMap { group, sideTitle in
            let tabs = group.tabs.filter { tab in matches(tab, words: words, title: title) }
            guard !tabs.isEmpty else { return nil }
            return TabOverviewSection(id: group.id, title: layout.isSplit ? sideTitle : nil, tabs: tabs, tabCount: group.tabs.count)
        }
    }

    /// Whether the tab's name or folder holds every word searched for.
    private static func matches(_ tab: WorkspaceTab, words: [String], title: (WorkspaceTab) -> String) -> Bool {
        let searchedText = title(tab) + " " + (tab.path?.parent.rawValue ?? "")
        return words.allSatisfy { word in searchedText.containsSearchText(word) }
    }
}

/// A card dragged onto another takes its place, also onto a card of the other side: lifted by a long press on a touch
/// screen, as Safari's cards are, and at once with the mouse.
private struct TabCardReordering: ViewModifier {
    let tabID: UUID
    let moveTab: (_ tabID: UUID, _ targetTabID: UUID) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .draggable(TabCardReordering.payloadPrefix + tabID.uuidString)
            .dropDestination(for: String.self) { payloads, _ in
                guard let draggedTabID = payloads.first.flatMap(Self.tabID(inPayload:)), draggedTabID != tabID else { return false }
                withAnimation(GraphiteMotion.animation(for: .surface)) { moveTab(draggedTabID, tabID) }
                return true
            } isTargeted: { isTargeted = $0 }
            .scaleEffect(isTargeted && !GraphiteMotion.isReduced ? 0.94 : 1)
            .animation(GraphiteMotion.animation(for: .control), value: isTargeted)
    }

    /// Marks the text a card carries, so text dragged in from elsewhere is never read as a tab.
    static let payloadPrefix = "graphite-tab:"

    static func tabID(inPayload payload: String) -> UUID? {
        guard payload.hasPrefix(payloadPrefix) else { return nil }
        return UUID(uuidString: String(payload.dropFirst(payloadPrefix.count)))
    }
}

// MARK: Liquid Glass

/// Glass shapes near one another blend, as Liquid Glass bars do. Before iOS 26, the shapes
/// stand on their own.
private struct TabOverviewGlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
    }
}

extension View {
    /// Liquid Glass in the shape, tinted when a tint is given, as the overview's bar and its
    /// cards' buttons are drawn; a material with a hairline before iOS 26.
    @ViewBuilder func tabOverviewGlass(in shape: some Shape, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(Glass.regular.tint(tint).interactive(isInteractive), in: shape)
        } else if let tint {
            background(tint, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay { shape.stroke(GraphiteChrome.hairline) }
        }
    }
}

/// The open tabs' button: Show All Tabs, shown as their number in a rounded square, as Safari and
/// Obsidian mobile show it. The number is a symbol, not drawn text, so the button moves with
/// the rest of the bar to the side of iPhone Duo's display, where the system keeps items
/// showing text in a horizontal bar. Past the highest numbered square, a stack of squares.
struct TabCountLabel: View {
    let count: Int
    static let highestNumberedSquare = 50

    var body: some View {
        Label("Show All Tabs", systemImage: Self.systemImage(forCount: count))
            .contentTransition(.symbolEffect(.replace))
            .animation(GraphiteMotion.animation(for: .control), value: count)
    }

    static func systemImage(forCount count: Int) -> String {
        (0...highestNumberedSquare).contains(count) ? "\(count).square" : "square.on.square"
    }
}
