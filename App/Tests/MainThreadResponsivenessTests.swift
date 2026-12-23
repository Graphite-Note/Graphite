#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import PencilKit
import os
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The scenes the physical iPad froze in, kept responsive: a PDF whose view is built again and again, and a PDF
/// written on in a narrow window. The tests watch the main thread from another thread and listen for SwiftUI's own
/// warnings of update loops.
@MainActor
final class MainThreadResponsivenessTests: XCTestCase {
    private var window: UIWindow?
    private var directory: URL?
    private var workspace: WorkspaceModel?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        workspace = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }

    /// The main thread held for three seconds: the watchdog writes a record while it is held,
    /// with where the main thread was, and another once it answers.
    func testAMainThreadStallLeavesARecordWithWhereTheMainThreadWas() async throws {
        try XCTSkipIf(MainThreadWatchdog.isDebuggerAttached, "Under a debugger the watchdog does not run.")
        MainThreadWatchdog.shared.start()
        let before = records(named: "MainThreadStall")
        // The main thread stays blocked until the watchdog, which runs on a thread of its own, has
        // written its record: how soon it does depends on the machine, so no fixed time is used.
        let stallDeadline = ContinuousClock.now + .seconds(60)
        while records(named: "MainThreadStall-").subtracting(before).isEmpty, ContinuousClock.now < stallDeadline { usleep(50_000) }
        try await waitUntil("the record says when the stall ended") { !self.records(named: "MainThreadStallEnded-").subtracting(before).isEmpty }
        DiagnosticRecords.waitForPendingWrites()
        let stallRecords = records(named: "MainThreadStall-").subtracting(before)
        XCTAssertEqual(stallRecords.count, 1, "One record of the stall.")
        let stallText = try stallRecords.first.map { record in try String(contentsOf: record, encoding: .utf8) } ?? ""
        XCTAssertTrue(stallText.contains("mainThreadFrames"), stallText)
        XCTAssertTrue(stallText.contains("libsystem_kernel.dylib"), "The main thread was asleep in the kernel: \(stallText)")
        XCTAssertTrue(stallText.contains("\"uuid\""), "Images are listed for symbolication.")
        XCTAssertFalse(records(named: "MainThreadStallEnded-").subtracting(before).isEmpty, "A record says when it ended.")
    }

    private func records(named prefix: String) -> Set<URL> {
        guard let folder = DiagnosticRecords.folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return Set(files.filter { file in file.lastPathComponent.hasPrefix(prefix) })
    }

    /// A PDF's view built again and again, as switching tabs does: each view's Pencil
    /// palette and coordinator go with it. Every palette left behind made each of the PDF's
    /// updates ask all of them about the first responder (`PKToolPicker._toolPickersForWindow`
    /// under `updateToolPickerVisibility` in a 0x8BADF00D report, 2026-10-12).
    func testPDFViewsBuiltAgainLetGoOfTheirPalettes() async throws {
        let folder = try makeDirectory()
        let location = folder.appendingPathComponent("Paper.pdf")
        try Self.writeLecturePDF(to: location, pageCount: 3)
        let session = try await PDFSession.open(location)
        session.isWriting = true
        let controller = UIHostingController(rootView: AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 834, height: 1194)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        weak var firstPalette: PKToolPicker?
        weak var firstCoordinator: PDFAnnotationCoordinator?
        for round in 0..<6 {
            try await waitUntil { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator != nil && session.pdfView?.window != nil }
            if round == 0 {
                firstCoordinator = (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator
                firstPalette = firstCoordinator?.toolPicker
            }
            try await Task.sleep(for: .milliseconds(300))
            controller.rootView = AnyView(Text("Another tab"))
            try await waitUntil { session.pdfView?.window == nil }
            try await Task.sleep(for: .milliseconds(100))
            controller.rootView = AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        }
        try await Task.sleep(for: .seconds(1))
        XCTAssertNil(firstCoordinator, "The first view's coordinator went with its view.")
        XCTAssertNil(firstPalette, "The first view's palette went with its view.")
    }

    /// A PDF written on in a window beside another app, as on the physical iPad: SwiftUI reports no update cycle, and the
    /// main thread never stops answering for long.
    func testAPDFWrittenOnInANarrowWindowMakesNoUpdateCycle() async throws {
        let folder = try makeDirectory()
        try Self.writeLecturePDF(to: folder.appendingPathComponent("Paper.pdf"), pageCount: 17)
        let workspace = try await makeWorkspace(notes: ["Untitled.md": "Notes\n"], folder: folder)
        await workspace.open(try VaultPath("Untitled.md"))
        await workspace.open(try VaultPath("Paper.pdf"), placement: .newTab)
        let pdf = try XCTUnwrap(workspace.pdfSession)
        pdf.isWriting = true
        _ = try host(workspace, size: CGSize(width: 507, height: 1194))
        try await waitUntil { pdf.pdfView?.window != nil }
        // Listened to once the test's window has settled: building this window in a hosted
        // test, beside the app's own, prints SwiftUI cycle warnings in some full runs, which
        // the app's own window opening the same PDF does not (2026-10-13).
        try await Task.sleep(for: .seconds(1))
        let warnings = SwiftUIWarningCapture()
        warnings.start()
        defer { warnings.stop() }
        let probe = MainThreadProbe()
        probe.start()
        // Writing turned off and on again updates the pane, its canvases and the palette.
        for isWriting in [false, true, false, true] {
            pdf.isWriting = isWriting
            try await Task.sleep(for: .milliseconds(500))
        }
        let measurement = probe.stop()
        print("PDF written on, 507 points wide: \(measurement), \(warnings.summary)")
        XCTAssertEqual(warnings.count(of: SwiftUIWarningCapture.cycleMarker), 0, "SwiftUI found no update cycle.")
        XCTAssertLessThan(measurement.longestUnansweredSeconds, 1, "The main thread kept answering.")
    }

    // MARK: Helpers

    static func writeLecturePDF(to location: URL, pageCount: Int) throws {
        let text = String(repeating: "Processing-using-DRAM is an emerging paradigm that leverages the analog operational properties of DRAM circuitry to enable massively parallel in-DRAM computation. ", count: 18)
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).writePDF(to: location) { context in
            for _ in 0..<pageCount {
                context.beginPage()
                (text as NSString).draw(in: CGRect(x: 50, y: 50, width: 512, height: 692), withAttributes: [.font: UIFont.systemFont(ofSize: 11)])
            }
        }
    }

    private func makeDirectory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Responsiveness-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        directory = folder
        return folder
    }

    private func makeWorkspace(notes: [String: String], folder: URL? = nil) async throws -> WorkspaceModel {
        let folder = try folder ?? makeDirectory()
        for (name, text) in notes { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: folder)
        workspace.store = VaultStore(root: folder)
        let index = try VaultIndex(databaseURL: folder.appendingPathComponent("index.sqlite"))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { name in name.hasSuffix(".md") || name.hasSuffix(".pdf") }
        try await index.refresh(paths: names.map { name in try VaultPath(name) }, root: folder)
        workspace.index = index
        self.workspace = workspace
        return workspace
    }

    private func host(_ workspace: WorkspaceModel, size: CGSize) throws -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return controller
    }

}

/// Watches the main thread from another thread: the longest it took to answer, and how many
/// times its run loop woke up.
final class MainThreadProbe: @unchecked Sendable {
    struct Measurement: CustomStringConvertible {
        let longestUnansweredSeconds: Double
        let runLoopWakeUps: Int
        let elapsedSeconds: Double
        var wakeUpsPerSecond: Double { Double(runLoopWakeUps) / max(elapsedSeconds, 0.001) }
        var description: String {
            String(format: "longest stall %.0f ms, %.0f wake-ups/s", longestUnansweredSeconds * 1000, wakeUpsPerSecond)
        }
    }

    private struct State {
        var pingSentAt: Double?
        var longestUnanswered = 0.0
        var wakeUps = 0
        var isRunning = true
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private var observer: CFRunLoopObserver?
    private var startedAt = 0.0

    @MainActor func start() {
        startedAt = CFAbsoluteTimeGetCurrent()
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0) { [state] _, _ in
            state.withLock { state in state.wakeUps += 1 }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
        let thread = Thread { [state] in
            while state.withLock({ state in state.isRunning }) {
                let now = CFAbsoluteTimeGetCurrent()
                let shouldPing: Bool = state.withLock { state in
                    if let sentAt = state.pingSentAt {
                        state.longestUnanswered = max(state.longestUnanswered, now - sentAt)
                        return false
                    }
                    state.pingSentAt = now
                    return true
                }
                if shouldPing {
                    DispatchQueue.main.async { [state] in
                        let answeredAt = CFAbsoluteTimeGetCurrent()
                        state.withLock { state in
                            if let sentAt = state.pingSentAt { state.longestUnanswered = max(state.longestUnanswered, answeredAt - sentAt) }
                            state.pingSentAt = nil
                        }
                    }
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        thread.start()
    }

    @MainActor func stop() -> Measurement {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
        let elapsed = CFAbsoluteTimeGetCurrent() - startedAt
        return state.withLock { state in
            state.isRunning = false
            // The wake-ups the probe's own pings cause are not counted against the app.
            return Measurement(longestUnansweredSeconds: state.longestUnanswered, runLoopWakeUps: state.wakeUps, elapsedSeconds: elapsed)
        }
    }
}

/// Listens to the process's standard error, where the simulator copies the system log, for
/// SwiftUI's warnings of views that update themselves without end.
final class SwiftUIWarningCapture: @unchecked Sendable {
    static let cycleMarker = "Cycle detected through attribute"
    static let repeatedUpdateMarker = "tried to update multiple times per frame"

    private let pipe = Pipe()
    private var savedStandardError: Int32 = -1
    private let captured = OSAllocatedUnfairLock(initialState: "")

    func start() {
        savedStandardError = dup(STDERR_FILENO)
        let savedDescriptor = savedStandardError
        pipe.fileHandleForReading.readabilityHandler = { [captured] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            // Still shown in the test log.
            chunk.withUnsafeBytes { bytes in _ = write(savedDescriptor, bytes.baseAddress, bytes.count) }
            let text = String(decoding: chunk, as: UTF8.self)
            captured.withLock { captured in captured += text }
        }
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
    }

    func stop() {
        guard savedStandardError >= 0 else { return }
        fflush(stderr)
        dup2(savedStandardError, STDERR_FILENO)
        close(savedStandardError)
        savedStandardError = -1
        pipe.fileHandleForReading.readabilityHandler = nil
    }

    func count(of marker: String) -> Int {
        captured.withLock { captured in captured.components(separatedBy: marker).count - 1 }
    }

    var summary: String {
        "cycles \(count(of: Self.cycleMarker)), repeated updates \(count(of: Self.repeatedUpdateMarker))"
    }
}
#endif
