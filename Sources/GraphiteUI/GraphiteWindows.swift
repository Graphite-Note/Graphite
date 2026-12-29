/**
 * File: GraphiteWindows.swift
 * ---------------------------
 * Layer: UI
 * Description: Windows of the app: what each opens on, dragging items to open a new one, presenting a note from one, and
 *              closing one on the iPad.
 *
 * Authors: Bahey Shalash
 * Version: 0.16
 * Date: 29/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

/// What a Graphite window was opened to show. The system keeps it with the window, so the
/// window opens on the same vault after a relaunch (`WindowGroup(for:)`).
public struct GraphiteWindowContent: Codable, Hashable, Sendable {
    /// The vault the window shows; nil for a window with no vault open yet.
    var vaultIdentifier: UUID?
    /// Opened by New Window or Open in New Window: the window starts with one empty tab, or
    /// the file below, rather than the vault's remembered tabs. Cleared once the window has
    /// opened, so a relaunch shows what the window then showed.
    var opensFreshTabs = false
    /// The file a new window shows, as a vault path.
    var filePath: String?
    /// What follows the `#` of the link or bookmark the file was opened with: a heading, a block, a PDF's page or a
    /// base's view.
    var fragment: String?
    /// The vault could not be opened, as one on a disk that is not attached: the next launch tries it again. It also tells
    /// this window from one asked for on the same vault, which SwiftUI would bring this one forward for. Optional, as
    /// content kept by an earlier version has no such value.
    var couldNotOpenVault: Bool?

    /// The user activity a dragged file or tab carries on the iPad, which iPadOS opens as a new
    /// window when the drag ends at the edge of the screen. Declared in `NSUserActivityTypes`.
    static let activityType = "com.graphite.study.open-window"

    var userActivity: NSUserActivity {
        let activity = NSUserActivity(activityType: Self.activityType)
        // Encoding three plain fields cannot fail; nothing to carry if it did.
        activity.userInfo = (try? JSONEncoder().encode(self)).map { encoded in ["content": encoded] } ?? [:] // see above
        return activity
    }

    init(vaultIdentifier: UUID?, opensFreshTabs: Bool = false, filePath: String? = nil, fragment: String? = nil) {
        self.vaultIdentifier = vaultIdentifier
        self.opensFreshTabs = opensFreshTabs
        self.filePath = filePath
        self.fragment = fragment
    }

    /// A new window on the vault `vaultIdentifier` showing `path`, as "Open in New Window" and a
    /// dragged file or tab ask for, at `fragment` for a link or bookmark that names a place in the file.
    static func showing(_ path: VaultPath, inVault vaultIdentifier: UUID?, atFragment fragment: String? = nil) -> GraphiteWindowContent {
        GraphiteWindowContent(vaultIdentifier: vaultIdentifier, opensFreshTabs: true, filePath: path.rawValue, fragment: fragment)
    }

    /// What a window keeps for its relaunch once it has tried to open the vault of `content`: the vault it shows, or, when
    /// none opened, what it was asked for.
    static func kept(afterOpening content: GraphiteWindowContent?, shownVault: UUID?) -> GraphiteWindowContent {
        guard shownVault == nil, var askedFor = content, askedFor.vaultIdentifier != nil else {
            return GraphiteWindowContent(vaultIdentifier: shownVault)
        }
        askedFor.couldNotOpenVault = true
        return askedFor
    }

    /// The tabs the window opens its vault with; `keptTabs` are those its scene kept (`WindowTabs`).
    func tabsToRestore(keptTabs: Data?) -> WindowTabsToRestore {
        if opensFreshTabs { return .none }
        return vaultIdentifier.flatMap { vault in WindowTabs.layout(in: keptTabs, forVault: vault) }.map(WindowTabsToRestore.window) ?? .vaultsLast
    }

    /// The file the window was opened to show, if its path still reads as one.
    var file: VaultPath? {
        filePath.flatMap { path in try? VaultPath(path) } // a path that no longer reads as one shows no file
    }

    /// The content a dragged file or tab asked a new window for; nil for another activity.
    init?(activity: NSUserActivity) {
        guard activity.activityType == Self.activityType, let encoded = activity.userInfo?["content"] as? Data,
              let content = try? JSONDecoder().decode(Self.self, from: encoded) else { return nil } // an activity of another build opens nothing
        self = content
    }
}

extension View {
    /// A file or folder of the sidebar, dragged within Graphite (`VaultItemTransfer`); a file
    /// dragged to the edge of the iPad's screen opens in a new window on the vault.
    func draggableVaultEntry<Preview: View>(_ entry: VaultEntry, inVault vaultIdentifier: UUID?, atRoot vaultRoot: URL?,
                                            @ViewBuilder preview: @escaping () -> Preview) -> some View {
        draggable(VaultItemTransfer(path: entry.path.rawValue, vaultRoot: vaultRoot), contentType: .graphiteVaultItem,
                  suggestedName: VaultItemTransfer.suggestedName(of: entry),
                  opening: entry.isDirectory ? nil : .showing(entry.path, inVault: vaultIdentifier), preview: preview)
    }

    /// `draggable(item)`; on the iPad the drag also carries the user activity of
    /// `windowContent`, so iPadOS opens it in a new window when the drag ends at the edge of
    /// the screen, and `suggestedName`, the file's name. Drops inside Graphite read `item` as before.
    func draggable<Item: Transferable & Encodable, Preview: View>(_ item: Item, contentType: UTType, suggestedName: String? = nil,
                                                                  opening windowContent: GraphiteWindowContent?,
                                                                  @ViewBuilder preview: @escaping () -> Preview) -> some View {
        #if canImport(UIKit)
        onDrag {
            NSItemProvider.graphiteDrag(of: item, contentType: contentType, suggestedName: suggestedName, opening: windowContent)
        } preview: {
            preview()
        }
        #else
        draggable(item, preview: preview)
        #endif
    }
}

#if canImport(UIKit)
extension NSItemProvider {
    /// The item provider of a drag inside Graphite on the iPad: `item` for Graphite's own drops,
    /// the file's name, which a drop can decide by before reading the item (a PDF page turns a
    /// PDF away as it is dragged in), and the window content iPadOS opens at the screen's edge.
    static func graphiteDrag<Item: Encodable>(of item: Item, contentType: UTType, suggestedName: String?,
                                              opening windowContent: GraphiteWindowContent?) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: contentType.identifier, visibility: .ownProcess) { completion in
            do { completion(try JSONEncoder().encode(item), nil) } catch { completion(nil, error) }
            return nil
        }
        provider.suggestedName = suggestedName
        if let windowContent { provider.registerObject(windowContent.userActivity, visibility: .all) }
        return provider
    }
}
#endif

/// The identifier of the windows that show a workspace, on the Mac and the iPad.
public enum GraphiteWindow {
    public static let identifier = "main"
}

/// "Open in New Window" for a file, shown where the app runs several windows.
struct OpenInNewWindowButton: View {
    /// Opens the file with the `.newWindow` placement.
    let openInNewWindow: () -> Void
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        if supportsMultipleWindows {
            Button(Self.title, systemImage: Self.symbol, action: openInNewWindow)
        }
    }

    static let title = "Open in New Window"
    static let symbol = "macwindow.badge.plus"
}

/// File › New Window (⌥⌘N): another window on the vault of the window in front, with an empty
/// tab, as Mail keeps ⌘N for a new message and opens a new viewer window with ⌥⌘N (requested
/// 2026-10-21). Shown only where the app runs several windows, so never on an iPhone. It stands
/// with the File menu's new items, after New Tab (`GraphiteCommands`): placed after SwiftUI's new
/// items, it came under every File item, as those held all of them (seen 2026-12-14).
struct NewWindowMenuItem: View {
    let vaultIdentifier: UUID?
    /// The sidebar and inspector of the window in front, whose panels the new window starts with.
    let sidePanels: WindowSidePanels?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        if supportsMultipleWindows {
            Button("New Window") {
                sidePanels?.rememberAsLastUsed()
                openWindow(id: GraphiteWindow.identifier, value: GraphiteWindowContent(vaultIdentifier: vaultIdentifier, opensFreshTabs: true))
            }
            .keyboardShortcut("n", modifiers: [.option, .command])
        }
    }
}

/// One window: it makes the window's workspace once, over the services every window shares,
/// and shows it. Making the workspace in the root view's initializer would build one each
/// time SwiftUI evaluates the window's scene again.
public struct GraphiteWindowScene: View {
    private let processServices: ProcessServices
    private let launchMode: LaunchMode
    /// The vault used last, read since Graphite started, which a launch's window shows in its first frame.
    private let lastVaultReading: LastVaultReading?
    @Binding private var windowContent: GraphiteWindowContent?
    @State private var windowWorkspace = WindowWorkspace()
    /// The window's tabs, which its root view keeps here (`WindowTabs`).
    @SceneStorage(WindowTabs.sceneStorageKey) private var keptWindowTabs: Data?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    /// Light or dark as the window shows now, which a presentation's other screens take.
    @Environment(\.colorScheme) private var colorScheme

    public init(processServices: ProcessServices, launchMode: LaunchMode, lastVaultReading: LastVaultReading? = nil,
                windowContent: Binding<GraphiteWindowContent?>) {
        self.processServices = processServices
        self.lastVaultReading = lastVaultReading
        self.launchMode = launchMode
        _windowContent = windowContent
    }

    public var body: some View {
        let workspace = windowWorkspace.workspace {
            WorkspaceModel(processServices: processServices, clock: LiveApplicationClock(), vaultAtFirst: vaultAtFirst)
        }
        GraphiteRootView(workspace: workspace, launchMode: launchMode, windowContent: $windowContent)
            .modifier(WindowSidePanelsKeeping(panels: workspace.sidePanels))
            // Close Window on the iPad while another window remains: it saves the window, then closes it.
            .modifier(WindowClosingOffer(processServices: processServices, save: { [weak workspace] in
                await workspace?.saveBeforeClosingWindow() ?? false
            }))
            // The maps' location control (`MapUserLocationControl`): the map screen, the sidebar's map and bases.
            .environment(\.deviceLocation, processServices.deviceLocation)
            // Start Presentation for the note in front or a note in the file list, while the Slides core plugin is on.
            .modifier(NotePresentationLauncher(isEnabled: workspace.preferences.isEnabled(.slides), focusedNote: workspace.markdownSession,
                openNote: { [weak workspace] path in workspace?.openMarkdownSession(at: path) },
                vault: ReadingVault(workspace.folderAccess?.root, workspace.index, store: workspace.store),
                readingConfiguration: .paperAndSlides(vaultSettings: workspace.vaultSettings, preferences: workspace.preferences),
                appearance: PresentationAppearance(noteTheme: workspace.appearance.theme.style, typography: workspace.appearance.typography,
                                                   preferences: workspace.preferences,
                                                   accent: workspace.accentColor, colorScheme: colorScheme),
                deviceDefaults: workspace.deviceDefaults, clock: workspace.clock, keepInk: workspace.presentationInkKeeper))
            // A file or tab dragged to the edge of the screen opened this window.
            .onContinueUserActivity(GraphiteWindowContent.activityType) { activity in
                guard let content = GraphiteWindowContent(activity: activity), let vaultIdentifier = content.vaultIdentifier else { return }
                windowContent = content
                Task {
                    // After the window's other request to open its vault, if one is running.
                    await workspace.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: content.file, atFragment: content.fragment)
                    // Opened: a relaunch shows the tabs the window then had, not one empty tab and this file again.
                    windowContent = .kept(afterOpening: content, shownVault: workspace.currentVaultIdentifier)
                }
            }
            .onChange(of: workspace.newWindowRequest) { _, request in
                guard let request else { return }
                workspace.newWindowRequest = nil
                if supportsMultipleWindows {
                    workspace.sidePanels.rememberAsLastUsed()
                    openWindow(id: GraphiteWindow.identifier, value: request)
                } else if let file = request.file {
                    Task { await workspace.open(file, atFragment: request.fragment, placement: .newTab) }
                }
            }
            .onChange(of: workspace.currentVaultIdentifier) { _, vaultIdentifier in
                // A vault switched in the window, or opened after all: a relaunch opens the window there.
                if windowContent?.vaultIdentifier != vaultIdentifier || windowContent?.couldNotOpenVault == true {
                    windowContent = GraphiteWindowContent(vaultIdentifier: vaultIdentifier)
                }
            }
            .onDisappear {
                // The window closed: what it has open is saved, then it lets go of the
                // vault's index, which closes unless another window has the vault open.
                // Edits that could not be saved are kept as copies, which a remaining
                // window names.
                Task { await workspace.saveAndLetGoOfClosedWindow() }
            }
    }

    /// The vault read since Graphite started, for the window that shows it in its first frame.
    private var vaultAtFirst: LastVaultReading.InWindow? {
        guard let lastVaultReading, let tabs = Self.tabsToShowAtFirst(of: windowContent, keptWindowTabs: keptWindowTabs,
                                                                      vaultIdentifier: lastVaultReading.vaultIdentifier) else { return nil }
        return LastVaultReading.InWindow(reading: lastVaultReading, tabs: tabs)
    }

    /// The tabs a window that starts on the vault `vaultIdentifier` shows; nil for a window on another vault, and for one
    /// opened with an empty tab or for a file, whose vault opens as any other.
    static func tabsToShowAtFirst(of windowContent: GraphiteWindowContent?, keptWindowTabs: Data?, vaultIdentifier: UUID) -> WindowTabsToRestore? {
        guard let windowContent, let windowVaultIdentifier = windowContent.vaultIdentifier else { return .vaultsLast }
        guard windowVaultIdentifier == vaultIdentifier, !windowContent.opensFreshTabs, windowContent.file == nil else { return nil }
        return windowContent.tabsToRestore(keptTabs: keptWindowTabs)
    }

    /// What a remaining window says about a closed window's edits, and its recording, that could not be saved.
    /// - Parameter areEditsKept: Whether drafts and copies hold all of it, as they do unless the Mac's own disk is full too.
    static func closingProblem(copied: [String], notCopied: [String], areEditsKept: Bool = true, keepsUnsavedRecording: Bool) -> String? {
        var sentences: [String] = []
        if !copied.isEmpty {
            sentences.append("A closed window's edits could not be saved in place, so they were saved as " + copied.joined(separator: ", ") + ".")
        }
        if !notCopied.isEmpty {
            sentences.append("The edits to " + notCopied.joined(separator: ", ") + " in a closed window could not be saved. "
                             + (areEditsKept ? "Notes and canvases get them back when they open again."
                                 : "Graphite keeps trying while it is open. Check that the disk has room and is connected."))
        }
        if keepsUnsavedRecording {
            sentences.append("The recording of a closed window could not be saved in its vault. "
                             + "Graphite keeps it, and offers to save it when that vault is opened again.")
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}
