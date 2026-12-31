/**
 * File: NativeMarkdownEditor.swift
 * --------------------------------
 * Layer: UI
 * Description: The iPad's and iPhone's note editor (UITextView) with its coordinator; the Mac's is NativeMarkdownEditorMac.swift.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.117
 * Date: 31/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

#if canImport(UIKit)
import UIKit

struct NativeMarkdownEditor: UIViewRepresentable {
    @Bindable var session: MarkdownSession
    let configuration: EditorConfiguration
    var environment: LivePreviewEnvironment?
    let headingScrollRequest: HeadingScrollRequest?
    var actions = EditorActions()
    let follow: (String, Bool) -> Void
    /// Keeps this editor, with its text view, after it leaves the screen; see
    /// `MarkdownEditorRetention`. Without it the editor is torn down when hidden.
    var retention: MarkdownEditorRetention?
    /// The tab the note is open in, which decides whether a kept editor is still wanted.
    var retentionOwner: TabDocument?
    /// The Color, Format, Paragraph and Insert submenus of the edit menu; see `EditorContextMenuContent`.
    var contextMenu: EditorContextMenuActions?
    /// The vault's editing shortcuts.
    var keyCommandTable: EditorKeyCommandTable
    /// The phone's Add Property under a new note's title, and its cover and icon; nil shows neither (`offeringNoteAdditions`).
    var noteAdditions: NoteAdditionActions?
    /// The phone's editable inline title, which renames the note; nil keeps the title a label (`renamingInTitle`).
    var inlineTitleRenaming: InlineTitleRenaming?
    @Environment(\.linkPreviews) private var linkPreviews
    @Environment(\.noteTitleInBar) private var titleInBar

    init(session: MarkdownSession, configuration: EditorConfiguration, environment: LivePreviewEnvironment? = nil,
         headingScrollRequest: HeadingScrollRequest?, actions: EditorActions = EditorActions(),
         retention: MarkdownEditorRetention? = nil, retentionOwner: TabDocument? = nil,
         contextMenu: EditorContextMenuActions? = nil, keyCommandTable: EditorKeyCommandTable = .defaults, follow: @escaping (String, Bool) -> Void) {
        self.contextMenu = contextMenu
        self.keyCommandTable = keyCommandTable
        self.session = session
        self.configuration = configuration
        self.environment = environment
        self.headingScrollRequest = headingScrollRequest
        self.actions = actions
        self.retention = retention
        self.retentionOwner = retentionOwner
        self.follow = follow
    }

    func makeCoordinator() -> Coordinator {
        if let retention, let retentionOwner, let keptEditor = retention.takeEditor(for: session, owner: retentionOwner) as? Coordinator {
            return keptEditor
        }
        return Coordinator(session: session, configuration: configuration)
    }

    func makeUIView(context: Context) -> MarkdownEditorContainerView {
        let container = MarkdownEditorContainerView()
        let coordinator = context.coordinator
        coordinator.retention = retention
        coordinator.retentionOwner = retentionOwner
        if coordinator.textView == nil {
            let textView = makeTextView(coordinator: coordinator)
            coordinator.textView = textView
            container.host(textView)
        }
        coordinator.viewWasMade(with: container)
        retention?.editorDidAttach(coordinator)
        return container
    }

    private func makeTextView(coordinator: Coordinator) -> MarkdownTextView {
        let textView = MarkdownTextView()
        coordinator.environment = environment
        coordinator.follow = follow
        textView.textLayoutManager?.delegate = coordinator
        textView.backgroundColor = .clear
        textView.alwaysBounceVertical = true
        textView.bottomEdgeEffect.style = MarkdownTextView.bottomEdgeStyle(on: SettingsDevice.current)
        textView.contentInsetAdjustmentBehavior = MarkdownTextView.insetAdjustment(on: SettingsDevice.current)
        textView.keyboardDismissMode = .interactive
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.spellCheckingType = configuration.usesSpellChecking ? .yes : .no
        textView.accessibilityLabel = "Markdown note"
        // The system's find and replace bar, opened with ⌘F or the toolbar.
        textView.isFindInteractionEnabled = true
        coordinator.pencilGestures = NotePencilGestures(textView: textView, delegate: coordinator)
        coordinator.pencilHintWatcher = .watchingNote(textView) { [weak coordinator] in coordinator?.actions.drawOnPencilDoubleTap != nil }
        coordinator.actions = actions
        textView.runCommand = { [weak coordinator, weak textView] command in
            guard let coordinator, let textView else { return }
            coordinator.run(command, in: textView)
        }
        coordinator.updateKeyboardToolbar(of: textView)
        textView.completion = session.completion
        textView.dismissCompletion = { [weak coordinator] in coordinator?.dismissCompletion() }
        textView.isCursorOnLink = { [weak coordinator, weak textView] in
            guard let coordinator, let textView else { return false }
            return coordinator.link(atCharacter: textView.selectedRange.location, in: textView, skipsShownMarkup: false) != nil
        }
        textView.textRevision = { [weak coordinator] in coordinator?.textRevision ?? 0 }
        textView.reportUnreadableItem = { [weak coordinator] in coordinator?.session.errorMessage = NativeMarkdownEditor.unreadableItemMessage }
        textView.currentVaultRoot = session.vaultRoot
        coordinator.updateInsertionHandlers(of: textView)
        textView.convertsPastedHTML = configuration.editingBehavior.convertsPastedHTML
        // Anything another app drags (Photos, Files, Messages, Mail, a school's app) can be
        // dropped into the note: files of any kind, pictures, items from the sidebar, and text
        // and links, which `insertDroppedItems` hands back to the text view.
        textView.pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [
            UTType.item.identifier, UTType.content.identifier, UTType.data.identifier,
        ])
        session.completion.performEdits = { [weak coordinator, weak textView] edits in
            guard let coordinator, let textView else { return false }
            return coordinator.performCompletionEdits(edits, in: textView)
        }
        textView.usesReadableLineLength = configuration.usesReadableLineLength
        // The reading view's column at this text size, plus the text container's padding on each side.
        textView.readableColumnWidth = configuration.readableColumnWidth
        textView.runsFromRightToLeft = configuration.runsFromRightToLeft
        textView.inlineTitle = configuration.shownInlineTitle
        // The text and the saved cursor go in before the delegate: setting the text places
        // the cursor at its end, which the delegate would otherwise record as the note's.
        textView.text = session.text
        coordinator.lastSynchronizedText = session.text
        let textLength = (session.text as NSString).length
        let cursorLocation = min(session.selection.location, textLength)
        textView.selectedRange = NSRange(location: cursorLocation, length: min(session.selection.length, textLength - cursorLocation))
        textView.delegate = coordinator
        // Drags of the text carry their section (`MarkdownEditorSectionDrag`); dropped back in the note they move it (`MarkdownEditorTextMove`).
        coordinator.takeDragsAndDrops(of: textView)
        coordinator.observeCharacterEdits(in: textView)
        coordinator.observeMemoryWarnings()
        coordinator.connectHistory(of: textView)
        session.undoAvailability.follow(textView.undoManager)
        textView.willChangeWidth = { [weak coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.rememberTopLineBeforeWidthChange(of: textView)
        }
        textView.revealFoundText = { [weak coordinator, weak textView] range in
            guard let coordinator, let textView else { return }
            coordinator.revealFoundText(range, in: textView)
        }
        textView.didClearFoundText = { [weak coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.endRevealingFoundText(in: textView)
        }
        textView.didLayout = { [weak coordinator] layoutView in
            coordinator?.returnToScrollLocationIfWidthChangedWhileHidden(in: layoutView)
            coordinator?.schedulePendingJumpIfReady(in: layoutView)
            coordinator?.keepTopLineDuringWidthChange(in: layoutView)
            coordinator?.positionWidgets(in: layoutView)
            coordinator?.positionFoldButtons(in: layoutView)
            coordinator?.layOutViewportAgainIfShort(in: layoutView)
            coordinator?.placeWidgetsAfterWidthChange(in: layoutView)
        }
        textView.didLayOutViewport = { [weak coordinator] layoutView in coordinator?.placeBlocksOnLaidOutText(in: layoutView) }
        textView.didMoveIntoWindow = { [weak coordinator] windowedView in coordinator?.textViewDidMoveIntoWindow(windowedView) }
        if let savedScrollLocation = session.savedScrollLocation { coordinator.pendingJump = .topOfCharacter(savedScrollLocation) }
        session.isEditorAttached = true
        coordinator.reportPlace(of: textView)
        coordinator.installTouchRecognizers(on: textView)
        coordinator.installQuickFontSizePinch(on: textView)
        coordinator.rebuildBlocks(in: textView)
        coordinator.restyleEverything(in: textView)
        coordinator.styledInterfaceStyle = textView.traitCollection.userInterfaceStyle
        // Rendered blocks and drawn replacements take their colors from the appearance.
        textView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak coordinator] (changedView: MarkdownTextView, _: UITraitCollection) in
            coordinator?.appearanceDidChange(in: changedView)
        }
        return textView
    }

    /// The room it is offered: the editor scrolls inside it. SwiftUI otherwise measured the text view with every block
    /// drawn in the note through Auto Layout at each update.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView container: MarkdownEditorContainerView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func updateUIView(_ container: MarkdownEditorContainerView, context: Context) {
        let coordinator = context.coordinator
        session.readForEditorUpdate()
        let covered = context.environment.phoneBarsCoveredInsets
        let coveredByPhoneBars = UIEdgeInsets(top: covered.top, left: 0, bottom: covered.bottom, right: 0)
        guard let textView = container.textViewShownHere else {
            // An earlier view of this note still shows the text view; this view's state
            // reaches the editor when the text view moves here.
            container.updateWhenTextViewArrives = { [self] arrivedTextView in
                arrivedTextView.phoneBars.covered = coveredByPhoneBars
                update(arrivedTextView, coordinator: coordinator)
            }
            return
        }
        textView.phoneBars.covered = coveredByPhoneBars
        update(textView, coordinator: coordinator)
    }

    private func update(_ textView: MarkdownTextView, coordinator: Coordinator) {
        coordinator.session = session
        coordinator.titleInBar = titleInBar
        textView.keyCommandTable = keyCommandTable
        if coordinator.linkPreviews.use(linkPreviews, sourceNote: session.path) { coordinator.watchPointerForLinks(in: textView) }
        coordinator.contextMenu = contextMenu
        let previousBlockPolicy = coordinator.renderedBlockPolicy
        coordinator.environment = environment
        coordinator.follow = follow
        coordinator.actions = actions
        coordinator.updateInsertionHandlers(of: textView)
        coordinator.updateKeyboardToolbar(of: textView)
        coordinator.quickFontSizePinch?.adjustment = actions.quickFontSize
        textView.convertsPastedHTML = configuration.editingBehavior.convertsPastedHTML
        textView.usesReadableLineLength = configuration.usesReadableLineLength
        // The reading view's column at this text size, plus the text container's padding on each side.
        textView.readableColumnWidth = configuration.readableColumnWidth
        textView.runsFromRightToLeft = configuration.runsFromRightToLeft
        textView.inlineTitle = configuration.shownInlineTitle
        coordinator.updateTitleAddRow(of: textView, additions: noteAdditions)
        coordinator.updateInlineTitleEditing(of: textView, renaming: inlineTitleRenaming)
        textView.spellCheckingType = configuration.usesSpellChecking ? .yes : .no
        // Turning the Properties view on or off changes which blocks are rendered, as the
        // configuration can.
        if coordinator.configuration != configuration || coordinator.renderedBlockPolicy != previousBlockPolicy {
            // Source and Live Preview draw the lines in another height around pictures, formulas and tables. The text
            // shown stays where it was (`NoteViewSwitchPlacement`).
            let shownBeforeRestyle = coordinator.switchSnapshot(of: textView, .lines)
            let wasLivePreview = coordinator.isLivePreview
            coordinator.configuration = configuration
            coordinator.rebuildBlocks(in: textView, forcesBlockScan: true)
            if !wasLivePreview { coordinator.standBesidePicturesAfterSourceMode(in: textView) }
            coordinator.restyleEverything(in: textView)
            if let shownBeforeRestyle, coordinator.pendingJump == nil { coordinator.pendingJump = .keepingShownText(shownBeforeRestyle, .lines) }
        }
        // Rendered blocks already on screen show the new settings, index state, files and
        // accent in place, keeping their own state (such as a base's chosen view). A changed
        // file reaches them too: each looks its files up again and keeps showing what it
        // shows until then. Rebuilding them blanked every drawing in the note for a few
        // frames after each save, since the system reports the note's own save as a change.
        coordinator.refreshWidgets(for: LivePreviewWidgetSignature(environment: environment, accentHex: configuration.accentHex, notePath: session.path.rawValue),
                                   in: textView)
        let hasAppliedInsertion = coordinator.applyPendingInsertions(to: textView)
        if !hasAppliedInsertion, !session.text.isExactly(coordinator.lastSynchronizedText), textView.markedTextRange == nil {
            // The file changed on disk, or properties were edited from a rendered view.
            coordinator.replaceText(with: session.text, in: textView)
        }
        if session.foldedKeys != coordinator.appliedFoldedKeys { coordinator.applyFolds(in: textView) }
        coordinator.startEditingIfRequested(in: textView)
        coordinator.presentFindIfRequested(in: textView)
        coordinator.selectIfRequested(in: textView)
        if let headingScrollRequest, headingScrollRequest.token != session.handledHeadingScrollToken {
            session.handledHeadingScrollToken = headingScrollRequest.token
            coordinator.glideNextJumpIfOnScreen(textView)
            // A jump replaces the return to where the note was left.
            if let textRange = headingScrollRequest.textRange {
                coordinator.pendingJump = .textRange(textRange)
            } else {
                coordinator.pendingJump = .heading(anchor: headingScrollRequest.anchor, occurrence: headingScrollRequest.occurrence)
            }
        }
        coordinator.performPendingJumpIfReady(in: textView)
    }

    static func dismantleUIView(_ container: MarkdownEditorContainerView, coordinator: Coordinator) {
        coordinator.viewWasDismantled(with: container)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate, NSTextLayoutManagerDelegate, RetainableMarkdownEditor,
                             UIPencilInteractionDelegate {
        var session: MarkdownSession
        /// Told where the inline title is, for the iPhone's bar to name the note once it has scrolled away.
        var titleInBar: NoteTitleInBar?
        /// The text view this coordinator styles and edits through. It lives as long as the
        /// coordinator, which a hidden note's retention can keep beyond its SwiftUI view.
        var textView: MarkdownTextView?
        weak var retention: MarkdownEditorRetention?
        weak var retentionOwner: TabDocument?
        /// The containers of the SwiftUI views that show this note.
        private var containersInUse = EditorContainersInUse<MarkdownEditorContainerView>()
        /// Set while a dismantled view lets go of the text view; see `viewWasDismantled`.
        private var isLettingGoOfTextView = false
        /// The text view's width when it left the screen; a new width reflows the note,
        /// so it returns to its top line rather than to the old pixel offset.
        private var widthWhenHidden: CGFloat?
        /// The text's styling, markup revealed at the selection, and rendered blocks, shared
        /// with the Mac's editor. Views kept off screen are dropped on a memory warning.
        let styling: MarkdownEditorStyling
        /// Of `styling`, for TextKit, which tells the editor of the paragraphs it makes on any thread.
        private nonisolated let paragraphsBelowTheScreen: ParagraphsBelowTheScreen
        /// The cards of the links the pointer, Apple Pencil hovering or a long press rests on,
        /// as the Mac's editor shows them.
        let linkPreviews = EditorLinkPreviews()
        private var linkHoverRecognizer: UIHoverGestureRecognizer?
        /// The iPad's hints about the Pencil over this note and the pointer passing its links (`InteractionHints`).
        var pencilHintWatcher: InteractionHintPencilWatcher?
        /// Whether Apple Pencil's double tap and squeeze reach this note, or Apple's palette.
        var pencilGestures: NotePencilGestures?
        private let linkHintWatcher = InteractionHintLinkWatcher()
        private var linkPressRecognizer: UILongPressGestureRecognizer?
        /// The phone's long-press menu on links (Open, Open in New Tab).
        private var phoneLinkMenu: PhoneLinkMenu?
        /// The iPad's long-press menu on links, with the note's preview above it (`LinkContextMenu`).
        private var linkContextMenu: LinkContextMenu?
        /// Plays the haptic of a ticked task; made with the first tick.
        private var taskHapticPlayer: HapticPlayer?
        /// What touched the note last: a finger gets the larger tap areas on an iPad as on a phone, a Pencil or pointer does not.
        let tapInput = TapInputTracker(isPhone: UIDevice.current.userInterfaceIdiom == .phone)
        /// The handle a finger's long press in the margin lifts (`TouchBlockHandles`).
        let blockHandles = TouchBlockHandles()
        /// The embeds a long press lifts and a drag moves (`TouchEmbedMoving`), with the block handles' drop line.
        lazy var embedMoving = TouchEmbedMoving(blockHandles: blockHandles)
        var configuration: EditorConfiguration {
            get { styling.configuration }
            set { styling.configuration = newValue }
        }
        var environment: LivePreviewEnvironment? {
            get { styling.environment }
            set { styling.environment = newValue }
        }
        var follow: (String, Bool) -> Void = { _, _ in }
        var appliedInsertionIdentifier: UUID?
        /// Where the view should go once it is in a window and has a width: laying out a
        /// view that has neither measures the note at the wrong width, and the system's find
        /// highlight asserts off-window.
        enum Jump: Equatable {
            /// `occurrence` picks one of several headings that read the same, from zero.
            case heading(anchor: String, occurrence: Int = 0)
            case textRange(NSRange)
            /// Back where the note was left, as when switching tabs. A line can be taller than the
            /// view, with a block's reserved space in it: `distanceIntoLine` is how far into it the top was.
            case topOfCharacter(Int, distanceIntoLine: CGFloat = 0)
            /// The text another view, or this one before a restyle, showed, where it showed it.
            case keepingShownText(NoteViewSwitchSnapshot, EditorSwitchSpans.Granularity)
        }
        var pendingJump: Jump?
        /// Text filled the empty note before the editor was on screen: the note shows from its top once it is.
        var showsTopWhenOnScreen = false
        /// The text kept in place for a moment after a switch of view, see `EditorShownTextHold`.
        var shownTextHold: EditorShownTextHold?
        /// The clock the hold's second is measured by.
        var switchClock: any ApplicationClock = LiveApplicationClock()
        private var isPendingJumpScheduled = false
        /// Headings and list items that fold, found with the blocks, and the folds last applied.
        let foldTracking = EditorFoldTracking()
        var appliedFoldedKeys: Set<String> {
            get { foldTracking.appliedFoldedKeys }
            set { foldTracking.appliedFoldedKeys = newValue }
        }
        /// The chevrons over the text, and the "…" after what is folded.
        let foldButtons = FoldButtonOverlay()
        /// Where the cursor was, to tell which way it moved into a folded section.
        private var lastSelectionLocation = 0
        private var foldedRegions: [FoldableRegion] { foldTracking.folded(foldedKeys: session.foldedKeys) }
        /// Set while a second viewport layout is waiting, so layout passes do not ask for more.
        private var isViewportRelayoutPending = false
        /// Set when a layout pass found the viewport short while the relayout above waited, so it looks again after.
        private var hasShortfallWhileRelayoutPending = false
        var actions = EditorActions() {
            // The editor owns the pane's slash commands; the note's suggestions only point at them.
            didSet {
                session.completion.slashCommands = actions.slashCommands
                pencilGestures?.startsDrawings = actions.drawOnPencilDoubleTap != nil
            }
        }
        /// The quick font size pinch on the text view, which follows `actions.quickFontSize`.
        var quickFontSizePinch: QuickFontSizePinchRecognizer?
        /// Which optional keyboard toolbar buttons exist; the toolbar is rebuilt when this changes.
        private var keyboardToolbarButtons: KeyboardToolbarButtons?
        /// Set while Graphite changes the text itself, so its own change is not rewritten again.
        private(set) var isPerformingEdit = false
        /// Set while a command changes the text: its change is a step of Undo apart from the typing around it.
        private(set) var isMakingCommand = false
        /// The selection in the text as the session has it, which Undo of the next change gives back.
        var selectionBeforeEdit = NSRange(location: 0, length: 0)
        /// Set while lines move: the folds' keys go with their headers, so folds are not
        /// carried from where the headers were.
        private var isMovingLines = false
        /// Set while an insertion moves the cursor, changes the text, and moves the cursor
        /// again: the insertion restyles the whole note and updates the suggestions once, for
        /// the final cursor, instead of for each step.
        private(set) var isApplyingInsertion = false
        /// The text a drag from this note took, while that drag lasts: dropped back into the
        /// note, it is moved by the editor as one step of the history (`MarkdownEditorTextMove`).
        var textDraggedWithinNote: DraggedNoteText?
        /// The text last given to or taken from the session. Comparing the session's text with
        /// it is instant while nothing else changed the session's text, because both share
        /// one storage; comparing with the text view's text reads the whole note each update.
        var lastSynchronizedText = ""
        /// The text when the composition under way began. UIKit reports each change of marked text,
        /// so a composition reaches the session as it goes while nothing else changed the note. A
        /// change from elsewhere then replaces those first characters too, and what is carried over
        /// when the composition ends is all of it, measured from here (HUNT-063).
        private var textBeforeComposition: String?
        /// The text, its rendered blocks, and the edits styling has not caught up with. Every
        /// character edit reaches it from the text storage before UIKit reports the new
        /// selection, so nothing styles the new text with ranges found in the old one.
        var textState: LivePreviewTextState { styling.textState }
        /// The markup the styling shows as written; see `RevealedMarkup`.
        private var revealedMarkup: RevealedMarkup? { styling.revealedMarkup }
        /// Whether the text view has keyboard focus; markup is revealed only then.
        private(set) var isEditing = false {
            didSet { revealMarkupWhileEditing() }
        }
        /// Set from the keyboard's coming until the cursor is where the tap put it (`EditingBeginning`).
        private(set) var editingBeginning: EditingBeginning? {
            // Cleared with every move of the cursor, and a search shows a block's source without the note being edited.
            didSet { if oldValue != nil || editingBeginning != nil { revealMarkupWhileEditing() } }
        }
        /// The gap beside the photos of a line the cursor stands in (`NativeMarkdownEditorPictureGridCaret.swift`).
        let pictureGridCaret = PictureGridCaret()
        private let foldSlide = FoldSlide()
        private var headingGlide = HeadingJumpGlide()
        /// Whether the pending jump was asked for in a note already on screen (`HeadingJumpGlide`).
        private var glidesPendingJump = false
        private var blockEntries: [LivePreviewBlockEntry] { textState.blockEntries }
        private var renderedBlocks: LivePreviewRenderedBlocks { styling.renderedBlocks }
        private var memoryWarningObserver: NSObjectProtocol?
        /// The layout passes that follow one that could not place a rendered block, or moved one.
        private var placementRetries = RenderedBlockPlacementRetries()
        /// Set while blocks are placed again on a viewport laid out for them in the same pass.
        private var isPlacingOnViewportLaidOutNow = false
        /// Set while blocks are placed inside UIKit's layout of the viewport, where nothing may scroll the note.
        private var isPlacingInViewportLayout = false
        /// The lines the blocks were last placed on.
        private var textPlacedOn: RenderedBlockLaidOutText?
        /// Makes the views of the blocks just below the screen once the note is still.
        private lazy var lookahead = RenderedBlockLookahead(renderedBlocks: renderedBlocks)
        /// The text column's width when rendered blocks were last placed, and the placement
        /// waiting for a new width to settle.
        private var placedColumnWidth: CGFloat = 0
        private var placementAfterWidthChange: DispatchWorkItem?
        /// The row at the top of the view before the width began to change.
        private var topLineBeforeWidthChange: EditorTopLineDuringWidthChange?
        /// The row the last change of width put back at the top, in the text as it was then, until the person scrolls, jumps
        /// or edits. Turned back, the note shows it again, though UIKit moves the view by itself as it learns the text's
        /// height (HUNT-1258).
        var topLineSinceWidthChange: (row: EditorTopLineDuringWidthChange, textRevision: Int)?
        /// The appearance the text was last styled for, and the wait for the app to come back.
        var styledInterfaceStyle: UIUserInterfaceStyle = .unspecified
        private var sceneActivationObserver: NSObjectProtocol?
        /// Set while a rendered block shows its source because the find navigator moved into it.
        private var isShowingFoundTextInBlock = false
        /// A heading the view keeps at its top while rendered blocks above it settle their
        /// heights, until they have or until the person scrolls or starts editing.
        private var pinnedHeading: HeadingJumpPin?
        /// The mark on the text the last jump went to, while it shows.
        private(set) var jumpHighlight: JumpHighlight?
        /// Brings the keyboard back after a palette, a sheet or another field took it from the note.
        let keyboardReturn = EditorKeyboardReturn()
        /// Pastes and drops whose content is still loading or saving.
        private var pendingInsertionRequests = PendingInsertionRequests()
        /// The suggestions at the cursor: what they were found for and what plugins heard.
        private var completionTracking = EditorCompletionTracking()
        /// The marker Return last put on a list item, so a marker typed right after it confirms it.
        private var continuedListMarker = ContinuedListMarkerTracking()
        /// The command the Aa panel's maths row wrote last, which a letter typed right after it is kept apart from.
        private var writtenMathCommand = WrittenMathCommand()
        /// The math snippet being filled in (`MathSnippetEditorTouch.swift`).
        let mathSnippetTyping = MathSnippetTyping()
        /// Block views kept off screen, by their estimated memory. At 24 MB the iPad kept about a
        /// third of a 40-section note's 120 block views and built 84 again scrolling back up
        /// (23 to 24 frames of 97 over 16 ms); at 64 MB it builds about 28 (9 to 10 over 16 ms)
        /// for about 40 MB more at the peak (simulator, 2026-10-22). The iPhone has less memory.
        /// A memory warning empties the pool either way.
        private static var detachedViewsBudgetMegabytes: Int { UIDevice.current.userInterfaceIdiom == .pad ? 64 : 32 }

        init(session: MarkdownSession, configuration: EditorConfiguration) {
            self.session = session
            lastSynchronizedText = session.text
            // The properties show their YAML while the cursor is in it, as any block's source.
            styling = MarkdownEditorStyling(configuration: configuration, propertiesSource: .whileTheCursorIsInIt,
                                            detachedViewsBudgetMegabytes: Self.detachedViewsBudgetMegabytes)
            paragraphsBelowTheScreen = styling.paragraphsBelowTheScreen
            super.init()
            styling.revealsMarkupAtSelection = false
            styling.foldedRegions = { [weak self] in self?.foldedRegions ?? [] }
            // The text view's next layout pass places the rendered blocks and fold buttons.
            styling.didRestyle = { restyledTextView in (restyledTextView as? UIView)?.setNeedsLayout() }
            styling.didReserveMeasuredHeights = { [weak self] restyledTextView in
                guard let self, let textView = restyledTextView as? UITextView else { return }
                self.keepHeldShownText(in: textView)
            }
        }

        // MARK: Lifetime

        var editedSession: MarkdownSession { session }
        var retainedTextLength: Int { textView?.textStorage.length ?? 0 }

        /// Takes in the container of a new SwiftUI view of the note. A hidden note's text
        /// view is shown in it at once. A text view that an earlier view still shows stays
        /// there until that view is dismantled: SwiftUI makes the new view in the middle
        /// of its update, where taking the keyboard from the text view made SwiftUI update
        /// again from inside that update, and it can dismantle the new view before the
        /// earlier one. So does a view made while a dismantled one lets go of the text view.
        func viewWasMade(with container: MarkdownEditorContainerView) {
            let isShownInEarlierView = containersInUse.contains { earlierContainer in earlierContainer.textViewShownHere != nil }
            containersInUse.add(container)
            guard let textView, !isShownInEarlierView, !isLettingGoOfTextView, container.textViewShownHere == nil else { return }
            // The same text view, cursor and layout as when it was hidden.
            container.host(textView)
            resume(textView)
        }

        /// Lets go of the container of a dismantled SwiftUI view. The text view it showed
        /// moves to the newest view of the note that is left (the split opening or
        /// closing, a tab moved to the other side); with none left, the editor leaves
        /// the screen.
        ///
        /// The keyboard goes first, from the text view or from a view inside it, such as an
        /// embedded PDF or a rendered block's field. Giving it up can lay the window out at
        /// once, and SwiftUI then makes the note's next view in the middle of this
        /// dismantling; that view gets the text view once this one has let it go. Moving it
        /// there while UIKit was still removing it left SwiftUI updating without end (an
        /// iPad, 2026-10-10).
        func viewWasDismantled(with container: MarkdownEditorContainerView) {
            containersInUse.remove(container)
            guard let textView = container.textViewShownHere else { return }
            // A note typed in when its tab was switched away from takes the keyboard again as it comes back, as each
            // window's text does on the Mac. On the phone the note comes back to be read, with all of its screen.
            if SettingsDevice.current == .pad, session.viewMode != .reading, textView.isFirstResponder || keyboardReturn.isWaiting {
                session.startsEditingWhenShown = true
            }
            // The keyboard given up here, by the text view or a view inside it, does not
            // come back to the note.
            textView.refusesFocus = true
            defer { textView.refusesFocus = false }
            isLettingGoOfTextView = true
            textView.endEditing(true)
            if let remainingContainer = containersInUse.newest {
                remainingContainer.host(textView)
                placeWidgetsAgain(in: textView)
                isLettingGoOfTextView = false
                return
            }
            suspend(textView)
            isLettingGoOfTextView = false
            if let containerMadeMeanwhile = containersInUse.newest {
                containerMadeMeanwhile.host(textView)
                resume(textView)
                return
            }
            if retention?.keepHiddenEditor(self, owner: retentionOwner) != true { discardRetainedEditor() }
        }

        /// Takes the editor off screen without ending it: the text view keeps its text,
        /// selection and the views of its rendered blocks, so going back to
        /// the note shows them without SwiftUI making them again (about 100 to 150 ms for a
        /// note with a table and properties). The retention keeps those views for the most
        /// recently hidden note only (`releaseRenderedViews`). Insertions requested
        /// meanwhile go into the session's text, which the editor adopts as an undoable
        /// edit when it is shown again.
        func suspend(_ textView: MarkdownTextView) {
            // Ends editing first, so leaving editing does not place rendered blocks again.
            textView.endEditing(true)
            pencilGestures?.isNoteShown = false
            keyboardReturn.forget()
            jumpHighlight?.remove()
            session.applyPendingInsertionsBeforeSaving = nil
            session.showTextFromElsewhere = nil
            session.isEditorAttached = false
            stopObservingCharacterEdits()
            stopObservingMemoryWarnings()
            // Dismissing a find bar that is not shown still makes UIKit build its keyboard (about 34 ms the first time).
            if textView.findInteraction?.isFindNavigatorVisible == true { textView.findInteraction?.dismissFindNavigator() }
            recordScrollLocation(of: textView)
            session.recordEditorPlace = nil
            session.editorSwitchSnapshot = nil
            session.editorPicture.editor = nil
            widthWhenHidden = textView.bounds.width
            textView.removeFromSuperview()
            session.undoAvailability.follow(nil)
        }

        /// Shows a suspended editor again, in a new container.
        func resume(_ textView: MarkdownTextView) {
            pencilGestures?.isNoteShown = true
            observeCharacterEdits(in: textView)
            observeMemoryWarnings()
            session.completion.performEdits = { [weak self, weak textView] edits in
                guard let self, let textView else { return false }
                return self.performCompletionEdits(edits, in: textView)
            }
            session.isEditorAttached = true
            session.undoAvailability.follow(textView.undoManager)
            reportPlace(of: textView)
            placeWidgetsAgain(in: textView)
        }

        /// Lets the session ask where the editor is, as Graphite leaves the screen, while the
        /// editor shows the note. A pending jump has not landed yet, and is the place.
        func reportPlace(of textView: MarkdownTextView) {
            session.recordEditorPlace = { [weak self, weak textView] in
                guard let self, let textView, textView.window != nil, self.pendingJump == nil else { return }
                self.recordScrollLocation(of: textView)
            }
            session.editorPicture.editor = textView
            session.editorSwitchSnapshot = { [weak self, weak textView] in
                guard let self, let textView, self.pendingJump == nil else { return nil }
                return self.switchSnapshot(of: textView, .paragraphs)
            }
            // The phone's bars change the insets after a switch, and UIKit pulls the offset back into the old content.
            textView.didChangeBarsInsets = { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.keepHeldShownTextAfterInsetChange(in: textView)
            }
        }

        /// Ends the editor for good; the undo history stays with the note. The blocks'
        /// views go first, so none keeps the note's session and the workspace's closures.
        func discardRetainedEditor() {
            removeAllWidgets()
            guard let textView else { return }
            textView.didLayout = nil
            textView.didChangeBarsInsets = nil
            textView.removeFromSuperview()
            self.textView = nil
        }

        /// A kept text view shown at another width (the other side of a split, a rotation
        /// while hidden) returns to the line that was at its top.
        func returnToScrollLocationIfWidthChangedWhileHidden(in textView: MarkdownTextView) {
            guard let widthWhenHidden, textView.window != nil, textView.bounds.width > 0 else { return }
            self.widthWhenHidden = nil
            guard abs(textView.bounds.width - widthWhenHidden) > 0.5, pendingJump == nil,
                  let savedScrollLocation = session.savedScrollLocation else { return }
            pendingJump = .topOfCharacter(savedScrollLocation)
        }

        // MARK: Apple Pencil

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            guard let textView else { return }
            handlePencilDoubleTap(hoverLocation: tap.hoverPose?.location, in: textView)
        }

        /// Starts a drawing, at the hovering Pencil's place in the text when it hovers, else
        /// at the cursor. The iPadOS setting to ignore double-tap is honored.
        func handlePencilDoubleTap(hoverLocation: CGPoint?, in textView: MarkdownTextView,
                                   preferredTapAction: UIPencilPreferredAction = UIPencilInteraction.preferredTapAction) {
            guard preferredTapAction != .ignore else { return }
            startDrawingAtPencil(hoverLocation: hoverLocation, in: textView)
        }

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended, let textView else { return }
            handlePencilSqueeze(hoverLocation: squeeze.hoverPose?.location, in: textView)
        }

        /// A squeeze of Apple Pencil Pro starts a drawing as a double-tap does, when iPadOS
        /// leaves the squeeze to the app to show its tools; a note's tools are its drawing.
        func handlePencilSqueeze(hoverLocation: CGPoint?, in textView: MarkdownTextView,
                                 preferredSqueezeAction: UIPencilPreferredAction = UIPencilInteraction.preferredSqueezeAction) {
            guard preferredSqueezeAction == .showContextualPalette else { return }
            startDrawingAtPencil(hoverLocation: hoverLocation, in: textView)
        }

        private func startDrawingAtPencil(hoverLocation: CGPoint?, in textView: MarkdownTextView) {
            // Apple Pencil's double-tap and squeeze reach every enabled Pencil interaction in the
            // window. `NotePencilGestures` turns the note's off a moment after a screen covers it;
            // one answered in that moment would replace the open drawing, unsaved strokes and all.
            guard let drawOnPencilDoubleTap = actions.drawOnPencilDoubleTap, textView.window != nil,
                  !textView.isCoveredByPresentedScreen else { return }
            if let hoverLocation, let position = textView.closestPosition(to: hoverLocation) {
                let offset = textView.offset(from: textView.beginningOfDocument, to: position)
                textView.selectedRange = NSRange(location: offset, length: 0)
                session.selection = textView.selectedRange
            } else {
                // While a table's cell is edited, the note's own cursor is where it was before.
                session.blockViews.editedTableCell?.table.leaveTable(.after)
            }
            drawOnPencilDoubleTap()
        }

        var isLivePreview: Bool { styling.rendersBlocks }
        /// What decides which blocks are rendered besides the configuration: plugins that
        /// register a code block language later have their blocks found again.
        var renderedBlockPolicy: [String] { styling.renderedBlockPolicy }
        var textRevision: Int { textState.history.revision }
        /// Whether the text state describes the text on screen, not the text before an edit in progress.
        var hasSettledText: Bool { !textState.cachesDescribeOldText }

        // MARK: Character edits

        /// Follows every change to the text view's characters. The text storage reports a
        /// change before UIKit's selection callback runs against the new text, and on paths
        /// that never call `shouldChangeTextIn`: `insertText`, `replace(_:withText:)`,
        /// Backspace, undo and redo, find and replace, and setting the text.
        func observeCharacterEdits(in textView: UITextView) {
            session.applyPendingInsertionsBeforeSaving = { [weak self, weak textView] in
                guard let self, let textView else { return }
                _ = self.applyPendingInsertions(to: textView)
            }
            session.showTextFromElsewhere = { [weak self, weak textView] in
                guard let self, let textView, textView.markedTextRange == nil, !self.session.text.isExactly(self.lastSynchronizedText) else { return }
                self.replaceText(with: self.session.text, in: textView)
            }
            // UIKit reports `textViewDidChange` after its own edits and Graphite settles its
            // own; this catches a path that does neither, once UIKit's edit is done.
            styling.observeCharacterEdits(in: textView) { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.textViewDidChange(textView)
            }
        }

        func stopObservingCharacterEdits() {
            styling.stopObservingCharacterEdits()
        }

        func observeMemoryWarnings() {
            memoryWarningObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                                           object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.renderedBlocks.dropDetachedViews() }
            }
        }

        func stopObservingMemoryWarnings() {
            if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
            memoryWarningObserver = nil
        }

        /// The text as an immutable snapshot: reading `UITextView.text` copies the whole note.
        func currentSource(of textView: UITextView) -> NSString {
            styling.currentSource(of: textView)
        }

        /// Whether blocks, folds, and the revealed markup describe the text on screen, so
        /// they can be styled or acted on.
        private func canStyle(_ textView: UITextView) -> Bool {
            styling.canStyle(textView)
        }

        // MARK: Styling

        func rebuildBlocks(in textView: UITextView, forcesBlockScan: Bool = false) {
            let edit = textState.editSinceBlockScan
            styling.updateTextState(of: textView, forcesBlockScan: forcesBlockScan)
            // The snapshot the blocks were found in, which the next edit names as the text
            // before it: the folds move with that edit only if they were found in the same one.
            let source = textState.source
            foldTracking.update(source: source, editSinceLastUpdate: edit)
            styling.revealMarkupAtSelection(of: textView)
        }

        func restyleEverything(in textView: UITextView) {
            appliedFoldedKeys = session.foldedKeys
            // The pending edit is styled with the rest, so its blocks and folds must describe the text.
            if textState.cachesDescribeOldText { rebuildBlocks(in: textView) }
            styling.restyleEverything(in: textView)
        }

        private func restyle(_ range: NSRange, in textView: UITextView) {
            styling.restyle(range, in: textView)
        }

        /// Brings blocks and styling up to date after character edits. The blocks follow the
        /// text even while an IME composes, so they never describe older text; styling waits
        /// for the composition to end, because it would disturb the marked text.
        private func settleTextChange(in textView: UITextView) {
            if textState.cachesDescribeOldText {
                if textView.markedTextRange == nil {
                    foldTracking.recordEditMadeWithoutAsking(textState.editSinceBlockScan, newSource: currentSource(of: textView),
                                                             foldedKeys: session.foldedKeys)
                }
                rebuildBlocks(in: textView)
            }
            guard textView.markedTextRange == nil else { return }
            // A fold that moved to an edited line, or whose hidden text changed, restyles the
            // whole note rather than leaving the old section's lines hidden.
            if carryFoldsAcrossEdit(in: textView) {
                restyleEverything(in: textView)
                styling.restyleBlocksAwaitingRestyle(in: textView)
                return
            }
            styling.restyleUnstyledEdit(in: textView)
        }

        /// The blocks whose source is concealed under their views, in note order: every block
        /// the cursor is not in, all of them while the note is only read, and none that a
        /// folded section hides.
        func concealedEntries(in textView: UITextView) -> [LivePreviewBlockEntry] {
            styling.concealedEntries(in: textView)
        }

        // MARK: Editing

        /// What waited for the editor to be on screen: the cursor, the title's naming, the find bar, a plugin's selection,
        /// the reading view's place and a filled empty note's top.
        func textViewDidMoveIntoWindow(_ textView: MarkdownTextView) {
            headingGlide.noteCameOnScreen(atUptime: currentUptime)
            startEditingIfRequested(in: textView)
            startNamingIfRequested(in: textView)
            presentFindIfRequested(in: textView)
            selectIfRequested(in: textView)
            goToReadingPlaceIfSwitched(in: textView)
            showTopIfRequested(in: textView)
            tellNoteTextIsPlaced(in: textView)
        }

        /// Puts the cursor in a note just created, as Obsidian does, once the editor is on screen.
        func startEditingIfRequested(in textView: MarkdownTextView) {
            guard session.startsEditingWhenShown, textView.window != nil else { return }
            // After the update: becoming first responder during one would re-enter SwiftUI.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.window != nil, self.session.startsEditingWhenShown else { return }
                self.session.startsEditingWhenShown = false
                textView.beginEditing()
            }
        }

        /// Shows the note from its top, the inline title above the text, once the editor is on screen, for text that filled
        /// the empty note before it was (`apply(_:to:)`).
        func showTopIfRequested(in textView: MarkdownTextView) {
            guard showsTopWhenOnScreen, textView.window != nil else { return }
            showsTopWhenOnScreen = false
            scrollToNoteTop(of: textView)
        }

        private func scrollToNoteTop(of textView: UITextView) {
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: -textView.adjustedContentInset.top), animated: false)
        }

        /// After the note switched from reading, shows the line that was at the top of the
        /// reading view: a kept editor would otherwise return to where it was itself.
        func goToReadingPlaceIfSwitched(in textView: MarkdownTextView) {
            guard textView.window != nil, let start = session.takeEditingStart() else { return }
            switch start {
            case .shownText(let snapshot):
                // Where the reading view showed its text, the same text.
                pendingJump = .keepingShownText(snapshot, .paragraphs)
            case .location(let location) where location > 0:
                pendingJump = .topOfCharacter(location)
            case .location:
                // The note's start is the top of the view, with the inline title above the text.
                pendingJump = nil
                textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: -textView.adjustedContentInset.top), animated: false)
                return
            }
            performPendingJumpIfReady(in: textView)
        }

        /// Opens the find bar the command palette asked for, once the editor is on screen.
        func presentFindIfRequested(in textView: MarkdownTextView) {
            guard session.findRequest != nil, textView.window != nil else { return }
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.window != nil, let request = self.session.findRequest else { return }
                self.session.findRequest = nil
                textView.findInteraction?.presentFindNavigator(showingReplace: request == .findAndReplace)
            }
        }

        /// Moves the cursor where a plugin put it without changing the text, once the editor
        /// is on screen; after the update, as selecting reports back to the session.
        func selectIfRequested(in textView: MarkdownTextView) {
            guard session.selectionRequest != nil, textView.window != nil else { return }
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.window != nil, let range = self.session.selectionRequest else { return }
                self.session.selectionRequest = nil
                let length = textView.textStorage.length
                let selection = CommunityPluginEditorChange.selection(anchor: range.location, head: NSMaxRange(range), inTextOfLength: length)
                textView.selectedRange = selection
                self.bringIntoSight(selection, in: textView)
            }
        }

        /// Applies every insertion waiting in the session, in order, and tells whether there
        /// was any. Several can be queued between updates, such as images dropped together;
        /// each apply removes its insertion from the queue.
        func applyPendingInsertions(to textView: UITextView) -> Bool {
            var hasAppliedInsertion = false
            while let insertion = session.pendingInsertion, insertion.id != appliedInsertionIdentifier {
                apply(insertion, to: textView)
                hasAppliedInsertion = true
            }
            return hasAppliedInsertion
        }

        func apply(_ insertion: EditorInsertion, to textView: UITextView) {
            appliedInsertionIdentifier = insertion.id
            // Restyling the whole note re-estimates TextKit's layout, which would otherwise
            // leave the view somewhere else in the note; the edit happens where the person is.
            let contentOffset = textView.contentOffset
            leavePictureGap()
            let source = currentSource(of: textView)
            // Text put into an empty note, such as a note made from a template, shows the note from its top, with the
            // inline title and Properties: the offset kept from the empty note was taken before the bars' insets reached
            // it, and opened the note scrolled past both (second persona review, 2026-12-11).
            let fillsEmptyNote = source.length == 0
            defer { returnToScrollPlace(contentOffset, afterFillingEmptyNote: fillsEmptyNote, in: textView) }
            var insertionText = insertion.text
            var insertionRange = insertion.range
            var selectionAfter = insertion.selectionAfter
            // A paste or drop prepared its block for the place it asked for.
            let pendingRequest = insertion.selectionAfter == nil ? pendingInsertionRequests.take(preparedFor: insertion.range, in: textState.history) : nil
            if let movedRange = pendingRequest?.currentTarget(in: textState.history), movedRange != insertion.range {
                // The note changed while a paste or drop was loading and saving: the block
                // goes where the person put it, with the line breaks that place needs.
                (insertionText, insertionRange) = MovedBlockInsertion.insertion(of: insertion.text, movedTo: movedRange, in: source)
                selectionAfter = nil
            }
            let safeLocation = min(insertionRange.location, source.length)
            isApplyingInsertion = true
            textView.selectedRange = NSRange(location: safeLocation, length: min(insertionRange.length, source.length - safeLocation))
            selectionBeforeEdit = textView.selectedRange
            // insertText takes the text in as typed text is.
            isPerformingEdit = true
            textView.insertText(insertionText)
            isPerformingEdit = false
            // insertText leaves the cursor after the inserted text.
            if let pendingRequest {
                pendingInsertionRequests.placeRemainingItems(of: pendingRequest, after: textView.selectedRange.location, at: textRevision)
            }
            if let selectionAfter, NSMaxRange(selectionAfter) <= textView.textStorage.length {
                textView.selectedRange = selectionAfter
            }
            isApplyingInsertion = false
            if textState.cachesDescribeOldText { rebuildBlocks(in: textView) }
            standBelowInsertedPictures(in: textView)
            restyleEverything(in: textView)
            makeCommandEdit { publish(textView) }
            updateCompletion(in: textView)
            // Consumed synchronously: a recreated editor must never apply it a second time.
            session.markInsertionApplied(insertion)
        }

        /// After an insertion, or a line made beside a picture, the place the view had, with the cursor kept in sight. Text
        /// that filled the empty note shows the note's top, and the cursor, at the start of the text
        /// (`TemplateInsertion.placingCursorAtTextStart`), is not followed: the inserted blocks are laid out from estimates
        /// until their views are measured, and Properties of a text size not measured yet, estimated from their source
        /// lines, put the cursor below the screen, so a note made from a template opened scrolled past its title (#401).
        func returnToScrollPlace(_ contentOffset: CGPoint, afterFillingEmptyNote fillsEmptyNote: Bool, in textView: UITextView) {
            textView.layoutIfNeeded()
            guard !fillsEmptyNote else {
                showsTopWhenOnScreen = textView.window == nil
                scrollToNoteTop(of: textView)
                return
            }
            textView.setContentOffset(contentOffset, animated: false)
            keepSelectionVisible(in: textView)
        }

        /// Hands pastes and drops to the pane's actions, remembering where each asked to go.
        func updateInsertionHandlers(of textView: MarkdownTextView) {
            session.newTableCellEditing.revealTable = { [weak self, weak textView] risingKeyboardFrame in
                guard let self, let textView else { return }
                if let risingKeyboardFrame {
                    moveSelection(aboveRisingKeyboard: risingKeyboardFrame, in: textView)
                } else {
                    keepSelectionVisible(in: textView)
                }
            }
            textView.insertAttachment = actions.insertAttachment == nil ? nil : { [weak self, weak textView] data, stem, fileExtension, request in
                guard let self, let textView, let insertAttachment = self.actions.insertAttachment else { return }
                let request = request.belowProperties(of: self.currentSource(of: textView))
                self.pendingInsertionRequests.remember(request)
                insertAttachment(data, stem, fileExtension, request.range)
            }
            textView.pasteDestination = { [weak self] in self?.pasteDestination }
            textView.offerPasteToPlugins = actions.pluginPaste
            textView.offerDropToPlugins = actions.pluginDrop
            textView.insertLinkToVaultFile = actions.insertLinkToVaultFile == nil ? nil : { [weak self, weak textView] path, request in
                guard let self, let textView, let insertLinkToVaultFile = self.actions.insertLinkToVaultFile else { return }
                let request = request.belowProperties(of: self.currentSource(of: textView))
                self.pendingInsertionRequests.remember(request)
                insertLinkToVaultFile(path, request.range)
            }
        }

        /// The keyboard toolbar's optional buttons.
        struct KeyboardToolbarButtons: Equatable {
            let attach, choosePhoto, takePhoto, scanDocument, newNotebook, draw, insertTemplate, openCommandPalette, offersBase: Bool
            /// Whether Colors is on; the palette itself the bar reads when it needs it (`EditorActions.readTextColors`), so a
            /// colour added or changed does not build the bar, and the panel shown with it, again.
            let offersTextColors: Bool
            /// The accent the bar lights Aa and the block button in.
            let accentHex: String
        }

        /// Builds the keyboard toolbar again when its optional buttons change, such as when
        /// Drawings is turned on or off while the note is open. Its buttons call the pane's
        /// current actions, not the ones from when the toolbar was built. An iPhone gets its
        /// floating bar (`PhoneKeyboardBar`), an iPad its row (`EditorKeyboardToolbar`).
        func updateKeyboardToolbar(of textView: MarkdownTextView) {
            let buttons = KeyboardToolbarButtons(attach: actions.attach != nil, choosePhoto: actions.choosePhoto != nil,
                                                 takePhoto: actions.takePhoto != nil, scanDocument: actions.scanDocument != nil,
                                                 newNotebook: actions.newNotebook != nil, draw: actions.draw != nil,
                                                 insertTemplate: actions.insertTemplate != nil, openCommandPalette: actions.openCommandPalette != nil,
                                                 offersBase: actions.offersBase, offersTextColors: actions.textColors != nil,
                                                 accentHex: configuration.accentHex)
            guard buttons != keyboardToolbarButtons else { return }
            keyboardToolbarButtons = buttons
            let toolbarActions = keyboardToolbarActions(for: buttons)
            textView.makeKeyboardToolbar = { [weak self, weak textView] in
                let run: (EditorCommand) -> Void = { command in
                    guard let self, let textView else { return }
                    self.run(command, in: textView)
                }
                let readNote: () -> (text: NSString, selection: NSRange) = {
                    guard let self, let textView else { return ("", NSRange(location: 0, length: 0)) }
                    return (self.currentSource(of: textView), textView.selectedRange)
                }
                guard UIDevice.current.userInterfaceIdiom == .phone else { return EditorKeyboardToolbar(actions: toolbarActions, readNote: readNote, run: run) }
                let accent = UIColor.graphiteAccent(hex: buttons.accentHex) ?? .tintColor
                let bar = PhoneKeyboardBar(actions: toolbarActions, accent: accent, readNote: readNote,
                history: { [weak textView] in textView?.undoManager },
                presentPanel: { [weak textView] panel in textView?.showKeyboardPanel(panel) }, editedTableCell: {
                    // A table cell's editor inside the note has the keyboard: its table's commands.
                    guard let self, let textView, textView.keyboardPanelTarget !== textView else { return nil }
                    return self.session.blockViews.tableCellCommandTarget
                }, run: run)
                bar.undoAvailability = self?.session.undoAvailability
                bar.noteBarsStandOnSide = { [weak textView] in textView?.traitCollection.standsBarsOnSide ?? false }
                return bar
            }
            if textView.isFirstResponder { textView.reloadInputViews() }
        }

        /// The pane's actions the keyboard toolbar offers, calling the pane's current ones.
        private func keyboardToolbarActions(for buttons: KeyboardToolbarButtons) -> EditorActions {
            var toolbarActions = EditorActions()
            if buttons.attach { toolbarActions.attach = { [weak self] in self?.runBesideEditedTable { actions in actions.attach } } }
            if buttons.choosePhoto { toolbarActions.choosePhoto = { [weak self] in self?.runBesideEditedTable { actions in actions.choosePhoto } } }
            if buttons.takePhoto { toolbarActions.takePhoto = { [weak self] in self?.runBesideEditedTable { actions in actions.takePhoto } } }
            if buttons.scanDocument { toolbarActions.scanDocument = { [weak self] in self?.runBesideEditedTable { actions in actions.scanDocument } } }
            if buttons.newNotebook { toolbarActions.newNotebook = { [weak self] in self?.runBesideEditedTable { actions in actions.newNotebook } } }
            if buttons.draw { toolbarActions.draw = { [weak self] in self?.runBesideEditedTable { actions in actions.draw } } }
            if buttons.insertTemplate { toolbarActions.insertTemplate = { [weak self] in self?.runBesideEditedTable { actions in actions.insertTemplate } } }
            if buttons.openCommandPalette { toolbarActions.openCommandPalette = { [weak self] in self?.actions.openCommandPalette?() } }
            if buttons.offersTextColors {
                toolbarActions.textColors = actions.textColors
                toolbarActions.readTextColors = { [weak self] in self?.actions.textColors }
                toolbarActions.addTextColor = { [weak self] hex in self?.actions.addTextColor?(hex) }
            }
            // The Add menu offers Base only while the Bases core plugin is on (`NoteAddMenuEntry.sections`).
            toolbarActions.offersBase = buttons.offersBase
            return toolbarActions
        }

        /// Replaces characters through the text view while it has the keyboard; otherwise in its text storage:
        /// `replace(_:withText:)` on a text view without the keyboard ran the system's smart
        /// dashes over the whole note though they are off for it (iOS 27), so writing one cell
        /// of a table turned every `---` of its delimiter row, and of the frontmatter, into `—`.
        private func replaceCharacters(in range: NSRange, with replacement: String, in textView: UITextView) {
            guard NSMaxRange(range) <= textView.textStorage.length else { return }
            if textView.isFirstResponder,
               let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
               let end = textView.position(from: start, offset: range.length),
               let textRange = textView.textRange(from: start, to: end) {
                textView.replace(textRange, withText: replacement)
            } else {
                replaceInStorage(range, with: replacement, in: textView)
            }
        }

        /// Replaces characters exactly as given, whatever has the keyboard.
        private func replaceInStorage(_ range: NSRange, with replacement: String, in textView: UITextView) {
            let attributes = textView.textStorage.length > 0
                ? textView.textStorage.attributes(at: min(range.location, textView.textStorage.length - 1), effectiveRange: nil)
                : textView.typingAttributes
            // The keyboard keeps its own idea of the text around the cursor.
            let inputDelegate = textView.isFirstResponder ? textView.inputDelegate : nil
            inputDelegate?.textWillChange(textView)
            textView.textStorage.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: attributes))
            inputDelegate?.textDidChange(textView)
        }

        /// Makes the changes of an Undo or a Redo, and leaves the cursor at `selection` and what changed in sight. Without a
        /// selection the cursor stays on its character and the note where it is.
        func make(_ changes: [NoteTextChange], leavingCursorAt selection: NSRange?, in textView: UITextView) {
            let source = currentSource(of: textView), selectionBefore = textView.selectedRange
            continuedListMarker.forget()
            // Code a step changed is not formatted as the cursor leaves it: that would be a new edit, which ends what can be redone.
            styling.forgetVisitedCodeBlock()
            for range in NoteTextChange.rangesReplaced(by: changes) { unfoldSections(reachedByEditReplacing: range, in: textView) }
            if let change = changes.first, changes.count == 1 {
                foldTracking.recordEditAboutToBeMade(at: change.range.location, textLength: source.length, foldedKeys: session.foldedKeys,
                                                     rangeOfHistoryChange: change.range)
            }
            isPerformingEdit = true
            for change in changes { replaceInStorage(change.range, with: change.replacement, in: textView) }
            isPerformingEdit = false
            let newSource = textView.textStorage.string as NSString
            let change = TextDifference.changedRanges(from: source, to: newSource)
            if let selection {
                if NSMaxRange(selection) <= newSource.length { textView.selectedRange = selection }
            } else if let change {
                textView.selectedRange = TextDifference.selection(selectionBefore, from: source, to: newSource, changedAt: change)
            }
            textViewDidChange(textView)
            guard selection != nil, let changedPlace = change?.replacementRange else { return }
            // A cell of a table, or a task ticked, is changed with the cursor somewhere else in the note.
            let isCursorThere = textView.selectedRange.location <= NSMaxRange(changedPlace) && NSMaxRange(textView.selectedRange) >= changedPlace.location
            bringFarPlaceIntoSight(isCursorThere ? NSMaxRange(textView.selectedRange) : changedPlace.location, in: textView)
        }

        /// Puts a text the note has already, changed elsewhere, in place by replacing only what differs, and the cursor
        /// stays on the same character. It is in the note's history from where it was changed.
        func replaceText(with newText: String, in textView: UITextView) {
            textBeforeComposition = nil
            let oldSource = NSString(string: textView.textStorage.string)
            let newSource = newText as NSString
            guard let (replacedRange, replacementRange) = TextDifference.changedRanges(from: oldSource, to: newSource) else {
                lastSynchronizedText = newText
                return
            }
            let selection = TextDifference.selection(textView.selectedRange, from: oldSource, to: newSource, changedAt: (replacedRange, replacementRange))
            // Text another app changed, adopted as Graphite comes back to the screen, must not
            // move the note under the reader, as an insertion does not (`apply(_:to:)`).
            let contentOffset = textView.contentOffset
            let offsetBeingScrolledTo = (textView as? MarkdownTextView)?.offsetBeingScrolledTo
            let gapBefore = pictureGridCaret.held?.gap
            isPerformingEdit = true
            replaceCharacters(in: replacedRange, with: newSource.substring(with: replacementRange), in: textView)
            isPerformingEdit = false
            if NSMaxRange(selection) <= textView.textStorage.length { textView.selectedRange = selection }
            if let textLayoutManager = textView.textLayoutManager {
                textView.layoutIfNeeded()
                let maximumOffset = maximumContentOffset(of: textView, layoutManager: textLayoutManager)
                textView.setContentOffset(CGPoint(x: contentOffset.x, y: min(max(contentOffset.y, -textView.adjustedContentInset.top), maximumOffset)), animated: false)
                // Putting the offset back ended a scroll under way: the side of a split just typed in stayed far from its
                // cursor when the other side's text arrived meanwhile.
                if let offsetBeingScrolledTo {
                    textView.setContentOffset(CGPoint(x: offsetBeingScrolledTo.x, y: min(offsetBeingScrolledTo.y, maximumOffset)), animated: true)
                }
            }
            if textState.cachesDescribeOldText || !session.text.isExactly(textView.text) { textViewDidChange(textView) }
            if let gapBefore { standAgain(in: gapBefore, of: textView) }
        }

        /// Types the letter `replacement` with a space before it right after the command a maths key wrote
        /// (`WrittenMathCommand`); false when it does not follow one.
        private func separateFromMathCommand(replacing range: NSRange, with replacement: String, in textView: UITextView) -> Bool {
            guard textView.markedTextRange == nil,
                  let edit = writtenMathCommand.typingEdit(replacing: range, with: replacement, in: textView.textStorage.string as NSString) else { return false }
            perform(edit, in: textView)
            return true
        }

        /// Confirms the marker Return put on a list item when `replacement` completes one typed
        /// right after it (`ContinuedListMarkerTracking`); false when it does not.
        private func confirmContinuedListMarker(replacing range: NSRange, with replacement: String, in textView: UITextView) -> Bool {
            guard textView.markedTextRange == nil,
                  let confirmation = continuedListMarker.confirmation(with: configuration.editingBehavior, replacing: range, with: replacement,
                                                                      in: currentSource(of: textView), selection: textView.selectedRange) else { return false }
            // One Undo gives the typed marker back, and not the item Return started with it.
            session.history.beginStepOfItsOwn()
            perform(confirmation, in: textView)
            return true
        }

        /// Obsidian's typing helpers, the same on the Mac.
        private func smartEdit(replacing range: NSRange, with replacement: String, in textView: UITextView) -> MarkdownTextEdit? {
            let source = currentSource(of: textView)
            if isLivePreview, let edit = PictureLineSplitting.returnBetweenPictures(typed: replacement, replacing: range, in: source) { return edit }
            return continuedListMarker.typingEdit(with: configuration.editingBehavior, replacing: range, with: replacement, in: source,
                                                  selection: textView.selectedRange)
        }

        /// Where the frontmatter ends while it is rendered as properties.
        private var renderedPropertiesEnd: Int? {
            guard styling.rendersProperties, !textState.cachesDescribeOldText else { return nil }
            let frontmatter = textState.blockEntries.first { entry in entry.block.kind == .frontmatter && entry.range.location == 0 }
            return frontmatter.map { entry in NSMaxRange(entry.range) }
        }

        /// Runs `change`, which edits the text and leaves the cursor somewhere, as one step of Undo apart from typing.
        private func makeCommandEdit(_ change: () -> Void) {
            let wasMakingCommand = isMakingCommand
            isMakingCommand = true
            change()
            isMakingCommand = wasMakingCommand
        }

        /// Makes an edit through the text view, one step of Undo, and scrolls to the cursor unless
        /// `revealsSelection` is false.
        func perform(_ edit: MarkdownTextEdit, in textView: UITextView, revealsSelection: Bool = true) {
            makeCommandEdit { makeEdit(edit, in: textView) }
            if revealsSelection { keepSelectionVisible(in: textView) }
            textView.setNeedsLayout()
        }

        private func makeEdit(_ edit: MarkdownTextEdit, in textView: UITextView) {
            guard NSMaxRange(edit.range) <= textView.textStorage.length else { return }
            if edit.changesText(textView.textStorage.mutableString) {
                isPerformingEdit = true
                replaceCharacters(in: edit.range, with: edit.replacement, in: textView)
                isPerformingEdit = false
            }
            if NSMaxRange(edit.selectionAfter) <= textView.textStorage.length { textView.selectedRange = edit.selectionAfter }
            if textState.cachesDescribeOldText || !session.text.isExactly(textView.text) { textViewDidChange(textView) }
        }

        /// Several edits made at once, such as a link and the `^id` it points to. Each is
        /// written against the original text; the last one's selection is kept.
        func perform(_ edits: [MarkdownTextEdit], in textView: UITextView) {
            guard let primary = edits.last else { return }
            var selectionShift = 0
            for edit in edits.sorted(by: { leftEdit, rightEdit in leftEdit.range.location > rightEdit.range.location }) {
                perform(MarkdownTextEdit(range: edit.range, replacement: edit.replacement, selectionAfter: edit.selectionAfter), in: textView)
                if edit != primary, edit.range.location < primary.range.location { selectionShift += edit.replacement.utf16.count - edit.range.length }
            }
            let selection = NSRange(location: primary.selectionAfter.location + selectionShift, length: primary.selectionAfter.length)
            if NSMaxRange(selection) <= textView.textStorage.length { makeCommandEdit { textView.selectedRange = selection } }
        }

        /// An accepted suggestion's edits, which arrive after finding what to insert (and,
        /// for a block link, writing its `^id`). They were made for the text the suggestions
        /// were found in, so they move past what was typed meanwhile. When that typing
        /// changed the text they replace, none are made: a link without its `^id`, or a
        /// query replaced in the middle of new text, would corrupt the note.
        @discardableResult
        func performCompletionEdits(_ edits: [MarkdownTextEdit], in textView: UITextView) -> Bool {
            completionTracking.recordAcceptedSuggestion(choiceCount: session.completion.choiceCount)
            // An edit made under an input method's composition ends it, with the letters it was composed from left in the note.
            guard let movedEdits = completionTracking.editsMovedPastTyping(edits, history: textState.history), textView.markedTextRange == nil else {
                session.errorMessage = EditorCompletionTracking.noteChangedMessage
                return false
            }
            guard EditorCompletionTracking.isCursor(textView.selectedRange, outside: movedEdits) else {
                perform(movedEdits, in: textView)
                return true
            }
            for edit in movedEdits.sorted(by: { leftEdit, rightEdit in leftEdit.range.location > rightEdit.range.location }) {
                perform(edit.keepingSelection(textView.selectedRange), in: textView)
            }
            return true
        }

        /// Closes the suggestions on Escape. They were not accepted, so no edits follow.
        func dismissCompletion() {
            completionTracking.forgetOpenSuggestions()
            session.completion.dismiss()
        }

        /// Shows or hides suggestions for what is typed at the cursor.
        func updateCompletion(in textView: UITextView, followsTyping: Bool = false) {
            showMathFormulaHelp(in: textView)
            completionTracking.recordAcceptedSuggestion(choiceCount: session.completion.choiceCount)
            defer { completionTracking.listDidUpdate(isOpen: session.completion.context != nil, at: textRevision) }
            guard textView.isFirstResponder, textView.markedTextRange == nil, textView.selectedRange.length == 0 else {
                session.completion.update(context: nil, caretRect: .zero)
                return
            }
            let source = currentSource(of: textView)
            let context = completionTracking.context(in: source, cursor: textView.selectedRange.location,
                                                     textRevision: textRevision,
                                                     offersSlashCommands: session.completion.offersSlashCommands, followsTyping: followsTyping,
                                                     blockContext: { [styling] lineStart in
                                                         styling.blockContext(atLineStart: lineStart, in: textView, source: source)
                                                     },
                                                     pluginEditorDidChange: actions.pluginEditorDidChange)
            var caretRect = CGRect.zero
            if context != nil, let end = textView.selectedTextRange?.end {
                caretRect = textView.caretRect(for: end).offsetBy(dx: -textView.contentOffset.x, dy: -textView.contentOffset.y)
            }
            session.completion.update(context: context, caretRect: caretRect)
        }

        /// Runs a toolbar, menu, or shortcut command.
        func run(_ command: EditorCommand, in textView: UITextView) {
            if runInEditedTableCell(command, in: textView) { return }
            if actions.mathSnippets != nil, pressMathSnippetKey(of: command, in: textView) { return }
            if case .key = command { (textView as? MarkdownTextView)?.forgetTouchPoint() }
            switch command {
            case .undo: textView.undoManager?.undo()
            case .redo: textView.undoManager?.redo()
            case .attach: actions.attach?()
            case .draw: actions.draw?()
            case .find: textView.findInteraction?.presentFindNavigator(showingReplace: false)
            case .findAndReplace: textView.findInteraction?.presentFindNavigator(showingReplace: true)
            case .followLink(let placement):
                switch link(atCharacter: textView.selectedRange.location, in: textView, skipsShownMarkup: false) {
                case .note(let target, let isWiki)?:
                    if placement == .currentTab { follow(target, isWiki) } else { actions.followLinkElsewhere?(target, isWiki, placement) }
                case .web(let location)?: UIApplication.shared.open(location)
                case nil: break
                }
            // A table cell's editor inside the note gives up the keyboard too.
            case .dismissKeyboard: _ = textView.endEditing(true)
            case .key(let keyAction): run(keyAction, in: textView)
            case .toggleFold: toggleFoldAtCursor(in: textView)
            case .moveLinesUp, .moveLinesDown:
                // A folded section moves and is moved past as one unit, its fold with it.
                let foldedSections = NoteFolding.foldedSections(foldedRegions)
                var movesUp = false
                if case .moveLinesUp = command { movesUp = true }
                guard let edit = MarkdownEditing.movingLines(up: movesUp, in: currentSource(of: textView), selection: textView.selectedRange,
                                                             foldedSections: foldedSections) else { return }
                if let propertiesEnd = renderedPropertiesEnd,
                   NativeMarkdownEditor.cutsIntoRenderedProperties(edit.range, propertiesEnd: propertiesEnd) { return }
                performMovingLines(edit, in: textView)
            default:
                if command.writesAtCursor { makeRoomBetweenPictures(in: textView) }
                guard let edit = MarkdownEditing.edit(for: command, in: currentSource(of: textView), selection: textView.selectedRange,
                                                      indentUnit: configuration.editingBehavior.indentUnit, tabSize: configuration.editingBehavior.tabSize) else { return }
                perform(edit, for: command, in: textView)
                writtenMathCommand.remember(command)
            }
        }

        /// Makes an edit that moves or removes whole lines: a fold stays with its heading, wherever that went, and is not
        /// handed to the heading that took its place. A line that lands at the end of a folded heading's section is part
        /// of it now, and must not vanish into the fold.
        func performMovingLines(_ edit: MarkdownTextEdit, in textView: UITextView) {
            isMovingLines = true
            perform(edit, in: textView)
            isMovingLines = false
            let hiding = NoteFolding.regions(hiding: edit.selectionAfter.location, in: foldedRegions)
            guard !hiding.isEmpty else { return }
            session.foldedKeys.subtract(hiding.map(\.key))
            applyFolds(in: textView)
            textView.selectedRange = edit.selectionAfter
        }

        /// Makes a command's edit. The phone's Add › Table in Live Preview shows the table as its grid at once, its first cell
        /// edited there, and scrolls so the line below the table stays above the keyboard.
        private func perform(_ edit: MarkdownTextEdit, for command: EditorCommand, in textView: UITextView) {
            guard case .insertTable = command else { return perform(edit, in: textView) }
            let gridEdit = session.newTableCellEditing.gridInsertion(edit, in: currentSource(of: textView), mode: isLivePreview ? .livePreview : .source)
            perform(gridEdit, in: textView)
            guard gridEdit != edit else { return }
            textView.layoutIfNeeded()
            keepSelectionVisible(in: textView)
        }

        /// Moves the cursor's line to just above a keyboard that is on its way up, along with it: the view itself still
        /// has its full height then, so nothing says yet that the keyboard will cover the line.
        private func moveSelection(aboveRisingKeyboard keyboardFrame: CGRect, in textView: UITextView) {
            guard let end = textView.selectedTextRange?.end, let window = textView.window else { return }
            let caret = textView.caretRect(for: end)
            guard !caret.isNull, !caret.isInfinite else { return }
            let keyboardTop = textView.convert(window.convert(keyboardFrame, from: window.screen.coordinateSpace), from: window).minY
            let hiddenHeight = caret.insetBy(dx: 0, dy: -40).maxY - min(keyboardTop, textView.bounds.maxY - textView.adjustedContentInset.bottom)
            guard hiddenHeight > 0 else { return }
            let offset = CGPoint(x: textView.contentOffset.x, y: textView.contentOffset.y + hiddenHeight)
            guard !GraphiteMotion.isReduced else { return textView.contentOffset = offset }
            UIView.animate(springDuration: 0.35, bounce: 0, options: .allowUserInteraction) { textView.contentOffset = offset }
        }

        /// An edit that reaches into a folded section unfolds it first, so nothing is typed into, or deleted from, text that
        /// cannot be seen.
        private func unfoldSections(reachedByEditReplacing range: NSRange, in textView: UITextView) {
            let touched = foldTracking.foldsTouched(byEditReplacing: range, foldedKeys: session.foldedKeys)
            guard !touched.isEmpty else { return }
            session.foldedKeys.subtract(touched.map(\.key))
            applyFolds(in: textView)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            (textView as? MarkdownTextView)?.keepSystemHistoryEmpty()
            if let answer = answerToChangeBetweenPictures(replacingWith: replacement, in: textView) { return answer }
            // Return at the end of a folded line starts a line after the folded section.
            if !isPerformingEdit, textView.markedTextRange == nil,
               let edit = foldTracking.newLineAfterFoldedSection(replacing: range, with: replacement, in: textView.text, foldedKeys: session.foldedKeys) {
                perform(edit, in: textView)
                return false
            }
            if !isPerformingEdit { unfoldSections(reachedByEditReplacing: range, in: textView) }
            // After composed text no list marker waits to be confirmed.
            if !isPerformingEdit, textView.markedTextRange != nil { continuedListMarker.forget() }
            if !isPerformingEdit, session.completion.isVisible, replacement == "\n" || replacement == "\t" {
                session.completion.accept()
                return false
            }
            if !isPerformingEdit, isLivePreview, textView.markedTextRange == nil, let propertiesEnd = renderedPropertiesEnd {
                // Backspace below the properties would join their closing line to the text and
                // turn them into text; the YAML itself, once its source shows, stays editable.
                if textView.selectedRange.location >= propertiesEnd,
                   NativeMarkdownEditor.cutsIntoRenderedProperties(range, propertiesEnd: propertiesEnd) { return false }
                if let edit = MarkdownEditing.typingBelowClosingProperties(typed: replacement, in: currentSource(of: textView), selection: range) {
                    perform(edit, in: textView)
                    return false
                }
            }
            // Before the snippets, which would take the letter for a part of the command.
            if !isPerformingEdit, separateFromMathCommand(replacing: range, with: replacement, in: textView) { return false }
            if !isPerformingEdit, actions.mathSnippets != nil, typeMathSnippet(replacing: range, with: replacement, in: textView) { return false }
            if !isPerformingEdit, confirmContinuedListMarker(replacing: range, with: replacement, in: textView) { return false }
            if !isPerformingEdit, textView.markedTextRange == nil, let smartEdit = smartEdit(replacing: range, with: replacement, in: textView) {
                perform(smartEdit, in: textView)
                return false
            }
            // The folds are carried from before a composition started: during one, the
            // foldable regions already follow the marked text.
            if textView.markedTextRange == nil {
                foldTracking.recordEditAboutToBeMade(at: range.location, textLength: textView.textStorage.length, foldedKeys: session.foldedKeys,
                                                     followsFolds: !isMovingLines)
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            linkPreviews.closeCard()
            blockHandles.hide()
            // The insertion settles its own change once it is complete.
            guard !isApplyingInsertion else { return }
            // Text taken from the session was typed in another window, or changed on disk: this window is not the one in use.
            let isChangedHere = session.text.isExactly(lastSynchronizedText)
            if isChangedHere { (textView as? MarkdownTextView)?.isScrolledFromCursor = false }
            holdGapOfRowPutBack(in: textView)
            let reachesPictures = isChangedHere && holdGapOfPicturesReached(byEditIn: textView)
            settleTextChange(in: textView)
            publish(textView)
            if reachesPictures, let held = pictureGridCaret.held {
                standBetweenPictures(in: held.gap, at: held.location, of: textView)
            } else {
                followTextChangeBetweenPictures(in: textView)
            }
            // Typing can carry the cursor into code, as a fence's closing line does.
            updateKeyboardForCode(in: textView)
            if isChangedHere, textView.isFirstResponder { actions.textDidChange?() }
            updateCompletion(in: textView, followsTyping: true)
            (textView as? MarkdownTextView)?.builtPhoneKeyboardBar?.noteDidChange()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            // Also when the tap found the cursor where it already was, which is no change of the selection.
            (textView as? MarkdownTextView)?.isScrolledFromCursor = false
            // The cursor is kept in sight from now on, not a heading jumped to.
            pinnedHeading = nil
            topLineSinceWidthChange = nil
            keyboardReturn.forget()
            session.blockViews.releaseTableCellCommands()
            actions.beginEditing?()
            editingBeginning = EditingBeginning(touchPoint: (textView as? MarkdownTextView)?.recentTouchPoint)
            isEditing = true
            session.isTyping = true
            // A tap that starts editing is turned into a cursor position after this call.
            // Revealing the markup at the old cursor now would invalidate the layout below
            // it, and the tap would land at the end of the note; the markup is revealed
            // once the cursor is in place.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, self.isEditing else { return }
                self.standBesidePicturesIfReached(in: textView)
                self.editingBeginning = nil
                self.updateRevealedMarkup(in: textView)
                self.placeWidgetsAgain(in: textView)
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            leavePictureGap()
            pictureGridCaret.sourceLine = nil
            editingBeginning = nil
            isEditing = false
            session.isTyping = false
            formatCodeBlockLeftBehind(in: textView, editingEnded: true)
            hideMathFormulaHelp(in: textView)
            // A suggestion chosen as the keyboard closes still gets its edits.
            completionTracking.recordAcceptedSuggestion(choiceCount: session.completion.choiceCount)
            completionTracking.forgetOpenSuggestions()
            session.completion.update(context: nil, caretRect: .zero)
            updateRevealedMarkup(in: textView)
            // In a split, the other note can take the keyboard without this view being laid
            // out again, so its rendered blocks are placed here.
            placeWidgetsAgain(in: textView)
            if let textView = textView as? MarkdownTextView { keyboardReturn.editingEnded(in: textView) }
        }

        /// Places rendered blocks again with a fresh set of passes.
        private func placeWidgetsAgain(in textView: UITextView) {
            placementRetries.reset()
            textView.setNeedsLayout()
        }

        /// A new width (the sidebar opening, a split, a rotation) reflows the text after TextKit
        /// laid out the viewport for the old one, so placing blocks on those fragments left a
        /// rendered block blank and fold chevrons out of place until the next scroll. Once the
        /// width stops changing, the viewport is laid out again and everything placed on it.
        func placeWidgetsAfterWidthChange(in textView: MarkdownTextView) {
            let width = textView.contentColumnWidth
            guard abs(width - placedColumnWidth) > 0.5 else {
                if placementAfterWidthChange == nil { topLineBeforeWidthChange = nil }
                return
            }
            placedColumnWidth = width
            styling.wrappedLineIndentation.followColumnWidth(of: textView.textLayoutManager)
            placementAfterWidthChange?.cancel()
            let placement = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.placementAfterWidthChange = nil
                guard textView.window != nil else { return }
                textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
                self.placeWidgetsAgain(in: textView)
                self.returnToTopLineAfterWidthChange(in: textView)
            }
            placementAfterWidthChange = placement
            // After the sidebar's animation, which changes the width many times.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: placement)
        }

        /// Every line rewraps at a new width while the offset stays the same number, so a view
        /// on screen would show another passage; it keeps the row it showed at each new width, and
        /// exactly once the width settles. Only the first of a run of changes says what that row was.
        func rememberTopLineBeforeWidthChange(of textView: MarkdownTextView) {
            guard topLineBeforeWidthChange == nil, pendingJump == nil, textView.bounds.width > 0,
                  let topLine = topLine(of: textView), let fragment = layoutFragment(at: topLine.location, in: textView) else { return }
            if let topLineSinceWidthChange, topLineSinceWidthChange.textRevision == textRevision {
                topLineBeforeWidthChange = topLineSinceWidthChange.row.beforeChange(fromColumnWidth: textView.contentColumnWidth)
                return
            }
            topLineBeforeWidthChange = EditorTopLineDuringWidthChange(
                paragraphLocation: topLine.location, distanceIntoParagraph: topLine.distanceIntoLine, fragment: fragment,
                columnWidth: textView.contentColumnWidth)
        }

        /// Puts the row that was at the top there again in the layout pass that took a new width, before the pass is drawn.
        /// Only what is around the row is laid out, so a long note's sidebar opens as fast as a short one's; the text above
        /// keeps its estimated height until `returnToTopLineAfterWidthChange`, which nobody sees change.
        func keepTopLineDuringWidthChange(in textView: MarkdownTextView) {
            guard let held = topLineBeforeWidthChange, held.isHeld || abs(textView.contentColumnWidth - held.columnWidth) > 0.5, pendingJump == nil,
                  !textView.isDragging, !textView.isDecelerating, let textLayoutManager = textView.textLayoutManager else { return }
            // Also in the passes after it: UIKit moves the view again as it learns the text's new height.
            topLineBeforeWidthChange?.isHeld = true
            guard let contentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
                  let paragraphLocation = contentStorage.location(contentStorage.documentRange.location, offsetBy: held.paragraphLocation) else { return }
            let viewportController = textLayoutManager.textViewportLayoutController
            for _ in 0..<Self.maximumTopLinePlacements {
                // TextKit takes the viewport to the paragraph itself. Following its estimated place there came a few
                // paragraphs nearer with each round and stopped far away on a narrow screen. The place is the right one
                // once the paragraph's frame and TextKit's answer agree; laying out the viewport can move both once more.
                let paragraphTop = viewportController.relocateViewport(to: paragraphLocation)
                guard let fragment = layoutFragment(at: held.paragraphLocation, in: textView) else { return }
                textLayoutManager.ensureLayout(for: fragment.rangeInElement)
                guard let laidOutFragment = layoutFragment(at: held.paragraphLocation, in: textView) else { return }
                let targetOffset = EditorTopLineOffset.offset(
                    showingLineAt: laidOutFragment.layoutFragmentFrame.minY, characterLocation: held.paragraphLocation,
                    distanceIntoLine: held.distanceIntoParagraph(in: laidOutFragment), textTopInset: textView.textContainerInset.top,
                    coveredTop: textView.adjustedContentInset.top)
                let isInPlace = abs(textView.contentOffset.y - targetOffset) <= 0.5
                if isInPlace, abs(laidOutFragment.layoutFragmentFrame.minY - paragraphTop) < 1 { return }
                if !isInPlace { textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: targetOffset), animated: false) }
                viewportController.layoutViewport()
            }
        }

        static let maximumTopLinePlacements = 8

        private func layoutFragment(at characterLocation: Int, in textView: UITextView) -> NSTextLayoutFragment? {
            guard let textLayoutManager = textView.textLayoutManager,
                  let contentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
                  let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: characterLocation) else { return nil }
            return textLayoutManager.textLayoutFragment(for: location)
        }

        private func returnToTopLineAfterWidthChange(in textView: MarkdownTextView) {
            guard let topLine = topLineBeforeWidthChange else { return }
            topLineBeforeWidthChange = nil
            guard abs(textView.contentColumnWidth - topLine.columnWidth) > 0.5, pendingJump == nil,
                  !textView.isDragging, !textView.isDecelerating else { return }
            let distanceIntoParagraph = layoutFragment(at: topLine.paragraphLocation, in: textView).map(topLine.distanceIntoParagraph(in:)) ?? 0
            pendingJump = .topOfCharacter(topLine.paragraphLocation, distanceIntoLine: distanceIntoParagraph)
            performPendingJumpIfReady(in: textView)
            if pendingJump == nil { topLineSinceWidthChange = (topLine, textRevision) }
        }

        /// The appearance changed. iPadOS flips it and back to take its dark and light snapshots
        /// as the app leaves the screen, and restyling for those laid the note out again and
        /// moved it. While the app is not active it waits for the app to come back, and only
        /// an appearance that really changed restyles then, holding the line at the top.
        func appearanceDidChange(in textView: MarkdownTextView) {
            if let scene = textView.window?.windowScene, scene.activationState != .foregroundActive {
                observeSceneActivation(of: scene, textView: textView)
                return
            }
            styledInterfaceStyle = textView.traitCollection.userInterfaceStyle
            restyleEverythingHoldingTopLine(in: textView)
            refreshWidgets(in: textView)
        }

        private func observeSceneActivation(of scene: UIScene, textView: MarkdownTextView) {
            guard sceneActivationObserver == nil else { return }
            sceneActivationObserver = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: scene,
                                                                             queue: .main) { [weak self, weak textView] _ in
                Task { @MainActor [weak self, weak textView] in
                    guard let self else { return }
                    if let observer = self.sceneActivationObserver { NotificationCenter.default.removeObserver(observer) }
                    self.sceneActivationObserver = nil
                    guard let textView, textView.traitCollection.userInterfaceStyle != self.styledInterfaceStyle else { return }
                    self.appearanceDidChange(in: textView)
                }
            }
        }

        // MARK: Find

        /// Shows the match the find navigator moved to: its folded sections open, and a rendered
        /// block over it shows its source until the search ends, as `reveal(_:in:)` does for a
        /// search result. On the next turn: the navigator is in the middle of its own move.
        func revealFoundText(_ range: NSRange, in textView: MarkdownTextView) {
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, self.canStyle(textView), NSMaxRange(range) <= textView.textStorage.length else { return }
                self.unfoldSections(hiding: range.location, in: textView)
                if self.styling.concealedEntries(in: textView).contains(where: { entry in NSLocationInRange(range.location, entry.range) }) {
                    self.isShowingFoundTextInBlock = true
                    self.styling.revealsMarkupAtSelection = true
                    self.showSourceOfPictures(at: range.location, in: textView)
                    textView.selectedRange = NSRange(location: range.location, length: 0)
                    self.updateRevealedMarkup(in: textView)
                    textView.layoutIfNeeded()
                }
                self.bringIntoSight(range, in: textView)
            }
        }

        func endRevealingFoundText(in textView: MarkdownTextView) {
            guard isShowingFoundTextInBlock else { return }
            isShowingFoundTextInBlock = false
            pictureGridCaret.sourceLine = nil
            revealMarkupWhileEditing()
            standBesidePicturesIfReached(in: textView)
            updateRevealedMarkup(in: textView)
        }

        /// Shows the markup at the cursor while the note is edited, but not a grid's while the cursor stands between its photos.
        func revealMarkupWhileEditing() {
            styling.revealsMarkupAtSelection = isEditing && editingBeginning == nil && pictureGridCaret.held == nil
            session.isCursorBesidePictures = pictureGridCaret.held != nil
        }

        /// The Color, Format, Paragraph and Insert submenus; set by the editor.
        var contextMenu: EditorContextMenuActions?

        /// The system's edit menu, with Graphite's submenus and community plugins' items for
        /// the cursor after it.
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            var extraItems: [UIMenuElement] = []
            if let contextMenu { extraItems += EditorContextMenuContent.menuElements(actions: contextMenu, editorActions: actions) }
            if let pluginItems = actions.pluginEditMenuElement?() { extraItems.append(pluginItems) }
            // An iPhone formats a selection here, Format right after Cut, Copy and Paste (`PhoneEditMenuFormat`).
            if UIDevice.current.userInterfaceIdiom == .phone, range.length > 0 {
                let colors = actions.textColors ?? []
                let paletteHexByName = Dictionary(colors.map { color in (color.name, color.hex) }, uniquingKeysWith: { firstHex, _ in firstHex })
                let state = KeyboardBarSelectionState.state(in: currentSource(of: textView), selection: range,
                                                             tableCache: (textView as? MarkdownTextView)?.builtPhoneKeyboardBar?.tableContextCache,
                                                             paletteHexByName: paletteHexByName)
                let runCommand: @MainActor (EditorCommand) -> Void = { [weak self, weak textView] command in
                    guard let self, let textView else { return }
                    self.run(command, in: textView)
                }
                let colorActions = TextColorMenu.Actions(apply: { hex in runCommand(.textColor(hex: hex, paletteHexByName: paletteHexByName)) },
                                                         remove: { runCommand(.textColor(hex: nil, paletteHexByName: paletteHexByName)) },
                                                         pickOtherColor: { [weak textView] startingHex in
                    guard let textView else { return }
                    OtherColorPicker.present(from: textView, startingHex: startingHex) { hex in
                        runCommand(.textColor(hex: hex, paletteHexByName: paletteHexByName))
                    }
                }, addToFavorites: actions.addTextColor)
                let textColor = PhoneEditMenuFormat.colorMenu(colors: colors, appliedHex: state.textColorHex, actions: colorActions)
                return UIMenu(children: PhoneEditMenuFormat.arranged(suggestedActions: suggestedActions, extraItems: extraItems, state: state,
                                                                     textColor: textColor, run: runCommand))
            }
            guard !extraItems.isEmpty else { return nil }
            return UIMenu(children: suggestedActions + extraItems)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            followSelectionBetweenPictures(in: textView)
            editingBeginning = nil
            // Folds describe the text before an edit until it settles.
            if !textState.cachesDescribeOldText, let target = locationOutsideFolds(for: textView.selectedRange, in: textView) {
                textView.selectedRange = NSRange(location: target, length: 0)
                return
            }
            lastSelectionLocation = textView.selectedRange.location
            (textView as? MarkdownTextView)?.isScrolledFromCursor = false
            if textView.isFirstResponder {
                session.hasPlacedCursor = true
                topLineSinceWidthChange = nil
            }
            session.selection = textView.selectedRange
            noteSelectionForUndo(of: textView)
            guard !isApplyingInsertion else { return }
            // While typing, the text that changes after this reports again (`textViewDidChange`).
            if !textState.cachesDescribeOldText { (textView as? MarkdownTextView)?.builtPhoneKeyboardBar?.noteDidChange() }
            updateRevealedMarkup(in: textView)
            formatCodeBlockLeftBehind(in: textView, editingEnded: false)
            // During an edit the selection is reported before the text; `textViewDidChange`
            // updates the suggestions right after, for the same selection.
            guard !textState.cachesDescribeOldText else { return }
            updateKeyboardForCode(in: textView)
            updateCompletion(in: textView)
        }

        /// Formats the code block the user edited once the selection leaves it or editing
        /// ends, on the next turn of the run loop rather than inside the text view's callback,
        /// through the text view so Undo puts the code back.
        private func formatCodeBlockLeftBehind(in textView: UITextView, editingEnded: Bool) {
            guard configuration.formatsCodeBlocks else { return }
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.markedTextRange == nil,
                      let edit = self.styling.codeFormattingEdit(afterSelectionChangeIn: textView, editingEnded: editingEnded) else { return }
                self.perform(edit, in: textView)
            }
        }

        /// Restyles the markup that starts or stops showing as the selection moves: the
        /// markers of the inline elements it reaches and leaves, the markers of the lines
        /// it moves between, and the rendered blocks the cursor enters or leaves.
        private func updateRevealedMarkup(in textView: UITextView) {
            guard isLivePreview, canStyle(textView) else { return }
            // An edit whose styling waited for an IME composition that ended without
            // `textViewDidChange` is styled now, revealed markup included.
            if textState.hasUnstyledEdit {
                settleTextChange(in: textView)
                return
            }
            styling.restyleRevealedMarkup(in: textView)
        }

        private func publish(_ textView: UITextView) {
            let text = currentSource(of: textView) as String
            // The session's text changed elsewhere, and the update that brings it here has not
            // run or is waiting out a composition; see `TextDifference.carryingEdit`.
            if !session.text.isExactly(lastSynchronizedText), !session.text.isExactly(text) {
                guard textView.markedTextRange == nil else { return }
                let merged = TextDifference.carryingEdit(from: textBeforeComposition ?? lastSynchronizedText, published: lastSynchronizedText,
                                                         to: text, onto: session.text)
                giveSession(merged, of: textView, as: nil)
                lastSynchronizedText = merged
                replaceText(with: merged, in: textView)
                return
            }
            let kind: NoteHistory.Edit.Kind = textBeforeComposition != nil ? .composition : textView.markedTextRange != nil ? .beginningOfComposition : .typing
            if textView.markedTextRange == nil {
                textBeforeComposition = nil
            } else if textBeforeComposition == nil {
                textBeforeComposition = lastSynchronizedText
            }
            giveSession(text, of: textView, as: kind)
            lastSynchronizedText = text
            session.selection = textView.selectedRange
            session.undoAvailability.refresh()
            // An edit moves the text again, so rendered blocks get a fresh set of placement
            // passes; a budget spent earlier would otherwise leave a block unplaced.
            placementRetries.reset()
            lookahead.stop()
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? UITextView else { return }
            placeWidgetsAgain(in: textView)
        }

        func glideNextJumpIfOnScreen(_ textView: UITextView) {
            glidesPendingJump = textView.window != nil && headingGlide.allowsGlide(atUptime: currentUptime)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? UITextView else { return }
            headingGlide.end()
            placeWidgetsAgain(in: textView)
        }

        // MARK: Rendered blocks

        /// Places the blocks on the lines UIKit has just laid out. It lays them out only after the view's own layout pass, and a
        /// block above the screen found taller than its estimate then moves the whole text and the scroll offset with it: the
        /// views, placed before, showed up to 1,300 points from their lines for a frame, over other text. Laying the text out
        /// before UIKit does is no way around it: an embed carried up a note then found other lines than those on screen.
        func placeBlocksOnLaidOutText(in textView: MarkdownTextView) {
            guard isLivePreview, !isPlacingOnViewportLaidOutNow, !blockEntries.isEmpty,
                  let laidOutText = textView.textLayoutManager.flatMap(RenderedBlockLaidOutText.init(onScreenOf:)), laidOutText != textPlacedOn else { return }
            isPlacingInViewportLayout = true
            isPlacingOnViewportLaidOutNow = true
            defer {
                isPlacingOnViewportLaidOutNow = false
                isPlacingInViewportLayout = false
            }
            positionWidgets(in: textView)
            textPlacedOn = laidOutText
        }

        /// Places rendered blocks over the space reserved for them. Only fragments TextKit
        /// has laid out for the viewport are used, because only their frames say where the
        /// text on screen is drawn. Forcing layout elsewhere would move the estimated
        /// positions of the visible text, and the views would drift from it. A fragment
        /// outside the viewport keeps an estimated frame, or one from before the blocks
        /// around it took their measured heights, so a view placed from it covers the text
        /// next to it, such as the heading a jump has just brought to the top.
        func positionWidgets(in textView: MarkdownTextView) {
            guard isLivePreview, let environment, let textLayoutManager = textView.textLayoutManager else {
                leavePictureGap()
                removeAllWidgets()
                return
            }
            // Mid-edit, the blocks describe the text before it; the views stay until it settles.
            guard !textState.cachesDescribeOldText else { return }
            let column = blockColumn(of: textView)
            // TextKit can have no viewport range until it lays out the viewport again, as after
            // a restyle; that layout places the views. Removing them meanwhile rebuilt them all,
            // each reported its height again and restyled, and the rebuilding could go on
            // without end.
            guard let placement = renderedBlocks.placeViews(of: concealedEntries(in: textView), in: textView, textLayoutManager: textLayoutManager,
                                                            column: column, configuration: configuration, makeRootView: { entry in
                widgetRootView(for: entry, environment: environment, textView: textView)
            }) else { return }
            // The cursor leaving a block restyles it, which replaces its fragment, and TextKit
            // lays the viewport out only after this pass; it is laid out now instead.
            if !placement.keysAwaitingLayout.isEmpty, !isPlacingOnViewportLaidOutNow {
                isPlacingOnViewportLaidOutNow = true
                defer { isPlacingOnViewportLaidOutNow = false }
                RenderedBlockPlacementRetries.layOutViewport(of: textLayoutManager) { textView.contentOffset }
                positionWidgets(in: textView)
                return
            }
            renderedBlocks.detachViews(except: placement.keysInUse, entries: blockEntries)
            let place = LivePreviewPictureLookahead.Place(displayScale: textView.traitCollection.displayScale, blockWidth: column.width,
                                                         device: .current)
            styling.preparePictures(in: textView, at: place) { [weak self, weak textView] key in
                self?.makeViewAheadOfScroll(ofBlockWithKey: key, in: textView)
            }
            // A height measured at a new width, or by another editor, is reserved in the text first.
            styling.restyleLater(placement.entriesToRestyle, in: textView)
            // After a jump (the keyboard closing, a scroll to a heading) or a restyle, TextKit
            // can finish laying out the viewport after this pass, and a placed view can change
            // the height it reserves; the passes `RenderedBlockPlacementRetries` gives follow.
            if placementRetries.follow(placement, placeAgain: { [weak textView] in textView?.setNeedsLayout() }) {
                makeViewsAheadOnceStill(in: textView)
            }
            // The cursor between photos goes with them. What scrolls the note waits for the next pass.
            guard !isPlacingInViewportLayout else { return showPictureGridCaret(in: textView) }
            textPlacedOn = RenderedBlockLaidOutText(onScreenOf: textLayoutManager)
            keepPinnedHeadingAtTop(in: textView)
            jumpHighlight?.follow()
            showPictureGridCaret(in: textView)
        }

        private func makeViewsAheadOnceStill(in textView: MarkdownTextView) {
            let viewportStart = textView.textLayoutManager.flatMap(RenderedBlockLookahead.viewportCharacters(of:))?.location
            lookahead.makeViewsOnceStill(viewportStart: viewportStart) { [weak self, weak textView] in self?.makeNextViewAhead(in: textView) ?? false }
        }

        /// Makes the next view below the screen (`RenderedBlockLookahead`); false when there is
        /// none to make, or the note is scrolled, edited or hidden.
        private func makeNextViewAhead(in textView: MarkdownTextView?) -> Bool {
            guard let textView, isLivePreview, let environment, textView.window != nil, !textView.isTracking, !textView.isDecelerating,
                  textView.markedTextRange == nil, !textState.cachesDescribeOldText, !textState.hasUnstyledEdit,
                  let viewport = textView.textLayoutManager.flatMap(RenderedBlockLookahead.viewportCharacters(of:)) else { return false }
            return renderedBlocks.makeNextViewAhead(below: viewport, in: concealedEntries(in: textView), textView: textView, column: blockColumn(of: textView),
                                                    configuration: configuration) { entry in
                widgetRootView(for: entry, environment: environment, textView: textView)
            }
        }

        /// Makes the view of the photo a scroll is about to bring in (`LivePreviewPictureLookahead`).
        private func makeViewAheadOfScroll(ofBlockWithKey key: LivePreviewBlockKey, in textView: MarkdownTextView?) {
            guard let textView, isLivePreview, let environment, textView.window != nil, textView.markedTextRange == nil,
                  !textState.cachesDescribeOldText, !textState.hasUnstyledEdit,
                  let entry = concealedEntries(in: textView).first(where: { entry in entry.key == key }) else { return }
            renderedBlocks.makeViewAheadOfScroll(of: entry, in: textView, column: blockColumn(of: textView), configuration: configuration) { entry in
                widgetRootView(for: entry, environment: environment, textView: textView)
            }
        }

        private func blockColumn(of textView: MarkdownTextView) -> RenderedBlockColumn {
            RenderedBlockColumn(minX: textView.textContainerInset.left + textView.textContainer.lineFragmentPadding,
                                textContainerTop: textView.textContainerInset.top, width: textView.contentColumnWidth)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? MarkdownTextView else { return }
            titleInBar?.follow(note: session.path, visibleTop: scrollView.contentOffset.y + scrollView.adjustedContentInset.top,
                               titleBottom: textView.inlineTitleView?.frame.maxY ?? .infinity)
            // The blocks and fold buttons are placed by the layout pass UIKit runs on every
            // frame of a scroll (`didLayout`); placing them here as well did it twice a frame.
            if session.completion.context != nil { updateCompletion(in: textView) }
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            letGoOfHeldPlace()
            (scrollView as? MarkdownTextView)?.isScrolledFromCursor = true
        }

        /// A tap on the status bar is a scroll by hand that starts no drag: a line a jump or a reopened note keeps at the
        /// top would be put back there at the next layout pass, and the note would never reach its top.
        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            letGoOfHeldPlace()
            return true
        }

        /// The person scrolls: nothing keeps the text where it was put any more.
        private func letGoOfHeldPlace() {
            lookahead.stop()
            foldSlide.end()
            headingGlide.end()
            pinnedHeading = nil
            topLineBeforeWidthChange = nil
            topLineSinceWidthChange = nil
            shownTextHold = nil
            linkPreviews.closeCard()
        }

        /// Gives the rendered blocks on screen, and those kept off screen, the environment and
        /// appearance `signature` describes, in place; only the blocks that read the index
        /// when nothing else changed.
        func refreshWidgets(for signature: LivePreviewWidgetSignature, in textView: MarkdownTextView) {
            guard let environment else { return }
            _ = renderedBlocks.refreshViews(for: signature, entries: blockEntries) { entry in
                widgetRootView(for: entry, environment: environment, textView: textView)
            }
        }

        /// Gives every rendered block a new root view, as after a change of appearance.
        func refreshWidgets(in textView: MarkdownTextView) {
            guard let environment else { return }
            renderedBlocks.refreshViews(entries: blockEntries) { entry in widgetRootView(for: entry, environment: environment, textView: textView) }
        }

        /// The appearance is passed in: a hosted view does not inherit it from the text view.
        /// A tap on a block's view puts the cursor at the block's start, showing its source.
        private func widgetRootView(for entry: LivePreviewBlockEntry, environment: LivePreviewEnvironment, textView: MarkdownTextView) -> RenderedBlockRoot {
            let key = entry.key
            let isFrontmatter = entry.block.kind == .frontmatter
            return LivePreviewRenderedBlocks.rootView(for: entry, environment: environment, accentHex: configuration.accentHex,
                                                      colorScheme: textView.traitCollection.userInterfaceStyle == .dark ? .dark : .light,
                                                      pictureShapes: styling.pictureShapes, revealSource: { [weak self, weak textView] in
                self?.write(besideBlockWithKey: key, in: textView) { _, blockRange in .caret(blockRange.location) }
            }, reportHeight: { [weak self, weak textView] height in
                guard let self, let textView else { return }
                self.styling.reserveMeasuredHeight(height, forBlockWithKey: key, isFrontmatter: isFrontmatter, in: textView)
            }, sourceEditing: RenderedBlockSourceEditing(replaceSource: { [weak self, weak textView] editor, transform in
                guard let self, let textView else { return }
                self.replaceSource(ofBlockWithKey: key, editedBy: editor, using: transform, in: textView)
            }, setIsEditingInView: { [weak self] isEditing, editor in
                guard let self else { return }
                if !isEditing { return self.renderedBlocks.endEditingInView(owner: editor) }
                guard let entry = self.blockEntries.first(where: { candidate in candidate.key == key }) else { return }
                self.renderedBlocks.beginEditingInView(blockWithKey: key, at: entry.range.location, owner: editor)
            }, setDraftCommit: { [weak self] editor, commit in
                self?.session.blockViews.draftCommits[editor] = commit
            }, offerCellCommands: { [weak self] target in
                self?.session.blockViews.takeTableCellCommands(target)
            }, placeCaretBesideBlock: { [weak self, weak textView] editor, side in
                guard let self, let textView else { return }
                self.placeCaret(besideBlockWithKey: key, editedBy: editor, side: side, in: textView)
            }, writeInNote: { [weak self, weak textView] place in
                self?.write(besideBlockWithKey: key, in: textView, at: place)
            }, undoInNote: { [weak textView] isRedo in
                if isRedo { textView?.undoManager?.redo() } else { textView?.undoManager?.undo() }
            }), currentLocation: { [weak self] in
                self?.blockEntries.first { candidate in candidate.key == key }?.range.location
            })
        }

        /// Gives the note's text the keyboard, the caret where a tap on a rendered block's view puts it.
        private func write(besideBlockWithKey key: LivePreviewBlockKey, in textView: MarkdownTextView?,
                           at place: (_ source: NSString, _ blockRange: NSRange) -> NoteWritingPlace?) {
            guard let textView, canStyle(textView), let entry = blockEntries.first(where: { candidate in candidate.key == key }),
                  let writingPlace = place(currentSource(of: textView), entry.range) else { return }
            textView.beginEditing()
            switch writingPlace {
            case .caret(let location):
                leavePictureGap()
                showSourceOfPictures(at: location, in: textView)
                textView.selectedRange = NSRange(location: location, length: 0)
                textViewDidChangeSelection(textView)
            case .gap(let gap, let location): standBetweenPictures(in: gap, at: location, of: textView)
            case .newLine(let edit):
                leavePictureGap()
                textView.unmarkText()
                makeRoom(edit, in: textView)
            }
        }

        /// Replaces a rendered block's source with what its view made of it, as a table's cell
        /// editor does, through the text view so it can be undone. Mid-edit or during an input
        /// method's composition, the change waits a turn.
        func replaceSource(ofBlockWithKey key: LivePreviewBlockKey, editedBy editor: ObjectIdentifier, using transform: @escaping (String) -> String?,
                           in textView: UITextView, attemptsLeft: Int = 3) {
            guard canStyle(textView), textView.markedTextRange == nil else {
                guard attemptsLeft > 0 else { return }
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self, let textView else { return }
                    self.replaceSource(ofBlockWithKey: key, editedBy: editor, using: transform, in: textView, attemptsLeft: attemptsLeft - 1)
                }
                return
            }
            let source = currentSource(of: textView)
            guard let blockRange = renderedBlocks.rangeOfBlock(withKey: key, editedBy: editor, in: blockEntries, source: source),
                  let replacement = transform(source.substring(with: blockRange)) else { return }
            replaceText(with: source.replacingCharacters(in: blockRange, with: replacement), in: textView)
        }

        /// Gives the note's text the keyboard with the caret on the line before or after a
        /// rendered block, as an arrow out of a table's edge does; an empty line is added first
        /// where the block starts or ends the note.
        func placeCaret(besideBlockWithKey key: LivePreviewBlockKey, editedBy editor: ObjectIdentifier, side: RenderedBlockSide, in textView: UITextView) {
            let source = currentSource(of: textView)
            guard let blockRange = renderedBlocks.rangeOfBlock(withKey: key, editedBy: editor, in: blockEntries, source: source) else { return }
            let placement = RenderedBlockCaretPlacement(beside: blockRange, side: side, in: source)
            if let lineBreakLocation = placement.lineBreakLocation {
                replaceText(with: source.replacingCharacters(in: NSRange(location: lineBreakLocation, length: 0), with: placement.lineBreak), in: textView)
            }
            // The note's view takes the keyboard only after a touch or when asked: an arrow key is neither.
            if let markdownTextView = textView as? MarkdownTextView { markdownTextView.beginEditing() } else { textView.becomeFirstResponder() }
            textView.selectedRange = NSRange(location: placement.caretLocation, length: 0)
            textViewDidChangeSelection(textView)
        }

        /// When rendered blocks settle their heights after TextKit laid out the viewport, the
        /// text below them moves down and the laid-out part can end above the bottom of the
        /// view. After a jump, UIKit lays the viewport out for the new offset only after this
        /// pass, which found the lines laid out for the old one: they start below the top of
        /// the view, and the blocks above them (a base just under the heading jumped to) were
        /// never placed. Lines in such a gap have no rendered blocks or fold chevrons until
        /// the next scroll, so the viewport is laid out once more then.
        func layOutViewportAgainIfShort(in textView: MarkdownTextView) {
            guard let textLayoutManager = textView.textLayoutManager,
                  let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange else { return }
            var laidOutTop = CGFloat.greatestFiniteMagnitude
            var laidOutBottom: CGFloat = 0
            textLayoutManager.enumerateTextLayoutFragments(from: viewportRange.location, options: []) { fragment in
                laidOutTop = min(laidOutTop, fragment.layoutFragmentFrame.minY)
                laidOutBottom = max(laidOutBottom, fragment.layoutFragmentFrame.maxY)
                return fragment.rangeInElement.location.compare(viewportRange.endLocation) == .orderedAscending
            }
            let visibleTop = textView.contentOffset.y - textView.textContainerInset.top
            let documentRange = textLayoutManager.documentRange
            guard laidOutBottom > 0,
                  ViewportLayoutCoverage.leavesVisibleTextUncovered(
                      laidOutTop: laidOutTop, laidOutBottom: laidOutBottom, visibleTop: visibleTop, visibleBottom: visibleTop + textView.bounds.height,
                      startsAtDocumentStart: viewportRange.location.compare(documentRange.location) != .orderedDescending,
                      endsAtDocumentEnd: viewportRange.endLocation.compare(documentRange.endLocation) != .orderedAscending) else { return }
            // A shortfall within the moment after the last one is looked at again when that moment
            // ends: a page scrolled to in the meantime, as by a jump or a scroll set in code, kept the
            // viewport of the page before, and its blocks below that viewport stayed blank until the
            // next scroll (Docs/Editor-scrolling-todo.md, the release pass's blank pictures).
            guard !isViewportRelayoutPending else {
                hasShortfallWhileRelayoutPending = true
                return
            }
            isViewportRelayoutPending = true
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
                self.placeWidgetsAgain(in: textView)
                // Another shortfall is allowed only after a moment, so a note whose end is
                // above the bottom of the view cannot loop.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak textView] in
                    self.isViewportRelayoutPending = false
                    guard self.hasShortfallWhileRelayoutPending else { return }
                    self.hasShortfallWhileRelayoutPending = false
                    textView?.setNeedsLayout()
                }
            }
        }

        // MARK: Folding

        /// Applies the session's folds: restyles the sections whose fold changed, and moves the
        /// cursor out of what is hidden. Restyling the whole note, for many folds at once,
        /// re-estimates TextKit's layout, so the view goes back to the line it showed.
        func applyFolds(in textView: UITextView) {
            if !textState.cachesDescribeOldText, let changedSections = foldTracking.sectionsChangingFold(
                to: session.foldedKeys, blockRanges: textState.blockEntries.map(\.range)) {
                appliedFoldedKeys = session.foldedKeys
                for section in changedSections { restyle(section, in: textView) }
            } else {
                restyleEverythingHoldingTopLine(in: textView)
            }
            if let target = locationOutsideFolds(for: textView.selectedRange, in: textView) {
                textView.selectedRange = NSRange(location: target, length: 0)
            }
            placeWidgetsAgain(in: textView)
            if let markdownTextView = textView as? MarkdownTextView { positionFoldButtons(in: markdownTextView) }
        }

        /// Restyles the whole note and returns to the line at the top of the view.
        private func restyleEverythingHoldingTopLine(in textView: UITextView) {
            let heldLine = lineKeptAtTop() ?? topLine(of: textView)
            restyleEverything(in: textView)
            guard let heldLine, pendingJump == nil else { return }
            pendingJump = .topOfCharacter(heldLine.location, distanceIntoLine: heldLine.distanceIntoLine)
            performPendingJumpIfReady(in: textView)
        }

        /// The time a jump's pin is measured in.
        private var currentUptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

        /// The line a jump is keeping at the top, while it does. The blocks above can have moved
        /// the text since a layout pass last put the line back, so the line the offset falls on
        /// is not the person's place then, and holding it would keep the wrong line for good.
        private func lineKeptAtTop() -> (location: Int, distanceIntoLine: CGFloat)? {
            guard var pinnedHeading else { return nil }
            let isBlockAboveAwaitingHeight = renderedBlocks.hasPlacedBlockAwaitingHeight(before: pinnedHeading.location, in: blockEntries)
            guard pinnedHeading.holds(atUptime: currentUptime, isBlockAboveAwaitingHeight: isBlockAboveAwaitingHeight) else { return nil }
            return (pinnedHeading.location, pinnedHeading.distanceIntoLine)
        }

        func toggleFold(_ key: String, in textView: UITextView) {
            slideFold(foldTracking.regions.first { region in region.key == key }, in: textView) {
                if session.foldedKeys.contains(key) { session.foldedKeys.remove(key) } else { session.foldedKeys.insert(key) }
                applyFolds(in: textView)
            }
        }

        private func toggleFoldAtCursor(in textView: UITextView) {
            let location = textView.selectedRange.location
            let region = NoteFolding.region(atLine: location, in: foldTracking.regions, text: currentSource(of: textView))
            slideFold(region, in: textView) {
                if session.toggleFold(atLine: location) { applyFolds(in: textView) }
            }
        }

        /// Makes a fold of one section with what follows its line sliding to its new place (`FoldSlide`).
        private func slideFold(_ region: FoldableRegion?, in textView: UITextView, change: () -> Void) {
            guard let region else { return change() }
            foldSlide.run(headerLocation: region.headerRange.location, followingLocation: region.endLocation,
                          isFolding: !session.foldedKeys.contains(region.key), in: textView,
                          pageColor: environment?.theme?.background ?? .systemBackground, change: change)
        }

        /// A folded heading or list item whose line was edited has a new key; see `EditorFoldTracking`.
        private func carryFoldsAcrossEdit(in textView: UITextView) -> Bool {
            let carried = foldTracking.carryFoldsAcrossEdit(textLength: textView.textStorage.length, foldedKeys: session.foldedKeys)
            if carried.foldedKeys != session.foldedKeys { session.foldedKeys = carried.foldedKeys }
            return carried.changed
        }

        /// Unfolds the sections that hide `location`, before a jump shows it.
        private func unfoldSections(hiding location: Int, in textView: UITextView) {
            let hiding = NoteFolding.regions(hiding: location, in: foldedRegions)
            guard !hiding.isEmpty else { return }
            session.foldedKeys.subtract(hiding.map(\.key))
            applyFolds(in: textView)
        }

        /// Where a cursor that landed in a folded section goes instead.
        private func locationOutsideFolds(for selection: NSRange, in textView: UITextView) -> Int? {
            foldTracking.locationOutsideFolds(for: selection, movedFrom: lastSelectionLocation, textLength: textView.textStorage.length,
                                              foldedKeys: session.foldedKeys)
        }

        /// Places a chevron beside each heading and list item that folds, and "…" after a
        /// folded one, for the lines TextKit has laid out on screen.
        func positionFoldButtons(in textView: MarkdownTextView) {
            // Mid-edit, the regions describe the text before it; the buttons stay until it settles.
            guard !textState.cachesDescribeOldText else { return }
            foldButtons.place(regionsByStart: foldTracking.regionsByStart(foldedKeys: session.foldedKeys), foldedKeys: session.foldedKeys,
                              source: currentSource(of: textView), in: textView)
        }

        /// What a tap on a fold button and a long press on a chevron do.
        private func connectFoldButtons(of textView: UITextView) {
            foldButtons.toggle = { [weak self, weak textView] key in
                guard let self, let textView else { return }
                toggleFold(key, in: textView)
            }
            foldButtons.didMakeChevron = { [weak self] chevron in _ = self?.blockHandles.watchPresses(on: chevron) }
        }

        func removeAllWidgets() {
            lookahead.stop()
            renderedBlocks.removeAllViews()
        }

        func releaseRenderedViews() {
            // Only while hidden: a shown editor's blocks are on screen.
            guard textView?.window == nil else { return }
            removeAllWidgets()
        }

        // MARK: Drawn replacements

        nonisolated func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation,
                                           in textElement: NSTextElement) -> NSTextLayoutFragment {
            ConcealedReplacementLayoutFragment(textElement: textElement, countedIn: paragraphsBelowTheScreen)
        }

        // MARK: Links, tasks, and headings

        /// Pinching the note changes the vault's font size while quick adjustment is on.
        func installQuickFontSizePinch(on textView: UITextView) {
            let recognizer = QuickFontSizePinchRecognizer()
            recognizer.adjustment = actions.quickFontSize
            textView.addGestureRecognizer(recognizer)
            quickFontSizePinch = recognizer
        }

        /// The note's own touches: a tap on a link, a checkbox or beside photos, and the block handles' long
        /// press in the margin (`TouchBlockHandles`).
        func installTouchRecognizers(on textView: UITextView) {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            recognizer.delegate = self
            textView.addGestureRecognizer(recognizer)
            connectBlockHandles(of: textView)
            connectFoldButtons(of: textView)
            textView.accessibilityCustomRotors = NoteAccessibilityRotors.rotors(for: textView)
            if SettingsDevice.current == .phone, phoneLinkMenu == nil {
                phoneLinkMenu = PhoneLinkMenu(textView: textView, link: { [weak self, weak textView] point in
                    guard let self, let textView, case .note(let target, let isWiki)? = link(at: point, in: textView) else { return nil }
                    return (target, isWiki)
                }, otherSideTitle: { [weak self] in self?.actions.otherSideTitle() ?? "" },
                   open: { [weak self] target, isWiki, placement in self?.followLink(target, isWiki, placement: placement) })
            }
            if SettingsDevice.current == .pad, linkContextMenu == nil {
                linkContextMenu = LinkContextMenu(textView: textView, link: { [weak self, weak textView] point in
                    guard let self, let textView else { return nil }
                    return noteLinkPressed(at: point, in: textView)
                }, open: { [weak self] target, isWiki, placement in self?.followLink(target, isWiki, placement: placement) },
                   otherSideTitle: { [weak self] in self?.actions.otherSideTitle() ?? "" },
                   preview: { [weak self] pressed in self?.linkMenuPreview(for: pressed) })
            }
        }

        /// Follows a link of the note in the current tab, or where `placement` says.
        private func followLink(_ target: String, _ isWiki: Bool, placement: TabPlacement) {
            if placement == .currentTab { follow(target, isWiki) } else { actions.followLinkElsewhere?(target, isWiki, placement) }
        }

        /// The link to a note that a tap at `point` follows, with where it is written, for its long-press menu.
        private func noteLinkPressed(at point: CGPoint, in textView: UITextView) -> PressedNoteLink? {
            guard case .note? = link(at: point, in: textView), let position = textView.closestPosition(to: point) else { return nil }
            let characterIndex = textView.offset(from: textView.beginningOfDocument, to: position)
            let source = currentSource(of: textView)
            for candidate in [characterIndex, characterIndex - 1] {
                if let found = EditorLinkUnderPointer.link(at: candidate, in: source) {
                    return PressedNoteLink(target: found.target, isWiki: found.isWiki, range: found.range)
                }
            }
            return nil
        }

        /// The note's preview above a link's menu, read as Page Preview's cards read; none while Page Preview is off.
        private func linkMenuPreview(for pressed: PressedNoteLink) -> UIViewController? {
            guard let reading = linkPreviews.model?.currentReading else { return nil }
            let request = LinkPreviewRequest(target: pressed.target, isWiki: pressed.isWiki, sourceNote: session.path, anchor: .zero,
                                             trigger: .press, source: .editor)
            return LinkMenuPreview.controller(for: request, reading: reading)
        }

        /// While Page Preview is on, the pointer of a trackpad or mouse, or Apple Pencil
        /// hovering, resting on a link shows its card, and a long press on a link whose
        /// markup is hidden (one a tap follows) shows it at once. Nothing is installed before.
        func watchPointerForLinks(in textView: MarkdownTextView) {
            if linkPreviews.isWatchingPointer, linkHoverRecognizer == nil {
                let hoverRecognizer = UIHoverGestureRecognizer(target: self, action: #selector(handleLinkHover(_:)))
                textView.addGestureRecognizer(hoverRecognizer)
                linkHoverRecognizer = hoverRecognizer
                // The iPad's long press on a link shows the preview above a menu instead (`LinkContextMenu`).
                if SettingsDevice.current != .pad {
                    let pressRecognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLinkPress(_:)))
                    pressRecognizer.delegate = self
                    textView.addGestureRecognizer(pressRecognizer)
                    linkPressRecognizer = pressRecognizer
                }
            }
            linkHoverRecognizer?.isEnabled = linkPreviews.isWatchingPointer
            linkPressRecognizer?.isEnabled = linkPreviews.isWatchingPointer
        }

        @objc private func handleLinkHover(_ recognizer: UIHoverGestureRecognizer) {
            guard let textView = recognizer.view as? MarkdownTextView else { return }
            switch recognizer.state {
            case .began, .changed: linkPreviews.pointerMoved(to: recognizer.location(in: nil), over: textView)
            case .ended, .cancelled, .failed: linkPreviews.pointerLeft()
            case .possible, .recognized: break
            @unknown default: break
            }
            linkHintWatcher.hoverMoved(recognizer, overLinkAt: linkPreviews.hoveredLinkAnchor, isCardShown: linkPreviews.isCardShown, in: textView.window)
        }

        @objc private func handleLinkPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let textView = recognizer.view as? MarkdownTextView else { return }
            _ = linkPreviews.press(at: recognizer.location(in: nil), in: textView)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let textView = gestureRecognizer.view as? UITextView else { return false }
            let point = gestureRecognizer.location(in: textView)
            if gestureRecognizer === linkPressRecognizer { return link(at: point, in: textView) != nil }
            // A finger's tap a little outside a checkbox or a link reaches it too (`PhoneTapTargets`, `TapReach`).
            return (taskCheckboxRange(at: point, in: textView) ?? nearbyTaskCheckboxRange(at: point, in: textView)) != nil
                || (link(at: point, in: textView) ?? nearbyLink(at: point, in: textView)) != nil
                || placeOfTapBesideHeldPictures(at: point, in: textView) != nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        /// The touch arrives before the recognizer decides to begin, which judges the tap by what touched.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            tapInput.record(touch)
            return true
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let textView = recognizer.view as? UITextView else { return }
            let point = recognizer.location(in: textView)
            if let place = placeOfTapBesideHeldPictures(at: point, in: textView) {
                stand(at: place, of: textView)
            } else if let checkboxRange = taskCheckboxRange(at: point, in: textView) ?? nearbyTaskCheckboxRange(at: point, in: textView) {
                // Measured before the edit, which lays the line out again, unless the edit moved the line.
                var drawnCheckbox = drawnRect(of: checkboxRange, in: textView).map(PhoneTapTargets.drawnCheckbox(inMarkup:))
                let toggledRange = toggleTask(checkboxRange, in: textView)
                if toggledRange != checkboxRange, let moved = drawnRect(of: toggledRange, in: textView) {
                    drawnCheckbox = PhoneTapTargets.drawnCheckbox(inMarkup: moved)
                }
                taskHaptics(for: textView).play(.commit, at: point)
                if let drawnCheckbox { TaskTickAnimation.play(in: textView, over: drawnCheckbox) }
            } else if let link = link(at: point, in: textView) ?? nearbyLink(at: point, in: textView) {
                switch link {
                case .note(let target, let isWiki):
                    // ⌘ opens the link in a new tab, ⌥⌘ beside the note and ⇧⌥⌘ in a new window, as in Obsidian.
                    let modifierFlags = recognizer.modifierFlags
                    if modifierFlags.contains(.command), let followLinkElsewhere = actions.followLinkElsewhere {
                        followLinkElsewhere(target, isWiki, TabPlacement.forLink(command: true, option: modifierFlags.contains(.alternate),
                                                                                 shift: modifierFlags.contains(.shift)))
                    } else {
                        follow(target, isWiki)
                    }
                case .web(let location):
                    UIApplication.shared.open(location)
                }
            }
        }

        /// The `[ ]` or `[x]` under the finger on a line whose checkbox is drawn.
        /// A finger's tap beside the box reaches it through `nearbyTaskCheckboxRange`, the one rule for the larger area.
        private func taskCheckboxRange(at point: CGPoint, in textView: UITextView) -> NSRange? {
            guard isLivePreview, canStyle(textView), let position = textView.closestPosition(to: point) else { return nil }
            let characterIndex = textView.offset(from: textView.beginningOfDocument, to: position)
            let source = currentSource(of: textView)
            guard characterIndex <= source.length else { return nil }
            // The selection's lines show `[ ]` as written, and a tap there places the cursor.
            let lineRange = source.lineRange(for: NSRange(location: characterIndex, length: 0))
            if let revealedMarkup, revealedMarkup.showsLineMarker(at: lineRange.location) { return nil }
            return LivePreviewTapTargets.taskCheckboxRange(at: characterIndex, in: source)
        }

        /// For a finger, a checkbox whose tap area (`PhoneTapTargets.checkboxArea`, 44 points tall) holds a tap that landed
        /// beside it: on its hidden list mark, in the margin before it, or between two tasks. The area is measured around the
        /// box, so a tap in a nested task's indentation outside it places the cursor.
        private func nearbyTaskCheckboxRange(at point: CGPoint, in textView: UITextView) -> NSRange? {
            guard tapInput.usesFingertipAreas, isLivePreview, canStyle(textView) else { return nil }
            let source = currentSource(of: textView)
            for probe in [point] + PhoneTapTargets.neighbouringPoints(of: point) {
                guard let position = textView.closestPosition(to: probe) else { continue }
                let characterIndex = textView.offset(from: textView.beginningOfDocument, to: position)
                guard characterIndex <= source.length else { continue }
                let lineStart = source.lineRange(for: NSRange(location: characterIndex, length: 0)).location
                if let revealedMarkup, revealedMarkup.showsLineMarker(at: lineStart) { continue }
                // The box is drawn over its `[ ]`, which may take no width of its own (`drawnCheckbox` then makes it a square).
                guard let marker = LivePreviewTapTargets.taskMarker(onLineOf: characterIndex, in: source),
                      let markup = drawnRect(of: marker, in: textView),
                      PhoneTapTargets.isOnCheckbox(point, drawnInMarkup: markup) else { continue }
                return marker
            }
            return nil
        }

        /// For a finger, a link that a tap missed by a few points to either side (`PhoneTapTargets.linkSideReach`).
        private func nearbyLink(at point: CGPoint, in textView: UITextView) -> LinkInText? {
            guard tapInput.usesFingertipAreas, isLivePreview else { return nil }
            for offset in [-PhoneTapTargets.linkSideReach, PhoneTapTargets.linkSideReach] {
                if let link = link(at: CGPoint(x: point.x + offset, y: point.y), in: textView) { return link }
            }
            return nil
        }

        /// Where characters of the note are drawn, in the text view's coordinates.
        private func drawnRect(of range: NSRange, in textView: UITextView) -> CGRect? {
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length), let textRange = textView.textRange(from: start, to: end) else { return nil }
            let rect = textView.firstRect(for: textRange)
            return rect.isNull || rect.isInfinite || rect.height <= 0 ? nil : rect
        }

        /// The haptics of a tap that ticks a task, made for the text view the first time.
        private func taskHaptics(for textView: UITextView) -> HapticPlayer {
            if let taskHapticPlayer { return taskHapticPlayer }
            let player = HapticPlayer(view: textView, currentSeconds: { [weak self] in self?.currentUptime ?? 0 })
            taskHapticPlayer = player
            return player
        }

        /// Checks or unchecks a task through the text view, so the change can be undone.
        /// - Returns: Where the checkbox is afterwards: further down once a repeating task's next occurrence is above it.
        private func toggleTask(_ checkboxRange: NSRange, in textView: UITextView) -> NSRange {
            let source = currentSource(of: textView)
            let stateRange = NSRange(location: checkboxRange.location + 1, length: 1)
            guard NSMaxRange(stateRange) <= source.length else { return checkboxRange }
            let isChecked = source.substring(with: stateRange) != " "
            let edit = MarkdownTextEdit(range: stateRange, replacement: isChecked ? " " : "x", selectionAfter: textView.selectedRange)
                .addingNextOccurrences(in: source)
            makeCommandEdit { makeEdit(edit, in: textView) }
            return checkboxRange.shifted(by: (edit.replacement as NSString).length - edit.range.length)
        }

        /// A link under the finger whose markup is concealed, as in Obsidian's Live
        /// Preview, where a tap on a link follows it instead of placing the cursor.
        private func link(at point: CGPoint, in textView: UITextView) -> LinkInText? {
            guard isLivePreview, let position = textView.closestPosition(to: point) else { return nil }
            return link(atCharacter: textView.offset(from: textView.beginningOfDocument, to: position), in: textView, skipsShownMarkup: true)
        }

        /// The link around a character. Taps skip a link whose markup is showing, which is
        /// being edited; the keyboard's link commands do not. A link written in code or
        /// math is text.
        func link(atCharacter characterIndex: Int, in textView: UITextView, skipsShownMarkup: Bool) -> LinkInText? {
            let source = currentSource(of: textView)
            guard characterIndex <= source.length, source.length > 0 else { return nil }
            if skipsShownMarkup {
                guard characterIndex < source.length else { return nil }
                if let revealedMarkup, canStyle(textView),
                   LivePreviewTapTargets.isInsideLinkShowingItsMarkup(characterIndex, in: source, revealedMarkup: revealedMarkup) { return nil }
            }
            let lineRange = source.lineRange(for: NSRange(location: characterIndex, length: 0))
            guard let link = LinkLocator.link(in: source.substring(with: lineRange), at: characterIndex - lineRange.location, includesEnd: !skipsShownMarkup),
                  !LivePreviewTapTargets.isInsideCode(characterIndex, in: source) else { return nil }
            return link
        }

        // MARK: Jumps

        /// Runs the pending jump from the next turn of the run loop once a layout pass finds
        /// the view in a window with a width. Layout passes do not scroll from inside themselves.
        func schedulePendingJumpIfReady(in textView: MarkdownTextView) {
            guard pendingJump != nil, !isPendingJumpScheduled, textView.window != nil, textView.bounds.width > 0 else { return }
            isPendingJumpScheduled = true
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self else { return }
                self.isPendingJumpScheduled = false
                guard let textView else { return }
                self.performPendingJumpIfReady(in: textView)
            }
        }

        /// Makes the pending jump when the view is in a window and has a width; otherwise it
        /// waits for a layout pass that finds both.
        func performPendingJumpIfReady(in textView: UITextView) {
            defer { tellNoteTextIsPlaced(in: textView) }
            guard let jump = pendingJump, textView.window != nil, textView.bounds.width > 0 else { return }
            pendingJump = nil
            let glides = glidesPendingJump
            glidesPendingJump = false
            switch jump {
            case .heading(let anchor, let occurrence):
                // The person went to another place to read it: the keyboard would cover half of it, at the old cursor.
                keyboardReturn.forget()
                scroll(to: anchor, occurrence: occurrence, in: textView, glides: glides)
            case .textRange(let range):
                keyboardReturn.forget()
                reveal(range, in: textView, glides: glides)
            case .topOfCharacter(let characterLocation, let distanceIntoLine):
                scrollToTop(of: min(characterLocation, textView.textStorage.length), distanceIntoLine: distanceIntoLine, in: textView)
            case .keepingShownText(let snapshot, let granularity):
                (textView as? MarkdownTextView)?.roomAddedForShownText = 0
                // Another switch, held for its own second, also when it shows the same text as the one before.
                shownTextHold = nil
                keepShownText(snapshot, granularity, in: textView)
            }
        }

        /// Brings a heading to the top of the view, as Obsidian's outline does. The cursor
        /// moves there only while editing, so a jump never raises the keyboard.
        /// - Parameter occurrence: Which of the headings with this anchor, from zero, for
        ///   notes where several headings read the same.
        func scroll(to anchor: String, occurrence: Int = 0, in textView: UITextView, glides: Bool = false) {
            guard let lineLocation = HeadingLocator.lineLocation(ofHeadingWithAnchor: anchor, occurrence: occurrence, in: currentSource(of: textView)) else { return }
            unfoldSections(hiding: lineLocation, in: textView)
            // Placing the cursor can scroll to it at once; a glide starts from where the note was.
            let startOffset = glides ? textView.contentOffset.y : nil
            if textView.isFirstResponder { textView.selectedRange = NSRange(location: lineLocation, length: 0) }
            scrollToTop(of: lineLocation, in: textView, glidingFrom: startOffset)
        }

        /// Shows a range, such as a search match or a linked block, near the top and marks it
        /// briefly. The mark is drawn by Graphite: the system's find highlight asserts when
        /// the text view is not yet in a window, as happens right after a note opens.
        func reveal(_ range: NSRange, in textView: UITextView, glides: Bool = false) {
            let source = currentSource(of: textView)
            guard NSMaxRange(range) <= source.length else { return }
            unfoldSections(hiding: range.location, in: textView)
            let startOffset = glides ? textView.contentOffset.y : nil
            if textView.isFirstResponder { textView.selectedRange = NSRange(location: range.location, length: 0) }
            scrollToTop(of: source.lineRange(for: NSRange(location: range.location, length: 0)).location, in: textView,
                        glidingFrom: startOffset)
            // On the next turn, once the viewport is laid out where the jump went; the mark then follows the text while the
            // blocks above it settle.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.window != nil, NSMaxRange(range) <= textView.textStorage.length else { return }
                textView.layoutIfNeeded()
                jumpHighlight?.remove()
                let accent = UIColor.graphiteAccent(hex: configuration.accentHex) ?? .tintColor
                jumpHighlight = JumpHighlight(range: range, in: textView, color: accent.withAlphaComponent(0.28))
            }
        }

        /// Corrects the offset while the blocks above a heading that was jumped to take their
        /// measured heights, as long as `HeadingJumpPin` holds: while a block above has not
        /// reported its height (a base loading its rows), and for a moment after the heading
        /// last moved or such a block reported. A heading near the end of the note stops where the note ends, as the
        /// jump itself does.
        private func keepPinnedHeadingAtTop(in textView: UITextView) {
            // A glide is on its way to the line; it is put right once it arrives.
            guard var pinnedHeading, !headingGlide.isUnderWay(atUptime: currentUptime) else { return }
            let uptime = currentUptime
            let isBlockAboveAwaitingHeight = renderedBlocks.hasPlacedBlockAwaitingHeight(before: pinnedHeading.location, in: blockEntries)
            let holds = pinnedHeading.holds(atUptime: uptime, isBlockAboveAwaitingHeight: isBlockAboveAwaitingHeight)
            self.pinnedHeading = holds ? pinnedHeading : nil
            guard holds else { return }
            guard let textLayoutManager = textView.textLayoutManager,
                  let contentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
                  let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: pinnedHeading.location),
                  var fragment = textLayoutManager.textLayoutFragment(for: location) else { return }
            // A heading's fragment that a restyle replaced has no frame until TextKit lays it
            // out again, which it does only within the viewport. A block above that grew can
            // leave the heading above the viewport, where no later pass would, so the text up
            // to and including the heading is laid out here, as the jump does.
            if fragment.state != .layoutAvailable {
                guard let throughHeading = NSTextRange(location: contentStorage.documentRange.location, end: fragment.rangeInElement.endLocation) else { return }
                textLayoutManager.ensureLayout(for: throughHeading)
                guard let laidOutFragment = textLayoutManager.textLayoutFragment(for: location), laidOutFragment.state == .layoutAvailable else { return }
                fragment = laidOutFragment
            }
            let targetOffset = EditorTopLineOffset.offset(showingLineAt: fragment.layoutFragmentFrame.minY, characterLocation: pinnedHeading.location,
                                                          distanceIntoLine: pinnedHeading.distanceIntoLine, textTopInset: textView.textContainerInset.top,
                                                          coveredTop: textView.adjustedContentInset.top)
            let clampedOffset = min(max(-textView.adjustedContentInset.top, targetOffset), maximumContentOffset(of: textView, layoutManager: textLayoutManager))
            if abs(textView.contentOffset.y - clampedOffset) > 1 {
                textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: clampedOffset), animated: false)
                self.pinnedHeading?.recordMove(atUptime: uptime)
            }
        }

        /// The largest vertical offset that still ends at the note's end. The content size
        /// can lag behind a layout just forced, so the layout's own height bounds it too.
        func maximumContentOffset(of textView: UITextView, layoutManager textLayoutManager: NSTextLayoutManager) -> CGFloat {
            let contentHeight = max(textView.contentSize.height,
                                    textLayoutManager.usageBoundsForTextContainer.maxY + textView.textContainerInset.top + textView.textContainerInset.bottom)
            return max(-textView.adjustedContentInset.top, contentHeight - textView.bounds.height + textView.adjustedContentInset.bottom)
        }

        /// Remembers the character at the top of the view in the session.
        func recordScrollLocation(of textView: UITextView) {
            guard textView.contentOffset.y > -textView.adjustedContentInset.top + 1 else {
                session.savedScrollLocation = nil
                return
            }
            guard let location = topCharacter(of: textView) else { return }
            session.savedScrollLocation = location
        }

        /// The first character of the line at the top of the view; nil at the note's top,
        /// which needs no return to, and while the view is not on screen.
        func topCharacter(of textView: UITextView) -> Int? {
            topLine(of: textView)?.location
        }

        /// `scrollToTop` puts a line 12 points below the top, but the scroll view rounds its offset to
        /// whole pixels and a pin leaves a point or less uncorrected, which would put the probe in the
        /// line above: each return to the line would then land a line higher. As on the Mac.
        private static let scrollAlignmentAllowance: CGFloat = 1.5

        /// The line at the top of the view, and how far past where `scrollToTop` puts it the view is
        /// scrolled. Properties taller than the window are one line of the text with their space in
        /// it, so this is the place within them; going back to the line alone went to their start.
        private func topLine(of textView: UITextView) -> (location: Int, distanceIntoLine: CGFloat)? {
            // The view's top is the line under the navigation bar where the phone's text runs under it.
            let visibleTop = textView.contentOffset.y + textView.adjustedContentInset.top
            let probeY = visibleTop + 12 + Self.scrollAlignmentAllowance - textView.textContainerInset.top
            guard textView.window != nil, textView.contentOffset.y > -textView.adjustedContentInset.top + 1, let textLayoutManager = textView.textLayoutManager,
                  let fragment = textLayoutManager.textLayoutFragment(for: CGPoint(x: 0, y: probeY)),
                  let manager = textLayoutManager.textContentManager else { return nil }
            let location = manager.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location)
            let distance = visibleTop - (fragment.layoutFragmentFrame.minY + textView.textContainerInset.top - 12)
            return (location, distance > Self.scrollAlignmentAllowance ? distance : 0)
        }

        func scrollToTop(of characterLocation: Int, distanceIntoLine: CGFloat = 0, in textView: UITextView, glidingFrom startOffset: CGFloat? = nil) {
            pinnedHeading = HeadingJumpPin(location: characterLocation, pinnedAtUptime: currentUptime, distanceIntoLine: distanceIntoLine)
            topLineSinceWidthChange = nil
            guard let textLayoutManager = textView.textLayoutManager,
                  let contentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
                  let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: characterLocation),
                  let precedingRange = NSTextRange(location: contentStorage.documentRange.location, end: location) else { return }
            // Positions before the heading must be real, not estimated, for the jump to land.
            textLayoutManager.ensureLayout(for: precedingRange)
            guard let fragment = textLayoutManager.textLayoutFragment(for: location) else { return }
            let targetOffset = EditorTopLineOffset.offset(showingLineAt: fragment.layoutFragmentFrame.minY, characterLocation: characterLocation,
                                                          distanceIntoLine: distanceIntoLine, textTopInset: textView.textContainerInset.top,
                                                          coveredTop: textView.adjustedContentInset.top)
            let maximumOffset = maximumContentOffset(of: textView, layoutManager: textLayoutManager)
            let target = CGPoint(x: textView.contentOffset.x, y: min(max(-textView.adjustedContentInset.top, targetOffset), maximumOffset))
            if let startOffset, !GraphiteMotion.isReduced, abs(target.y - startOffset) > 1 {
                glide(textView, from: startOffset, to: target)
            } else {
                textView.setContentOffset(target, animated: false)
            }
            textView.setNeedsLayout()
        }

        /// The system's scroll animation lays out each frame's lines and places their rendered blocks as it goes, which
        /// one animation block to the target would not: TextKit would lay out only where it ends.
        private func glide(_ textView: UITextView, from startOffset: CGFloat, to target: CGPoint) {
            headingGlide.begin(atUptime: currentUptime)
            let approach = HeadingJumpGlide.approachOffset(from: startOffset, to: target.y, viewportHeight: textView.bounds.height)
            textView.setContentOffset(CGPoint(x: target.x, y: approach ?? startOffset), animated: false)
            textView.layoutIfNeeded()
            textView.setContentOffset(target, animated: true)
        }
    }
}
#endif

extension NativeMarkdownEditor {
    /// Shown when a pasted or dropped item's content cannot be read, so nothing is added.
    nonisolated static let unreadableItemMessage = "An item could not be read, so it was not added to the note."

    /// An edit that starts in the rendered properties' YAML and reaches its end, as a backspace
    /// at the start of the note's text does, would join their closing line to the text and
    /// turn the properties into text.
    static func cutsIntoRenderedProperties(_ range: NSRange, propertiesEnd: Int) -> Bool {
        range.location > 0 && range.location < propertiesEnd && NSMaxRange(range) >= propertiesEnd
    }
}
