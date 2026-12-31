/**
 * File: MacPropertyPicturesInAppHostedTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: Pictures and properties in Graphite's own window inside the running Mac app: the menu of the name in the
 *              picture viewer opened and chosen from, the list under a property's field and the picture picker used and
 *              pictured, and files of the file list, the Finder and other apps dropped on a property's row.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 5 and Docs/Property-editing-todo.md sections 4 and 5, the Mac's checks in the running
/// app, with a made-up vault. Presses and keys are real AppKit events through the application's queue. Every window of the
/// app is transparent and takes no mouse events (`MacAppOutOfSight`), the general pasteboard is one of the test's own, and
/// a drag that begins is kept from the window server, which would follow the person's own pointer: its items go on a
/// pasteboard and are told to the view AppKit itself finds under each point (`PasteboardDrag`). Runs only with
/// `TEST_RUNNER_GRAPHITE_MAC_PROPERTY_PICTURES` given to xcodebuild as a folder, where it writes a picture of each step and
/// its notes; a person looks at them.
@MainActor
final class MacPropertyPicturesInAppHostedTests: XCTestCase {
    static let switchVariable = "GRAPHITE_MAC_PROPERTY_PICTURES"
    private var outputFolder: URL?
    private var pictureCount = 0
    private var notes: [String] = []
    private var outOfSight: MacAppOutOfSight!

    private struct OpenNote {
        let window: NSWindow
        let workspace: WorkspaceModel
        let session: MarkdownSession
        let vault: URL
        let content: NSView
    }

    override func tearDown() async throws {
        outOfSight = nil
        try await super.tearDown()
    }

    // MARK: The viewer's name

    func testTheMenuOfTheNameInTheViewer() async throws {
        guard try begin("viewer") else { return }
        let shown = try await openNote(properties: "source: Notebook")
        shown.workspace.pictureActions(for: shown.session).viewImage(try VaultPath("Pictures/Boat.png"))
        try await waitUntil("the viewer's pictures", timeoutSeconds: 20) { shown.workspace.viewedImageGallery?.pictures.count == 2 }
        try await settle(shown.window)
        try writePicture("viewer", of: shown.window)
        try noteElements(in: shown.content)

        // The next picture is white: the name and the buttons are read on it too.
        try await press("Next", in: shown.content, of: shown.window) { shown.workspace.viewedImage?.name == "Tent.png" }
        try await settle(shown.window)
        try writePicture("over a white picture", of: shown.window)
        try await press("Previous", in: shown.content, of: shown.window) { shown.workspace.viewedImage?.name == "Boat.png" }
        try await settle(shown.window)

        for (title, step) in [("Copy Name", 0), ("Copy Link", 1), ("Use as Banner", 2), ("Rename…", 3)] {
            let choice = try await chooseFromMenu(ofElementLabelled: "Boat.png", title, in: shown)
            try note("\(step): menu \(choice.titles), chosen by \(choice.way)")
            XCTAssertTrue(["Rename…", "Copy Name", "Copy Link", "Use as Banner"].allSatisfy(choice.titles.contains), "\(choice.titles)")
            switch title {
            case "Copy Name":
                try await waitUntil("the name is copied") { self.outOfSight.generalPasteboard.string(forType: .string) == "Boat.png" }
            case "Copy Link":
                try await waitUntil("the link is copied") { self.outOfSight.generalPasteboard.string(forType: .string) == "[[Boat.png]]" }
            case "Use as Banner":
                try await waitUntil("the note's cover") { shown.session.propertyValue(of: "banner") != nil }
                try note("cover: \(String(describing: shown.session.propertyValue(of: "banner")))")
                try await settle(shown.window)
                try writePicture("used as cover", of: shown.window)
            default:
                try await waitUntil("the name is a field, selected") {
                    (shown.window.firstResponder as? NSTextView).map { editor in editor.string == "Boat" && editor.selectedRange().length == 4 } == true
                }
                try await settle(shown.window)
                try writePicture("renaming", of: shown.window)
            }
        }
        for character in "Ship" { try postKey(String(character), keyCode: 0, in: shown.window) }
        try await waitUntil("the name is typed") { (shown.window.firstResponder as? NSTextView)?.string == "Ship" }
        try postKey("\r", keyCode: 36, in: shown.window)
        try await waitUntil("the picture is renamed", timeoutSeconds: 10) { shown.workspace.viewedImage?.name == "Ship.png" }
        XCTAssertTrue(FileManager.default.fileExists(atPath: shown.vault.appendingPathComponent("Pictures/Ship.png").path))
        try await settle(shown.window)
        try writePicture("renamed", of: shown.window)
        try postKey("\u{1B}", keyCode: 53, in: shown.window)
        try await waitUntil("Escape closes the viewer", timeoutSeconds: 10) { shown.workspace.viewedImage == nil }
        try note("the note: \(shown.session.text)")
        XCTAssertTrue(shown.session.text.contains("![[Ship.png"), "The note's link follows the name.")
        try await settle(shown.window)
        try writePicture("the note after the rename", of: shown.window)
    }

    // MARK: The list and the picker

    func testTheListUnderAFieldAndThePicturePicker() async throws {
        guard try begin("picker") else { return }
        let shown = try await openNote(properties: "cover:\nphotos:\n  - \"[[Boat.png]]\"\nsource: Notebook\nrelated: \"[[Lisbon]]\"\ncount: 3")
        try writePicture("properties", of: shown.window)
        try noteElements(in: shown.content)

        // The picker of an empty cover.
        try await press("Choose Picture", in: shown.content, of: shown.window) { shown.session.propertyPictures.pick != nil }
        let popover = try await popoverWindow()
        try await settle(popover)
        try writePicture("picker for a cover", of: popover)
        try note("popover \(popover.frame) from \(shown.window.frame)")
        let popoverContent = try XCTUnwrap(popover.contentView)
        try noteElements(in: popoverContent)
        for character in "Tent" { try postKey(String(character), keyCode: 0, in: popover) }
        try await waitUntil("the search narrows", timeoutSeconds: 10) {
            let pictures = self.elements(in: popoverContent).map(\.label).filter { label in label.hasSuffix(".png") }
            return pictures == ["Tent.png", "Tent.png"] || pictures == ["Tent.png"]
        }
        try await settle(popover)
        try writePicture("picker searched", of: popover)
        try await press("Tent.png", in: popoverContent, of: popover) { shown.session.propertyValue(of: "cover") == .text("[[Tent.png]]") }
        try await waitUntil("the picker has gone", timeoutSeconds: 10) { !self.outOfSight.shownPopovers.contains(popover) }
        try await settle(shown.window)
        try writePicture("cover chosen", of: shown.window)

        // Several for a list, after scrolling to the vault's oldest.
        try await press("Add Pictures", in: shown.content, of: shown.window) { shown.session.propertyPictures.pick != nil }
        let listPopover = try await popoverWindow()
        try await settle(listPopover)
        let listContent = try XCTUnwrap(listPopover.contentView)
        try writePicture("picker for a list", of: listPopover)
        let scrollView = try XCTUnwrap(ReleaseVaultViews.descendants(of: listContent, ofType: NSScrollView.self)
            .max { left, right in left.frame.height < right.frame.height })
        try scroll(by: -260, in: scrollView)
        try await settle(listPopover)
        try writePicture("picker scrolled", of: listPopover)
        try note("scrolled to \(scrollView.contentView.bounds.origin) of \(scrollView.documentView?.frame.height ?? 0)")
        XCTAssertGreaterThan(scrollView.contentView.bounds.origin.y, 0, "The wheel scrolls the picker.")
        let visible = elements(in: listContent).filter { element in element.label.hasPrefix("Photo ") && self.isInSight(element, in: listPopover) }.map(\.label)
        try note("in sight: \(visible)")
        for name in visible.prefix(2) {
            try await press(name, in: listContent, of: listPopover) {
                self.elements(in: listContent).contains { element in element.label == name && element.value.hasPrefix("Chosen") }
            }
        }
        try await settle(listPopover)
        try writePicture("two chosen", of: listPopover)
        try await press("Add 2", in: listContent, of: listPopover) {
            if case .list(let items) = shown.session.propertyValue(of: "photos") { items.count == 3 } else { false }
        }
        try await settle(shown.window)
        try writePicture("list with three", of: shown.window)
        try note("photos: \(String(describing: shown.session.propertyValue(of: "photos")))")

        // The list under a field.
        let field = try XCTUnwrap(ReleaseVaultViews.descendants(of: shown.content, ofType: NSTextField.self).first { field in field.stringValue == "Notebook" })
        try await click(field, in: shown.window)
        try await waitUntil("the field has the keyboard", timeoutSeconds: 10) { (shown.window.firstResponder as? NSTextView)?.string == "Notebook" }
        try postKey("a", keyCode: 0, modifiers: .command, in: shown.window)
        (shown.window.firstResponder as? NSTextView)?.selectAll(nil)
        try postKey("\u{7F}", keyCode: 51, in: shown.window)
        try await waitUntil("the field is empty", timeoutSeconds: 10) { (shown.window.firstResponder as? NSTextView)?.string == "" }
        try await settle(shown.window)
        try writePicture("list of values", of: shown.window)
        try noteElements(in: shown.content)
        for _ in 0..<9 { try postKey("\u{F701}", keyCode: 125, modifiers: [.numericPad, .function], in: shown.window) }
        try await settle(shown.window)
        try writePicture("list moved down with the arrows", of: shown.window)
        for character in "[[" { try postKey(String(character), keyCode: 0, in: shown.window) }
        try await settle(shown.window)
        try writePicture("list of files", of: shown.window)
        for character in "Boat" { try postKey(String(character), keyCode: 0, in: shown.window) }
        try await settle(shown.window)
        try writePicture("list of files narrowed", of: shown.window)
        try await press("Boat.png", in: shown.content, of: shown.window) { shown.session.propertyValue(of: "source") == .text("[[Boat.png]]") }
        try await settle(shown.window)
        try writePicture("file linked", of: shown.window)
    }

    // MARK: Drags

    func testFilesAreDroppedOnAPropertysRow() async throws {
        guard try begin("drops") else { return }
        let shown = try await openNote(properties: "cover:\nphotos:\n  - \"[[Boat.png]]\"\ncount: 3")
        let body = shown.session.text
        let row = { (key: String) in try self.rowMiddle(of: key, in: shown) }

        // From the file list, by a press and moves in it.
        shown.workspace.expandedFolders.insert(try VaultPath("Pictures"))
        let outline = try XCTUnwrap(ReleaseVaultViews.descendants(of: shown.content, ofType: NSOutlineView.self).first)
        try await waitUntil("the folder's files are listed", timeoutSeconds: 10) { outline.numberOfRows > 8 }
        try await settle(shown.window)
        let rowNumber = try XCTUnwrap((0..<outline.numberOfRows).first { number in (outline.item(atRow: number) as? FileTreeNode)?.path.name == "Tent.png" })
        outline.scrollRowToVisible(rowNumber)
        try await settle(shown.window)
        let rowFrame = outline.convert(outline.rect(ofRow: rowNumber), to: nil)
        let rowMiddle = CGPoint(x: rowFrame.midX, y: rowFrame.midY)
        let pressedView = shown.content.superview?.hitTest(rowMiddle)
        try note("the row \(rowNumber) at \(rowFrame.integral), "
                 + "pressed view \(pressedView.map { view in "\(type(of: view))" } ?? "none"), selected \(outline.selectedRowIndexes.map { row in row })")
        try await drag(from: rowMiddle, in: shown.window)
        var writers = outOfSight.takeDraggedItems()
        try note("a press and moves in the file list: \(writers.count) items, selected \(outline.selectedRowIndexes.map { row in row })")
        if writers.isEmpty {
            let data = try XCTUnwrap(outline.dataSource)
            writers = [try XCTUnwrap(data.outlineView?(outline, pasteboardWriterForItem: try XCTUnwrap(outline.item(atRow: rowNumber))))]
            try note("asked for the row's item, as the list asks when a drag begins")
        }
        try note("it carries \(writers.map { writer in writer.writableTypes(for: .general).map(\.rawValue) })")
        XCTAssertEqual(writers.count, 1)
        let listOutcome = try drop(writers, on: try row("cover"), in: shown, picturedAs: "held over the cover")
        try note("the file list's file on cover: \(describe(listOutcome))")
        try await waitUntil("linked where it is", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") == .text("[[Tent.png]]") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: shown.vault.appendingPathComponent("Tent.png").path), "No copy.")

        // From the Finder: two files on a list.
        let finder = try TemporaryVault.make(prefix: "FinderPictures", for: self).root
        for (name, hue) in [("Harbour.png", 0.1), ("Market.png", 0.7)] { try Self.picture(hue: hue).write(to: finder.appendingPathComponent(name)) }
        let files = ["Harbour.png", "Market.png"].map { name in finder.appendingPathComponent(name) as NSURL }
        try note("the Finder's files on photos: \(describe(try drop(files, on: try row("photos"), in: shown, picturedAs: "held over the list")))")
        try await waitUntil("both are the next items", timeoutSeconds: 10) {
            shown.session.propertyValue(of: "photos") == .list(["[[Boat.png]]", "[[Harbour.png]]", "[[Market.png]]"])
        }

        // Image data with no file, as a browser's or Preview's picture is.
        let imageItem = NSPasteboardItem()
        imageItem.setData(try Self.picture(hue: 0.3), forType: .png)
        try note("image data on cover: \(describe(try drop([imageItem], on: try row("cover"), in: shown, picturedAs: nil)))")
        try await waitUntil("saved and linked", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") != .text("[[Tent.png]]") }
        try note("cover: \(String(describing: shown.session.propertyValue(of: "cover")))")

        // A picture with its address, as a web page's is.
        let webItem = NSPasteboardItem()
        webItem.setData(try Self.picture(hue: 0.5), forType: .png)
        webItem.setString("https://example.com/pictures/Lighthouse.png", forType: .URL)
        webItem.setString("<img src=\"https://example.com/pictures/Lighthouse.png\">", forType: .html)
        let coverBefore = shown.session.propertyValue(of: "cover")
        try note("a web page's picture on cover: \(describe(try drop([webItem], on: try row("cover"), in: shown, picturedAs: nil)))")
        try await waitUntil("saved and linked", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") != coverBefore }
        try note("cover: \(String(describing: shown.session.propertyValue(of: "cover")))")

        // A promised file, as Photos and Mail drag theirs.
        let promise = PromisedPictureName()
        try outOfSight.keepPromises(with: try Self.picture(hue: 0.9), named: "Sunset.png", for: self)
        let provider = NSFilePromiseProvider(fileType: "public.png", delegate: promise)
        let promisedBefore = shown.session.propertyValue(of: "cover")
        try note("a promised file on cover: \(describe(try drop([provider], on: try row("cover"), in: shown, picturedAs: nil)))")
        try await waitUntil("saved and linked", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") != promisedBefore }
        XCTAssertFalse(outOfSight.promisesAskedDuringDrop.contains(false))
        try note("cover: \(String(describing: shown.session.propertyValue(of: "cover"))), asked during the drop \(outOfSight.promisesAskedDuringDrop)")

        // A number refuses them, and so does the note behind it.
        let before = shown.session.text
        try note("the Finder's file on a number: \(describe(try drop([files[0]], on: try row("count"), in: shown, picturedAs: "held over the number")))")
        try await settle(shown.window)
        XCTAssertEqual(shown.session.text, before, "Nothing is written, neither there nor in the note.")
        XCTAssertEqual(Self.textUnderTheProperties(of: shown.session.text), Self.textUnderTheProperties(of: body), "The note's text is as it was.")
        try await settle(shown.window)
        try writePicture("after the drops", of: shown.window)
        try note("files: \(try FileManager.default.subpathsOfDirectory(atPath: shown.vault.path).sorted())")
        try note(shown.session.text)
    }

    /// Names the promised file for the pasteboard; `MacAppOutOfSight.keepPromises` writes it.
    private final class PromisedPictureName: NSObject, NSFilePromiseProviderDelegate {
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Sunset.png" }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo location: URL,
                                 completionHandler: @escaping ((any Error)?) -> Void) {
            completionHandler(nil)
        }
    }

    /// The middle of a property's row: its name's height, over its value.
    private func rowMiddle(of key: String, in shown: OpenNote) throws -> CGPoint {
        let name = try XCTUnwrap(elements(in: shown.content).last { element in element.label == key || element.value == key }, "the row of \(key)")
        let frame = try XCTUnwrap(windowFrame(of: name, in: shown.window))
        return CGPoint(x: frame.maxX + 60, y: frame.midY)
    }

    /// Items brought from the window's leading side over a point and let go, told to the views AppKit finds for the drag.
    private func drop(_ writers: [any NSPasteboardWriting], on point: CGPoint, in shown: OpenNote, picturedAs name: String?) throws -> PasteboardDrag.Outcome {
        let pasteboard = outOfSight.dragPasteboard
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects(writers))
        let target = try XCTUnwrap(dragDestination(at: point, for: pasteboard, in: shown.window), "a view that takes the drag")
        try note("AppKit's view for the drag at \(point): \(type(of: target)) \(target.convert(target.bounds, to: nil)); "
                 + "pasteboard \(pasteboard.types?.map(\.rawValue) ?? [])")
        let drag = PasteboardDrag(pasteboard: pasteboard, window: shown.window, destination: target)
        let hover = drag.hover(through: [CGPoint(x: point.x - 20, y: point.y), point])
        if let name {
            shown.content.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4)) // The tint fades in while the drag is held.
            try writePicture(name, of: shown.window)
        }
        outOfSight.isDropPerformed = true
        defer { outOfSight.isDropPerformed = false }
        return drag.letGo(hover)
    }

    /// The view AppKit itself gives a drag at a point: the window's own search, which every drag over it goes through.
    private func dragDestination(at windowPoint: CGPoint, for pasteboard: NSPasteboard, in window: NSWindow) -> NSView? {
        let selector = NSSelectorFromString("_findDragTargetFrom:")
        guard let method = class_getInstanceMethod(type(of: window), selector) else { return nil }
        typealias Search = @convention(c) (NSWindow, Selector, AnyObject) -> Unmanaged<AnyObject>?
        let search = unsafeBitCast(method_getImplementation(method), to: Search.self)
        let info = PasteboardDraggingInfo(pasteboard: pasteboard, window: window, location: windowPoint)
        return search(window, selector, info)?.takeUnretainedValue() as? NSView
    }

    private func describe(_ outcome: PasteboardDrag.Outcome) -> String {
        "operations \(outcome.operations.map(\.rawValue)), handed over \(outcome.wasHandedOver), taken \(outcome.wasTaken)"
    }

    private static func textUnderTheProperties(of text: String) -> String { text.components(separatedBy: "\n---\n").dropFirst().joined(separator: "\n---\n") }

    // MARK: The window

    /// False without the switch: returns rather than skipping, as the suites' skip count may not rise (FR-93).
    private func begin(_ name: String) throws -> Bool {
        guard let outputPath = ProcessInfo.processInfo.environment[Self.switchVariable] else { return false }
        let folder = URL(fileURLWithPath: outputPath, isDirectory: true).appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        outputFolder = folder
        outOfSight = try MacAppOutOfSight(for: self)
        HostedAccessibility.turnOn(for: self)
        return true
    }

    /// A trip's note with two of the vault's photos in its text, in Live Preview in the whole window.
    private func openNote(properties: String) async throws -> OpenNote {
        let sources = ["Atlas", "Brochure", "Diary", "Encyclopedia", "Guidebook", "Leaflet", "Magazine", "Newspaper", "Postcard", "Ship's log", "Ticket"]
        var files = Dictionary(uniqueKeysWithValues: sources.map { source in
            ("Notes/\(source) note.md", "---\nsource: \(source)\n---\nFrom the \(source.lowercased()).\n")
        })
        files["Lisbon.md"] = "# Lisbon\n\nA weekend away.\n"
        files["Trip.md"] = "---\n" + properties + "\n---\n# Trip\n\nThe harbour in the morning.\n\n![[Boat.png|300]]\n\n"
            + "The camp at night, near [[Lisbon]].\n\n![[Tent.png|300]]\n\n"
            + String(repeating: "A line of the trip.\n\n", count: 6)
        let vault = try TemporaryVault.make(prefix: "MacPropertyPictures", files: files, for: self).root
        let pictures = vault.appendingPathComponent("Pictures", isDirectory: true)
        try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        for (position, name) in (["Boat", "Tent"] + (1...24).map { number in "Photo \(number)" }).enumerated() {
            let location = pictures.appendingPathComponent(name + ".png")
            try Self.picture(hue: Double(position) / 26, isWhite: name == "Tent").write(to: location)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(position - 100) * 3_600)], ofItemAtPath: location.path)
        }
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        workspace.vaultSettings.updatesLinksAutomatically = true
        try await workspace.openFolderAsVault(vault)
        workspace.vaultSettings.updatesLinksAutomatically = true
        try await waitUntil("the vault is indexed", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let rootView = GraphiteRootView(workspace: workspace).environment(\.dragPasteboard, outOfSight.dragPasteboard.name)
        let window = try ReleaseVaultWindow.show(rootView, for: self)
        _ = await workspace.open(try VaultPath("Trip.md"), placement: .currentTab)
        try await waitUntil("the note is open", timeoutSeconds: 20) { workspace.markdownSession != nil }
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        let content = try XCTUnwrap(window.contentView)
        try await waitUntil("the note's editor is shown", timeoutSeconds: 20) { ReleaseVaultViews.noteTextView(in: content) != nil }
        try await settle(window)
        return OpenNote(window: window, workspace: workspace, session: session, vault: vault, content: content)
    }

    /// Hills under a sky, in colors of its own, or under a white one.
    private static func picture(hue: Double, isWhite: Bool = false) throws -> Data {
        let size = CGSize(width: 480, height: 320)
        let context = try XCTUnwrap(CGContext(data: nil, width: 480, height: 320, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor(calibratedHue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).cgColor)
        if isWhite { context.setFillColor(CGColor(gray: 1, alpha: 1)) }
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(NSColor(calibratedHue: hue, saturation: 0.7, brightness: 0.55, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: -80, y: -160, width: 400, height: 300))
        context.fillEllipse(in: CGRect(x: 180, y: -200, width: 460, height: 330))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillEllipse(in: CGRect(x: 330, y: 220, width: 60, height: 60))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
    }

    private func popoverWindow() async throws -> NSWindow {
        var found: NSWindow?
        try await waitUntil("the popover", timeoutSeconds: 10) {
            found = self.outOfSight.shownPopovers.last
            return found != nil
        }
        return try XCTUnwrap(found)
    }

    // MARK: Elements

    private func elements(in view: NSView) -> [HostedAccessibilityElement] { HostedAccessibility.elements(in: view) }

    private func windowFrame(of element: HostedAccessibilityElement, in window: NSWindow) -> CGRect? {
        element.screenFrame.map(window.convertFromScreen)
    }

    private func isInSight(_ element: HostedAccessibilityElement, in window: NSWindow) -> Bool {
        windowFrame(of: element, in: window).map { frame in CGRect(origin: .zero, size: window.frame.size).insetBy(dx: 0, dy: 4).contains(frame) } ?? false
    }

    private func noteElements(in view: NSView) throws {
        guard let window = view.window else { return }
        let lines = elements(in: view).filter { element in !element.label.isEmpty || !element.value.isEmpty }.map { element in
            let place = windowFrame(of: element, in: window).map { frame in "\(frame.integral)" } ?? ""
            return "    \(element.role) “\(element.label)” =“\(element.value.prefix(40))” \(place)"
        }
        try note("elements:\n" + lines.joined(separator: "\n"))
    }

    /// Clicks the button of a name; where the click reaches nothing, presses it as VoiceOver does, and notes which it was.
    private func press(_ label: String, in view: NSView, of window: NSWindow, until isDone: () -> Bool) async throws {
        var found: HostedAccessibilityElement?
        try await waitUntil("“\(label)”", timeoutSeconds: 10) {
            found = self.elements(in: view).last { element in element.label == label && element.isButton && self.isInSight(element, in: window) }
            return found != nil
        }
        let element = try XCTUnwrap(found), frame = try XCTUnwrap(windowFrame(of: element, in: window))
        try postClick(at: CGPoint(x: frame.midX, y: frame.midY), in: window)
        if try await becomesTrue(within: 3, isDone) { return try note("“\(label)”: clicked at \(frame.integral)") }
        XCTAssertTrue(element.press(), label)
        let isPressed = try await becomesTrue(within: 5, isDone)
        try note("“\(label)”: the click at \(frame.integral) did nothing; VoiceOver's press \(isPressed ? "did it" : "did nothing either")")
        XCTAssertTrue(isPressed, label)
    }

    /// Whether something comes true in time, for a press that may reach nothing.
    private func becomesTrue(within seconds: Double, _ condition: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        try await waitUntil("a look for \(seconds) seconds", timeoutSeconds: seconds + 10) { condition() || ContinuousClock.now >= end }
        return condition()
    }

    // MARK: Menus

    private struct MenuChoice {
        let titles: [String]
        let way: String
    }

    /// Clicks the menu's button and, while the menu is open, moves to the item with the arrow keys and presses Return.
    private func chooseFromMenu(ofElementLabelled label: String, _ title: String, in shown: OpenNote) async throws -> MenuChoice {
        let element = try XCTUnwrap(elements(in: shown.content).first { element in element.label.hasPrefix(label) && element.role.contains("Button") }
                                    ?? elements(in: shown.content).first { element in element.label.hasPrefix(label) }, label)
        let frame = try XCTUnwrap(windowFrame(of: element, in: shown.window))
        try note("the name: \(element.role) at \(frame.integral)")
        outOfSight.chooseFromNextMenu(title) { [weak self] menuWindow in
            guard let self, let content = menuWindow?.contentView else { return }
            try? writePicture("menu for \(title)", of: content)
        }
        try postClick(at: CGPoint(x: frame.midX, y: frame.midY), in: shown.window)
        var way = "a click"
        if try await !becomesTrue(within: 4, { self.outOfSight.lastMenu != nil }) {
            way = "VoiceOver's press"
            _ = element.press()
            try await waitUntil("the menu opened", timeoutSeconds: 5) { self.outOfSight.lastMenu != nil }
        }
        let menu = try XCTUnwrap(outOfSight.takeLastMenu())
        return MenuChoice(titles: menu.titles, way: way + ", " + menu.way)
    }

    // MARK: Events

    private func click(_ view: NSView, in window: NSWindow) async throws {
        let frame = view.convert(view.bounds, to: nil)
        try postClick(at: CGPoint(x: frame.minX + 10, y: frame.midY), in: window)
        try await settle(window)
    }

    private func postClick(at point: CGPoint, in window: NSWindow) throws {
        try postMouse([(.leftMouseDown, point), (.leftMouseUp, point)], in: window)
    }

    /// A press that moves away from where it began and is let go.
    private func drag(from start: CGPoint, in window: NSWindow) async throws {
        let moves = (1...10).map { step in (NSEvent.EventType.leftMouseDragged, CGPoint(x: start.x + Double(step) * 6, y: start.y + Double(step) * 2)) }
        try postMouse([(.leftMouseDown, start)] + moves + [(.leftMouseUp, CGPoint(x: start.x + 60, y: start.y + 20))], in: window)
        let end = ContinuousClock.now + .seconds(1)
        try await waitUntil("the press is over", timeoutSeconds: 10) { ContinuousClock.now >= end }
        try await settle(window)
    }

    /// One event after another as a hand gives them, also while a menu or a list follows the press in a loop of its own.
    private func postMouse(_ events: [(NSEvent.EventType, CGPoint)], in window: NSWindow) throws {
        for (position, (type, point)) in events.enumerated() {
            let timer = Timer(timeInterval: 0.06 * Double(position), repeats: false) { [windowNumber = window.windowNumber] _ in
                MainActor.assumeIsolated {
                    let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    if let event { NSApp.postEvent(event, atStart: false) } else { XCTFail("No event for \(type).") }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func postKey(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers,
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil, characters: characters,
                                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)), atStart: false)
        }
    }

    /// The wheel over a view, as its scroll view is given it.
    private func scroll(by distance: Int32, in scrollView: NSScrollView) throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: distance, wheel2: 0, wheel3: 0))
        scrollView.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
    }

    private func settle(_ window: NSWindow) async throws {
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 20).measure({}, until: { true })
    }

    // MARK: Output

    private func note(_ line: String) throws {
        notes.append(line)
        try Data(notes.joined(separator: "\n").utf8).write(to: try XCTUnwrap(outputFolder).appendingPathComponent("notes.txt"))
    }

    private func writePicture(_ name: String, of window: NSWindow) throws {
        pictureCount += 1
        try XCTUnwrap(ReleaseVaultWindow.screenshot(of: window))
            .write(to: try XCTUnwrap(outputFolder).appendingPathComponent(String(format: "%02d %@.png", pictureCount, name)))
    }

    private func writePicture(_ name: String, of view: NSView) throws {
        pictureCount += 1
        let representation = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: representation)
        try XCTUnwrap(representation.representation(using: .png, properties: [:]))
            .write(to: try XCTUnwrap(outputFolder).appendingPathComponent(String(format: "%02d %@.png", pictureCount, name)))
    }
}
#endif
