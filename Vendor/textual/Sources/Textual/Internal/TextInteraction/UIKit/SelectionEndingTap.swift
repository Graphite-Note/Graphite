#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import UIKit

  /// Graphite patch 59: ends a text's selection at a tap beside the text, anywhere in the document it is scrolled with.
  ///
  /// The text's own tap gesture sees only taps on the text. While something is selected this one is on the outermost
  /// scroll view around it; it takes no touch from what is tapped.
  @MainActor
  final class SelectionEndingTap: NSObject, UIGestureRecognizerDelegate {
    /// How far outside the text a tap is still one on the selection's handles.
    private static let handleReach: CGFloat = 24

    private weak var view: UITextInteractionView?
    private lazy var gesture: UITapGestureRecognizer = {
      let gesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
      gesture.cancelsTouchesInView = false
      gesture.delegate = self
      return gesture
    }()
    private var isFollowing = false

    init(view: UITextInteractionView) {
      self.view = view
    }

    /// Called when the selection changed or the text came into or left a window.
    func follow() {
      let hasSelection = view?.window != nil && view?.model.hasSelection == true
      guard hasSelection != isFollowing else { return }
      if hasSelection {
        guard let documentView = outermostScrollView else { return }
        documentView.addGestureRecognizer(gesture)
      } else {
        gesture.view?.removeGestureRecognizer(gesture)
      }
      isFollowing = hasSelection
    }

    private var outermostScrollView: UIScrollView? {
      var outermost: UIScrollView?
      var ancestor = view?.superview
      while let candidate = ancestor {
        outermost = candidate as? UIScrollView ?? outermost
        ancestor = candidate.superview
      }
      return outermost
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
      guard let view else { return }
      let reach = -Self.handleReach
      if !view.bounds.insetBy(dx: reach, dy: reach).contains(gesture.location(in: view)) { view.model.selectedRange = nil }
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }
  }
#endif
