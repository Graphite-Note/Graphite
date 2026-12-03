/**
 * File: NoteAddMenuHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The iPhone's Attach button: first in the bar above the keyboard, a paperclip whose menu is the Add
 *              menu, of one level in the approved order; the iPad keeps its own paperclip menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 03/12/2026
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

    func testThePhonesAttachButtonIsFirstAndItsAddMenuIsOneLevelDeep() throws {
        let toolbar = try show(PhoneKeyboardBar(actions: actions, feedback: KeyboardBarFeedback(click: {}, playsHaptics: false),
                                                readNote: { ("", NSRange(location: 0, length: 0)) }, run: { _ in }))
        let addButton = try XCTUnwrap(buttons(in: toolbar).first { button in button.accessibilityLabel == "Attach" })
        let otherButtons = buttons(in: toolbar).filter { button in button !== addButton && !button.isHidden }
        let addFrame = addButton.convert(addButton.bounds, to: toolbar)
        XCTAssertTrue(otherButtons.allSatisfy { button in button.convert(button.bounds, to: toolbar).minX >= addFrame.maxX - 1 },
                      "Attach is the first button of the bar.")
        XCTAssertGreaterThanOrEqual(addFrame.width, 40)
        XCTAssertGreaterThanOrEqual(addFrame.height, 40)
        XCTAssertEqual(PhoneKeyboardBarButton.attach.systemImage, "paperclip")
        XCTAssertNotNil(addButton.configuration?.image)
        XCTAssertTrue(addButton.showsMenuAsPrimaryAction)
        XCTAssertEqual(addButton.preferredMenuElementOrder, .fixed, "Photos stays at the top though the menu opens upwards.")

        let sections = try XCTUnwrap(addButton.menu?.children as? [UIMenu])
        XCTAssertTrue(sections.allSatisfy { section in section.options.contains(.displayInline) }, "Sections are dividers, not submenus.")
        let titles = sections.map { section in section.children.map { element in (element as? UIAction)?.title ?? "submenu" } }
        XCTAssertEqual(titles, [["Photos", "Take Photo", "Scan Document", "Files"], ["Link to Note", "Table", "Drawing"]])
        XCTAssertNil(buttons(in: toolbar).first { button in button.accessibilityLabel == "Add" }, "The paperclip is the Add menu.")
        attachPicture(of: toolbar, named: "iPhone keyboard bar with Attach")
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
