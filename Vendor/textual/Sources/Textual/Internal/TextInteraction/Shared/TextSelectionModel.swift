#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // `TextSelectionModel` is the shared state object that backs selection and interaction.
  //
  // Platform views (AppKit/UIKit) mutate `selectedRange` in response to gestures and editing
  // commands. The model delegates layout-specific work to a `TextLayoutCollection`, which can be
  // rebuilt at any time as SwiftUI resolves new `Text.Layout` values. When the layout collection
  // changes, the model attempts to reconcile the current selection into the new layout so the
  // selection stays stable across updates.
  //
  // Graphite patch: the layout collection arrives during a view update (`TextLayoutReader`),
  // which must not change observed state. Reconciling keeps
  // the same text selected, so it updates the stored range without notifying observers; the
  // views that draw the selection read it again with their new layouts, and the platform view
  // is told through `selectionWillChange` and `selectionDidChange`.

  @Observable
  final class TextSelectionModel {
    var selectedRange: TextRange? {
      get {
        access(keyPath: \.selectedRange)
        return storedSelectedRange
      }
      set {
        selectionWillChange?()
        withMutation(keyPath: \.selectedRange) {
          storedSelectedRange = newValue
        }
        holdSelectedRange()
        coordinator?.modelDidChangeSelection(self)
        selectionDidChange?()
      }
    }

    @ObservationIgnored
    private var storedSelectedRange: TextRange?

    /// Graphite patch 67: the selected range by its characters, and the number of texts there were. The layouts it was
    /// made in may answer for other texts by the time new ones come, as a big table's cells are read when asked for.
    @ObservationIgnored
    private var heldSelectedRange: (start: HeldTextPosition, end: HeldTextPosition, layoutCount: Int)?

    /// Graphite patch 49: read without observing the selection.
    var hasSelection: Bool { storedSelectedRange != nil }

    @ObservationIgnored
    var selectionWillChange: (() -> Void)?

    @ObservationIgnored
    var selectionDidChange: (() -> Void)?

    @ObservationIgnored
    private var layoutCollection: any TextLayoutCollection

    /// Graphite patch 42: the frames of the text's scrollable regions and controls, in the text's
    /// own coordinates, which the selection overlay leaves to them; read at the moment a
    /// touch or a click comes, so no view update waits for them.
    @ObservationIgnored
    var exclusionRects: [CGRect] = []

    @ObservationIgnored
    private(set) weak var coordinator: TextSelectionCoordinator?

    /// Graphite patch 45: whether the text's layouts are read from SwiftUI, and how many times they
    /// were asked for once more (`TextLayoutReader`).
    private(set) var readsLayouts = true
    private(set) var layoutReadingCount = 0
    /// How many times layouts were taken, for the tests: a text that only moves takes none.
    @ObservationIgnored private(set) var takenLayoutsCount = 0
    @ObservationIgnored private var needsAnotherReading = false
    @ObservationIgnored private var isEndOfReadingAhead = false
    @ObservationIgnored private var readingsInARow = 0
    @ObservationIgnored private var lastLayoutChange: ContinuousClock.Instant?
    /// How long a text keeps its size and content before its layouts are read again.
    private static let restBeforeReading = Duration.milliseconds(100)
    /// Layouts that never come out the same twice stop being read all the same.
    private static let mostReadingsInARow = 5

    init(
      layoutCollection: any TextLayoutCollection = EmptyTextLayoutCollection(),
      coordinator: TextSelectionCoordinator? = nil
    ) {
      self.layoutCollection = layoutCollection
      setCoordinator(coordinator)
    }

    /// Graphite patch 45 (43 before): whether the text is laid out differently in `layoutCollection`, not only
    /// in another place.
    func isLaidOutDifferently(in layoutCollection: any TextLayoutCollection) -> Bool {
      layoutCollection.needsPositionReconciliation(with: self.layoutCollection)
    }

    func setLayoutCollection(_ layoutCollection: any TextLayoutCollection) {
      guard !layoutCollection.isEqual(to: self.layoutCollection) else {
        return
      }

      let oldLayoutCollection = self.layoutCollection
      self.layoutCollection = layoutCollection

      guard
        storedSelectedRange != nil,
        layoutCollection.needsPositionReconciliation(with: oldLayoutCollection)
      else {
        return
      }

      // Try to reconcile the selected text range
      selectionWillChange?()
      self.storedSelectedRange = heldRangeNow()
      holdSelectedRange()
      selectionDidChange?()
    }

    private func holdSelectedRange() {
      heldSelectedRange = storedSelectedRange.map { range in
        (layoutCollection.hold(range.start), layoutCollection.hold(range.end), layoutCollection.layouts.count)
      }
    }

    /// The selected range in the present layouts; nil when texts came or went.
    private func heldRangeNow() -> TextRange? {
      guard
        let heldSelectedRange,
        heldSelectedRange.layoutCount == layoutCollection.layouts.count,
        let start = layoutCollection.position(of: heldSelectedRange.start),
        let end = layoutCollection.position(of: heldSelectedRange.end)
      else {
        return nil
      }
      return TextRange(from: start, to: end)
    }

    /// Graphite patch 45: takes the layouts read in a view update and ends the reading on the next turn.
    /// When a picture in the text arrives, SwiftUI may hand over the layout of a measuring pass last
    /// and not the one on screen, so a text laid out differently than before is read once more first.
    @MainActor func takeLayouts(_ layoutCollection: any TextLayoutCollection) {
      if takenLayoutsCount > 0, isLaidOutDifferently(in: layoutCollection) { needsAnotherReading = true }
      takenLayoutsCount += 1
      setLayoutCollection(layoutCollection)
      endReadingOnNextTurn()
    }

    /// Graphite patch 45: reads the layouts again, as after the text's size or content changed or when it
    /// is touched. On the next turn, since a view update may be running.
    @MainActor func readLayoutsAgain() {
      needsAnotherReading = true
      endReadingOnNextTurn()
    }

    /// Graphite patch 60: reads the layouts again once the text has rested, as after its size or content changed. While a
    /// window or a split is resized, a text gets a new size in every frame, and nothing reads its layouts in between. A
    /// text with a selection reads them at once, as the selection is drawn from them.
    @MainActor func readLayoutsOnceAtRest() {
      if hasSelection { return readLayoutsAgain() }
      let isWaiting = lastLayoutChange != nil
      lastLayoutChange = .now
      guard !isWaiting else { return }
      Task { @MainActor [weak self] in
        while let lastChange = self?.lastLayoutChange, .now < lastChange + Self.restBeforeReading {
          do { try await Task.sleep(until: lastChange + Self.restBeforeReading) } catch { break }
        }
        self?.lastLayoutChange = nil
        self?.readLayoutsAgain()
      }
    }

    @MainActor private func endReadingOnNextTurn() {
      guard !isEndOfReadingAhead else { return }
      isEndOfReadingAhead = true
      Task { @MainActor [weak self] in
        guard let self else { return }
        isEndOfReadingAhead = false
        if needsAnotherReading, readingsInARow < Self.mostReadingsInARow {
          needsAnotherReading = false
          readingsInARow += 1
          if readsLayouts { layoutReadingCount += 1 } else { readsLayouts = true }
        } else {
          needsAnotherReading = false
          readingsInARow = 0
          if readsLayouts { readsLayouts = false }
        }
      }
    }

    func setCoordinator(_ coordinator: TextSelectionCoordinator?) {
      if self.coordinator === coordinator {
        return
      }

      self.coordinator = coordinator
      coordinator?.register(self)
    }

    func url(for point: CGPoint) -> URL? {
      layoutCollection.url(for: point)
    }

    /// Graphite addition: the link under `point` and the frame of its text there.
    func link(for point: CGPoint) -> (url: URL, frame: CGRect)? {
      layoutCollection.link(for: point)
    }

    func layoutIndex(of layout: Text.Layout) -> Int? {
      layoutCollection.index(of: layout)
    }
  }

  extension TextSelectionModel {
    /// Graphite patch 67: a position to be kept while the text may be laid out anew.
    func hold(_ position: TextPosition) -> HeldTextPosition {
      layoutCollection.hold(position)
    }

    /// Where a held position is now; nil when its text is gone.
    func position(of held: HeldTextPosition) -> TextPosition? {
      layoutCollection.position(of: held)
    }

    var hasText: Bool {
      layoutCollection.stringLength > 0
    }

    var startPosition: TextPosition {
      layoutCollection.startPosition
    }

    var endPosition: TextPosition {
      layoutCollection.endPosition
    }

    func attributedText(in range: TextRange) -> NSAttributedString {
      layoutCollection.attributedText(in: range)
    }

    func text(in range: TextRange) -> String {
      attributedText(in: range).string
    }

    func position(from position: TextPosition, offset: Int) -> TextPosition? {
      layoutCollection.position(from: position, offset: offset)
    }

    func offset(from: TextPosition, to: TextPosition) -> Int {
      layoutCollection.characterIndex(at: to) - layoutCollection.characterIndex(at: from)
    }

    func firstRect(for range: TextRange) -> CGRect {
      layoutCollection.firstRect(for: range)
    }

    func caretRect(for position: TextPosition) -> CGRect {
      layoutCollection.caretRect(for: position)
    }

    func selectionRects(for range: TextRange) -> [TextSelectionRect] {
      layoutCollection.selectionRects(for: range)
    }

    func selectionRects(for range: TextRange, layout: Text.Layout) -> [TextSelectionRect] {
      layoutCollection.selectionRects(for: range, layout: layout)
    }

    func closestPosition(to point: CGPoint) -> TextPosition? {
      layoutCollection.closestPosition(to: point)
    }

    func closestPosition(to point: CGPoint, within range: TextRange) -> TextPosition? {
      guard let position = closestPosition(to: point) else { return nil }
      if position <= range.start { return range.start }
      if position >= range.end { return range.end }
      return position
    }

    func isPositionAtBlockBoundary(_ position: TextPosition) -> Bool {
      layoutCollection.isPositionAtBlockBoundary(position)
    }

    func positionAbove(_ position: TextPosition, anchor: TextPosition) -> TextPosition? {
      layoutCollection.positionAbove(position, anchor: anchor)
    }

    func positionBelow(_ position: TextPosition, anchor: TextPosition) -> TextPosition? {
      layoutCollection.positionBelow(position, anchor: anchor)
    }

    func characterRange(at point: CGPoint) -> TextRange? {
      layoutCollection.characterRange(at: point)
    }

    func blockStart(for position: TextPosition) -> TextPosition? {
      layoutCollection.blockStart(for: position)
    }

    func blockEnd(for position: TextPosition) -> TextPosition? {
      layoutCollection.blockEnd(for: position)
    }

    func blockRange(for position: TextPosition) -> TextRange? {
      layoutCollection.blockRange(for: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func wordRange(for position: TextPosition) -> TextRange? {
      layoutCollection.wordRange(for: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func nextWord(from position: TextPosition) -> TextPosition? {
      layoutCollection.nextWord(from: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func previousWord(from position: TextPosition) -> TextPosition? {
      layoutCollection.previousWord(from: position)
    }
  }
#endif
