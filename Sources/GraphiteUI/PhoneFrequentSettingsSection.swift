/**
 * File: PhoneFrequentSettingsSection.swift
 * ----------------------------------------
 * Layer: UI
 * Description: The settings a phone's owner changes most, at the top of Settings: text size, light or dark, and the
 *              view notes open in, which on a phone is one setting in place of three.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// Text size, light or dark, and the view notes open in, first in a phone's Settings: they were three to five taps and
/// two screens of scrolling away, below the app icons (the iPhone review of 2026-12-01).
struct PhoneFrequentSettingsSection: View {
    /// The note text's size in points; nil while no vault is open, as the size is the vault's.
    let textSize: Int?
    /// Makes the text a step larger (1) or smaller (-1), as Settings › Appearance › Font Size and a pinch do.
    let adjustTextSize: (Int) -> Void
    @Binding var appearanceMode: AppearanceMode
    @Binding var noteOpeningView: NoteViewMode

    var body: some View {
        Section {
            if let textSize { textSizeRow(textSize) }
            AppearanceModePicker(selection: $appearanceMode)
            NoteOpeningViewPicker(selection: $noteOpeningView)
        } footer: {
            // Live Preview and Source are Obsidian's words, which a first-time reader of this row has not met.
            Text(NoteOpeningViewPicker.explanation)
        }
    }

    private func textSizeRow(_ textSize: Int) -> some View {
        Stepper {
            LabeledContent("Text Size", value: "\(textSize)")
        } onIncrement: {
            adjustTextSize(1)
        } onDecrement: {
            adjustTextSize(-1)
        }
        .accessibilityValue("\(textSize) points")
    }
}

/// Light, dark, or following the system: called Appearance, as in the system's own Settings, and apart from the
/// vault's Obsidian theme, which was also called Theme.
struct AppearanceModePicker: View {
    @Binding var selection: AppearanceMode

    var body: some View {
        Picker("Appearance", selection: $selection) {
            ForEach(AppearanceMode.allCases) { mode in Text(mode.phoneTitle).tag(mode) }
        }
        .modifier(SettingsPickerTextSizeStyle())
    }
}

/// The view notes open in: Reading, Live Preview or Source, in place of the default view, the editing mode and the
/// view's memory as three settings. A note switched to another view still opens in the view it was left in.
struct NoteOpeningViewPicker: View {
    @Binding var selection: NoteViewMode

    /// What the three views are, in plain words, for the footer under the picker.
    static let explanation = "Reading shows the finished note. Live Preview shows it as you write, with bold text and lists drawn. "
        + "Source shows the plain text with every Markdown character."

    var body: some View {
        Picker("Notes Open In", selection: $selection) {
            ForEach(NoteViewModeSegment.all) { segment in Text(segment.title).tag(segment.mode) }
        }
        .modifier(SettingsPickerTextSizeStyle())
    }
}

/// A picker's style for the text size: at the accessibility sizes a menu's value under its name was cut short
/// ("Live…review"), so the choices open as a list of their own there, each written out in full.
private struct SettingsPickerTextSizeStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        #if os(iOS)
        if dynamicTypeSize.isAccessibilitySize { content.pickerStyle(.navigationLink) } else { content.pickerStyle(.menu) }
        #else
        content.pickerStyle(.menu)
        #endif
    }
}

/// The same for every picker of a phone's Settings pages that sets no style of its own: at the accessibility sizes Files
/// and Links showed "Mov…Trash" and "Short…sible" (checked at the largest text size, 2026-12-02). The iPad and the Mac
/// keep their menus.
struct PhoneSettingsPagesPickerStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether the pickers open as a list of their own.
    static func listsChoices(isPhone: Bool, dynamicTypeSize: DynamicTypeSize) -> Bool {
        isPhone && dynamicTypeSize.isAccessibilitySize
    }

    func body(content: Content) -> some View {
        #if os(iOS)
        if Self.listsChoices(isPhone: SettingsDevice.current == .phone, dynamicTypeSize: dynamicTypeSize) {
            content.pickerStyle(.navigationLink)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension AppearanceMode {
    /// Apple's words for the three choices, as the system's Settings shows them.
    var phoneTitle: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension WorkspaceModel {
    /// The view a note opens in when none was remembered for it, chosen as one setting: Reading sets Obsidian's
    /// "Default view for new tabs" to reading; Live Preview and Source set it to editing and choose the editing mode.
    /// Both keys stay in the vault's `app.json`, as Obsidian keeps them, or on this device while no vault is open.
    func initialNoteViewBinding(changes: VaultSettingsChanges) -> Binding<NoteViewMode> {
        let defaultView = defaultNoteViewBinding(changes: changes)
        let editingMode = defaultEditingModeBinding(changes: changes)
        return Binding(get: {
            defaultView.wrappedValue == .reading ? .reading : (editingMode.wrappedValue == .livePreview ? .livePreview : .source)
        }, set: { viewMode in
            switch viewMode {
            case .reading:
                defaultView.wrappedValue = .reading
            case .livePreview, .source:
                defaultView.wrappedValue = .editing
                editingMode.wrappedValue = viewMode == .livePreview ? .livePreview : .source
            }
        })
    }
}
