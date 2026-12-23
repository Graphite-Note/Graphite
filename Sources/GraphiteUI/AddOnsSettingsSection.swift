/**
 * File: AddOnsSettingsSection.swift
 * ---------------------------------
 * Layer: UI
 * Description: Settings › General › Add-ons: each pack, its size and state, with Download, Open and Delete.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// Settings › General › Add-ons: each pack Graphite can download or that came with it, its size,
/// and whether it is on this device, with Download or Delete. The Graphite Guide vault, once downloaded,
/// also has Open, which opens the reader's copy of it (`openGuideVault`) without going through the Guide. The guide of
/// another device is listed once it is on this one, so it can be deleted.
struct AddOnsSettingsSection: View {
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?
    /// Opens the reader's copy of the Graphite Guide vault of a device and closes Settings.
    let openGuideVault: (GuideDevice) -> Void

    var body: some View {
        if let addOns, !addOns.packs.isEmpty {
            Section {
                ForEach(addOns.packs.filter { pack in Self.lists(pack.id, in: addOns.state(of: pack), on: .current) }) { pack in
                    let guideDevice = GuideVaultPack.device(ofPackCalled: pack.id, on: .current)
                    AddOnPackRow(pack: pack, state: addOns.state(of: pack), library: addOns,
                                 open: guideDevice.map { device in { openGuideVault(device) } })
                }
            } header: {
                Text("Add-ons")
            } footer: {
                Text("Extras that come with Graphite or that it downloads the first time a feature needs them. "
                     + "They are kept on this device, outside your vaults. Deleting one frees its space; it downloads again when needed.")
                    .formFooterAlignment()
            }
            .onAppear { addOns.refresh() }
        }
    }

    /// Whether Settings lists the pack: another device's guide only once it was asked for.
    static func lists(_ packIdentifier: AddOnPack.ID, in state: AddOnPackState, on ownDevice: GuideDevice) -> Bool {
        guard let device = GuideVaultPack.device(ofPackCalled: packIdentifier, on: ownDevice), device != ownDevice else { return true }
        return state != .notDownloaded
    }
}

/// What a pack's row in Settings offers in each state: Download until it is here, a spinner while it comes, then
/// Open (only for a pack that opens, the Graphite Guide vault) and Delete.
enum AddOnPackAction: Hashable {
    case download, waitForDownload, open, delete

    static func actions(for state: AddOnPackState, canOpen: Bool) -> [AddOnPackAction] {
        switch state {
        case .notDownloaded, .failed: [.download]
        case .checking, .downloading: [.waitForDownload]
        case .downloaded: canOpen ? [.open, .delete] : [.delete]
        }
    }
}

/// One pack. A pack with `open` (the Graphite Guide vault) shows Open beside Delete once downloaded, and asks before
/// deleting, saying that the reader's own copy stays.
private struct AddOnPackRow: View {
    let pack: AddOnPack
    let state: AddOnPackState
    let library: AddOnLibrary
    let open: (() -> Void)?
    @State private var asksBeforeDeleting = false

    private var size: String { ByteCountFormatter.string(fromByteCount: pack.byteCount, countStyle: .file) }

    var body: some View {
        LabeledContent {
            HStack(spacing: 12) {
                ForEach(AddOnPackAction.actions(for: state, canOpen: open != nil), id: \.self) { action in
                    switch action {
                    case .download: Button("Download") { library.download(pack) }
                    case .waitForDownload: ProgressView().controlSize(.small)
                    case .open: Button("Open") { open?() }
                    case .delete: Button("Delete", role: .destructive, action: delete)
                    }
                }
            }
            .buttonStyle(.borderless)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Delete the \(pack.title)?", isPresented: $asksBeforeDeleting, titleVisibility: .visible) {
            Button("Delete \(size)", role: .destructive) { library.remove(pack) }
        } message: {
            Text("This frees the download. Your own copy of the guide, in Graphite's folder, stays with everything you wrote in it. "
                 + "The guide downloads again the next time you open it.")
        }
    }

    /// Only the Graphite Guide vault asks first, as the reader may take its copy for the download.
    private func delete() {
        if open != nil { asksBeforeDeleting = true } else { library.remove(pack) }
    }

    private var detail: String {
        switch state {
        case .notDownloaded: "\(size), not downloaded"
        case .checking: size
        case .downloading:
            if let progress = library.progress(of: pack) {
                "Downloading \(size)… \(progress.filesReady) of \(progress.fileCount) files"
            } else {
                "Downloading \(size)…"
            }
        case .downloaded: "\(size) on this device"
        case .failed(let reason): reason.explanation
        }
    }
}
