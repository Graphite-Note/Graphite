import Foundation
import GraphiteCore

/// One community plugin runtime per open vault, shared by the vault's windows and acting on
/// the window in front, so a plugin never runs twice on the same files (decided 2026-10-21).
/// The first window on a vault loads its plugins; the last to leave unloads them.
@MainActor
final class CommunityPluginHosts {
    private final class SharedHost {
        let host: CommunityPluginHost
        /// What makes each window on the vault the host's window, by window.
        var adoptions: [ObjectIdentifier: () -> Void] = [:]
        /// The windows, the one most recently in front last.
        var frontOrder: [ObjectIdentifier] = []

        init(host: CommunityPluginHost) {
            self.host = host
        }
    }

    private let defaults: UserDefaults
    private var hostsByVault: [UUID: SharedHost] = [:]

    /// Hosts that keep plugin consent in `defaults`.
    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The vault's host for `window`, which `adopt` makes the host's window; the first window
    /// on the vault is told so, to load its plugins.
    func join(vault vaultIdentifier: UUID, window: ObjectIdentifier, adopt: @escaping () -> Void) -> (host: CommunityPluginHost, isFirstWindow: Bool) {
        let shared = hostsByVault[vaultIdentifier] ?? SharedHost(host: CommunityPluginHost(defaults: defaults))
        let isFirstWindow = shared.adoptions.isEmpty
        hostsByVault[vaultIdentifier] = shared
        shared.adoptions[window] = adopt
        shared.frontOrder.removeAll { frontWindow in frontWindow == window }
        shared.frontOrder.append(window)
        return (shared.host, isFirstWindow)
    }

    /// `window` came to the front: the vault's plugins act on it.
    func windowCameToFront(vault vaultIdentifier: UUID, window: ObjectIdentifier) {
        guard let shared = hostsByVault[vaultIdentifier], let adopt = shared.adoptions[window] else { return }
        shared.frontOrder.removeAll { frontWindow in frontWindow == window }
        shared.frontOrder.append(window)
        Self.act(on: adopt, with: shared.host)
    }

    /// Makes another window the host's and tells the plugins of its note: they went on showing the note of the window before,
    /// as nothing changes in a window that only comes to the front.
    private static func act(on adopt: () -> Void, with host: CommunityPluginHost) {
        let formerWindow = host.workspace
        adopt()
        if host.workspace !== formerWindow { host.activeDocumentDidChange() }
    }

    /// `window` left the vault: the plugins act on the window on it in front most recently,
    /// or, for the last window, unload, as when Obsidian closes a vault.
    func leave(vault vaultIdentifier: UUID, window: ObjectIdentifier) async {
        guard let shared = hostsByVault[vaultIdentifier], shared.adoptions.removeValue(forKey: window) != nil else { return }
        shared.frontOrder.removeAll { frontWindow in frontWindow == window }
        if let frontWindow = shared.frontOrder.last {
            if let adopt = shared.adoptions[frontWindow] { Self.act(on: adopt, with: shared.host) }
            shared.host.windowDidLeave(window)
            return
        }
        hostsByVault[vaultIdentifier] = nil
        await shared.host.vaultWillClose()
    }
}

extension WorkspaceModel {
    /// The vault's plugins, acting on this window from now on, for what is typed or chosen in it. Two windows side by side on
    /// an iPad are both active, and a right-click on the Mac leaves the window in front where it is, so the window that came
    /// to the front last is not always the one in use.
    @discardableResult
    func pluginsActingHere() -> CommunityPluginHost {
        if !isWindowOfItsPlugins { windowCameToFront() }
        return communityPlugins
    }
}

extension CommunityPluginHost {
    /// How a file a plugin deletes goes: as the Deleted Files setting of its own vault says, and to the system's Trash where
    /// that setting is not at hand. The window the plugins act on may have closed, or gone on to another vault, whose
    /// setting may delete for good.
    nonisolated static func deletionMethod(setting: DeletionMethod?, windowVault: UUID?, pluginVault: UUID) -> DeletionMethod {
        guard let setting, windowVault == pluginVault else { return .systemTrash }
        return setting
    }

    /// Whether `window` shows the plugins' panel and menus.
    func showsInterface(in window: ObjectIdentifier) -> Bool { interfaceWindow == nil || interfaceWindow == window }

    func showInterfaceInFrontWindow() { interfaceWindow = workspace.map { window in ObjectIdentifier(window) } }

    /// Makes the plugins act on the window that holds `view`, in which the person touched something a plugin drew.
    func actOnWindow(holding view: CommunityPluginPlatformView?) {
        guard windowsOnVault.count > 1, let platformWindow = view?.window else { return }
        windowsShowingVault.first { window in parkingPlaces.platformWindow(of: ObjectIdentifier(window)) === platformWindow }?.pluginsActingHere()
    }

    /// Shows what the page drew: a plugin's options in Settings, a dialog there or over the note in the window in front.
    /// Options drawn after their page in Settings has gone, or gave way to a dialog, have no other place.
    func presentPanel(title: String, isDialog: Bool) {
        guard isDialog || isPanelShownInline else { return }
        panelTitle = title
        showInterfaceInFrontWindow()
        #if os(macOS)
        // Opened from a window of notes: Settings gives the page to that window until the dialog closes.
        if isPanelShownInline, isDialog, let webView, !messageReceiver.isWindowInFront(webView) {
            isPanelShownInline = false
            hideSettings()
        }
        #endif
        if !isPanelShownInline { isPanelPresented = true }
    }

    /// Takes a plugin's options off the page, and leaves an open dialog there.
    func hideSettings() {
        Task { _ = try? await send(["operation": "settings.hide"]) } // Plugins that stopped meanwhile show nothing.
    }

    /// A window left the vault: what it showed goes on in the window the plugins act on now, and so does the page, whose
    /// timers WebKit slows down in no window.
    func windowDidLeave(_ window: ObjectIdentifier) {
        for leftWindow in windowsOnVault.allObjects where ObjectIdentifier(leftWindow) == window {
            windowsOnVault.remove(leftWindow)
            // The views in its tabs would run on, seen nowhere, until the last window left. What opens them again stays
            // with the tabs, for a window that keeps the vault after all.
            for document in leftWindow.tabDocuments.values {
                guard let identifier = document.pluginViewIdentifier else { continue }
                document.pluginViewIdentifier = nil
                closeView(identifier)
            }
        }
        if interfaceWindow == window { showInterfaceInFrontWindow() }
        parkingPlaces.remove(window, holding: webView)
        parkWebViewIfDetached()
    }

    /// Puts the page in the window's parking place when nothing shows it. A window that left the vault or closed may
    /// draw once more, and does not get the page back.
    func park(in parkingView: CommunityPluginPlatformView, of window: ObjectIdentifier) {
        let newestWebView = webView // Read in any case, so that a new one (a restart, another vault) parks too.
        guard windowsOnVault.allObjects.contains(where: { openWindow in ObjectIdentifier(openWindow) == window }) else { return }
        parkingPlaces.add(parkingView, of: window)
        CommunityPluginWebViewPlacement.parkIfDetached(newestWebView, in: parkingView)
    }

    /// The windows showing the vault now; one on its way to another vault has another host already.
    private var windowsShowingVault: [WorkspaceModel] { windowsOnVault.allObjects.filter { window in window.communityPlugins === self } }

    var viewTypesToRestoreInEveryWindow: Set<String> {
        windowsShowingVault.reduce(into: []) { viewTypes, window in viewTypes.formUnion(window.pluginViewTypesToRestore) }
    }

    func pluginViewsDidChangeInEveryWindow() {
        for window in windowsShowingVault { window.pluginViewsDidChange() }
    }

    /// The plugin views in every window's tabs, after a start. The front one may have changed since the start began.
    func restoreViewsInEveryWindow() async {
        for window in windowsShowingVault { await window.restorePluginViewsInTabs() }
    }
}
