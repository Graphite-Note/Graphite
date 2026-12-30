/**
 * File: MarkdownMacTextView.swift
 * -------------------------------
 * Layer: UI
 * Description: The Mac's note text view: paste and drop, focus, the readable column and link cards.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.16
 * Date: 30/12/2026
 */

#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
import AppKit

/// The Mac's Markdown text view. Pasted and dropped files and images become attachments,
/// items dragged from the sidebar become links, and a click on a link whose markup is
/// concealed follows it, as on the iPad.
final class MarkdownMacTextView: NSTextView {
    /// The section a drag of the text starting at a location carries, and what gives its
    /// block an identifier (`MarkdownEditorSectionDrag`); set by the editor. Optional: this
    /// view is made by `init(usingTextLayoutManager:)`, which skips Swift's property defaults.
    var sectionLinkForDrag: ((Int) -> (transfer: SectionLinkTransfer, prepare: () -> Void)?)?
    /// The section of the drag in progress, which a PDF page it is dropped on prepares and reads.
    var pendingSectionDrag: (transfer: SectionLinkTransfer, prepare: () -> Void)?
    /// The inherited convenience factory currently creates TextKit 1. Source
    /// highlights and native geometry require an explicitly owned TextKit 2 view.
    static func makeScrollableTextView() -> NSScrollView {
        let textView = MarkdownMacTextView(usingTextLayoutManager: true)
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        textView.minSize = .zero
        textView.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = .width
        // The find bar of "Search current file" shows above the note, inside the scroll view.
        textView.usesFindBar = true
        textView.textContainer?.containerSize = CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        return scrollView
    }

    /// Saves pasted or dropped files and images, and links vault items; set by the coordinator.
    var insertAttachment: ((_ data: Data, _ stem: String, _ fileExtension: String, _ range: NSRange) -> Void)?
    /// What saves a file as the note's attachment without this editor, for a file that arrives after the editor has gone;
    /// set by the coordinator.
    var noteAttachmentSaver: (() -> ((_ data: Data, _ stem: String, _ fileExtension: String, _ range: NSRange) -> Void)?)?
    /// The note a paste or drop goes into when the editor leaves the screen before it is read; set by the coordinator.
    var pasteDestination: (() -> PasteDestination?)?
    /// Follows a place in the note past the edits made from now on: the closure returned tells where it is. Set by the
    /// coordinator.
    var followPlace: ((_ range: NSRange) -> @MainActor () -> NSRange)?
    /// Where a drop at a character goes when a drawn block's hidden source is there; set by the coordinator.
    var placeBesideDrawnBlock: ((_ characterIndex: Int) -> Int?)?
    /// The vault of the note shown: a link to an item of another window's vault would name
    /// whatever has that path here.
    var currentVaultRoot: URL?
    var insertLinkToVaultFile: ((VaultPath, NSRange) -> Void)?
    /// Tells the person that a pasted or dropped file could not be read; set by the coordinator.
    var reportUnreadableItem: (() -> Void)?
    /// Follows the link a click lands on and says whether there was one; set by the coordinator.
    var followLinkOnClick: ((_ characterIndex: Int, _ modifierFlags: NSEvent.ModifierFlags) -> Bool)?
    /// Whether a click at a character would tick a box or follow a link; set by the coordinator.
    var isClickTarget: ((_ characterIndex: Int) -> Bool)?
    /// The events after a press; the window's own unless a test gives its own.
    var nextEventAfterPress: (() -> (type: NSEvent.EventType, location: CGPoint)?)?
    /// Checks or unchecks the drawn task box a click lands on and says whether there was
    /// one; set by the coordinator.
    var toggleTaskOnClick: ((_ characterIndex: Int) -> Bool)?
    /// Told the automatic text changes chosen in this note's menus (`MacTextSubstitutions`); set by the editor.
    var substitutionsWereChosen: ((MacTextSubstitutions) -> Void)?
    /// Called when the view takes keyboard focus; set by the coordinator.
    var didBecomeFirstResponder: (() -> Void)?
    /// Called when the view gives up keyboard focus, as when the file list takes it; set by
    /// the coordinator.
    var didResignFirstResponder: (() -> Void)?

    /// The vault's editing shortcuts; set by the editor.
    var keyCommandTable = EditorKeyCommandTable.defaults
    /// The editor's coordinator, which runs the editing command a shortcut names.
    weak var keyCommandOwner: NativeMarkdownEditor.Coordinator?
    /// The preview cards of the links the pointer rests on, which the coordinator owns.
    weak var linkPreviews: EditorLinkPreviews?
    /// The handle beside the block under the pointer, which the coordinator owns.
    weak var blockHandles: MacBlockHandles?
    /// The fold chevrons, an open section's shown while the pointer is over its header; the coordinator owns them.
    weak var foldButtons: MacEditorFoldButtons?
    private var linkTrackingArea: NSTrackingArea?
    /// Which of the pointer's moves are looked at. Nil until the first: Swift's property defaults are skipped here.
    var pointerMoveThrottle: PointerMoveThrottle?

    /// The pointer is watched for links while Page Preview is on, for block handles and for fold chevrons.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let linkTrackingArea {
            removeTrackingArea(linkTrackingArea)
            self.linkTrackingArea = nil
        }
        guard linkPreviews?.isWatchingPointer == true || blockHandles?.watchesPointer == true || foldButtons != nil else { return }
        let options: NSTrackingArea.Options = [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect]
        let trackingArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        linkTrackingArea = trackingArea
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        // The pointer's shape follows every move; what lies under it is looked for less often.
        showBlockDragCursor(at: event.locationInWindow)
        followPointer(event)
    }

    override func cursorUpdate(with event: NSEvent) {
        if !showBlockDragCursor(at: event.locationInWindow) { super.cursorUpdate(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        pointerMoveThrottle?.pointerLeft()
        linkPreviews?.pointerLeft()
        blockHandles?.pointerLeft()
        foldButtons?.pointerLeft()
    }

    /// Escape closes a link's card before anything else.
    override func cancelOperation(_ sender: Any?) {
        pointerMoveThrottle?.dropWaitingPlace()
        if let linkPreviews, linkPreviews.isShowingCard {
            linkPreviews.closeCard()
            return
        }
        super.cancelOperation(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, runKeyCommand(for: event) { return true }
        // A table's cell being edited has the keyboard itself, and its text takes the formatting shortcuts.
        if let cellEditor = window?.firstResponder as? TableCellFieldEditor, cellEditor.isDescendant(of: self),
           let editorCommand = editorCommand(for: event), cellEditor.runInCell(editorCommand) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if runKeyCommand(for: event) { return }
        // Shift-Return breaks the line without a new list item, as Obsidian's Shift-Enter does;
        // AppKit gives it the same `insertNewline:` as Return.
        let returnKeyCodes: Set<UInt16> = [36, 76]  // kVK_Return and kVK_ANSI_KeypadEnter
        if returnKeyCodes.contains(event.keyCode), event.heldModifierKeys == .shift,
           !hasMarkedText(), let keyCommandOwner, !keyCommandOwner.session.completion.isVisible,
           keyCommandOwner.runKeyCommand(.lineBreakInItem, in: self) { return }
        super.keyDown(with: event)
    }

    /// Control-Return: AppKit would write a Unicode line separator, which Markdown readers do
    /// not take as a new line, so it makes the same line break as Shift-Return.
    override func insertLineBreak(_ sender: Any?) {
        if let keyCommandOwner, keyCommandOwner.runKeyCommand(.lineBreakInItem, in: self) { return }
        insertNewline(sender)
    }

    /// Runs the editing command the vault gives the key press; false when it gives none, or
    /// while text is being composed.
    private func runKeyCommand(for event: NSEvent) -> Bool {
        guard !hasMarkedText(), let keyCommandOwner, let editorCommand = editorCommand(for: event) else { return false }
        return keyCommandOwner.runKeyCommand(editorCommand, in: self)
    }

    /// The editing command the vault gives the key press. A press is read by its key and, when that names no
    /// shortcut, by the character it types with ⇧, as the menu bar reads it: on the Swiss French
    /// layout ⌘/ is typed ⇧⌘7.
    private func editorCommand(for event: NSEvent) -> EditorCommand? {
        let combinations = KeyCombination.readings(of: event)
        return combinations.lazy.compactMap({ combination in self.keyCommandTable.command(matching: combination)?.editorCommand }).first
    }

    /// AppKit turns responsive scrolling off for a document view that overrides
    /// `scrollWheel(with:)` unless the view says it is compatible. Off, every event of a
    /// trackpad gesture and its momentum waited for the main thread and nothing was drawn
    /// ahead of the visible text, so scrolling a note never felt like the rest of the Mac.
    /// The override only needs the first event of a gesture: what it does (release the held
    /// line, close a link's card) happens once per gesture.
    override class var isCompatibleWithResponsiveScrolling: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        didScrollByWheel?()
        // A link's card stays where the link was; the note moves away from it.
        pointerMoveThrottle?.dropWaitingPlace()
        linkPreviews?.closeCard()
        super.scrollWheel(with: event)
    }

    /// Called when the view enters a window or first gets a width, the two things a jump
    /// needs to measure the note; set by the coordinator.
    var didBecomeMeasurable: ((MarkdownMacTextView) -> Void)?
    /// Called when the text column moves or changes width, which the views placed over the
    /// text follow; set by the coordinator.
    var didMoveTextColumn: (() -> Void)?
    /// Called before the view leaves its window or takes a new width, while its lines are still
    /// where they were, and after the new width; set by the coordinator.
    var willLeaveWindow: (() -> Void)?
    var willChangeWidth: (() -> Void)?
    var didChangeWidth: (() -> Void)?
    /// AppKit scrolled the view by this distance while it changed its size or laid itself out; nobody scrolled.
    var didScrollItself: ((CGFloat) -> Void)?
    /// The view and those around it have their places at a new width, and nothing has been drawn at it yet.
    var didLayOutAtNewWidth: (() -> Void)?
    private var isWaitingForLayoutAtNewWidth = false
    /// Called when the person scrolls with the wheel or trackpad; set by the coordinator.
    var didScrollByWheel: (() -> Void)?
    /// Called once TextKit has laid out the viewport, as the view scrolls or its text
    /// changes, where the rendered blocks are placed; set by the coordinator.
    var didLayOutViewport: (() -> Void)?

    override func textViewportLayoutControllerDidLayout(_ textViewportLayoutController: NSTextViewportLayoutController) {
        super.textViewportLayoutControllerDidLayout(textViewportLayoutController)
        // Asked to show the cursor after an edit, AppKit moves the viewport to it at the end of the layout, before it scrolls.
        // When the cursor is on screen already nothing scrolls, and the viewport stayed there without text: every drawn block
        // lost its view until the next scroll (HUNT-450). Laid out again, it is back where the note is.
        if textViewportLayoutController.viewportRange?.isEmpty == true, textStorage?.length ?? 0 > 0, !isLayingOutEmptiedViewport {
            isLayingOutEmptiedViewport = true
            defer { isLayingOutEmptiedViewport = false }
            textViewportLayoutController.layoutViewport()
            return
        }
        didLayOutViewport?()
    }

    /// Set while a viewport AppKit left empty is laid out again, which is tried once.
    private var isLayingOutEmptiedViewport = false

    private var canInsertAttachments: Bool { insertAttachment != nil || insertLinkToVaultFile != nil }

    override func becomeFirstResponder() -> Bool {
        let didBecome = super.becomeFirstResponder()
        if didBecome { didBecomeFirstResponder?() }
        return didBecome
    }

    override func resignFirstResponder() -> Bool {
        let didResign = super.resignFirstResponder()
        if didResign { didResignFirstResponder?() }
        return didResign
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { willLeaveWindow?() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { didBecomeMeasurable?(self) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let previousWidth = frame.width
        if newSize.width != previousWidth { willChangeWidth?() }
        changeFrameSize(to: newSize)
        // The view grows taller with its text; only a new width moves the column.
        if newSize.width != previousWidth {
            didMoveTextColumn?()
            didChangeWidth?()
            isWaitingForLayoutAtNewWidth = true
            needsLayout = true
        }
        if previousWidth <= 0, newSize.width > 0 { didBecomeMeasurable?(self) }
    }

    /// Gives the view its new size and the text column its new width in one step. In between, the column was wider or
    /// narrower by the difference for a moment, and TextKit dropped its layout for that, although a readable column is as wide
    /// in a wider pane: with the sidebar moving for a frame, the text on screen jumped to another passage.
    private func changeFrameSize(to newSize: NSSize) {
        let widthFollower = newSize.width == frame.width ? nil : textContainer.flatMap { container in container.widthTracksTextView ? container : nil }
        widthFollower?.widthTracksTextView = false
        reportingOwnScroll { super.setFrameSize(newSize) }
        updateReadableInset()
        guard let widthFollower else { return }
        let columnWidth = max(newSize.width - 2 * textContainerInset.width, 0)
        if abs(widthFollower.size.width - columnWidth) > 0.01 { widthFollower.size.width = columnWidth }
        widthFollower.widthTracksTextView = true
    }

    private func reportingOwnScroll(during change: () -> Void) {
        let previousOffset = visibleRect.minY
        change()
        let distance = visibleRect.minY - previousOffset
        if distance != 0 { didScrollItself?(distance) }
    }

    override func layout() {
        reportingOwnScroll { super.layout() }
        guard isWaitingForLayoutAtNewWidth else { return }
        isWaitingForLayoutAtNewWidth = false
        didLayOutAtNewWidth?()
    }

    override func viewDidEndLiveResize() {
        keepPageHeaderShown { super.viewDidEndLiveResize() }
    }

    /// The room below the last line that the view's height includes now.
    private(set) var appliedRoomBelowText: CGFloat = 0
    /// Set while a new room waits for TextKit's layout to end (`updateRoomBelowTextAfterLayout`).
    var isRoomBelowTextUpdateScheduled = false
    /// Room added below the last line for a switch of view: the reading view showed the note's end higher than this
    /// view scrolls (`NoteViewSwitchPlacement`). It stays until the next switch.
    var roomAddedForShownText: CGFloat = 0 { didSet { if roomAddedForShownText != oldValue { updateRoomBelowTextForVisibleHeight() } } }

    /// TextKit sizes the view to its text through here; the room below the last line is added
    /// to that height (MarkdownMacTextViewRoomBelowText.swift). AppKit also passes the view's
    /// present height through, which has its room already.
    override func setConstrainedFrameSize(_ desiredSize: NSSize) {
        guard desiredSize.height != frame.height else { return super.setConstrainedFrameSize(desiredSize) }
        appliedRoomBelowText = roomBelowText
        super.setConstrainedFrameSize(NSSize(width: desiredSize.width, height: desiredSize.height + appliedRoomBelowText))
    }

    override func resize(withOldSuperviewSize oldSize: NSSize) {
        super.resize(withOldSuperviewSize: oldSize)
        updateRoomBelowTextForVisibleHeight()
    }

    /// The readable column's width (Graphite's, or the vault theme's line width), or nil to
    /// use the whole width; as the iPad editor, the text is centered in it.
    var readableColumnWidth: CGFloat? { didSet { if readableColumnWidth != oldValue { updateReadableInset() } } }
    static let minimumHorizontalInset: CGFloat = 32
    /// The iPad editor's column, so a note wraps alike on both.
    static let graphiteReadableColumnWidth: CGFloat = 740

    private func updateReadableInset() {
        let horizontalInset = readableColumnWidth.map { width in max(Self.minimumHorizontalInset, (frame.width - width) / 2) } ?? Self.minimumHorizontalInset
        defer { layOutInlineTitle() }
        guard abs(textContainerInset.width - horizontalInset) > 0.5 else { return }
        textContainerInset = CGSize(width: horizontalInset, height: textContainerInset.height)
        didMoveTextColumn?()
    }

    override func mouseDown(with event: NSEvent) {
        // Control-click opens the context menu for the place clicked, as a right click does.
        if event.modifierFlags.contains(.control), pluginContextMenuItems != nil || contextMenuEntries != nil {
            rightMouseDown(with: event)
            return
        }
        let characterIndex = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        guard takesClickOnTarget(event) else {
            super.mouseDown(with: event)
            return
        }
        // A press on a link or a box acts on release; one that moves away starts a selection.
        guard outcomeOfPress(event) == .released else {
            super.mouseDown(with: event)
            return
        }
        if toggleTaskOnClick?(characterIndex) == true { return }
        _ = followLinkOnClick?(characterIndex, event.modifierFlags)
    }

    /// Whether a press is on a link or a task box and acts on it. Shift-click extends the selection to the click there too,
    /// as in every text view.
    func takesClickOnTarget(_ event: NSEvent) -> Bool {
        let extendsSelection = event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.command)
        guard event.clickCount == 1, !extendsSelection else { return false }
        return isClickTarget?(characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))) == true
    }

    /// Shows the text the find bar moved to, which a fold or a rendered block can hide; set by
    /// the coordinator.
    var revealFoundText: ((NSRange) -> Void)?

    override func scrollRangeToVisible(_ range: NSRange) {
        if enclosingScrollView?.isFindBarVisible == true, window?.firstResponder !== self { revealFoundText?(range) }
        super.scrollRangeToVisible(range)
    }

    /// The note's name above the text, as on the iPad, drawn by a label the text is inset below.
    var inlineTitle: (text: String, font: NSFont, color: NSColor)? {
        didSet {
            guard inlineTitle?.text != oldValue?.text || inlineTitle?.font != oldValue?.font || inlineTitle?.color != oldValue?.color else { return }
            updateInlineTitleLabel()
        }
    }
    /// The vault's "Right-to-left": a title without a letter starts from the right.
    var runsFromRightToLeft = false { didSet { if runsFromRightToLeft != oldValue { updateInlineTitleLabel() } } }
    var inlineTitleLabel: NSTextField?
    /// The cover and the icon above the title in Live Preview (MarkdownMacTextViewPageHeader.swift); nil draws neither.
    var pageLookHeader: NSView? { didSet { pageHeaderDidChange(from: oldValue) } }
    var pageLookHeaderHeight: CGFloat = 0 {
        didSet {
            guard abs(pageLookHeaderHeight - oldValue) > 0.5 else { return }
            layOutInlineTitle()
            updateRoomBelowTextForVisibleHeight()
        }
    }
    /// The label's measured height, by the width it was measured at: the view's frame changes
    /// with every line typed, and only a new width or title measures it again.
    var measuredInlineTitle: (width: CGFloat, height: CGFloat)?
    /// The "+ Add Property" row under the title (MarkdownMacTextViewAddPropertyRow.swift) and the height it reports.
    var addPropertyRowHost: NSHostingView<NoteTitleAddProperty>?
    var addPropertyRowHeight: CGFloat = 0 { didSet { if addPropertyRowHeight != oldValue { layOutInlineTitle() } } }

    // MARK: Find

    /// The find bar asks whether it may replace a match. What it writes is no typing, also when the note has the keyboard,
    /// as after a click in the text beside the open bar.
    private(set) var isReplacingFoundText = false

    /// `NSTextFinderClient`'s question as `NSTextView` answers it, under its Objective-C name: AppKit declares it on no class.
    @objc(shouldReplaceCharactersInRanges:withStrings:)
    func shouldReplaceFoundText(inRanges ranges: [NSValue], withStrings strings: [String]) -> Bool {
        isReplacingFoundText = true
        defer { isReplacingFoundText = false }
        return shouldChangeText(inRanges: ranges, replacementStrings: strings)
    }

    // MARK: Plugins' menu items and paste

    /// Asks community plugins for their items in the context menu at the cursor; set by the
    /// coordinator while plugins add some.
    var pluginContextMenuItems: (() async -> [NSMenuItem])?
    /// Offers a paste to community plugins that listen; true when one took it over.
    var offerPasteToPlugins: ((_ text: String?, _ html: String?) async -> Bool)?
    /// Whether a pasted web page or rich text becomes Markdown (Obsidian's "Auto convert HTML").
    var convertsPastedHTML = true
    /// What a paste reads; a test gives its own so the person's clipboard is not touched.
    var pastingPasteboard = NSPasteboard.general

    /// The Color, Format, Paragraph and Insert submenus, built when the menu opens; set by the
    /// pane's update, nil outside Source and Live Preview editing.
    var contextMenuEntries: (() -> [EditorContextMenuEntry])?

    override func rightMouseDown(with event: NSEvent) {
        if pluginContextMenuItems != nil || contextMenuEntries != nil { moveCursorForMenu(of: event) }
        super.rightMouseDown(with: event)
    }

    /// As in Obsidian, the menu is for where it was opened: a click outside the selection
    /// moves the cursor there first, so a menu item acts on the word clicked.
    func moveCursorForMenu(of event: NSEvent) {
        let clickedPoint = convert(event.locationInWindow, from: nil)
        let characterIndex = characterIndexForInsertion(at: clickedPoint)
        let isOnSelection = selectedRanges.contains { piece in
            NSLocationInRange(characterIndex, piece.rangeValue) || isOnLastCharacter(of: piece.rangeValue, clickedPoint, insertionIndex: characterIndex)
        }
        guard !isOnSelection else { return }
        setSelectedRange(NSRange(location: characterIndex, length: 0))
    }

    /// Whether a click is on the right half of the last character of `selection`, whose nearest place to insert at is just
    /// past it.
    private func isOnLastCharacter(of selection: NSRange, _ point: CGPoint, insertionIndex: Int) -> Bool {
        guard selection.length > 0, insertionIndex == NSMaxRange(selection), let window else { return false }
        let lastCharacter = (string as NSString).rangeOfComposedCharacterSequence(at: insertionIndex - 1)
        let screenRect = firstRect(forCharacterRange: lastCharacter, actualRange: nil)
        return convert(window.convertFromScreen(screenRect), from: nil).contains(point)
    }

    /// The menu opens at once with Graphite's own items; the plugins' join it at its end when they answer, also while it
    /// is open. A menu closed by then takes them unseen.
    override func menu(for event: NSEvent) -> NSMenu? {
        var menu = super.menu(for: event)
        if let contextMenuEntries {
            let editorMenu = menu ?? NSMenu()
            editorMenu.insertEditorContextMenuEntries(contextMenuEntries())
            menu = editorMenu
        }
        guard let pluginContextMenuItems else { return menu }
        let menuWithPlugins = menu ?? NSMenu()
        Task { @MainActor [weak menuWithPlugins] in
            let items = await pluginContextMenuItems()
            guard let menuWithPlugins, !items.isEmpty else { return }
            if menuWithPlugins.numberOfItems > 0 { menuWithPlugins.addItem(.separator()) }
            for item in items { menuWithPlugins.addItem(item) }
        }
        return menuWithPlugins
    }

    override func paste(_ sender: Any?) {
        let pasteboard = pastingPasteboard
        if canInsertAttachments, insertAttachments(from: pasteboard, at: selectedRange()) { return }
        // Text plugins may take over (Link or Card makes a card of an address); the text is
        // pasted as usual when none does.
        // A web address pasted over selected text links the text to it, as in Obsidian.
        if let pastedText = pasteboard.string(forType: .string), let keyCommandOwner, keyCommandOwner.linkSelectedPieces(to: pastedText, in: self) { return }
        if selectedRanges.count == 1, selectedRange().length > 0, let pastedText = pasteboard.string(forType: .string),
           let edit = MarkdownEditing.linkingSelection(to: pastedText, in: string as NSString, selection: selectedRange()) {
            if shouldChangeText(in: edit.range, replacementString: edit.replacement) {
                replaceCharacters(in: edit.range, with: edit.replacement)
                didChangeText()
                setSelectedRange(edit.selectionAfter)
            }
            return
        }
        if let offerPasteToPlugins, let text = pasteboard.string(forType: .string) {
            let html = pasteboard.string(forType: .html)
            let htmlData = convertsPastedHTML(from: pasteboard) ? pasteboard.data(forType: .html) : nil
            let pastedRange = selectedRange()
            let textWhenPasted = string
            let destination = pasteDestination?()
            Task { @MainActor [weak self] in
                guard !(await offerPasteToPlugins(text, html)) else { return }
                if let destination, destination.isLeft(by: self) { return await destination.insertPage(htmlData, plainText: text, at: pastedRange) }
                guard let self else { return }
                if let htmlData, htmlData.count <= HTMLToMarkdown.maximumConvertedLength {
                    return self.insertConvertedHTML(htmlData, plainText: text, at: pastedRange, textBeforePaste: textWhenPasted, destination: destination)
                }
                // The range was the selection's before the plugins answered: a note changed
                // meanwhile takes the text at its selection now. A note made shorter raised
                // an exception, and a longer one received the text at the wrong place.
                let pastedRange = self.string.isExactly(textWhenPasted) ? pastedRange : self.selectedRange()
                if self.replaceSelectedPieces(with: text, pastedAt: pastedRange) { return }
                if self.insertingFinishedText({ self.shouldChangeText(in: pastedRange, replacementString: text) }) {
                    self.replaceCharacters(in: pastedRange, with: text)
                    self.didChangeText()
                    self.setSelectedRange(NSRange(location: pastedRange.location + (text as NSString).length, length: 0))
                }
            }
            return
        }
        if pasteConvertedHTML(from: pasteboard) { return }
        if let pastedText = pasteboard.string(forType: .string), replaceSelectedPieces(with: pastedText) { return }
        super.paste(sender)
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + MacPastedAttachment.pasteboardTypes + MacDroppedFiles.promisedFileTypes
    }

    /// Whether a drag carries something saved as an attachment or linked, rather than text.
    private func offersAttachments(_ draggingInfo: NSDraggingInfo) -> Bool {
        canInsertAttachments && (MacPastedAttachment.isOffered(on: draggingInfo.draggingPasteboard)
            || (insertAttachment != nil && MacDroppedFiles.hasPromisedFiles(on: draggingInfo.draggingPasteboard)))
    }

    override func draggingEntered(_ draggingInfo: NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingEntered(draggingInfo)
        return offersAttachments(draggingInfo) ? .copy : operation
    }

    override func draggingUpdated(_ draggingInfo: NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingUpdated(draggingInfo)
        return offersAttachments(draggingInfo) ? .copy : operation
    }

    override func performDragOperation(_ draggingInfo: NSDraggingInfo) -> Bool {
        let dropLocation = characterIndexForInsertion(at: convert(draggingInfo.draggingLocation, from: nil))
        let dropRange = NSRange(location: placeBesideDrawnBlock?(dropLocation) ?? dropLocation, length: 0)
        let pasteboard = draggingInfo.draggingPasteboard
        // Photos and Mail promise their files rather than give their addresses; a picture
        // they also put on the pasteboard would lose its name and format.
        if insertAttachment != nil, MacDroppedFiles.hasPromisedFiles(on: pasteboard), !MacDroppedFiles.hasFileAddresses(on: pasteboard),
           pasteboard.availableType(from: [MacPastedAttachment.vaultItemType]) == nil {
            insertReceivedFiles(at: dropRange) { await MacDroppedFiles.read(from: pasteboard) }
            return true
        }
        if canInsertAttachments, insertAttachments(from: pasteboard, at: dropRange) { return true }
        if insertTextDropped(onDrawnBlockWith: draggingInfo, at: dropLocation) { return true }
        if moveLinesDraggedWithinNote(with: draggingInfo, to: dropLocation) { return true }
        return performingDrop(draggingInfo) { super.performDragOperation(draggingInfo) }
    }

    /// Inserts what the pasteboard carries besides text; false when it carries only text.
    private func insertAttachments(from pasteboard: NSPasteboard, at range: NSRange) -> Bool {
        if insertFiles(from: pasteboard, at: range) { return true }
        let attachments = MacPastedAttachment.attachments(on: pasteboard, vaultRoot: currentVaultRoot)
        guard !attachments.isEmpty else { return false }
        for attachment in attachments {
            switch attachment {
            case .vaultItem(let path): insertLinkToVaultFile?(path, range)
            case .file(let data, let stem, let fileExtension): insertAttachment?(data, stem, fileExtension, range)
            case .unreadableFile: reportUnreadableItem?()
            }
        }
        return true
    }
}

/// Hosts a note's scroll view and text view for one SwiftUI view; see the iPad container.
extension MarkdownMacTextView: EditorLinkPreviewSurface {
    var linkPreviewSource: NSString { (textStorage?.string ?? "") as NSString }

    func characterIndex(atWindowPoint windowPoint: CGPoint) -> Int? {
        let point = convert(windowPoint, from: nil)
        guard bounds.contains(point) else { return nil }
        return characterIndexForInsertion(at: point)
    }

    func windowFrames(ofCharacters range: NSRange) -> [CGRect] {
        guard let textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
              let end = contentManager.location(start, offsetBy: range.length), let textRange = NSTextRange(location: start, end: end) else { return [] }
        var frames: [CGRect] = []
        textLayoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            frames.append(self.convert(frame.offsetBy(dx: self.textContainerOrigin.x, dy: self.textContainerOrigin.y), to: nil))
            return true
        }
        return frames
    }
}
#endif
