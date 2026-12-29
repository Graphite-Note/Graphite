/**
 * File: WorkspaceAppearance.swift
 * -------------------------------
 * Layer: UI
 * Description: The window's connection to its vault's appearance, and the accent the window is drawn in.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import GraphiteCore
import SwiftUI

extension WorkspaceModel {
    /// The open vault's appearance. The workspace, which holds it, is held weakly.
    func makeAppearance() -> VaultAppearance {
        VaultAppearance(preferences: preferences, connections: VaultAppearance.Connections(
            store: { [weak self] in self?.store },
            folderAccess: { [weak self] in self?.folderAccess },
            plugins: { [weak self] in self?.communityPlugins },
            accentHex: { [weak self] in self?.accentHex ?? GraphiteTheme.defaultAccentHex },
            readingEnded: { [weak self] problem in self?.reportSettingsProblem(.appearance, message: problem) },
            savingFailed: { [weak self] message in self?.errorMessage = message }))
    }

    /// The accent for links, checkboxes, selection and controls, like Obsidian's accent color:
    /// the accent chosen on this device, else the vault's Obsidian accent, else Graphite's
    /// default, which is Obsidian's default purple. A choice made on this device wins, because
    /// it was made in Graphite on purpose; the vault's accent is never written over by it.
    var accentHex: String { preferences.chosenAccentHex ?? appearance.vaultAccentHex ?? GraphiteTheme.defaultAccentHex }

    /// The accent as drawn: the chosen color, lightened in dark appearance to stay readable.
    var accentColor: Color { GraphitePreferences.accentColor(forHex: accentHex) }

    /// The accent exactly as chosen, for the color picker.
    var accentColorAsChosen: Color { Color(graphiteHex: accentHex) ?? Color(graphiteHex: GraphiteTheme.defaultAccentHex) ?? .blue }
}
