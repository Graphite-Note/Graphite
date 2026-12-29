/**
 * File: FontSettings.swift
 * ------------------------
 * Layer: UI
 * Description: Settings > Appearance > Font: Obsidian's font settings, stored in the vault's appearance.json, and the pages that choose a font family.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.10
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// One of Obsidian's three font settings in Settings › Appearance › Font.
enum VaultFontRole: String, CaseIterable, Identifiable {
    case interface, text, monospace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .interface: "Interface Font"
        case .text: "Text Font"
        case .monospace: "Monospace Font"
        }
    }

    /// What the font is used for, as Obsidian's descriptions say it, for Graphite.
    var summary: String {
        switch self {
        case .interface: "File list, outline, tab titles, search results and backlinks."
        case .text: "Notes when editing and reading."
        case .monospace: "Code blocks, inline code and properties shown as source."
        }
    }

    /// Where the setting lives in `appearance.json`.
    var keyPath: WritableKeyPath<ObsidianAppearance, FontFamilyList> {
        switch self {
        case .interface: \.interfaceFontFamilies
        case .text: \.textFontFamilies
        case .monospace: \.monospaceFontFamilies
        }
    }

    /// The font Graphite uses when none is chosen.
    var defaultFamily: ResolvedFontFamily {
        self == .monospace ? .system(.monospaced) : .system(.standard)
    }

    func resolvedFamily(in typography: NoteTypography) -> ResolvedFontFamily {
        switch self {
        case .interface: typography.interfaceFamily
        case .text: typography.textFamily
        case .monospace: typography.monospaceFamily
        }
    }
}

/// Settings › Appearance › Font: Obsidian's five font settings, stored in the vault's
/// `.obsidian/appearance.json` so Obsidian and Graphite show the vault alike.
struct FontSettingsSection: View {
    @Bindable var workspace: WorkspaceModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The size under the slider while it is dragged; written when the drag ends.
    @State private var draggedFontSize: Double?
    /// Whether a finger is on the slider. A step by VoiceOver or the keyboard moves it without
    /// the editing callbacks, so it is saved as it is made.
    @State private var isDraggingSlider = false

    private var shownFontSize: Int { draggedFontSize.map { size in Int(size.rounded()) } ?? workspace.appearance.baseFontSize }

    var body: some View {
        Section {
            ForEach(VaultFontRole.allCases) { role in
                NavigationLink {
                    FontFamilyPickerPage(workspace: workspace, role: role)
                } label: {
                    LabeledContent {
                        Text(fontName(for: role))
                    } label: {
                        Text(role.title)
                        Text(role.summary)
                    }
                }
            }
            fontSizeRow
            // The Mac has no pinch to turn on or off: its keys always change the size, and the footer says so.
            if SettingsDevice.current != .mac {
                Toggle(isOn: Binding(get: { workspace.appearance.settings.adjustsFontSizeQuickly }, set: { isOn in
                    workspace.appearance.update { appearance in appearance.adjustsFontSizeQuickly = isOn }
                })) {
                    Text("Quick Font Size Adjustment")
                    Text(SettingsDevice.current.quickFontSizeAdjustmentSummary)
                }
            }
            preview
        } header: {
            Text("Font")
        } footer: {
            SettingsExplanation(SettingsDevice.current == .mac ? SettingsDevice.mac.quickFontSizeAdjustmentSummary
                                    : "Notes also grow and shrink with the system text size.",
                                detail: (SettingsDevice.current == .mac ? "Notes also grow and shrink with the system text size. " : "")
                                    + "Buttons, menus, alerts and Settings keep the system font, so controls stay familiar and legible. "
                                    + SettingsDevice.current.text(onPhone: SettingsDevice.sharedWithObsidian,
                                                                  elsewhere: "Shared with Obsidian through this vault's .obsidian/appearance.json."))
        }
    }

    /// The chosen family's name, or Default; a vault naming only fonts this device lacks says so.
    private func fontName(for role: VaultFontRole) -> String {
        if workspace.appearance.settings[keyPath: role.keyPath].isEmpty { return "Default" }
        if isDefaultBecauseMissing(role) { return "Default (Not Installed)" }
        return role.resolvedFamily(in: workspace.appearance.typography).displayName
    }

    /// Whether the vault names fonts for this role and none of them is installed here.
    private func isDefaultBecauseMissing(_ role: VaultFontRole) -> Bool {
        let list = workspace.appearance.settings[keyPath: role.keyPath]
        return !list.isEmpty && list.firstAvailableFamily { name in InstalledFontFamilies.family(named: name) } == nil
    }

    private var fontSizeRow: some View {
        LabeledContent {
            HStack(spacing: 12) {
                Slider(value: Binding(get: { draggedFontSize ?? Double(workspace.appearance.baseFontSize) }, set: { size in
                    if isDraggingSlider { draggedFontSize = size } else { workspace.appearance.setBaseFontSize(Int(size.rounded())) }
                }), in: Double(NoteFontSize.adjustableRange.lowerBound)...Double(NoteFontSize.adjustableRange.upperBound), step: 1) { isEditing in
                    isDraggingSlider = isEditing
                    guard !isEditing, let draggedFontSize else { return }
                    workspace.appearance.setBaseFontSize(Int(draggedFontSize.rounded()))
                    self.draggedFontSize = nil
                }
                .frame(maxWidth: 240)
                .accessibilityLabel("Font Size")
                .accessibilityValue("\(shownFontSize) points")
                // A step by VoiceOver is one point, as ⌘+ is, and is saved as it is made.
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: workspace.appearance.adjustBaseFontSize(bySteps: 1)
                    case .decrement: workspace.appearance.adjustBaseFontSize(bySteps: -1)
                    @unknown default: break
                    }
                }
                Text("\(shownFontSize)").monospacedDigit().foregroundStyle(.secondary)
                    .frame(minWidth: 24, alignment: .trailing)
                    .accessibilityHidden(true)
                Button("Restore Default Font Size", systemImage: "arrow.counterclockwise") { workspace.appearance.resetBaseFontSize() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
                    .disabled(shownFontSize == NoteFontSize.defaultSize)
                    .help("Restore the default size, 16")
            }
        } label: {
            Text("Font Size")
            Text("\(NoteFontSize.defaultSize) by default.")
        }
    }

    /// A line in the note's text font at the note's size, as notes will show it.
    private var preview: some View {
        let typography = workspace.appearance.typography
        let size = GraphitePreferences.noteTextSize(Double(shownFontSize), for: dynamicTypeSize)
        return VStack(alignment: .leading, spacing: 6) {
            Text("The quick brown fox jumps over the lazy dog.")
                .font(typography.textSwiftUIFont(size: size))
            Text("let answer = 42")
                .font(typography.monospaceSwiftUIFont(size: size * 0.9))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview in \(typography.textFamily.displayName) and \(typography.monospaceFamily.displayName)")
    }
}

/// The installed font families, each in its own face, with Default first: Obsidian's font
/// list, choosing one family. Fonts another app installed through the system Settings app
/// (General › Fonts) are added with the system's font picker, which is the way apps reach them.
struct FontFamilyPickerPage: View {
    @Bindable var workspace: WorkspaceModel
    let role: VaultFontRole
    @State private var searchText = ""
    @State private var families: [String] = []
    @State private var showsSystemFontPicker = false

    private var chosenFamily: ResolvedFontFamily { role.resolvedFamily(in: workspace.appearance.typography) }
    private var isDefaultChosen: Bool { workspace.appearance.settings[keyPath: role.keyPath].isEmpty }

    private var shownFamilies: [String] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return families }
        return families.filter { family in family.containsSearchText(query) }
    }

    var body: some View {
        List {
            if searchText.isEmpty {
                Section {
                    choiceRow(title: "Default", detail: role.defaultFamily.displayName, font: NoteTypography.swiftUIFont(role.defaultFamily, size: 17),
                              isChosen: isDefaultChosen) {
                        choose(FontFamilyList())
                    }
                } footer: {
                    Group {
                        if isDefaultChosen {
                            Text("No custom font is applied right now. Choose one below.")
                        } else if !missingFamilies.isEmpty {
                            Text("This vault also names \(missingFamilies.formatted(.list(type: .and))), not installed on this device.")
                        }
                    }
                    .formFooterAlignment()
                }
            }
            Section("Installed Fonts") {
                ForEach(shownFamilies, id: \.self) { family in
                    choiceRow(title: family, detail: nil, font: .custom(family, size: 17, relativeTo: .body),
                              isChosen: !isDefaultChosen && chosenFamily == .installed(family)) {
                        choose(FontFamilyList(families: [family]))
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search Fonts")
        .navigationTitle(role.title)
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) {
                Button("Choose an Installed Font…") { showsSystemFontPicker = true }
                    .help("Choose a font that another app installed through the system Settings app, under General › Fonts")
            }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showsSystemFontPicker) {
            SystemFontPicker { family in
                showsSystemFontPicker = false
                guard let family else { return }
                InstalledFontFamilies.refresh()
                families = InstalledFontFamilies.all
                choose(FontFamilyList(families: [family]))
            }
            .ignoresSafeArea()
        }
        #endif
        .task { families = InstalledFontFamilies.all }
    }

    private var missingFamilies: [String] {
        workspace.appearance.settings[keyPath: role.keyPath].missingFamilies { name in InstalledFontFamilies.family(named: name) }
    }

    private func choose(_ list: FontFamilyList) {
        workspace.appearance.update { appearance in appearance[keyPath: role.keyPath] = list }
    }

    /// A family's name in its own face; VoiceOver reads the name and whether it is chosen.
    private func choiceRow(title: String, detail: String?, font: Font, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(font).foregroundStyle(Color.primary)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
            }
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(detail.map { detail in "\(title), \(detail)" } ?? title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

#if os(iOS)
/// The system's font picker, which lists fonts other apps installed through Settings ›
/// General › Fonts and makes the chosen one available to Graphite. Calls `finish` with the
/// chosen family, or nil when cancelled.
private struct SystemFontPicker: UIViewControllerRepresentable {
    let finish: (String?) -> Void

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let configuration = UIFontPickerViewController.Configuration()
        configuration.includeFaces = false
        let picker = UIFontPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIFontPickerViewController, context: Context) {
        context.coordinator.finish = finish
    }

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        var finish: (String?) -> Void

        init(finish: @escaping (String?) -> Void) { self.finish = finish }

        func fontPickerViewControllerDidPickFont(_ picker: UIFontPickerViewController) {
            let family = picker.selectedFontDescriptor?.object(forKey: .family) as? String
            finish(family)
        }

        func fontPickerViewControllerDidCancel(_ picker: UIFontPickerViewController) {
            finish(nil)
        }
    }
}
#endif
