/**
 * File: PhoneKeyboardBarHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPhone's keyboard bar in a window: rounded glass with the keyboard's margins, buttons in the label
 *              colour marked where they apply, a chevron that says the row continues, the chosen order, the context
 *              button in its own place, and the keyboard's click on each tap.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class PhoneKeyboardBarHostedTests: XCTestCase {
    private var window: UIWindow?
    private var noteText: NSString = ""
    private var noteSelection = NSRange(location: 0, length: 0)
    private var ranCommands: [EditorCommand] = []
    private var clickCount = 0

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    func testTheBarFloatsAsRoundedGlassWithTheKeyboardsSideMarginsInLightAndDark() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let bar = try showBar(width: 402, style: style)
            let glass = try XCTUnwrap(descendants(of: bar, matching: UIVisualEffectView.self).first)
            XCTAssertTrue(glass.effect is UIGlassEffect, "Glass, not a flat strip.")
            let frame = glass.convert(glass.bounds, to: bar)
            XCTAssertEqual(frame.minX, PhoneKeyboardBar.sideMargin, accuracy: 0.5)
            XCTAssertEqual(frame.maxX, bar.bounds.width - PhoneKeyboardBar.sideMargin, accuracy: 0.5)
            XCTAssertEqual(bar.backgroundColor, .clear, "Nothing is drawn edge to edge behind the glass.")
            attachPicture(of: window ?? bar, named: "iPhone keyboard bar, \(style == .dark ? "dark" : "light")")
        }
    }

    func testButtonsAreInTheLabelColourAndMarkTheMarksAndHeadingAtTheSelection() throws {
        noteText = "## Title with **bold** word"
        noteSelection = NSRange(location: noteText.range(of: "bold").location + 1, length: 0)
        let bar = try showBar(width: 402)
        bar.noteDidChange()
        let bold = try button("Bold", in: bar)
        let italic = try button("Italic", in: bar)
        XCTAssertEqual(italic.configuration?.baseForegroundColor, .label, "Not the grey of a disabled button.")
        XCTAssertTrue(bold.isSelected)
        XCTAssertFalse(italic.isSelected)
        XCTAssertNotEqual(bold.configuration?.background.backgroundColor, .clear, "An applied mark sits on a fill.")
        let heading = try button("Heading", in: bar)
        XCTAssertEqual(heading.configuration?.attributedTitle.map { title in String(title.characters) }, "H2", "The heading control names the level.")
        XCTAssertEqual(heading.accessibilityValue, "Heading 2")
        attachPicture(of: window ?? bar, named: "Bold and H2 marked at the cursor")
        noteText = "Plain line"
        noteSelection = NSRange(location: 2, length: 0)
        bar.noteDidChange()
        XCTAssertEqual(heading.configuration?.attributedTitle.map { title in String(title.characters) }, "H")
        XCTAssertFalse(bold.isSelected)
    }

    /// HUNT-144 on the new bar: Undo, Heading, Bold, Italic and Checklist fit the first screen of an iPhone held upright,
    /// whole and undimmed, beside the context button's place; a chevron, not a fade, says more buttons wait, and goes at
    /// the row's end.
    func testTheRowShowsFiveWholeButtonsAndAChevronWhileItContinues() throws {
        let bar = try showBar(width: 402)
        let scrollView = try XCTUnwrap(descendants(of: bar, matching: UIScrollView.self).first)
        let rowButtons = descendants(of: scrollView, matching: UIButton.self).filter { button in !button.isHidden }
            .sorted { leftButton, rightButton in leftButton.convert(leftButton.bounds, to: scrollView).minX < rightButton.convert(rightButton.bounds, to: scrollView).minX }
        let wholeOnFirstScreen = rowButtons.filter { button in button.convert(button.bounds, to: scrollView).maxX <= scrollView.bounds.width + 0.5 }
        XCTAssertEqual(wholeOnFirstScreen.compactMap(\.accessibilityLabel), ["Undo", "Heading", "Bold", "Italic", "Checklist"])
        XCTAssertNil(scrollView.layer.mask, "No fade dims a button.")
        XCTAssertNil(scrollView.superview?.layer.mask, "No fade dims a button.")
        let more = try button("More Buttons", in: bar)
        XCTAssertEqual(more.alpha, 1)
        XCTAssertGreaterThanOrEqual(more.bounds.insetBy(dx: -11, dy: 0).width, 44, "The chevron is a 44-point target.")
        more.sendActions(for: .touchUpInside)
        XCTAssertEqual(clickCount, 1, "The chevron clicks as a key does.")
        scrollView.setContentOffset(CGPoint(x: scrollView.contentSize.width - scrollView.bounds.width, y: 0), animated: false)
        bar.layoutIfNeeded()
        XCTAssertEqual(more.alpha, 0, "At the row's end nothing waits.")
        XCTAssertFalse(more.isEnabled)
        XCTAssertTrue(try button("Hide Keyboard", in: bar).isDescendant(of: scrollView) == false, "Hide Keyboard never scrolls away.")
    }

    func testTheChosenOrderLaysOutTheBarAndAChangeInSettingsLaysItOutAgain() async throws {
        let suiteName = "PhoneKeyboardBarHostedTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = KeyboardBarPreferences(defaults: defaults)
        preferences.layout = KeyboardBarLayout(shownItems: [.task, .bold])
        let bar = try showBar(width: 402, preferences: preferences)
        XCTAssertEqual(rowLabels(in: bar), ["Checklist", "Bold"])
        preferences.layout = KeyboardBarLayout(shownItems: [.bold, .task, .italic])
        try await waitUntil("the bar laid out in the new order", timeoutSeconds: 3) { self.rowLabels(in: bar) == ["Bold", "Checklist", "Italic"] }
    }

    /// The context button has its own place before Hide Keyboard, kept while it is away: a list, a table or a link at the
    /// cursor shows it, and no chosen button moves, nor the row's end, nor the chevron (the iPhone review of 2026-12-02: in
    /// a list Link went past the row's end and the chevron moved).
    func testTheContextButtonAppearsInItsOwnPlaceForAListATableAndALink() throws {
        noteText = "Plain line"
        let bar = try showBar(width: 402)
        bar.noteDidChange()
        let context = try XCTUnwrap(descendants(of: bar, matching: UIButton.self).first { button in button === bar.contextButton })
        XCTAssertEqual(context.alpha, 0)
        XCTAssertFalse(context.isEnabled)
        XCTAssertFalse(context.isAccessibilityElement, "VoiceOver does not stop on the empty place.")
        let framesBefore = rowFrames(in: bar)
        let visibleRowBefore = bar.scrollView.convert(bar.scrollView.bounds, to: bar)
        let chevronBefore = bar.moreButton.convert(bar.moreButton.bounds, to: bar)
        let contextPlace = context.convert(context.bounds, to: bar)
        let cases = [("- [ ] milk", "mil", "List Options"), ("| A | B |\n| --- | --- |\n| 1 | 2 |", "| 2", "Table Options"),
                     ("See [[Recipes]] now", "Recip", "Link Options")]
        for (text, cursorAt, label) in cases {
            noteText = text as NSString
            noteSelection = NSRange(location: noteText.range(of: cursorAt).location + 1, length: 0)
            bar.noteDidChange()
            bar.layoutIfNeeded()
            XCTAssertEqual(context.alpha, 1, label)
            XCTAssertTrue(context.isEnabled, label)
            XCTAssertEqual(context.accessibilityLabel, label)
            XCTAssertEqual(context.convert(context.bounds, to: bar), contextPlace, "\(label): in the place kept for it.")
            XCTAssertEqual(bar.scrollView.convert(bar.scrollView.bounds, to: bar), visibleRowBefore, "\(label): the row shows as much as before.")
            XCTAssertEqual(bar.moreButton.convert(bar.moreButton.bounds, to: bar), chevronBefore, "\(label): the chevron stays.")
            XCTAssertNotNil(context.menu, label)
            for (frame, frameBefore) in zip(rowFrames(in: bar), framesBefore) {
                XCTAssertEqual(frame.minX, frameBefore.minX, accuracy: 0.5, "\(label): no chosen button moved.")
                XCTAssertEqual(frame.minY, frameBefore.minY, accuracy: 0.5, "\(label): no chosen button moved.")
            }
            attachPicture(of: window ?? bar, named: label)
        }
    }

    /// Undo is one tap, and its long press offers Redo, which the second page has too; the bar's own long press leaves Undo
    /// to its menu.
    func testUndoIsOneTapAndItsLongPressOffersRedo() throws {
        var canRedo = false
        let bar = try showBar(width: 402, canRedo: { canRedo })
        let undo = try button("Undo", in: bar)
        XCTAssertFalse(undo.showsMenuAsPrimaryAction, "A tap undoes.")
        XCTAssertNotNil(undo.menu, "A long press shows a menu.")
        undo.sendActions(for: .touchUpInside)
        XCTAssertEqual(ranCommands.count, 1)
        guard case .undo = ranCommands[0] else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertEqual(bar.redoAction().title, "Redo")
        XCTAssertTrue(bar.redoAction().attributes.contains(.disabled), "Nothing to redo.")
        canRedo = true
        XCTAssertFalse(bar.redoAction().attributes.contains(.disabled))
        XCTAssertTrue(rowLabels(in: bar).contains("Redo"), "Redo is in the row too, past the first page.")
    }

    func testEveryTapClicksAsAKeyAndRunsItsCommand() throws {
        var templateOpenings = 0
        var actions = EditorActions()
        actions.insertTemplate = { templateOpenings += 1 }
        let bar = try showBar(width: 402, actions: actions)
        XCTAssertTrue(bar.enableInputClicksWhenVisible, "The keyboard's click plays for the bar's taps.")
        try button("Bold", in: bar).sendActions(for: .touchUpInside)
        try button("Checklist", in: bar).sendActions(for: .touchUpInside)
        try button("Template", in: bar).sendActions(for: .touchUpInside)
        try button("Hide Keyboard", in: bar).sendActions(for: .touchUpInside)
        XCTAssertEqual(clickCount, 4)
        XCTAssertEqual(templateOpenings, 1)
        XCTAssertEqual(ranCommands.count, 3)
        guard case .wrap(let opening, _) = ranCommands[0], case .task = ranCommands[1], case .dismissKeyboard = ranCommands[2] else {
            return XCTFail("Ran \(ranCommands)")
        }
        XCTAssertEqual(opening, "**")
    }

    func testWithoutTemplatesTheBarOffersNoTemplateButton() throws {
        let bar = try showBar(width: 402)
        XCTAssertFalse(rowLabels(in: bar).contains("Template"))
    }

    // MARK: Hosting

    private func showBar(width: CGFloat, style: UIUserInterfaceStyle = .light, actions: EditorActions = EditorActions(),
                         preferences: KeyboardBarPreferences? = nil, canRedo: @escaping () -> Bool = { true }) throws -> PhoneKeyboardBar {
        window?.isHidden = true
        let feedback = KeyboardBarFeedback(click: { [weak self] in self?.clickCount += 1 }, playsHaptics: false)
        let bar = PhoneKeyboardBar(actions: actions, preferences: preferences, feedback: feedback,
                                   readNote: { [unowned self] in (self.noteText, self.noteSelection) },
                                   canRedo: canRedo) { [weak self] command in self?.ranCommands.append(command) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 200)
        window.overrideUserInterfaceStyle = style
        window.traitOverrides.horizontalSizeClass = .compact
        let controller = UIViewController()
        // A page of text behind the bar, as the note is behind the keyboard.
        controller.view.backgroundColor = .systemBackground
        let note = UILabel(frame: CGRect(x: 16, y: 80, width: width - 32, height: 120))
        note.text = "The note's text runs behind the floating bar, as it does behind the keyboard."
        note.numberOfLines = 0
        controller.view.addSubview(note)
        window.rootViewController = controller
        bar.frame = CGRect(x: 0, y: 100, width: width, height: PhoneKeyboardBar.height)
        controller.view.addSubview(bar)
        window.makeKeyAndVisible()
        self.window = window
        bar.layoutIfNeeded()
        return bar
    }

    private func button(_ label: String, in view: UIView) throws -> UIButton {
        try XCTUnwrap(descendants(of: view, matching: UIButton.self).first { button in button.accessibilityLabel == label }, label)
    }

    private func rowLabels(in bar: PhoneKeyboardBar) -> [String] {
        bar.rowStack.arrangedSubviews.compactMap { view in view.isHidden ? nil : view.accessibilityLabel }
    }

    private func rowFrames(in bar: PhoneKeyboardBar) -> [CGRect] {
        bar.rowStack.arrangedSubviews.map { view in view.convert(view.bounds, to: bar) }
    }

    private func descendants<View: UIView>(of view: UIView, matching type: View.Type) -> [View] {
        view.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }

    private func attachPicture(of view: UIView, named name: String) {
        let picture = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
