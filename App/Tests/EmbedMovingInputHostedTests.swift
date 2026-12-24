/**
 * File: EmbedMovingInputHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Moving embeds in Live Preview with the inputs the simulator has no hardware for, sent through UIKit's
 *              own event path: Apple Pencil's touches lift a picture, which is then moved, VoiceOver's Move Up and Move Down
 *              reach the embed with the accessibility runtime on, a finger lifts a callout's picture out, and a
 *              finger on a picture's corner handle still resizes it (Docs/Embed-moving-todo.md, Later).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The checks of Docs/Embed-moving-todo.md's Later section, with touches made by `SynthesizedTouches`: a long press
/// reaches the embed's `UIDragInteraction` and a drag the resize handle's pan as the screen's touches do, Pencil's
/// marked as Apple Pencil's. The system's drag session, once lifted, follows only the screen's own touches, so a drop
/// is driven through the mover's entry points (`updateTarget`, `dropMove`), as `EmbedMovingHostedTests` does.
@MainActor
final class EmbedMovingInputHostedTests: XCTestCase {
    private var window: UIWindow?
    private static let fillerLines = (1...30).map { number in "Filler line \(number) of made-up text." }.joined(separator: "\n\n")
    private let note = """
    # Moving

    Intro text.

    ![[Red.png|200]]

    Middle text.

    > [!note] Pictures
    > ![[Blue.png|160]]

    Last text.

    \(fillerLines)

    """

    override func tearDown() async throws {
        try? Self.setAccessibilityRuntimeEnabled(false)
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testApplePencilLiftsAPictureAndMovesItBetweenBlocks() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        XCTAssertTrue(SynthesizedTouches.canMakePencilTouches, "UIKit lets a made touch be marked as Apple Pencil's.")
        let (editor, session, window) = try await openNote(note)
        let view = try keyedBlockView(at: "![[Red.png", in: editor)
        let picture = try await settledPictureFrame(in: view)
        let start = view.convert(CGPoint(x: picture.midX, y: picture.midY), to: window)
        let destination = try linePoint(at: "Last text", in: editor, window: window)
        let pencil = SynthesizedTouches(window: window, touchType: .pencil)
        let moving = try mover(of: editor)
        let lifted = await liftWithLongPress(pencil, at: start, moving: moving)
        XCTAssertTrue(lifted, "A long press with the Pencil lifts the picture: the embed's drag takes Pencil touches.")
        XCTAssertEqual(moving.move?.isSinglePicture, true)
        // The system's drag session follows the screen's touches only, so the drop is driven through the mover's
        // own entry points, which the drop interaction calls, while the Pencil is still down.
        moving.updateTarget(atWindowPoint: destination)
        XCTAssertNotNil(moving.move?.markFrame, "The drop line shows where the Pencil holds the picture.")
        attachScreenshot(named: "The Pencil's picture held over the place before the last text", afterScreenUpdates: false)
        // The system's session, lifted by the made touch but blind to its moves, reports its own place to the drop
        // interaction whenever the run loop turns: the place under the touch is found again just before the drop.
        moving.updateTarget(atWindowPoint: destination)
        XCTAssertTrue(moving.dropMove())
        pencil.end()
        moving.endMove()
        XCTAssertTrue(session.text.contains("> ![[Blue.png|160]]\n\n![[Red.png|200]]\n\nLast text."), "\(session.text.prefix(160))")
        XCTAssertFalse(session.text.contains("Intro text.\n\n![[Red.png"))
        try await attachSettledScreenshot(in: editor, named: "The picture moved by the Pencil")
        editor.undoManager?.undo()
        try await waitUntil("one undo puts it back") { session.text == self.note }
    }

    func testVoiceOverReachesAnEmbedAndItsMoveDownAndMoveUpMoveIt() async throws {
        try Self.setAccessibilityRuntimeEnabled(true)
        let (editor, session, window) = try await openNote(note)
        var element: NSObject?
        try await waitUntil("VoiceOver finds an element with Move Up and Move Down over the picture") {
            let view = try? self.keyedBlockView(at: "![[Red.png", in: editor)
            element = Self.voiceOverElements(in: window).first { element in
                let names = (element.accessibilityCustomActions ?? []).map(\.name)
                return names.contains("Move Down") && names.contains("Move Up")
                    && view.map { view in view.convert(view.bounds, to: nil).intersects(element.accessibilityFrame) } ?? false
            }
            return element != nil
        }
        let embed = try XCTUnwrap(element)
        try perform("Move Down", on: embed)
        try await waitUntil("Move Down passes the next block") {
            session.text.contains("Intro text.\n\nMiddle text.\n\n![[Red.png|200]]\n\n> [!note]")
        }
        try await attachSettledScreenshot(in: editor, named: "The picture after VoiceOver's Move Down")
        var moved: NSObject?
        try await waitUntil("VoiceOver finds the picture's element again after the move") {
            let view = try? self.keyedBlockView(at: "![[Red.png", in: editor)
            moved = Self.voiceOverElements(in: window).first { element in
                (element.accessibilityCustomActions ?? []).map(\.name).contains("Move Up")
                    && view.map { view in view.convert(view.bounds, to: nil).intersects(element.accessibilityFrame) } ?? false
            }
            return moved != nil
        }
        try perform("Move Up", on: try XCTUnwrap(moved))
        try await waitUntil("Move Up takes it back") { session.text == self.note }
    }

    /// On a phone the properties' view carries no block menu, and VoiceOver found only the note's text (HUNT-1235).
    func testVoiceOverReachesTheNotesProperties() async throws {
        try Self.setAccessibilityRuntimeEnabled(true)
        let (_, _, window) = try await openNote("---\nregion: North\ndone: false\n---\n# Moving\n\nIntro text.\n", movableBlockCount: 0)
        // They start folded where a page is narrow: their heading opens them.
        var hasOpenedThem = false
        try await waitUntil("VoiceOver finds the properties' rows") {
            let elements = Self.voiceOverElements(in: window)
            let labels = elements.compactMap(\.accessibilityLabel)
            if !hasOpenedThem, let heading = elements.first(where: { element in element.accessibilityLabel?.hasPrefix("Properties, ") == true }) {
                hasOpenedThem = heading.accessibilityActivate()
            }
            return labels.contains { label in label.contains("region") } && labels.contains { label in label.contains("Add Property") }
        }
    }

    func testAFingerLiftsACalloutsPictureOutOntoALineOfItsOwn() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (editor, session, window) = try await openNote(note)
        let callout = try keyedBlockView(at: "> [!note]", in: editor)
        let picture = try await settledPictureFrame(in: callout)
        let start = callout.convert(CGPoint(x: picture.midX, y: picture.midY), to: window)
        let destination = try linePoint(at: "Middle text", in: editor, window: window)
        let finger = SynthesizedTouches(window: window)
        let moving = try mover(of: editor)
        let lifted = await liftWithLongPress(finger, at: start, moving: moving)
        XCTAssertTrue(lifted, "A long press on the callout's picture lifts it.")
        guard case .calloutLine? = moving.move?.moved else { return XCTFail("The callout's picture is lifted alone, not the callout: \(String(describing: moving.move?.moved))") }
        moving.updateTarget(atWindowPoint: destination)
        XCTAssertNotNil(moving.move?.markFrame, "The drop line shows before the middle text.")
        attachScreenshot(named: "The callout's picture held over the place before the middle text", afterScreenUpdates: false)
        // The system's session, lifted by the made touch but blind to its moves, reports its own place to the drop
        // interaction whenever the run loop turns: the place under the touch is found again just before the drop.
        moving.updateTarget(atWindowPoint: destination)
        XCTAssertTrue(moving.dropMove())
        finger.end()
        moving.endMove()
        XCTAssertTrue(session.text.contains("![[Red.png|200]]\n\n![[Blue.png|160]]\n\nMiddle text.\n\n> [!note] Pictures\n"), "\(session.text.prefix(160))")
        XCTAssertFalse(session.text.contains("> ![[Blue.png"))
        try await attachSettledScreenshot(in: editor, named: "The callout's picture moved out")
        editor.undoManager?.undo()
        try await waitUntil("one undo puts it back") { session.text == self.note }
    }

    func testACalloutsPictureIsLiftedWhenABigTableInItDrawsOnlySomeOfItsPictures() async throws {
        let rows = (1...400).map { row in "> | \(row) | ![[Red.png|20]] |" }.joined(separator: "\n")
        let text = "# Moving\n\n![[Red.png|200]]\n\n> [!note] Pictures\n> ![[Blue.png|160]]\n>\n> | Row | Photo |\n> | --- | --- |\n\(rows)\n\nLast text.\n"
        let (editor, _, _) = try await openNote(text)
        let callout = try keyedBlockView(at: "> [!note]", in: editor)
        let moving = try mover(of: editor)
        func drawn(_ name: String) -> [CGRect] {
            (RenderedBlockEditSourceMenu.installed(on: callout)?.context.drawnPictures?.frames ?? []).filter { picture in picture.path.name == name }.map(\.frame)
        }
        try await waitUntil("the callout's picture and the table's first ones are drawn") { drawn("Blue.png").count == 1 && !drawn("Red.png").isEmpty }
        XCTAssertLessThan(drawn("Red.png").count, 400, "Not all the table's rows are drawn, or this proves nothing.")
        let blue = try XCTUnwrap(drawn("Blue.png").first)
        guard case .calloutLine(let line)? = moving.movedEmbed(at: CGPoint(x: blue.midX, y: blue.midY), in: callout) else {
            return XCTFail("The callout's own picture is lifted.")
        }
        XCTAssertEqual((text as NSString).substring(with: line), "> ![[Blue.png|160]]")
        let red = try XCTUnwrap(drawn("Red.png").first)
        XCTAssertNil(moving.movedEmbed(at: CGPoint(x: red.midX, y: red.midY), in: callout), "A table's picture stays in its cell.")
    }

    func testAFingerOnAPicturesCornerHandleStillResizesIt() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (editor, session, window) = try await openNote(note)
        let view = try keyedBlockView(at: "![[Red.png", in: editor)
        // The picture gets its height once it is read: a handle found earlier is still where the unread picture ends.
        _ = try await settledPictureFrame(in: view)
        var handle: UIView?
        try await waitUntil("the picture's corner handle") {
            handle = Self.subviews(of: view).first { subview in subview is ImageResizeTouchView && subview.window != nil && subview.bounds.width > 0 }
            return handle != nil
        }
        let corner = try XCTUnwrap(handle)
        let start = corner.convert(CGPoint(x: corner.bounds.midX, y: corner.bounds.midY), to: window)
        let finger = SynthesizedTouches(window: window)
        await finger.drag(from: start, to: CGPoint(x: start.x + 80, y: start.y + 10), steps: 16)
        try await waitUntil("the drag writes the wider size into the embed") {
            // The pan starts once the finger has moved a few points, which the width does not count.
            Self.embedWidth(of: "Red.png", in: session.text).map { width in width >= 250 && width <= 280 } ?? false
        }
        XCTAssertNil(try mover(of: editor).move, "A drag on the handle lifts nothing.")
        XCTAssertTrue(session.text.contains("Intro text.\n\n![[Red.png|"), "The picture stays where it was.")
        try await attachSettledScreenshot(in: editor, named: "The picture made wider by its corner handle")
        editor.undoManager?.undo()
        try await waitUntil("one undo gives back its width") { session.text == self.note }
    }

    // MARK: Gestures

    /// Puts a touch down at `start` and holds it still until the embed's drag lifts what is under it, as a person
    /// waits for a picture to rise; true once lifted. The touch stays down.
    private func liftWithLongPress(_ touches: SynthesizedTouches, at start: CGPoint, moving: TouchEmbedMoving) async -> Bool {
        touches.begin(at: [start])
        for _ in 0..<40 where moving.move == nil {
            await touches.hold(seconds: 0.05)
        }
        return moving.move != nil
    }

    // MARK: VoiceOver

    /// The elements VoiceOver moves through in `object`: an accessibility element stands for everything under it, as
    /// VoiceOver never goes inside one.
    private static func voiceOverElements(in object: NSObject) -> [NSObject] {
        if object.isAccessibilityElement { return [object] }
        if let view = object as? UIView, view.isHidden || view.alpha == 0 || view.accessibilityElementsHidden { return [] }
        if let children = object.accessibilityElements {
            return children.compactMap { child in child as? NSObject }.flatMap(voiceOverElements)
        }
        let count = object.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            return (0..<count).compactMap { index in object.accessibilityElement(at: index) as? NSObject }.flatMap(voiceOverElements)
        }
        return (object as? UIView)?.subviews.flatMap(voiceOverElements) ?? []
    }

    /// Runs the accessibility action VoiceOver lists under `name`, as choosing it in the rotor does.
    private func perform(_ name: String, on element: NSObject) throws {
        let action = try XCTUnwrap(element.accessibilityCustomActions?.first { action in action.name == name },
                                   "\((element.accessibilityCustomActions ?? []).map(\.name))")
        if let handler = action.actionHandler {
            XCTAssertTrue(handler(action))
        } else {
            let target = try XCTUnwrap(action.target as? NSObject)
            _ = target.perform(action.selector, with: action)
        }
    }

    /// Switches the simulator's accessibility runtime on or off for this process, as VoiceOver's being on or off does.
    private static func setAccessibilityRuntimeEnabled(_ isEnabled: Bool) throws {
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), "The simulator's accessibility library.")
        typealias Setter = @convention(c) (Int32) -> Void
        for name in ["_AXSSetAutomationEnabled", "_AXSApplicationAccessibilitySetEnabled"] {
            let symbol = try XCTUnwrap(dlsym(library, name), name)
            unsafeBitCast(symbol, to: Setter.self)(isEnabled ? 1 : 0)
        }
    }

    // MARK: Helpers

    private func mover(of editor: MarkdownTextView) throws -> TouchEmbedMoving {
        try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).embedMoving
    }

    /// The view whose block, by the key its drag holds, starts on the line holding `marker`.
    private func keyedBlockView(at marker: String, in editor: MarkdownTextView) throws -> UIView {
        let source = editor.text as NSString
        let lineStart = source.lineRange(for: NSRange(location: source.range(of: marker).location, length: 0)).location
        let moving = try mover(of: editor)
        return try XCTUnwrap(editor.subviews.first { view in
            view.interactions.compactMap { interaction in (interaction as? EmbedDragInteraction)?.blockKey }.first.flatMap(moving.blockLocation) == lineStart
        }, "The view over \(marker)")
    }

    /// Where the view draws its pictures, once they have loaded.
    private func pictureFrames(in view: UIView, count: Int) async throws -> [CGRect] {
        var frames: [CGRect] = []
        try await waitUntil("the pictures drawn") {
            frames = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.map(\.frame) ?? []
            return frames.count == count && frames.allSatisfy { frame in frame.width > 20 }
        }
        return frames
    }

    /// Where the view draws its one picture once the picture and the view stop moving, as the note lays itself out
    /// after the pictures load: a press picked earlier can land beside the picture.
    private func settledPictureFrame(in view: UIView) async throws -> CGRect {
        var last: (CGRect, CGRect)?
        var unchangedPolls = 0
        try await waitUntil("the picture and its view stop moving") {
            guard let picture = try? await self.pictureFrames(in: view, count: 1).first else { return false }
            let now = (picture, view.frame)
            unchangedPolls = last.map { last in last == now } ?? false ? unchangedPolls + 1 : 0
            last = now
            return unchangedPolls >= 15
        }
        return try XCTUnwrap(last?.0)
    }

    /// A point of the window just below the top of the line holding `text`.
    private func linePoint(at text: String, in editor: MarkdownTextView, window: UIWindow) throws -> CGPoint {
        let location = (editor.text as NSString).range(of: text).location
        let start = try XCTUnwrap(editor.position(from: editor.beginningOfDocument, offset: location))
        let caret = editor.caretRect(for: start)
        return editor.convert(CGPoint(x: caret.minX + 20, y: caret.minY + 2), to: window)
    }

    /// The width written in the embed of `name`, as in `![[Red.png|280]]`.
    private static func embedWidth(of name: String, in text: String) -> Int? {
        guard let range = text.range(of: "![[\(name)|"), let end = text[range.upperBound...].firstIndex(of: "]") else { return nil }
        return Int(text[range.upperBound..<end])
    }

    private static func subviews(of view: UIView) -> [UIView] {
        view.subviews.flatMap { child in [child] + subviews(of: child) }
    }

    private func openNote(_ text: String, movableBlockCount: Int = 2) async throws -> (MarkdownTextView, MarkdownSession, UIWindow) {
        let vault = try TemporaryVault.make(prefix: "EmbedMovingInput", files: ["Moving.md": text], for: self)
        let directory = vault.root
        for (name, color) in [("Red.png", UIColor.systemRed), ("Blue.png", .systemBlue)] {
            try Self.pictureData(color: color).write(to: directory.appendingPathComponent(name))
        }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        let path = try VaultPath("Moving.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        var found: MarkdownTextView?
        try await waitUntil("the note's editor with its embeds' views") {
            found = Self.textViews(in: controller.view).first { editor in editor.window != nil && editor.text == session.text && editor.bounds.width > 0 }
            return found.map { editor in editor.subviews.filter { view in view.interactions.contains { $0 is UIDragInteraction } }.count >= movableBlockCount } ?? false
        }
        let editor = try XCTUnwrap(found)
        editor.layoutIfNeeded()
        return (editor, session, window)
    }

    private static func textViews(in parent: UIView) -> [MarkdownTextView] {
        parent.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + textViews(in: child) }
    }

    /// A 4:3 picture of one colour.
    private static func pictureData(color: UIColor) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
        return try XCTUnwrap(image.pngData())
    }

    /// A picture of the test's window once the note's views have stopped moving after an edit laid them out again.
    private func attachSettledScreenshot(in editor: MarkdownTextView, named name: String) async throws {
        var last: [CGRect] = []
        var unchangedPolls = 0
        try await waitUntil("the note's views stop moving") {
            let frames = editor.subviews.filter { view in !view.isHidden }.map(\.frame)
            unchangedPolls = frames == last ? unchangedPolls + 1 : 0
            last = frames
            return unchangedPolls >= 25
        }
        attachScreenshot(named: name)
    }

    /// A picture of the test's window. Drawn while an embed is held, it must not wait for the screen's updates: the
    /// run loop would turn, and the system's drag session would move the drop line to where it believes the touch is.
    private func attachScreenshot(named name: String, afterScreenUpdates: Bool = true) {
        guard let window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: afterScreenUpdates)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
