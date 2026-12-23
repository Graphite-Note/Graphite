/**
 * File: TemplatesAndDailyNotesSettingsPages.swift
 * -----------------------------------------------
 * Layer: UI
 * Description: Settings › Templates and Settings › Daily Notes, Obsidian's options kept in the vault's
 *              `.obsidian/templates.json` and `.obsidian/daily-notes.json`. A phone picks their folders from the vault
 *              and explains the date format in words.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteApple
import GraphiteCore

/// How a phone explains a date format: the letters people meet, in words, in place of naming Moment.js.
enum DateFormatExplanation {
    static let phoneLine = "In a format, YYYY is the year, MM the month as a number and MMMM its name, DD the day, dddd the weekday, HH the hour "
        + "and mm the minutes."
}

/// Where a page's draft of a vault's settings came from. A page that kept the draft it opened with wrote one vault's
/// settings into another when the window in front, or its vault, changed under the Mac's Settings window, and wrote over
/// what Obsidian had changed meanwhile.
struct SettingsDraftSource<VaultSettings: Equatable> {
    private var stored: VaultSettings?
    private(set) var vaultStore: VaultStore?
    /// Keeps that vault's folder open to Graphite, so a change can still be saved into it once the window has left it.
    private(set) var folderAccess: FolderAccess?

    /// Takes the vault's settings into `draft`, unless the person changed the draft of this same vault. A change made for
    /// the vault shown before is saved first, into `vaultStore(ofChangeIn:)`.
    /// - Parameter isSameChoice: Whether a draft written differently says what the vault's settings say, so nothing is left
    ///   to save in it.
    mutating func refresh(_ draft: inout VaultSettings, from vaultsSettings: VaultSettings, of vaultStore: VaultStore?, folderAccess: FolderAccess? = nil,
                          isSameChoice: (VaultSettings, VaultSettings) -> Bool = { draft, vaultsSettings in draft == vaultsSettings }) {
        if stored == nil || draft == stored || vaultStore !== self.vaultStore || isSameChoice(draft, vaultsSettings) { draft = vaultsSettings }
        stored = vaultsSettings
        self.vaultStore = vaultStore
        self.folderAccess = folderAccess
    }

    /// The vault to save `draft` into: the one its settings were read from, which may have been left since. Nil when
    /// nothing was changed.
    func vaultStore(ofChangeIn draft: VaultSettings) -> VaultStore? {
        stored == nil || draft == stored ? nil : vaultStore
    }
}

/// Why a page's settings cannot be changed: its file is still being read, as while iCloud downloads it, or cannot be. What
/// the page shows until then are Obsidian's defaults, and a change would write them over the vault's own settings.
private struct SettingsFileProblem: View {
    let reason: String?

    var body: some View {
        if let reason {
            Section { Text(reason).foregroundStyle(.secondary) }
        }
    }
}

/// Obsidian's Templates options, kept in the vault's `.obsidian/templates.json`.
struct TemplatesSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @State private var draft = TemplateSettings()
    /// Coming back from the folder picker must not read the settings over the folder just chosen, which is still being saved.
    @State private var source = SettingsDraftSource<TemplateSettings>()

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            if workspace.store == nil { SettingsNeedAVault(what: "template settings") }
            SettingsFileProblem(reason: workspace.templateSettingsReading.unreadableReason)
            Section {
                if isPhone {
                    SettingsFolderRow(title: "Template Folder", folder: draft.folder, vaultRoot: workspace.folderAccess?.root) { folder in
                        draft.folder = folder
                        save()
                    }
                } else {
                    SettingsTextField(title: "Template Folder Location", prompt: "Templates", text: $draft.folder, submit: save)
                }
            } footer: {
                Text(folderFooter)
                    .formFooterAlignment()
            }
            Section {
                SettingsTextField(title: "Date Format", prompt: MomentDateFormat.defaultDateFormat, text: $draft.dateFormat, submit: save)
                SettingsTextField(title: "Time Format", prompt: MomentDateFormat.defaultTimeFormat, text: $draft.timeFormat, submit: save)
            } footer: {
                Text(formatFooter)
                    .formFooterAlignment()
            }
        }
        .disabled(workspace.store == nil || workspace.templateSettingsReading.settings == nil)
        .navigationTitle("Templates")
        .onAppear(perform: refreshDraft)
        // A file that could not be read is tried again as the page opens, not only as the window comes to the front.
        .task { if workspace.templateSettingsReading.settings == nil { await workspace.rereadTemplateSettings() } }
        .onChange(of: workspace.currentVaultIdentifier, refreshDraft)
        .onChange(of: workspace.templateSettings, refreshDraft)
        .savesWhatWasTyped(in: workspace.typedSettings, with: save)
    }

    private var formatFooter: String {
        let dateExample = MomentDateFormat.string(from: .now, format: draft.dateFormat.isEmpty ? MomentDateFormat.defaultDateFormat : draft.dateFormat,
                                                  language: workspace.preferences.dateNames.language)
        let timeExample = MomentDateFormat.string(from: .now, format: draft.timeFormat.isEmpty ? MomentDateFormat.defaultTimeFormat : draft.timeFormat,
                                                  language: workspace.preferences.dateNames.language)
        let examples = "{{date}} is written as “\(dateExample)” and {{time}} as “\(timeExample)”."
        if isPhone { return examples + " " + DateFormatExplanation.phoneLine }
        return examples + " A variable can take its own format, as in {{date:dddd, MMMM Do}}. Formats use Moment.js tokens, as in Obsidian."
    }

    private var folderFooter: String {
        let folder = draft.folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if folder.isEmpty {
            return SettingsDevice.current.text(
                onPhone: "Templates are notes in this folder. Insert one with Insert › Template… in a note's menu: its title, date and time are filled in, "
                    + "and its details are added to the note's.",
                elsewhere: "Templates are notes in this folder. Insert one with Insert › Template… or “Templates: Insert template” in the command "
                    + "palette; "
                    + "{{title}}, {{date}} and {{time}} are filled in, and its properties are added to the note's.")
        }
        let isFolder = workspace.isDirectory((try? VaultPath(folder)) ?? .root) // A name that cannot be a path is no folder.
        return isFolder ? "Templates come from “\(folder)”." : "There is no folder “\(folder)” in this vault yet."
    }

    private func refreshDraft() {
        if workspace.store !== source.vaultStore { save() }
        source.refresh(&draft, from: workspace.templateSettings, of: workspace.store, folderAccess: workspace.folderAccess)
    }

    private func save() {
        guard let vaultStore = source.vaultStore(ofChangeIn: draft) else { return }
        var settings = draft
        settings.folder = settings.folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if settings.dateFormat.trimmingCharacters(in: .whitespaces).isEmpty { settings.dateFormat = MomentDateFormat.defaultDateFormat }
        if settings.timeFormat.trimmingCharacters(in: .whitespaces).isEmpty { settings.timeFormat = MomentDateFormat.defaultTimeFormat }
        let write = Task { [folderAccess = source.folderAccess] in
            await workspace.updateTemplateSettings(settings, in: vaultStore)
            withExtendedLifetime(folderAccess) {}
        }
        workspace.typedSettings.isBeingWritten(by: write)
    }
}

/// Obsidian's Daily notes options, kept in the vault's `.obsidian/daily-notes.json`.
struct DailyNotesSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @State private var draft = DailyNoteSettings()
    @State private var source = SettingsDraftSource<DailyNoteSettings>()

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            if workspace.store == nil { SettingsNeedAVault(what: "daily notes settings") }
            SettingsFileProblem(reason: workspace.dailyNoteSettingsReading.unreadableReason)
            Section {
                SettingsTextField(title: "Date Format", prompt: MomentDateFormat.defaultDateFormat, text: $draft.format, submit: save)
                if isPhone {
                    SettingsFolderRow(title: "New Notes Go To", folder: draft.folder, vaultRoot: workspace.folderAccess?.root) { folder in
                        draft.folder = folder
                        save()
                    }
                } else {
                    SettingsTextField(title: "New File Location", prompt: "Vault folder", text: $draft.folder, submit: save)
                }
                SettingsTextField(title: "Template File Location", prompt: "Templates/Daily", text: $draft.template, submit: save)
            } footer: {
                Text(pathFooter)
                    .formFooterAlignment()
            }
            DateNameLanguageSection(preferences: workspace.preferences.dateNames)
            Section {
                Toggle("Open Daily Note on Startup", isOn: Binding(get: { draft.opensOnStartup }, set: { opensOnStartup in
                    draft.opensOnStartup = opensOnStartup
                    save()
                }))
            } footer: {
                Text(SettingsDevice.current.text(
                    onPhone: "Today's note opens when the vault opens. Open it any time from Find, where Today's Note is listed first, or from New in "
                        + "the file list.",
                    elsewhere: "Today's note opens when the vault opens. Open it any time from the New menu in the sidebar or “Daily notes: Open today's "
                        + "daily note” in the command palette, which also moves to the previous and next daily notes."))
                    .formFooterAlignment()
            }
        }
        .disabled(workspace.store == nil || workspace.dailyNoteSettingsReading.settings == nil)
        .navigationTitle("Daily Notes")
        .onAppear(perform: refreshDraft)
        .task { if workspace.dailyNoteSettingsReading.settings == nil { await workspace.rereadDailyNoteSettings() } }
        .onChange(of: workspace.currentVaultIdentifier, refreshDraft)
        .onChange(of: workspace.dailyNoteSettings, refreshDraft)
        .savesWhatWasTyped(in: workspace.typedSettings, with: save)
    }

    private var pathFooter: String {
        var settings = draft
        if settings.format.trimmingCharacters(in: .whitespaces).isEmpty { settings.format = MomentDateFormat.defaultDateFormat }
        settings.folder = settings.folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let example = (try? settings.notePath(for: .now, language: workspace.preferences.dateNames.language).rawValue) ?? "an invalid path"
        var footer = "Today's note is “\(example)”. A “/” in the format makes folders, as in YYYY/MM/YYYY-MM-DD."
        if isPhone { footer += " " + DateFormatExplanation.phoneLine }
        let vaultRoot = workspace.folderAccess?.root ?? URL(fileURLWithPath: "/")
        if let templatePath = settings.templatePath, (try? templatePath.url(in: vaultRoot)) // A path outside the vault is no note there.
            .map({ location in FileManager.default.fileExists(atPath: location.path) }) != true {
            footer += " There is no note “\(templatePath.rawValue)” in this vault yet."
        }
        return footer
    }

    private func refreshDraft() {
        if workspace.store !== source.vaultStore { save() }
        source.refresh(&draft, from: workspace.dailyNoteSettings, of: workspace.store, folderAccess: workspace.folderAccess) { draft, vaultsSettings in
            draft.isSameChoice(as: vaultsSettings)
        }
    }

    private func save() {
        guard let vaultStore = source.vaultStore(ofChangeIn: draft) else { return }
        var settings = draft
        if settings.format.trimmingCharacters(in: .whitespaces).isEmpty { settings.format = MomentDateFormat.defaultDateFormat }
        settings.folder = settings.folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        settings.template = settings.template.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let write = Task { [folderAccess = source.folderAccess] in
            await workspace.updateDailyNoteSettings(settings, in: vaultStore)
            // `daily` typed for the vault's `Daily` changes nothing the page would hear of, and would stay a change to save.
            if vaultStore === workspace.store { refreshDraft() }
            withExtendedLifetime(folderAccess) {}
        }
        workspace.typedSettings.isBeingWritten(by: write)
    }
}
