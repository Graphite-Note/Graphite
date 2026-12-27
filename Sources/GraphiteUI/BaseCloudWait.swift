/**
 * File: BaseCloudWait.swift
 * -------------------------
 * Layer: UI
 * Description: A base whose file is only in the cloud: what is shown until it arrives, and noticing that it did.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a base whose file is only in the cloud asks of the vault's index, which answers in `BaseEmbedding.swift`.
protocol BaseCloudFiles: Sendable {
    func rememberedBase(at path: VaultPath, root: URL) async throws -> RememberedBase?
    /// Asks for the files without waiting for them.
    func requestDownloads(of files: [VaultPath], root: URL)
}

/// What a base shows while its file is only in the cloud. A download can take minutes or never come, so a base never waits
/// for one with nothing but a spinner.
enum BaseCloudWait: Equatable {
    /// The file was never read on this device.
    case withNothingToShow
    /// The base as it was last read here. The file has changed since.
    case showingEarlierText
    /// The base as its file has it: only the bytes are elsewhere.
    case showingCurrentText
}

extension BaseDocumentModel {
    /// How long to wait before each look at whether the file arrived; the last wait repeats while the base is on screen.
    static let cloudFileChecks: [Duration] = [.seconds(1), .seconds(2), .seconds(5), .seconds(10)]

    /// What the base says, and the revision of its file. One only in the cloud is not waited for: what is known of it, or no
    /// text, comes with what it waits for.
    func readSource() async throws -> (text: String?, revision: FileRevision?, cloudWait: BaseCloudWait?) {
        switch source {
        case .inline(let yaml): return (yaml, nil, nil)
        case .file(let path) where store.isOnlyInTheCloud(path):
            guard let known = await knownText(ofBaseInTheCloud: path) else { return (nil, nil, .withNothingToShow) }
            return (known.text, nil, known.isCurrent ? .showingCurrentText : .showingEarlierText)
        case .file(let path):
            let snapshot = try await store.read(path, maximumBytes: BaseDefinition.maximumSourceBytes)
            guard let fileText = UTF8FileText(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "This base", snapshot.data) }
            return (fileText.text, snapshot.revision, nil)
        }
    }

    /// What is known of a base in the cloud: what the index remembers, or what this model read itself when that is newer.
    func knownText(ofBaseInTheCloud path: VaultPath) async -> RememberedBase? {
        let remembered = try? await cloudFiles.rememberedBase(at: path, root: store.root) // Unreadable index: as if not remembered.
        guard let parsedSourceText, remembered?.isCurrent != true else { return remembered }
        return RememberedBase(text: parsedSourceText, isCurrent: false)
    }

    /// Asks for the file and shows the base again once it is on this device, until cancelled. Looks at the file instead of
    /// reading it: a read holds a thread until the download ends.
    func followFileInTheCloud(clock: any ApplicationClock = LiveApplicationClock()) async {
        guard cloudWait != nil, case .file(let path) = source else { return }
        cloudFiles.requestDownloads(of: [path], root: store.root)
        var remainingChecks = Self.cloudFileChecks[...]
        while store.isOnlyInTheCloud(path) {
            let wait = remainingChecks.count > 1 ? remainingChecks.removeFirst() : remainingChecks[remainingChecks.startIndex]
            do { try await clock.sleep(for: wait) } catch { return } // Cancelled: the base left the screen.
        }
        // A task of its own: the view's ends as `cloudWait` does, which is before the rows are there.
        await Task { await reload() }.value
    }

    /// What the base says of its file in the cloud; nil when there is nothing to say.
    func cloudWaitMessage(isEmbedded: Bool) -> String? {
        guard let cloudWait, case .file(let path) = source else { return nil }
        let cloudName = (try? path.url(in: store.root)).map(EmbeddedMediaDownload.cloudName) ?? "the cloud" // It has a place while it is shown.
        let waiting = "“\(path.name)” is still being downloaded from \(cloudName)."
        switch cloudWait {
        case .withNothingToShow: return waiting + " It shows here as soon as it arrives."
        case .showingEarlierText: return waiting + " This is the base as this device last had it."
        // Inside a note nothing is missing, so nothing is said.
        case .showingCurrentText: return isEmbedded ? nil : waiting + " Its views can be edited as soon as it arrives."
        }
    }
}

/// In place of a base whose file has never been on this device.
struct BaseInTheCloudView: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "icloud.and.arrow.down")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
    }
}
