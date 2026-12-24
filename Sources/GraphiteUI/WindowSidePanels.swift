/**
 * File: WindowSidePanels.swift
 * ----------------------------
 * Layer: UI
 * Description: What each window's sidebar and inspector list, kept with the window, and where a new window starts.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The tabs one window's sidebar and inspector show. Each window has its own and keeps them for its relaunch
/// (`WindowSidePanelsKeeping`). The device remembers those last used, which a new window starts with.
@MainActor @Observable
final class WindowSidePanels {
    /// The panel chosen in the sidebar, whether or not its plugin is on (`VaultSidebar.panel`).
    var sidebarPanel: SidebarPanel {
        didSet { if sidebarPanel != oldValue { rememberAsLastUsed() } }
    }
    /// A community plugin's view shown in place of the sidebar's panels; nil for those. It is saved with the window's
    /// tabs, as Obsidian's workspace does (`WorkspaceModel.savedLayoutWithPluginViews`).
    var pluginView: SidebarPluginView? {
        didSet { if pluginView != oldValue { rememberAsLastUsed() } }
    }
    var inspectorPanel: NoteLinksInspector.InspectorPanel {
        didSet { if inspectorPanel != oldValue { rememberAsLastUsed() } }
    }
    /// Whether Unlinked Mentions is unfolded in the inspector's Backlinks.
    var showsUnlinkedMentions: Bool {
        didSet { if showsUnlinkedMentions != oldValue { rememberAsLastUsed() } }
    }
    /// The Outline's folded headings and the note they are of: folding is a way of looking, kept in memory as in Obsidian.
    /// Here rather than in the panel, which an iPhone makes again each time it opens.
    var foldedOutline: FoldedOutline?
    /// The panel asked for last: a new value each time, also for the panel shown already, which an iPhone answers by unfolding
    /// the bookmarks above its files again, or by going from one property's values back to every property.
    private(set) var lastRequest: PanelRequest?
    private let deviceDefaults: UserDefaults

    struct FoldedOutline: Equatable {
        let path: VaultPath
        let headings: Set<NoteLinksInspector.OutlineHeadingKey>
    }

    /// A plugin's view of the sidebar. Its identifier is new each time the plugins start; its type is not.
    struct SidebarPluginView: Equatable {
        /// Nil until the view is chosen in this run.
        var identifier: String?
        var viewType: String?
    }

    /// A request for a panel of the sidebar, by a command, a menu or a tab.
    struct PanelRequest: Equatable {
        let panel: SidebarPanel
        /// How many came before it in this window.
        let earlierCount: Int
    }

    /// The device settings of the panels last used.
    enum LastUsedKey {
        static let sidebarPanel = SidebarPanelSettingKey.panel
        static let sidebarPluginViewType = "GraphiteSidebarPluginViewType"
        static let inspectorPanel = "GraphiteInspectorPanel"
        static let showsUnlinkedMentions = "GraphiteShowsUnlinkedMentions"
    }

    /// The panels last used on the device.
    init(deviceDefaults: UserDefaults) {
        self.deviceDefaults = deviceDefaults
        sidebarPanel = deviceDefaults.string(forKey: LastUsedKey.sidebarPanel).flatMap(SidebarPanel.init(rawValue:)) ?? .files
        pluginView = deviceDefaults.string(forKey: LastUsedKey.sidebarPluginViewType).map { viewType in SidebarPluginView(viewType: viewType) }
        inspectorPanel = deviceDefaults.string(forKey: LastUsedKey.inspectorPanel).flatMap(NoteLinksInspector.InspectorPanel.init(rawValue:)) ?? .outline
        showsUnlinkedMentions = deviceDefaults.bool(forKey: LastUsedKey.showsUnlinkedMentions)
    }

    /// Chooses a panel of the sidebar because it was asked for.
    func show(_ panel: SidebarPanel) {
        sidebarPanel = panel
        lastRequest = PanelRequest(panel: panel, earlierCount: lastRequest.map { request in request.earlierCount + 1 } ?? 0)
    }

    /// Makes this window's panels those a new window starts with: as one of them changes, as the window comes to the
    /// front, and as a window is opened from it.
    func rememberAsLastUsed() {
        deviceDefaults.set(sidebarPanel.rawValue, forKey: LastUsedKey.sidebarPanel)
        deviceDefaults.set(pluginView?.viewType, forKey: LastUsedKey.sidebarPluginViewType)
        deviceDefaults.set(inspectorPanel.rawValue, forKey: LastUsedKey.inspectorPanel)
        deviceDefaults.set(showsUnlinkedMentions, forKey: LastUsedKey.showsUnlinkedMentions)
    }

    /// Shows what the window kept before a relaunch; nil, as in a new window, keeps what is shown.
    func restore(sidebarPanel: SidebarPanel?, inspectorPanel: NoteLinksInspector.InspectorPanel?, showsUnlinkedMentions: Bool?) {
        if let sidebarPanel { self.sidebarPanel = sidebarPanel }
        if let inspectorPanel { self.inspectorPanel = inspectorPanel }
        if let showsUnlinkedMentions { self.showsUnlinkedMentions = showsUnlinkedMentions }
    }
}

/// Keeps a window's side panels with its scene, which the system gives back after a relaunch.
struct WindowSidePanelsKeeping: ViewModifier {
    let panels: WindowSidePanels
    @SceneStorage("GraphiteWindowSidebarPanel") private var keptSidebarPanel: SidebarPanel?
    @SceneStorage("GraphiteWindowInspectorPanel") private var keptInspectorPanel: NoteLinksInspector.InspectorPanel?
    @SceneStorage("GraphiteWindowShowsUnlinkedMentions") private var keepsUnlinkedMentionsShown: Bool?

    func body(content: Content) -> some View {
        content
            .onAppear {
                panels.restore(sidebarPanel: keptSidebarPanel, inspectorPanel: keptInspectorPanel, showsUnlinkedMentions: keepsUnlinkedMentionsShown)
                // A new window keeps what it started with, even if nothing is chosen in it.
                keptSidebarPanel = panels.sidebarPanel
                keptInspectorPanel = panels.inspectorPanel
                keepsUnlinkedMentionsShown = panels.showsUnlinkedMentions
            }
            .onChange(of: panels.sidebarPanel) { _, panel in keptSidebarPanel = panel }
            .onChange(of: panels.inspectorPanel) { _, panel in keptInspectorPanel = panel }
            .onChange(of: panels.showsUnlinkedMentions) { _, showsMentions in keepsUnlinkedMentionsShown = showsMentions }
    }
}

extension WorkspaceModel {
    /// The plugin's view this window's sidebar shows; nil while Graphite's panels show, and while the view's plugin is not
    /// running. Once the plugins have started again the view is known by its type.
    var sidebarPluginView: CommunityPluginView? {
        guard let chosenView = sidePanels.pluginView else { return nil }
        let views = communityPlugins.sidebarViews
        let viewWithItsIdentifier = views.first { view in view.id == chosenView.identifier }
        guard let viewType = chosenView.viewType, viewWithItsIdentifier?.viewType != viewType else { return viewWithItsIdentifier }
        return views.first { view in view.viewType == viewType }
    }

    /// Shows a plugin's view in this window's sidebar; nil goes back to Graphite's panels.
    func showPluginViewInSidebar(_ identifier: String?) {
        sidePanels.pluginView = identifier.map { identifier in
            // A plugin gives its view a type as it opens; until then the view is known by its identifier alone.
            let viewType = communityPlugins.pluginView(withIdentifier: identifier)?.viewType ?? ""
            return WindowSidePanels.SidebarPluginView(identifier: identifier, viewType: viewType.isEmpty ? nil : viewType)
        }
        pluginViewsDidChange()
    }

    /// Whether the vault's plugins act on this window, of the windows on the vault: a view they reveal shows here alone.
    var isWindowOfItsPlugins: Bool { communityPlugins.workspace === self }
}
