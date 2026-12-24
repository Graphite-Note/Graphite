import AppIntents
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteUI

@main
struct GraphiteApp: App {
    #if os(macOS)
    /// Saves what is open before Graphite quits.
    @NSApplicationDelegateAdaptor(GraphiteApplicationDelegate.self) private var applicationDelegate
    #else
    /// Puts back the menu bar's groups UIKit refuses over a shortcut of its own (`MenuBarRefusedGroups`).
    @UIApplicationDelegateAdaptor(GraphiteApplicationDelegate.self) private var applicationDelegate
    #endif

    /// How this launch was asked to run, read here once from the process and passed on from
    /// here: the hosted tests launch the app in `.hostedTests` (`LaunchMode`).
    private let launchMode: LaunchMode
    /// What every window shares (the preferences, the vault list, the add-on packs), built
    /// once here; each window builds its own workspace over it.
    private let processServices: ProcessServices
    #if os(iOS)
    /// The vault used last, read while SwiftUI makes the first window (`LastVaultReading`).
    private let lastVaultReading: LastVaultReading?
    #endif

    init() {
        launchMode = LaunchMode(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)
        let processServices = ProcessServices.make(for: launchMode)
        self.processServices = processServices
        // For the shortcuts, which run without a window.
        AppDependencyManager.shared.add(dependency: processServices)
        // What the recording shortcuts act on; an intent finds it here, also when it launches Graphite.
        let recordingShortcuts = RecordingShortcuts(processServices: processServices)
        AppDependencyManager.shared.add(dependency: recordingShortcuts)
        #if os(iOS)
        lastVaultReading = LastVaultReading.start(for: launchMode, processServices: processServices)
        #endif
        // Hang and crash reports, and a record of any freeze, in Library/Diagnostics.
        if launchMode.startsDiagnostics { GraphiteDiagnostics.start() }
        // The getting-started tour's popovers (TipKit); a launch that hosts tests shows none.
        if launchMode == .normal { GettingStartedTour.configure() }
        // The voices and audio of Read Aloud, which Graphite no longer has.
        if launchMode == .normal { ReadAloudLeftovers.removeInBackground() }
        #if os(macOS)
        // Before the first window draws: opening a note no longer reserves 170 MB.
        MacViewDrawing.drawLargeViewsWithoutTheMetalRenderer()
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        // The windows of workspaces, the Guide's window and the Settings window.
        GraphiteMacScenes(processServices: processServices, launchMode: launchMode)
        #else
        // A window per workspace; the system keeps each window's content (`GraphiteWindowContent`).
        WindowGroup(id: GraphiteWindow.identifier, for: GraphiteWindowContent.self) { $windowContent in
            GraphiteWindowScene(processServices: processServices, launchMode: launchMode, lastVaultReading: lastVaultReading,
                                windowContent: $windowContent)
        }
            // No default size here, unlike the Mac: iPadOS 27 took it as the window's
            // smallest and largest size alike (1,200 by 852 points), so a window tiled beside
            // another app was laid out 1,065 points wide and cut off at its right edge
            // (reported 2026-10-13). iPadOS sizes the window itself.
            .commands {
                GraphiteCommands()
                FurtherShortcutCommands()
                ResponsivenessCommands()
            }
        #endif
    }
}
