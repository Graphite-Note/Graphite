/**
 * File: PhoneKeyboardBar.swift
 * ----------------------------
 * Layer: UI
 * Description: The iPhone's bar above the keyboard: a rounded glass bar floating like the keyboard, Add first, the
 *              buttons a person chose in fixed places in a row that scrolls sideways, a place of its own for the context
 *              button of a list, a table or a link, and Hide Keyboard at its end.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import Observation
import GraphiteCore

/// The iPhone's bar above the keyboard. Its buttons never move: Add stays first, the chosen
/// buttons keep their places in the order chosen in Settings › Editor › Keyboard Bar, the row
/// scrolls sideways when they do not fit, and a chevron at its end says that it continues. The one
/// button that comes and goes, for a list, a table or a link at the cursor, has its own place
/// before Hide Keyboard, kept empty while it is away, so the row's width, the chevron and every chosen
/// button stay where they are in every context (the iPhone review of 2026-12-02: inside a list, Link
/// went past the row's end and the chevron moved). A long press on Undo offers Redo.
final class PhoneKeyboardBar: UIInputView, UIInputViewAudioFeedback, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    /// The glass bar's height, and the room around it.
    static let barHeight: CGFloat = 48
    static let height: CGFloat = barHeight + 8
    /// The keyboard's own side margins on an iPhone with iOS 26 and later.
    static let sideMargin: CGFloat = 6

    let run: (EditorCommand) -> Void
    let actions: EditorActions
    /// What the note holds and where its selection is, read when the cursor moves.
    let readNote: () -> (text: NSString, selection: NSRange)
    /// Whether the note has an undone change to redo, read when Undo's long press opens its menu.
    let canRedo: () -> Bool
    let feedback: KeyboardBarFeedback
    private let preferences: KeyboardBarPreferences?
    let glass = UIVisualEffectView(effect: UIGlassEffect())
    let scrollView = UIScrollView()
    let rowStack = UIStackView()
    let moreButton = KeyboardBarHintButton()
    let contextButton = UIButton(configuration: .plain())
    let trailingStack = UIStackView()
    private(set) var addButton: UIButton!
    var itemButtons: [KeyboardBarItem: UIButton] = [:]
    var state = KeyboardBarSelectionState.empty
    /// The table the cursor was last in, shared with the table menu and the edit menu's Format.
    let tableContextCache = KeyboardBarTableContextCache()
    private(set) var builtLayout: KeyboardBarLayout
    private lazy var hapticPlayer = HapticPlayer(view: self, currentSeconds: { MarkdownTextView.currentUptime })

    var enableInputClicksWhenVisible: Bool { true }

    init(actions: EditorActions, preferences: KeyboardBarPreferences?, feedback: KeyboardBarFeedback? = nil,
         readNote: @escaping () -> (text: NSString, selection: NSRange), canRedo: @escaping () -> Bool = { true },
         run: @escaping (EditorCommand) -> Void) {
        self.actions = actions
        self.canRedo = canRedo
        self.preferences = preferences
        self.feedback = feedback ?? .system
        self.readNote = readNote
        self.run = run
        builtLayout = preferences?.layout ?? .standard
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear
        addButton = NoteAddMenuButton.make(actions: actions, run: { [weak self] command in self?.perform(command, changesText: true) }) { [weak self] in
            self?.playHaptic()
        }
        buildGlass()
        buildRow()
        buildTrailingGroup()
        activateLayout()
        rebuildItems()
        followLayoutChanges()
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(openCustomization(_:)))
        longPress.minimumPressDuration = 0.6
        longPress.delegate = self
        glass.addGestureRecognizer(longPress)
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (bar: PhoneKeyboardBar, _) in bar.updateUndoAndRedoVisibility() }
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.layoutIfNeeded()
        updateMoreHint()
    }

    // MARK: Building

    private func buildGlass() {
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        addSubview(glass)
    }

    private func buildRow() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.decelerationRate = .fast
        rowStack.axis = .horizontal
        rowStack.alignment = .center
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(rowStack)
        glass.contentView.addSubview(addButton)
        glass.contentView.addSubview(scrollView)
    }

    private func buildTrailingGroup() {
        trailingStack.axis = .horizontal
        trailingStack.alignment = .center
        trailingStack.translatesAutoresizingMaskIntoConstraints = false
        moreButton.addAction(UIAction { [weak self] _ in self?.scrollToNextButtons() }, for: .touchUpInside)
        configureContextButton()
        let hideKeyboard = makeButton(title: "Hide Keyboard", systemImage: "keyboard.chevron.compact.down")
        hideKeyboard.addAction(UIAction { [weak self] _ in self?.perform(.dismissKeyboard, changesText: false) }, for: .touchUpInside)
        for view in [moreButton, contextButton, Self.makeSeparator(), hideKeyboard] { trailingStack.addArrangedSubview(view) }
        glass.contentView.addSubview(trailingStack)
    }

    private func activateLayout() {
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.sideMargin),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.sideMargin),
            glass.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            glass.heightAnchor.constraint(equalToConstant: Self.barHeight),
            addButton.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 2),
            // 44 points like every other button, so six chosen buttons fit beside it on an iPhone held upright.
            addButton.widthAnchor.constraint(equalToConstant: 44),
            addButton.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor),
            scrollView.leadingAnchor.constraint(equalTo: addButton.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingStack.leadingAnchor),
            scrollView.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
            rowStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            rowStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            rowStack.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor),
            trailingStack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -2),
            trailingStack.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    /// Lays out the chosen buttons again, after Settings changed them.
    func rebuildItems() {
        for view in rowStack.arrangedSubviews {
            rowStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        itemButtons = [:]
        for item in builtLayout.shownItems where isOffered(item) {
            let button = makeItemButton(item)
            itemButtons[item] = button
            rowStack.addArrangedSubview(button)
        }
        updateUndoAndRedoVisibility()
        showState(state)
    }

    /// Template needs the Templates feature; every other button is always offered.
    private func isOffered(_ item: KeyboardBarItem) -> Bool {
        item != .template || actions.insertTemplate != nil
    }

    /// Follows the choice made in Settings while the bar is shown.
    private func followLayoutChanges() {
        guard let preferences else { return }
        withObservationTracking { _ = preferences.layout } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let preferences = self.preferences else { return }
                if preferences.layout != self.builtLayout {
                    self.builtLayout = preferences.layout
                    self.rebuildItems()
                }
                self.followLayoutChanges()
            }
        }
    }

    /// Undo and Redo show while the note's toolbar has none: in a compact width, not on iPhone Duo's open screen.
    private func updateUndoAndRedoVisibility() {
        let isShown = traitCollection.horizontalSizeClass != .regular
        itemButtons[.undo]?.isHidden = !isShown
        itemButtons[.redo]?.isHidden = !isShown
    }

    // MARK: Taps

    /// Runs a command with the keyboard's click, and its haptic when the note changes.
    func perform(_ command: EditorCommand, changesText: Bool) {
        feedback.click()
        if changesText { playHaptic() }
        run(command)
        noteDidChange()
    }

    func playHaptic() {
        guard feedback.playsHaptics else { return }
        hapticPlayer.play(.commit, at: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    /// Reads the cursor's marks and context again, after the selection or the text changed.
    func noteDidChange() {
        let note = readNote()
        let newState = KeyboardBarSelectionState.state(in: note.text, selection: note.selection, tableCache: tableContextCache)
        guard newState != state else { return }
        showState(newState)
    }

    /// A long press on Undo is its own, for Redo; on any other place of the bar it opens the bar's settings.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let undoButton = itemButtons[.undo], let touchedView = touch.view else { return true }
        return !touchedView.isDescendant(of: undoButton)
    }

    @objc private func openCustomization(_ recognizer: UILongPressGestureRecognizer) {
        // The bar lives in the keyboard's own window; the sheet is presented over the app's.
        guard recognizer.state == .began, let preferences, var presenter = window?.windowScene?.keyWindow?.rootViewController else { return }
        while let presented = presenter.presentedViewController { presenter = presented }
        let page = UIHostingController(rootView: NavigationStack { KeyboardBarSettingsPage(preferences: preferences, showsDoneButton: true) })
        page.sheetPresentationController?.detents = [.medium(), .large()]
        // The keyboard would stand over the sheet; a tap in the note brings it back.
        presenter.view.window?.endEditing(true)
        presenter.present(page, animated: true)
    }

    // MARK: The hint that the row continues

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateMoreHint() }

    /// Leaves the row at rest with a whole button at its leading edge.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.x = KeyboardBarRowSnapping.restingOffset(for: targetContentOffset.pointee.x, buttonEdges: buttonLeadingEdges,
                                                                            maximumOffset: maximumOffset)
    }

    private var buttonLeadingEdges: [CGFloat] {
        rowStack.arrangedSubviews.filter { view in !view.isHidden }.map { view in view.frame.minX }
    }

    private var maximumOffset: CGFloat { max(scrollView.contentSize.width - scrollView.bounds.width, 0) }

    /// The chevron shows while buttons wait past the row's end, and fades at the end; it keeps its
    /// place either way, so the row's width never changes with it.
    private func updateMoreHint() {
        let hasMore = maximumOffset - scrollView.contentOffset.x > 1
        moreButton.alpha = hasMore ? 1 : 0
        moreButton.isEnabled = hasMore
        moreButton.accessibilityElementsHidden = !hasMore
    }

    /// The chevron's tap: the next buttons, a row's width further, a whole button at the leading edge.
    private func scrollToNextButtons() {
        feedback.click()
        let target = KeyboardBarRowSnapping.restingOffset(for: scrollView.contentOffset.x + scrollView.bounds.width * 0.8,
                                                          buttonEdges: buttonLeadingEdges, maximumOffset: maximumOffset)
        scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: !GraphiteMotion.isReduced)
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

/// The chevron at the row's end: narrow to look at, 44 points to touch.
final class KeyboardBarHintButton: UIButton {
    override init(frame: CGRect) {
        super.init(frame: frame)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "chevron.compact.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        configuration.baseForegroundColor = .secondaryLabel
        configuration.contentInsets = .zero
        self.configuration = configuration
        accessibilityLabel = "More Buttons"
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 22), heightAnchor.constraint(equalToConstant: 44)])
    }

    required init?(coder: NSCoder) { nil }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -11, dy: 0).contains(point)
    }
}
#endif
