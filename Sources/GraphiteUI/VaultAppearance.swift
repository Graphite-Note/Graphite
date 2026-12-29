/**
 * File: VaultAppearance.swift
 * ---------------------------
 * Layer: UI
 * Description: The vault's Obsidian appearance settings: its fonts, font size and accent, shown, changed and saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// One window's look of its open vault, read from and written to `.obsidian/appearance.json` so the vault looks the same in
/// Obsidian. A change made here shows at once and is written once changes come to rest.
@MainActor @Observable
final class VaultAppearance {
    /// How long a font size change rests before it is written, so a pinch or a run of ⌘+
    /// presses writes the file once.
    static let saveDelay = Duration.milliseconds(600)

    /// What the appearance needs of its window, asked for when it is needed.
    struct Connections {
        let store: @MainActor () -> VaultStore?
        /// What keeps the vault's folder writable, held while the file is written: the window may close meanwhile.
        let folderAccess: @MainActor () -> FolderAccess?
        let plugins: @MainActor () -> CommunityPluginHost?
        /// The accent drawn in, which a theme takes.
        let accentHex: @MainActor () -> String
        /// Told each time the file was read, with why when it could not be.
        let readingEnded: @MainActor (_ problem: String?) -> Void
        let savingFailed: @MainActor (_ message: String) -> Void
    }

    /// The settings as shown, with changes made here that are not written yet.
    private(set) var settings = ObsidianAppearance()
    /// The vault's Obsidian accent (`accentColor` in `appearance.json`). Each window has its own: another can show another vault.
    var vaultAccentHex: String?
    /// The fonts `settings` names, resolved once per change.
    private(set) var typography = NoteTypography.standard
    @ObservationIgnored private(set) lazy var theme = VaultTheme(
        preferences: preferences,
        source: VaultTheme.Source(store: connections.store, settings: { [weak self] in self?.settings ?? ObsidianAppearance() },
                                  accentHex: connections.accentHex, plugins: connections.plugins),
        // The theme's fonts apply where `appearance.json` names none.
        styleDidChange: { [weak self] in self?.resolveTypography() })

    @ObservationIgnored private let preferences: GraphitePreferences
    @ObservationIgnored private let connections: Connections
    /// The pending write of a font size or font changed here, which waits for a pinch or
    /// the slider to come to rest. A test puts one of its own in its place, to act while a vault switch waits for it.
    @ObservationIgnored var pendingSave: Task<Void, Never>?
    /// The settings as they were before the changes not written yet: only what differs from them is written.
    @ObservationIgnored private var settingsBeforeUnsavedChanges: ObsidianAppearance?

    init(preferences: GraphitePreferences, connections: Connections) {
        self.preferences = preferences
        self.connections = connections
    }

    // MARK: Showing

    /// Shows `newSettings`: fonts are resolved again only when a font list changed, and the
    /// vault's accent only when it is another one, so a font size does not redraw all that is drawn in it.
    func show(_ newSettings: ObsidianAppearance) {
        let fontsChanged = Self.fontLists(of: newSettings) != Self.fontLists(of: settings)
        if newSettings != settings {
            settings = newSettings
            // The plugins' page takes the theme, snippets and appearance settings too.
            connections.plugins()?.vaultStylesDidChange()
            theme.scheduleRefresh()
        }
        if vaultAccentHex != newSettings.accentHex { vaultAccentHex = newSettings.accentHex }
        guard fontsChanged else { return }
        resolveTypography()
        activateMissingFonts()
    }

    private static func fontLists(of settings: ObsidianAppearance) -> [FontFamilyList] {
        [settings.textFontFamilies, settings.monospaceFontFamilies, settings.interfaceFontFamilies]
    }

    /// Resolves the vault's font lists to installed families. Only an actual change is
    /// published, so open notes restyle only when a font they draw with changed.
    private func resolveTypography() {
        let resolved = NoteTypography(appearance: settings, theme: theme.style)
        if resolved != typography { typography = resolved }
    }

    /// Fonts installed through Settings › General › Fonts are not listed until asked for by
    /// name; a vault naming one asks for it once, then resolves its fonts again.
    private func activateMissingFonts() {
        let missingFamilies = Array(Set(Self.fontLists(of: settings).flatMap { list in
            list.missingFamilies { name in InstalledFontFamilies.family(named: name) }
        }))
        guard !missingFamilies.isEmpty else { return }
        InstalledFontFamilies.requestInstalledFonts(named: missingFamilies) { [weak self] becameAvailable in
            if becameAvailable { self?.resolveTypography() }
        }
    }

    // MARK: Reading and saving

    /// Reads `appearance.json` again, after Obsidian or another device changed it.
    func reload() async {
        guard let store = connections.store() else { return }
        // A change made here and not written yet is written first, so it is not lost to the
        // file's older value.
        if pendingSave != nil { await saveNow() }
        guard connections.store() === store else { return }
        do {
            let settingsInFile = try await store.appearance()
            guard connections.store() === store else { return }
            // Changed here while the file was read (⌘+ pressed again just after a save): what was read has not got that
            // change, and showing it would undo it. Only the change is written over what Obsidian wrote.
            if hasUnsavedChanges {
                await saveChangesMadeWhileReading(store)
                return
            }
            show(settingsInFile)
            connections.readingEnded(nil)
        } catch {
            guard connections.store() === store else { return }
            connections.readingEnded("Graphite could not read the Obsidian appearance settings in this vault. " + error.localizedDescription)
        }
    }

    private var hasUnsavedChanges: Bool { pendingSave != nil || settingsBeforeUnsavedChanges != nil }

    /// Writes the changes, then reads the file they are now in.
    private func saveChangesMadeWhileReading(_ store: VaultStore) async {
        // One that could not be saved before, as without a connection, is tried once more now that the file reads.
        let wasRefusedBefore = pendingSave == nil
        await saveNow()
        guard connections.store() === store else { return }
        if wasRefusedBefore, pendingSave == nil { settingsBeforeUnsavedChanges = nil }
        await reload()
    }

    /// Applies `change` at once and writes it to `appearance.json` once changes come to rest.
    func update(_ change: (inout ObsidianAppearance) -> Void) {
        guard connections.store() != nil else { return }
        var changedSettings = settings
        change(&changedSettings)
        guard changedSettings != settings else { return }
        if settingsBeforeUnsavedChanges == nil { settingsBeforeUnsavedChanges = settings }
        show(changedSettings)
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: Self.saveDelay) } catch { return }
            await self?.saveNow()
        }
    }

    /// Writes the settings changed here, if any are waiting.
    func saveNow() async {
        guard hasUnsavedChanges else { return }
        pendingSave?.cancel()
        pendingSave = nil
        guard let store = connections.store() else { return }
        let folderAccess = connections.folderAccess()
        defer { withExtendedLifetime(folderAccess) {} }
        let settingsBeforeChanges = settingsBeforeUnsavedChanges
        settingsBeforeUnsavedChanges = nil
        let savedSettings = settings
        do {
            // Only the keys changed here are written over what the file holds. It may not have been read yet, as while
            // iCloud downloads it: what is shown until then are Obsidian's defaults, not the vault's theme and fonts.
            try await store.saveAppearance(savedSettings, changedFrom: settingsBeforeChanges ?? savedSettings)
            // Plugins read the saved file through `vault.getConfig`.
            connections.plugins()?.vaultStylesDidChange()
            // The file was read while this waited to be written, so what is shown lacks the change.
            if connections.store() === store, pendingSave == nil, settings != savedSettings { await reload() }
        } catch {
            // Written with the next change, or once the file can be read again.
            if connections.store() === store, let settingsBeforeChanges { settingsBeforeUnsavedChanges = settingsBeforeChanges }
            connections.savingFailed("Graphite could not save the appearance settings to this vault. " + error.localizedDescription)
        }
    }

    /// Another vault opens: a text size changed as this one was left would be written into the next one.
    func forgetUnsavedChanges() {
        pendingSave?.cancel()
        pendingSave = nil
        settingsBeforeUnsavedChanges = nil
    }

    // MARK: Font size

    /// The note text size at the default Dynamic Type size: the vault's font size; for a
    /// vault that sets none, the size this device chose before sizes were kept in the vault,
    /// or Obsidian's 16.
    var baseFontSize: Int {
        if let vaultSize = settings.baseFontSize { return NoteFontSize.clamped(vaultSize) }
        if let legacySize = preferences.legacyChosenTextSize { return NoteFontSize.clamped(Int(legacySize.rounded())) }
        return NoteFontSize.defaultSize
    }

    /// Sets the vault's font size, kept within the sizes Graphite draws.
    func setBaseFontSize(_ size: Int) {
        let clampedSize = NoteFontSize.clamped(size)
        guard clampedSize != baseFontSize || settings.baseFontSize == nil else { return }
        update { settings in settings.baseFontSize = clampedSize }
    }

    /// Makes notes one size larger or smaller, as ⌘+ and ⌘– do.
    func adjustBaseFontSize(bySteps steps: Int) {
        setBaseFontSize(baseFontSize + steps)
    }

    /// Obsidian's reset: back to 16.
    func resetBaseFontSize() {
        setBaseFontSize(NoteFontSize.defaultSize)
    }

    /// Whether quick adjustment is on and a vault is open, so pinching and ⌘+, ⌘– and ⌘0
    /// change the font size.
    var adjustsFontSizeQuickly: Bool { connections.store() != nil && settings.adjustsFontSizeQuickly }

    /// Whether ⌘+, ⌘– and ⌘0 change the notes' text size: always on the Mac, where they are the only way (no pinch or
    /// Control-scroll, 2026-12-12); with Quick Font Size Adjustment on an iPad's keyboard.
    var offersTextSizeKeys: Bool {
        #if os(macOS)
        connections.store() != nil
        #else
        adjustsFontSizeQuickly
        #endif
    }
}
