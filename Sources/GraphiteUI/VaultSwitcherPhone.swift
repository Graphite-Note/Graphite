/**
 * File: VaultSwitcherPhone.swift
 * ------------------------------
 * Layer: UI
 * Description: What the iPhone says about vaults: the vault's name at the top of the file list as a button that switches
 *              vaults, the one line under a new vault's location saying where it will live and whether it syncs, and the
 *              welcome screen's words on where vaults live.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import Foundation
import SwiftUI

/// The vault's name at the top of the phone's file list, drawn as a button with a chevron so it reads as one: its menu
/// lists every known vault for a one-tap switch and leads to the vault manager, as the vault bar beside a document does.
struct PhoneVaultTitleButton<MenuItems: View>: View {
    /// The open vault's name; nil while no vault is open.
    let vaultName: String?
    @ViewBuilder let menuItems: () -> MenuItems

    var body: some View {
        Menu {
            menuItems()
        } label: {
            HStack(spacing: 5) {
                Text(vaultName ?? "Choose a Vault")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            // A filled capsule, so the name reads as a button rather than a title.
            .background(.fill.tertiary, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // The title keeps its size, as the system's titles and the other bars' buttons do, past the largest standard text
        // size: grown to the first accessibility size it ran under Settings, which covered the start of the vault's name
        // (iPhone review, 2026-12-02).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(vaultName.map { name in "Vault, \(name)" } ?? "Choose a vault")
        .accessibilityHint("Switches to another vault")
        .accessibilityIdentifier("phoneVaultTitleButton")
    }
}

/// Where a vault lives, in words a newcomer reads: one line under the location of a new vault, and the welcome screen's
/// description of vaults.
enum VaultLocationWords {
    /// The one line under a new vault's location: where it will live, and whether it reaches the person's other devices.
    static func newVaultLine(place: NewVaultPlace, deviceName: String) -> String {
        switch place {
        case .applicationICloudDocuments:
            return "In iCloud Drive, which keeps it on your other devices too."
        case .applicationDocuments:
            return "Kept on this \(deviceName) only. To have it on your other devices, choose a folder in iCloud Drive."
        case .pickedFolder(let parentFolder):
            if isInICloudDrive(parentFolder) { return "In iCloud Drive, which keeps it on your other devices too." }
            return "In “\(parentFolder.lastPathComponent)”."
        }
    }

    /// The welcome screen's words on what a vault is and where it lives.
    static func welcomeSummary(deviceName: String) -> String {
        "Your notes are ordinary files in a folder called a vault: on this \(deviceName), or in iCloud Drive to have them on " +
        "your other devices too. An Obsidian vault opens as it is."
    }

    /// Whether a folder is in iCloud Drive, whose folders live under "Mobile Documents" on iOS, iPadOS and macOS.
    static func isInICloudDrive(_ folder: URL) -> Bool {
        folder.standardizedFileURL.pathComponents.contains("Mobile Documents")
    }
}
