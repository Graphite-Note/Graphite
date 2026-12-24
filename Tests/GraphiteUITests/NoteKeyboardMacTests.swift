/**
 * File: NoteKeyboardMacTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: On the Mac the keyboard goes to the note of a tab chosen by a key or its tab, comes back to the note when a
 *              palette closes, and waits in the text of a new note no file tree can name.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */
#if os(macOS)
import AppKit
import ObjectiveC
import SwiftUI
import Synchronization
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteKeyboardMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        TabTestBed.close(windows)
        windows = []
    }

    private func show(_ bed: TabTestBed) async throws -> NSWindow {
        let window = TabTestBed.window(width: 900, showing: WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false),
                                                                           create: { _ in }, showQuickSwitcher: {}))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("a note's editor shows") { !TabTestBed.shownNoteTitles(in: window).isEmpty }
        return window
    }

    private func textWithKeyboard(in window: NSWindow) -> String? { (window.firstResponder as? MarkdownMacTextView)?.string }

    func testTheNextTabsNoteTakesTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let window = try await show(bed)
        bed.workspace.activateNeighborTab(forward: true)
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
        bed.workspace.activateTab(atPosition: 1)
        try await waitUntil("Beta has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Beta") == true }
        await bed.workspace.closeTab(bed.tabs[1])
        try await waitUntil("the note left has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    /// What each command leaves in front has the keyboard. It stayed with the note on the side left, which took the words typed
    /// next, or with nobody.
    func testTheNoteACommandPutsInFrontTakesTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace
        let window = try await show(bed)
        workspace.chooseTab(bed.tabs[1])
        func waitForKeyboard(in title: String, after command: String) async throws {
            try await waitUntil("\(title) has the keyboard after \(command)") {
                TabTestBed.layOut(window)
                return self.textWithKeyboard(in: window)?.hasPrefix("# " + title) == true && self.sideWithKeyboard(in: window, of: workspace) == workspace.layout.focusedGroupID
            }
        }
        try await waitForKeyboard(in: "Beta", after: "a click on its tab")
        workspace.toggleStackedTabs()
        try await waitForKeyboard(in: "Beta", after: "Stack Tabs")
        workspace.toggleStackedTabs()
        try await waitForKeyboard(in: "Beta", after: "Unstack Tabs")
        workspace.moveTabToOtherGroup(bed.tabs[1])
        try await waitForKeyboard(in: "Beta", after: "Move Tab to Other Side")
        workspace.focusOtherSide()
        try await waitForKeyboard(in: "Alpha", after: "Focus the Other Side")
        await workspace.closeGroup(workspace.layout.focusedGroupID)
        try await waitForKeyboard(in: "Beta", after: "Close This Side")
        workspace.splitRight()
        try await waitForKeyboard(in: "Beta", after: "Split Right")
        await workspace.reopenClosedTab()
        try await waitForKeyboard(in: "Alpha", after: "Reopen Closed Tab")
        await workspace.duplicateFileInFront(try VaultPath("Alpha.md"))
        XCTAssertEqual(workspace.selection, try VaultPath("Alpha 1.md"))
        try await waitForKeyboard(in: "Alpha", after: "Duplicate")
        await workspace.goBack()
        XCTAssertEqual(workspace.selection, try VaultPath("Alpha.md"))
        try await waitForKeyboard(in: "Alpha", after: "Back")
        let session = try XCTUnwrap(workspace.markdownSession)
        workspace.showNote(session, in: .reading)
        try await waitUntil("the reading view shows") {
            TabTestBed.layOut(window)
            return self.textWithKeyboard(in: window) == nil
        }
        workspace.showNote(session, in: .source)
        try await waitForKeyboard(in: "Alpha", after: "Reading view was left")
    }

    /// Close Other Tabs in the menu of a tab that was not in front put its note in front without the keyboard, which stayed with
    /// the note on the other side.
    func testTheNoteCloseOtherTabsPutsInFrontTakesTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta", "Gamma"], for: self)
        let workspace = bed.workspace
        let window = try await show(bed)
        workspace.moveTabToOtherGroup(bed.tabs[2])
        try await waitUntil("Gamma has the keyboard") { TabTestBed.layOut(window); return self.textWithKeyboard(in: window)?.hasPrefix("# Gamma") == true }
        await workspace.closeOtherTabs(keeping: bed.tabs[0])
        XCTAssertEqual(workspace.selection, try VaultPath("Alpha.md"))
        try await waitUntil("Alpha has the keyboard") { TabTestBed.layOut(window); return self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
        // A tab dragged to the other side's tabs, whose note was not the one typed in.
        workspace.moveTab(bed.tabs[2], toGroup: workspace.layout.groups[0].id, at: 1)
        XCTAssertEqual(workspace.selection, try VaultPath("Gamma.md"))
        try await waitUntil("Gamma has the keyboard again") { TabTestBed.layOut(window); return self.textWithKeyboard(in: window)?.hasPrefix("# Gamma") == true }
    }

    /// Reading view, a PDF or an empty tab has no text to type in: the note on the side left lets the keyboard go.
    func testTheNoteLeftForASideWithoutTextLetsTheKeyboardGo() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace
        try XCTUnwrap(workspace.document(for: bed.tabs[0]).markdownSession).viewMode = .reading
        let window = try await show(bed)
        try makeKeyWindow(window)
        workspace.moveTabToOtherGroup(bed.tabs[1])
        try await waitUntil("Beta has the keyboard") {
            TabTestBed.layOut(window)
            return self.textWithKeyboard(in: window)?.hasPrefix("# Beta") == true
        }
        workspace.focusOtherSide()
        XCTAssertEqual(workspace.selection, try VaultPath("Alpha.md"))
        XCTAssertNil(textWithKeyboard(in: window), "Words typed now went into Beta.")
    }

    /// A click where nothing takes the keyboard (a reading view, a picture, a canvas) brings its side in front.
    func testAClickOnTheOtherSideTakesTheKeyboardFromTheNoteOnThisOne() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace
        let alpha = try XCTUnwrap(workspace.document(for: bed.tabs[0]).markdownSession)
        alpha.viewMode = .reading
        let window = try await show(bed)
        try makeKeyWindow(window)
        workspace.moveTabToOtherGroup(bed.tabs[1])
        func waitForBeta() async throws {
            try await waitUntil("Beta has the keyboard") {
                TabTestBed.layOut(window)
                return self.textWithKeyboard(in: window)?.hasPrefix("# Beta") == true
            }
        }
        try await waitForBeta()
        workspace.focusClickedSide(workspace.layout.groups[1].id)
        XCTAssertNotNil(textWithKeyboard(in: window), "A click on its own side leaves the keyboard with it.")
        workspace.focusClickedSide(workspace.layout.groups[0].id)
        XCTAssertNil(textWithKeyboard(in: window), "Words typed now went into Beta.")

        // A checkbox clicked in the other side's editor: typing goes on there.
        workspace.focusOtherSide()
        try await waitForBeta()
        alpha.viewMode = .livePreview
        try await waitUntil("Alpha's editor") { TabTestBed.layOut(window); return alpha.isEditorAttached }
        workspace.focusClickedSide(workspace.layout.groups[0].id)
        try await waitUntil("Alpha has the keyboard") {
            TabTestBed.layOut(window)
            return self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true
        }
    }

    /// A file loaded in one window took the keyboard from the note being typed in, in another.
    func testAReadingViewShownInOneWindowLeavesTheNoteTypedInInAnotherAlone() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self), otherBed = try await TabTestBed.make(notes: ["Beta"], for: self)
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        alpha.viewMode = .reading
        let otherWindow = try await show(otherBed)
        otherBed.workspace.chooseTab(otherBed.tabs[0])
        try await waitUntil("Beta has the keyboard") { self.textWithKeyboard(in: otherWindow)?.hasPrefix("# Beta") == true }
        try makeKeyWindow(otherWindow)

        bed.workspace.returnKeyboardToActiveNote()
        XCTAssertNotNil(textWithKeyboard(in: otherWindow), "Typing goes on in the other window.")
        XCTAssertNil(bed.workspace.noteTypedIn)
        otherBed.workspace.returnKeyboardToActiveNote()
        XCTAssertNotNil(textWithKeyboard(in: otherWindow))
    }

    /// The daily note took the keyboard from a field clicked while its settings were still in iCloud.
    func testAFieldClickedWhileACommandWaitsForItsFileKeepsTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self)
        let workspace = bed.workspace
        let window = try await showWithField(bed)
        workspace.chooseTab(bed.tabs[0])
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window) != nil }
        let root = try XCTUnwrap(workspace.store).root
        let waitingFile = try FileThatWaitsToBeRead(at: root.appendingPathComponent(".obsidian/daily-notes.json"))

        // Runs up to its wait for the file.
        let command = Task.immediate { @MainActor in await workspace.openDailyNoteToType() }
        XCTAssertTrue(window.makeFirstResponder(try XCTUnwrap(textField(in: window.contentView))))
        waitingFile.stopWaiting()
        await command.value

        let session = try XCTUnwrap(workspace.markdownSession)
        XCTAssertNotEqual(session.path, try VaultPath("Alpha.md"))
        try await waitUntil("the daily note's editor shows") {
            TabTestBed.layOut(window)
            return session.isEditorAttached && !session.startsEditingWhenShown
        }
        XCTAssertEqual((window.firstResponder as? NSTextView)?.isFieldEditor, true, "What is typed goes on into the field.")
    }

    /// The same while Back, or the tab closed last, waits for a note that is still in iCloud.
    func testAFieldClickedWhileANoteComesKeepsTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self)
        let workspace = bed.workspace
        let window = try await showWithField(bed)
        let root = try XCTUnwrap(workspace.store).root, beta = try VaultPath("Beta.md")
        try Data("# Beta".utf8).write(to: beta.url(in: root))
        await workspace.open(beta)
        try await waitUntil("Beta shows") { TabTestBed.shownNoteTitles(in: window) == ["Beta"] }
        func waitForAlphaInAField(after command: @escaping @MainActor () async -> Void) async throws {
            let isAwaited = Mutex(false), downloadEnded = DispatchSemaphore(value: 0)
            defer { downloadEnded.signal() }
            workspace.store = VaultStore(root: root, readContents: { location in
                if location.lastPathComponent == "Alpha.md" {
                    isAwaited.withLock { isAwaited in isAwaited = true }
                    downloadEnded.wait()
                    downloadEnded.signal()
                }
                return try Data(contentsOf: location)
            })
            window.makeFirstResponder(nil)
            let running = Task { @MainActor in await command() }
            try await waitUntil("the note is awaited") { isAwaited.withLock { isAwaited in isAwaited } }
            XCTAssertTrue(window.makeFirstResponder(try XCTUnwrap(textField(in: window.contentView))))
            downloadEnded.signal()
            await running.value
            let session = try XCTUnwrap(workspace.markdownSession)
            XCTAssertEqual(session.path.name, "Alpha.md")
            try await waitUntil("the note's editor shows") {
                TabTestBed.layOut(window)
                return session.isEditorAttached && !session.startsEditingWhenShown
            }
            XCTAssertEqual((window.firstResponder as? NSTextView)?.isFieldEditor, true, "What is typed goes on into the field.")
        }
        try await waitForAlphaInAField { await workspace.goBack() }
        await workspace.closeTab(workspace.layout.activeTab.id)
        try await waitForAlphaInAField { await workspace.reopenClosedTab() }
    }

    /// The panes with a text field above them, in the window in front.
    private func showWithField(_ bed: TabTestBed) async throws -> NSWindow {
        let window = TabTestBed.window(width: 900, showing: VStack {
            TextField("Name", text: .constant(""))
            WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("Alpha's editor shows") { TabTestBed.shownNoteTitles(in: window) == ["Alpha"] }
        try makeKeyWindow(window)
        return window
    }

    private func textField(in view: NSView?) -> NSTextField? {
        (view as? NSTextField).flatMap { field in field.isEditable ? field : nil } ?? view?.subviews.lazy.compactMap(textField).first
    }

    /// The process of a test is never in front, so it has no key window of its own.
    private func makeKeyWindow(_ window: NSWindow) throws {
        _ = NSApplication.shared
        let getter = try XCTUnwrap(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow)))
        let answersWindow: @convention(block) (NSApplication) -> NSWindow? = { [weak window] _ in window }
        let systemsAnswer = method_setImplementation(getter, imp_implementationWithBlock(answersWindow))
        addTeardownBlock { @MainActor in method_setImplementation(getter, systemsAnswer) }
    }

    /// The side whose editor has the keyboard, by its place in the window.
    private func sideWithKeyboard(in window: NSWindow, of workspace: WorkspaceModel) -> UUID? {
        guard let editor = window.firstResponder as? MarkdownMacTextView else { return nil }
        guard workspace.layout.isSplit else { return workspace.layout.focusedGroupID }
        return workspace.layout.groups[editor.convert(editor.visibleRect, to: nil).midX < window.frame.width / 2 ? 0 : 1].id
    }

    func testAClickedTabTakesTheKeyboardAndAFileOpenedOtherwiseDoesNot() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        await bed.workspace.open(try VaultPath("Alpha.md"))
        XCTAssertFalse(alpha.startsEditingWhenShown, "The file tree opens files this way and keeps the arrow keys.")
        bed.workspace.chooseTab(bed.tabs[0])
        XCTAssertTrue(alpha.startsEditingWhenShown)
        bed.workspace.activateTab(bed.tabs[1])
        XCTAssertFalse(alpha.startsEditingWhenShown, "Left before it was shown: it no longer asks.")
    }

    /// Open to the Right, Open in New Tab and links left the keyboard with the note on the side left, which took the words typed
    /// next, or with nobody.
    func testAFileOpenedFromTheNoteTypedInTakesItsKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace
        await workspace.closeTab(bed.tabs[1])
        let window = try await show(bed)
        let alpha = try VaultPath("Alpha.md"), beta = try VaultPath("Beta.md")
        func waitForKeyboard(in title: String, after opening: String) async throws {
            try await waitUntil("\(title) has the keyboard \(opening)") {
                TabTestBed.layOut(window)
                return self.textWithKeyboard(in: window)?.hasPrefix("# " + title) == true && self.sideWithKeyboard(in: window, of: workspace) == workspace.layout.focusedGroupID
            }
        }
        workspace.chooseTab(bed.tabs[0])
        try await waitForKeyboard(in: "Alpha", after: "at first")
        await workspace.open(beta, placement: .newTab)
        try await waitForKeyboard(in: "Beta", after: "in a new tab")
        await workspace.open(alpha, placement: .otherGroup)
        try await waitForKeyboard(in: "Alpha", after: "on the other side")
        await workspace.open(beta, placement: .currentTab)
        try await waitForKeyboard(in: "Beta", after: "in the same tab")
    }

    /// A right-click leaves the other side in front. A picture opened "to the Left" from the left side, or in a new tab of the
    /// other one, and a canvas's card did the same.
    func testAMenuOnTheSideNotInFrontOpensBesideThatSide() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta", "Gamma"], for: self)
        let workspace = bed.workspace, gamma = try VaultPath("Gamma.md")
        await workspace.closeTab(bed.tabs[2])
        workspace.moveTabToOtherGroup(bed.tabs[1])
        let left = workspace.layout.groups[0].id, right = workspace.layout.groups[1].id
        XCTAssertEqual(workspace.layout.focusedGroupID, right)
        XCTAssertEqual(workspace.openOnOtherSideTitle, "Open to the Left")
        XCTAssertEqual(workspace.pictureTabOpening(fromTab: bed.tabs[0]).otherSideTitle, "Open to the Right")
        XCTAssertEqual(workspace.listedFileMenuActions(for: gamma, fromTab: bed.tabs[0]).otherSideTitle, "Open to the Right")

        workspace.pictureTabOpening(fromTab: bed.tabs[0]).open(gamma, .newTab)
        try await waitUntil("Gamma is open") { workspace.selection == gamma }
        XCTAssertEqual(workspace.layout.focusedGroupID, left)
        await workspace.closeTab(workspace.layout.activeTab.id)
        workspace.focusGroup(right)
        workspace.listedFileMenuActions(for: gamma, fromTab: bed.tabs[0]).open(.otherGroup)
        try await waitUntil("Gamma is open again") { workspace.selection == gamma }
        XCTAssertEqual(workspace.layout.focusedGroupID, right)
        XCTAssertEqual(workspace.layout.groups[0].tabs.map(\.path?.name), ["Alpha.md"])

        // Open on a row of a base in Alpha: in its own side, not in place of Beta in front.
        await workspace.closeTab(workspace.layout.activeTab.id)
        let base = try XCTUnwrap(workspace.baseEmbedContext(for: VaultPath("Alpha.md"), inTab: bed.tabs[0]))
        base.open(gamma)
        try await waitUntil("Gamma takes Alpha's place") { workspace.layout.groups[0].tabs.map(\.path) == [gamma] }
        XCTAssertEqual(workspace.layout.focusedGroupID, left)
        XCTAssertEqual(workspace.layout.groups[1].tabs.map(\.path?.name), ["Beta.md"])
    }

    /// The file list has the keyboard, or nothing: what it opens leaves the arrow keys to it.
    func testAFileOpenedWhileNoNoteIsTypedInDoesNotTakeTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let window = try await show(bed)
        window.makeFirstResponder(nil)
        await bed.workspace.open(try VaultPath("Alpha.md"), placement: .otherGroup)
        let session = try XCTUnwrap(bed.workspace.markdownSession)
        XCTAssertFalse(session.startsEditingWhenShown)
        try await waitUntil("Alpha's editor shows") { TabTestBed.layOut(window); return session.isEditorAttached }
        XCTAssertNil(textWithKeyboard(in: window))
    }

    func testANoteInReadingViewIsLeftAlone() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        alpha.viewMode = .reading
        bed.workspace.chooseTab(bed.tabs[0])
        XCTAssertFalse(alpha.startsEditingWhenShown)
    }

    func testANewNoteWithoutAFileTreeStaysUntitledWithTheCursorInItsText() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self)
        await bed.workspace.createUntitledNote(in: nil, namedIn: .fileTreeRow)
        XCTAssertEqual(bed.workspace.selection, try VaultPath("Untitled.md"))
        XCTAssertNil(bed.workspace.fileSheet, "No sheet asks for a name.")
        XCTAssertEqual(bed.workspace.markdownSession?.startsEditingWhenShown, true)
    }

    // MARK: Palettes

    /// HUNT-876: the view behind a palette referred weakly to the window it left, which stops the app when the window
    /// itself is going away.
    func testAWindowCanGoAwayWithAPaletteOpen() {
        weak var goneWindow: NSWindow?
        autoreleasepool {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            let content = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 200)), note = NSTextView(frame: content.bounds)
            window.contentView = content
            content.addSubview(note)
            XCTAssertTrue(window.makeFirstResponder(note))
            content.addSubview(PaletteKeyboardReturnView())
            goneWindow = window
        }
        XCTAssertNil(goneWindow, "The window went with the palette still in it.")
    }

    @Observable fileprivate final class Shown { var isPaletteShown = false }

    private struct NoteTextView: NSViewRepresentable {
        let textView: NSTextView
        func makeNSView(context: Context) -> NSTextView { textView }
        func updateNSView(_ view: NSTextView, context: Context) {}
    }

    private struct NoteUnderPalette: View {
        let shown: Shown
        let textView: NSTextView
        @State private var query = ""

        var body: some View {
            NoteTextView(textView: textView)
                .overlay {
                    if shown.isPaletteShown {
                        PaletteOverlay(close: { shown.isPaletteShown = false }) {
                            QuickPalette(prompt: "Find", query: $query, items: [], emptyMessage: "None", close: { shown.isPaletteShown = false })
                        }
                    }
                }
        }
    }

    func testAClosedPaletteGivesTheKeyboardBackToTheNote() async throws {
        let shown = Shown()
        let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        let window = TabTestBed.window(width: 700, height: 400, showing: NoteUnderPalette(shown: shown, textView: textView))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the note is in the window") { textView.window === window }
        XCTAssertTrue(window.makeFirstResponder(textView))
        shown.isPaletteShown = true
        try await waitUntil("the palette's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        shown.isPaletteShown = false
        try await waitUntil("the note has the keyboard again") { window.firstResponder === textView }
    }

    private struct NoteUnderZoomedPicture: View {
        let shown: Shown
        let textView: NSTextView
        let picture: URL

        var body: some View {
            NoteTextView(textView: textView)
                .overlay {
                    if shown.isPaletteShown { ImageZoomOverlay(location: picture, title: picture.lastPathComponent) { shown.isPaletteShown = false } }
                }
        }
    }

    /// The zoom has no field: once it closed, the window's hosting view kept the keyboard and typing did nothing.
    func testAClosedZoomedPictureGivesTheKeyboardBackToTheNote() async throws {
        let shown = Shown()
        let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        let picture = try TemporaryVault.make(prefix: "ZoomKeyboard", for: self).root.appendingPathComponent("Missing.png")
        let window = TabTestBed.window(width: 700, height: 400, showing: NoteUnderZoomedPicture(shown: shown, textView: textView, picture: picture))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the note is in the window") { textView.window === window }
        XCTAssertTrue(window.makeFirstResponder(textView))
        shown.isPaletteShown = true
        try await waitUntil("the zoom has the keyboard") { window.firstResponder !== textView }
        shown.isPaletteShown = false
        try await waitUntil("the note has the keyboard again") { window.firstResponder === textView }
    }

    private struct PanesUnderPalette: View {
        let workspace: WorkspaceModel
        let shown: Shown
        let overview: TabOverviewModel
        @State private var query = ""

        var body: some View {
            NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            }
            .modifier(TabOverviewLayer(model: overview, overview: TabOverviewOverlay(model: overview, workspace: workspace),
                                       dismissed: workspace.returnKeyboardToActiveNote))
            .overlay {
                if shown.isPaletteShown {
                    PaletteOverlay(close: { shown.isPaletteShown = false }) {
                        QuickPalette(prompt: "Find", query: $query, items: [], emptyMessage: "None", close: { shown.isPaletteShown = false })
                    }
                }
            }
        }
    }

    /// Alpha and Beta in tabs, Beta in front, in a window that can show a palette and the tab overview over them.
    private func showPanesUnderPalette() async throws -> (bed: TabTestBed, shown: Shown, overview: TabOverviewModel, window: NSWindow) {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let shown = Shown(), overview = TabOverviewModel(clock: bed.workspace.clock)
        let window = TabTestBed.window(width: 900, showing: PanesUnderPalette(workspace: bed.workspace, shown: shown, overview: overview))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("Beta shows") { TabTestBed.shownNoteTitles(in: window) == ["Beta"] }
        return (bed, shown, overview, window)
    }

    /// ⌃Tab under the quick switcher gave the keyboard to the note behind it: the words typed next went into that note.
    func testATabChosenUnderAPaletteTakesTheKeyboardOnlyOnceThePaletteHasGone() async throws {
        let (bed, shown, _, window) = try await showPanesUnderPalette()
        shown.isPaletteShown = true
        try await waitUntil("the palette's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        bed.workspace.activateNeighborTab(forward: true)
        XCTAssertTrue(alpha.startsEditingWhenShown)
        try await waitUntil("Alpha's editor has asked for the keyboard") {
            TabTestBed.layOut(window)
            return !alpha.startsEditingWhenShown
        }
        XCTAssertEqual((window.firstResponder as? NSTextView)?.isFieldEditor, true, "The palette keeps the keyboard.")
        shown.isPaletteShown = false
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    /// Escape and Done left the keyboard with nobody, and ⌘W and ⌃Tab gave it to the note under the overview.
    func testTheTabOverviewGivesTheKeyboardToTheNoteInFrontWhenItIsLeft() async throws {
        let (bed, _, overview, window) = try await showPanesUnderPalette()
        bed.workspace.presentTabOverview(overview)
        try await waitUntil("the overview covers the note") {
            TabTestBed.layOut(window)
            guard let content = window.contentView else { return false }
            return Self.showsKeyboardReturn(in: content)
        }
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        bed.workspace.activateTab(atPosition: 0)
        try await waitUntil("Alpha's editor has asked for the keyboard") {
            TabTestBed.layOut(window)
            return !alpha.startsEditingWhenShown
        }
        XCTAssertNil(textWithKeyboard(in: window), "What is typed is for the overview's search.")
        overview.dismiss()
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    /// A window with an earlier note that has the keyboard, the overview's search and the note chosen later, with the tab
    /// overview and then a palette over them.
    private func windowUnderTwoCovers() -> (earlier: NSTextView, search: NSTextView, chosen: NSTextView,
                                            overview: PaletteKeyboardReturnView, palette: PaletteKeyboardReturnView, window: NSWindow) {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let texts = (0..<3).map { _ in NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 100)) }
        for text in texts { window.contentView?.addSubview(text) }
        let overview = PaletteKeyboardReturnView(), palette = PaletteKeyboardReturnView()
        window.makeFirstResponder(texts[0])
        window.contentView?.addSubview(overview)
        window.makeFirstResponder(texts[1])
        window.contentView?.addSubview(palette)
        window.makeFirstResponder(nil)
        return (texts[0], texts[1], texts[2], overview, palette, window)
    }

    /// ⌃Tab in a palette over Show All Tabs, then Escape, gave the keyboard to the note under the overview (HUNT-881).
    func testANoteChosenUnderAPaletteOverTheOverviewWaitsForBothToGo() async throws {
        let (_, search, chosen, overview, palette, window) = windowUnderTwoCovers()
        XCTAssertTrue(PaletteKeyboardReturnView.keepsKeyboard(from: chosen))
        palette.removeFromSuperview()
        try await waitUntil("the overview's search has the keyboard") { window.firstResponder === search }
        window.makeFirstResponder(nil)
        overview.removeFromSuperview()
        try await waitUntil("the chosen note has the keyboard") { window.firstResponder === chosen }
    }

    func testThePaletteGivesTheKeyboardBackWhenTheOverviewUnderItWentFirst() async throws {
        let (earlier, _, _, overview, palette, window) = windowUnderTwoCovers()
        overview.removeFromSuperview()
        window.makeFirstResponder(nil)
        palette.removeFromSuperview()
        try await waitUntil("the note has the keyboard") { window.firstResponder === earlier }
    }

    private static func showsKeyboardReturn(in view: NSView) -> Bool {
        view is PaletteKeyboardReturnView || view.subviews.contains { subview in showsKeyboardReturn(in: subview) }
    }
}
#endif
