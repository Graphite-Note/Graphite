#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import UIKit

  /// Graphite patch 67: UIKit keeps positions while the text may be laid out anew, so a box holds the place in the text
  /// and is asked for the position it has now (`HeldTextPosition`).
  final class TextPositionBox: UITextPosition {
    let held: HeldTextPosition

    init(_ position: TextPosition, in model: TextSelectionModel) {
      held = model.hold(position)
    }

    /// The position in the text as it is laid out now; the text's start when what the box was in is gone.
    func position(in model: TextSelectionModel) -> TextPosition {
      model.position(of: held) ?? model.startPosition
    }
  }
#endif
