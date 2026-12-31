/**
 * File: GraphiteMacScenes.swift
 * -----------------------------
 * Layer: UI
 * Description: The Mac's scenes, menus and the saving that quitting waits for.
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.21
 * Date: 31/12/2026
 */

#if os(macOS)
import SwiftUI
import AppKit
import GraphiteCore

/// The Mac's scenes: windows of workspaces, as many as the person opens (File › New Window,
/// ⌥⌘N, and the window tab bar), the Guide's window, and Settings in a window of its own,
/// opened with ⌘, from the app menu as on every Mac. Settings acts on the window in front, so
/// a setting changed there reaches its vault at once; device-wide settings reach every window.
/// While a sheet is open in Settings, it stays with the window it was opened for.
public struct GraphiteMacScenes: Scene {
    private let processServices: ProcessServices
    private let launchMode: LaunchMode
    /// The vault used last, read since Graphite started, which a launch's window shows as soon as it is on the screen.
    private let lastVaultReading: LastVaultReading?
    @State private var frontmostWindow: FrontmostWindow
    @State private var mapWindowContent = MacMapWindowContent()

    public init(processServices: ProcessServices, launchMode: LaunchMode, lastVaultReading: LastVaultReading? = nil) {
        self.processServices = processServices
        self.launchMode = launchMode
        self.lastVaultReading = lastVaultReading
        _frontmostWindow = State(initialValue: FrontmostWindow(processServices: processServices))
        GraphiteApplicationDelegate.openWindows = processServices.openWindows
    }

    public var body: some Scene {
        // A window per workspace, each with its own tabs, sidebar and alerts over what every
        // window shares (`ProcessServices`); windows on one vault share its index. The system
        // keeps each window's content, so it opens on the same vault after a relaunch.
        WindowGroup("Graphite", id: GraphiteWindow.identifier, for: GraphiteWindowContent.self) { $windowContent in
            GraphiteWindowScene(processServices: processServices, launchMode: launchMode, lastVaultReading: lastVaultReading,
                                windowContent: $windowContent)
                .environment(frontmostWindow)
                .environment(mapWindowContent)
                // A graphite:// link is handed to a window that is open (its root view's
                // `.onOpenURL`) instead of a new window that first restores the vault's tabs.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
            .defaultSize(width: 1200, height: 820)
            // The scene makes a window for a link only when none is open.
            .handlesExternalEvents(matching: ["*"])
            .commands {
                GraphiteCommands(keyboardShortcutsOutsideFocus: frontmostWindow.settingsWorkspace.keyboardShortcuts,
                                 preferencesOutsideFocus: processServices.preferences, offersItems: frontmostWindow.menuBarItems.areOffered)
                GuideCommands()
                ResponsivenessCommands()
            }
        // The Guide in a window of its own, beside the notes it explains.
        Window("Graphite Guide", id: GraphiteMacScenes.guideWindowIdentifier) {
            GuideView(showsDoneButton: false)
                .environment(processServices.addOns)
                .environment(\.accent, frontmostWindow.settingsWorkspace.accentColor)
                .preferredColorScheme(processServices.preferences.appearanceMode.colorScheme)
                .closesWindowWithCommandW("Close Guide")
        }
        .defaultSize(width: 1000, height: 720)
        .defaultPosition(.center)
        whatsNewWindow
        mapWindow
        Settings {
            MacSettingsWindow(frontmostWindow: frontmostWindow)
                .defaultAppStorage(processServices.defaults)
                .environment(processServices.addOns)
                .tint(frontmostWindow.settingsWorkspace.accentColor)
                .environment(\.accent, frontmostWindow.settingsWorkspace.accentColor)
                .preferredColorScheme(processServices.preferences.appearanceMode.colorScheme)
        }
    }

    /// Every version's changes, from Help › What's New in Graphite.
    private var whatsNewWindow: some Scene {
        Window("What’s New in Graphite", id: GraphiteMacScenes.whatsNewWindowIdentifier) {
            MacWhatsNewPage()
                .environment(\.accent, frontmostWindow.settingsWorkspace.accentColor)
                .preferredColorScheme(processServices.preferences.appearanceMode.colorScheme)
                .closesWindowWithCommandW("Close What’s New")
        }
        .defaultSize(width: 620, height: 720)
        .defaultPosition(.center)
    }

    /// Map View in a window of its own, so the notes stay in sight beside it. Opened from a window of notes only (View › Map
    /// View, the command palette, Show on Map), so it is not in the Window menu's list of windows to open, and a relaunch
    /// does not bring it back without its notes.
    private var mapWindow: some Scene {
        Window("Map View", id: GraphiteMacScenes.mapWindowIdentifier) {
            MacMapWindow(processServices: processServices, content: mapWindowContent)
        }
        .defaultSize(width: 900, height: 680)
        .defaultPosition(.center)
        .commandsRemoved()
        .restorationBehavior(.disabled)
    }

    static let guideWindowIdentifier = "guide"
    static let whatsNewWindowIdentifier = "whats-new"
    static let mapWindowIdentifier = "map"
}

/// The page of the What's New window. A view of its own, so that the history is read once the window is open: the scene
/// asks for the window's content at every launch.
private struct MacWhatsNewPage: View {
    var body: some View {
        WhatsNewPage(history: .bundledForThisDevice, newSince: nil, showsDoneButton: false)
    }
}

/// The window in front, whose workspace the Settings window shows; each window's root view
/// sets it as its window becomes key.
@MainActor @Observable
final class FrontmostWindow {
    weak var workspace: WorkspaceModel? {
        didSet {
            isSettingsInFront = false
            furtherShortcuts.start { [weak self] in self?.workspaceInMenuBar() }
            guard showsVaultManagerInNextWindow, let workspace else { return }
            showsVaultManagerInNextWindow = false
            workspace.isVaultManagerPresented = true
        }
    }
    /// Whether Settings came to the front after every other window: a problem then shows there, over the page that
    /// caused it, and otherwise in the window of notes. An alert of either leaves this as it is.
    var isSettingsInFront = false
    /// Runs from the first window to come to the front, as only the scenes' own instance gets one.
    @ObservationIgnored private let furtherShortcuts = FurtherMenuShortcutMonitor()
    /// When the menu bar's menus get their items.
    @ObservationIgnored let menuBarItems = MacMenuBarItems()
    /// Settings while no window is open: a workspace with no vault, over the same preferences.
    @ObservationIgnored let workspaceWithoutWindow: WorkspaceModel
    /// Manage Vaults was chosen in Settings with no window open: the window opened for it shows the vaults.
    @ObservationIgnored private(set) var showsVaultManagerInNextWindow = false

    /// The workspace Settings stays with while a sheet is open in it. Kept when its window closes, so what is typed in
    /// the sheet is still saved in the vault it was typed for.
    private var workspaceOfSettingsSheet: WorkspaceModel?

    /// Whether nothing is typed in the sheets of the page Settings shows (`SettingsPage.sheetsOnlyShow`).
    @ObservationIgnored var settingsSheetsOnlyShow = false

    /// The workspace Settings shows: the front window's, or, with no window open, one of its own. A sheet in Settings goes
    /// with its page, so another window that comes to the front waits until the sheet is closed.
    var settingsWorkspace: WorkspaceModel { workspaceOfSettingsSheet ?? workspace ?? workspaceWithoutWindow }

    /// The workspace whose shortcuts the menu bar has: with a sheet left open in Settings, a window in front can be another.
    func workspaceInMenuBar() -> WorkspaceModel? { isSettingsInFront ? settingsWorkspace : workspace }

    /// A sheet or an alert begins or ends in the Settings window. Its workspace keeps its vault open meanwhile.
    func settingsSheetChanged(isShown: Bool) {
        let editedWorkspace = isShown ? settingsWorkspace : nil
        workspaceOfSettingsSheet?.hasSettingsSheet = false
        editedWorkspace?.hasSettingsSheet = !settingsSheetsOnlyShow
        workspaceOfSettingsSheet = editedWorkspace
    }

    /// Whether a problem of the workspace `window` shows in Settings rather than in the workspace's own window.
    func showsProblemsInSettings(of window: ObjectIdentifier) -> Bool {
        isSettingsInFront && ObjectIdentifier(settingsWorkspace) == window
    }

    init(processServices: ProcessServices) {
        workspaceWithoutWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
    }

    /// Settings › Manage Vaults: the front window shows its vaults, or, with none open, a window opened for it does. The
    /// vault manager is a sheet of a window, so the workspace of Settings' own could never show it.
    func manageVaults(openWindow: () -> Void) {
        if let workspace {
            workspace.isVaultManagerPresented = true
        } else {
            showsVaultManagerInNextWindow = true
            openWindow()
        }
    }
}

/// Settings on the workspace of the window in front. A view of its own, as opening a window needs a view's environment.
private struct MacSettingsWindow: View {
    let frontmostWindow: FrontmostWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var cover = WindowCover()

    var body: some View {
        SettingsView(workspace: frontmostWindow.settingsWorkspace) {
            frontmostWindow.manageVaults { openWindow(id: GraphiteWindow.identifier) }
        }
        .environment(frontmostWindow)
        // The Keyboard Shortcuts page shows the keys the menu bar's items hold.
        .onAppear { frontmostWindow.menuBarItems.makeAll(in: NSApplication.shared.mainMenu) }
        .onChange(of: controlActiveState, initial: true) { _, state in
            if state == .key { frontmostWindow.isSettingsInFront = true }
        }
        .background { WindowCoverReader(cover: cover).accessibilityHidden(true) }
        .onChange(of: cover.hasSheet) { _, hasSheet in frontmostWindow.settingsSheetChanged(isShown: hasSheet) }
        .onDisappear {
            frontmostWindow.isSettingsInFront = false
            frontmostWindow.settingsSheetChanged(isShown: false)
        }
    }
}

/// The alert for a workspace's problem, in one window: Settings and the window of notes it acts on are two windows over
/// one workspace, and both showed it.
struct ProblemAlertOfOneWindow: ViewModifier {
    let window: ObjectIdentifier
    @Binding var problem: String?
    let isSettings: Bool
    @Environment(FrontmostWindow.self) private var frontmostWindow: FrontmostWindow?

    private var isShownHere: Bool {
        guard let frontmostWindow else { return true }
        return frontmostWindow.showsProblemsInSettings(of: window) == isSettings
    }

    func body(content: Content) -> some View {
        content.messageAlert(Binding(get: { isShownHere ? problem : nil }, set: { message in
            // An alert that leaves because the other window shows the problem now does not take the problem away.
            if isShownHere { problem = message }
        }))
    }
}

extension View {
    /// ⌘W closes the window this view is in, as any window.
    func closesWindowWithCommandW(_ title: String) -> some View {
        modifier(ClosingWithCommandW(title: title))
    }
}

/// The menu bar's ⌘W is "Close Tab", for the main window's tabs; the window's own shortcut is found before the menu bar's. A
/// type of its own, so a test can see which of the scenes have it.
private struct ClosingWithCommandW: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        content.background {
            Button(title) { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}

/// Help › Graphite Guide opens the Guide's window, and Help › What's New in Graphite the release history's.
private struct GuideCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Graphite Guide") { openWindow(id: GraphiteMacScenes.guideWindowIdentifier) }
                .keyboardShortcut("?", modifiers: .command)
            Button("What’s New in Graphite") { openWindow(id: GraphiteMacScenes.whatsNewWindowIdentifier) }
        }
    }
}

/// Saves what every window has open before Graphite quits. A note saves once typing has
/// paused for most of a second, so ⌘Q right after typing lost the last words: the window's
/// teardown cancelled the save that was waiting.
public final class GraphiteApplicationDelegate: NSObject, NSApplicationDelegate {
    /// The windows whose saves quitting waits for; `GraphiteMacScenes` sets it.
    @MainActor static weak var openWindows: OpenWindows?
    /// How long quitting waits for the saves. A save still running then keeps running; Graphite
    /// quits only when what it holds is safe in a draft, so what was typed is not lost to a
    /// file another app holds.
    private static let saveDeadline = Duration.seconds(5)

    @MainActor private let refusals = MacQuitRefusals()

    /// Kept as long as the application runs, for the text fields of every window.
    @MainActor private lazy var textFieldHistory = MacTextFieldHistory()

    /// Graphite's windows have Graphite's own tabs, so the Mac's window tabs are turned off, as Obsidian does: View then has
    /// one Show All Tabs, and no Show Tab Bar, Merge All Windows or Move Tab to New Window.
    @MainActor public func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        _ = textFieldHistory
    }

    @MainActor public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let windows = Self.openWindows?.all ?? []
        guard !windows.isEmpty, !refusals.quitsAnyway else { return .terminateNow }
        guard !refusals.isAsking else { return .terminateCancel }
        let reply = TerminationReply(application: sender, windows: windows, refusals: refusals)
        Task { @MainActor in
            // A save that fails does not end the quitting: what it holds goes to a draft
            // outside the vault, and only what not even that can keep holds Graphite open,
            // with the window that has it saying why.
            guard let firstFailure = await Self.saveUntilNothingIsLeft(windows, isAnswered: { reply.hasReplied }) else {
                return reply.finish(with: .succeeded)
            }
            reply.windowSaving = firstFailure.window
            if let window = await Self.firstWindowNotKept(windows, writesPDFCopies: true) {
                reply.windowSaving = window
                return reply.finish(with: .failed(firstFailure.error))
            }
            reply.finish(with: .keptInDrafts)
        }
        reply.deadline = Task { @MainActor in
            do { try await Task.sleep(for: Self.saveDeadline) } catch { return }
            // A file another app holds may never answer. Drafts are the app's own files, which
            // do, so this cannot hang, and a save cut short by quitting damages nothing.
            if let window = await Self.firstWindowNotKept(windows, writesPDFCopies: false) {
                reply.windowSaving = window
                return reply.finish(with: .timedOut)
            }
            reply.finish(with: .keptInDrafts)
        }
        return .terminateLater
    }

    /// Saves every window until nothing is left to save. The windows take typing and commands while quitting waits: what was
    /// typed or moved in one that was done, while another was still saving, was lost.
    /// - Parameter isAnswered: Whether quitting was decided meanwhile, by the deadline.
    @MainActor static func saveUntilNothingIsLeft(_ windows: [OpenWindow],
                                                  isAnswered: () -> Bool) async -> (window: OpenWindow, error: any Error)? {
        repeat {
            if let firstFailure = await saveTogether(windows) { return firstFailure }
        } while !isAnswered() && windows.contains(where: { window in window.hasMoreToSave() })
        return nil
    }

    /// Has every window keep what it could not save, also those after one that could not, whose text is then in its draft
    /// should the person quit all the same. Returns the first with something kept nowhere.
    @MainActor private static func firstWindowNotKept(_ windows: [OpenWindow], writesPDFCopies: Bool) async -> OpenWindow? {
        var firstWindow: OpenWindow?
        for window in windows where await !window.keepUnsavedDocuments(writesPDFCopies) { firstWindow = firstWindow ?? window }
        return firstWindow
    }

    /// Saves every window's documents at the same time, so quitting takes as long as the slowest window and not as long as
    /// all of them. Returns the first window, in their order, whose save failed.
    @MainActor static func saveTogether(_ windows: [OpenWindow]) async -> (window: OpenWindow, error: any Error)? {
        let saves = windows.map { window in (window: window, task: Task { @MainActor in try await window.saveOpenDocuments() }) }
        var firstFailure: (window: OpenWindow, error: any Error)?
        for save in saves {
            do { try await save.task.value } catch { firstFailure = firstFailure ?? (save.window, error) }
        }
        return firstFailure
    }

    /// Answers the application once, whichever of the saves and the deadline ends first.
    /// The application quits only when every save succeeded; otherwise it stays open and
    /// the window whose save failed, or was still running, shows why.
    @MainActor private final class TerminationReply {
        private let application: NSApplication
        private let windows: [OpenWindow]
        private let refusals: MacQuitRefusals
        private(set) var hasReplied = false
        var deadline: Task<Void, Never>?
        /// The window whose documents are being saved.
        var windowSaving: OpenWindow?

        init(application: NSApplication, windows: [OpenWindow], refusals: MacQuitRefusals) {
            self.application = application
            self.windows = windows
            self.refusals = refusals
        }

        func finish(with outcome: QuitSaveOutcome) {
            guard !hasReplied else { return }
            hasReplied = true
            deadline?.cancel()
            let decision = QuitSaveDecision(outcome: outcome)
            application.reply(toApplicationShouldTerminate: decision.allowsTermination)
            if let blockingReason = decision.blockingReason {
                refusals.quittingWasRefused(for: blockingReason, by: windowSaving, among: windows)
            } else {
                refusals.quittingWentAhead()
            }
        }
    }
}
#endif
