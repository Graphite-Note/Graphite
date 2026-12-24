/**
 * File: PhoneKeyboardBar.swift
 * ----------------------------
 * Layer: UI
 * Description: The iPhone's bar above the keyboard: one glass capsule of seven fixed buttons (Attach, Commands, Link
 *              to Note, Undo, Redo, Aa and the block button) and Hide Keyboard in a round glass button of its own; Aa
 *              and the block button put the writing panels in the keyboard's place.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The iPhone's bar above the keyboard. Its seven buttons never move and the bar never scrolls: Attach, Commands, Link
/// to Note, Undo, Redo, Aa and the block button, whose symbol names the block at the cursor (¶, H2, a list, a quote, a
/// table). Aa and the block button show the writing panels where the keyboard is, at its height, and light while their
/// page shows; tapping the lit button again, or the note's text, brings the keyboard back. Hide Keyboard stands apart,
/// in a round glass button to the right, drawn as the system's keyboard-down symbol rather than an × that reads as
/// closing the note (the review of 2026-12-03), and hides the keyboard or a panel alike.
final class PhoneKeyboardBar: UIInputView, UIInputViewAudioFeedback {
    /// The glass bar's height, and the room around it.
    static let barHeight: CGFloat = 48
    static let height: CGFloat = barHeight + 8
    /// The keyboard's own side margins on an iPhone with iOS 26 and later.
    static let sideMargin: CGFloat = 6
    static let gapBeforeHideKeyboard: CGFloat = 8

    let run: (EditorCommand) -> Void
    let actions: EditorActions
    /// The app's accent: a lit Aa or block button, and the block pad's drawing key.
    let accent: UIColor
    /// What the note holds and where its selection is, read when the cursor moves.
    let readNote: () -> (text: NSString, selection: NSRange)
    /// The history Undo and Redo go through; without one both are offered.
    let history: () -> UndoManager?
    /// Shows a panel in the keyboard's place, or the keyboard again for nil (`MarkdownTextView.showKeyboardPanel`).
    let presentPanel: (UIView?) -> Void
    /// The Live Preview table whose cell editor has the keyboard, nil while the note's own text has it: the block
    /// button then names the table and the block pad's table commands act on that cell.
    let editedTableCell: () -> TableCellCommandTarget?
    let feedback: KeyboardBarFeedback
    /// The note's history, for Undo's and Redo's Move Through Changes… (a long press, as on the toolbar's buttons).
    weak var undoAvailability: UndoAvailability?
    /// Whether the note's window has its bars on the side; asked of the note, as the keyboard's window has no such bars.
    var noteBarsStandOnSide: () -> Bool = { false } {
        didSet { updateUndoAndRedoVisibility() }
    }
    let glass = UIVisualEffectView(effect: UIGlassEffect())
    let hideKeyboardGlass = UIVisualEffectView(effect: UIGlassEffect())
    let buttonRow = UIStackView()
    var buttons: [PhoneKeyboardBarButton: UIButton] = [:]
    private(set) var state = KeyboardBarSelectionState.empty
    private(set) var panelState = KeyboardPanelState()
    /// The table the cursor was last in, shared with the panels and the edit menu's Format.
    let tableContextCache = KeyboardBarTableContextCache()
    /// The panels, built the first time Aa or the block button is tapped.
    private(set) var panels: KeyboardPanelsView?
    /// The page in the keyboard's place, nil while the keyboard shows.
    private(set) var shownPanel: KeyboardPanelPage?
    private(set) var isSelectionMode = false
    /// While the cursor is in a formula and Math Snippets is on, Link to Note's place has a Tab key.
    var showsTabKey = false {
        didSet { if showsTabKey != oldValue { showState() } }
    }
    /// The text colour chosen last from the Aa panel's menu, for this bar's note.
    var chosenTextColorHex: String? {
        didSet { panels?.formatPanel.showTextColor(textColor) }
    }
    /// The highlight colour chosen last from the Aa panel's menu, for this bar's note; nil for the theme's own.
    var chosenHighlightColor: HighlightColor? {
        didSet { panels?.formatPanel.showHighlightColor(chosenHighlightColor) }
    }
    /// The range Select Block selected last: while the selection is still that range, the next tap selects all.
    private var lastSelectedBlock: NSRange?
    /// The size of the last keyboard frame seen without a panel, bar included.
    private var keyboardFrame: CGSize?
    /// Plays the light commit haptic of a tap that changes the note; a test gives one that records.
    lazy var hapticPlayer = HapticPlayer(view: self, currentSeconds: { MarkdownTextView.currentUptime })

    var enableInputClicksWhenVisible: Bool { true }

    init(actions: EditorActions, accent: UIColor = .tintColor, feedback: KeyboardBarFeedback? = nil,
         readNote: @escaping () -> (text: NSString, selection: NSRange),
         history: @escaping () -> UndoManager? = { nil }, presentPanel: @escaping (UIView?) -> Void = { _ in },
         editedTableCell: @escaping () -> TableCellCommandTarget? = { nil }, run: @escaping (EditorCommand) -> Void) {
        self.actions = actions
        self.accent = accent
        self.editedTableCell = editedTableCell
        self.history = history
        self.presentPanel = presentPanel
        self.feedback = feedback ?? .system
        self.readNote = readNote
        self.run = run
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear
        buildBar()
        buildHideKeyboardButton()
        activateLayout()
        addInteraction(UILargeContentViewerInteraction())
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardFrameWillChange(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (bar: PhoneKeyboardBar, _) in bar.updateUndoAndRedoVisibility() }
        // The panels' keys take their size when built: a new text size builds them again the next time one shows.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (bar: PhoneKeyboardBar, _) in
            if bar.shownPanel == nil { bar.panels = nil }
        }
        updateUndoAndRedoVisibility()
        showState()
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    // MARK: Building

    private func buildBar() {
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        addSubview(glass)
        buttonRow.axis = .horizontal
        buttonRow.distribution = .fillEqually
        buttonRow.alignment = .center
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(buttonRow)
        for button in PhoneKeyboardBarButton.allCases {
            let view = makeButton(button)
            buttons[button] = view
            buttonRow.addArrangedSubview(view)
        }
    }

    private func buildHideKeyboardButton() {
        hideKeyboardGlass.translatesAutoresizingMaskIntoConstraints = false
        hideKeyboardGlass.cornerConfiguration = .capsule()
        hideKeyboardGlass.clipsToBounds = true
        addSubview(hideKeyboardGlass)
        let hideKeyboard = Self.makeBarButton(title: "Hide Keyboard", systemImage: "keyboard.chevron.compact.down", accent: accent)
        hideKeyboard.addAction(UIAction { [weak self] _ in self?.perform(.dismissKeyboard, changesText: false) }, for: .primaryActionTriggered)
        hideKeyboardGlass.contentView.addSubview(hideKeyboard)
        NSLayoutConstraint.activate([
            hideKeyboard.centerXAnchor.constraint(equalTo: hideKeyboardGlass.contentView.centerXAnchor),
            hideKeyboard.centerYAnchor.constraint(equalTo: hideKeyboardGlass.contentView.centerYAnchor),
        ])
    }

    private func activateLayout() {
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.sideMargin),
            glass.trailingAnchor.constraint(equalTo: hideKeyboardGlass.leadingAnchor, constant: -Self.gapBeforeHideKeyboard),
            glass.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            glass.heightAnchor.constraint(equalToConstant: Self.barHeight),
            buttonRow.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 4),
            buttonRow.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -4),
            buttonRow.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
            buttonRow.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
            hideKeyboardGlass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.sideMargin),
            hideKeyboardGlass.centerYAnchor.constraint(equalTo: glass.centerYAnchor),
            hideKeyboardGlass.widthAnchor.constraint(equalToConstant: Self.barHeight),
            hideKeyboardGlass.heightAnchor.constraint(equalToConstant: Self.barHeight),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    /// Undo and Redo show while the note's toolbar has none: in a compact width, and where the bars stand on the side, whose
    /// column the keyboard shortens until Undo and Redo go into •••; not on iPhone Duo open and upright.
    private func updateUndoAndRedoVisibility() {
        let isShown = traitCollection.horizontalSizeClass != .regular || noteBarsStandOnSide()
        for button in [buttons[.undo], buttons[.redo]] where button?.isHidden != !isShown { button?.isHidden = !isShown }
    }

    // MARK: Taps

    /// Runs a command with the keyboard's click, and its haptic when the note changes.
    func perform(_ command: EditorCommand, changesText: Bool) {
        feedback.click()
        if changesText { playHaptic() }
        if case .tableCell(let tableCommand) = command, let target = editedTableCell() {
            // The table's own editor makes the change, as its cell menu does, so the edited cell's draft is kept.
            target.perform(tableCommand)
        } else {
            run(command)
        }
        noteDidChange()
    }

    func playHaptic() {
        guard feedback.playsHaptics else { return }
        hapticPlayer.play(.commit, at: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    /// Reads the cursor's marks, block and context again, after the selection or the text changed.
    func noteDidChange() {
        let note = readNote(), selection = currentSelection
        var newPanelState: KeyboardPanelState
        if let target = editedTableCell(), let cell = target.cell {
            newPanelState = KeyboardPanelState(selection: KeyboardBarSelectionState(block: .table, tableCell: cell.position,
                                                                                    hasSelection: selection.length > 0))
            newPanelState.isSelectionMode = isSelectionMode
            newPanelState.selectsAllNext = lastSelectedBlock == selection && selection.length > 0
            newPanelState.availableTableCommands = Set(TableCellCommand.allCases.filter(target.isAvailable))
            newPanelState.chosenTableCommands = Set(TableCellCommand.allCases.filter { command in command.isChosen(at: cell.position, in: cell.table) })
        } else {
            newPanelState = notePanelState(note)
        }
        let selectionChanged = newPanelState.selection != state
        state = newPanelState.selection
        panelState = newPanelState
        if selectionChanged { showState() }
        updateUndoAndRedo()
        panels?.update(newPanelState)
    }

    /// What the panels show for the note's own cursor, with the table commands of a table's source line it is on.
    private func notePanelState(_ note: (text: NSString, selection: NSRange)) -> KeyboardPanelState {
        let selection = KeyboardBarSelectionState.state(in: note.text, selection: note.selection, tableCache: tableContextCache,
                                                        paletteHexByName: paletteHexByName)
        var state = KeyboardPanelState(selection: selection, isSelectionMode: isSelectionMode,
                                       selectsAllNext: lastSelectedBlock == note.selection && note.selection.length > 0)
        if selection.tableCell != nil, let cell = KeyboardBarTableContext.cell(at: note.selection.location, in: note.text, cache: tableContextCache) {
            state.availableTableCommands = Set(TableCellCommand.allCases.filter { command in command.isAvailable(at: cell.position, in: cell.table) })
            state.chosenTableCommands = Set(TableCellCommand.allCases.filter { command in command.isChosen(at: cell.position, in: cell.table) })
        }
        return state
    }

    // MARK: Panels

    /// Whether the panels stand in the keyboard's place with both pages on the screen (`KeyboardPanelArrangement`).
    var showsBothPanels: Bool { shownPanel != nil && panels?.arrangement == .bothPages }

    /// Aa and the block button: their page in the keyboard's place, or the keyboard again when it already shows.
    func togglePanel(_ page: KeyboardPanelPage) {
        feedback.click()
        guard shownPanel != page, !showsBothPanels else { return showKeyboard() }
        let panels = self.panels ?? KeyboardPanelsView(owner: self, height: panelHeight)
        self.panels = panels
        panels.setHeight(panelHeight)
        panels.update(panelState)
        panels.show(page, animated: shownPanel != nil)
        shownPanel = page
        presentPanel(panels)
        lightPanelButtons()
    }

    /// The keyboard again in the panel's place; selection mode ends with the panel.
    func showKeyboard() {
        guard shownPanel != nil else { return }
        endSelectionMode()
        shownPanel = nil
        presentPanel(nil)
        lightPanelButtons()
    }

    /// The text gave up the keyboard while a panel showed; the next edit starts with the keyboard.
    func panelDidClose() {
        endSelectionMode()
        shownPanel = nil
        lightPanelButtons()
    }

    /// A swipe or a dot turned the panels: the matching button lights.
    func panelsDidTurn(to page: KeyboardPanelPage) {
        guard shownPanel != nil else { return }
        shownPanel = page
        lightPanelButtons()
    }

    var panelHeight: CGFloat {
        KeyboardPanelHeight.height(keyboardFrame: keyboardFrame, barHeight: Self.height, width: bounds.width,
                                   isSideways: traitCollection.verticalSizeClass == .compact)
    }

    override func layoutSubviews() {
        // iPhone Duo turned while typing keeps its width class, and its bars change sides: the bar's width changes then.
        updateUndoAndRedoVisibility()
        super.layoutSubviews()
        // The phone was turned with a panel up: the panel takes the height it has that way round.
        if shownPanel != nil { panels?.setHeight(panelHeight) }
    }

    /// Remembers the keyboard's height while no panel stands in its place, counting only the part on the screen (a
    /// hardware keyboard leaves the bar alone there).
    @objc private func keyboardFrameWillChange(_ notification: Notification) {
        guard shownPanel == nil, let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let screen = (notification.object as? UIScreen) ?? window?.windowScene?.screen else { return }
        let visibleHeight = min(frame.height, max(0, screen.bounds.maxY - frame.minY))
        guard visibleHeight > Self.height else { return }
        keyboardFrame = CGSize(width: frame.width, height: visibleHeight)
    }

    // MARK: Selection mode

    /// The selection the panels' keys act on: that of the table cell being edited, else the note's.
    private var currentSelection: NSRange {
        guard editedTableCell() != nil, let cellText = TableCellTextField.focusedField else { return readNote().selection }
        return cellText.selectedRange
    }

    /// The block pad's A: its pads move the selection's start and end. Turned off, the selection collapses to its end.
    func toggleSelectionMode() {
        feedback.click()
        if isSelectionMode {
            endSelectionMode()
        } else {
            isSelectionMode = true
        }
        noteDidChange()
    }

    private func endSelectionMode() {
        guard isSelectionMode else { return }
        isSelectionMode = false
        lastSelectedBlock = nil
        if currentSelection.length > 0 { run(.key(.moveCursor(.right))) }
        noteDidChange()
    }

    /// Selects the block at the cursor; tapped again while that block is still selected, the whole note.
    func selectBlockOrAll() {
        if let lastSelectedBlock, lastSelectedBlock == currentSelection {
            self.lastSelectedBlock = nil
            perform(.key(.selectAll), changesText: false)
        } else {
            perform(.key(.selectBlock), changesText: false)
            lastSelectedBlock = currentSelection
            noteDidChange()
        }
    }

}

/// The keyboard's own feedback for the bar's taps: its click, which follows the person's keyboard
/// click setting (`UIDevice.playInputClick` with `enableInputClicksWhenVisible`), and a light haptic
/// when the note changes, which follows System Haptics. A process that hosts tests makes no sound.
@MainActor
struct KeyboardBarFeedback {
    let click: @MainActor () -> Void
    let playsHaptics: Bool

    static var system: KeyboardBarFeedback {
        KeyboardBarFeedback(click: {
            guard AudioOutputRoute.thisProcess == .speakers else { return }
            UIDevice.current.playInputClick()
        }, playsHaptics: true)
    }
}
#endif
