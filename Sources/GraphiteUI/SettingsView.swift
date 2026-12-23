/**
 * File: SettingsView.swift
 * ------------------------
 * Layer: UI
 * Description: Settings laid out like Obsidian's: a list of options and one page per area or plugin.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.66
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple
import GraphiteVoices

/// Settings laid out like Obsidian's: options on the left, one page per area or plugin.
struct SettingsView: View {
    @Bindable var workspace: WorkspaceModel
    let manageVaults: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    #if os(macOS)
    @Environment(FrontmostWindow.self) private var frontmostWindow: FrontmostWindow?
    #endif
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The page the person picked in this opening of Settings; nil until they pick one.
    @State private var chosenPage: SettingsPage?
    /// On a narrow screen (iPhone) the list and a page are two screens; this says which shows.
    @State private var preferredCompactColumn = NavigationSplitViewColumn.sidebar
    @State private var vaultSettingsChanges = VaultSettingsChanges()

    private var pageMemory: SettingsPageMemory { workspace.processServices.settingsPageMemory }
    private var isNarrowScreen: Bool { horizontalSizeClass == .compact }
    /// A phone, where the list and each page are screens of their own.
    private var isPhoneList: Bool { isNarrowScreen && SettingsDevice.current == .phone }

    /// The page shown: the one picked, else the one used last beside the list, and on a
    /// narrow screen none, so Settings opens on its list.
    private var shownPage: SettingsPage? {
        chosenPage ?? SettingsOpening.openingPage(remembered: pageMemory.lastPage, isNarrowScreen: isNarrowScreen, isAvailable: isAvailable)
    }

    /// A page keeps what it shows and what was typed for one window and one vault.
    struct ShownSettings: Hashable {
        let page: SettingsPage?
        let workspace: ObjectIdentifier
        let vaultIdentifier: UUID?
    }

    /// Whether a page still exists on this device and vault, for a page remembered earlier.
    private func isAvailable(_ page: SettingsPage) -> Bool {
        switch page {
        case .keyboardShortcuts: Self.offersKeyboardShortcuts
        case .plugin(let plugin): Self.pluginPages(isEnabled: workspace.preferences.isEnabled).contains(plugin)
        case .communityPlugin(let identifier): workspace.communityPlugins.pluginsWithSettings.contains(identifier)
        case .general, .editor, .filesAndLinks, .appearance, .corePlugins, .communityPlugins: true
        }
    }

    /// The name of the vault the pages change, or nil while none is open.
    private var shownVaultName: String? {
        workspace.currentVaultIdentifier.flatMap { identifier in workspace.vaultLibrary.vault(withIdentifier: identifier)?.name }
    }

    private var listSelection: Binding<SettingsPage?> {
        Binding(get: { shownPage }, set: { page in
            chosenPage = page
            pageMemory.remember(page)
        })
    }

    /// Plugins that have options of their own, like Obsidian's plugin tabs.
    private static let configurablePlugins: [CorePlugin] = [.colors, .drawings, .audioRecorder, .readAloud, .templates, .dailyNotes, .properties,
                                                            .calendar, .calendarCopy, .fileRecovery, .postgreSQLMirror, .mathSnippets]

    /// The plugin pages the sidebar's Core Plugins section lists: those of the plugins that
    /// are on, as in Obsidian.
    static func pluginPages(isEnabled: (CorePlugin) -> Bool) -> [CorePlugin] {
        configurablePlugins.filter(isEnabled)
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $preferredCompactColumn) {
            List(selection: listSelection) {
                if isPhoneList {
                    PhoneFrequentSettingsSection(textSize: workspace.store == nil ? nil : workspace.noteBaseFontSize,
                                                 setTextSize: { size in workspace.setNoteBaseFontSize(size) },
                                                 noteOpeningView: workspace.initialNoteViewBinding(changes: vaultSettingsChanges))
                }
                Section {
                    Label("General", systemImage: "gearshape").tag(SettingsPage.general)
                    Label("Editor", systemImage: "pencil.line").tag(SettingsPage.editor)
                    Label("Files and Links", systemImage: "folder").tag(SettingsPage.filesAndLinks)
                    Label(SettingsPage.appearancePageTitle(on: .current), systemImage: "paintbrush").tag(SettingsPage.appearance)
                    if Self.offersKeyboardShortcuts {
                        Label("Keyboard Shortcuts", systemImage: "keyboard").tag(SettingsPage.keyboardShortcuts)
                    }
                    // A phone lists them as the first rows of the plugins' own sections, not as rows repeating those headings.
                    if !isPhoneList {
                        Label("Core Plugins", systemImage: "puzzlepiece.extension").tag(SettingsPage.corePlugins)
                        Label("Community Plugins", systemImage: "puzzlepiece").tag(SettingsPage.communityPlugins)
                    }
                } header: {
                    Text("Options")
                } footer: {
                    // With two windows open, these pages change the vault of the one in front.
                    if let vaultName = shownVaultName { Text("Vault settings on these pages are for “\(vaultName)”.").formFooterAlignment() }
                }
                pluginSections
            }
            .labelStyle(SettingsRowLabelStyle(showsIcon: !dynamicTypeSize.isAccessibilitySize))
            .navigationTitle("Settings")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            // On a narrow screen the list is a screen of its own, which needs its own way out.
            .toolbar { if isNarrowScreen { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
            #else
            // Wide enough for "Community Plugins" and the plugins' names. The list is always
            // shown, as System Settings' is.
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
            #endif
        } detail: {
            NavigationStack {
                page
                    .formStyle(.grouped)
                    .modifier(PhoneSettingsPagesPickerStyle())
                    #if canImport(UIKit)
                    // On a narrow screen a page goes back to the list with its back button, and Done is the list's: a
                    // Done on each page closed all of Settings when the person meant to go back.
                    .toolbar { if !isPhoneList { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
                    #else
                    // The Mac's sidebar list draws no section footer, so the window's title names the vault
                    // the pages change, under the page's name: with two windows open, the one in front (HUNT-252).
                    .navigationSubtitle(shownVaultName.map { vaultName in "Vault “\(vaultName)”" } ?? "")
                    #endif
            }
            // Another page starts at its own first screen, not on a screen the old page pushed. So does the same page for
            // another window in front of the Mac's Settings, or another vault in it: what was typed for the first vault is saved there.
            .id(ShownSettings(page: shownPage, workspace: ObjectIdentifier(workspace), vaultIdentifier: workspace.currentVaultIdentifier))
        }
        // Back to the list on a narrow screen leaves no page picked.
        .onChange(of: preferredCompactColumn) { _, column in
            if column == .sidebar, isNarrowScreen { chosenPage = nil }
        }
        #if os(macOS)
        // A window of its own on the Mac, which the person can make larger.
        .frame(minWidth: 760, idealWidth: 860, minHeight: 560, idealHeight: 680)
        .closesWindowWithCommandW("Close Settings")
        #endif
        // The root view's alert cannot appear over this sheet, and a setting that failed to
        // save must say so while its page is still open.
        #if os(macOS)
        .modifier(ProblemAlertOfOneWindow(window: ObjectIdentifier(workspace), problem: $workspace.errorMessage, isSettings: true))
        .onChange(of: shownPage?.sheetsOnlyShow == true, initial: true) { _, sheetsOnlyShow in frontmostWindow?.settingsSheetsOnlyShow = sheetsOnlyShow }
        #else
        .messageAlert($workspace.errorMessage)
        .background {
            SettingsSheetWatch(sheetsOnlyShow: shownPage?.sheetsOnlyShow == true) { view in workspace.settingsSheetWatch = view }.accessibilityHidden(true)
        }
        #endif
        // A plugin asked to show settings (`app.setting.open` or `openTabById`).
        .onAppear { showRequestedCommunityPluginSettings() }
        .onChange(of: workspace.communityPlugins.requestedSettingsPlugin) { showRequestedCommunityPluginSettings() }
    }

    /// The plugins' own pages. On a phone each section starts with its switches or its plugin list, so the list has no
    /// rows repeating its headings.
    @ViewBuilder private var pluginSections: some View {
        let enabledConfigurablePlugins = Self.pluginPages(isEnabled: workspace.preferences.isEnabled)
        if !enabledConfigurablePlugins.isEmpty || isPhoneList {
            Section(SettingsDevice.current.corePluginsName) {
                if isPhoneList { Label("Turn On or Off", systemImage: "puzzlepiece.extension").tag(SettingsPage.corePlugins) }
                ForEach(enabledConfigurablePlugins) { plugin in
                    Label(isPhoneList ? plugin.phoneTitle : plugin.title, systemImage: plugin.systemImage).tag(SettingsPage.plugin(plugin))
                }
            }
        }
        let communityPlugins = workspace.communityPlugins
        let configurableCommunityPlugins = communityPlugins.inventory.plugins.filter { plugin in communityPlugins.pluginsWithSettings.contains(plugin.id) }
        if !configurableCommunityPlugins.isEmpty || isPhoneList {
            Section("Community Plugins") {
                if isPhoneList { Label("Browse and Manage", systemImage: "puzzlepiece").tag(SettingsPage.communityPlugins) }
                ForEach(configurableCommunityPlugins) { plugin in
                    Label(plugin.manifest.name, systemImage: "puzzlepiece.extension").tag(SettingsPage.communityPlugin(plugin.id))
                }
            }
        }
    }

    /// Keyboard shortcuts are for the Mac and the iPad; the iPhone has no page for them.
    private static var offersKeyboardShortcuts: Bool {
        #if canImport(UIKit)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        true
        #endif
    }

    private var keyboardShortcutsPage: some View {
        let communityPlugins = workspace.communityPlugins
        let preferences = workspace.preferences
        #if os(macOS)
        let systemSettingsShortcuts = SystemSettingsAppShortcuts.read(from: workspace.deviceDefaults, applicationIdentifier: Bundle.main.bundleIdentifier)
        let holdsMenuBarItems = frontmostWindow?.menuBarItems.areMade == true
        let menuBarShortcuts = holdsMenuBarItems ? MenuBarKeyEquivalents.combinationsByTitle(in: NSApp.mainMenu) : [:]
        #else
        let systemSettingsShortcuts: [String: KeyCombination?] = [:]
        let menuBarShortcuts: [String: KeyCombination] = [:]
        #endif
        return KeyboardShortcutsSettingsPage(shortcuts: workspace.keyboardShortcuts, pluginCommands: communityPlugins.commands,
                                             pluginName: { identifier in communityPlugins.pluginName(of: identifier) },
                                             isCorePluginEnabled: { plugin in preferences.isEnabled(plugin) },
                                             systemSettingsShortcuts: systemSettingsShortcuts, menuBarShortcuts: menuBarShortcuts,
                                             isVaultOpen: workspace.store != nil) { change in await workspace.changeKeyboardShortcuts(change) }
    }

    private func showRequestedCommunityPluginSettings() {
        guard let requestedPlugin = workspace.communityPlugins.requestedSettingsPlugin else { return }
        #if canImport(UIKit)
        // Each window has its own Settings here, and all of them hear of the request.
        guard workspace.communityPlugins.showsRequestedSettings(in: ObjectIdentifier(workspace)) else { return }
        #endif
        workspace.communityPlugins.requestedSettingsPlugin = nil
        showPage(requestedPlugin.isEmpty ? .communityPlugins : .communityPlugin(requestedPlugin))
    }

    /// Picks a page as a tap on its row does, bringing it to the front on a narrow screen.
    private func showPage(_ page: SettingsPage) {
        listSelection.wrappedValue = page
        preferredCompactColumn = .detail
    }

    @ViewBuilder private var page: some View {
        if let shownPage { content(of: shownPage) }
    }

    @ViewBuilder private func content(of page: SettingsPage) -> some View {
        switch page {
        case .general:
            // The Guide's own link, which reaches a window of notes on the Mac even when none is open.
            GeneralSettingsPage(workspace: workspace, manageVaults: { dismiss(); manageVaults() }, openGuideVault: {
                dismiss()
                if let link = VaultURI.guideLink(to: nil, freshCopy: false) { openURL(link) }
            }, startGettingStartedTour: {
                // Settings closes first: the tour points at the note's buttons, which Settings covers.
                dismiss()
                GettingStartedTour.showAgainOnceSettingsClose(on: SettingsDevice.current)
            })
        case .editor: EditorSettingsPage(workspace: workspace, preferences: workspace.preferences, vaultSettingsChanges: vaultSettingsChanges)
        case .filesAndLinks: FilesAndLinksSettingsPage(workspace: workspace, vaultSettingsChanges: vaultSettingsChanges)
        case .appearance: AppearanceSettingsPage(workspace: workspace, preferences: workspace.preferences, vaultSettingsChanges: vaultSettingsChanges)
        case .keyboardShortcuts: keyboardShortcutsPage
        case .corePlugins: CorePluginsSettingsPage(workspace: workspace, preferences: workspace.preferences)
        case .communityPlugins: CommunityPluginsSettingsPage(workspace: workspace) { pluginIdentifier in showPage(.communityPlugin(pluginIdentifier)) }
        case .communityPlugin(let pluginIdentifier): communityPluginPage(pluginIdentifier)
        case .plugin(.colors): ColorsSettingsPage(preferences: workspace.preferences)
        case .plugin(.drawings): DrawingsSettingsPage(preferences: workspace.preferences)
        case .plugin(.audioRecorder): AudioRecorderSettingsPage(preferences: workspace.preferences)
        // Turned off while its page is open, Read Aloud's page gives way to Core Plugins.
        case .plugin(.readAloud):
            if let reader = workspace.readAloud {
                ReadAloudSettingsPage(reader: reader, vaultRoot: workspace.folderAccess?.root)
            } else {
                CorePluginsSettingsPage(workspace: workspace, preferences: workspace.preferences)
            }
        case .plugin(.templates): TemplatesSettingsPage(workspace: workspace)
        case .plugin(.dailyNotes): DailyNotesSettingsPage(workspace: workspace)
        case .plugin(.properties):
            PropertiesSettingsPage(book: workspace.propertySetBook, store: workspace.store, vaultIdentifier: workspace.currentVaultIdentifier,
                                   accentColor: workspace.preferences.accentColor)
        case .plugin(.calendar): CalendarSettingsPage(actions: workspace.calendarSettingsActions(), vaultRoot: workspace.folderAccess?.root)
        case .plugin(.calendarCopy): CalendarCopySettingsPage(controller: workspace.calendarCopy, choice: workspace.calendarCopyChoice())
        case .plugin(.fileRecovery): FileRecoverySettingsPage(workspace: workspace, preferences: workspace.preferences) { dismiss() }
        case .plugin(.postgreSQLMirror):
            PostgreSQLMirrorSettingsPage(mirror: workspace.postgreSQLMirror, preferences: workspace.preferences, copyNow: workspace.copyToPostgreSQLMirrorNow)
        case .plugin(.mathSnippets): MathSnippetSettingsPage(library: workspace.mathSnippets)
        case .plugin: CorePluginsSettingsPage(workspace: workspace, preferences: workspace.preferences)
        }
    }

    /// The options a plugin draws. What it opens as it draws them belongs to this window.
    private func communityPluginPage(_ pluginIdentifier: String) -> some View {
        CommunityPluginOptionsPage(host: workspace.communityPlugins, pluginIdentifier: pluginIdentifier, window: ObjectIdentifier(workspace))
            .onAppear { workspace.pluginsActingHere() }
    }
}

private struct GeneralSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    let manageVaults: () -> Void
    let openGuideVault: () -> Void
    let startGettingStartedTour: () -> Void
    @State private var showsWelcomeTour = false
    @State private var showsWhatsNew = false
    @State private var showsGuide = false

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            // The name written into PDF annotations is rarely changed: last on a phone rather than first.
            if !isPhone { AnnotationAuthorSettingsSection(preferences: workspace.preferences) }
            PDFPageAnalysisSettingsSection()
            Section {
                if let identifier = workspace.currentVaultIdentifier, let vault = workspace.vaultLibrary.vault(withIdentifier: identifier) {
                    LabeledContent("Vault", value: vault.name)
                    LabeledContent("Location", value: FilesAppLink.readablePlace(of: vault, readableLocation: workspace.vaultLibrary.readableLocation(of: vault)))
                        .accessibilityIdentifier("vaultLocation")
                }
                #if canImport(UIKit)
                if let folder = workspace.folderAccess?.root, let filesAddress = FilesAppLink.url(forFolderAt: folder) {
                    Button("Open in Files", systemImage: "folder") { UIApplication.shared.open(filesAddress) }
                        .accessibilityIdentifier("openVaultInFiles")
                }
                #endif
                Button("Manage Vaults…", systemImage: "folder.badge.gearshape") { manageVaults() }
            } header: {
                Text("Vault")
            } footer: {
                Text("A vault is an ordinary folder. Graphite edits its files in place, so Obsidian and other apps see the same notes. "
                    + SettingsDevice.current.text(onPhone: "Switch vaults from the vault's name at the top of the file list.",
                                                  elsewhere: "Switch vaults from the vault name at the bottom of the sidebar."))
                    .formFooterAlignment()
            }
            if workspace.store != nil {
                Section {
                    LabeledContent("Status") {
                        HStack(spacing: 8) {
                            if workspace.isIndexing { ProgressView().controlSize(.small) }
                            Text(workspace.indexingMessage.isEmpty ? "Not indexed yet" : workspace.indexingMessage).foregroundStyle(.secondary)
                        }
                    }
                    Button("Rebuild Search Index", systemImage: "arrow.clockwise") { Task { await workspace.rebuildIndex() } }
                        .disabled(workspace.isIndexing)
                } header: {
                    Text("Search")
                } footer: {
                    Text(SettingsDevice.current.text(onPhone: "The search index is kept outside your vault. Rebuilding it never changes your notes.",
                                                     elsewhere: "The search index is a disposable cache stored outside your vault. Rebuilding it never changes your files."))
                        .formFooterAlignment()
                }
            }
            AddOnsSettingsSection(openGuideVault: openGuideVault)
            aboutSection
            if isPhone { AnnotationAuthorSettingsSection(preferences: workspace.preferences) }
        }
        .navigationTitle("General")
        .welcomeTour(isPresented: $showsWelcomeTour, vaultActions: workspace.welcomeTourVaultActions)
        .whatsNew(isPresented: $showsWhatsNew)
        .guide(isPresented: $showsGuide)
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build")
            Button("What’s New", systemImage: "gift") { showsWhatsNew = true }
            Button("Welcome Tour", systemImage: "sparkles") { showsWelcomeTour = true }
            GettingStartedTourButton(start: startGettingStartedTour)
            Button("Guide", systemImage: "book") { showsGuide = true }
            #if canImport(UIKit)
            if SettingsDevice.current == .pad { ShowHintsAgainButton() }
            #endif
            if let sourceCode = ProjectAddresses.sourceCode {
                Link(destination: sourceCode) { Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right") }
            }
            if let issues = ProjectAddresses.issues {
                Link(destination: issues) { Label("Report a Problem", systemImage: "exclamationmark.bubble") }
            }
            // Only while Read Aloud is on: reading the voice library builds it. A phone lists the credits once, on Read
            // Aloud's own page.
            if !isPhone, workspace.preferences.isEnabled(.readAloud), let library = ReadAloudVoices.library {
                NavigationLink("Voice Credits") {
                    Form { Section { NeuralVoiceCredits(voices: library.manifest.voices) } footer: {
                        Text("Read Aloud’s downloadable voices, by their makers, under these licenses.")
                            .formFooterAlignment()
                    } }
                    .navigationTitle("Voice Credits")
                }
            }
        }
    }
}

private struct AppearanceSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @Bindable var preferences: GraphitePreferences
    let vaultSettingsChanges: VaultSettingsChanges

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            // A phone follows the system's light and dark (`AppearanceMode.windowColorScheme`) and puts the app icons
            // last: the grid of icons took the first screen.
            if !isPhone {
                AppIconAndFilesSections(library: preferences.library)
                Section("Theme") {
                    Picker("Base Color Scheme", selection: $preferences.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                }
            }
            Section {
                AccentColorGrid(selectedHex: Binding(get: { preferences.accentHex }, set: { hex in preferences.chosenAccentHex = hex }))
                ColorPicker("Custom Color", selection: Binding(get: { preferences.chosenAccentColor }, set: { color in
                    if let hex = color.sRGBHex { preferences.chosenAccentHex = hex }
                }), supportsOpacity: false)
                if preferences.chosenAccentHex != nil {
                    // Forgetting the choice made here returns to the vault's Obsidian accent, if it has one.
                    Button(preferences.vaultAccentHex == nil ? "Restore Default Accent" : "Use the Vault's Obsidian Accent",
                           systemImage: "arrow.uturn.backward") { preferences.chosenAccentHex = nil }
                }
            } header: {
                Text("Accent Color")
            } footer: {
                SettingsExplanation("Used for links, checkboxes, selections, and buttons.",
                                    detail: "Until you choose one here, Graphite uses the accent color set for this vault in Obsidian. Purple matches "
                                            + "Obsidian's default. An accent too light to read on white is darkened in light appearance, and one too dark to "
                                            + "read on black is lightened in dark appearance.")
            }
            // The phone always shows the note's name above its text, where it is renamed (`InlineTitleVisibility`).
            if SettingsDevice.current != .phone {
                Section {
                    Toggle("Show Inline Title", isOn: workspace.binding(vaultOption: \.showsInlineTitle, deviceOption: \.showsInlineTitle,
                                                                       changes: vaultSettingsChanges))
                } header: {
                    Text("Interface")
                } footer: {
                    SettingsExplanation("Shows the file name as a large title above the note.",
                                        detail: "The title has its extension when Files and Links › Show File Extensions is on. Stored in the vault's "
                                                + ".obsidian/app.json, as Obsidian does; before a vault sets it, and while no vault is open, the choice made "
                                                + "on this device applies.")
                }
            }
            if workspace.store != nil {
                FontSettingsSection(workspace: workspace)
                ThemeSettingsSection(workspace: workspace)
            } else {
                SettingsNeedAVault(what: "fonts and theme")
            }
            if isPhone { AppIconAndFilesSections(library: preferences.library) }
        }
        .navigationTitle(SettingsPage.appearancePageTitle(on: .current))
    }
}

/// Swatches for the preset accents, like the color choices in Obsidian's Appearance settings.
struct AccentColorGrid: View {
    @Binding var selectedHex: String

    /// A swatch's side: a fingertip's on a touch screen, and on the Mac about System Settings' own accent swatches, where
    /// 32-point discs in 40-point rings looked like a phone's (seen 2026-12-14).
    static func swatchSide(on device: SettingsDevice) -> CGFloat { device == .mac ? 20 : 32 }
    private let side = Self.swatchSide(on: .current)

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: side + 12), spacing: side * 3 / 8)], spacing: side * 3 / 8) {
            ForEach(GraphiteTheme.accentPresets, id: \.hex) { preset in
                let isSelected = selectedHex == preset.hex
                Button { selectedHex = preset.hex } label: {
                    Circle()
                        .fill(Color(graphiteHex: preset.hex) ?? .gray)
                        .frame(width: side, height: side)
                        .overlay {
                            if isSelected { Image(systemName: "checkmark").font(.system(size: side * 3 / 8, weight: .bold)).foregroundStyle(.white) }
                        }
                        .padding(side / 8)
                        .overlay { Circle().strokeBorder(isSelected ? Color.primary.opacity(0.5) : .clear, lineWidth: 2) }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

private struct DrawingsSettingsPage: View {
    @Bindable var preferences: GraphitePreferences
    /// Also changed from the highlighter's options on the fixed bar, so read where it is kept.
    @AppStorage(EvenHighlighterPreference.key) private var highlighterIgnoresTilt = false
    /// Read by every page as each touch lands (`PalmRejectionPreference`), so it applies at once.
    @AppStorage(PalmRejectionPreference.key) private var rejectsPalms = true

    var body: some View {
        Form {
            Section {
                Picker("Save Drawings As", selection: $preferences.drawingFormat) {
                    ForEach(DrawingFormat.allCases) { format in Text(format.title).tag(format) }
                }
                Picker("Background", selection: $preferences.drawingBackground) {
                    ForEach(DrawingBackground.allCases) { background in Text(background.title).tag(background) }
                }
            } header: {
                Text("New Drawings")
            } footer: {
                Text("\(preferences.drawingFormat.summary) Every format opens in other apps, and Graphite can edit the strokes again later. An existing drawing keeps its format; use Export a Copy in the drawing editor for another one.")
                    .formFooterAlignment()
            }
            Section {
                Picker("Paper", selection: $preferences.drawingPaperPattern) {
                    ForEach(DrawingPaperPattern.allCases) { pattern in Text(pattern.title).tag(pattern) }
                }
                Group {
                    Picker("Line Spacing", selection: $preferences.drawingPaperSpacing) {
                        ForEach(DrawingPaperSpacing.allCases) { spacing in Text(spacing.title).tag(spacing) }
                    }
                    Picker("Line Color", selection: $preferences.drawingPaperLineColor) {
                        ForEach(DrawingPaperLineColor.allCases) { lineColor in Text(lineColor.title).tag(lineColor) }
                    }
                    Picker("Line Strength", selection: $preferences.drawingPaperLineStrength) {
                        ForEach(DrawingPaperLineStrength.allCases) { strength in Text(strength.title).tag(strength) }
                    }
                    Toggle("Show Paper in Notes", isOn: $preferences.drawingPaperAppearsInNotes)
                }
                .disabled(preferences.drawingPaperPattern == .plain)
            } header: {
                Text("Paper")
            } footer: {
                SettingsExplanation("Each drawing keeps its own paper, which the drawing editor's menu changes.",
                                    detail: "Squares, lines or dots to write on, as close together, in the color and as strong as you like. With “Show "
                                            + "paper in notes” off, the paper is only a guide while you draw: the note shows the ink on the background "
                                            + "chosen above.")
            }
            Section {
                // Named apart from the drawing paper's rows above, which the page also lists (the iPhone review of 2026-12-01).
                Picker("Notebook Line Spacing", selection: $preferences.notebookPaperSpacing) {
                    ForEach(NotebookPaperSpacing.choices, id: \.self) { spacing in Text(NotebookPaperSpacing.title(of: spacing)).tag(spacing) }
                }
                Picker("Notebook Paper Color", selection: $preferences.notebookPaperColor) {
                    ForEach(DrawingBackground.allCases.filter { color in color != .transparent }) { color in Text(color.title).tag(color) }
                }
                Picker("Notebook Line Color", selection: $preferences.notebookLineColor) {
                    ForEach(DrawingPaperLineColor.allCases) { lineColor in Text(lineColor.title).tag(lineColor) }
                }
                Picker("Notebook Line Strength", selection: $preferences.notebookLineStrength) {
                    ForEach(DrawingPaperLineStrength.allCases) { strength in Text(strength.title).tag(strength) }
                }
            } header: {
                Text("Notebook Paper")
            } footer: {
                Text("For new notebooks and for pages inserted into a PDF. The paper is part of the PDF's pages, as printed paper is, so every PDF reader shows it.")
                    .formFooterAlignment()
            }
            // An iPhone cannot be written on with Apple Pencil, so the Pencil's options are the iPad's.
            #if canImport(UIKit)
            if SettingsDevice.current.writesWithApplePencil {
                Section {
                    Picker("Tools", selection: $preferences.pencilToolbarStyle) {
                        ForEach(PencilToolbarStyle.allCases) { style in Text(style.title).tag(style) }
                    }
                } header: {
                    Text("Pencil Tools")
                } footer: {
                    SettingsExplanation("The floating palette can be moved or minimized. The fixed bar is one row above the page.",
                                        detail: "The palette is the system's, with every tool of Apple Notes. The bar has your drawing tools, the eraser "
                                                + "and the lasso, three widths, and your colors from Settings › Colors. Tap the tool in use again to make it "
                                                + "any ink of Apple Notes, in any width and opacity, or to add another tool. In a window too narrow for the "
                                                + "bar, the palette is used. A split always uses the fixed bar, so each side keeps its tools. With the "
                                                + "sidebar open, the palette can cover the sidebar's lower part: drag it aside, minimize it, or choose the "
                                                + "fixed bar.")
                }
                Section {
                    Toggle("Hold to Make a Shape", isOn: $preferences.makesShapesOnHold)
                } header: {
                    Text("Shapes")
                } footer: {
                    Text("Draw a line, a circle, an ellipse, a triangle or a rectangle and keep the Pencil still at the end: the clean shape appears, and takes the stroke's place when you lift. The Shapes button of the tools does the same for every stroke, without holding.")
                        .formFooterAlignment()
                }
                Section {
                    Toggle("Scribble to Erase", isOn: $preferences.erasesByScribbling)
                } header: {
                    Text("Erasing")
                } footer: {
                    Text("Scribble back and forth over ink with a pen or pencil and lift: the strokes under it go. Undo brings them back.")
                        .formFooterAlignment()
                }
                Section {
                    Toggle("Highlighter Ignores Tilt", isOn: $highlighterIgnoresTilt)
                } header: {
                    Text("Highlighter")
                } footer: {
                    Text("The highlighter draws the width you chose however Apple Pencil is tilted or turned, so highlights over lines of text match. Each stroke takes that width when you lift the Pencil.")
                        .formFooterAlignment()
                }
                Section {
                    Toggle("Double-Tap or Squeeze to Draw in Notes", isOn: $preferences.drawsOnPencilDoubleTap)
                } header: {
                    Text("Apple Pencil")
                } footer: {
                    Text("While you write a note, double-tap Apple Pencil, or squeeze Apple Pencil Pro, to start a drawing where the cursor is or where the Pencil hovers. When the gesture is set to something else in the Apple Pencil settings of iPadOS, Graphite leaves it alone.")
                        .formFooterAlignment()
                }
                Section {
                    Toggle("Palm Rejection", isOn: $rejectsPalms)
                } footer: {
                    Text("While Apple Pencil writes on a page, a hand resting on it does not scroll, zoom, tap or select.")
                        .formFooterAlignment()
                }
                TouchUndoSettingsSection()
            }
            #endif
        }
        .navigationTitle(CorePlugin.drawings.title(on: SettingsDevice.current))
    }
}

/// Voice and speed for Read Aloud. The math and PDF choices stay with the passage being read.
private struct ReadAloudSettingsPage: View {
    @Bindable var reader: ReadAloudController
    let vaultRoot: URL?
    @AppStorage("GraphiteReadAloudFloatingPlayer") private var usesFloatingPlayer = true

    var body: some View {
        Form {
            if let library = ReadAloudVoices.library {
                ReadAloudModeSection(library: library, speech: reader.neuralSpeech)
                NeuralVoicesSection(library: library)
            }
            ReadAloudVoiceSettings(reader: reader)
            Section {
                Toggle("Floating Player", isOn: $usesFloatingPlayer)
            } footer: {
                Text("A small player in a corner of the window while reading: skip by sentence, section or page, change speed, and jump back after scrolling. Drag it to another corner. When off, the controls are in the toolbar.")
                    .formFooterAlignment()
            }
            Section {
                NavigationLink("Pronunciations") { ReadAloudPronunciationEditor(vaultRoot: vaultRoot) }
            } footer: {
                Text("How technical terms are said: CMOS as \"see moss\", LUT as \"look-up table\", and your own terms for this vault. Downloaded voices read the same respellings.")
                    .formFooterAlignment()
            }
            if let library = ReadAloudVoices.library {
                ReadAloudStorageSection(library: library)
            }
        }
        .navigationTitle("Read Aloud")
    }
}

private struct AudioRecorderSettingsPage: View {
    @Bindable var preferences: GraphitePreferences

    var body: some View {
        Form {
            Section {
                Toggle("Embed Recordings in the Current Note", isOn: $preferences.embedsRecordingsInNote)
            } footer: {
                Text("Recordings are saved as ordinary files in the attachment folder of the note you were in, like Obsidian's audio recorder: audio as .m4a, video as .mp4. When this is on, the recording is also embedded at your cursor when you stop.")
                    .formFooterAlignment()
            }
            Section {
                Picker("Camera for Video", selection: $preferences.recordingCamera) {
                    Text("Back").tag(CameraPosition.back)
                    Text("Front").tag(CameraPosition.front)
                }
            } footer: {
                Text("Video is recorded with sound, at up to 1080p: about 2 GB an hour. It pauses while Graphite is off screen, because apps cannot use the camera there; audio recordings go on.")
                    .formFooterAlignment()
            }
        }
        .navigationTitle("Audio Recorder")
    }
}

/// Obsidian's File recovery options. The copies are on this device, outside the vault.
private struct FileRecoverySettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @Bindable var preferences: GraphitePreferences
    let closeSettings: () -> Void
    @State private var isConfirmingClear = false

    var body: some View {
        Form {
            Section {
                Stepper("Snapshot Interval: \(preferences.snapshotIntervalMinutes) min", value: $preferences.snapshotIntervalMinutes, in: 1...60)
                Stepper("History Length: \(preferences.snapshotHistoryDays) days", value: Binding(get: { preferences.snapshotHistoryDays }, set: { days in
                    workspace.changeSnapshotHistoryDays(days)
                }), in: 1...365)
            } footer: {
                SettingsExplanation("A copy of a note is kept before a save changes it and before the note is deleted.",
                                    detail: "A save makes at most one copy per interval. Copies older than the history length are removed when you change "
                                            + "it and each time a vault opens. Copies stay on this device, outside the vault, so they never sync.")
            }
            Section {
                Button("View Snapshots", systemImage: "clock.arrow.circlepath") {
                    closeSettings()
                    workspace.fileRecoveryRequest = FileRecoveryRequest(path: nil)
                }
                Button("Delete All Snapshots", systemImage: "trash", role: .destructive) { isConfirmingClear = true }
            }
        }
        .navigationTitle("File Recovery")
        .confirmationDialog("Delete every snapshot of this vault?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
            Button("Delete All Snapshots", role: .destructive) {
                guard let fileRecovery = workspace.fileRecovery else { return }
                Task.detached(priority: .userInitiated) { try? fileRecovery.removeAllSnapshots() }
            }
        } message: {
            Text("The notes themselves are not changed.")
        }
    }
}

/// Vault settings changes from the Settings pages, written to `.obsidian/app.json` one
/// after another. Each change is applied to what the previous one saved, and the pages show
/// the result before it is written, so quick taps build on each other instead of each
/// starting from the same stale copy.
@MainActor @Observable
final class VaultSettingsChanges {
    private var pendingSettings: ObsidianSettings?
    private var latestChangeNumber = 0
    private var savingTask: Task<Void, Never>?

    /// The settings as the user last set them, saved or still being written.
    func settings(of workspace: WorkspaceModel) -> ObsidianSettings {
        pendingSettings ?? workspace.vaultSettings
    }

    func update(_ workspace: WorkspaceModel, _ change: @escaping @MainActor (inout ObsidianSettings) -> Void) {
        let previousSettings = settings(of: workspace)
        var changedSettings = previousSettings
        change(&changedSettings)
        pendingSettings = changedSettings
        latestChangeNumber += 1
        let changeNumber = latestChangeNumber
        let previousSave = savingTask
        let write = Task { [vaultStore = workspace.store, folderAccess = workspace.folderAccess, changedSettings] in
            await previousSave?.value
            if workspace.store === vaultStore {
                var settings = workspace.vaultSettings
                change(&settings)
                await workspace.updateVaultSettings(settings)
            } else if let vaultStore {
                // Another vault was opened while an earlier change was written, as into a slow iCloud folder.
                do { try await vaultStore.saveSettings(changedSettings, changedFrom: previousSettings) } catch { workspace.errorMessage.report(error) }
                withExtendedLifetime(folderAccess) {}
            }
            // A failed save leaves the saved settings, and the pages show those again.
            if changeNumber == latestChangeNumber { pendingSettings = nil }
        }
        savingTask = write
        workspace.typedSettings.isBeingWritten(by: write)
    }
}

/// Whether every PDF is read for text in its pictures and fields in its forms, or only scanned ones
/// (`PDFPageAnalysisPreference`). Open PDFs follow the switch at once.
private struct PDFPageAnalysisSettingsSection: View {
    @AppStorage(PDFPageAnalysisPreference.key) private var analysesEveryPDF = false

    var body: some View {
        Section {
            Toggle(PDFPageAnalysisPreference.title, isOn: $analysesEveryPDF)
        } footer: {
            Text(PDFPageAnalysisPreference.footer)
                .formFooterAlignment()
        }
    }
}
