/**
 * File: NoteAddMenuHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The iPhone's Add button: first in the bar above the keyboard, tinted as its primary action, one menu
 *              of one level in the approved order; the iPad keeps its paperclip menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class NoteAddMenuHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    func testThePhonesAddButtonIsFirstTintedAndOneLevelDeep() throws {
        let toolbar = try show(PhoneKeyboardBar(actions: actions, preferences: nil, feedback: KeyboardBarFeedback(click: {}, playsHaptics: false),
                                                readNote: { ("", NSRange(location: 0, length: 0)) }, run: { _ in }))
        let addButton = try XCTUnwrap(buttons(in: toolbar).first { button in button.accessibilityLabel == "Add" })
        let otherButtons = buttons(in: toolbar).filter { button in button !== addButton && !button.isHidden }
        let addFrame = addButton.convert(addButton.bounds, to: toolbar)
        XCTAssertTrue(otherButtons.allSatisfy { button in button.convert(button.bounds, to: toolbar).minX >= addFrame.maxX - 1 },
                      "Add is the first button of the bar.")
        XCTAssertGreaterThanOrEqual(addFrame.width, 44)
        XCTAssertGreaterThanOrEqual(addFrame.height, 44)
        XCTAssertEqual(addButton.configuration?.baseForegroundColor, .tintColor, "Add is tinted as the bar's primary action.")
        XCTAssertTrue(addButton.showsMenuAsPrimaryAction)
        XCTAssertEqual(addButton.preferredMenuElementOrder, .fixed, "Photos stays at the top though the menu opens upwards.")

        let sections = try XCTUnwrap(addButton.menu?.children as? [UIMenu])
        XCTAssertTrue(sections.allSatisfy { section in section.options.contains(.displayInline) }, "Sections are dividers, not submenus.")
        let titles = sections.map { section in section.children.map { element in (element as? UIAction)?.title ?? "submenu" } }
        XCTAssertEqual(titles, [["Photos", "Take Photo", "Scan Document", "Files"], ["Link to Note", "Table", "Drawing"]])
        XCTAssertNil(buttons(in: toolbar).first { button in button.accessibilityLabel == "Attach" }, "The paperclip is the Add menu now.")
        attachPicture(of: toolbar, named: "iPhone keyboard bar with Add")
    }

    func testTheIPadKeepsItsPaperclipMenu() throws {
        let toolbar = try show(EditorKeyboardToolbar(actions: actions, run: { _ in }))
        XCTAssertNil(buttons(in: toolbar).first { button in button.accessibilityLabel == "Add" })
        XCTAssertNotNil(buttons(in: toolbar).first { button in button.accessibilityLabel == "Attach" })
    }

    // MARK: Hosting

    private var actions: EditorActions {
        var actions = EditorActions()
        actions.choosePhoto = {}
        actions.takePhoto = {}
        actions.scanDocument = {}
        actions.attach = {}
        actions.draw = {}
        return actions
    }

    private func show(_ toolbar: UIView) throws -> UIView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 200)
        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        window.rootViewController = controller
        toolbar.frame = CGRect(x: 0, y: 100, width: 402, height: toolbar.intrinsicContentSize.height)
        controller.view.addSubview(toolbar)
        window.makeKeyAndVisible()
        self.window = window
        toolbar.layoutIfNeeded()
        return toolbar
    }

    private func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { child in ((child as? UIButton).map { [$0] } ?? []) + buttons(in: child) }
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
