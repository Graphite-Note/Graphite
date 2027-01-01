/**
 * File: FileListPhoneNavigation.swift
 * -----------------------------------
 * Layer: UI
 * Description: How a phone's file list reaches what is not a file: Calendar, Tags, Properties and plugins' views first in its
 *              ••• menu, and the bar of a list opened over the files, which goes back one level at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 01/01/2027
 */

import SwiftUI
import GraphiteCore

/// A list shown in place of the files on a phone (Tags, Properties and one property's values, Calendar, a plugin's view), or a
/// search started from one: what the bar's back button returns to, and the title. The bar holds these in place of Settings and
/// the vault's name, as a page opened from the files, not a tab beside them (2026-12-24).
struct FileListPhonePage: Equatable {
    /// What one step back does; the levels are Files, a list, one property's values, a search from either.
    enum BackStep { case showFiles, closeProperty, endSearch }

    /// What is in front; nil while a search shows its results, which their own header names.
    let title: String?
    /// The name of the list the back button returns to.
    let backTitle: String
    let backStep: BackStep

    /// How deep the page is: the files are at 0, a list at 1, one property's values at 2, a search from either at 3.
    var depth: Int {
        switch backStep {
        case .showFiles: 1
        case .closeProperty: 2
        case .endSearch: 3
        }
    }

    /// The depth of the page the swipe back slides away to; nil from a search, which is presented over the list.
    var depthSwipedBackTo: Int? {
        backStep == .endSearch ? nil : depth - 1
    }

    /// The size of the bar's names, the system's for its titles at every text size.
    static let barNameSize: CGFloat = 17

    /// The width of the bar over a list `listWidth` points wide between its safe area's insets. On iPhone Duo the system's
    /// buttons stand in a column at one side, which narrows the list and not the bar above it: closed, the list is 382 points
    /// wide and its bar 466, and beside a search field left open there the list was 294. Measured by the list, Back left its
    /// name out (simulator, 2026-12-25). Insets on both sides, an iPhone's in landscape, are the bar's too.
    static func barWidth(listWidth: CGFloat, leadingInset: CGFloat, trailingInset: CGFloat) -> CGFloat {
        listWidth + abs(trailingInset - leadingInset)
    }

    /// Whether the bar has room for the name of the list Back goes to beside the whole title; without it Back is the chevron
    /// alone, so that the title keeps its room. What is taken besides: the margins, the gaps, ••• and the chevron's capsule, as
    /// `PhoneVaultTitleButton.maximumNameWidth` counts them.
    static func hasRoomForBackName(barWidth: CGFloat, titleWidth: CGFloat, backNameWidth: CGFloat) -> Bool {
        let barMargins: CGFloat = 2 * 16
        let gaps: CGFloat = 2 * 12
        let menuButton: CGFloat = 44 + 18
        let backCapsuleAroundTheName: CGFloat = 2 * 12 + 3 + 12
        return titleWidth + backNameWidth <= barWidth - barMargins - gaps - menuButton - backCapsuleAroundTheName
    }

    /// Nil while the files are in front, or a search started from them.
    /// - Parameters:
    ///   - listTitle: The title of the list chosen in place of the files; nil for the files.
    ///   - openedPropertyName: The property whose values the list of properties shows; nil for every property and other lists.
    ///   - filesTitle: What the files are called: "Files", or "Library" where the library takes the list's place.
    init?(listTitle: String?, openedPropertyName: String? = nil, isSearching: Bool, filesTitle: String) {
        guard let listTitle else { return nil }
        if isSearching {
            (title, backTitle, backStep) = (nil, openedPropertyName ?? listTitle, .endSearch)
        } else if let openedPropertyName {
            (title, backTitle, backStep) = (openedPropertyName, listTitle, .closeProperty)
        } else {
            (title, backTitle, backStep) = (listTitle, filesTitle, .showFiles)
        }
    }
}

/// The search of a phone's list as one update has it, compared with the update before to tell a search typed or tapped in the
/// list in front, which leads back to that list, from one asked for elsewhere: a tag tapped in a note, the quick switcher's
/// search inside notes, a link. Those lead back to the files, whatever list was shown before the note.
struct PhoneSearchStart: Equatable {
    let query: String
    /// Counts the requests for the search field from outside the list (`WorkspaceModel.searchFocusRequest`).
    let focusRequest: Int
    let isDocumentInFront: Bool

    func isAskedForElsewhere(after earlier: PhoneSearchStart) -> Bool {
        guard !query.isEmpty, query != earlier.query else { return false }
        return isDocumentInFront || earlier.isDocumentInFront || focusRequest != earlier.focusRequest
    }
}

extension SidebarPanel {
    /// The lists a phone's ••• menu starts with: the calendar, and what the search offers before anything is typed, for whoever
    /// does not look there.
    static func reachedFromMenu(among available: [SidebarPanel], listsBookmarksAboveFiles: Bool) -> [SidebarPanel] {
        available.filter { panel in panel == .calendar } + reachedFromSearch(among: available, listsBookmarksAboveFiles: listsBookmarksAboveFiles)
    }
}

/// What ends a phone's search from outside its field: a list asked for (the search's own Tags and Properties rows, a folder found,
/// Home, a command), a plugin's view, or a step back to the list the search was started from. Emptying the query and taking the
/// keyboard away left the search presented: the bar stayed hidden, with no title and no way back, and the field kept its ×.
struct PhoneSearchEnd: Equatable {
    let panelRequest: WindowSidePanels.PanelRequest?
    /// The type of the plugin's view in front, which it keeps while the plugins start; its identifier is made then.
    let pluginView: String?
    let backCount: Int

    /// Whether the change from `earlier` ends the search. Not one that goes on over the files (`showFileTreeUnderSearch`), nor
    /// one whose field is asked for at the same time (Filter Files).
    func endsSearch(after earlier: PhoneSearchEnd, search: PhoneSearchStart, earlierSearch: PhoneSearchStart) -> Bool {
        self != earlier && search.query.isEmpty && search.focusRequest == earlierSearch.focusRequest
    }
}

/// The first items of the ••• menu of a phone's files: every list that shows in their place, Graphite's and plugins', in one
/// flat group.
struct FileListPhoneMenuLists: View {
    let panels: [SidebarPanel]
    let pluginViews: [CommunityPluginView]
    let showPanel: (SidebarPanel) -> Void
    let showPluginView: (CommunityPluginView) -> Void

    var body: some View {
        Section {
            ForEach(panels) { panel in
                Button(panel.title, systemImage: panel.systemImage) { showPanel(panel) }
            }
            ForEach(pluginViews) { view in
                Button(view.title, systemImage: view.systemImage) { showPluginView(view) }
            }
        }
    }
}

/// What the sidebar follows for the lists a phone shows in place of its files: the ways back that are no button (the swipe from
/// the left edge, and VoiceOver's two-finger scrub), and what a request made elsewhere changes in the list. Elsewhere than on a
/// phone there is no such page, and the content is as it is.
struct FileListPhonePageFollowing: ViewModifier {
    let page: FileListPhonePage?
    let search: PhoneSearchStart
    let searchEnd: PhoneSearchEnd
    /// Whether the search is a phone's list's own, which hides the bar while it is presented.
    let endsSearches: Bool
    /// Told how the search field comes up, for the lists chosen from the search.
    let searchOpening: PhoneSearchOpening
    /// Gives the search field the keyboard again, after the system took the field away while it came up.
    let reopenSearch: () -> Void
    let clock: any ApplicationClock
    /// Goes back one level; does nothing while the files are in front.
    let goBack: () -> Void
    /// A search was asked for outside the list whose page is in front.
    let searchLeftPage: () -> Void
    let panelWasAskedFor: (SidebarPanel) -> Void
    /// Of the search field around the list (`searchable`), which this is inside of; does nothing while no search is presented.
    @Environment(\.dismissSearch) private var dismissSearch
    @Environment(\.isSearching) private var isSearching
    /// A search ended while a note was in front, whose field leaves once the list is: out of the window, the field's presentation
    /// is not to be touched (HUNT-183).
    @State private var endsSearchWhenInFront = false
    #if canImport(UIKit)
    @State private var pagePictures = FileListPagePictures()
    #endif

    private struct Requests: Equatable {
        let searchEnd: PhoneSearchEnd
        let search: PhoneSearchStart
    }

    func body(content: Content) -> some View {
        scrubbingBack(content)
            #if canImport(UIKit)
            .background { if endsSearches { PhoneSearchLeftField(searchOpening: searchOpening) } }
            .background { if PencilToolbarStyle.isPhone { FileListPagePictureTaker(depth: page?.depth ?? 0, pictures: pagePictures) } }
            .background {
                if let page { FileListPageBackSwipe(depthBehind: page.depthSwipedBackTo, pictures: pagePictures, goBack: goBack) }
            }
            #endif
            .onChange(of: isSearching) { _, isSearching in
                searchOpening.searchingChanged(to: isSearching, clock: clock, reopen: reopenSearch)
            }
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.safeAreaInsets.leading != geometry.safeAreaInsets.trailing
            } action: { hasButtonsBesideList in
                searchOpening.hasButtonsBesideList = hasButtonsBesideList
            }
            .onChange(of: search) { earlierSearch, search in
                if page != nil, search.isAskedForElsewhere(after: earlierSearch) { searchLeftPage() }
            }
            .onChange(of: searchEnd.panelRequest) { _, request in
                if let request { panelWasAskedFor(request.panel) }
            }
            .onChange(of: Requests(searchEnd: searchEnd, search: search)) { earlier, requests in
                searchOpening.letSearchEnd()
                endSearch(from: earlier, to: requests)
            }
    }

    private func endSearch(from earlier: Requests, to requests: Requests) {
        guard endsSearches else { return }
        if requests.searchEnd.endsSearch(after: earlier.searchEnd, search: requests.search, earlierSearch: earlier.search) {
            endsSearchWhenInFront = true
        } else if !requests.search.query.isEmpty || requests.search.focusRequest != earlier.search.focusRequest {
            endsSearchWhenInFront = false
        }
        guard endsSearchWhenInFront, !requests.search.isDocumentInFront else { return }
        endsSearchWhenInFront = false
        dismissSearch()
    }

    /// The device never changes, so the choice never makes the list again.
    @ViewBuilder private func scrubbingBack(_ content: Content) -> some View {
        if PencilToolbarStyle.isPhone { content.accessibilityAction(.escape, goBack) } else { content }
    }
}

#if canImport(UIKit)
extension View {
    /// Tells the width of the bar over this list, now and at each change (`FileListPhonePage.barWidth`).
    func onPhoneBarWidthChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        onGeometryChange(for: CGFloat.self) { geometry in
            let insets = geometry.safeAreaInsets
            return FileListPhonePage.barWidth(listWidth: geometry.size.width, leadingInset: insets.leading, trailingInset: insets.trailing)
        } action: { width in action(width) }
    }
}

/// The bar of a list shown in place of the files: the way back where Settings and the vault's name were. The list's title is the
/// bar's own (`navigationTitle`), which the bar places between its buttons and shortens. An item of its own at the title's place
/// did not show (iPhone 17 Pro simulator, 2026-12-24), in a bar whose own title `toolbar(removing:)` takes out.
struct FileListPhonePageToolbarItems: ToolbarContent {
    /// Nil while the files are in front.
    let page: FileListPhonePage?
    let barWidth: CGFloat
    let goBack: () -> Void

    private func showsBackName(of page: FileListPhonePage) -> Bool {
        guard let title = page.title else { return true }
        return FileListPhonePage.hasRoomForBackName(barWidth: barWidth, titleWidth: Self.width(of: title, weight: .semibold),
                                                    backNameWidth: Self.width(of: page.backTitle, weight: .regular))
    }

    /// The width of a name in the bar, whose names keep the size they have at the standard text size.
    private static func width(of name: String, weight: UIFont.Weight) -> CGFloat {
        (name as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: FileListPhonePage.barNameSize, weight: weight)]).width
    }

    var body: some ToolbarContent {
        if let page {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: goBack) {
                    // The name beside the chevron, as a navigation bar's back button has it. In a stack, as the vault's name and a
                    // note's Back are: of a `Label` the bar drew the symbol alone, asked for its title or not.
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.backward").fontWeight(.semibold)
                        if showsBackName(of: page) {
                            WidthCappedLayout(maximumWidth: barWidth / 2) {
                                Text(page.backTitle).font(.system(size: FileListPhonePage.barNameSize)).lineLimit(1)
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .accessibilityLabel("Back to \(page.backTitle)")
                .accessibilityIdentifier("fileListBack")
                // The name keeps its size, so a long press shows it large, as the bar's other names do.
                .accessibilityShowsLargeContentViewer { Label(page.backTitle, systemImage: "chevron.backward") }
            }
        }
    }
}
#endif
