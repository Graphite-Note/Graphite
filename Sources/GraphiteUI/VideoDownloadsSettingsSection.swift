/**
 * File: VideoDownloadsSettingsSection.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Settings › Files and Links › Videos on This Device, for a vault in iCloud or another cloud: Offload Watched
 *              Videos, a setting of the device for every vault on it, Offload All Videos, which leaves the videos kept
 *              downloaded, and the red Offload All, Including Kept. Offloading never deletes a video.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 08/12/2026
 */

import SwiftUI
import GraphiteCore

/// The videos section of Files and Links. Shown only for a vault in a cloud: a vault kept only on this device has nothing
/// to download or offload.
struct VideoDownloadsSettingsSection: View {
    let videoDownloads: VideoDownloads
    /// The vault's videos on this device, counted when the section shows and again after a change.
    @State private var downloaded: DownloadedVideos?
    @State private var keptCount = 0
    /// The button whose question shows: false for Offload All Videos, true for the red one.
    @State private var confirmedOffloadIncludesKept: Bool?
    @State private var isOffloading = false

    var body: some View {
        if videoDownloads.vaultIsInCloud {
            Section {
                Picker("Offload Watched Videos", selection: Binding(get: { videoDownloads.offloadDelay }, set: { delay in
                    Task {
                        await videoDownloads.setOffloadDelay(delay)
                        await countDownloads()
                    }
                })) {
                    ForEach(VideoOffloadDelay.allCases) { delay in Text(delay.title).tag(delay) }
                }
                offloadButton(includingKept: false)
                offloadButton(includingKept: true)
            } header: {
                Text("Videos on This Device")
            } footer: {
                footer
            }
            .task { await countDownloads() }
            .confirmationDialog(question, isPresented: Binding(get: { confirmedOffloadIncludesKept != nil },
                                                                set: { isShown in if !isShown { confirmedOffloadIncludesKept = nil } }),
                                titleVisibility: .visible) {
                if let includesKept = confirmedOffloadIncludesKept {
                    Button(includesKept ? "Offload All, Including Kept" : "Offload Videos", role: .destructive) {
                        Task { await offloadAll(includingKept: includesKept) }
                    }
                }
            } message: {
                Text("The videos stay in the vault and in the cloud, and download again when played. A video playing now stays.")
            }
        }
    }

    /// How many videos a button offloads: the kept ones only for the red button.
    private func count(includingKept: Bool) -> Int {
        guard let downloaded else { return 0 }
        return downloaded.locations.count - (includingKept ? 0 : keptCount)
    }

    private func offloadButton(includingKept: Bool) -> some View {
        Button(role: includingKept ? .destructive : nil) {
            confirmedOffloadIncludesKept = includingKept
        } label: {
            HStack {
                Text(includingKept ? "Offload All, Including Kept…" : "Offload All Videos…")
                    .foregroundStyle(includingKept ? Color.red : Color.accentColor)
                Spacer()
                if isOffloading {
                    ProgressView().controlSize(.small)
                } else if downloaded != nil {
                    Text(summary(includingKept: includingKept)).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isOffloading || count(includingKept: includingKept) == 0)
    }

    private var footer: some View {
        Text("Offloading removes a video's copy from this device and never deletes it: the video stays in the vault and in "
             + "the cloud, and downloads again when you play it. Offload Watched Videos counts from the last time a video was "
             + "downloaded or played here. A video you choose Keep Downloaded for, in its ••• menu, stays until you offload "
             + "it yourself or choose Offload All, Including Kept. These settings are this device's, for every vault on it.")
            .formFooterAlignment()
    }

    private var question: String {
        let includesKept = confirmedOffloadIncludesKept ?? false
        let count = count(includingKept: includesKept)
        var question = "Offload \(count) \(count == 1 ? "video" : "videos")"
        if includesKept, let downloaded { question += " (\(downloaded.byteCount.formatted(.byteCount(style: .file))))" }
        question += " from this device?"
        if !includesKept, keptCount > 0 { question += " The \(keptCount) kept downloaded stay." }
        return question
    }

    private func summary(includingKept: Bool) -> String {
        let count = count(includingKept: includingKept)
        guard count > 0 else { return keptCount > 0 ? "Only kept ones" : "None on this device" }
        guard includingKept, let downloaded else { return "\(count)" }
        return "\(count) · \(downloaded.byteCount.formatted(.byteCount(style: .file)))"
    }

    private func offloadAll(includingKept: Bool) async {
        confirmedOffloadIncludesKept = nil
        isOffloading = true
        await videoDownloads.offloadAll(includingKept: includingKept)
        isOffloading = false
        await countDownloads()
    }

    private func countDownloads() async {
        let found = await videoDownloads.downloadedVideos()
        downloaded = found
        keptCount = videoDownloads.keptCount(of: found)
    }
}
