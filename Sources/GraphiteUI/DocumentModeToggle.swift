/**
 * File: DocumentModeToggle.swift
 * ------------------------------
 * Layer: UI
 * Description: The Write toggle, the control row, and where a document puts Write, Undo and Redo and the Pencil
 *              tools. A note chooses its view with the three-way control instead (`NoteViewModeControl`), on every
 *              platform; a PDF's toggle shows a pencil tip, so the pencil there means ink, and a canvas's shows a hand
 *              on a card.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 1.12
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// The same reading/writing switch for notes, PDF notebooks and canvases: one pencil that
/// is picked up to write and put down to read, as Obsidian's view toggle, rather than a
/// wide segmented control. Writing is marked by the accent and a faint fill, not by color
/// alone, and VoiceOver reads the state. A toolbar too narrow for it moves it into its
/// overflow menu as a checked item, where a segmented control was not offered at all.
struct DocumentModeToggle: View {
    /// What writing means in the document the toggle switches.
    enum Meaning {
        /// Editing a note: the pencil.
        case editing
        /// Writing with the Pencil on a PDF and showing its tools: a pencil tip, as the plain pencil no longer switches
        /// views (a note's view has the three-way control).
        case ink
        /// Choosing, moving and joining a canvas's cards: a hand on a card on every platform, as a canvas holds no ink
        /// and the pencil there means ink only.
        case arranging

        var symbolName: String {
            switch self {
            case .editing: "pencil"
            case .ink: "pencil.tip.crop.circle"
            case .arranging: "rectangle.and.hand.point.up.left"
            }
        }
    }

    @Binding var isWriting: Bool
    /// Drawn by Graphite, for rows outside the window's toolbar such as the tab bar; the
    /// toolbar draws its own toggles.
    var drawsOwnBackground = false
    var meaning = Meaning.editing
    @Environment(\.accent) private var accent

    var body: some View {
        Group {
            if drawsOwnBackground {
                Button { isWriting.toggle() } label: {
                    Image(systemName: meaning.symbolName)
                        .font(.system(size: 16, weight: isWriting ? .semibold : .regular))
                        .foregroundStyle(isWriting ? accent : Color.secondary)
                        .frame(width: 36, height: 36)
                        .background {
                            // Grows in under the symbol as writing begins.
                            RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous)
                                .fill(accent.opacity(0.14))
                                .scaleEffect(isWriting ? 1 : 0.7)
                                .opacity(isWriting ? 1 : 0)
                        }
                        .animation(GraphiteMotion.commandAnimation(for: .control), value: isWriting)
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .pointerHoverHighlight(in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
                .accessibilityLabel("Write")
                .accessibilityValue(isWriting ? "On" : "Off")
                .accessibilityAddTraits(isWriting ? .isSelected : [])
            } else {
                Toggle(isOn: $isWriting) {
                    ToolbarSymbolLabel(title: "Write", systemImage: meaning.symbolName)
                }
                .toggleStyle(.button)
                // The toolbar's buttons are neutral; the toggle in use takes the accent.
                .tint(accent)
            }
        }
        .help(isWriting ? "Writing. Choose to read." : "Reading. Choose to write.")
        .accessibilityIdentifier("documentModePicker")
    }
}

/// A row of its own for Write, Undo, and Redo, when neither the window's toolbar nor the
/// tab bar has room for them (`DocumentToolbarLayout`): quiet, in the page's color, with
/// the controls at its trailing end in the toolbar's order.
struct DocumentControlRow<TrailingControls: View>: View {
    /// The document's Write toggle; nil for a note, whose three-way view control stays in the window's bar.
    var isWriting: Binding<Bool>?
    var meaning = DocumentModeToggle.Meaning.editing
    @ViewBuilder var trailingControls: TrailingControls

    var body: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 8)
            // Neutral, as in the toolbar; the accent marks selection and links.
            trailingControls
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .tint(.secondary)
            if let isWriting {
                DocumentModeToggle(isWriting: isWriting, drawsOwnBackground: true, meaning: meaning)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: GraphiteChrome.barHeight)
        .background(GraphiteChrome.barBackground)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Where a document puts its Write toggle, Undo, and Redo.
enum DocumentToolbarLayout {
    /// The window's toolbar holds the navigation buttons, the title, recording, the
    /// document's own tools, Undo, Redo, Write and More. Narrower than this, iPadOS moves
    /// the last buttons into an overflow menu, where Undo and Redo would be a menu away,
    /// so they move below the toolbar instead: to the end of the tab bar, or to a row of
    /// their own where that has no room either.
    static let minimumDetailWidthForToolbarControls: CGFloat = 1_100

    /// The Mac's toolbar has no Undo and Redo: beside the title, Back, Forward and the search field it held Format,
    /// Insert, Write, More and Sidebar whole down to a documents area of about 600 points, and put Write, More and
    /// Sidebar in its overflow menu at about 520 (measured 2026-11-28 in `ViewSwitchingWindow`). At the iPad's 1,100,
    /// a window of 1,440 points moved Write out of the toolbar whenever the right sidebar opened, and back when it
    /// closed, and SwiftUI made the toolbar's items and their menus again each time (`Docs/View-switching-speed-todo.md`
    /// section 2).
    static let minimumMacDetailWidthForToolbarControls: CGFloat = 640

    /// The window toolbar a document's controls are laid out in.
    enum Toolbar {
        /// iPadOS's, whose overflow menu would hold Undo and Redo a menu away.
        case iPad
        /// The Mac's.
        case mac

        #if os(macOS)
        static let current = Toolbar.mac
        #else
        static let current = Toolbar.iPad
        #endif

        /// Narrower than this, the controls leave this toolbar.
        var minimumDetailWidthForControls: CGFloat {
            switch self {
            case .iPad: DocumentToolbarLayout.minimumDetailWidthForToolbarControls
            case .mac: DocumentToolbarLayout.minimumMacDetailWidthForToolbarControls
            }
        }
    }

    /// The narrowest tab bar that holds the controls and still shows two tabs. Its own
    /// buttons and the controls take about 250 points.
    static let minimumTabBarWidthForControls: CGFloat = 480

    /// The narrowest on a phone, one whole tab beside them: iPhone Duo upright with its links beside the note, or split in
    /// two, has 330 to 370 points a side, and Undo and Redo stood alone in a third row there.
    static let minimumPhoneTabBarWidthForControls: CGFloat = 320

    static func minimumTabBarWidthForControls(on device: SettingsDevice) -> CGFloat {
        device == .phone ? minimumPhoneTabBarWidthForControls : minimumTabBarWidthForControls
    }

    /// Whether the controls leave the window's toolbar for the tab bar or a row below it.
    /// A compact width never does: there, as on a phone, the navigation bar holds only the
    /// document's controls, and moving between files happens in the bottom bar.
    /// Nor does a window of compact height: a Plus or Max phone held sideways is a regular
    /// width but has 430 points of height, and a row of 44 points for three controls is a
    /// tenth of it; its navigation bar holds them.
    /// - Parameters:
    ///   - detailWidth: The width of the documents area, nil when unknown.
    ///   - verticalSizeClass: The window's vertical size class, nil when unknown.
    ///   - barsStandOnSide: Whether the system stands the bars on the side (`sideBarsEdge`): their length is then the
    ///     window's height, not the documents' width, and a row would take height from a display 669 points high.
    ///   - showsBothSides: Whether two documents show at once. On the iPad each side then has its own controls at any
    ///     width: the window's toolbar serves only the side in use, so changing the other side's tool took two taps, one
    ///     of them at the top of the screen (issue #403).
    ///   - toolbar: The toolbar the controls would be in, this platform's unless asked.
    static func usesControlRow(detailWidth: CGFloat?, horizontalSizeClass: UserInterfaceSizeClass?,
                               verticalSizeClass: UserInterfaceSizeClass? = nil, barsStandOnSide: Bool = false,
                               showsBothSides: Bool = false, toolbar: Toolbar = .current) -> Bool {
        if horizontalSizeClass == .compact || verticalSizeClass == .compact || barsStandOnSide { return false }
        if showsBothSides && toolbar == .iPad { return true }
        guard let detailWidth else { return false }
        return detailWidth < toolbar.minimumDetailWidthForControls
    }

    /// Whether the navigation bar and the tab bar give way while the keyboard is up: in a window of compact height, a
    /// phone held sideways, where the keyboard and its format toolbar leave the note about 40 of 400 points otherwise.
    /// Bars on the side stay: the camera keeps their column empty whether they are there or not, so hiding them gave the
    /// note no room and took Home and the More menu away.
    static func hidesChromeWhileTyping(verticalSizeClass: UserInterfaceSizeClass?, isKeyboardShown: Bool,
                                       barsStandOnSide: Bool = false) -> Bool {
        verticalSizeClass == .compact && isKeyboardShown && !barsStandOnSide
    }

    /// Narrower than this, a document's secondary toolbar actions (a PDF's pages, find and
    /// adding pages) go to its More menu, as in a compact width: a window this narrow beside
    /// another app also shows the window's own controls in its toolbar, and the actions
    /// pushed the title and More out of it (reported 2026-10-13).
    static let minimumDetailWidthForSecondaryActions: CGFloat = 760

    static func foldsSecondaryActions(detailWidth: CGFloat?, horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        if horizontalSizeClass == .compact { return true }
        guard let detailWidth else { return false }
        return detailWidth < minimumDetailWidthForSecondaryActions
    }

    /// One icon-only button of the bar, with its share of the capsule around it.
    static let toolbarSlotWidth: CGFloat = 44
    /// What the bar always spends: Back, Forward, recording and More, its margins and the gaps between its groups.
    static let toolbarFixedWidth: CGFloat = 4 * toolbarSlotWidth + 56
    /// How far the title shortens before a button gives way.
    static let minimumToolbarTitleWidth: CGFloat = 100
    /// With no sidebar beside the documents, their bar also holds the sidebar's button and, in a window, the window's
    /// controls, which otherwise stand in the sidebar.
    static let toolbarWidthForWindowControls: CGFloat = toolbarSlotWidth + 80

    /// The narrowest documents area that keeps a PDF's pages and find on the bar, as icons beside the title and More.
    static func minimumDetailWidthForFindAndPages(sidebarIsBeside: Bool) -> CGFloat {
        toolbarFixedWidth + minimumToolbarTitleWidth + 2 * toolbarSlotWidth + (sidebarIsBeside ? 0 : toolbarWidthForWindowControls)
    }

    /// Whether a PDF's pages and find go to More too. They stay on the bar longer than adding pages
    /// (`foldsSecondaryActions`), as the two used most: in a portrait iPad with the sidebar open, about 430 points, the
    /// title shortens for them, and only a narrower bar folds them, so they never push the title and More out.
    static func foldsFindAndPages(detailWidth: CGFloat?, horizontalSizeClass: UserInterfaceSizeClass?, sidebarIsBeside: Bool) -> Bool {
        if horizontalSizeClass == .compact { return true }
        guard let detailWidth else { return false }
        return detailWidth < minimumDetailWidthForFindAndPages(sidebarIsBeside: sidebarIsBeside)
    }

    /// The widest of the widths these rules compare a documents area or a side with that `width` reaches, or 0: every rule
    /// gives the same answer for the band as for the width. A view keeps the band rather than the width, so a sidebar's
    /// slide, which changes the width at every frame, changes its state only where a rule's answer changes: kept as
    /// points, the width re-evaluated the panes, their tab bars and their documents at every frame of the slide
    /// (measured 2026-12-12, 42 to 108 ms stalls and every frame late in a Debug build).
    static func widthBand(of width: CGFloat) -> CGFloat {
        let thresholds = [minimumDetailWidthForToolbarControls, minimumMacDetailWidthForToolbarControls, minimumDetailWidthForSecondaryActions,
                          minimumTabBarWidthForControls, minimumPhoneTabBarWidthForControls,
                          minimumDetailWidthForFindAndPages(sidebarIsBeside: true),
                          minimumDetailWidthForFindAndPages(sidebarIsBeside: false)]
        return thresholds.filter { threshold in threshold <= width }.max() ?? 0
    }

    /// Whether the controls the toolbar has no room for go to the end of a side's tab bar.
    /// A row of their own would take a strip of the page for three controls; the tab bar is
    /// there anyway and mostly empty.
    /// - Parameter tabBarWidth: The width of that side, nil when unknown.
    static func showsControlsInTabBar(usesControlRow: Bool, showsTabBar: Bool, tabBarWidth: CGFloat?,
                                      on device: SettingsDevice) -> Bool {
        guard usesControlRow, showsTabBar, let tabBarWidth else { return false }
        return tabBarWidth >= minimumTabBarWidthForControls(on: device)
    }

    /// Where a side shows the page number of its PDF.
    enum PageNumberPlace {
        /// With Undo, Redo and the button of the pages, wherever those are.
        case withControls
        /// In the side's tab bar, alone.
        case tabBar
        /// Only in the More menu, whose Go to Page… names it.
        case moreMenu
    }

    /// A side of an 11-inch iPad's split is about 410 points wide: its controls share the fixed bar's row there, and the
    /// number took the room of a tool or two. Its tab bar, too narrow for the controls, has room for the number.
    /// - Parameter sideWidth: The width of that side, nil when unknown.
    static func pageNumberPlace(usesControlRow: Bool, showsTabBar: Bool, sideWidth: CGFloat?, on device: SettingsDevice) -> PageNumberPlace {
        guard usesControlRow, device == .pad, let sideWidth, sideWidth < minimumTabBarWidthForControls(on: device) else { return .withControls }
        return showsTabBar ? .tabBar : .moreMenu
    }
}

extension EnvironmentValues {
    /// Whether documents show Write, Undo, and Redo below the navigation bar, in the tab
    /// bar or a row of their own (`DocumentControlRow`); nil where no workspace measured
    /// its width, which then keeps them in the toolbar.
    @Entry var usesDocumentControlRow: Bool? = nil
    /// True where the side's tab bar shows those controls (`TabBarDocumentControls`), so
    /// the document shows no row for them.
    @Entry var showsDocumentControlsInTabBar = false
    /// Where this side shows its PDF's page number (`DocumentToolbarLayout.pageNumberPlace`).
    @Entry var pageNumberPlace = DocumentToolbarLayout.PageNumberPlace.withControls
    /// True where the window shows two sides at once, so the system's Pencil palette, which
    /// hangs from the window, gives way to the fixed bar (`PencilToolbarStyle.inEffect`).
    @Entry var sharesWindowWithOtherSide = false
    /// True on the side that is not focused while the focused side's file is still on its way, such as after Split Right:
    /// this side's document keeps its toolbar until the other one brings its own.
    @Entry var keepsToolbarForSideStillLoading = false
    /// False for the panes of a stacked side that are not its active tab, which share the
    /// side's controls and show no row of their own for them. A side's panes show the row
    /// whether or not the side is focused, so tapping the other side moves nothing.
    @Entry var isActiveInItsSide = true
    /// True where a document's secondary toolbar actions go to its More menu
    /// (`DocumentToolbarLayout.foldsSecondaryActions`).
    @Entry var foldsSecondaryToolbarActions = false
    /// True where a PDF's pages and find go to its More menu as well (`DocumentToolbarLayout.foldsFindAndPages`).
    @Entry var foldsFindAndPagesFromToolbar = false
    /// Whether the sidebar stands beside the documents area, not hidden: it holds the window's controls then.
    @Entry var isSidebarBesideDocuments = false
}

/// Undo, Redo and Write of a side's active document, at the end of its tab bar.
struct TabBarDocumentControls: View {
    let tab: WorkspaceTab
    let document: TabDocument
    let defaultEditingMode: EditingMode
    /// Whether this side is focused, and so shows the Pencil palette of a PDF written on.
    var isFocused = true
    #if canImport(UIKit)
    @AppStorage(PDFAnnotationPreferenceKey.showsToolPicker) private var showsPencilTools = true
    @AppStorage(PencilToolbarStyle.preferenceKey) private var chosenPencilToolbarStyle = PencilToolbarStyle.floating
    @Environment(\.sharesWindowWithOtherSide) private var sharesWindowWithOtherSide
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        // A tab whose file is still loading has the sessions of the file before it.
        if tab.path != nil, document.loadedPath == tab.path {
            if let session = document.markdownSession {
                let isEditing = session.viewMode != .reading
                // A note keeps its three-way view control in the window's bar; only Undo and Redo come here.
                controls(isWriting: nil) {
                    #if canImport(UIKit)
                    if isEditing { UndoRedoButtons(availability: session.undoAvailability) }
                    #endif
                }
            } else {
                #if canImport(UIKit)
                if let session = document.canvasSession {
                    controls(isWriting: Binding(get: { session.isWriting }, set: { isWriting in session.isWriting = isWriting }), meaning: .arranging) {
                        if session.isWriting { UndoRedoButtons(availability: session.undoAvailability) }
                    }
                }
                if let session = document.pdfSession, !session.isProtected {
                    controls(isWriting: Binding(get: { session.isWriting }, set: { isWriting in session.isWriting = isWriting }), meaning: .ink) {
                        // The floating palette has Undo and Redo of its own.
                        if !session.showsFloatingPencilPalette(style: chosenPencilToolbarStyle.inEffect(sharesWindowWithOtherSide: sharesWindowWithOtherSide),
                                                                showsTools: showsPencilTools,
                                                                horizontalSizeClass: horizontalSizeClass, isFocused: isFocused) {
                            UndoRedoButtons(availability: session.undoAvailability)
                        }
                        if PDFPagesListButton.isBesidePen(usesDocumentControlRow: true) {
                            PDFPageNumberButton(session: session, viewer: document.pdfViewer)
                            PDFPagesListButton(viewer: document.pdfViewer)
                        }
                    }
                }
                #endif
            }
        }
    }

    /// The same order as in the window's toolbar: the document's buttons, then Write when the document has one here.
    private func controls<Buttons: View>(isWriting: Binding<Bool>?, meaning: DocumentModeToggle.Meaning = .editing,
                                         @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(spacing: 12) {
            buttons()
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                // The symbols' size of the tab bar's other buttons (`QuietIconButtonStyle`): in the body font Undo and
                // Redo grew larger than them with the text size (second persona review, 2026-12-11).
                .font(.system(size: 15))
                .tint(.secondary)
            if let isWriting {
                DocumentModeToggle(isWriting: isWriting, drawsOwnBackground: true, meaning: meaning)
            }
        }
    }
}
