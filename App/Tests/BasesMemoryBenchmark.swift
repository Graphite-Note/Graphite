/**
 * File: BasesMemoryBenchmark.swift
 * --------------------------------
 * Layer: Tests
 * Description: Benchmark: what a note with 14 embedded bases, and one large base of cards with covers, take of the app's
 *              memory on the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Runs only with `TEST_RUNNER_GRAPHITE_BENCHMARKS=1`, like every benchmark of `PerformanceBenchmarkTests`, and prints one
/// `GRAPHITE-BENCH` line per step. The records and results themselves are measured by `GraphiteBenchmarks bases`; here the
/// whole app is, with its views and thumbnails.
extension PerformanceBenchmarkTests {
    private static let noteCount = 4_000
    private static let coverCount = 200

    func testMemoryOfTheBasesOfANote() async throws {
        let directory = try TemporaryVault.make(prefix: "BasesMemory", for: self).root
        try Self.writeVault(to: directory)
        let index = try VaultIndex(databaseURL: try TemporaryVault.make(prefix: "BasesMemoryIndex", for: self).root.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: directory)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = index
        await workspace.open(try VaultPath("Plain.md"))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }

        for run in 1...3 {
            try await printFootprint(of: "plain-note", run: run)
            for (scenario, path) in [("fourteen-bases", "Dashboard.md"), ("large-base-of-cards", "Large.base")] {
                await workspace.open(try VaultPath(path), placement: .currentTab)
                try await printFootprint(of: scenario, run: run)
                for scrollView in Self.scrollViews(in: window) where scrollView.contentSize.height > scrollView.bounds.height * 1.5 {
                    for _ in 0..<12 {
                        scrollView.contentOffset.y = min(scrollView.contentOffset.y + 700, scrollView.contentSize.height - scrollView.bounds.height)
                        try await LiveApplicationClock().sleep(for: .milliseconds(120))
                    }
                }
                try await printFootprint(of: scenario + "-scrolled", run: run)
                await workspace.open(try VaultPath("Plain.md"), placement: .currentTab)
            }
        }
    }

    /// The footprint once it has stopped changing: the bases have loaded and their thumbnails are drawn.
    private func printFootprint(of scenario: String, run: Int) async throws {
        var last = ProcessResourceUsage.memoryFootprintBytes(), highest = last, stillSince = ContinuousClock.now
        try await waitUntil("the footprint settles", timeoutSeconds: 60, pollingIntervalSeconds: 0.05) {
            let footprint = ProcessResourceUsage.memoryFootprintBytes()
            highest = max(highest, footprint)
            if footprint > last + 1_000_000 || last > footprint + 1_000_000 {
                last = footprint
                stillSince = ContinuousClock.now
            }
            return ContinuousClock.now - stillSince > .seconds(2)
        }
        print("GRAPHITE-BENCH platform=\(Self.platformNameForMeasurement) scenario=bases-memory-\(scenario) run=\(run) "
            + "footprint_mb=\(last / 1_000_000) highest_mb=\(highest / 1_000_000)")
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { scrollView in [scrollView] } ?? []) + view.subviews.flatMap(scrollViews)
    }

    private static func writeVault(to root: URL) throws {
        for folder in ["Places", "Covers"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for number in 0..<coverCount {
            let cover = UIGraphicsImageRenderer(size: CGSize(width: 1_600, height: 1_200), format: format).jpegData(withCompressionQuality: 0.7) { context in
                UIColor(hue: CGFloat(number) / CGFloat(coverCount), saturation: 0.6, brightness: 0.9, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1_600, height: 1_200))
            }
            try cover.write(to: root.appendingPathComponent("Covers/Cover \(number).jpg"))
        }
        for number in 0..<noteCount {
            let text = "---\nkind: \(number.isMultiple(of: 3) ? "hotel" : "restaurant")\ncity: City \(number % 40)\nrating: \(number % 5)\n"
                + "cover: \"[[Cover \(number % coverCount).jpg]]\"\n---\nA visit. See [[Place \(number + 1)]].\n"
            try Data(text.utf8).write(to: root.appendingPathComponent("Places/Place \(number).md"))
        }
        let bases = (0..<14).map { number in
            let view = number.isMultiple(of: 5) ? "  - type: cards\n    name: Cards\n    image: note.cover\n" : "  - type: table\n    name: Table\n"
            return "```base\nfilters: city == \"City \(number)\"\nviews:\n\(view)    order: [file.name, note.city, note.rating]\n```\n"
        }
        try Data(("# Dashboard\n\n" + bases.joined(separator: "\n")).utf8).write(to: root.appendingPathComponent("Dashboard.md"))
        try Data("filters: kind == \"restaurant\"\nviews:\n  - type: cards\n    name: Cards\n    image: note.cover\n    order: [file.name, note.city]\n".utf8)
            .write(to: root.appendingPathComponent("Large.base"))
        try Data("# Plain\n\nNo base here.\n".utf8).write(to: root.appendingPathComponent("Plain.md"))
    }
}
#endif
