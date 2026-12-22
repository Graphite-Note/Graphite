import SwiftUI

// MARK: - Overview
//
// `TextSelectionCoordinator` ensures there’s at most one active selection across a view subtree.
//
// Selection can be driven by multiple independent overlays. For example, `Overflow`-backed
// scrollable regions install their own interaction views so selection works locally inside the
// scroll view, while the surrounding content can still be selectable.
//
// Each `TextSelectionModel` registers with a shared coordinator. When one model becomes selected,
// the coordinator clears selection in the others, preventing multiple active selections across
// local and non-scrollable regions.
//
// Graphite patch 49: the texts of a group (`textual.selectsAllTexts(copying:)`) share one coordinator, which also knows
// whether all of them are selected, those that have no model yet too.

#if TEXTUAL_ENABLE_TEXT_SELECTION
  @Observable
  final class TextSelectionCoordinator {
    // Graphite patch: no view reads the registered models, and a model registers during a view
    // update (`PlatformTextLayoutModelUpdater`, on iOS `TextLayoutReader`), which must not change observed state.
    @ObservationIgnored
    private var models: [WeakBox<TextSelectionModel>] = []
    /// How many models there may be before those that are gone are taken out: a long document registers
    /// one after another as it is scrolled.
    @ObservationIgnored
    private var compactingCount = 32

    /// Whether every text of the group is selected; no model has a selection of its own then.
    private(set) var selectsAllTexts = false

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
      /// Takes the keyboard while every text is selected; nil outside a group.
      @ObservationIgnored
      weak var groupResponder: TextGroupResponderView?
    #endif

    func register(_ model: TextSelectionModel) {
      models.append(WeakBox(model))
      guard models.count > compactingCount else { return }
      models.removeAll { model in model.wrapped == nil }
      compactingCount = max(32, models.count * 2)
    }

    /// The model selected text, or a click in its text ended the selection.
    func modelDidChangeSelection(_ model: TextSelectionModel) {
      if selectsAllTexts { selectsAllTexts = false }
      // Clear selection in the other models. Those without one are left alone: a drag tells its
      // selection at every step, and each change draws the texts of the model again.
      guard model.hasSelection else { return }
      for otherModel in models.compactMap(\.wrapped) where otherModel !== model && otherModel.hasSelection {
        otherModel.selectedRange = nil
      }
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
      /// Selects every text of the group; false outside one.
      @MainActor @discardableResult
      func selectAllTexts() -> Bool {
        guard let groupResponder, let window = groupResponder.window else { return false }
        for model in models.compactMap(\.wrapped) where model.hasSelection { model.selectedRange = nil }
        if !selectsAllTexts { selectsAllTexts = true }
        guard window.makeFirstResponder(groupResponder) else {
          selectsAllTexts = false
          return false
        }
        return true
      }

      func endSelectionOfAllTexts() {
        if selectsAllTexts { selectsAllTexts = false }
      }
    #endif
  }
#endif

struct TextSelectionCoordination: ViewModifier {
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @State private var coordinator = TextSelectionCoordinator()
    @Environment(\.textGroupCoordinator) private var groupCoordinator
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      content.environment(groupCoordinator ?? coordinator)
    #else
      content
    #endif
  }
}
