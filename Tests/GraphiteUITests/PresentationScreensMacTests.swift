/**
 * File: PresentationScreensMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: While a note is presented the Mac's screens stay on, the menu bar and the Dock come back at its end, and
 *              a presentation asked for twice starts once. No screen is covered: the tests tell Graphite there is none.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import IOKit.pwr_mgt
import ObjectiveC
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PresentationScreensMacTests: XCTestCase {
    /// What Graphite asked of the menu bar and the Dock, in order; the system is not asked.
    private var askedOptions: [NSApplication.PresentationOptions] = []
    private nonisolated static var holdReason: NSString { "Presenting a note" }

    override func setUp() async throws {
        _ = NSApplication.shared
        askedOptions = []
        let screens = try XCTUnwrap(class_getClassMethod(NSScreen.self, #selector(getter: NSScreen.screens)))
        let readsOptions = try XCTUnwrap(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.presentationOptions)))
        let setsOptions = try XCTUnwrap(class_getInstanceMethod(NSApplication.self, #selector(setter: NSApplication.presentationOptions)))
        let noScreen: @convention(block) (AnyObject) -> NSArray = { _ in [] }
        let lastAsked: @convention(block) (NSApplication) -> UInt = { [weak self] _ in self?.askedOptions.last?.rawValue ?? 0 }
        let noted: @convention(block) (NSApplication, UInt) -> Void = { [weak self] _, options in
            self?.askedOptions.append(NSApplication.PresentationOptions(rawValue: options))
        }
        for (method, answer) in [(screens, imp_implementationWithBlock(noScreen)), (readsOptions, imp_implementationWithBlock(lastAsked)),
                                 (setsOptions, imp_implementationWithBlock(noted))] {
            let systems = method_setImplementation(method, answer)
            addTeardownBlock { @MainActor in method_setImplementation(method, systems) }
        }
    }

    /// Leaves the screens alone in a test whose presentation nobody ends: its End button is in the window that is not there.
    private func leaveTheScreensAlone() throws {
        typealias BeginActivity = @convention(c) (ProcessInfo, Selector, UInt64, NSString) -> any NSObjectProtocol
        let selector = #selector(ProcessInfo.beginActivity(options:reason:))
        let begins = try XCTUnwrap(class_getInstanceMethod(type(of: ProcessInfo.processInfo), selector))
        let systems = method_getImplementation(begins)
        let systemsBegin = unsafeBitCast(systems, to: BeginActivity.self)
        let holdsNothing: @convention(block) @Sendable (ProcessInfo, UInt64, NSString) -> any NSObjectProtocol = { process, options, reason in
            reason == Self.holdReason ? NSObject() : systemsBegin(process, selector, options, reason)
        }
        method_setImplementation(begins, imp_implementationWithBlock(holdsNothing))
        addTeardownBlock { @MainActor in method_setImplementation(begins, systems) }
    }

    /// How often this process holds the screens on for a presentation, as the system lists it.
    private func screenHoldCount() throws -> Int {
        var list: Unmanaged<CFDictionary>?
        XCTAssertEqual(IOPMCopyAssertionsByProcess(&list), kIOReturnSuccess)
        let holds = try XCTUnwrap(list?.takeRetainedValue() as? [Int: [[String: Any]]])[Int(ProcessInfo.processInfo.processIdentifier)] ?? []
        return holds.filter { hold in
            hold[kIOPMAssertionNameKey] as? String == Self.holdReason as String
                && [kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep].contains(hold[kIOPMAssertionTypeKey] as? String)
        }.count
    }

    private func vault() throws -> (vault: ReadingVault, note: VaultPath) {
        let folder = try TemporaryVault.make(prefix: "PresentationScreens", for: self)
        _ = try folder.writeFile("Sampling.md", text: "# Sampling\n\n---\n\n# Nyquist\n")
        let index = try VaultIndex(databaseURL: folder.cacheDirectory.appendingPathComponent("index.sqlite"))
        addTeardownBlock { try? FileManager.default.removeItem(at: folder.cacheDirectory) } // Best-effort removal of a temporary folder.
        return (try XCTUnwrap(ReadingVault(folder.root, index)), try VaultPath("Sampling.md"))
    }

    private let appearance = PresentationAppearance(noteTheme: nil, typography: .standard, codeColorTheme: .obsidian, accent: .blue, colorScheme: .light)

    func testTheScreensStayOnUntilThePresentationEndsAndTheMenuBarAndTheDockComeBack() async throws {
        let (vault, note) = try vault()
        let source = NotePresentationSource(text: "# Sampling\n\n---\n\n# Nyquist\n", path: note, vault: vault, configuration: ReadingConfiguration())
        let presentation = NotePresentation.started(from: source, clock: LiveApplicationClock(),
                                                    pencil: PresentationPencilChoices(tool: .laser, inkColor: .red, laserStyle: .dot))
        let windows = MacPresentationWindows(presentation: presentation, appearance: appearance, end: {})
        XCTAssertEqual(try screenHoldCount(), 0)
        windows.show(mainScreen: nil)
        try await waitUntil("the system lists the hold on the screens") { try screenHoldCount() == 1 }
        XCTAssertEqual(askedOptions, [[.hideDock, .hideMenuBar]])
        windows.close()
        try await waitUntil("the screens may go dark again") { try screenHoldCount() == 0 }
        XCTAssertEqual(askedOptions, [[.hideDock, .hideMenuBar], []], "The menu bar and the Dock come back.")
    }

    func testAPresentationAskedForTwiceWhileItsNoteIsReadStartsOnce() async throws {
        try leaveTheScreensAlone()
        let (vault, note) = try vault()
        var action: NotePresentationAction?
        let defaults = try IsolatedDeviceState.make(prefix: "PresentationScreens", for: self).preferences
        let launcher = NotePresentationLauncher(isEnabled: true, focusedNote: nil, vault: vault, readingConfiguration: ReadingConfiguration(),
                                                appearance: appearance, deviceDefaults: defaults, clock: LiveApplicationClock())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: PresentationActionReader { found in action = found }.modifier(launcher))
        window.showInvisibly()
        try await waitUntil("the window offers Start Presentation") {
            window.contentView?.layoutSubtreeIfNeeded()
            return action != nil
        }
        let start = try XCTUnwrap(action).start
        start(note)
        start(note)
        try await waitUntil("the presentation starts") { !askedOptions.isEmpty }
        // Asked for after both, the note is read once more: by then the second one's reading is over too.
        for _ in 0..<3 { _ = try await NotePDFExportPresentation.printedNote(at: note, in: vault, focusedNote: nil) }
        XCTAssertEqual(askedOptions, [[.hideDock, .hideMenuBar]], "A second start would take the hidden menu bar as what to go back to.")
    }
}

/// Hands on the Start Presentation the launcher around it offers.
private struct PresentationActionReader: View {
    let found: (NotePresentationAction?) -> Void
    @Environment(\.notePresentation) private var notePresentation

    var body: some View {
        Color.clear.onAppear { found(notePresentation) }
    }
}
#endif
