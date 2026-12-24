/**
 * File: PhoneFrequentSettingsSection.swift
 * ----------------------------------------
 * Layer: UI
 * Description: The settings a phone's owner changes most, at the top of Settings: the notes' text size, a step
 *              from the system's text size, the view notes open in, which on a phone is one setting in place of
 *              three, and the note a vault opens on. Light and dark follow the system.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// Text size and the view notes open in, first in a phone's Settings: they were three to five taps and two screens of
/// scrolling away, below the app icons (the iPhone review of 2026-12-01). The phone has no Appearance of its own: its
/// light and dark are the system's (decided 2026-12-03, as Apple's guidelines ask, `AppearanceMode.windowColorScheme`).
struct PhoneFrequentSettingsSection: View {
    /// The vault's note text size in points; nil while no vault is open, as the size is the vault's.
    let textSize: Int?
    /// Stores a size in points, as Settings › Appearance › Font Size does.
    let setTextSize: (Int) -> Void
    @Binding var noteOpeningView: NoteViewMode
    /// The vault's opening note; nil while no vault is open, as each vault has its own.
    let openingNote: OpeningNoteSetting?

    var body: some View {
        Section {
            if let textSize { NoteTextSizePicker(fontSize: textSize, setFontSize: setTextSize) }
            NoteOpeningViewPicker(selection: $noteOpeningView)
            if let openingNote { OpeningNoteRow(setting: openingNote) }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if textSize != nil {
                    Text("Notes follow the text size set in the iPhone's Settings › Display & Brightness › Text Size. Choose Smaller or Larger to "
                         + "make them a step smaller or larger than that.")
                }
                // Live Preview and Source are Obsidian's words, which a first-time reader of this row has not met.
                Text(NoteOpeningViewPicker.explanation)
                if openingNote != nil { Text(OpeningNoteSetting.explanation) }
            }
            .formFooterAlignment()
        }
    }
}

/// The notes' text size on a phone, as a step from the system's text size, which notes already follow
/// (`GraphitePreferences.noteTextSize`): the size in points the row showed ("Text Size 16") said nothing of the system's
/// own setting, which Apple's guidelines ask apps to respect (the review of 2026-12-03). The step is stored as the
/// vault's font size, which Obsidian shares, so a size chosen elsewhere shows as the nearest step and is rewritten only
/// when a step is chosen here.
struct NoteTextSizePicker: View {
    let fontSize: Int
    let setFontSize: (Int) -> Void

    var body: some View {
        Picker("Text Size", selection: Binding(get: { NoteTextSizeStep(nearestTo: fontSize) }, set: { step in setFontSize(step.fontSize) })) {
            ForEach(NoteTextSizeStep.allCases) { step in Text(step.title).tag(step) }
        }
        .modifier(SettingsPickerTextSizeStyle())
    }
}

/// The steps of a phone's note text size, around Obsidian's default of 16 points, which is the size at the system's
/// default text size; each is scaled with the system's size as body text is.
enum NoteTextSizeStep: CaseIterable, Identifiable {
    case smaller, standard, larger

    var id: Self { self }

    var title: String {
        switch self {
        case .smaller: "Smaller"
        case .standard: "Default"
        case .larger: "Larger"
        }
    }

    /// The vault's font size the step stores.
    var fontSize: Int {
        switch self {
        case .smaller: NoteFontSize.defaultSize - 2
        case .standard: NoteFontSize.defaultSize
        case .larger: NoteFontSize.defaultSize + 2
        }
    }

    /// The step nearest a size stored before, or chosen in Obsidian or on another device; halfway between two, the one
    /// nearer the default.
    init(nearestTo fontSize: Int) {
        self = Self.allCases.min { first, second in
            let firstDistance = abs(first.fontSize - fontSize), secondDistance = abs(second.fontSize - fontSize)
            if firstDistance != secondDistance { return firstDistance < secondDistance }
            return abs(first.fontSize - NoteFontSize.defaultSize) < abs(second.fontSize - NoteFontSize.defaultSize)
        } ?? .standard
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

/// The opening note as the setting's row and its list of notes read and write it.
struct OpeningNoteSetting {
    /// The opening note chosen; nil opens the vault on the note opened last.
    let openingNote: VaultPath?
    /// Whether the note is still in the vault. One that is not is passed over for the last note, and the row says so.
    let isInVault: Bool
    let displayName: (VaultPath) -> String
    /// The notes a query finds, the best first.
    let search: (String) async throws -> [VaultPath]
    let choose: (VaultPath?) -> Void
    let reportError: (any Error) -> Void

    static let lastNoteTitle = "Last Opened Note"
    static let explanation = "Graphite opens where you left it. With no note left open, it shows the opening note."

    /// What the row shows for the setting.
    var valueText: String {
        guard let openingNote else { return Self.lastNoteTitle }
        return isInVault ? displayName(openingNote) : "Not Found"
    }
}

/// The opening note's row: its name, and a tap for the vault's notes to choose one from.
struct OpeningNoteRow: View {
    let setting: OpeningNoteSetting
    @State private var isChoosing = false

    var body: some View {
        Button { isChoosing = true } label: {
            LabeledContent {
                Text(setting.valueText).foregroundStyle(GraphiteChrome.explanatoryText).lineLimit(1)
            } label: {
                Text("Opening Note").foregroundStyle(Color.primary)
            }
        }
        .sheet(isPresented: $isChoosing) {
            NoteLinkPicker(search: setting.search, displayName: setting.displayName, choose: { path in setting.choose(path) }, reportError: setting.reportError,
                           title: "Opening Note",
                           otherChoice: NoteLinkPicker.OtherChoice(title: OpeningNoteSetting.lastNoteTitle, isChosen: setting.openingNote == nil,
                                                                   choose: { setting.choose(nil) }),
                           chosenPath: setting.openingNote)
        }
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

extension WorkspaceModel {
    /// The opening note as Settings shows it; nil while no vault is open.
    var openingNoteSetting: OpeningNoteSetting? {
        guard store != nil else { return nil }
        let openingNote = self.openingNote
        return OpeningNoteSetting(openingNote: openingNote, isInVault: openingNote.map(fileExistsInVault) ?? false,
                                  displayName: { [preferences] path in preferences.displayName(for: path) },
                                  search: { [weak self] query in try await self?.notesToLink(matching: query, from: nil) ?? [] },
                                  choose: { [weak self] path in self?.openingNote = path },
                                  reportError: { [weak self] error in self?.errorMessage.report(error) })
    }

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
