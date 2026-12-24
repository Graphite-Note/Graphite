/**
 * File: MissingEmbedLabel.swift
 * -----------------------------
 * Layer: UI
 * Description: What a note shows in place of an embed whose file is not found: that the vault is still being read, or that
 *              no file of the vault has the name.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 23/12/2026
 */

import SwiftUI

extension EnvironmentValues {
    /// Whether the vault's files are not all known yet, so an embed not found may still be found.
    @Entry var isReadingVault = false
}

/// The place of an embed not found. The first time a vault is opened its notes show before its files are known: the gallery
/// on the Graphite Guide's first page said "is not in this vault yet" for the seconds until the vault had been read.
struct MissingEmbedLabel: View {
    let target: String
    @Environment(\.isReadingVault) private var isReadingVault

    var body: some View {
        Group {
            if isReadingVault {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Still reading the vault…")
                }
                .accessibilityElement(children: .combine)
            } else {
                Label("“\(target)” is not in this vault yet.", systemImage: "questionmark.square.dashed")
            }
        }
        .font(.callout).foregroundStyle(.secondary)
    }
}
