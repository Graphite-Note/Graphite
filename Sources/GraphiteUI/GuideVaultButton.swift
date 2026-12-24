/**
 * File: GuideVaultButton.swift
 * ----------------------------
 * Layer: UI
 * Description: The Guide's buttons that open the Graphite Guide vault at a note, downloading it first if it is not here.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// Opens the Graphite Guide vault at `note` (`Start here` when nil). The vault is an add-on pack: the first press
/// downloads it, showing its progress here, and opens it once it is here; a failed download says why and offers to try
/// again. Only the pressed button shows the download. The vault opens through its `graphite://guide` link, which
/// reaches a window of notes from the Guide's sheet and from the Mac's Guide window alike; `didOpen` then closes the
/// sheet.
struct GuideVaultButton: View {
    let title: String
    let note: String?
    var freshCopy = false
    /// The button spans the width it is offered (the tour's last page lists it with two other choices of that width).
    var fillsWidth = false
    /// Drawn as a row of the vault list, with its icon at the left and the download's size or count under its title,
    /// as the list's Create New Vault and Open Folder as Vault rows are.
    var isListRow = false
    var didOpen: () -> Void = {}
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?
    @Environment(\.openURL) private var openURL
    /// Set by a press while the pack downloads, so the vault opens when it arrives. A failed download forgets it: the next press may
    /// be on another of the Guide's buttons, which opens the vault at its own note.
    @State private var opensWhenDownloaded = false

    private var pack: AddOnPack? { GuideVaultPack.pack(for: .current, on: .current) }
    private var state: AddOnPackState { pack.flatMap { pack in addOns?.state(of: pack) } ?? .notDownloaded }

    var body: some View {
        Group {
            if isListRow { listRow } else { standalone }
        }
        .onChange(of: state) { _, newState in
            guard opensWhenDownloaded, newState.endsDownload else { return }
            opensWhenDownloaded = false
            if newState == .downloaded { open() }
        }
    }

    private var listRow: some View {
        Button(action: press) {
            HStack(spacing: 14) {
                Group {
                    if showsDownload { ProgressView() } else { Image(systemName: "books.vertical").font(.title2) }
                }
                .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(showsDownload ? "Downloading the Guide Vault…" : title).font(.body.weight(.medium))
                    if let rowDetail {
                        Text(rowDetail).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .disabled(isFetching || pack == nil || addOns == nil)
    }

    /// The row's line under its title: the files in so far while it downloads, else the download's size or why it failed.
    private var rowDetail: String? {
        if showsDownload, let progress = pack.flatMap({ pack in addOns?.progress(of: pack) }) {
            return "\(progress.filesReady) of \(progress.fileCount) files"
        }
        return footnote
    }

    private var standalone: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: press) {
                Label {
                    Text(showsDownload ? "Downloading the Guide Vault…" : title)
                } icon: {
                    if showsDownload { ProgressView().controlSize(.small) } else { Image(systemName: "books.vertical") }
                }
                .frame(maxWidth: fillsWidth ? .infinity : nil)
            }
            .disabled(isFetching || pack == nil || addOns == nil)
            if showsDownload, let progress = pack.flatMap({ pack in addOns?.progress(of: pack) }) {
                ProgressView(value: Double(progress.filesReady), total: Double(max(progress.fileCount, 1))) {
                    Text("\(progress.filesReady) of \(progress.fileCount) files")
                        .font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).monospacedDigit()
                }
                .frame(maxWidth: 260)
            }
            if let footnote {
                Text(footnote).font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var isFetching: Bool { state == .downloading || state == .checking }
    /// Only the pressed button says the vault is downloading: the Guide shows two of these buttons, and both
    /// saying so read as two downloads. The other keeps its title, disabled, until the vault is here. The vault list has
    /// one, which says so also when a link or the tour started the download: it was only grey then.
    private var showsDownload: Bool { isFetching && (opensWhenDownloaded || isListRow) }

    private var footnote: String? {
        guard !freshCopy else { return nil }
        return switch state {
        case .notDownloaded: pack.map { pack in "Downloads \(ByteCountFormatter.string(fromByteCount: pack.byteCount, countStyle: .file)) the first time." }
        case .failed(let failure): failure.explanation + " Try again when you are online."
        case .checking, .downloading, .downloaded: nil
        }
    }

    private func press() {
        guard let pack, let addOns else { return }
        if addOns.downloadedFolder(of: pack) != nil { return open() }
        opensWhenDownloaded = true
        addOns.download(pack)
    }

    private func open() {
        guard let link = VaultURI.guideLink(to: note, freshCopy: freshCopy) else { return }
        didOpen()
        openURL.openInThisApplication(link)
    }
}
