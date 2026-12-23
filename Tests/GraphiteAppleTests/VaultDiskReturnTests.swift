/**
 * File: VaultDiskReturnTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: When an external disk is back, every monitor of a vault on it is registered again and reports its vault
 *              as changed; one of a vault elsewhere, and one stopped meanwhile, are left alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import Synchronization
@testable import GraphiteApple
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

@MainActor
final class VaultDiskReturnTests: XCTestCase {
    /// What the disk's return reports, which it does on the main thread: macOS's own reports of the folders just made
    /// come on the monitor's queue.
    private final class ReportedPlaces: Sendable {
        private let places = Mutex<[String]>([])
        func add(_ location: URL?) {
            guard Thread.isMainThread else { return }
            places.withLock { places in places.append(location?.path ?? "") }
        }
        var all: [String] { places.withLock { places in places } }
    }

    private func registrations(of monitor: VaultMonitor) -> Int {
        NSFileCoordinator.filePresenters.filter { presenter in presenter === monitor }.count
    }

    func testEveryMonitorOnTheDiskListensAgainAndReportsItsVault() async throws {
        let disk = try TemporaryVault.make(prefix: "VaultDiskReturn", for: self)
        let otherDisk = try TemporaryVault.make(prefix: "VaultDiskReturnOther", for: self)
        let vaultFolder = disk.location(of: "Notes")
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: true)
        let firstWindow = ReportedPlaces(), secondWindow = ReportedPlaces(), closedWindow = ReportedPlaces(), elsewhere = ReportedPlaces()
        let firstMonitor = VaultMonitor(root: vaultFolder) { location in firstWindow.add(location) }
        let secondMonitor = VaultMonitor(root: vaultFolder) { location in secondWindow.add(location) }
        let closedMonitor = VaultMonitor(root: vaultFolder) { location in closedWindow.add(location) }
        let monitorElsewhere = VaultMonitor(root: otherDisk.root) { location in elsewhere.add(location) }
        defer { for monitor in [firstMonitor, secondMonitor, monitorElsewhere] { monitor.stop() } }
        closedMonitor.stop()

        let notificationCenter = NotificationCenter()
        let diskReturn = VaultDiskReturn(notificationCenter: notificationCenter)
        notificationCenter.post(name: NSWorkspace.didMountNotification, object: nil, userInfo: [NSWorkspace.volumeURLUserInfoKey: disk.root])

        try await waitUntil("both windows hear of their vault") { !firstWindow.all.isEmpty && !secondWindow.all.isEmpty }
        XCTAssertEqual(firstWindow.all, [vaultFolder.path])
        XCTAssertEqual(secondWindow.all, [vaultFolder.path])
        XCTAssertEqual([firstMonitor, secondMonitor, monitorElsewhere].map(registrations), [1, 1, 1], "Each is registered once, not twice.")
        XCTAssertEqual(registrations(of: closedMonitor), 0, "A window closed meanwhile does not listen again.")
        XCTAssertEqual(closedWindow.all, [])
        XCTAssertEqual(elsewhere.all, [], "A vault on another disk is left alone.")
        withExtendedLifetime(diskReturn) {}
    }
}
#endif
