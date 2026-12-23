/**
 * File: GraphiteDiagnostics.swift
 * -------------------------------
 * Layer: UI
 * Description: Starts keeping evidence of freezes, and tells it the kind of file shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import GraphiteCore
import GraphiteApple

/// Starts keeping evidence of freezes for the developer: the system's hang and crash reports,
/// Graphite's own main-thread watchdog (`DiagnosticRecords`), and on a device where it is
/// turned on, the record of every brief freeze (`ResponsivenessRecorder`). Called once as the
/// app starts.
public enum GraphiteDiagnostics {
    @MainActor public static func start() {
        MetricKitDiagnostics.shared.start()
        MainThreadWatchdog.shared.start()
        ResponsivenessRecorder.shared.startIfTurnedOn(defaults: .standard)
        DiagnosticContext.note("Graphite started")
    }
}

extension DiagnosticContext {
    /// The kind of file only, for the freeze records (`ResponsivenessRecorder`): names stay private.
    static func showsFile(_ path: VaultPath?) {
        set(path.map { path in "a .\(path.fileExtension) file" } ?? "no file", for: shownFileKey)
    }
}
