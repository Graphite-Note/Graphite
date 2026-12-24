/**
 * File: PDFSessionRecordedWriting.swift
 * -------------------------------------
 * Layer: UI
 * Description: Giving the pages of an open PDF the recording some of their ink was written during, once it is saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple

/// What an open PDF tells of its writing, and asks, for the recordings made meanwhile in any window.
struct PDFWritingFollower {
    /// Ink was written on the PDF at this place, told at the end of each stroke.
    let inkWasWritten: @MainActor (URL) -> Void
    /// Whether writing on the PDF at this place belongs to a recording under way, paused or not.
    let isRecorded: @MainActor (URL) -> Bool
}

/// The recordings an open PDF's pages are to name, kept until they do.
@MainActor @Observable
final class PDFRecordedWriting {
    /// Changes when the file on screen can name other recordings than before; what offers their replay looks again.
    private(set) var version = 0
    @ObservationIgnored fileprivate private(set) var waitingRecordings: [InkRecording] = []
    @ObservationIgnored fileprivate var linking: Task<Void, any Error>?
    /// The windows that may be recording while the PDF is written on; nil outside a workspace.
    @ObservationIgnored var follower: PDFWritingFollower?

    fileprivate var isWaitingForSave: Bool { !waitingRecordings.isEmpty && linking == nil }

    fileprivate func wait(for recording: InkRecording) {
        if !waitingRecordings.contains(recording) { waitingRecordings.append(recording) }
    }

    fileprivate func pagesName(_ recording: InkRecording) {
        waitingRecordings.removeAll { waiting in waiting == recording }
        recordingsMayHaveChanged()
    }

    func recordingsMayHaveChanged() { version += 1 }
}

extension PDFSession {
    /// Whether what is written now belongs to a recording under way. It is kept as ink then: only strokes have the date
    /// they are replayed by.
    var isWritingRecorded: Bool { recordedWriting.follower?.isRecorded(location) ?? false }

    /// Names `recording` on the pages with ink written during it. An edit of the PDF, saved as the others are, but not a
    /// step of its history: Undo takes back what the person did, and the page's strokes tell by their dates what they
    /// belong to. When the PDF cannot be saved now, the recording waits, and is named after the save that succeeds.
    func linkWriting(to recording: InkRecording) async throws {
        recordedWriting.wait(for: recording)
        try await linkWaitingRecordings()
    }

    /// The PDF was saved: recordings an earlier failure left waiting are named now.
    func linkRecordingsWaitingForSave() {
        guard recordedWriting.isWaitingForSave else { return }
        Task { try? await linkWaitingRecordings() } // Its save reports its failure itself, and the recording goes on waiting.
    }

    private func linkWaitingRecordings() async throws {
        // One at a time; the one under way takes a recording that came meanwhile too.
        if let linking = recordedWriting.linking { return try await linking.value }
        let linking = Task {
            defer { recordedWriting.linking = nil }
            while let recording = recordedWriting.waitingRecordings.first {
                guard try await namePages(writtenDuring: recording) else { return }
                recordedWriting.pagesName(recording)
            }
        }
        recordedWriting.linking = linking
        try await linking.value
    }

    /// Pages moved while the file is read are looked for again this often, before the next save is waited for.
    private static let maximumLinkingAttempts = 3

    /// - Returns: False when the pages kept being moved while the file was read.
    private func namePages(writtenDuring recording: InkRecording) async throws -> Bool {
        for _ in 0..<Self.maximumLinkingAttempts {
            let pageListVersionRead = pageListVersion
            // The dates are read from the file: a page's drawing is archived for a save, and read away from the main actor.
            try await save()
            let snapshot = currentBaseline
            let pageIndices = try await Task.detached(priority: .utility) {
                try PDFInkRecordingReader.pagesToLink(to: recording, at: snapshot.location)
            }.value
            guard pageListVersion == pageListVersionRead else { continue }
            guard !pageIndices.isEmpty else { return true }
            for pageIndex in pageIndices { try apply(.addInkRecording(page: pageIndex, recording: recording)) }
            try await save()
            return true
        }
        return false
    }
}
