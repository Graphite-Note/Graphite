/**
 * File: BaseCloudWaitTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A base whose file is only in the cloud: it is shown from what the index remembers, says what it waits for,
 *              and shows the file once it arrives.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI
import Synchronization
import XCTest
@testable import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseCloudWaitTests: XCTestCase {
    /// Files standing in for ones iCloud has not brought: reading one fails the test instead of waiting without end.
    private final class CloudFiles: Sendable {
        private struct WasRead: Error {}
        private let names = Mutex<Set<String>>([])
        private let asked = Mutex<[String]>([])

        var askedFor: [String] { asked.withLock { names in names } }
        func take(_ name: String) { names.withLock { names in _ = names.insert(name) } }
        func bring(_ name: String) { names.withLock { names in _ = names.remove(name) } }
        @Sendable func holds(_ location: URL) -> Bool { names.withLock { names in names.contains(location.lastPathComponent) } }

        @Sendable func contents(of location: URL) throws -> Data {
            guard !holds(location) else { throw WasRead() }
            return try Data(contentsOf: location)
        }

        var status: CloudFileStatus {
            CloudFileStatus(isNotDownloaded: holds, isDatalessPlaceholder: holds,
                            requestDownload: { [self] location in asked.withLock { names in names.append(location.lastPathComponent) } })
        }
    }

    private struct OpenVault {
        let root: URL
        let store: VaultStore
        let index: VaultIndex
        let cloud: CloudFiles
        let basePath: VaultPath

        @MainActor func makeModel() -> BaseDocumentModel { BaseDocumentModel(source: .file(basePath), contextPath: basePath, store: store, index: index) }
        func write(_ text: String) throws { try Data(text.utf8).write(to: basePath.url(in: root)) }
    }

    private static func baseText(viewName: String) -> String {
        "filters: 'file.inFolder(\"Notes\")'\nviews:\n  - type: table\n    name: \(viewName)\n"
    }

    private static func calendarBaseText(folder: String) -> String {
        "filters: 'file.inFolder(\"\(folder)\")'\nviews:\n  - type: calendar\n    name: Days\n    startDate: note.due\n"
    }

    private func openVault(remembersBase: Bool, baseText: String = baseText(viewName: "Trips")) async throws -> OpenVault {
        let files = ["Places.base": baseText, "Notes/Cairo.md": "---\ndue: 2026-11-28\n---\nText."]
        let root = try TemporaryVault.make(files: files, for: self).root.resolvingSymlinksInPath()
        let cloud = CloudFiles()
        let indexFolder = try TemporaryVault.make(prefix: "BaseCloudWaitIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"), cloudFileStatus: cloud.status)
        _ = try await index.reconcile(root: root)
        if remembersBase { try await index.rememberBasesOnThisDevice(root: root) }
        cloud.take("Places.base")
        return OpenVault(root: root, store: VaultStore(root: root, isOnlyInTheCloud: cloud.holds, readContents: cloud.contents), index: index, cloud: cloud,
                         basePath: try VaultPath("Places.base"))
    }

    private func rowNames(_ model: BaseDocumentModel) -> [String] { model.result?.rows.map(\.path.name) ?? [] }

    func testABaseInTheCloudIsShownAsTheIndexRemembersIt() async throws {
        let vault = try await openVault(remembersBase: true)
        let model = vault.makeModel()

        await model.reload()

        XCTAssertEqual(rowNames(model), ["Cairo.md"])
        XCTAssertEqual(model.cloudWait, .showingCurrentText)
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.loadErrorMessage)
        XCTAssertFalse(model.canEditDefinition, "The file it would be written to is not here.")
        XCTAssertNil(model.cloudWaitMessage(isEmbedded: true), "Nothing is missing from the note.")
        XCTAssertNotNil(model.cloudWaitMessage(isEmbedded: false))
    }

    func testABaseChangedSinceSaysThatItIsAnEarlierOne() async throws {
        let vault = try await openVault(remembersBase: true)
        try vault.write(Self.baseText(viewName: "Trips of the year"))
        let model = vault.makeModel()

        await model.reload()

        XCTAssertEqual(model.selectedView?.name, "Trips")
        XCTAssertEqual(model.cloudWait, .showingEarlierText)
        XCTAssertNotNil(model.cloudWaitMessage(isEmbedded: true))
    }

    func testABaseNeverReadHereSaysWhatItWaitsForAndShowsItOnceItArrives() async throws {
        let vault = try await openVault(remembersBase: false)
        let model = vault.makeModel()
        await model.reload()
        XCTAssertEqual(model.cloudWait, .withNothingToShow)
        XCTAssertFalse(model.isLoading, "No spinner without end.")

        let clock = ManualClock()
        let following = Task { await model.followFileInTheCloud(clock: clock) }
        try await waitUntil("the first look found nothing") { clock.pendingSleepDurations == [.seconds(1)] }
        clock.advance(by: .seconds(1))
        try await waitUntil("the second look waits longer") { clock.pendingSleepDurations == [.seconds(2)] }
        XCTAssertNil(model.result)
        vault.cloud.bring("Places.base")
        clock.advance(by: .seconds(2))
        await following.value

        XCTAssertEqual(vault.cloud.askedFor, ["Places.base"], "Asked for once.")
        XCTAssertEqual(rowNames(model), ["Cairo.md"])
        XCTAssertNil(model.cloudWait)
        XCTAssertTrue(model.canEditDefinition)
    }

    /// The view follows the file for as long as the base waits, so its task is cancelled the moment the wait ends, before the
    /// rows are there. Cancelled at that very moment here, which a view only does when the query is slow.
    func testTheRowsStillComeWhenTheFollowingTaskEndsWithTheWait() async throws {
        let vault = try await openVault(remembersBase: false)
        let model = vault.makeModel()
        await model.reload()
        let clock = ManualClock()
        let following = Task { await model.followFileInTheCloud(clock: clock) }
        try await waitUntil("the first look found nothing") { clock.pendingSleepDurations == [.seconds(1)] }
        withObservationTracking { _ = model.cloudWait } onChange: { following.cancel() }

        vault.cloud.bring("Places.base")
        clock.advance(by: .seconds(1))
        await following.value

        XCTAssertTrue(following.isCancelled)
        XCTAssertEqual(rowNames(model), ["Cairo.md"])
    }

    func testABaseOnScreenKeepsItsRowsWhenItsFileIsTakenAway() async throws {
        let vault = try await openVault(remembersBase: false)
        vault.cloud.bring("Places.base")
        let model = vault.makeModel()
        await model.reload()
        vault.cloud.take("Places.base")

        await model.reload()

        XCTAssertEqual(rowNames(model), ["Cairo.md"])
        XCTAssertFalse(model.isLoading)
        XCTAssertNotNil(model.cloudWait)
    }

    /// The copy removes events the base no longer shows, so only the base as its file has it now may decide that.
    func testCalendarCopyLeavesTheCalendarAloneWhileOnlyAnEarlierBaseIsHere() async throws {
        let vault = try await openVault(remembersBase: true, baseText: Self.calendarBaseText(folder: "Notes"))
        let calendarStore = FakeCalendarCopyStore(access: .granted)
        let defaults = try IsolatedDeviceState.make(prefix: "BaseCloudWaitTests", for: self).preferences
        let controller = CalendarCopyController(clock: ManualClock(), store: calendarStore, defaults: defaults)
        controller.currentDate = { Date(timeIntervalSince1970: 1_795_651_200) } // 2026-11-26 UTC
        let source = CalendarCopySource(vaultName: "Study", bases: BaseVaultAccess(store: vault.store, index: vault.index),
                                        settings: CalendarCopySettings(basePath: vault.basePath, viewName: "Days"))
        controller.copyNow(source)
        try await waitUntil("the base as its file has it is copied") { !controller.isWorking }
        var titles = await calendarStore.graphiteEvents().map(\.title)
        XCTAssertEqual(titles, ["Cairo"], "\(controller.status)")

        try vault.write(Self.calendarBaseText(folder: "Elsewhere"))
        controller.copyNow(source)
        try await waitUntil("the second copy ends") { !controller.isWorking }

        guard case .failed = controller.status else { return XCTFail("Refused: \(controller.status)") }
        titles = await calendarStore.graphiteEvents().map(\.title)
        XCTAssertEqual(titles, ["Cairo"])
    }

    #if os(macOS)
    func testAnEmbeddedBaseShowsItsRowsOnceItsFileArrives() async throws {
        let vault = try await openVault(remembersBase: false)
        let note = try VaultPath("Notes/Cairo.md")
        let cache = EmbeddedBaseModelCache()
        let view = EmbeddedBaseView(basePath: vault.basePath, viewName: nil, embeddingNote: note, store: vault.store, index: vault.index, contentVersion: 1,
                                    open: { _ in }, openBase: nil, filesChanged: { _ in }, modelCache: cache)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        defer { window.close() }
        let identity = EmbeddedBaseView.EmbedIdentity(source: .file(vault.basePath), embeddingNote: note, viewName: nil)
        let model = cache.model(for: identity) { vault.makeModel() }
        try await waitUntil("the base says what it waits for") { model.cloudWait == .withNothingToShow }

        vault.cloud.bring("Places.base")

        try await waitUntil("the rows are there") { model.result?.rows.count == 1 }
    }
    #endif
}
