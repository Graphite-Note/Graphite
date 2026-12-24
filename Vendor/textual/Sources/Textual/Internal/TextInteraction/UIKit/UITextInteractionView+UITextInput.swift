#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI

  extension UITextInteractionView: UITextInput {
    var hasText: Bool {
      model.hasText
    }

    func insertText(_: String) {
      // Do nothing
    }

    func deleteBackward() {
      // Do nothing
    }

    func text(in range: UITextRange) -> String? {
      guard let rangeBox = range as? TextRangeBox else { return nil }
      return model.text(in: rangeBox.range(in: model))
    }

    func replace(_ range: UITextRange, withText text: String) {
      // Do nothing
    }

    var selectedTextRange: UITextRange? {
      get { model.selectedRange.map { range in TextRangeBox(range, in: model) } }
      set {
        let rangeBox = newValue as? TextRangeBox
        model.selectedRange = rangeBox?.range(in: model)
        logger.debug("selectedTextRange = \(newValue)")
      }
    }

    /// Graphite patch 59: a host's own items stand after the system's first, Copy.
    func editMenu(for textRange: UITextRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
      guard let selectionMenu, let selection = model.selectionInText() else { return nil }
      let hostItems = selectionMenu.items(selection)
      guard !hostItems.isEmpty else { return nil }
      return UIMenu(children: suggestedActions.prefix(1) + hostItems + suggestedActions.dropFirst())
    }

    var markedTextRange: UITextRange? {
      nil
    }

    var markedTextStyle: [NSAttributedString.Key: Any]? {
      get { nil }
      set {}
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
      // Do nothing
    }

    func unmarkText() {
      // Do nothing
    }

    var beginningOfDocument: UITextPosition {
      TextPositionBox(model.startPosition, in: model)
    }

    var endOfDocument: UITextPosition {
      TextPositionBox(model.endPosition, in: model)
    }

    func textRange(
      from fromPosition: UITextPosition,
      to toPosition: UITextPosition
    ) -> UITextRange? {
      guard
        let from = fromPosition as? TextPositionBox,
        let to = toPosition as? TextPositionBox
      else {
        return nil
      }
      return TextRangeBox(TextRange(from: from.position(in: model), to: to.position(in: model)), in: model)
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
      guard let positionBox = position as? TextPositionBox else { return nil }
      return model.position(
        from: positionBox.position(in: model),
        offset: offset
      ).map { position in TextPositionBox(position, in: model) }
    }

    func position(
      from position: UITextPosition,
      in direction: UITextLayoutDirection,
      offset: Int
    ) -> UITextPosition? {
      logger.error("position(from:in:offset:) is not implemented")
      return nil
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
      guard
        let first = (position as? TextPositionBox)?.position(in: model),
        let second = (other as? TextPositionBox)?.position(in: model),
        first != second
      else {
        return .orderedSame
      }
      return first < second ? .orderedAscending : .orderedDescending
    }

    func offset(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> Int {
      guard
        let from = fromPosition as? TextPositionBox,
        let to = toPosition as? TextPositionBox
      else { return 0 }
      return model.offset(from: from.position(in: model), to: to.position(in: model))
    }

    var tokenizer: any UITextInputTokenizer {
      self
    }

    func position(
      within range: UITextRange,
      farthestIn direction: UITextLayoutDirection
    ) -> UITextPosition? {
      logger.error("position(within:farthestIn:) is not implemented")
      return nil
    }

    func characterRange(
      byExtending position: UITextPosition,
      in direction: UITextLayoutDirection
    ) -> UITextRange? {
      logger.error("characterRange(byExtending:in:) is not implemented")
      return nil
    }

    func baseWritingDirection(
      for position: UITextPosition,
      in direction: UITextStorageDirection
    ) -> NSWritingDirection {
      // Not applicable for non-editable interaction mode?
      return .natural
    }

    func setBaseWritingDirection(_: NSWritingDirection, for _: UITextRange) {
      // Do nothing
    }

    func firstRect(for range: UITextRange) -> CGRect {
      guard let rangeBox = range as? TextRangeBox else { return .zero }
      return model.firstRect(for: rangeBox.range(in: model))
    }

    func caretRect(for position: UITextPosition) -> CGRect {
      guard let positionBox = position as? TextPositionBox else { return .zero }
      return model.caretRect(for: positionBox.position(in: model))
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
      guard let rangeBox = range as? TextRangeBox else { return [] }
      return model.selectionRects(for: rangeBox.range(in: model))
        .map(TextSelectionRectBox.init)
    }

    func closestPosition(to point: CGPoint) -> UITextPosition? {
      model.closestPosition(to: point).map { position in TextPositionBox(position, in: model) }
    }

    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
      guard let rangeBox = range as? TextRangeBox else { return nil }
      return model.closestPosition(
        to: point,
        within: rangeBox.range(in: model)
      ).map { position in TextPositionBox(position, in: model) }
    }

    func characterRange(at point: CGPoint) -> UITextRange? {
      model.characterRange(at: point).map { range in TextRangeBox(range, in: model) }
    }

    var textInputView: UIView {
      self
    }

    var isEditable: Bool {
      false
    }

    func attributedText(in range: UITextRange) -> NSAttributedString {
      guard let rangeBox = range as? TextRangeBox else { return .init() }
      return model.attributedText(in: rangeBox.range(in: model))
    }
  }
#endif
