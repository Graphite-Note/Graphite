/**
 * File: MacMarkdownEditorFixture.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A Mac note editor in a window, with a note in a temporary vault or one a workspace has open.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 01/01/2027
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Notes each Escape its editor passes on, and goes no further with it or with a command it does not have: AppKit plays the
/// alert sound for a key nothing takes.
final class EscapeNotingWindow: PinnedBackingScaleWindow {
    private(set) var escapeCount = 0
    /// Whether the window says that it is in full screen, which a test's window never is.
    var saysItIsInFullScreen = false

    override var styleMask: NSWindow.StyleMask {
        get { saysItIsInFullScreen ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            escapeCount += 1
        } else if responds(to: selector) {
            super.doCommand(by: selector)
        }
    }

    override func cancelOperation(_ sender: Any?) { escapeCount += 1 }
}

/// A Mac note editor in a window, built the way `NativeMarkdownEditor.makeNSView` builds
/// it, with a note in a temporary vault. Tests keep the fixture and call `tearDown`.
@MainActor
final class MacMarkdownEditorFixture {
    let session: MarkdownSession
    let coordinator: NativeMarkdownEditor.Coordinator
    let textView: MarkdownMacTextView
    let scrollView: NSScrollView
    let window: EscapeNotingWindow
    /// The fixture's own vault; nil for a note of a workspace's vault.
    private let temporaryVault: TemporaryVault?

    /// `backingScale` is the window's pixels to the point: 2 on a Retina display, 1 on the virtual display of a CI machine.
    convenience init(text: String, backingScale: CGFloat = 2) async throws {
        let temporaryVault = try TemporaryVault(prefix: "Vault")
        try temporaryVault.writeFile("Note.md", text: text)
        let store = VaultStore(root: temporaryVault.root)
        let notePath = try VaultPath("Note.md")
        let session = try MarkdownSession(path: notePath, snapshot: try await store.read(notePath), store: store, didSave: { _ in })
        try self.init(session: session, temporaryVault: temporaryVault, backingScale: backingScale)
    }

    /// The editor of a note a workspace has open.
    convenience init(showing session: MarkdownSession) throws {
        try self.init(session: session, temporaryVault: nil, backingScale: 2)
    }

    private init(session: MarkdownSession, temporaryVault: TemporaryVault?, backingScale: CGFloat) throws {
        self.session = session
        self.temporaryVault = temporaryVault
        let text = session.text
        coordinator = NativeMarkdownEditor.Coordinator(session: session, configuration: EditorConfiguration())
        scrollView = MarkdownMacTextView.makeScrollableTextView()
        // No scroller: with classic scroll bars one appears at the window's next layout and takes
        // its width. A CI machine's preferred scroller style also turns from overlay to classic at
        // a moment of its own while the tests run. TextKit then drops its layout for the new width,
        // so a test that scrolled first would find another line at that height, depending on when
        // that layout ran.
        scrollView.hasVerticalScroller = false
        textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = coordinator
        coordinator.connect(textView)
        coordinator.restyleEverything(in: textView)
        coordinator.scrollView = scrollView
        window = EscapeNotingWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backingScale: backingScale)
        window.contentView = scrollView
        scrollView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        textView.frame.size.width = 600
        window.showInvisibly()
        scrollView.layoutSubtreeIfNeeded()
        textView.layoutSubtreeIfNeeded()
    }

    /// Scrolls so the line starting at `characterLocation` is at the top, as a person's scrolling does.
    func scrollToTop(ofCharacter characterLocation: Int) {
        coordinator.scrollToTop(of: characterLocation, in: textView)
    }

    /// Puts the editor's scroll view back in the window after `suspend` took it out, as the
    /// pane's container does when a kept editor is shown again.
    func hostScrollViewAgain() {
        window.contentView = scrollView
        scrollView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        scrollView.layoutSubtreeIfNeeded()
        textView.layoutSubtreeIfNeeded()
    }

    func tearDown() {
        window.orderOut(nil)
        window.contentView = nil
        temporaryVault?.remove()
    }
}
#endif
