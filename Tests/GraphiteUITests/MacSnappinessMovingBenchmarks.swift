/**
 * File: MacSnappinessMovingBenchmarks.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: What a person at the Mac sees move, timed in a window over made-up files: the pages of a PDF, a canvas moved and
 *              zoomed, the graph, a library folder of 900 files opened and scrolled, and a long note made into a PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */
#if os(macOS)
import XCTest
import SwiftUI
import AppKit
import GraphiteCore
@testable import GraphiteUI
import GraphiteFixtures
import GraphiteTestSupport

/// Run as the other waits of the Mac (`MacSnappinessBenchmarks`). They open the small made-up vault: what moves does not
/// depend on the vault's size.
extension PerformanceBenchmarkTests {
    /// Through the pages of a PDF in the whole window with the wheel, 40 points a frame, whose bar and page number follow the page.
    func testMacScrollingAPDF() async throws {
        let (workspace, window, quietWatch) = try await openForMoving()
        for file in ["PDFs/Lecture slides.pdf", "Notebooks/Lab notebook.pdf", "PDFs/Dense formula sheet.pdf"] {
            let path = try VaultPath("Release/\(file)")
            _ = try await quietWatch.measure({ Task { await workspace.open(path, placement: .currentTab) } }, until: { workspace.pdfSession?.pdfView != nil })
            let session = try XCTUnwrap(workspace.pdfSession)
            let scrollView = try XCTUnwrap(session.pdfView?.firstView(of: NSScrollView.self))
            for round in 1...2 {
                let scenario = "scroll-pdf:\(path.stem.replacingOccurrences(of: " ", with: "_"))"
                try await scroll(scrollView, in: window, scenario: scenario, round: round, frameCount: 150)
            }
            print("GRAPHITE-CHECK pages=\(session.pageCount) page=\(session.currentPageIndex)")
        }
    }

    /// The release vault's board moved across and zoomed out and in, a step a frame, as two fingers on the trackpad do.
    func testMacMovingACanvas() async throws {
        let (workspace, window, quietWatch) = try await openForMoving()
        for (name, path) in [("small", try VaultPath("Release/Canvas/Course map.canvas")), ("large", try VaultPath(Self.largeBoardPath))] {
            _ = try await quietWatch.measure({ Task { await workspace.open(path, placement: .currentTab) } }, until: { workspace.canvasSession != nil })
            let session = try XCTUnwrap(workspace.canvasSession)
            let start = session.viewport
            for round in 1...2 {
                let moving = BenchmarkMeasurement(scenario: "canvas-move:\(name)", run: round)
                for step in 0..<120 {
                    await moving.measureFrame {
                        session.scrollByTrackpad(by: CGSize(width: step < 60 ? -14 : 14, height: step < 60 ? -10 : 10),
                                                 step: step == 0 ? .began : .moved, seconds: Double(step) / 60)
                        Self.draw(window)
                    }
                }
                session.scrollByTrackpad(by: .zero, step: .lifted, seconds: 2)
                moving.finish()
                session.setViewport(start, animated: false)
                let zooming = BenchmarkMeasurement(scenario: "canvas-zoom:\(name)", run: round)
                session.beginPinch()
                for step in 0..<120 {
                    await zooming.measureFrame {
                        session.continuePinch(by: step < 60 ? 0.985 : 1 / 0.985, around: CGPoint(x: 400, y: 300))
                        Self.draw(window)
                    }
                }
                session.endPinch()
                zooming.finish()
                session.setViewport(start, animated: false)
            }
        }
    }

    /// A folder of 900 notes, pictures and PDFs in the library: opened, left, and scrolled 60 points a frame down and back.
    func testMacTheLibrary() async throws {
        let (workspace, _, _) = try await openForMoving()
        let library = LibraryModel()
        let hosting = NSHostingView(rootView: LibraryView(library: library, vault: workspace.libraryVault,
                                                          actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                                                          entries: workspace.libraryEntryPresentation { _, _ in }))
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1_440, height: 860), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        hosting.sizingOptions = []
        window.contentView = hosting
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: 40)
        _ = try await quietWatch.measure({}, until: { library.hasListedFolder })
        let folder = try VaultPath(Self.mixedFolder)
        var opening: [MainThreadQuietWatch.Measurement] = [], leaving: [MainThreadQuietWatch.Measurement] = []
        for _ in 0..<5 {
            opening.append(try await quietWatch.measure({ Task { await library.show(folder) } },
                                                        until: { library.folder == folder && library.hasListedFolder }))
            leaving.append(try await quietWatch.measure({ Task { await library.show(.root) } }, until: { library.folder == .root && library.hasListedFolder }))
        }
        MainThreadQuietWatch.report(scenario: "library-folder-open", shape: .small, measurements: opening)
        MainThreadQuietWatch.report(scenario: "library-folder-leave", shape: .small, measurements: leaving)
        _ = try await quietWatch.measure({ Task { await library.show(folder) } }, until: { library.folder == folder && library.hasListedFolder })
        let scrollView = try XCTUnwrap(hosting.firstView(of: NSScrollView.self))
        for round in 1...2 { try await scroll(scrollView, in: window, scenario: "scroll-library", round: round, frameCount: 120, points: 60) }
    }

    /// The long lecture made into a PDF, as Export to PDF does, and how long the main thread stands still at most meanwhile.
    func testMacANoteToPDF() async throws {
        let (workspace, window, _) = try await openForMoving()
        for (name, file) in [("made-up", OwnerShapedVault.longLecturePath), ("release", "Release/Lectures/Long lecture.md"), ("tables", "Release/Tables.md")] {
            let source = try XCTUnwrap(workspace.noteShareSource(for: try VaultPath(file)))
            for round in 1...3 {
                let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: 10)
                var pdf: Data?
                let measurement = try await quietWatch.measure({
                    Task { do { pdf = try await source.makePDF { _ in } } catch { pdf = Data(); XCTFail("\(error)") } }
                }, until: { pdf != nil })
                MainThreadQuietWatch.report(scenario: "note-to-pdf:\(name):\(round):\(pdf?.count ?? 0)_bytes", shape: .small, measurements: [measurement])
            }
        }
    }

    // MARK: The files

    private static let mixedFolder = "Mixed"
    private static let largeBoardPath = "Release/Canvas/Large board.canvas"

    private func openForMoving() async throws -> (WorkspaceModel, NSWindow, MainThreadQuietWatch) {
        let (workspace, window) = try await ViewSwitchingWindow.open(.small, for: self) { vault in
            let release = vault.appendingPathComponent("Release")
            try FileManager.default.copyItem(at: FixtureFolders.releaseVault, to: release)
            try Self.writeMixedFolder(into: vault.appendingPathComponent(Self.mixedFolder), copying: release)
            try Self.largeBoard().write(to: vault.appendingPathComponent(Self.largeBoardPath))
        }
        let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: 40)
        _ = try await quietWatch.measure { workspace.preferences.library.presentation = .list }
        return (workspace, window, quietWatch)
    }

    /// 600 notes, 200 pictures and 100 PDFs, whose names sort one among the other.
    private static func writeMixedFolder(into folder: URL, copying release: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pictures = ["Bar chart.png", "Circuit sketch.png", "Sunset over hills.png", "Rings.jpg"]
            .map { name in release.appendingPathComponent("Attachments/\(name)") }
        let documents = ["PDFs/Lecture slides.pdf", "PDFs/Annotated handout.pdf", "Notebooks/Lab notebook.pdf"].map(release.appendingPathComponent)
        for number in 0..<900 {
            let name = String(format: "Item %03d", number)
            switch number % 9 {
            case 2, 6:
                let picture = pictures[number / 4 % pictures.count]
                try FileManager.default.copyItem(at: picture, to: folder.appendingPathComponent(name).appendingPathExtension(picture.pathExtension))
            case 4:
                let document = documents[number / 9 % documents.count]
                try FileManager.default.copyItem(at: document, to: folder.appendingPathComponent(name).appendingPathExtension("pdf"))
            default:
                let paragraph = "The inverter's delay grows with its load, **and** with it the energy of each transition.\n\n- a point\n- another\n\n"
                let text = "# \(name)\n\n" + String(repeating: paragraph, count: 6)
                try Data(text.utf8).write(to: folder.appendingPathComponent(name).appendingPathExtension("md"))
            }
        }
    }

    /// 400 cards of text in rows, each joined to the next.
    private static func largeBoard() throws -> Data {
        let nodes = (0..<400).map { number in
            ["id": "card\(number)", "type": "text", "x": number % 20 * 320, "y": number / 20 * 220, "width": 260, "height": 160,
             "text": "## Card \(number)\n\nThe *delay* of stage \(number), with $C_L V_{DD}^2$ and a [[Link target]]."] as [String: Any]
        }
        let edges = (0..<399).map { number in
            ["id": "edge\(number)", "fromNode": "card\(number)", "fromSide": "right", "toNode": "card\(number + 1)", "toSide": "left"]
        }
        return try JSONSerialization.data(withJSONObject: ["nodes": nodes, "edges": edges])
    }

    // MARK: Moving

    private static func draw(_ window: NSWindow) {
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    /// The wheel's events, one a frame, down and back up. Moving the clip view from code does not make PDFKit follow the page.
    private func scroll(_ scrollView: NSScrollView, in window: NSWindow, scenario: String, round: Int, frameCount: Int, points: Int32 = 40) async throws {
        let start = scrollView.contentView.bounds.minY
        for (way, delta) in [("down", -points), ("up", points)] {
            let scrolling = BenchmarkMeasurement(scenario: "\(scenario):\(way)", run: round)
            for _ in 0..<frameCount {
                let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
                let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
                await scrolling.measureFrame {
                    scrollView.scrollWheel(with: event)
                    Self.draw(window)
                }
            }
            scrolling.finish()
            print("GRAPHITE-CHECK scenario=\(scenario):\(way) moved_pt=\(Int(scrollView.contentView.bounds.minY - start))")
        }
    }
}
#endif
