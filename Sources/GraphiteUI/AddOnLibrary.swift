/**
 * File: AddOnLibrary.swift
 * ------------------------
 * Layer: UI
 * Description: The add-on packs on this device, those that came with the app included, and their downloads.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 25/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple

/// Where an add-on pack stands on this device.
enum AddOnPackState: Equatable {
    case notDownloaded
    /// Looking whether the copy that came with the app is still on the device, which downloads nothing.
    case checking
    case downloading
    case downloaded
    /// The last download or removal failed, for this reason.
    case failed(AddOnFailure)

    /// Whether a download asked for before is over, well or not.
    var endsDownload: Bool {
        switch self {
        case .downloaded, .failed: true
        case .notDownloaded, .checking, .downloading: false
        }
    }
}

/// How far a pack's download has come: the files on the device out of the pack's files.
struct AddOnDownloadProgress: Equatable {
    let filesReady: Int
    let fileCount: Int
}

/// Why a pack could not be downloaded or removed, in terms the person can act on.
enum AddOnFailure: Equatable {
    case noConnection
    /// A file arrived, but not whole or not the one listed, so nothing was kept.
    case damagedFile
    case serverRefused
    case couldNotSave

    var explanation: String {
        switch self {
        case .noConnection: "Graphite could not connect to the internet."
        case .damagedFile: "A downloaded file was damaged, so nothing was kept."
        case .serverRefused: "The server did not send the files."
        case .couldNotSave: "The files could not be saved on this device."
        }
    }
}

/// The add-on packs on this device and their downloads: what Settings › General › Add-ons
/// lists and what a feature asks for when it needs its pack. A pack can come with the app
/// (`AddOnIncludedCopies`: an On-Demand Resources tag installed with it on iOS); otherwise, or when
/// that copy is not there, Graphite downloads it, keeping the files with
/// `AddOnPackStore`, which is the truth on disk. One fetch of a pack runs at a time.
@MainActor @Observable
final class AddOnLibrary {
    /// Every pack this build knows, in the order Settings lists them. Put together at the first use of the library, as the guides'
    /// lists of files and the look for them on disk are part of no start (2026-12-25).
    @ObservationIgnored private(set) lazy var packs = makePacks()
    @ObservationIgnored private let makePacks: () -> [AddOnPack]
    private var states: [AddOnPack.ID: AddOnPackState] = [:]
    /// Whether `states` says what is on disk yet, which the first question about a pack has it do.
    @ObservationIgnored private var hasSettledStates = false
    /// The files in so far of each pack downloading now.
    private(set) var downloadProgress: [AddOnPack.ID: AddOnDownloadProgress] = [:]
    @ObservationIgnored private lazy var store = try? AddOnPackStore.inApplicationSupport(applicationFolders.applicationSupportFolder)
    @ObservationIgnored private let applicationFolders: ApplicationFolders
    /// Made for the first download: making it took 10 to 19 ms of every start (2026-12-24).
    @ObservationIgnored private lazy var session = makeSession()
    @ObservationIgnored private let makeSession: () -> URLSession
    @ObservationIgnored private let includedCopies: AddOnIncludedCopies
    @ObservationIgnored private var fetches: [AddOnPack.ID: Task<Void, Never>] = [:]
    /// Packs a feature asked for while Settings was looking for their tag: fetched once that look finds nothing.
    @ObservationIgnored private var askedForDuringCheck: Set<AddOnPack.ID> = []

    /// A library over the packs in `applicationFolders` and those that came with the app, downloading with `session`.
    /// It reads nothing until it is asked about a pack, and then only what is on disk: whether a tag installed with the app
    /// is still there is looked at once a pack is asked for or Settings lists it, so a launch that needs no pack asks the
    /// system nothing.
    init(packs: @escaping @autoclosure () -> [AddOnPack], applicationFolders: ApplicationFolders, session: @escaping @autoclosure () -> URLSession,
         includedCopies: AddOnIncludedCopies) {
        self.makePacks = packs
        self.applicationFolders = applicationFolders
        self.makeSession = session
        self.includedCopies = includedCopies
    }

    /// The packs the app ships definitions of, with a download session that keeps no cookies
    /// or cache of its own; what the person removed is remembered in `defaults`.
    static func standard(applicationFolders: ApplicationFolders, defaults: UserDefaults) -> AddOnLibrary {
        AddOnLibrary(packs: [WelcomeTourScreenshotPack.forThisPlatform].compactMap { pack in pack } + GuideVaultPack.packs(on: .current),
                     applicationFolders: applicationFolders, session: URLSession(configuration: .ephemeral),
                     includedCopies: .live(defaults: defaults))
    }

    func state(of pack: AddOnPack) -> AddOnPackState {
        if !hasSettledStates { settleStates() }
        return states[pack.id] ?? .notDownloaded
    }

    func progress(of pack: AddOnPack) -> AddOnDownloadProgress? { downloadProgress[pack.id] }

    /// Reads again which packs are complete on the device, and looks whether the tags installed with the app that
    /// the person did not remove are still there.
    func refresh() {
        settleStates()
        for pack in packs where fetches[pack.id] == nil && state(of: pack) == .notDownloaded
            && includedCopies.hasTag(pack) && !includedCopies.wasRemoved(pack) {
            states[pack.id] = .checking
            fetches[pack.id] = Task { [weak self] in
                guard let isOnDevice = await self?.includedCopies.beginUsingIfOnDevice(pack), !Task.isCancelled else { return }
                self?.finishCheck(of: pack, isOnDevice: isOnDevice)
            }
        }
    }

    /// Where the pack keeps the file called `name`, or nil until the pack is here.
    func location(ofFileNamed name: String, in pack: AddOnPack) -> URL? {
        guard let file = pack.file(named: name) else { return nil }
        switch state(of: pack) {
        case .downloaded:
            return includedCopies.location(ofFileNamed: name, in: pack) ?? store?.location(of: file, in: pack)
        case .notDownloaded, .checking, .downloading, .failed:
            return nil
        }
    }

    /// The folder holding a downloaded pack's files at their paths (the Graphite Guide vault), or nil until it is here.
    /// A pack that came with the app keeps its files elsewhere, file by file (`location(ofFileNamed:in:)`).
    func downloadedFolder(of pack: AddOnPack) -> URL? {
        guard state(of: pack) == .downloaded, let store, store.isInstalled(pack) else { return nil }
        return store.folder(of: pack)
    }

    /// The folder of a downloaded pack, fetching it first if it is not here; nil when that failed (`state(of:)` says why).
    func downloadedFolderOnceFetched(of pack: AddOnPack) async -> URL? {
        download(pack)
        while let fetch = fetches[pack.id] { await fetch.value }
        return downloadedFolder(of: pack)
    }

    /// Fetches the pack unless it is here or already on its way: from the copy that came with the app when it is
    /// still on the device or the system can download it again, otherwise with Graphite's own download.
    func download(_ pack: AddOnPack) {
        guard fetches[pack.id] == nil else {
            if state(of: pack) == .checking { askedForDuringCheck.insert(pack.id) }
            return
        }
        switch state(of: pack) {
        case .downloaded, .checking, .downloading: return
        case .notDownloaded, .failed: break
        }
        states[pack.id] = includedCopies.hasTag(pack) ? .checking : .downloading
        fetches[pack.id] = Task { [weak self] in
            guard let outcome = await self?.fetch(pack), !Task.isCancelled else { return }
            self?.finishFetch(of: pack, with: outcome)
        }
    }

    /// Removes the pack's files from the device; a feature that needs them fetches them again. A pack that came
    /// with the app as a tag is given back to the system, which takes its space when it needs it.
    func remove(_ pack: AddOnPack) {
        if !hasSettledStates { settleStates() }
        fetches[pack.id]?.cancel()
        fetches[pack.id] = nil
        askedForDuringCheck.remove(pack.id)
        includedCopies.remove(pack)
        do {
            try store?.remove(pack)
            states[pack.id] = .notDownloaded
        } catch {
            states[pack.id] = .failed(.couldNotSave)
        }
    }

    private func settleStates() {
        hasSettledStates = true
        for pack in packs where fetches[pack.id] == nil {
            if includedCopies.isInUse(pack) || store?.isInstalled(pack) == true {
                states[pack.id] = .downloaded
            } else {
                states[pack.id] = states[pack.id].flatMap(Self.keptFailure) ?? .notDownloaded
            }
        }
    }

    private func fetch(_ pack: AddOnPack) async -> AddOnPackState {
        if includedCopies.hasTag(pack), await includedCopies.beginUsingAskedFor(pack) { return .downloaded }
        guard let store, !Task.isCancelled else { return .notDownloaded }
        states[pack.id] = .downloading
        do {
            try await store.install(pack, using: session) { [weak self] filesReady, fileCount in
                Task { @MainActor in self?.noteProgress(of: pack, filesReady: filesReady, fileCount: fileCount) }
            }
            return .downloaded
        } catch is CancellationError {
            return .notDownloaded
        } catch let urlError as URLError where urlError.code == .cancelled {
            return .notDownloaded
        } catch {
            return .failed(Self.failure(for: error))
        }
    }

    private func finishCheck(of pack: AddOnPack, isOnDevice: Bool) {
        finishFetch(of: pack, with: isOnDevice ? .downloaded : .notDownloaded)
        if askedForDuringCheck.remove(pack.id) != nil, !isOnDevice { download(pack) }
    }

    /// Counts only forward: the counts hop to the main actor one by one and may arrive out of order.
    private func noteProgress(of pack: AddOnPack, filesReady: Int, fileCount: Int) {
        guard fetches[pack.id] != nil, filesReady > (downloadProgress[pack.id]?.filesReady ?? -1) else { return }
        downloadProgress[pack.id] = AddOnDownloadProgress(filesReady: filesReady, fileCount: fileCount)
    }

    private func finishFetch(of pack: AddOnPack, with outcome: AddOnPackState) {
        fetches[pack.id] = nil
        downloadProgress[pack.id] = nil
        states[pack.id] = outcome
    }

    private static func keptFailure(_ state: AddOnPackState) -> AddOnPackState? {
        if case .failed = state { return state }
        return nil
    }

    /// A network error of any kind (no internet, no cellular data, a host or address that cannot be reached, a failed secure
    /// connection) is a failed connection; "could not save" is for the files on this device.
    static func failure(for error: Error) -> AddOnFailure {
        switch error {
        case let urlError as URLError where AddOnPackStore.isAboutThisDevicesFiles(urlError):
            .couldNotSave
        case is URLError:
            .noConnection
        case AddOnPackStore.InstallError.fileDoesNotMatch:
            .damagedFile
        case AddOnPackStore.InstallError.unexpectedResponse:
            .serverRefused
        default:
            .couldNotSave
        }
    }
}
