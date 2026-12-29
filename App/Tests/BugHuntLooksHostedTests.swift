/**
 * File: BugHuntLooksHostedTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Hosted tests of bug hunt items that waited for a look on an iPhone or an iPad: the phone's bottom bar,
 *              its command palette, a note's More menu, a PDF's pages, the keyboard bar, Settings at the largest text,
 *              stopping a scan being prepared, the locked PDF's prompt and the author written into a PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

/// Run on the iPhone simulator for the phone's items and on the iPad simulator for the others; a test that is for one
/// kind of device returns on the other. Each test checks what it can by itself, attaches pictures of its window, and
/// asks for a picture of the whole simulator screen (menus and the keyboard included) when a watcher is running
/// (`requestLook(named:)`). Nothing here plays sound.
@MainActor
final class BugHuntLooksHostedTests: SettingsHostedTestCase {
    private func makeVault(files: [String: String]) throws -> URL {
        try TemporaryVault.make(prefix: "BugHuntLooks", files: files, for: self).root
    }

    /// The window a phone gives: the whole screen on the iPhone simulator, an iPhone 17 Pro Max's on the iPad's.
    private func hostAsOnAPhone(_ view: some View) throws -> UIHostingController<AnyView> {
        try host(view, size: isPhone ? nil : CGSize(width: 440, height: 956), horizontalSizeClass: .compact)
    }

    private func attachPicture(named name: String) {
        guard let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Asks a watcher outside the simulator for a picture of its whole screen and waits until it is taken. A watcher
    /// says it is there by a file `look-watcher` in the app's caches folder; without one, nothing is asked.
    private func requestLook(named name: String) async throws {
        attachPicture(named: name)
        guard let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("look-watcher").path) else { return }
        let request = folder.appendingPathComponent("look-request")
        try Data(name.utf8).write(to: request)
        try await waitUntil("the picture \(name) is taken", timeoutSeconds: 20) { !FileManager.default.fileExists(atPath: request.path) }
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }

    /// An element of any window of the scene: an open menu is drawn in a window of its own.
    private func elementInAnyWindow(_ description: String, matching matches: @escaping (NSObject) -> Bool) async throws -> (element: NSObject, window: UIWindow) {
        var found: (NSObject, UIWindow)?
        try await waitUntil(description, timeoutSeconds: 15) {
            let windows = self.window?.windowScene?.windows ?? []
            found = windows.reversed().lazy.compactMap { shown in self.accessibilityElements(in: shown).first(where: matches).map { element in (element, shown) } }.first
            return found != nil
        }
        let (element, shownWindow) = try XCTUnwrap(found, description)
        return (element, shownWindow)
    }

    /// A finger's tap in the middle of `element`, delivered to the window that draws it.
    private func tapAsAFinger(on element: NSObject, in shownWindow: UIWindow) async {
        let frame = shownWindow.convert(element.accessibilityFrame, from: shownWindow.screen.coordinateSpace)
        let touches = SynthesizedTouches(window: shownWindow)
        touches.begin(at: [CGPoint(x: frame.midX, y: frame.midY)])
        touches.end()
    }

    /// The one menu button of `view`, once `label` shows.
    private func menuButton(_ label: String, in view: UIView) async throws -> UIButton {
        var menuButtons: [UIButton] = []
        try await waitUntil("the menu button \(label)", timeoutSeconds: 15) {
            guard self.accessibilityElements(in: view).contains(where: { object in object.accessibilityLabel == label }) else { return false }
            menuButtons = Self.menuButtons(in: view)
            return !menuButtons.isEmpty
        }
        XCTAssertEqual(menuButtons.count, 1, "One menu button shows: \(menuButtons.map { button in button.accessibilityLabel ?? "no label" })")
        return try XCTUnwrap(menuButtons.last)
    }

    /// Opens the menu of the button `label` shows, without a touch: the button of a sheet that is still settling is not
    /// where its accessibility frame says, and a tap beside it closes the sheet.
    private func openMenu(_ label: String, in view: UIView) async throws {
        try await menuButton(label, in: view).performPrimaryAction()
    }

    private static func menuButtons(in view: UIView) -> [UIButton] {
        if let button = view as? UIButton, button.showsMenuAsPrimaryAction, button.window != nil, !button.isHidden { return [button] }
        return view.subviews.flatMap { subview in menuButtons(in: subview) }
    }

    /// Taps an item of the open menu once a touch at its middle reaches the menu, which it does not while the menu opens.
    private func tapMenuItem(_ label: String) async throws {
        var target: (point: CGPoint, window: UIWindow)?
        try await waitUntil("\(label) in the open menu", timeoutSeconds: 15) {
            for shown in self.window?.windowScene?.windows ?? [] {
                for object in self.accessibilityElements(in: shown) where object.accessibilityLabel == label {
                    let frame = shown.convert(object.accessibilityFrame, from: shown.screen.coordinateSpace)
                    let point = CGPoint(x: frame.midX, y: frame.midY)
                    guard !frame.isEmpty, Self.isInMenu(shown.hitTest(point, with: nil)) else { continue }
                    let isSettled = target?.point == point
                    target = (point, shown)
                    return isSettled
                }
            }
            return false
        }
        let (point, shownWindow) = try XCTUnwrap(target, label)
        let touches = SynthesizedTouches(window: shownWindow)
        touches.begin(at: [point])
        touches.end()
    }

    /// Whether a menu is drawn in any window of the scene, also one that is closing.
    private var isAMenuDrawn: Bool {
        (window?.windowScene?.windows ?? []).contains { shown in
            descendants(of: shown, matching: UIView.self).contains { view in String(describing: type(of: view)).contains("ContextMenu") }
        }
    }

    private static func isInMenu(_ view: UIView?) -> Bool {
        sequence(first: view, next: { shown in shown?.superview }).contains { shown in
            shown.map { shown in String(describing: type(of: shown)).contains("ContextMenu") } ?? false
        }
    }

    /// Opens the More menu of the document in front as a finger does.
    private func openMoreMenu(in controller: UIViewController) async throws {
        var moreButtons: [NSObject] = []
        try await waitUntil("the More button", timeoutSeconds: 15) {
            moreButtons = self.accessibilityElements(in: controller.view).filter { object in object.accessibilityLabel == "More" }
            return !moreButtons.isEmpty
        }
        // The document's own More is at the top right of the window.
        let more = try XCTUnwrap(moreButtons.min { left, right in
            (left.accessibilityFrame.minY, -left.accessibilityFrame.maxX) < (right.accessibilityFrame.minY, -right.accessibilityFrame.maxX)
        })
        let frame = more.accessibilityFrame
        await tapAsAFinger(at: CGPoint(x: frame.midX, y: frame.midY))
    }

    /// Show Pages of the open More menu. iOS 26's menu runs no entry for a synthesized tap, so the entry is run from the
    /// menu there, as the tap runs it.
    private func showPagesFromTheMoreMenu(in controller: UIViewController) async throws {
        if #available(iOS 27, *) {
            let showPages = try await elementInAnyWindow("Show Pages in the More menu") { object in object.accessibilityLabel == "Show Pages" }
            await tapAsAFinger(on: showPages.element, in: showPages.window)
        } else {
            let entry = try XCTUnwrap(MoreMenuReader().entries(in: controller).first { entry in entry.action.title == "Show Pages" })
            controller.presentedViewController?.dismiss(animated: false)
            // Until it is gone the menu is the presented controller, and would be taken for the sheet.
            try await waitUntil("the More menu is gone", timeoutSeconds: 10) { controller.presentedViewController == nil }
            entry.action.performWithSender(nil, target: nil)
        }
    }

    private func tapAsAFinger(at point: CGPoint) async {
        guard let window else { return }
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [point])
        touches.end()
    }

    private func openNote(_ path: String, in files: [String: String]) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault(files: files))
        await workspace.open(try VaultPath(path))
        return workspace
    }

    // MARK: HUNT-156: the phone's bottom bar finds a file by name

    func testOnAPhoneTheBottomBarsPageWithAMagnifierOpensFindOrCreateANote() async throws {
        let workspace = try await openNote("Lecture.md", in: ["Lecture.md": "# Lecture\n\nText.\n", "Other.md": "Other.\n"])
        let controller = try hostAsOnAPhone(GraphiteRootView(workspace: workspace))
        try await requestLook(named: "Phone bottom bar with a note open")
        let button = try await element(in: controller, "the Quick Switcher button") { object in object.accessibilityLabel == "Find Note" }
        if !button.accessibilityActivate() { await tap(button) }
        _ = try await element(in: controller, "Find, which also takes > for commands") { object in
            [object.accessibilityLabel, object.accessibilityValue, (object as? UITextField)?.placeholder].contains(QuickSwitcherPhone.prompt)
        }
        try await requestLook(named: "Phone quick switcher from the bottom bar")
    }

    // MARK: HUNT-278: the command palette on a phone

    func testOnAPhoneTheCommandPaletteShowsNoKeyShortcutsAndReachesTheKeyboard() async throws {
        let workspace = try await openNote("Lecture.md", in: ["Lecture.md": "# Lecture\n\nText.\n"])
        let controller = try hostAsOnAPhone(GraphiteRootView(workspace: workspace))
        // A phone's bottom bar has no palette button: Find's field turns into the palette on a first ">".
        let button = try await element(in: controller, "the Find button") { object in object.accessibilityLabel == "Find Note" }
        if !button.accessibilityActivate() { await tap(button) }
        var paletteField: (UIView & UITextInput)?
        try await waitUntil("Find's field takes the typing", timeoutSeconds: 10) {
            // On a phone Find's field is a text view of one line (`PaletteQueryField`).
            let textViews = self.descendants(of: controller.view, matching: UITextView.self).filter { textView in textView.isEditable && !(textView is MarkdownTextView) }
            let fields: [UIView & UITextInput] = self.textFields(in: controller.view) + textViews
            // Before iOS 27 SwiftUI gives no field of a hosted window the keyboard by itself; in the app it does (iOS 26.5).
            if #unavailable(iOS 27) { fields.first { field in field.window != nil }?.becomeFirstResponder() }
            paletteField = fields.first { field in field.isFirstResponder }
            return paletteField != nil
        }
        paletteField?.insertText(">")
        // The software keyboard comes up unless the simulator has a hardware keyboard connected.
        let keyboardDeadline = ContinuousClock.now + .seconds(5)
        try await waitUntil("the keyboard is up or five seconds have passed") {
            (self.window?.keyboardLayoutGuide.layoutFrame.height ?? 0) > 100 || ContinuousClock.now >= keyboardDeadline
        }
        let rows = accessibilityElements(in: controller.view).compactMap(\.accessibilityLabel)
        if isPhone {
            XCTAssertFalse(rows.contains { label in label.contains("⌘") || label.contains("⇧") }, "A phone shows no key shortcuts: \(rows)")
        }
        try await requestLook(named: "Phone command palette with the keyboard up")
        paletteField?.resignFirstResponder()
    }

    // MARK: HUNT-277: a note's More menu on a phone

    func testOnAPhoneANotesMoreMenuHoldsRenameMoveAndFileInARowAndDeleteAtItsEnd() async throws {
        let workspace = try await openNote("Lecture.md", in: ["Lecture.md": "# Lecture\n\nText.\n"])
        let controller = try hostAsOnAPhone(GraphiteRootView(workspace: workspace))
        try await openMoreMenu(in: controller)
        // Rename, Move and File are a row of three, the rarer file commands are in File, and Delete stands alone at the
        // menu's end (persona review, 2026-12-05).
        for entry in ["Rename", "Move", "File", "Delete"] {
            _ = try await elementInAnyWindow("\(entry) in the More menu's row of file actions") { object in object.accessibilityLabel == entry }
        }
        let file = try await elementInAnyWindow("the File menu in the note's More menu") { object in object.accessibilityLabel == "File" }
        // The menu settles before its picture is taken: whether every entry fits is seen in that picture, as UIKit draws
        // the menu's list in a view of its own that the test does not reach.
        let settledUntil = ContinuousClock.now + .seconds(1)
        try await waitUntil("the menu has opened") { ContinuousClock.now >= settledUntil }
        try await requestLook(named: "Phone note's More menu")
        guard #available(iOS 27, *) else {
            let entry = MoreMenuReader().entries(in: controller).first { entry in entry.action.title == "Save Now" }
            XCTAssertEqual(entry?.path.last, "File", "Save Now is in the File menu.")
            return
        }
        if !file.element.accessibilityActivate() { await tapAsAFinger(on: file.element, in: file.window) }
        _ = try await elementInAnyWindow("Save Now in the File menu") { object in object.accessibilityLabel == "Save Now" }
        try await requestLook(named: "Phone note's File menu")
    }

    // MARK: HUNT-269: Show Pages on a phone

    func testOnAPhoneShowPagesIsASheetThatClosesOnThePageChosen() async throws {
        let directory = try makeVault(files: [:])
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled), pageCount: 5).write(to: directory.appendingPathComponent("Paper.pdf"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(directory)
        await workspace.open(try VaultPath("Paper.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        let controller = try hostAsOnAPhone(GraphiteRootView(workspace: workspace))
        try await openMoreMenu(in: controller)
        _ = try await elementInAnyWindow("Show Pages in the More menu") { object in object.accessibilityLabel == "Show Pages" }
        try await requestLook(named: "Phone PDF More menu")
        try await showPagesFromTheMoreMenu(in: controller)
        try await waitUntil("the pages show in a sheet", timeoutSeconds: 10) { controller.presentedViewController != nil }
        _ = try await element(in: controller, "page 3 in the sheet") { object in object.accessibilityLabel == "Page 3" }
        try await requestLook(named: "Phone Show Pages sheet")
        // The sheet opens at half the screen's height with the first page in view; page 3 is a scroll below it.
        let sheetView = try XCTUnwrap(controller.presentedViewController?.view)
        // The list keeps the page it was last scrolled to (`PDFCurrentPageFollower`, page 1) and, while the sheet settles,
        // puts itself back there at its updates: an offset set once was undone within a second. It is set again at each look.
        var pageThree: NSObject?
        try await waitUntil("page 3 scrolled into view", timeoutSeconds: 10) {
            pageThree = self.find(in: controller) { object in
                object.accessibilityLabel == "Page 3" && sheetView.window.map { window in window.bounds.contains(CGPoint(x: object.accessibilityFrame.midX, y: object.accessibilityFrame.midY)) } == true
            }
            if pageThree != nil { return true }
            for pages in self.scrollViews(in: sheetView) where pages.contentSize.height > pages.bounds.height {
                pages.setContentOffset(CGPoint(x: 0, y: min(pages.contentSize.height - pages.bounds.height, 2 * 240)), animated: false)
            }
            return false
        }
        let pageThreeElement = try XCTUnwrap(pageThree)
        try await requestLook(named: "Phone Show Pages sheet scrolled to page 3")
        if !pageThreeElement.accessibilityActivate(), let window { await tapAsAFinger(on: pageThreeElement, in: window) }
        try await waitUntil("choosing page 3 closes the sheet", timeoutSeconds: 10) { controller.presentedViewController == nil }
        try await waitUntil("the PDF is on page 3", timeoutSeconds: 10) { session.currentPageIndex == 2 }
        try await requestLook(named: "Phone PDF on page 3 after the sheet")
    }

    /// HUNT-505: the page's menu in the sheet asked from the pane under it, which cannot present over its own sheet, so
    /// Delete Page… did nothing until the sheet was closed.
    func testOnAPhoneDeletingAPageInThePagesSheetAsksOverTheSheet() async throws {
        let directory = try makeVault(files: [:])
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled), pageCount: 3).write(to: directory.appendingPathComponent("Paper.pdf"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(directory)
        await workspace.open(try VaultPath("Paper.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        let controller = try hostAsOnAPhone(GraphiteRootView(workspace: workspace))
        try await openMoreMenu(in: controller)
        try await showPagesFromTheMoreMenu(in: controller)
        try await waitUntil("the pages show in a sheet", timeoutSeconds: 10) { controller.presentedViewController != nil }
        let sheet = try XCTUnwrap(controller.presentedViewController)
        let select = try await elementInAnyWindow("Select in the sheet") { object in object.accessibilityLabel == "Select" }
        if !select.element.accessibilityActivate() { await tapAsAFinger(on: select.element, in: select.window) }
        if #available(iOS 27, *) {
            try await openMenu("1 Selected", in: sheet.view)
            try await tapMenuItem("Delete Page…")
        } else {
            // iOS 26's menu runs no entry for a synthesized tap, so the entry is run from the menu once that is closed.
            let button = try await menuButton("1 Selected", in: sheet.view)
            // The menu is filled as it opens.
            button.performPrimaryAction()
            let menu = try XCTUnwrap(button.menu)
            let entry = try XCTUnwrap(MoreMenuReader().entries(of: menu).first { entry in entry.action.title == "Delete Page…" })
            button.contextMenuInteraction?.dismissMenu()
            // The sheet presents nothing while the closing menu is still drawn, more than a second after it let go of it.
            try await waitUntil("the sheet's menu is gone", timeoutSeconds: 15) { !self.isAMenuDrawn }
            entry.action.performWithSender(nil, target: nil)
        }

        let confirm = try await elementInAnyWindow("the question over the sheet") { object in object.accessibilityLabel == "Delete Page" }
        // An answer given while the question still comes in is not taken.
        try await waitUntil("the question has settled", timeoutSeconds: 10) {
            sheet.presentedViewController.map { question in !question.isBeingPresented && question.transitionCoordinator == nil } == true
        }
        XCTAssertNotNil(sheet.presentingViewController, "The sheet stays open while it asks.")
        XCTAssertEqual(session.pageCount, 3, "Nothing is deleted before the answer.")
        if !confirm.element.accessibilityActivate() { await tapAsAFinger(on: confirm.element, in: confirm.window) }
        try await waitUntil("the page is deleted", timeoutSeconds: 10) { session.pageCount == 2 }
    }

    // MARK: HUNT-247: Settings at the largest text on a phone

    func testOnAPhoneSettingsAtTheLargestTextHasNoIconsAndTheGeneralTitleClearsTheBackButton() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault(files: ["Note.md": "x"]))
        let controller = try hostAsOnAPhone(SettingsView(workspace: workspace) {}.dynamicTypeSize(.accessibility5))
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        // The first row: the phone's text size, a step from the system's (its Appearance follows the system).
        _ = try await element(in: controller, "the Text Size row") { object in (object.accessibilityLabel ?? "").hasPrefix("Text Size") }
        try await requestLook(named: "Phone Settings list at the largest text")
        // At the largest text the first two rows fill the screen, so the General row is scrolled to.
        let generalRow = try await elementOnScreen(in: controller, "the General row") { object in object.accessibilityLabel == "General" }
        if !generalRow.accessibilityActivate() { await tap(generalRow) }
        _ = try await elementScrolling(in: controller, "the General page") { object in object.accessibilityLabel == "Your Name" }
        try await requestLook(named: "Phone Settings General at the largest text")
    }

    // MARK: HUNT-216: stopping a scan being prepared asks first

    func testTappingTheNewButtonWhileAScanIsPreparedAsksBeforeStoppingIt() async throws {
        let processing = DocumentScanProcessing(wordRecognizer: .onDevice)
        var savedScans = 0
        let release = AsyncStream<Void>.makeStream()
        let actions = NewItemActions(directory: nil, create: { _, _ in }, openDailyNote: {}, newFolder: { _ in }, importFiles: { _, _ in },
                                     saveScannedNotebook: { _, _, _ in }, reportProblem: { _ in }, savePicture: { _, _, _ in }, canTakePhoto: false)
        let controller = try host(NavigationStack {
            NewItemButton(firstKind: .note, isEnabled: { _ in true }, actions: actions, scanProcessing: processing) { Label("New", systemImage: "plus") }
        })
        let page = try XCTUnwrap(CGContext(data: nil, width: 64, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        page.setFillColor(UIColor.white.cgColor)
        page.fill(CGRect(x: 0, y: 0, width: 64, height: 80))
        let pageImage = try XCTUnwrap(page.makeImage())
        // The PDF is held at its save, so the scan stays "being prepared" for as long as the test needs.
        let scanTask = processing.process(pageImages: [pageImage, pageImage], save: { _, _ in
            for await _ in release.stream { break }
            savedScans += 1
        }, report: { error in XCTFail("The scan failed: \(error)") })
        XCTAssertTrue(processing.isProcessing)

        let spinner = try await element(in: controller, "the New button while the scan is prepared") { object in
            object.accessibilityHint == "Preparing a scan. Asks whether to stop it."
        }
        XCTAssertTrue(spinner.accessibilityActivate())
        _ = try await element(in: controller, "Stop and Discard the Scan") { object in object.accessibilityLabel == "Stop and Discard the Scan" }
        try await requestLook(named: "Stop preparing the scan question")
        XCTAssertTrue(processing.isProcessing, "Asking stops nothing.")
        // Keep Preparing is the question's cancel: iOS 27 draws the question as a popover over the button and leaves the
        // cancel out of it, so a tap beside it answers it; where it is drawn as a button, it is pressed.
        let pressedKeepPreparing = find(in: controller, matching: { object in object.accessibilityLabel == "Keep Preparing" })?.accessibilityActivate() ?? false
        if !pressedKeepPreparing { controller.presentedViewController?.dismiss(animated: false) }
        try await waitUntil("the question goes", timeoutSeconds: 10) { controller.presentedViewController == nil }
        XCTAssertTrue(processing.isProcessing, "Keep Preparing lets the scan go on.")
        release.continuation.yield()
        await scanTask?.value
        XCTAssertEqual(savedScans, 1, "The scan kept is saved.")
        XCTAssertFalse(processing.isProcessing)

        // Stopping: the scan is held at its save again, so the question finds it being prepared.
        let secondRelease = AsyncStream<Void>.makeStream()
        let secondTask = processing.process(pageImages: [pageImage], save: { _, _ in
            for await _ in secondRelease.stream { break }
        }, report: { _ in })
        let secondSpinner = try await element(in: controller, "the New button while the second scan is prepared") { object in
            object.accessibilityHint == "Preparing a scan. Asks whether to stop it."
        }
        XCTAssertTrue(secondSpinner.accessibilityActivate())
        let stop = try await element(in: controller, "Stop and Discard the Scan") { object in object.accessibilityLabel == "Stop and Discard the Scan" }
        try SynthesizedInputCapability.requireItReachesSystemControls("Stopping a scan from the question was not checked by hand on iOS 26.")
        if !stop.accessibilityActivate() { await tap(stop) }
        try await waitUntil("stopping ends the preparing", timeoutSeconds: 10) { !processing.isProcessing }
        _ = try await element(in: controller, "the New button again") { object in object.accessibilityLabel == "New" }
        secondRelease.continuation.finish()
        await secondTask?.value
    }

    // MARK: HUNT-327: the locked PDF's prompt on the iPad and the iPhone

    func testTheLockedPDFsPromptShowsItsFieldAndUnlockWhole() async throws {
        var unlockedWith: [String] = []
        let controller = try host(PDFPasswordPrompt(fileName: "Locked lecture.pdf", message: "This PDF is protected by a password.") { password in
            unlockedWith.append(password)
        })
        var field: UITextField?
        try await waitUntil("the password field", timeoutSeconds: 10) {
            field = self.textFields(in: controller.view).first { textField in textField.isSecureTextEntry }
            return field != nil
        }
        let passwordField = try XCTUnwrap(field)
        XCTAssertEqual(passwordField.bounds.width, PDFPasswordPrompt.passwordFieldWidth, accuracy: 1, "The field is not squeezed: \(passwordField.bounds.width)")
        try await requestLook(named: "Locked PDF prompt")
        passwordField.text = "lecture-2026"
        passwordField.sendActions(for: .editingChanged)
        let unlock = try await element(in: controller, "Unlock") { object in object.accessibilityLabel == "Unlock" }
        try await waitUntil("Unlock is enabled", timeoutSeconds: 10) { !unlock.accessibilityTraits.contains(.notEnabled) }
        XCTAssertTrue(unlock.accessibilityActivate())
        try await waitUntil("the password is given", timeoutSeconds: 10) { unlockedWith == ["lecture-2026"] }
    }

    // MARK: HUNT-315: the author written into a PDF saved on an iPad or iPhone

    func testInkAndMarkupsSavedHereNameTheChosenAuthorAndNeverMobileUser() throws {
        let folder = try makeVault(files: [:])
        let suiteName = "BugHuntLooks-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for chosenName in ["Ada Lovelace", nil] as [String?] {
            if let chosenName { defaults.set(chosenName, forKey: PDFAnnotationAuthor.preferenceKey) } else { defaults.removeObject(forKey: PDFAnnotationAuthor.preferenceKey) }
            let author = PDFAnnotationAuthor(defaults: defaults)
            let document = PDFDocument()
            document.insert(PDFPage(), at: 0)
            let stroke = PortableInkStroke(name: "ink", segments: [[CGPoint(x: 100, y: 400), CGPoint(x: 200, y: 450)]], width: 2, red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
            try PDFPageManager.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke], editableRecord: nil)),
                                     to: document, drawsInkOutlines: true, author: author)
            try PDFPageManager.apply(.addMarkup(page: 0, markup: PDFMarkup(name: "marker", kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 60, y: 500, width: 200, height: 20)])),
                                     to: document, drawsInkOutlines: true, author: author)
            let file = folder.appendingPathComponent("\(UUID().uuidString).pdf")
            XCTAssertTrue(document.write(to: file), "PDFKit writes the file as a save does.")
            let reloaded = try XCTUnwrap(PDFDocument(url: file))
            let annotations = try XCTUnwrap(reloaded.page(at: 0)).annotations
            XCTAssertFalse(annotations.isEmpty)
            for annotation in annotations { XCTAssertEqual(annotation.userName, chosenName, annotation.type ?? "?") }
            let bytes = try Data(contentsOf: file)
            XCTAssertNil(String(decoding: bytes, as: UTF8.self).range(of: "Mobile User"), "The device's generic name is never written.")
        }
    }
}
#endif
