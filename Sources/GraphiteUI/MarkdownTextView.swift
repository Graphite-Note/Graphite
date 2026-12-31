/**
 * File: MarkdownTextView.swift
 * ----------------------------
 * Layer: UI
 * Description: The iPad's and iPhone's note text view: paste, focus and the readable column; what a drop inserts is in
 *              MarkdownTextViewDrops.swift.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.20
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UniformTypeIdentifiers
import GameController
import GraphiteCore
import UIKit

/// A TextKit 2 text view that keeps a readable column centered on wide screens and
/// hosts Live Preview's rendered blocks.
final class MarkdownTextView: UITextView {
    /// Makes the toolbar above the keyboard. It is built the first time the keyboard asks for
    /// it: making its buttons took about 38 ms, at every note opened or switched to, also for
    /// notes only read.
    var makeKeyboardToolbar: (() -> UIView)? {
        didSet { builtKeyboardToolbar = nil }
    }
    private var builtKeyboardToolbar: UIView?
    /// Whether a hardware keyboard is attached, which leaves out the iPad's strip (`MarkdownTextViewHardwareKeyboard`).
    /// Hosted tests replace it: a simulator counts the Mac's keyboard as attached.
    var isHardwareKeyboardAttached: () -> Bool = { GCKeyboard.coalesced != nil }
    /// The iPhone's keyboard bar once the keyboard asked for it, without building it.
    var builtPhoneKeyboardBar: PhoneKeyboardBar? { builtKeyboardToolbar as? PhoneKeyboardBar }
    /// The tap on the text that brings the keyboard back from a writing panel (`MarkdownTextViewKeyboardPanels.swift`).
    private let keyboardPanelReturnTap = KeyboardPanelReturnTap()
    /// The text view showing a writing panel in its keyboard's place: this one, or a table cell's editor inside it.
    weak var keyboardPanelHost: UITextView?

    override var inputAccessoryView: UIView? {
        get {
            // No strip of Graphite's at the screen's bottom with a hardware keyboard (`MarkdownTextViewHardwareKeyboard`).
            if leavesOutKeyboardToolbar { return super.inputAccessoryView }
            if builtKeyboardToolbar == nil { builtKeyboardToolbar = makeKeyboardToolbar?() }
            return builtKeyboardToolbar ?? super.inputAccessoryView
        }
        set { super.inputAccessoryView = newValue }
    }

    static let readableColumnWidth: CGFloat = 740
    static let minimumHorizontalInset: CGFloat = 28
    var usesReadableLineLength = true { didSet { setNeedsLayout() } }
    /// The readable column's width: Graphite's, or the vault theme's line width.
    var readableColumnWidth: CGFloat = MarkdownTextView.readableColumnWidth { didSet { if readableColumnWidth != oldValue { setNeedsLayout() } } }
    /// The note's name above the text, drawn by a label the text is inset below, or by the phone's editable title
    /// (`MarkdownTextViewInlineTitle`).
    var inlineTitle: (text: String, font: UIFont, color: UIColor)? {
        didSet {
            guard inlineTitle?.text != oldValue?.text || inlineTitle?.font != oldValue?.font || inlineTitle?.color != oldValue?.color else { return }
            updateInlineTitleView()
        }
    }
    /// The vault's "Right-to-left": a title without a letter starts from the right.
    var runsFromRightToLeft = false { didSet { if runsFromRightToLeft != oldValue { updateInlineTitleView() } } }
    /// Makes the inline title a field that renames the note (the phone's Live Preview and Source mode); nil keeps a label.
    var inlineTitleRenaming: InlineTitleRenaming? { didSet { inlineTitleRenamingDidChange(hadRenaming: oldValue != nil) } }
    /// Return in the editable title: the cursor goes to the start of the note's text.
    var moveToTextFromTitle: (() -> Void)?
    /// The label or the editable title (`InlineTitleEditor`) showing `inlineTitle`.
    var inlineTitleView: UIView?
    /// Undo and Redo of the note's one history, for everything in the system that asks this view.
    let noteUndoManager = NoteUndoManager()
    override var undoManager: UndoManager? { noteUndoManager }
    /// UIKit's own history of the view, in which it records typing whatever `undoManager` answers. It is kept empty: it would
    /// hold every change a second time, and nothing asks it.
    var systemUndoManager: UndoManager? { super.undoManager }
    /// A touch reached the note's text, not a rendered block: the phone's open property row goes calm.
    var didTouchText: (() -> Void)?
    /// A row under the inline title, the phone's Add Property under a new note's title (`MarkdownTextViewTitleAccessory`).
    var titleAccessory: UIViewController? { didSet { titleAccessoryDidChange(from: oldValue) } }
    var titleAccessoryHeight: CGFloat = 0 { didSet { if titleAccessoryHeight != oldValue { setNeedsLayout() } } }
    /// The phone's cover and icon above the inline title in Live Preview (`MarkdownTextViewPageHeader`).
    var pageHeader: UIViewController? { didSet { pageHeaderDidChange(from: oldValue) } }
    var pageHeaderHeight: CGFloat = 0 { didSet { if pageHeaderHeight != oldValue { setNeedsLayout() } } }
    /// The view's height the cover is sized from, which the keyboard does not change.
    var pageHeaderViewHeight = PageHeaderViewHeight()
    /// The phone's glass bars over the text and whether a scroll hid the bottom one (`MarkdownTextViewPhoneBars.swift`).
    var phoneBars = PhoneBarsOverText() { didSet { if phoneBars != oldValue { applyPhoneBarsInsets(previousTop: oldValue.covered.top) } } }
    static let topInset: CGFloat = 32
    static let inlineTitleSpacing: CGFloat = 20
    var didLayout: ((MarkdownTextView) -> Void)?
    /// Called once TextKit has laid out the lines on screen, which UIKit has it do after the view's own layout pass. Never
    /// called on iOS 26, where UIKit keeps that moment to itself.
    var didLayOutViewport: ((MarkdownTextView) -> Void)?
    /// Called after the phone's bars changed the content insets, which UIKit can move the offset for.
    var didChangeBarsInsets: (() -> Void)?
    /// Runs before the view takes a new width, while the old layout still says what is at its top.
    var willChangeWidth: (() -> Void)?
    override var frame: CGRect {
        willSet { if newValue.width != frame.width { willChangeWidth?() } }
    }
    override var bounds: CGRect {
        willSet { if newValue.width != bounds.width { willChangeWidth?() } }
        didSet { if let offset = offsetStillHeld() { bounds.origin = offset } }
    }
    /// The scroll offset kept for a moment after a dropped embed (`MarkdownTextViewHeldOffset.swift`).
    var heldContentOffset: (offset: CGPoint, until: CFTimeInterval)?
    /// Where the last scroll that takes its time was sent (`offsetBeingScrolledTo`).
    private var lastAnimatedScrollTarget: CGPoint?
    /// Whether the person scrolled since the cursor was placed, a letter typed or a field entered: the page then stays
    /// where they scrolled it (`scrollRectToVisible`).
    var isScrolledFromCursor = false
    var scrollBarDrag = ScrollBarDragToTheEnd()
    var keyboardRoomScroll: KeyboardRoomScroll?
    var didMoveIntoWindow: ((MarkdownTextView) -> Void)?
    /// When a touch last reached the view. SwiftUI's focus system also hands focus to text
    /// views on its own (for example when a search field ends editing), which would raise
    /// the keyboard and scroll to the cursor; the note starts editing only when touched
    /// or when Graphite asks.
    private var lastTouchUptime: TimeInterval = -.infinity
    private var lastTouchPoint: CGPoint?
    private var isEditingRequested = false
    /// When typing last ended, for a note whose window changes displays (`TypingAcrossDisplays.swift`).
    var typingBeforeAMove = TypingBeforeAMove()
    /// True while the note's view goes away and the text view gives up the keyboard. Ending
    /// editing in an embedded PDF hands focus on to the text view around it, and a note
    /// touched a moment before took it: it began editing and made its own tab active again,
    /// right after an embed's "Open in PDF View" had shown the PDF's tab.
    var refusesFocus = false

    /// A text view on TextKit 2, the system's default for a text view made in code. Not
    /// `UITextView(usingTextLayoutManager:)`: that factory makes the view through an
    /// initializer Swift does not see, which left the properties above without their
    /// initial values, all zero, and crashed the first layout once one was an array.
    init() {
        super.init(frame: .zero, textContainer: nil)
        keepSystemHistoryEmpty()
        keyboardPanelReturnTap.install(on: self)
        watchHardwareKeyboard()
        watchFieldsInBlocks()
        watchKeyboardForPageHeader()
        watchWidthForTyping()
    }

    required init?(coder: NSCoder) { nil }

    /// Where a scroll under way ends: UIKit's to the cursor, Graphite's to what the keyboard would cover. Nil while none runs.
    var offsetBeingScrolledTo: CGPoint? { isScrollAnimating ? lastAnimatedScrollTarget : nil }

    override func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        lastAnimatedScrollTarget = animated ? contentOffset : nil
        super.setContentOffset(contentOffset, animated: animated)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        // Only a touch on the text itself lets the note start editing. A touch on a rendered
        // block (the properties, a callout) belongs to the block; counting it let SwiftUI's
        // focus system hand the note the keyboard a moment later, its cursor in the YAML.
        if let hitView, event?.type == .touches, !isOverlay(hitView) {
            lastTouchUptime = Self.currentUptime
            lastTouchPoint = point
            didTouchText?()
        }
        return hitView
    }

    /// Over a rendered block or a fold button, only scrolling and zooming are the text
    /// view's: its taps, loupe, selection and drag would take the touch from the block's
    /// own controls. A folded callout's title did not open, and a drag starting on the
    /// properties could end as a tap at the note's start.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let touchedView = super.hitTest(gestureRecognizer.location(in: self), with: nil) {
            // An image's corner handle resizes it and a table's grip moves its row or column; the note does not scroll under them.
            if touchedView is ImageResizeTouchView || touchedView is TableGripTouchView, gestureRecognizer === panGestureRecognizer { return false }
            if gestureRecognizer !== panGestureRecognizer, !(gestureRecognizer is UIPinchGestureRecognizer), isOverlay(touchedView) { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    /// Whether `view` is in a rendered block's view or is a fold button, placed over the text,
    /// rather than one of the views UIKit draws the text with.
    private func isOverlay(_ view: UIView) -> Bool {
        var placedView = view
        while let superview = placedView.superview, superview !== self { placedView = superview }
        guard placedView.superview === self else { return false }
        if placedView is UIControl || placedView is InlineTitleEditor { return true }
        // A hosting controller's view: SwiftUI puts responders of its own between the view
        // and its controller, and the chain reaches a view again after the controller.
        var responder = placedView.next
        while let currentResponder = responder, !(currentResponder is UIView) {
            if currentResponder is UIViewController { return true }
            responder = currentResponder.next
        }
        return false
    }

    private var wasRecentlyTouched: Bool { Self.currentUptime - lastTouchUptime < 1 }
    /// Where the touch on the text was that has just moved the cursor; nil for a cursor a key or the app moved.
    var recentTouchPoint: CGPoint? { wasRecentlyTouched ? lastTouchPoint : nil }

    /// A key is pressed: the cursor moves by it from now on, not by the touch before it.
    func forgetTouchPoint() { lastTouchPoint = nil }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forgetTouchPoint()
        super.pressesBegan(presses, with: event)
    }

    override var canBecomeFirstResponder: Bool {
        super.canBecomeFirstResponder && (isFirstResponder || (!refusesFocus && (isEditingRequested || wasRecentlyTouched)))
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let didResign = super.resignFirstResponder()
        if didResign, keyboardPanelHost === self { keyboardPanelDidClose() }
        if didResign {
            noteWidthForTyping()
            typingBeforeAMove.typingEnded(at: Self.currentUptime)
        }
        return didResign
    }

    /// Starts editing on Graphite's behalf, for example to show a rendered block's source.
    func beginEditing() {
        isEditingRequested = true
        becomeFirstResponder()
        isEditingRequested = false
    }

    struct InlineTitleMeasure: Equatable {
        let text: NSAttributedString
        let width: CGFloat
    }
    /// The label's height at the last width, so a scroll does not measure it again on every frame.
    var measuredInlineTitle: (key: InlineTitleMeasure, height: CGFloat)?
    /// Room added below the last line for a switch of view: the reading view showed the note's end higher than this
    /// view scrolls (`NoteViewSwitchPlacement`). It stays until the next switch.
    var roomAddedForShownText: CGFloat = 0 { didSet { if roomAddedForShownText != oldValue { setNeedsLayout() } } }

    @available(iOS 27.0, *)
    override func textViewportLayoutControllerDidLayout(_ textViewportLayoutController: NSTextViewportLayoutController) {
        super.textViewportLayoutControllerDidLayout(textViewportLayoutController)
        didLayOutViewport?(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let horizontalInset = usesReadableLineLength
            ? max(Self.minimumHorizontalInset, (bounds.width - readableColumnWidth) / 2)
            : Self.minimumHorizontalInset
        pageHeaderViewHeight.follow(viewSize: bounds.size, windowSize: window?.bounds.size ?? .zero)
        var topInset = placePageHeader(defaultTop: Self.topInset)
        topInset = placeInlineTitle(at: topInset, horizontalInset: horizontalInset)
        topInset = placeTitleAccessory(at: topInset, horizontalInset: horizontalInset)
        // Room below the last line, so the end of a note scrolls up to the middle (EditorRoomBelowText).
        // The phone's view runs on under the bars and the keyboard, which leave less of it in sight.
        let bottomInset = EditorRoomBelowText.height(forVisibleHeight: bounds.height - contentInset.bottom) + roomAddedForShownText
            + EditorRoomBelowText.heightOfBlock(atEndOf: textStorage)
        let insets = UIEdgeInsets(top: topInset, left: horizontalInset, bottom: bottomInset, right: horizontalInset)
        // Setting equal insets would still invalidate the layout.
        if textContainerInset != insets { textContainerInset = insets }
        didLayout?(self)
        reachEndOfText()
        followEndAfterScrollBar()
    }

    // MARK: Find

    /// Shows the text the find navigator moved to, which a fold or a rendered block can hide;
    /// set by the coordinator. A match in hidden text is counted and stepped to, but its
    /// highlight has no size.
    var revealFoundText: ((NSRange) -> Void)?
    /// The find navigator closed or started a new search.
    var didClearFoundText: (() -> Void)?

    /// `UITextSearching`'s `decorate(foundTextRange:document:usingStyle:)`, which Swift sees as
    /// closed to overriding, under its Objective-C selector, calling `UITextView`'s own.
    @objc(decorateFoundTextRange:inDocument:usingStyle:)
    func decorateFoundText(_ range: UITextRange, document: AnyObject?, style: UITextSearchFoundTextStyle) {
        let selector = #selector(decorateFoundText(_:document:style:))
        typealias Implementation = @convention(c) (AnyObject, Selector, UITextRange, AnyObject?, UITextSearchFoundTextStyle) -> Void
        guard let method = class_getInstanceMethod(UITextView.self, selector) else { return }
        unsafeBitCast(method_getImplementation(method), to: Implementation.self)(self, selector, range, document, style)
        guard style == .highlighted else { return }
        let location = offset(from: beginningOfDocument, to: range.start)
        revealFoundText?(NSRange(location: location, length: offset(from: range.start, to: range.end)))
    }

    override func clearAllDecoratedFoundText() {
        super.clearAllDecoratedFoundText()
        didClearFoundText?()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        // The find session's highlights ask this view for previews as they lay out; once it
        // is off screen (another tab, reading view, a closed tab), UIKit raises instead.
        // Dismissing the find bar leaves the session alive; only turning the interaction
        // off ends it. Without a session there is nothing to end, and turning it off would
        // make UIKit dismiss a find bar never shown, which builds its keyboard first (about
        // 35 ms the first time a note is left before the keyboard has shown).
        if newWindow == nil, let findInteraction, findInteraction.isFindNavigatorVisible || findInteraction.activeFindSession != nil {
            if findInteraction.isFindNavigatorVisible { findInteraction.dismissFindNavigator() }
            isFindInteractionEnabled = false
        }
        super.willMove(toWindow: newWindow)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        isFindInteractionEnabled = true
        didMoveIntoWindow?(self)
        takeTheKeyboardBackAfterTheMove()
        // A jump asked for while the view was off-window runs from the next layout pass.
        setNeedsLayout()
    }

    /// The width available to a rendered block inside the text column.
    var contentColumnWidth: CGFloat {
        bounds.width - textContainerInset.left - textContainerInset.right - 2 * textContainer.lineFragmentPadding
    }

    // MARK: Keyboard

    /// Runs an editing command; set by the editor's coordinator.
    var runCommand: ((EditorCommand) -> Void)?
    /// The suggestions at the cursor, which take the arrow keys, Return, and Escape while open.
    weak var completion: CompletionModel?
    /// Closes the suggestions on Escape; set by the coordinator, which tracks what they were found for.
    var dismissCompletion: (() -> Void)?

    /// Whether the cursor is on a link, so Return with ⌥ or ⌘ follows it; set by the coordinator.
    var isCursorOnLink: (() -> Bool)?

    /// The vault's editing shortcuts (`VaultKeyboardShortcuts`); set by the editor.
    var keyCommandTable = EditorKeyCommandTable.defaults

    /// The system's own ⌘B and ⌘I: they arrive through `toggleBoldface` and `toggleItalics`,
    /// which also serve the edit menu's format items, so they get no key command of their own.
    private static let systemFormatShortcuts: [GraphiteCommand: KeyCombination] = [
        .toggleBold: KeyCombination(.command, .character("B")), .toggleItalics: KeyCombination(.command, .character("I")),
    ]

    /// The vault's editing shortcuts as key commands. The commands on a link exist only while
    /// the cursor is on one, so Return keeps its usual meaning elsewhere.
    private var editorKeyCommands: [UIKeyCommand] {
        let isOnLink = isCursorOnLink?() == true
        return keyCommandTable.entries.compactMap { entry in
            guard !entry.command.followsLink || isOnLink, Self.systemFormatShortcuts[entry.command] != entry.combination,
                  let input = entry.combination.keyCommandInput else { return nil }
            let keyCommand = UIKeyCommand(title: entry.command.title, action: #selector(runKeyCommand(_:)), input: input,
                                          modifierFlags: entry.combination.keyModifierFlags, propertyList: entry.command.identifier)
            keyCommand.wantsPriorityOverSystemBehavior = true
            return keyCommand
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        // While the inline title (a subview) has the keyboard this view is only on its responder chain: its commands
        // would edit the note's text at its saved selection.
        guard isFirstResponder else { return super.keyCommands }
        var keyCommands = (super.keyCommands ?? []) + editorKeyCommands
        if completion?.isVisible != true, markedTextRange == nil {
            // Shift-Return breaks the line without a new list item, as Obsidian's Shift-Enter does.
            let lineBreak = UIKeyCommand(title: "", action: #selector(breakLineWithinItem), input: "\r", modifierFlags: .shift)
            lineBreak.wantsPriorityOverSystemBehavior = true
            keyCommands.append(lineBreak)
        }
        if completion?.isVisible == true {
            for (input, name) in [(UIKeyCommand.inputUpArrow, "up"), (UIKeyCommand.inputDownArrow, "down"), (UIKeyCommand.inputEscape, "escape")] {
                let keyCommand = UIKeyCommand(title: "", action: #selector(runCompletionKey(_:)), input: input, modifierFlags: [], propertyList: name)
                keyCommand.wantsPriorityOverSystemBehavior = true
                keyCommands.append(keyCommand)
            }
        }
        return keyCommands
    }

    @objc private func runCompletionKey(_ keyCommand: UIKeyCommand) {
        switch keyCommand.propertyList as? String {
        case "up": completion?.moveSelection(by: -1)
        case "down": completion?.moveSelection(by: 1)
        default:
            if let dismissCompletion { dismissCompletion() } else { completion?.dismiss() }
        }
    }

    @objc private func breakLineWithinItem() {
        runCommand?(.lineBreakInItem)
    }

    @objc private func runKeyCommand(_ keyCommand: UIKeyCommand) {
        guard let identifier = keyCommand.propertyList as? String, let editorCommand = GraphiteCommand(rawValue: identifier)?.editorCommand else { return }
        runCommand?(editorCommand)
    }

    // MARK: Paste and drop

    /// Saves pasted or dropped files and images, and links dropped vault files; set by the
    /// coordinator. Each request carries the text revision it was made at, because the
    /// content loads and saves asynchronously while the note may change.
    var insertAttachment: ((_ data: Data, _ stem: String, _ fileExtension: String, _ request: InsertionRequest) -> Void)?
    var insertLinkToVaultFile: ((VaultPath, InsertionRequest) -> Void)?
    /// The note a paste or drop goes into when the editor leaves the screen before it is read; set by the coordinator.
    var pasteDestination: (() -> PasteDestination?)?
    /// The vault of the note shown: a link to an item of another window's vault would name
    /// whatever has that path here.
    var currentVaultRoot: URL?
    /// The note's current text revision; set by the coordinator.
    var textRevision: (() -> Int)?
    /// Tells the person that a pasted or dropped item could not be read; set by the coordinator.
    var reportUnreadableItem: (() -> Void)?
    var convertsPastedHTML = true
    /// Community plugins that listen for pastes and drops (`editor-paste`, `editor-drop`); nil
    /// while none does. Each answers whether a plugin took the paste or drop over.
    var offerPasteToPlugins: ((_ text: String?, _ html: String?) async -> Bool)?
    var offerDropToPlugins: ((_ files: [(name: String, type: String)], _ text: String?) async -> Bool)?
    /// The pictures and files of a drop UIKit hands over one by one (`transformPastedItem`), gathered until it has handed
    /// them all, so they are saved and embedded in the order they were dragged.
    var droppedFilesAwaiting: (providers: [NSItemProvider], request: InsertionRequest)?
    /// Where a drop from outside the note is let go (UTF-16), from the drop delegate's `willPerformDrop` until the drop
    /// ends: its pictures and files land there, not at the cursor.
    var incomingDropLocation: Int?
    /// Set as `incomingDropLocation` is while what is dropped is parts of a PDF's pages: the editor puts in live views of
    /// them, and UIKit nothing.
    var takesDropAsLiveViews = false
    /// Set as `incomingDropLocation` is while that place is beside a table, a diagram or another block Live Preview draws:
    /// puts the drop's text there on lines of its own, as its first or last line would otherwise join the block.
    var insertTextBesideDrawnBlock: ((String, InsertionRequest) -> Void)?
    /// The texts of such a drop, gathered as `droppedFilesAwaiting` is.
    var droppedTextsAwaiting: (providers: [NSItemProvider], request: InsertionRequest)?

    /// The time since the device started, in seconds: the clock of the view's touches and haptics.
    static var currentUptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func insertionRequest(at range: NSRange) -> InsertionRequest {
        InsertionRequest(range: range, revision: textRevision?() ?? 0)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(toggleUnderline(_:)) { return false }
        // A field inside the note that has the keyboard has a history of its own.
        if action == #selector(undo(_:)) { return isFirstResponder && noteUndoManager.canUndo }
        if action == #selector(redo(_:)) { return isFirstResponder && noteUndoManager.canRedo }
        // ⌘B and ⌘I stay the system's while the vault gives them to bold and italics.
        for (command, selector) in [(GraphiteCommand.toggleBold, #selector(toggleBoldface(_:))), (.toggleItalics, #selector(toggleItalics(_:)))]
        where action == selector {
            guard let combination = Self.systemFormatShortcuts[command], keyCommandTable.isBound(command, to: combination) else { return false }
        }
        // Only for this view's own paste: the inline title's Paste of an image would otherwise land in the note.
        if action == #selector(paste(_:)) && !isFirstResponder { return false }
        if action == #selector(paste(_:)) && UIPasteboard.general.hasImages && insertAttachment != nil { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    /// ⌘Z, ⇧⌘Z and the Edit menu, which send these to what has the keyboard.
    @objc func undo(_ sender: Any?) { noteUndoManager.undo() }
    @objc func redo(_ sender: Any?) { noteUndoManager.redo() }

    override func paste(_ sender: Any?) {
        makeRoomBetweenPictures()
        let pasteboard = UIPasteboard.general
        // An image copied on its own (a screenshot, an image from Safari or Photos). Safari
        // copies an image with its address, so a URL alongside does not make it text. The
        // item providers load it asynchronously: another app may only have promised the data.
        if pasteboard.hasImages, !pasteboard.hasStrings || pasteboard.hasURLs, let insertAttachment {
            // Several photos copied together: every one is pasted, in their order, and only the pictures and files.
            if pasteboard.numberOfItems > 1 {
                let attachments = pasteboard.itemProviders.filter { provider in PastedContentClassifier.kind(of: provider).isAttachment }
                paste(itemProviders: attachments.isEmpty ? pasteboard.itemProviders : attachments)
                return
            }
            // Read during the paste action itself: iOS allows reading the pasteboard only then.
            switch Self.pastedImage(from: pasteboard) {
            case .encoded(let data, let fileExtension):
                insertAttachment(data, WorkspaceModel.pastedImageStem(), fileExtension, insertionRequest(at: selectedRange))
            case .unencoded(let image):
                insertEncodedAttachment(of: image, stem: WorkspaceModel.pastedImageStem(), request: insertionRequest(at: selectedRange))
            case nil:
                paste(itemProviders: pasteboard.itemProviders)
            }
            return
        }
        // A web address pasted over selected text links the text to it, as in Obsidian.
        if selectedRange.length > 0, let pastedText = pasteboard.string,
           let edit = MarkdownEditing.linkingSelection(to: pastedText, in: (text ?? "") as NSString, selection: selectedRange),
           let start = position(from: beginningOfDocument, offset: edit.range.location), let end = position(from: start, offset: edit.range.length),
           let replacedRange = textRange(from: start, to: end) {
            replace(replacedRange, withText: edit.replacement)
            return
        }
        // Text plugins may take over (Link or Card makes a card of an address). The pasteboard is
        // read now, while iOS allows it; Graphite pastes what it read if no plugin takes it.
        if let offerPasteToPlugins, pasteboard.hasStrings {
            let text = pasteboard.string
            let htmlData = convertsPastedHTML(from: pasteboard) ? pasteboard.data(forPasteboardType: UTType.html.identifier) : nil
            let html = htmlData.flatMap { data in String(data: data, encoding: .utf8) }
            let pastedRange = selectedRange
            let textWhenPasted = self.text ?? ""
            let revisionWhenPasted = textRevision?() ?? 0
            let destination = pasteDestination?()
            Task { [weak self] in
                guard !(await offerPasteToPlugins(text, html)) else { return }
                if let destination, destination.isLeft(by: self) { return await destination.insertPage(htmlData, plainText: text, at: pastedRange) }
                guard let self else { return }
                if let htmlData, htmlData.count <= HTMLToMarkdown.maximumConvertedLength {
                    self.insertConvertedHTML(htmlData, plainText: text, at: pastedRange, revisionBeforePaste: revisionWhenPasted, destination: destination)
                } else if let text, !text.isEmpty {
                    // Where the paste was asked for, unless the note changed meanwhile; then
                    // at the cursor. It went in at the cursor, wherever it had moved.
                    if self.text.isExactly(textWhenPasted), NSMaxRange(pastedRange) <= (textWhenPasted as NSString).length { self.selectedRange = pastedRange }
                    self.insertPastedText(text)
                }
            }
            return
        }
        // A web page or rich text becomes Markdown, as with Obsidian's "Auto convert HTML".
        if convertsPastedHTML(from: pasteboard), let htmlData = pasteboard.data(forPasteboardType: UTType.html.identifier),
           htmlData.count <= HTMLToMarkdown.maximumConvertedLength {
            insertConvertedHTML(htmlData, plainText: pasteboard.string, at: selectedRange)
            return
        }
        if !pastesLoneCharacter(of: pasteboard) { pasteAsStepOfItsOwn { super.paste(sender) } }
    }

    private func pasteAsStepOfItsOwn(_ paste: () -> Void) {
        noteUndoManager.beginHistoryStep()
        paste()
        noteUndoManager.beginHistoryStep()
    }

    /// Pastes a single character without asking the editor. UIKit's own paste asks as a key does, and the character
    /// could then run a math snippet. Answers false for any other text, which is left to UIKit.
    private func pastesLoneCharacter(of pasteboard: UIPasteboard) -> Bool {
        guard markedTextRange == nil, pasteboard.hasStrings, let character = pasteboard.string, character.count == 1 else { return false }
        insertPastedText(character)
        return true
    }

    /// Inserts pasted text at the selection, asking the editor first, as UIKit's own paste
    /// does and `insertText` does not: lines pasted into a numbered list count it again, and a
    /// paste into a folded section opens it. One character, such as a lone line break, is
    /// inserted as it is, never taken for the key that types it.
    func insertPastedText(_ pastedText: String) {
        if pastedText.count > 1, delegate?.textView?(self, shouldChangeTextIn: selectedRange, replacementText: pastedText) == false { return }
        // Right below a table's last row even one character would join the table: it goes after an empty line, as when typed.
        let besideTable = pastedText.count == 1
            ? MarkdownEditing.editBesideTable(typed: pastedText, replacing: selectedRange, in: textStorage.string as NSString) : nil
        pasteAsStepOfItsOwn { insertText(besideTable?.replacement ?? pastedText) }
    }

    /// Whether HTML pasted at the selection becomes Markdown: not in code or the properties, which take the plain text.
    private func convertsPastedHTML(from pasteboard: UIPasteboard) -> Bool {
        convertsPastedHTML && (!pasteboard.hasStrings
            || !MarkdownEditing.keepsPastedTextAsCopied(at: selectedRange.location, in: textStorage.string as NSString))
    }

    /// Converts pasted HTML off the main thread, since a large page takes long to convert.
    /// The pasteboard is read before, as iOS allows reading it only during the paste. The
    /// Markdown goes where the paste was asked for while the note is unchanged; after an
    /// edit that place may no longer exist, so the plain text goes at the cursor instead.
    private func insertConvertedHTML(_ htmlData: Data, plainText: String?, at pastedRange: NSRange, revisionBeforePaste: Int? = nil,
                                     destination: PasteDestination? = nil) {
        let revisionAtPaste = revisionBeforePaste ?? textRevision?() ?? 0
        let destination = destination ?? pasteDestination?()
        Task { [weak self] in
            let markdown = await PastedWebPage.markdown(of: htmlData, plainText: plainText)
            if let destination, destination.isLeft(by: self) {
                if let pastedText = markdown ?? plainText, !pastedText.isEmpty { await destination.insert(pastedText, at: pastedRange) }
                return
            }
            guard let self else { return }
            let isTextUnchanged = (self.textRevision?() ?? 0) == revisionAtPaste
            guard let pastedText = isTextUnchanged ? (markdown ?? plainText) : plainText, !pastedText.isEmpty else { return }
            if isTextUnchanged, NSMaxRange(pastedRange) <= self.textStorage.length { self.selectedRange = pastedRange }
            self.insertPastedText(pastedText)
        }
    }

    /// Encodes an image as PNG off the main thread, then saves it as an attachment.
    private func insertEncodedAttachment(of image: UIImage, stem: String, request: InsertionRequest) {
        let destination = pasteDestination?()
        Task { [weak self] in
            let pngData = await Task.detached(priority: .userInitiated) { image.pngData() }.value
            if let destination, destination.isLeft(by: self) {
                destination.insertAttachments([pngData.map { data in PastedAttachment(data: data, stem: stem, fileExtension: "png") }], at: request.range)
                return
            }
            guard let self else { return }
            guard let pngData else {
                self.reportUnreadableItem?()
                return
            }
            self.insertAttachment?(pngData, stem, "png", request)
        }
    }

    /// A pasted image as bytes in a format kept as it is, or as an image still to be encoded.
    private enum PastedImage {
        case encoded(Data, fileExtension: String)
        case unencoded(UIImage)
    }

    private static func pastedImage(from pasteboard: UIPasteboard) -> PastedImage? {
        // Image types Obsidian shows are saved as they are; others are converted to PNG.
        for (type, fileExtension) in PastedContentClassifier.keptPictureTypes {
            if let data = pasteboard.data(forPasteboardType: type.identifier) { return .encoded(data, fileExtension: fileExtension) }
        }
        return pasteboard.image.map(PastedImage.unencoded)
    }

    /// Drops of files, images, and sidebar items arrive here (see `pasteConfiguration`).
    /// Every item asks for the place the drop landed; the coordinator moves each one past
    /// the note's changes, including the items inserted before it.
    override func paste(itemProviders: [NSItemProvider]) {
        insertDroppedItemsUnlessAPluginTakesThem(itemProviders, request: insertionRequest(at: selectedRange))
    }

    override func toggleBoldface(_ sender: Any?) { runCommand?(.bold) }
    override func toggleItalics(_ sender: Any?) { runCommand?(.italic) }
}

/// Hosts a note's text view for one SwiftUI view. The text view can outlive it: a hidden
/// note's text view is kept by `MarkdownEditorRetention` and shown again in a new container.
extension MarkdownTextView: EditorLinkPreviewSurface {
    var linkPreviewSource: NSString { textStorage.string as NSString }

    func characterIndex(atWindowPoint windowPoint: CGPoint) -> Int? {
        let point = convert(windowPoint, from: nil)
        guard bounds.contains(point), let position = closestPosition(to: point) else { return nil }
        return offset(from: beginningOfDocument, to: position)
    }

    func windowFrames(ofCharacters range: NSRange) -> [CGRect] {
        guard let start = position(from: beginningOfDocument, offset: range.location), let end = position(from: start, offset: range.length),
              let characters = textRange(from: start, to: end) else { return [] }
        return selectionRects(for: characters).map(\.rect).filter { rect in rect.width > 0 && rect.height > 0 }.map { rect in convert(rect, to: nil) }
    }
}
#endif
