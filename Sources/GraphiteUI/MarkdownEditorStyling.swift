/**
 * File: MarkdownEditorStyling.swift
 * ---------------------------------
 * Layer: UI
 * Description: The styling of a note as it is edited, shared by the iPad's and the Mac's editors.
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.28
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

/// The text view a note is edited in, as the shared styling sees it: UIKit's `UITextView`
/// on the iPad, AppKit's `NSTextView` on the Mac, both laid out by TextKit 2 over a text
/// storage.
@MainActor
protocol MarkdownStyledTextView: AnyObject, Sendable {
    /// TextKit 2's layout of the text.
    var textLayoutManager: NSTextLayoutManager? { get }
    /// The characters being edited, with their attributes.
    var styledTextStorage: NSTextStorage { get }
    /// The selection, in the text storage's UTF-16 units.
    var styledSelection: NSRange { get set }
    /// Whether an input method is composing text, which styling would disturb.
    var isComposingText: Bool { get }
    /// The width of the text column, which every rendered block's view takes.
    var renderedBlockColumnWidth: CGFloat { get }
    var typingAttributes: [NSAttributedString.Key: Any] { get set }
    /// Lays out the characters of `range`, which styling has just restyled. TextKit takes a
    /// restyled line's height for an estimate until it lays the line out again, and that
    /// estimate leaves out the space a hidden block's line reserves under it.
    func layOutRestyledText(in range: NSRange)
    /// The note's layout and what of it is on the screen; nil before the view has a size.
    var noteLayout: NoteLayoutOnScreen? { get }
    func scrollNote(by distance: CGFloat)
}

#if canImport(UIKit)
/// The system's text view the note's editor is made of.
typealias NoteTextView = UITextView

extension UITextView: MarkdownStyledTextView {
    var styledTextStorage: NSTextStorage { textStorage }
    var styledSelection: NSRange {
        get { selectedRange }
        set { selectedRange = newValue }
    }
    var isComposingText: Bool { markedTextRange != nil }
    var renderedBlockColumnWidth: CGFloat { (self as? MarkdownTextView)?.contentColumnWidth ?? bounds.width }
    /// Lays out the restyled lines above the text UIKit lays out for the screen, which it
    /// otherwise leaves estimated: a picture moved within a stack of pictures written one
    /// under another restyled the stack, the photo lines above the screen counted as no
    /// height, and the note jumped by two photos with its scroll offset unchanged. Lines on
    /// or below the screen are UIKit's to lay out.
    func layOutRestyledText(in range: NSRange) {
        guard range.length > 0, let textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let viewportStart = textLayoutManager.textViewportLayoutController.viewportRange?.location,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
              start.compare(viewportStart) == .orderedAscending,
              let end = contentManager.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end.compare(viewportStart) == .orderedAscending ? end : viewportStart)
        else { return }
        textLayoutManager.ensureLayout(for: textRange)
    }
}
#else
typealias NoteTextView = NSTextView

extension NSTextView: MarkdownStyledTextView {
    /// A TextKit 2 text view always has its content storage's text storage; an empty one
    /// stands in otherwise, which styling leaves alone.
    var styledTextStorage: NSTextStorage { textStorage ?? NSTextStorage() }
    var styledSelection: NSRange {
        get { selectedRange() }
        set { setSelectedRange(newValue) }
    }
    var isComposingText: Bool { hasMarkedText() }
    var renderedBlockColumnWidth: CGFloat {
        guard let textContainer else { return 0 }
        return textContainer.size.width - 2 * textContainer.lineFragmentPadding
    }
    /// AppKit scrolls the cursor into view inside the keystroke, after the editor's restyle:
    /// with the restyled lines left estimated, a picture's line above the cursor counted as
    /// no height, and the note jumped up and settled elsewhere at each character typed under
    /// a picture. The restyled lines are a few around the edit, which TextKit lays out for
    /// the next frame anyway.
    func layOutRestyledText(in range: NSRange) {
        guard range.length > 0, let textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
              let end = contentManager.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return }
        textLayoutManager.ensureLayout(for: textRange)
    }
}
#endif

/// The styling of a note's text as it is edited, the same in the iPad's and the Mac's
/// editors: the text it last styled and the edits since (`LivePreviewTextState`), so each
/// edit restyles only the lines it changed; the markup the selection reveals in Live
/// Preview; and the rendered blocks drawn over concealed source. Each editor says when to
/// style, from its text view's callbacks, and what follows a restyle (`didRestyle`).
@MainActor
final class MarkdownEditorStyling {
    var configuration: EditorConfiguration {
        didSet {
            guard configuration != oldValue else { return }
            cachedStyler = nil
            wrappedLineIndentation.follow(configuration)
        }
    }
    /// What Live Preview's rendered blocks read; nil in Source mode.
    var environment: LivePreviewEnvironment?
    /// Whether the selection reveals markup and rendered blocks' sources: always on the
    /// Mac, and on the iPad while the note is being edited. A cursor left at the top of a
    /// note only read must not turn its properties back into YAML.
    var revealsMarkupAtSelection = true
    /// When the properties show their YAML; see `PropertiesSourceVisibility`.
    var propertiesSource: PropertiesSourceVisibility
    /// The sections folded away, which hide their lines and blocks (the iPad's folds).
    var foldedRegions: () -> [FoldableRegion] = { [] }
    /// Runs after any restyle, so the editor places its rendered blocks again.
    var didRestyle: (any MarkdownStyledTextView) -> Void = { _ in }
    /// Runs after a restyle that reserved a height a block's view measured, which moved the text below the block: an
    /// editor that has just switched view keeps its text in place (`EditorShownTextHold`).
    var didReserveMeasuredHeights: (any MarkdownStyledTextView) -> Void = { _ in }

    /// The text last styled and the edits styling has not caught up with, and the rendered
    /// blocks found in it.
    let textState = LivePreviewTextState()
    /// The markup the styling shows as written; see `RevealedMarkup`.
    private(set) var revealedMarkup: RevealedMarkup?
    /// Scanner state at line starts of the text storage, so a restyle scans from the
    /// nearest line before it instead of the note's start.
    let blockContextCheckpoints = MarkdownBlockContextCheckpoints()
    let renderedBlocks: LivePreviewRenderedBlocks
    /// The shapes of the note's pictures, which their blocks reserve room by before their views show.
    let pictureShapes = LivePreviewPictureShapes()
    private let pictureLookahead = LivePreviewPictureLookahead()
    /// Counts the paragraphs TextKit holds, and has it forget those far below the screen, which each edit would move.
    let paragraphsBelowTheScreen = ParagraphsBelowTheScreen()
    /// Sets the lines a list item or a quote wraps onto under its text, as TextKit lays them out.
    let wrappedLineIndentation = WrappedLineIndentation()
    private var characterEditObserver: NSObjectProtocol?
    /// The text storage whose edits `characterEditObserver` hears, while it lives.
    private weak var observedTextStorage: NSTextStorage?

    init(configuration: EditorConfiguration, propertiesSource: PropertiesSourceVisibility, detachedViewsBudgetMegabytes: Int) {
        self.configuration = configuration
        self.propertiesSource = propertiesSource
        wrappedLineIndentation.follow(configuration)
        renderedBlocks = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: detachedViewsBudgetMegabytes)
        renderedBlocks.decodedPictureMegabytes = { [weak self] in self?.environment?.decodedMegabytes(ofPictureIn: $0) }
        renderedBlocks.pictureAspectRatio = { [pictureShapes] embed in pictureShapes.aspectRatio(of: embed) }
    }

    /// The notification center keeps a block's observer until it is removed, and it went on matching the freed text
    /// storage's address after the editor closed (HUNT-361).
    isolated deinit {
        stopObservingCharacterEdits()
    }

    /// Made once per configuration: it was made, its accent color parsed, on every use,
    /// several times for each keystroke and cursor move.
    private var styler: MarkdownTextStyler {
        var styler = cachedStyler ?? newStyler()
        cachedStyler = styler
        // They move with every edit, and most notes have none.
        styler.formulaDefinitions = textState.formulaDefinitions.known
        return styler
    }

    private func newStyler() -> MarkdownTextStyler {
        #if canImport(UIKit)
        MarkdownTextStyler(configuration: configuration, accentColor: UIColor.graphiteAccent(hex: configuration.accentHex) ?? .tintColor)
        #else
        MarkdownTextStyler(configuration: configuration, accentColor: NSColor.graphiteAccent(hex: configuration.accentHex) ?? .controlAccentColor)
        #endif
    }
    private var cachedStyler: MarkdownTextStyler?

    /// The attributes of plain text, for what is typed next.
    var baseAttributes: [NSAttributedString.Key: Any] { styler.baseAttributes }

    /// Whether Live Preview draws its blocks as views.
    var rendersBlocks: Bool { configuration.mode == .livePreview && environment != nil }
    /// Whether the frontmatter is rendered as properties; without the Properties view it
    /// stays styled source.
    var rendersProperties: Bool { rendersBlocks && environment?.updateProperties != nil }
    /// What decides which blocks are rendered; a change finds the blocks again.
    var renderedBlockPolicy: [String] {
        [String(rendersBlocks), String(rendersProperties), pluginCodeBlockLanguages.sorted().joined(separator: ",")]
    }
    /// Languages community plugins draw in Live Preview; none without the plugin runtime.
    private var pluginCodeBlockLanguages: Set<String> {
        environment?.pluginCodeBlocks == nil ? [] : environment?.pluginCodeBlockLanguages ?? []
    }

    // MARK: Character edits

    /// Follows every change to the characters, whichever path made it (typing, undo and
    /// redo, find and replace, insertions, setting the text), so the lines it changed are
    /// restyled and nothing is styled with ranges from the older text. The text storage
    /// reports a change before the text view's own callbacks run. `settle` runs on the next
    /// turn of the run loop for a change the text view did not report.
    func observeCharacterEdits(in textView: any MarkdownStyledTextView, settle: @escaping @MainActor @Sendable () -> Void) {
        stopObservingCharacterEdits()
        // The notification center matches `object` by its address, which a text storage made later can take once this one
        // is freed: PDFKit makes one for each annotation as it writes a PDF away from the main thread, and the assumption
        // of the main actor below stopped the app there (HUNT-361). Only the storage observed, while it lives, is heard: an
        // editor's storage is edited on the main thread, so an edit away from it is another storage's, and on the main
        // thread the storage is compared with the one observed, which `self` holds weakly.
        observedTextStorage = textView.styledTextStorage
        (textView.styledTextStorage.textStorageObserver as? NSTextContentStorage)?.delegate = wrappedLineIndentation
        characterEditObserver = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                                       object: textView.styledTextStorage, queue: nil) { [weak self, weak textView] notification in
            guard Thread.isMainThread, let textStorage = notification.object as? NSTextStorage,
                  textStorage.editedMask.contains(.editedCharacters) else { return }
            let edit = CharacterEdit(editedRange: textStorage.editedRange, changeInLength: textStorage.changeInLength)
            let editedTextStorage = ObjectIdentifier(textStorage)
            MainActor.assumeIsolated {
                // While the observed storage lives, no other object has its identifier.
                guard let observedTextStorage = self?.observedTextStorage, ObjectIdentifier(observedTextStorage) == editedTextStorage else { return }
                guard let self else { return }
                self.renderedBlocks.moveBlockEditedInItsView(through: edit, in: observedTextStorage.mutableString, blocksBefore: self.textState.blockEntries)
                guard let textView,
                      self.textState.recordCharacterEdit(edit, revealedRange: self.revealedMarkup?.shownLineRange) else { return }
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self, let textView, self.textState.cachesDescribeOldText, !textView.isComposingText else { return }
                    settle()
                }
            }
        }
    }

    func stopObservingCharacterEdits() {
        if let characterEditObserver { NotificationCenter.default.removeObserver(characterEditObserver) }
        characterEditObserver = nil
        observedTextStorage = nil
    }

    /// The text as an immutable snapshot: the one last styled while it is current, a fresh
    /// copy otherwise. The text storage's `string` bridges to its live backing store, which
    /// changes with the next edit, so the copy is made explicitly.
    func currentSource(of textView: any MarkdownStyledTextView) -> NSString {
        let textStorage = textView.styledTextStorage
        if !textState.cachesDescribeOldText, textState.source.length == textStorage.length { return textState.source }
        return NSString(string: textStorage.string)
    }

    /// Whether blocks and the revealed markup describe the text on screen, and no input
    /// method is composing, so the text can be styled or acted on.
    func canStyle(_ textView: any MarkdownStyledTextView) -> Bool {
        !textState.cachesDescribeOldText && !textView.isComposingText
    }

    // MARK: Styling

    /// How high the letters of a line of the note's ordinary text are, the room TextKit keeps above them in the note's last
    /// line, and how far the next line is below this one.
    var ordinaryLine: (textHeight: CGFloat, spacing: CGFloat, height: CGFloat) {
        let attributes = styler.typingAttributes
        guard let font = attributes[.font] as? PlatformFont else { return (0, 0, 0) }
        let textHeight = font.ascender - font.descender + font.leading
        let paragraphStyle = attributes[.paragraphStyle] as? NSParagraphStyle
        let spacing = paragraphStyle?.lineSpacing ?? 0
        return (textHeight, spacing, textHeight + spacing + (paragraphStyle?.paragraphSpacing ?? 0))
    }

    /// Takes in the text, finding its rendered blocks, or moving them past the edits since.
    /// - Parameter forcesBlockScan: Finds the blocks again, after a change in which are rendered.
    func updateTextState(of textView: any MarkdownStyledTextView, forcesBlockScan: Bool = false) {
        let rendersProperties = rendersProperties
        textState.update(source: currentSource(of: textView), findsBlocks: rendersBlocks, forcesBlockScan: forcesBlockScan,
                         pluginCodeBlockLanguages: pluginCodeBlockLanguages,
                         isRendered: { block in block.kind != .frontmatter || rendersProperties })
        renderedBlocks.forgetHeights(ofBlocksNotIn: textState.blockEntries)
    }

    /// Takes the markup the selection reveals now as the one styled.
    func revealMarkupAtSelection(of textView: any MarkdownStyledTextView) {
        revealedMarkup = markupRevealedBySelection(in: textView)
    }

    /// The markup the selection shows as written.
    private func markupRevealedBySelection(in textView: any MarkdownStyledTextView) -> RevealedMarkup? {
        guard revealsMarkupAtSelection else { return nil }
        let source = currentSource(of: textView)
        let selection = textView.styledSelection
        guard selection.location <= source.length else { return nil }
        return RevealedMarkup(selection: selection, in: source)
    }

    /// Styles the whole note, the waiting edit included, with the markup the selection reveals.
    func restyleEverything(in textView: any MarkdownStyledTextView) {
        // The pending edit is styled with the rest, so its blocks must describe the text.
        if textState.cachesDescribeOldText { updateTextState(of: textView) }
        readFormulaDefinitionsBeforeStylingEverything(in: textView)
        textState.discardUnstyledEdit()
        revealedMarkup = markupRevealedBySelection(in: textView)
        codeBlocksShowingFences = codeBlocksTouchedBySelection(in: textView)
        let textStorage = textView.styledTextStorage
        styler.applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: revealedMarkup,
                           concealedBlocks: concealedBlocks(in: textView, restyledRange: NSRange(location: 0, length: textStorage.length)),
                           foldedRegions: foldedRegions(), inlinePictures: inlinePictures(revealedBy: revealedMarkup, in: textView),
                           blockContextCheckpoints: blockContextCheckpoints)
        textView.typingAttributes = styler.typingAttributes
        didRestyle(textView)
    }

    /// Restyles the lines of `range`, with the line on each side and the blocks and folded
    /// sections they touch. The selection stays where it was. With `writesOnlyDifferences`, as after typing, text that
    /// keeps its styles is not touched (`StyledTextDraft`). Without `laysOutLines`, TextKit lays the lines out when it comes to them.
    func restyle(_ range: NSRange, in textView: any MarkdownStyledTextView, writesOnlyDifferences: Bool = false, laysOutLines: Bool = true) {
        let textStorage = textView.styledTextStorage
        guard textStorage.length > 0 else { return }
        let selection = textView.styledSelection
        let restyledRange = styler.applyStyles(to: textStorage, editedRange: range, restyleEverything: false, revealedMarkup: revealedMarkup,
                                               concealedBlocks: concealedBlocks(in: textView, restyledRange: MarkdownTextStyler.linesRestyled(for: range, in: textStorage.mutableString)),
                                               foldedRegions: foldedRegions(), inlinePictures: inlinePictures(revealedBy: revealedMarkup, in: textView),
                                               blockContextCheckpoints: blockContextCheckpoints, writesOnlyDifferences: writesOnlyDifferences)
        if laysOutLines { textView.layOutRestyledText(in: restyledRange) }
        // Set only when styling moved it: setting the selection costs UIKit tens of
        // milliseconds far down a long note.
        if textView.styledSelection != selection { textView.styledSelection = selection }
        textView.typingAttributes = typingAttributes(at: selection, in: textStorage)
        didRestyle(textView)
    }

    /// What the next typed letter has until its line is styled: what the letter before it on the line has, which the line's
    /// styling then leaves as it is; the styler's own attributes at a line's start, and after hidden or drawn markup.
    private func typingAttributes(at selection: NSRange, in textStorage: NSTextStorage) -> [NSAttributedString.Key: Any] {
        guard selection.length == 0, selection.location > 0, selection.location <= textStorage.length else { return styler.typingAttributes }
        let location = selection.location - 1
        let isLineBreak = Unicode.Scalar(textStorage.mutableString.character(at: location)).map { scalar in CharacterSet.newlines.contains(scalar) } ?? false
        return (isLineBreak ? nil : styler.typingAttributes(afterCharacterAt: location, in: textStorage)) ?? styler.typingAttributes
    }

    /// Restyles what the edits since the last styling changed, with the markup the selection
    /// reveals now, and the blocks whose height changed meanwhile. The text state must
    /// describe the text, and no input method compose.
    func restyleUnstyledEdit(in textView: any MarkdownStyledTextView) {
        guard textState.hasUnstyledEdit else { return }
        paragraphsBelowTheScreen.forgetIfMany(in: textView)
        revealedMarkup = markupRevealedBySelection(in: textView)
        guard let plan = textState.takeRestylePlan(revealedRange: revealedMarkup?.shownLineRange) else { return }
        switch plan {
        case .everything: restyleEverything(in: textView)
        case .ranges(let ranges):
            for range in ranges { restyle(range, in: textView, writesOnlyDifferences: true) }
            restyleCodeBlockFencesChangingVisibility(in: textView)
            restyleFormulasOfChangedDefinitions(in: textView)
        }
        restyleBlocksAwaitingRestyle(in: textView)
    }

    /// Restyles the markup that starts or stops showing as the selection moves: the markers
    /// of the inline elements it reaches and leaves, the markers of the lines it moves
    /// between, and the rendered blocks the cursor enters or leaves. Returns whether any
    /// text was restyled. Mid-edit, the new selection arrives before the new text; the edit
    /// restyles the revealed markup once it settles.
    @discardableResult
    func restyleRevealedMarkup(in textView: any MarkdownStyledTextView) -> Bool {
        guard configuration.mode == .livePreview, canStyle(textView), !textState.hasUnstyledEdit else { return false }
        paragraphsBelowTheScreen.forgetIfMany(in: textView)
        let didRestyleFormulas = restyleFormulasOfChangedDefinitions(in: textView)
        let previousMarkup = revealedMarkup
        let newMarkup = markupRevealedBySelection(in: textView)
        guard newMarkup != previousMarkup else { return didRestyleFormulas }
        revealedMarkup = newMarkup
        picturesKeptAsText.endImageLineVisit(unlessAt: newMarkup?.lineRange.location)
        // A block's source shows or hides with the cursor as a unit; properties that follow
        // "Edit Source" do not.
        let blockEntries = textState.blockEntries
        let blocksChangingActivity = rendersBlocks ? LivePreviewBlockActivity.indicesOfBlocksChangingActivity(
            from: previousMarkup?.selection, to: newMarkup?.selection, blockRanges: blockEntries.map(\.range), in: currentSource(of: textView)) : []
        let propertiesFollowCursor = propertiesSource == .whileTheCursorIsInIt
        let restyledBlockIndices = blocksChangingActivity.filter { blockIndex in propertiesFollowCursor || blockEntries[blockIndex].block.kind != .frontmatter }
        for blockIndex in restyledBlockIndices { restyle(blockEntries[blockIndex].range, in: textView) }
        let selection = textView.styledSelection
        let restyledRanges = styler.applyRevealedMarkupChange(to: textView.styledTextStorage, from: previousMarkup, to: newMarkup,
                                                              concealedBlocks: concealedBlocks(in: textView, restyledRange: nil), foldedRegions: foldedRegions(),
                                                              blockContextCheckpoints: blockContextCheckpoints)
        codeBlocksShowingFences = codeBlocksTouchedBySelection(in: textView)
        // An image line's embed shows its source or its picture as a unit: its line is restyled whole when that changes.
        let source = currentSource(of: textView)
        let linesChangingPictures = LivePreviewInlinePictures.linesChanging(from: inlinePictures(revealedBy: previousMarkup, in: textView),
                                                                            to: inlinePictures(revealedBy: newMarkup, in: textView), in: source)
        for line in linesChangingPictures { restyle(line, in: textView) }
        // The cursor's line can be above the screen, as when the note loses the keyboard after a scroll: with the height
        // estimated for it, a heading's was 34 points short, the text on screen moved up.
        for restyledRange in restyledRanges { textView.layOutRestyledText(in: restyledRange) }
        guard !restyledBlockIndices.isEmpty || !restyledRanges.isEmpty || !linesChangingPictures.isEmpty else { return didRestyleFormulas }
        if textView.styledSelection != selection { textView.styledSelection = selection }
        textView.typingAttributes = styler.typingAttributes
        didRestyle(textView)
        return true
    }

    // MARK: Code block fences

    /// The code blocks whose fences Live Preview shows, because the selection starts or ends in them.
    /// A selection that moves restyles the fences it reaches and leaves itself
    /// (`applyRevealedMarkupChange`); an edit that moves it out of a block, such as Return
    /// at the end of the closing fence, restyles them here.
    private var codeBlocksShowingFences: [FencedCodeBlock] = []

    private func codeBlocksTouchedBySelection(in textView: any MarkdownStyledTextView) -> [FencedCodeBlock] {
        guard configuration.mode == .livePreview, let revealedMarkup else { return [] }
        return styler.fencedCodeBlocks(touchedBy: revealedMarkup.selection, in: textView.styledTextStorage, source: currentSource(of: textView),
                                       blockContextCheckpoints: blockContextCheckpoints)
    }

    /// Restyles the fence lines of the code block the selection entered and of the one it
    /// left after an edit.
    private func restyleCodeBlockFencesChangingVisibility(in textView: any MarkdownStyledTextView) {
        guard canStyle(textView) else { return }
        let touchedBlocks = codeBlocksTouchedBySelection(in: textView)
        let changedBlocks = MarkdownTextStyler.blocksInOnlyOne(of: codeBlocksShowingFences, touchedBlocks)
        codeBlocksShowingFences = touchedBlocks
        let source = currentSource(of: textView)
        for block in changedBlocks {
            for fenceLine in MarkdownTextStyler.fenceLineRanges(of: block, in: source) { restyle(fenceLine, in: textView) }
        }
    }

    // MARK: Formatting code

    /// The fenced code block the selection is in, with its code when the selection entered
    /// it. Leaving a block whose code changed meanwhile formats it; a block only read,
    /// scrolled or moved through is never rewritten.
    private struct VisitedCodeBlock {
        let block: FencedCodeBlock
        let codeAtEntry: String
    }

    private var visitedCodeBlock: VisitedCodeBlock?

    /// Leaves the block the selection is in as it is: Undo and Redo go through a block's code without formatting it, which
    /// would be a new edit and end what can be redone.
    func forgetVisitedCodeBlock() { visitedCodeBlock = nil }

    /// Follows the selection into and out of fenced code. Returns the edit that formats the
    /// block the selection left, or the one it is in when `editingEnded`, when its code
    /// changed while the selection was in it; nil otherwise, and when the code is already
    /// formatted or its language is not formatted.
    func codeFormattingEdit(afterSelectionChangeIn textView: any MarkdownStyledTextView, editingEnded: Bool) -> MarkdownTextEdit? {
        guard configuration.formatsCodeBlocks, canStyle(textView) else {
            if !configuration.formatsCodeBlocks { visitedCodeBlock = nil }
            return nil
        }
        let source = currentSource(of: textView)
        let selection = textView.styledSelection
        guard let visited = visitedCodeBlock else {
            if !editingEnded { visitedCodeBlock = codeBlock(at: selection.location, in: textView, source: source) }
            return nil
        }
        if !editingEnded, visited.block.contains(selection.location, in: source), visited.block.contains(NSMaxRange(selection), in: source) { return nil }
        visitedCodeBlock = nil
        let edit = formattingEdit(of: visited, in: source, selection: selection)
        // Moving straight into another block: it is followed from now, unless the edit
        // above it is about to move it.
        if edit == nil, !editingEnded { visitedCodeBlock = codeBlock(at: selection.location, in: textView, source: source) }
        return edit
    }

    /// The block the line starting at `lineStart` is in (prose, code, math or the frontmatter),
    /// from the checkpoints kept for styling, so asking at every key of a slash command reads
    /// only from the nearest checkpoint. Read from the top while the storage lags the text.
    func blockContext(atLineStart lineStart: Int, in textView: any MarkdownStyledTextView, source: NSString) -> MarkdownBlockContext {
        let textStorage = textView.styledTextStorage
        guard lineStart <= source.length, textStorage.length == source.length else {
            return MarkdownStyleScanner.blockContext(atLineContaining: min(lineStart, source.length), in: source)
        }
        return blockContextCheckpoints.blockContext(atLineStart: lineStart, in: textStorage, source: source)
    }

    /// The scanner's state at `lineStart`, as `blockContext` finds it, for the math snippets, which read on from there.
    func blockCheckpoint(atLineStart lineStart: Int, in textView: any MarkdownStyledTextView, source: NSString) -> MarkdownBlockCheckpoint {
        let textStorage = textView.styledTextStorage
        guard lineStart <= source.length, textStorage.length == source.length else {
            return MarkdownStyleScanner.blockCheckpoint(atLineStart: min(lineStart, source.length), in: source, resumingFrom: nil)
        }
        return blockContextCheckpoints.blockCheckpoint(atLineStart: lineStart, in: textStorage, source: source)
    }

    /// The formattable block whose code holds `location`, with its code now.
    /// Whether `location` is in code: on a line of a fenced code block, fences included, or
    /// inside an inline code span. Answered from the block context checkpoints and the one
    /// line, so it is cheap enough for every selection change.
    func isCode(at location: Int, in textView: any MarkdownStyledTextView, source: NSString) -> Bool {
        let textStorage = textView.styledTextStorage
        guard location <= source.length, textStorage.length == source.length else { return false }
        let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
        if blockContextCheckpoints.blockContext(atLineStart: lineRange.location, in: textStorage, source: source) == .fencedCode { return true }
        return MarkdownStyleScanner.spans(in: source, range: lineRange).contains { span in
            span.style == .inlineCode && span.range.location < location && location < NSMaxRange(span.range)
        }
    }

    /// The parts of the lines touching `range` whose words are not checked for spelling; see `MarkdownStyleSpan.isSkippedBySpellingChecker`.
    func rangesWithoutSpelling(onLinesTouching range: NSRange, in textView: any MarkdownStyledTextView, source: NSString) -> [NSRange] {
        let textStorage = textView.styledTextStorage
        guard NSMaxRange(range) <= source.length, textStorage.length == source.length else { return [] }
        return blockContextCheckpoints.spans(in: textStorage, source: source, range: source.lineRange(for: range))
            .filter(\.isSkippedBySpellingChecker).map(\.range)
    }

    private func codeBlock(at location: Int, in textView: any MarkdownStyledTextView, source: NSString) -> VisitedCodeBlock? {
        let textStorage = textView.styledTextStorage
        guard location <= source.length, textStorage.length == source.length else { return nil }
        let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
        // Prose is answered from the block context alone, which the checkpoints keep cheap.
        guard blockContextCheckpoints.blockContext(atLineStart: lineRange.location, in: textStorage, source: source) == .fencedCode else { return nil }
        let codeLine = blockContextCheckpoints.spans(in: textStorage, source: source, range: NSRange(location: lineRange.location, length: 0))
            .first { span in span.style == .codeBlock && span.range.location >= lineRange.location && span.range.location <= NSMaxRange(lineRange) }
        // Quoted code (in a callout) would need its `>` markers kept on every line; it is left alone.
        guard let block = codeLine?.fencedCodeBlock, block.quoteDepth == 0, let language = CodeLanguage.named(block.language),
              CodeFormatter.formats(language) else { return nil }
        return VisitedCodeBlock(block: block, codeAtEntry: source.substring(with: block.codeRange(in: source)))
    }

    private func formattingEdit(of visited: VisitedCodeBlock, in source: NSString, selection: NSRange) -> MarkdownTextEdit? {
        let block = visited.block
        guard block.codeStart > 0, block.codeStart <= source.length else { return nil }
        let openingLine = source.substring(with: source.lineRange(for: NSRange(location: block.codeStart - 1, length: 0)))
        // The block must still start where it was found: the line before its code opens it.
        guard let opening = MarkdownFenceSyntax.opening(openingLine.trimmingCharacters(in: .whitespacesAndNewlines)), opening.fence == block.fence,
              let language = CodeLanguage.named(block.language) else { return nil }
        let codeRange = block.codeRange(in: source)
        let code = source.substring(with: codeRange)
        let fenceIndentation = String(openingLine.prefix { character in character == " " || character == "\t" })
        guard code != visited.codeAtEntry, let formatted = CodeFormatter.formatted(code, language: language, fenceIndentation: fenceIndentation),
              formatted != code else { return nil }
        let formattedLength = (formatted as NSString).length
        let selectionAfter: NSRange
        if selection.location >= NSMaxRange(codeRange) {
            selectionAfter = NSRange(location: selection.location + formattedLength - codeRange.length, length: selection.length)
        } else if selection.location > codeRange.location {
            // Editing ended inside the block: the cursor stays as near its place as it can.
            selectionAfter = NSRange(location: min(selection.location, codeRange.location + formattedLength), length: 0)
        } else {
            selectionAfter = selection
        }
        return MarkdownTextEdit(range: codeRange, replacement: formatted, selectionAfter: selectionAfter)
    }

    // MARK: Rendered blocks

    /// The pictures of the image lines `markup`'s selection is on, but for the embeds whose
    /// source it shows; none while the selection reveals nothing or the blocks describe older text.
    private func inlinePictures(revealedBy markup: RevealedMarkup?, in textView: any MarkdownStyledTextView) -> [InlinePicture] {
        guard rendersBlocks, let environment, !textState.cachesDescribeOldText else { return [] }
        let root = environment.root, source = currentSource(of: textView), columnWidth = textView.renderedBlockColumnWidth
        let zoomScale = NoteFontSize.zoomScale(forTextSize: environment.textSize), baseAttributes = styler.baseAttributes
        let indentation = { [wrappedLineIndentation] (location: Int) in
            wrappedLineIndentation.indentWithMarkersShown(ofLineAt: location, in: source, attributes: baseAttributes, columnWidth: columnWidth)
        }
        var pictures = markup.map { markup in
            LivePreviewInlinePictures.pictures(in: textState.blockEntries, revealedMarkup: markup, source: source, columnWidth: columnWidth,
                                               zoomScale: zoomScale, indentation: indentation) { embed in
                LivePreviewInlinePictures.lastDecodedThumbnail(of: embed, in: root, from: environment.notePath)
                    ?? picturesKeptAsText.foundPicture(of: embed, onImageLineAt: markup.lineRange.location)
            } missing: { embed in
                // Asked too for the selection just left, whose line its view draws again.
                guard markup == revealedMarkup else { return }
                findPictureOfImageLine(embed, lineStart: markup.lineRange.location, environment: environment, columnWidth: columnWidth, in: textView)
            }
        } ?? []
        pictures += LivePreviewInlinePictures.pictures(keptAsTextFor: embedsKeptAsText(in: source), revealedMarkup: markup, source: source,
                                                      columnWidth: columnWidth, zoomScale: zoomScale, indentation: indentation) { embed in
            LivePreviewInlinePictures.lastDecodedThumbnail(of: embed, in: root, from: environment.notePath)
                ?? picturesKeptAsText.foundPicture(of: embed, in: environment.notePath)
        } missing: { embed in
            findPictureKeptAsText(embed, environment: environment, columnWidth: columnWidth, in: textView)
        }
        return pictures
    }

    /// The pictures drawn among text that no view decodes (`LivePreviewPicturesKeptAsText`).
    let picturesKeptAsText = LivePreviewPicturesKeptAsText()

    /// The blocks whose source is concealed under their views, in note order: every block
    /// the selection is not in (all of them while the selection reveals nothing), none that
    /// a folded section hides, and the properties as `propertiesSource` says.
    func concealedEntries(in textView: any MarkdownStyledTextView) -> [LivePreviewBlockEntry] {
        guard rendersBlocks, !textState.cachesDescribeOldText else { return [] }
        let source = currentSource(of: textView)
        let key = ConcealedEntriesKey(textRevision: textState.revision, sourceLength: source.length,
                                      selection: revealsMarkupAtSelection ? textView.styledSelection : nil,
                                      propertiesSource: propertiesSource, foldedRegions: foldedRegions())
        // Asked for on every frame of a scroll, and by each spelling mark, while none of what
        // it depends on changes; worked out again only when something does.
        if let concealedEntriesCache, concealedEntriesCache.key == key { return concealedEntriesCache.entries }
        let entries = LivePreviewRenderedBlocks.concealedEntries(textState.blockEntries, in: source, selection: key.selection,
                                                                 propertiesSource: propertiesSource, foldedRegions: key.foldedRegions)
        concealedEntriesCache = (key, entries)
        return entries
    }

    /// What the concealed blocks are worked out from.
    private struct ConcealedEntriesKey: Equatable {
        let textRevision: Int
        let sourceLength: Int
        let selection: NSRange?
        let propertiesSource: PropertiesSourceVisibility
        let foldedRegions: [FoldableRegion]
    }

    private var concealedEntriesCache: (key: ConcealedEntriesKey, entries: [LivePreviewBlockEntry])?

    /// - Parameter restyledRange: The lines being restyled, whose blocks' heights are kept
    ///   as the ones the text reserves; nil when the styling leaves the blocks alone.
    private func concealedBlocks(in textView: any MarkdownStyledTextView, restyledRange: NSRange?) -> [ConcealedBlock] {
        renderedBlocks.concealedBlocks(for: concealedEntries(in: textView),
                                       columnWidth: textView.renderedBlockColumnWidth,
                                       configuration: configuration,
                                       restyledRange: restyledRange)
    }

    /// How long a new block view's height must stay unchanged before it is reserved.
    static let newViewHeightSettlingDelay = Duration.milliseconds(120)
    /// The clock the settling waits on; a test moves it by hand.
    var heightSettlingClock: any ApplicationClock = LiveApplicationClock()
    /// The wait for each new block view's latest height, cancelled by the view's next report.
    private var heightSettlingTasks: [LivePreviewBlockKey: Task<Void, Never>] = [:]

    /// Reserves the height a block's view measured. A view just built reports several
    /// heights while SwiftUI lays its content out (a table 8, then 135, then 155 points), and
    /// reserving each one restyled the block three times and moved the text below it every
    /// time it scrolled into view. When the block's height was measured before, a new view's
    /// height is reserved only once it has stayed the same for `newViewHeightSettlingDelay`,
    /// and meanwhile the block keeps the measured height, which it usually settles on. A block
    /// never measured takes each report at once, while it is still at the edge of the screen;
    /// and a settled view's later change, as when a callout folds, is reserved at once.
    func reserveMeasuredHeight(_ height: CGFloat, forBlockWithKey key: LivePreviewBlockKey, isFrontmatter: Bool, in textView: any MarkdownStyledTextView) {
        guard renderedBlocks.isNewViewOfMeasuredBlock(withKey: key, columnWidth: textView.renderedBlockColumnWidth, configuration: configuration) else {
            reserveSettledHeight(height, forBlockWithKey: key, isFrontmatter: isFrontmatter, in: textView)
            return
        }
        heightSettlingTasks[key]?.cancel()
        let clock = heightSettlingClock
        heightSettlingTasks[key] = Task { @MainActor [weak self, weak textView] in
            do { try await clock.sleep(for: Self.newViewHeightSettlingDelay) } catch { return } // The view reported again.
            guard let self, let textView else { return }
            self.heightSettlingTasks[key] = nil
            self.renderedBlocks.markViewSettled(forBlockWithKey: key)
            self.reserveSettledHeight(height, forBlockWithKey: key, isFrontmatter: isFrontmatter, in: textView)
        }
    }

    /// Prepares the pictures of the note for the scroll: their shapes, so that each block reserves its picture's room, and
    /// the pixels of those next to come. Asked at every placement of the blocks, once a frame of a scroll. `makeView` makes the
    /// view of the block of pictures next to come.
    func preparePictures(in textView: any MarkdownStyledTextView, at place: LivePreviewPictureLookahead.Place,
                         makeView: (@MainActor (LivePreviewBlockKey) -> Void)? = nil) {
        guard let environment, rendersBlocks, !textState.cachesDescribeOldText,
              let viewport = textView.textLayoutManager.flatMap(RenderedBlockLookahead.viewportCharacters(of:)) else { return }
        pictureShapes.read(in: textState.blockEntries, from: viewport.location, textRevision: textState.revision,
                           environment: environment) { [weak self, weak textView] keys in
            guard let self, let textView else { return }
            self.reserveRoomOfPictures(inBlocksWithKeys: keys, in: textView)
        }
        pictureLookahead.viewportMoved(to: viewport, in: concealedEntries(in: textView), shapes: pictureShapes, environment: environment,
                                       place: place, makeView: makeView)
    }

    /// Reserves the room of pictures whose shapes were just read. The text on the screen stays where it is.
    private func reserveRoomOfPictures(inBlocksWithKeys keys: Set<LivePreviewBlockKey>, in textView: any MarkdownStyledTextView) {
        let entries = textState.blockEntries.filter { entry in
            keys.contains(entry.key) && renderedBlocks.reservesAnotherHeight(nowThatShapesAreKnownOf: entry, columnWidth: textView.renderedBlockColumnWidth,
                                                                              configuration: configuration)
        }
        guard !entries.isEmpty else { return }
        guard canStyle(textView), !textState.hasUnstyledEdit else {
            for entry in entries { renderedBlocks.awaitRestyle(ofBlockWithKey: entry.key) }
            return
        }
        let viewportEnd = textView.textLayoutManager.flatMap(RenderedBlockLookahead.viewportCharacters(of:)).map(NSMaxRange) ?? 0
        for entry in entries {
            if entry.range.location >= viewportEnd {
                // A line laid out alone, with the text above it only estimated, keeps its estimated place once that text is laid
                // out too: on the Mac a scroll to a picture far below stopped 1,100 points short of it.
                restyle(entry.range, in: textView, laysOutLines: false)
            } else {
                restyleForNewHeight(of: entry, in: textView)
            }
        }
        didReserveMeasuredHeights(textView)
    }

    /// Reserves a settled height, restyling the block only when it differs from what its
    /// lines reserve. Styling now would disturb an input method's composition, and mid-edit
    /// the block's range describes older text; the edit restyles the block once it settles.
    private func reserveSettledHeight(_ height: CGFloat, forBlockWithKey key: LivePreviewBlockKey, isFrontmatter: Bool,
                                      in textView: any MarkdownStyledTextView) {
        guard renderedBlocks.recordMeasuredHeight(height, forBlockWithKey: key, isFrontmatter: isFrontmatter,
                                                  columnWidth: textView.renderedBlockColumnWidth, configuration: configuration) else { return }
        guard canStyle(textView), !textState.hasUnstyledEdit else {
            renderedBlocks.awaitRestyle(ofBlockWithKey: key)
            return
        }
        guard let entry = textState.blockEntries.first(where: { candidate in candidate.key == key }) else { return }
        restyleForNewHeight(of: entry, in: textView)
        didReserveMeasuredHeights(textView)
    }
}
