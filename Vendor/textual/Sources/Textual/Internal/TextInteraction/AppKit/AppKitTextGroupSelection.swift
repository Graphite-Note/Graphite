#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  import SwiftUI

  // MARK: - Overview
  //
  // Graphite addition: `TextGroupSelection` selects all the texts of a group (`textual.selectsAllTexts(copying:)`).
  //
  // The text Select All was chosen in may be taken away as the group is scrolled, and the keyboard with it. So the
  // keyboard goes to a view of the group's own, which stays: ⌘C then copies the group wherever it is scrolled, and the
  // keys that scroll do so as they do from a text (`AppKitKeyboardScrolling`).

  struct TextGroupSelection: ViewModifier {
    let copying: @MainActor () async -> CopiedText
    @State private var coordinator = TextSelectionCoordinator()

    func body(content: Content) -> some View {
      content
        .environment(\.textGroupCoordinator, coordinator)
        .background(alignment: .topLeading) {
          TextGroupResponder(coordinator: coordinator, copying: copying)
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
        }
    }
  }

  struct SelectedWithTextGroup: ViewModifier {
    @Environment(\.textGroupCoordinator) private var coordinator

    func body(content: Content) -> some View {
      content.opacity(coordinator?.selectsAllTexts == true ? 0.5 : 1)
    }
  }

  private struct TextGroupResponder: NSViewRepresentable {
    let coordinator: TextSelectionCoordinator
    let copying: @MainActor () async -> CopiedText

    func makeNSView(context: Context) -> TextGroupResponderView {
      TextGroupResponderView(coordinator: coordinator)
    }

    func updateNSView(_ view: TextGroupResponderView, context: Context) {
      view.copying = copying
    }
  }

  final class TextGroupResponderView: NSView, NSUserInterfaceValidations {
    var copying: (@MainActor () async -> CopiedText)?
    private let coordinator: TextSelectionCoordinator
    private var copy: Task<Void, Never>?

    override var acceptsFirstResponder: Bool { coordinator.selectsAllTexts }

    init(coordinator: TextSelectionCoordinator) {
      self.coordinator = coordinator
      super.init(frame: .zero)
      coordinator.groupResponder = self
    }

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// With the keyboard elsewhere, ⌘C copies what is selected there: the group is not shown as selected any longer.
    override func resignFirstResponder() -> Bool {
      coordinator.endSelectionOfAllTexts()
      return super.resignFirstResponder()
    }

    /// Once a text of the group has given the keyboard up, takes it unless something else has: the next key that scrolls
    /// goes on from there.
    func takeKeyboardLeftWithNobody() {
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window, window.firstResponder === window else { return }
        window.makeFirstResponder(self)
      }
    }

    override func keyDown(with event: NSEvent) {
      if let scrolling = AppKitKeyboardScrolling(typed: event), scrolling.scroll(around: self) { return }
      interpretKeyEvents([event])
    }

    override func doCommand(by selector: Selector) {
      // The whole group is selected already, and its ends are not a cursor to move: ⇧ with an arrow changes nothing.
      if NSStringFromSelector(selector).hasSuffix("AndModifySelection:") { return }
      if let scrolling = AppKitKeyboardScrolling(command: selector), scrolling.scroll(around: self) { return }
      super.doCommand(by: selector)
    }

    override func selectAll(_ sender: Any?) {
      coordinator.selectAllTexts()
    }

    @objc func copy(_ sender: Any?) {
      copyAllTexts()
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
      item.action != #selector(copy(_:)) || coordinator.selectsAllTexts
    }

    /// Writes the group's text once the host has made it, unless something else was copied meanwhile. What was copied
    /// before goes at once: a paste that comes too soon pastes nothing rather than an old text taken for this one.
    func copyAllTexts(to pasteboard: NSPasteboard = .general) {
      guard coordinator.selectsAllTexts, let copying else { return }
      let changeCount = pasteboard.clearContents()
      copy?.cancel()
      copy = Task { @MainActor in
        let copiedText = await copying()
        guard !Task.isCancelled, pasteboard.changeCount == changeCount else { return }
        pasteboard.setString(copiedText.plainText, forType: .string)
        pasteboard.setString(copiedText.html, forType: .html)
      }
    }
  }
#endif
