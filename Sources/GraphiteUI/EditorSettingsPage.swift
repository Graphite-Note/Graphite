/**
 * File: EditorSettingsPage.swift
 * ------------------------------
 * Layer: UI
 * Description: Settings > Editor: how notes open and look while they are written, and how typing behaves.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// Settings › Editor: how notes open and look while they are written, and how typing behaves.
struct EditorSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @Bindable var preferences: GraphitePreferences
    let vaultSettingsChanges: VaultSettingsChanges

    private var vaultSettings: ObsidianSettings { vaultSettingsChanges.settings(of: workspace) }
    private var isPhone: Bool { SettingsDevice.current == .phone }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A setting stored in the vault's `.obsidian/app.json`.
    private func vaultSetting<Value>(_ keyPath: WritableKeyPath<ObsidianSettings, Value> & Sendable) -> Binding<Value> {
        Binding(get: { vaultSettings[keyPath: keyPath] }, set: { newValue in
            vaultSettingsChanges.update(workspace) { settings in settings[keyPath: keyPath] = newValue }
        })
    }

    /// An option `app.json` can hold, shown from the vault when it sets it and from this device otherwise.
    private func deviceOrVaultSetting(_ vaultOption: WritableKeyPath<ObsidianSettings, Bool?> & Sendable,
                                      device deviceOption: ReferenceWritableKeyPath<GraphitePreferences, Bool>) -> Binding<Bool> {
        workspace.binding(vaultOption: vaultOption, deviceOption: deviceOption, changes: vaultSettingsChanges)
    }

    /// The same on the Mac and the iPad: both continue lists, pair brackets and indent with Tab.
    private static var typingFooter: String {
        "Return continues a list, a task list, or a quote, and Tab indents it. Brackets and quotes are typed in pairs, and *, _, ~, =, ` or $ wrap "
        + "selected text. Indent and Outdent insert a tab, or this many spaces. Pasting a web page or rich text writes it as Markdown. Shared with Obsidian in "
        + ".obsidian/app.json."
    }

    /// A phone's typing footer: no Tab key, no file names, and the marks named in words.
    private static var phoneTypingFooter: String {
        "Return continues a list, a checklist or a quote. Brackets and quotes are typed in pairs, and the marks for bold, italic, code and "
        + "highlight wrap selected text. Pasting a web page writes it as Markdown. " + SettingsDevice.sharedWithObsidian
    }

    /// A switch's name on this device.
    private func name(phone phoneName: String, elsewhere otherName: String) -> String {
        SettingsDevice.current.text(onPhone: phoneName, elsewhere: otherName)
    }

    var body: some View {
        Form {
            behaviorSection
            keyboardBarSection
            displaySection
            codeSection
            typingSection
        }
        .navigationTitle("Editor")
    }

    @ViewBuilder private var behaviorSection: some View {
        if isPhone { phoneBehaviorSection } else { widerBehaviorSection }
    }

    /// A phone's one view setting in place of three (`NoteOpeningViewPicker`), as also at the top of Settings.
    private var phoneBehaviorSection: some View {
        Section {
            NoteOpeningViewPicker(selection: workspace.initialNoteViewBinding(changes: vaultSettingsChanges))
        } footer: {
            Text("Reading shows the note as it reads; Live Preview hides the Markdown except where you type; Source shows every character. A note "
                + "you switched to another view opens in that view next time. " + SettingsDevice.sharedWithObsidian)
                .formFooterAlignment()
        }
    }

    private var widerBehaviorSection: some View {
        Section {
            Picker("Default View for New Notes", selection: workspace.defaultNoteViewBinding(changes: vaultSettingsChanges)) {
                ForEach(DefaultNoteView.allCases) { view in Text(view.title).tag(view) }
            }
            Picker("Default Editing Mode", selection: workspace.defaultEditingModeBinding(changes: vaultSettingsChanges)) {
                ForEach(EditingMode.allCases) { mode in Text(mode.title).tag(mode) }
            }
            Picker("Remember View", selection: $preferences.noteViewMemory) {
                ForEach(NoteViewMemory.allCases) { memory in Text(memory.title).tag(memory) }
            }
        } header: {
            Text("Behavior")
        } footer: {
            Text("Live Preview hides Markdown syntax except where your cursor is and shows tables, math, properties, and embeds in place. Source "
                + "mode shows every character. Per Note opens each note in the view you left it in; Per Vault opens every note in the view you last "
                + "chose in this vault. The default view and editing mode are stored in the vault's .obsidian/app.json, as Obsidian does; Remember "
                + "View is kept on this device.")
                .formFooterAlignment()
        }
    }

    /// The iPhone's keyboard bar: which buttons it shows and in which order (`KeyboardBarSettingsPage`).
    @ViewBuilder private var keyboardBarSection: some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            Section {
                NavigationLink {
                    KeyboardBarSettingsPage(preferences: preferences.keyboardBar)
                } label: {
                    // Without its icon at the accessibility text sizes, as Settings' own rows: beside it "Keyboard" broke in two.
                    Label("Keyboard Bar", systemImage: "keyboard")
                        .labelStyle(SettingsRowLabelStyle(showsIcon: !dynamicTypeSize.isAccessibilitySize))
                }
            } footer: {
                Text("Choose and order the buttons above the keyboard. Touching and holding the bar opens this page too.")
                    .formFooterAlignment()
            }
        }
        #endif
    }

    private var displaySection: some View {
        Section {
            Toggle("Readable Line Length", isOn: deviceOrVaultSetting(\.usesReadableLineLength, device: \.usesReadableLineLength))
            Toggle("Spellcheck", isOn: deviceOrVaultSetting(\.usesSpellChecking, device: \.usesSpellChecking))
            if workspace.store != nil {
                if isPhone {
                    // Obsidian's Strict Line Breaks, named for what it shows: on, a single line break is ignored when reading.
                    Toggle("Show Single Line Breaks", isOn: Binding(get: { !vaultSettings.usesStrictLineBreaks }, set: { showsLineBreaks in
                        vaultSettingsChanges.update(workspace) { settings in settings.usesStrictLineBreaks = !showsLineBreaks }
                    }))
                } else {
                    Toggle("Strict Line Breaks", isOn: vaultSetting(\.usesStrictLineBreaks))
                }
            }
        } header: {
            Text("Display")
        } footer: {
            if isPhone {
                Text("Readable Line Length keeps lines to a comfortable width. With Show Single Line Breaks on, a line ended with Return stays its own "
                    + "line when reading, as in Obsidian. " + SettingsDevice.sharedWithObsidian)
                    .formFooterAlignment()
            } else {
                displayFooter
            }
        }
    }

    private var displayFooter: some View {
        Text("With strict line breaks off, a single line break starts a new line when reading, as in Obsidian. Readable line length, spellcheck "
            + "and strict line breaks are stored in the vault's .obsidian/app.json, shared with Obsidian; before a vault sets one, and while no "
            + "vault is open, the choice made on this device applies.")
            .formFooterAlignment()
    }

    private var codeSection: some View {
        Section {
            Picker("Code Theme", selection: $preferences.codeColorTheme) {
                ForEach(CodeColorTheme.allCases) { codeTheme in Text(codeTheme.title).tag(codeTheme) }
            }
            CodeThemePreview(codeTheme: preferences.codeColorTheme, noteTheme: workspace.noteTheme)
            Toggle(name(phone: "Tidy Code After Editing", elsewhere: "Format Code Blocks"), isOn: $preferences.formatsCodeBlocks)
        } header: {
            Text("Code")
        } footer: {
            Text("The code theme and code formatting are kept on this " + name(phone: "phone", elsewhere: "device")
                + ". Each code theme has a light and a dark version that follow the appearance; Obsidian's follows the vault's theme. When you leave "
                + "a code block you edited, its indentation and spacing are tidied for its language. Undo puts it back.")
                .formFooterAlignment()
        }
    }

    @ViewBuilder private var typingSection: some View {
        if workspace.store != nil {
            Section {
                // A phone names each switch for what it does; the iPad and the Mac keep Obsidian's names.
                Toggle(name(phone: "Continue Lists on Return", elsewhere: "Smart Indent Lists"), isOn: vaultSetting(\.continuesLists))
                Toggle(name(phone: "Close Brackets and Quotes", elsewhere: "Auto Pair Brackets"), isOn: vaultSetting(\.pairsBrackets))
                Toggle(name(phone: "Pair Formatting Marks", elsewhere: "Auto Pair Markdown Syntax"), isOn: vaultSetting(\.pairsMarkdown))
                Toggle("Indent Using Tabs", isOn: vaultSetting(\.indentsWithTabs))
                if !vaultSettings.indentsWithTabs {
                    if isPhone {
                        Stepper("Indent Size: \(vaultSettings.tabSize) Spaces", value: vaultSetting(\.tabSize), in: 1...8)
                    } else {
                        Stepper("Tab Indent Size: \(vaultSettings.tabSize)", value: vaultSetting(\.tabSize), in: 1...8)
                    }
                }
                Toggle(name(phone: "Paste Web Pages as Markdown", elsewhere: "Auto Convert HTML on Paste"), isOn: vaultSetting(\.convertsPastedHTML))
            } header: {
                Text("Typing")
            } footer: {
                Text(isPhone ? Self.phoneTypingFooter : Self.typingFooter)
                    .formFooterAlignment()
            }
        } else {
            SettingsNeedAVault(what: "typing settings")
        }
    }
}
