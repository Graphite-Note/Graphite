#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  import SwiftUI

  // MARK: - Overview
  //
  // `NSTextInteractionView` implements selection and link interaction on macOS.
  //
  // The view sits in an overlay above one or more rendered `Text` fragments. It uses
  // `TextSelectionModel` for hit testing and range manipulation, and it respects the model's `exclusionRects`
  // so embedded scrollable regions continue to receive input events. Link taps are forwarded to
  // `openURL`.

  final class NSTextInteractionView: NSView {
    var model: TextSelectionModel
    /// Graphite patch 60: what the text shows, whose layouts the model has or is about to read.
    var contentMark: AnyHashable?
    var openURL: OpenURLAction
    /// Graphite addition: told when the pointer comes onto a link and leaves it; while nil,
    /// the view does not track the pointer.
    var linkHoverAction: TextLinkHoverAction? {
      didSet {
        if (linkHoverAction == nil) != (oldValue == nil) { updateTrackingAreas() }
      }
    }

    /// Graphite addition: a host's own menu for some links, and what a click with modifier
    /// keys on a link does.
    var linkInteractions: TextLinkInteractions?

    /// Graphite patch 59: the host's items of the menu of selected text.
    var selectionMenu: TextSelectionMenu?
    /// Graphite addition: what a copy or a share writes for a link; its address when nil.
    var copiedLinkResolver: TextCopiedLink.Resolver?

    private var hoveredLinkURL: URL?
    private var linkTrackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// Graphite patch 67: held, as the text may be laid out anew while it scrolls under a drag or a selection made
    /// with the keys.
    private var dragStart: HeldTextPosition?
    private var selectionAnchor: HeldTextPosition?

    init(
      model: TextSelectionModel,
      openURL: OpenURLAction
    ) {
      self.model = model
      self.openURL = openURL

      super.init(frame: .zero)
      self.wantsLayer = false
    }

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      let localPoint = convert(point, from: superview)
      let isExcluded = model.exclusionRects.contains {
        $0.contains(localPoint)
      }

      if isExcluded {
        return nil
      } else {
        return super.hitTest(point)
      }
    }

    /// Graphite patch 60: the view is as large as its text, so a new size is a new layout.
    override func setFrameSize(_ newSize: NSSize) {
      let isNewSize = frame.size != .zero && frame.size != newSize
      super.setFrameSize(newSize)
      if isNewSize { model.readLayoutsOnceAtRest() }
    }

    override func mouseDown(with event: NSEvent) {
      model.readLayoutsAgain()
      window?.makeFirstResponder(self)
      let location = convert(event.locationInWindow, from: nil)

      switch event.clickCount {
      case 1:
        if let url = model.url(for: location) {
          let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).eventModifiers
          if modifiers.isEmpty || linkInteractions?.openWithModifiers(url, modifiers) != true {
            openURL(url)
          }
        } else {
          resetSelection()
        }
        dragStart = model.closestPosition(to: location).map(model.hold)
      case 2:
        if let position = model.closestPosition(to: location) {
          model.selectedRange = model.wordRange(for: position)
        }
        dragStart = nil
      case 3:
        if let position = model.closestPosition(to: location) {
          model.selectedRange = model.blockRange(for: position)
        }
        dragStart = nil
      default:
        break
      }
    }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let linkTrackingArea {
        removeTrackingArea(linkTrackingArea)
        self.linkTrackingArea = nil
      }
      guard linkHoverAction != nil else { return }
      let trackingArea = NSTrackingArea(
        rect: .zero,
        options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
      addTrackingArea(trackingArea)
      linkTrackingArea = trackingArea
    }

    override func mouseMoved(with event: NSEvent) {
      super.mouseMoved(with: event)
      updateHoveredLink(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
      super.mouseExited(with: event)
      updateHoveredLink(at: nil)
    }

    /// Reports the link under `location` when the pointer came onto it, and the link it left;
    /// moving between the lines of one link is staying on it.
    private func updateHoveredLink(at location: CGPoint?) {
      guard let linkHoverAction else { return }
      let link = location.flatMap { model.link(for: $0) }
      guard link?.url != hoveredLinkURL else { return }
      if let hoveredLinkURL {
        linkHoverAction(.exited(hoveredLinkURL))
      }
      hoveredLinkURL = link?.url
      if let link {
        linkHoverAction(.entered(link.url, frame: convert(link.frame, to: nil)))
      }
    }

    override func mouseDragged(with event: NSEvent) {
      guard let dragStart = dragStart.flatMap(model.position(of:)) else {
        return
      }

      let location = convert(event.locationInWindow, from: nil)

      guard let currentPosition = model.closestPosition(to: location) else {
        return
      }

      model.selectedRange = TextRange(from: dragStart, to: currentPosition)
      autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
      dragStart = nil
    }

    override func rightMouseDown(with event: NSEvent) {
      let location = convert(event.locationInWindow, from: nil)
      let linkItems = hostMenuItems(at: location)
      if linkItems.isEmpty { updateSelectionForContextMenu(at: location) }

      NSMenu.popUpContextMenu(makeContextMenu(linkItems: linkItems), with: event, for: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
      let location = convert(event.locationInWindow, from: nil)
      let linkItems = hostMenuItems(at: location)
      if linkItems.isEmpty { updateSelectionForContextMenu(at: location) }

      return makeContextMenu(linkItems: linkItems)
    }

    /// The host's own items for the link under `location`; none elsewhere.
    private func hostMenuItems(at location: CGPoint) -> [TextLinkMenuItem] {
      guard let linkInteractions, let url = model.url(for: location) else { return [] }
      return linkInteractions.menuItems(url)
    }

    override func selectAll(_ sender: Any?) {
      // Graphite patch 49: all the texts of the group this one is in.
      if model.coordinator?.selectAllTexts() == true { return }
      model.selectedRange = TextRange(start: model.startPosition, end: model.endPosition)
    }

    /// Graphite patch 50: a text that is scrolled out of sight is taken away, and left the keyboard with nobody.
    override func resignFirstResponder() -> Bool {
      model.coordinator?.groupResponder?.takeKeyboardLeftWithNobody()
      return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
      if let scrolling = AppKitKeyboardScrolling(typed: event), scrolling.scroll(around: self) { return }
      interpretKeyEvents([event])
    }

    /// Graphite patch 50: the keys that scroll do so from a text too.
    override func doCommand(by selector: Selector) {
      if let scrolling = AppKitKeyboardScrolling(command: selector), scrolling.scroll(around: self) { return }
      super.doCommand(by: selector)
    }

    override func moveRightAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.position(from: position, offset: 1)
      }
    }

    override func moveLeftAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.position(from: position, offset: -1)
      }
    }

    override func moveUpAndModifySelection(_ sender: Any?) {
      modifySelection { position, anchor in
        model.positionAbove(position, anchor: anchor)
      }
    }

    override func moveDownAndModifySelection(_ sender: Any?) {
      modifySelection { position, anchor in
        model.positionBelow(position, anchor: anchor)
      }
    }

    override func moveWordRightAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.nextWord(from: position)
      }
    }

    override func moveWordLeftAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.previousWord(from: position)
      }
    }

    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.blockStart(for: position)
      }
    }

    override func moveParagraphForwardAndModifySelection(_ sender: Any?) {
      modifySelection { position, _ in
        model.blockEnd(for: position)
      }
    }

    private func updateSelectionForContextMenu(at location: CGPoint) {
      // Graphite patch 49: every text is selected, this one too.
      if selectsAllTexts { return }

      guard let position = model.closestPosition(to: location) else {
        resetSelection()
        return
      }

      if let selectedRange = model.selectedRange, selectedRange.contains(position) {
        // do nothing
        return
      }

      model.selectedRange = model.wordRange(for: position)
    }

    /// Graphite patch 66: the link's and the text's items, then those of the view around the text.
    private func makeContextMenu(linkItems: [TextLinkMenuItem] = []) -> NSMenu {
      let contextMenu = makeTextContextMenu(linkItems: linkItems)
      let surroundingItems = linkInteractions?.textMenuItems() ?? []
      if !surroundingItems.isEmpty, contextMenu.numberOfItems > 0 { contextMenu.addItem(.separator()) }
      for item in surroundingItems { contextMenu.addItem(TextLinkMenuItemTarget.menuItem(for: item)) }
      return contextMenu
    }

    private func makeTextContextMenu(linkItems: [TextLinkMenuItem]) -> NSMenu {
      let contextMenu = NSMenu()
      // Graphite addition: a link's own items come first, and with them the menu is only
      // theirs while no text is selected.
      for linkItem in linkItems {
        contextMenu.addItem(TextLinkMenuItemTarget.menuItem(for: linkItem))
      }

      let hasSelectedRange = model.selectedRange.map { selectedRange in !selectedRange.isCollapsed } ?? false
      guard hasSelectedRange || selectsAllTexts else {
        return contextMenu
      }
      if !linkItems.isEmpty { contextMenu.addItem(.separator()) }

      // Get the localized title for the share action
      let sharingPicker = NSSharingServicePicker(items: [])
      let shareActionTitle = sharingPicker.standardShareMenuItem.title

      // Get the localized title for the copy action
      let copyActionTitle =
        if let defaultMenu = NSTextView.defaultMenu,
          let copyAction = defaultMenu.items.first(where: { $0.action == #selector(copy(_:)) })
        {
          copyAction.title
        } else {
          NSLocalizedString("Copy", bundle: .main, comment: "")
        }

      // Graphite patch 49: only a copy waits for the text of a whole group.
      if !selectsAllTexts {
        contextMenu.addItem(
          .init(
            title: shareActionTitle,
            action: #selector(share(_:)),
            keyEquivalent: ""
          )
        )
        contextMenu.addItem(.separator())
      }
      contextMenu.addItem(
        .init(
          title: copyActionTitle,
          action: #selector(copy(_:)),
          keyEquivalent: ""
        )
      )

      // Graphite patch 49: Share and Copy are of this text, wherever the keyboard is. A right click does not move it, and
      // without a target the items went to the view that has it, whose own selection has just ended.
      for item in contextMenu.items where item.target == nil && !item.isSeparatorItem { item.target = self }

      // Graphite patch 59: a host's own items for the selection come after Copy; none for a selection of every text, which
      // reaches beyond this one.
      if !selectsAllTexts, let selectionMenu, let selection = model.selectionInText() {
        let hostItems = selectionMenu.items(selection)
        if !hostItems.isEmpty { contextMenu.addItem(.separator()) }
        for hostItem in hostItems { contextMenu.addItem(hostItem) }
      }

      return contextMenu
    }

    private func modifySelection(
      _ transform: (_ position: TextPosition, _ anchor: TextPosition) -> TextPosition?
    ) {
      guard let selectedRange = model.selectedRange else {
        return
      }

      // set anchor on first move
      let heldAnchor = selectionAnchor ?? model.hold(selectedRange.start)
      selectionAnchor = heldAnchor

      // modify the non-anchor end of the selection
      let isAnchoredAtStart = heldAnchor.isSamePlace(as: model.hold(selectedRange.start))
      guard let anchor = isAnchoredAtStart ? selectedRange.start : model.position(of: heldAnchor) else {
        return
      }
      let position =
        isAnchoredAtStart
        ? selectedRange.end
        : selectedRange.start

      guard let newPosition = transform(position, anchor) else {
        return
      }
      model.selectedRange = TextRange(from: anchor, to: newPosition)

      // scroll to make the new position visible
      let caretRect = model.caretRect(for: newPosition)
      scrollToVisible(caretRect)
    }

    /// Graphite patch 49: whether the group of texts this one is in is selected as a whole.
    private var selectsAllTexts: Bool { model.coordinator?.selectsAllTexts == true }

    private func resetSelection() {
      model.selectedRange = nil
      selectionAnchor = nil
    }

    @objc private func share(_ sender: Any?) {
      guard let selectedRange = model.selectedRange else {
        return
      }

      let attributedText = model.attributedText(in: selectedRange)
      let transferableText = TransferableText(attributedString: attributedText, copiedLink: copiedLinkResolver)
      let itemProvider = NSItemProvider(object: transferableText)

      let sharingPicker = NSSharingServicePicker(items: [itemProvider])
      let rect =
        model.selectionRects(for: selectedRange)
        .last?.rect.integral ?? .zero

      sharingPicker.show(relativeTo: rect, of: self, preferredEdge: .maxY)
    }

    @objc private func copy(_ sender: Any?) {
      if selectsAllTexts {
        model.coordinator?.groupResponder?.copyAllTexts()
        return
      }

      guard let selectedRange = model.selectedRange else {
        return
      }

      let attributedText = model.attributedText(in: selectedRange)

      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()

      let formatter = Formatter(attributedText, copiedLink: copiedLinkResolver)
      pasteboard.setString(formatter.plainText(), forType: .string)
      pasteboard.setString(formatter.html(), forType: .html)
    }
  }

  /// Graphite addition: runs a host's link menu item, which AppKit calls through a target.
  @MainActor final class TextLinkMenuItemTarget: NSObject {
    private let action: @MainActor () -> Void

    private init(action: @escaping @MainActor () -> Void) {
      self.action = action
    }

    /// Not `perform(_:)`: `#selector(perform(_:))` names NSObject's `performSelector:`, which AppKit then sent the
    /// menu item to, and no host item ever ran.
    @objc func performLinkMenuItem(_ sender: Any?) {
      action()
    }

    /// A menu item that keeps its own target alive.
    static func menuItem(for item: TextLinkMenuItem) -> NSMenuItem {
      let target = TextLinkMenuItemTarget(action: item.action)
      let menuItem = NSMenuItem(title: item.title, action: #selector(performLinkMenuItem(_:)), keyEquivalent: "")
      menuItem.target = target
      menuItem.representedObject = target
      menuItem.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: nil)
      return menuItem
    }
  }

  extension NSTextInteractionView: NSUserInterfaceValidations {
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
      switch item.action {
      case #selector(selectAll(_:)):
        return model.hasText
      case #selector(copy(_:)):
        if selectsAllTexts { return true }
        guard let selectedRange = model.selectedRange else {
          return false
        }
        return !selectedRange.isCollapsed
      case #selector(moveRightAndModifySelection(_:)),
        #selector(moveLeftAndModifySelection(_:)),
        #selector(moveUpAndModifySelection(_:)),
        #selector(moveDownAndModifySelection(_:)),
        #selector(moveWordRightAndModifySelection(_:)),
        #selector(moveWordLeftAndModifySelection(_:)),
        #selector(moveParagraphBackwardAndModifySelection(_:)),
        #selector(moveParagraphForwardAndModifySelection(_:)):
        return model.selectedRange != nil
      default:
        return true
      }
    }
  }
#endif
