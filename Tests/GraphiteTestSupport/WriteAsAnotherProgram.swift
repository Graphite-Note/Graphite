/**
 * File: WriteAsAnotherProgram.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Writes a file as another program does and waits until the system has reported it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation
import Synchronization

/// Hears what the system reports of the files in a folder, as the app's own monitor of a vault does.
private final class FolderReports: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let reportedNames = Mutex<Set<String>>([])

    init(folder: URL) {
        presentedItemURL = folder
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        super.init()
    }

    func presentedSubitemDidChange(at url: URL) { note(url) }
    func presentedSubitemDidAppear(at url: URL) { note(url) }

    func hasReport(of name: String) -> Bool { reportedNames.withLock { names in names.contains(name) } }

    private func note(_ url: URL) { _ = reportedNames.withLock { names in names.insert(url.lastPathComponent) } }
}

/// Writes `text` to a file of `folder` as another program does, and returns once the system has reported a change of it.
///
/// On a busy Mac the report comes more than a minute late, and in a simulator that has just started it may not come at all. The
/// text is written again until one came, so a test that waits for the app afterwards fails only when the app does nothing
/// with a report.
public func writeAsAnotherProgram(_ text: String, toFile name: String, in folder: URL, file: StaticString = #filePath, line: UInt = #line,
                                  isolation: isolated (any Actor)? = #isolation) async throws {
    let reports = FolderReports(folder: folder), location = folder.appendingPathComponent(name)
    NSFileCoordinator.addFilePresenter(reports)
    defer { NSFileCoordinator.removeFilePresenter(reports) }
    var nextWrite = ContinuousClock.now
    try await waitUntil("the system reports that \(name) changed", timeoutSeconds: 300, file: file, line: line) {
        if ContinuousClock.now >= nextWrite {
            try Data(text.utf8).write(to: location)
            nextWrite = ContinuousClock.now + .seconds(10)
        }
        return reports.hasReport(of: name)
    }
}
