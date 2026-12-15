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
