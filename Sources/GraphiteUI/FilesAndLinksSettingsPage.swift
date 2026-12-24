/**
 * File: FilesAndLinksSettingsPage.swift
 * -------------------------------------
 * Layer: UI
 * Description: Settings › Files and Links, the options Obsidian keeps in the vault's `.obsidian/app.json`: where new notes
 *              and attachments go, how files are deleted and how links are written; and the stickers folder, kept on the
 *              device. A phone picks folders from the vault.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.6
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteApple
import GraphiteCore

/// The options Obsidian calls "Files and links". Changes are written to the vault's
/// `.obsidian/app.json`, so Obsidian and Graphite always agree.
struct FilesAndLinksSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    let vaultSettingsChanges: VaultSettingsChanges
    @State private var locationChoice = AttachmentLocationChoice.vaultFolder
    @State private var folderName = ""
    @State private var newNoteFolder = ""
    @State private var stickerFolder = TypedStickerFolder()
    @State private var hasLoaded = false
    /// The vault the fields were read from. It may have been left, for another in the window behind Settings, before this
    /// page closes: its folders were then written into the vault opened next.
    @State private var vaultStore: VaultStore?
    /// Keeps that vault's folder open to Graphite until the page's last save.
    @State private var folderAccess: FolderAccess?
    /// That vault's settings as last shown, which what was typed is compared with once the vault is left.
    @State private var settingsShown = ObsidianSettings()

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            Section {
                Toggle("Show File Extensions", isOn: Binding(get: { workspace.preferences.showsFileExtensions },
                                                              set: { showsFileExtensions in workspace.preferences.showsFileExtensions = showsFileExtensions }))
            } footer: {
                Text(SettingsDevice.current.text(
                    onPhone: "Shows names such as “Lecture.md” in the file list, search, links and the title. When off, notes are shown without “.md”.",
                    elsewhere: "Shows names such as “Lecture.md” in the sidebar, search, links and "
                        + (SettingsDevice.current == .mac ? "tabs" : "the title bar") + ". When off, notes are shown without “.md”."))
                    .formFooterAlignment()
            }
            if workspace.store == nil {
                Section { Text("Open a vault to change its files and links settings.").foregroundStyle(.secondary) }
            } else {
                fileSection
                linkSection
                attachmentSection
                stickerSection
                VideoDownloadsSettingsSection(videoDownloads: workspace.videoDownloads)
            }
        }
        .navigationTitle("Files and Links")
        .onAppear {
            // Once per opening of the page: coming back from a folder picker must not read over the folder just chosen.
            guard !hasLoaded else { return }
            hasLoaded = true
            rememberVault()
            loadTypedFolders()
        }
        .onChange(of: workspace.vaultSettings) { oldSettings, newSettings in followSettings(changedFrom: oldSettings, to: newSettings) }
        .onChange(of: locationChoice) { _, newChoice in
            if !newChoice.needsFolderName || !folderName.isEmpty { commitAttachmentLocation() }
        }
        .savesWhatWasTyped(in: workspace.typedSettings, with: saveTypedFolders)
    }

    private var vaultSettings: ObsidianSettings { vaultSettingsChanges.settings(of: workspace) }

    private func updateSettings(_ change: @escaping @MainActor (inout ObsidianSettings) -> Void) {
        vaultSettingsChanges.update(workspace, change)
    }

    private var stickerSection: some View {
        StickerSettingsSection(preferences: workspace.preferences.stickers, vaultRoot: workspace.folderAccess?.root,
                               vaultIdentifier: workspace.currentVaultIdentifier, typedFolder: $stickerFolder, save: saveStickerFolder)
    }

    private func saveStickerFolder() {
        if let refusal = stickerFolder.save(to: workspace.preferences.stickers, inVault: workspace.currentVaultIdentifier) { workspace.errorMessage = refusal }
    }

    private var fileSection: some View {
        Section {
            Picker("Default Location for New Notes", selection: Binding(get: { NewNoteLocationChoice(vaultSettings.newNoteLocation) }, set: { choice in
                let folder = newNoteFolder
                updateSettings { settings in settings.newNoteLocation = choice.location(folder: folder) }
            })) {
                ForEach(NewNoteLocationChoice.allCases) { choice in Text(choice.title).tag(choice) }
            }
            if case .specifiedFolder(let savedFolder) = vaultSettings.newNoteLocation, isPhone {
                SettingsFolderRow(title: "Folder", folder: savedFolder, vaultRoot: workspace.folderAccess?.root) { folder in
                    newNoteFolder = folder
                    commitNewNoteFolder()
                }
            } else if case .specifiedFolder = vaultSettings.newNoteLocation {
                TextField("Folder path, for example Inbox", text: $newNoteFolder)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(commitNewNoteFolder)
            }
            Picker("Deleted Files", selection: Binding(get: { vaultSettings.deletionMethod }, set: { method in
                updateSettings { settings in settings.deletionMethod = method }
            })) {
                ForEach(DeletionMethod.allCases) { method in Text(method.title(on: SettingsDevice.current)).tag(method) }
            }
            Toggle("Confirm File Deletion", isOn: Binding(get: { vaultSettings.confirmsDeletion }, set: { confirms in
                updateSettings { settings in settings.confirmsDeletion = confirms }
            }))
        } header: {
            Text("Files")
        }
    }

    private var linkSection: some View {
        Section {
            Toggle("Automatically Update Internal Links", isOn: Binding(get: { vaultSettings.updatesLinksAutomatically }, set: { updatesLinks in
                updateSettings { settings in settings.updatesLinksAutomatically = updatesLinks }
            }))
            Picker("New Link Format", selection: Binding(get: { vaultSettings.linkFormat }, set: { linkFormat in
                updateSettings { settings in settings.linkFormat = linkFormat }
            })) {
                ForEach(LinkFormat.allCases) { linkFormat in Text(linkFormat.title).tag(linkFormat) }
            }
            Toggle("Use [[Wikilinks]]", isOn: Binding(get: { vaultSettings.usesWikilinks }, set: { usesWikilinks in
                updateSettings { settings in settings.usesWikilinks = usesWikilinks }
            }))
        } header: {
            Text("Links")
        } footer: {
            Text("When a file is renamed or moved, links to it are updated in every note. With automatic updates off, Graphite asks each time.")
                .formFooterAlignment()
        }
    }

    private var attachmentSection: some View {
        Section {
            Picker("Default Location for New Attachments", selection: $locationChoice) {
                ForEach(AttachmentLocationChoice.allCases) { choice in Text(choice.title).tag(choice) }
            }
            if locationChoice == .specifiedFolder, isPhone {
                // Until a folder is chosen the row says so, rather than showing the vault folder that is not stored.
                SettingsFolderRow(title: "Folder", folder: folderName, vaultRoot: workspace.folderAccess?.root, emptyFolderName: "Not Chosen",
                                  choose: chooseAttachmentFolder)
            } else if locationChoice.needsFolderName {
                TextField(locationChoice == .specifiedFolder ? "Folder path, for example Attachments" : "Subfolder name, for example attachments", text: $folderName)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(commitAttachmentLocation)
                if folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Type a folder name to use this location. Until then, new attachments go where they went before.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            LabeledContent("New Files Go To") {
                Text(pendingAttachmentLocation(in: vaultSettings).map { attachmentLocation in
                    var settings = vaultSettings
                    settings.attachmentLocation = attachmentLocation
                    return workspace.attachmentDirectoryDescription(for: workspace.markdownSession?.path, settings: settings)
                } ?? "Invalid folder name")
                .foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
        } header: {
            Text("Attachments")
        } footer: {
            SettingsExplanation("Attachments you add are saved here and embedded where your cursor is.",
                                detail: "Attachments are drawings, images, recordings and other files. "
                                    + SettingsDevice.current.text(onPhone: SettingsDevice.sharedWithObsidian,
                                                                  elsewhere: "Shared with Obsidian through this vault's .obsidian/app.json."))
        }
    }

    /// The location the page shows: the saved one while no folder name is typed, and nil
    /// when the typed name is not a folder inside the vault.
    private func pendingAttachmentLocation(in settings: ObsidianSettings) -> AttachmentLocation? {
        guard locationChoice.needsFolderName else { return locationChoice.location(folderName: "") }
        if folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return settings.attachmentLocation }
        guard let folder = SettingsFolderPath.normalizedFolder(fromTypedText: folderName) else { return nil }
        // As Obsidian reads it back: a folder named "." is the vault or the note's folder.
        return AttachmentLocation(obsidianValue: locationChoice.location(folderName: folder).obsidianValue)
    }

    private func rememberVault() {
        vaultStore = workspace.store
        folderAccess = workspace.folderAccess
        settingsShown = workspace.vaultSettings
    }

    private func saveTypedFolders() {
        saveStickerFolder() // Kept on the device, whichever vault is open.
        guard workspace.store === vaultStore else { return saveTypedFoldersInVaultLeft() }
        commitNewNoteFolder()
        commitAttachmentLocation()
    }

    /// Saves what was typed into the vault it was typed for, once the window shows another; a name that is not a folder
    /// inside the vault is left out.
    private func saveTypedFoldersInVaultLeft() {
        guard let vaultStore else { return }
        let settingsShown = settingsShown
        var settings = settingsShown
        if case .specifiedFolder = settings.newNoteLocation, let folder = SettingsFolderPath.normalizedFolder(fromTypedText: newNoteFolder) {
            settings.newNoteLocation = .specifiedFolder(folder)
        }
        if let attachmentLocation = pendingAttachmentLocation(in: settingsShown) { settings.attachmentLocation = attachmentLocation }
        guard settings != settingsShown else { return }
        let typedSettings = settings
        let write = Task { [workspace, folderAccess] in
            do { try await vaultStore.saveSettings(typedSettings, changedFrom: settingsShown) } catch { workspace.errorMessage.report(error) }
            withExtendedLifetime(folderAccess) {}
        }
        workspace.typedSettings.isBeingWritten(by: write)
    }

    private func loadTypedFolders() {
        loadNewNoteFolder()
        loadAttachmentLocation()
        stickerFolder.show(workspace.preferences.stickers, inVault: workspace.currentVaultIdentifier)
    }

    /// Only a field whose saved value changed is reloaded, so a folder name still being typed survives another setting's
    /// change.
    private func followSettings(changedFrom oldSettings: ObsidianSettings, to newSettings: ObsidianSettings) {
        rememberVault()
        if oldSettings.newNoteLocation != newSettings.newNoteLocation
            || oldSettings.folderForNewNotesLastSpecified != newSettings.folderForNewNotesLastSpecified {
            loadNewNoteFolder(changedFrom: oldSettings.folderForNewNotesLastSpecified)
        }
        if oldSettings.attachmentLocation != newSettings.attachmentLocation { loadAttachmentLocation(changedFrom: oldSettings.attachmentLocation) }
    }

    /// With another place chosen the field is not shown, and holds the folder the vault's file still names, for when a folder
    /// is chosen again.
    /// - Parameter previousFolder: The folder the vault named before, or nil as the page opens.
    private func loadNewNoteFolder(changedFrom previousFolder: String? = nil) {
        newNoteFolder = SettingsFolderPath.fieldText(newNoteFolder, whenSavedFolder: previousFolder,
                                                     changesTo: workspace.vaultSettings.folderForNewNotesLastSpecified)
    }

    private func loadAttachmentLocation(changedFrom previousLocation: AttachmentLocation? = nil) {
        switch workspace.vaultSettings.attachmentLocation {
        case .vaultFolder: locationChoice = .vaultFolder
        case .specifiedFolder(let folder):
            locationChoice = .specifiedFolder
            // Another kind of place takes the field with it: what was typed for the one before would be saved for this one.
            let previousFolder: String? = if case .specifiedFolder(let folder) = previousLocation { folder } else { nil }
            folderName = SettingsFolderPath.fieldText(folderName, whenSavedFolder: previousFolder, changesTo: folder)
        case .sameFolderAsNote: locationChoice = .sameFolderAsNote
        case .subfolderUnderNote(let folder):
            locationChoice = .subfolderUnderNote
            let previousFolder: String? = if case .subfolderUnderNote(let folder) = previousLocation { folder } else { nil }
            folderName = SettingsFolderPath.fieldText(folderName, whenSavedFolder: previousFolder, changesTo: folder)
        }
    }

    /// A folder picked on the phone: the vault folder becomes the Vault Folder choice, which Obsidian stores as "/", and
    /// is saved by the choice's change; any other folder is saved as the folder specified.
    private func chooseAttachmentFolder(_ folder: String) {
        guard let attachmentLocation = SettingsFolderPath.attachmentLocation(choosingFolder: folder) else { return }
        if attachmentLocation == .vaultFolder {
            folderName = ""
            locationChoice = .vaultFolder
            if vaultSettings.attachmentLocation != .vaultFolder { updateSettings { settings in settings.attachmentLocation = .vaultFolder } }
        } else {
            folderName = folder
            commitAttachmentLocation()
        }
    }

    private func commitAttachmentLocation() {
        guard workspace.store != nil else { return }
        if locationChoice.needsFolderName && folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        guard let attachmentLocation = pendingAttachmentLocation(in: vaultSettings) else {
            workspace.errorMessage = "“\(folderName.trimmingCharacters(in: .whitespacesAndNewlines))” is not a folder inside this vault. New attachments still go where they went before."
            return
        }
        guard attachmentLocation != vaultSettings.attachmentLocation else { return }
        updateSettings { settings in settings.attachmentLocation = attachmentLocation }
    }

    /// Saves the typed folder on Return, and when the page closes without one.
    private func commitNewNoteFolder() {
        guard workspace.store != nil, case .specifiedFolder(let savedFolder) = vaultSettings.newNoteLocation else { return }
        guard let folder = SettingsFolderPath.normalizedFolder(fromTypedText: newNoteFolder) else {
            workspace.errorMessage = "“\(newNoteFolder.trimmingCharacters(in: .whitespacesAndNewlines))” is not a folder inside this vault. New notes still go to “\(savedFolder.isEmpty ? "the vault folder" : savedFolder)”."
            return
        }
        guard folder != savedFolder else { return }
        updateSettings { settings in settings.newNoteLocation = .specifiedFolder(folder) }
    }
}

private enum AttachmentLocationChoice: String, CaseIterable, Identifiable {
    case vaultFolder, specifiedFolder, sameFolderAsNote, subfolderUnderNote
    var id: String { rawValue }

    var title: String {
        switch self {
        case .vaultFolder: "Vault Folder"
        case .specifiedFolder: "In the Folder Specified Below"
        case .sameFolderAsNote: "Same Folder as Current File"
        case .subfolderUnderNote: "In Subfolder Under Current Folder"
        }
    }

    var needsFolderName: Bool { self == .specifiedFolder || self == .subfolderUnderNote }

    func location(folderName: String) -> AttachmentLocation {
        switch self {
        case .vaultFolder: .vaultFolder
        case .specifiedFolder: .specifiedFolder(folderName)
        case .sameFolderAsNote: .sameFolderAsNote
        case .subfolderUnderNote: .subfolderUnderNote(folderName)
        }
    }
}

/// The choices of Obsidian's "Default location for new notes".
private enum NewNoteLocationChoice: String, CaseIterable, Identifiable {
    case vaultFolder, sameFolderAsCurrentFile, specifiedFolder
    var id: String { rawValue }

    init(_ location: NewNoteLocation) {
        switch location {
        case .vaultFolder: self = .vaultFolder
        case .sameFolderAsCurrentFile: self = .sameFolderAsCurrentFile
        case .specifiedFolder: self = .specifiedFolder
        }
    }

    var title: String {
        switch self {
        case .vaultFolder: "Vault Folder"
        case .sameFolderAsCurrentFile: "Same Folder as Current File"
        case .specifiedFolder: "In the Folder Specified Below"
        }
    }

    func location(folder: String) -> NewNoteLocation {
        switch self {
        case .vaultFolder: .vaultFolder
        case .sameFolderAsCurrentFile: .sameFolderAsCurrentFile
        case .specifiedFolder: .specifiedFolder(SettingsFolderPath.normalizedFolder(fromTypedText: folder) ?? "")
        }
    }
}

/// A folder typed in Files and links, written as Obsidian reads it back, so the setting
/// means the same after `.obsidian/app.json` is read again.
enum SettingsFolderPath {
    /// The folder's path inside the vault, empty for the vault folder, or nil when the text
    /// leads outside the vault or cannot be a path. Surrounding slashes are dropped, as
    /// Obsidian does when it reads the setting, and `.` steps are resolved, so `./assets`
    /// is not read back as a folder beside each note.
    ///
    /// A backslash is refused although `VaultPath` accepts one in existing names: Obsidian on
    /// Windows reads it as a separator, and new names never contain one (`FileNameRules`).
    static func normalizedFolder(fromTypedText typedText: String) -> String? {
        let folder = typedText.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "/")))
        guard !folder.contains("\\") else { return nil }
        return (try? VaultPath(folder))?.rawValue
    }

    /// What a folder's field shows once the folder saved in the vault changes, here or on another device: the new one, but
    /// for a name that is being typed over the one before.
    /// - Parameter previousFolder: The folder that was saved before, or nil when the field showed none of the vault's.
    static func fieldText(_ typedText: String, whenSavedFolder previousFolder: String?, changesTo folder: String) -> String {
        guard let previousFolder, typedText != previousFolder, normalizedFolder(fromTypedText: typedText) != folder else { return folder }
        return typedText
    }

    /// What choosing `folder` from the vault's folders stores for new attachments: the vault folder itself is Obsidian's
    /// "/", which Obsidian and Graphite read back as the Vault Folder choice, and any other folder is that folder; nil
    /// when the folder cannot be a path inside the vault. ("./" would be the note's own folder, another choice.)
    static func attachmentLocation(choosingFolder folder: String) -> AttachmentLocation? {
        guard let normalizedFolder = normalizedFolder(fromTypedText: folder) else { return nil }
        return AttachmentLocation(obsidianValue: normalizedFolder.isEmpty ? "/" : AttachmentLocation.specifiedFolder(normalizedFolder).obsidianValue)
    }
}

extension DeletionMethod {
    /// The choice's name on `device`: a phone's names no `.trash` folder.
    func title(on device: SettingsDevice) -> String {
        device == .phone && self == .vaultTrash ? "Move to Obsidian's Trash Folder" : title
    }

    var title: String {
        switch self {
        case .systemTrash: "Move to System Trash"
        case .vaultTrash: "Move to Obsidian Trash (.trash Folder)"
        case .permanent: "Permanently Delete"
        }
    }
}
