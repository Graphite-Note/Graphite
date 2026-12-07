/**
 * File: VideoDownloadsSettingsSection.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Settings › Files and Links › Videos, for a vault in iCloud: "Keep Videos in iCloud", a setting of the vault,
 *              and "Remove All Video Downloads…", which gives every video's download back to iCloud without deleting it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import SwiftUI
import GraphiteCore

/// The Videos section of Files and Links. Shown only for a vault in iCloud: a vault on this device alone has nothing
/// to download or give back.
struct VideoDownloadsSettingsSection: View {
    let videoDownloads: VideoDownloads
    /// Saves the vault's setting (`WorkspaceModel.setKeepsVideosInICloud`).
    let setKeepsVideosInICloud: @MainActor (Bool) async -> Void
    /// The videos on this device, counted when the section shows and again after a change.
    @State private var downloaded: VideoDownloads.DownloadedVideos?
    @State private var confirmsRemoval = false
    @State private var isRemoving = false

    var body: some View {
        if videoDownloads.vaultIsInICloud {
            Section {
                Toggle("Keep Videos in iCloud", isOn: Binding(get: { videoDownloads.keepsVideosInICloud }, set: { keeps in
                    Task {
                        await setKeepsVideosInICloud(keeps)
                        await countDownloads()
                    }
                }))
                removeAllButton
            } header: {
                Text("Videos")
            } footer: {
                footer
            }
            .task { await countDownloads() }
            .confirmationDialog(removalQuestion, isPresented: $confirmsRemoval, titleVisibility: .visible) {
                Button("Remove Downloads", role: .destructive) { Task { await removeAllDownloads() } }
            } message: {
                Text("The videos stay in the vault and in iCloud, and download again when played. A video that is open now keeps its download.")
            }
        }
    }

    private var removeAllButton: some View {
        Button(role: .destructive) {
            confirmsRemoval = true
        } label: {
            HStack {
                Text("Remove All Video Downloads…")
                Spacer()
                if isRemoving {
                    ProgressView().controlSize(.small)
                } else if let downloaded {
                    Text(summary(of: downloaded)).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isRemoving || downloaded?.locations.isEmpty != false)
    }

    private var footer: some View {
        Text("With Keep Videos in iCloud on, this vault's videos are downloaded only when played or when you choose Download. "
             + "A video downloaded to play is removed from this device again once its note closes; one you downloaded stays. "
             + "Downloads iCloud made by itself are removed when the vault opens. Removing a download never deletes the video: "
             + "it stays in the vault and in iCloud, and downloads again when played. Every device of the vault follows this setting.")
            .formFooterAlignment()
    }

    private var removalQuestion: String {
        guard let downloaded else { return "Remove all video downloads?" }
        let count = downloaded.locations.count
        let size = downloaded.byteCount.formatted(.byteCount(style: .file))
        return "Remove the downloads of \(count) \(count == 1 ? "video" : "videos") (\(size)) from this device?"
    }

    private func summary(of downloaded: VideoDownloads.DownloadedVideos) -> String {
        let count = downloaded.locations.count
        guard count > 0 else { return "None on this device" }
        return "\(count) · \(downloaded.byteCount.formatted(.byteCount(style: .file)))"
    }

    private func removeAllDownloads() async {
        isRemoving = true
        await videoDownloads.removeAllDownloads()
        isRemoving = false
        await countDownloads()
    }

    private func countDownloads() async {
        downloaded = await videoDownloads.downloadedVideos()
    }
}
