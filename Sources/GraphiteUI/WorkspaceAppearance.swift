/**
 * File: WorkspaceAppearance.swift
 * -------------------------------
 * Layer: UI
 * Description: The vault's Obsidian appearance settings (fonts, font size and accent), read from and written to
 *              .obsidian/appearance.json, and whether the text size keys are offered.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import GraphiteCore
import SwiftUI

/// The vault's Obsidian appearance settings: fonts, font size and accent, read from and
/// written to `.obsidian/appearance.json` so the vault looks the same in Obsidian.
extension WorkspaceModel {
    /// How long a font size change rests before it is written, so a pinch or a run of ⌘+
    /// presses writes the file once.
    static let appearanceSaveDelay = Duration.milliseconds(600)

    /// The note text size at the default Dynamic Type size: the vault's font size; for a
    /// vault that sets none, the size this device chose before sizes were kept in the vault,
    /// or Obsidian's 16.
    var noteBaseFontSize: Int {
        if let vaultSize = vaultAppearance.baseFontSize { return NoteFontSize.clamped(vaultSize) }
        if let legacySize = preferences.legacyChosenTextSize { return NoteFontSize.clamped(Int(legacySize.rounded())) }
        return NoteFontSize.defaultSize
    }

    /// Shows `appearance`: fonts are resolved again only when a font list changed, and the
    /// vault's accent only when it is another one, so a font size does not redraw all that is drawn in it.
    func applyVaultAppearance(_ appearance: ObsidianAppearance) {
        let fontsChanged = appearance.textFontFamilies != vaultAppearance.textFontFamilies
            || appearance.monospaceFontFamilies != vaultAppearance.monospaceFontFamilies
            || appearance.interfaceFontFamilies != vaultAppearance.interfaceFontFamilies
        if appearance != vaultAppearance {
            vaultAppearance = appearance
            // The plugins' page takes the theme, snippets and appearance settings too.
            communityPlugins.vaultStylesDidChange()
            // Notes take the theme and snippets (`WorkspaceTheme.swift`).
            scheduleThemeRefresh()
        }
        if vaultAccentHex != appearance.accentHex { vaultAccentHex = appearance.accentHex }
        guard fontsChanged else { return }
        resolveNoteTypography()
        activateMissingFonts()
    }

    /// The accent for links, checkboxes, selection and controls, like Obsidian's accent color:
    /// the accent chosen on this device, else the vault's Obsidian accent, else Graphite's
    /// default, which is Obsidian's default purple. A choice made on this device wins, because
    /// it was made in Graphite on purpose; the vault's accent is never written over by it.
    var accentHex: String { preferences.chosenAccentHex ?? vaultAccentHex ?? GraphiteTheme.defaultAccentHex }

    /// The accent as drawn: the chosen color, lightened in dark appearance to stay readable.
    var accentColor: Color { GraphitePreferences.accentColor(forHex: accentHex) }

    /// The accent exactly as chosen, for the color picker.
    var accentColorAsChosen: Color { Color(graphiteHex: accentHex) ?? Color(graphiteHex: GraphiteTheme.defaultAccentHex) ?? .blue }

    /// Resolves the vault's font lists to installed families. Only an actual change is
    /// published, so open notes restyle only when a font they draw with changed.
    func resolveNoteTypography() {
        let resolved = NoteTypography(appearance: vaultAppearance, theme: noteTheme)
        if resolved != noteTypography { noteTypography = resolved }
    }

    /// Fonts installed through Settings › General › Fonts are not listed until asked for by
    /// name; a vault naming one asks for it once, then resolves its fonts again.
    private func activateMissingFonts() {
        let lists = [vaultAppearance.textFontFamilies, vaultAppearance.monospaceFontFamilies, vaultAppearance.interfaceFontFamilies]
        let missingFamilies = Array(Set(lists.flatMap { list in list.missingFamilies { name in InstalledFontFamilies.family(named: name) } }))
        guard !missingFamilies.isEmpty else { return }
        InstalledFontFamilies.requestInstalledFonts(named: missingFamilies) { [weak self] becameAvailable in
            if becameAvailable { self?.resolveNoteTypography() }
        }
    }

    /// Reads `appearance.json` again, after Obsidian or another device changed it.
    func reloadVaultAppearance() async {
        guard let store else { return }
        // A change made here and not written yet is written first, so it is not lost to the
        // file's older value.
        if pendingAppearanceSave != nil { await saveVaultAppearanceNow() }
        guard self.store === store else { return }
        do {
            let appearance = try await store.appearance()
            guard self.store === store else { return }
            // Changed here while the file was read (⌘+ pressed again just after a save): what was read has not got that
            // change, and showing it would undo it. Only the change is written over what Obsidian wrote.
            if pendingAppearanceSave != nil || appearanceBeforeUnsavedChanges != nil {
                // One that could not be saved before, as without a connection, is tried once more now that the file reads.
                let wasRefusedBefore = pendingAppearanceSave == nil
                await saveVaultAppearanceNow()
                guard self.store === store else { return }
                if wasRefusedBefore, pendingAppearanceSave == nil { appearanceBeforeUnsavedChanges = nil }
                await reloadVaultAppearance()
                return
            }
            applyVaultAppearance(appearance)
            reportSettingsProblem(.appearance, message: nil)
        } catch {
            guard self.store === store else { return }
            reportSettingsProblem(.appearance, message: "Graphite could not read the Obsidian appearance settings in this vault. " + error.localizedDescription)
        }
    }

    /// Applies `change` at once and writes it to `appearance.json` once changes come to rest.
    func updateVaultAppearance(_ change: (inout ObsidianAppearance) -> Void) {
        guard store != nil else { return }
        var appearance = vaultAppearance
        change(&appearance)
        guard appearance != vaultAppearance else { return }
        if appearanceBeforeUnsavedChanges == nil { appearanceBeforeUnsavedChanges = vaultAppearance }
        applyVaultAppearance(appearance)
        pendingAppearanceSave?.cancel()
        pendingAppearanceSave = Task { [weak self] in
            do { try await Task.sleep(for: Self.appearanceSaveDelay) } catch { return }
            await self?.saveVaultAppearanceNow()
        }
    }

    /// Writes the appearance settings changed here, if any are waiting.
    func saveVaultAppearanceNow() async {
        guard pendingAppearanceSave != nil || appearanceBeforeUnsavedChanges != nil else { return }
        pendingAppearanceSave?.cancel()
        pendingAppearanceSave = nil
        guard let store else { return }
        let appearanceBeforeChanges = appearanceBeforeUnsavedChanges
        appearanceBeforeUnsavedChanges = nil
        let savedAppearance = vaultAppearance
        do {
            // Only the keys changed here are written over what the file holds. It may not have been read yet, as while
            // iCloud downloads it: what is shown until then are Obsidian's defaults, not the vault's theme and fonts.
            try await store.saveAppearance(savedAppearance, changedFrom: appearanceBeforeChanges ?? savedAppearance)
            // Plugins read the saved file through `vault.getConfig`.
            communityPlugins.vaultStylesDidChange()
            // The file was read while this waited to be written, so what is shown lacks the change.
            if self.store === store, pendingAppearanceSave == nil, vaultAppearance != savedAppearance { await reloadVaultAppearance() }
        } catch {
            // Written with the next change, or once the file can be read again.
            if self.store === store, let appearanceBeforeChanges { appearanceBeforeUnsavedChanges = appearanceBeforeChanges }
            errorMessage = "Graphite could not save the appearance settings to this vault. " + error.localizedDescription
        }
    }

    // MARK: Font size

    /// Sets the vault's font size, kept within the sizes Graphite draws.
    func setNoteBaseFontSize(_ size: Int) {
        let clampedSize = NoteFontSize.clamped(size)
        guard clampedSize != noteBaseFontSize || vaultAppearance.baseFontSize == nil else { return }
        updateVaultAppearance { appearance in appearance.baseFontSize = clampedSize }
    }

    /// Makes notes one size larger or smaller, as ⌘+ and ⌘– do.
    func adjustNoteBaseFontSize(bySteps steps: Int) {
        setNoteBaseFontSize(noteBaseFontSize + steps)
    }

    /// Obsidian's reset: back to 16.
    func resetNoteBaseFontSize() {
        setNoteBaseFontSize(NoteFontSize.defaultSize)
    }

    /// Whether quick adjustment is on and a vault is open, so pinching and ⌘+, ⌘– and ⌘0
    /// change the font size.
    var adjustsNoteFontSizeQuickly: Bool { store != nil && vaultAppearance.adjustsFontSizeQuickly }
    /// Whether ⌘+, ⌘– and ⌘0 change the notes' text size: always on the Mac, where they are the only way (no pinch or
    /// Control-scroll, 2026-12-12); with Quick Font Size Adjustment on an iPad's keyboard.
    var offersTextSizeKeys: Bool {
        #if os(macOS)
        store != nil
        #else
        adjustsNoteFontSizeQuickly
        #endif
    }
}
