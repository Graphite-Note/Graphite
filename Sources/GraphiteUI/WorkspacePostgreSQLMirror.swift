/**
 * File: WorkspacePostgreSQLMirror.swift
 * -------------------------------------
 * Layer: UI
 * Description: The PostgreSQL Mirror core plugin for the open vault: when copies start, retry and are refused.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple
import GraphitePostgreSQLMirror

/// The PostgreSQL Mirror core plugin for the open vault: a copy starts a few seconds after the
/// index takes in changes, one copy runs at a time, and the settings page shows what the last
/// one did. The copy itself runs off the main thread, in the mirror's and the index's actors.
@MainActor @Observable
final class PostgreSQLMirrorController {
    enum Status: Equatable {
        case idle
        case copying
        case copied(PostgreSQLMirrorReport, finishedAt: Date)
        case failed(String, finishedAt: Date)
    }

    /// How long a copy waits after the index changes, so a run of saves makes one copy.
    static let settleDelay: Duration = .seconds(5)
    /// After a failed copy, how long automatic copies wait before trying the server again;
    /// Copy Now does not wait.
    static let retryDelay: Duration = .seconds(60)

    private(set) var status: Status = .idle
    /// The copies' delays and timings are counted on it.
    private let clock: any ApplicationClock
    /// Each vault's last copy, by which a renamed vault's old rows are known; nil remembers none.
    private let copyStore: MirroredVaultCopyStore?
    /// Reads the password when a copy starts, off the main thread; tests give their own.
    @ObservationIgnored var readPassword: @Sendable () -> String = { PostgreSQLPasswordStore().password() }
    /// Keeps the password in the keychain, or forgets it when it is empty; tests give their own.
    @ObservationIgnored var savePassword: (String) throws -> Void = { password in try PostgreSQLPasswordStore().setPassword(password) }
    @ObservationIgnored private var mirror: PostgreSQLMirror?
    @ObservationIgnored private var mirrorSettings: (configuration: PostgreSQLMirrorConfiguration, password: String)?
    @ObservationIgnored private var scheduledCopy: Task<Void, Never>?
    @ObservationIgnored private var runningCopy: Task<Void, Never>?
    /// A copy asked for while one runs; it starts when that one ends.
    @ObservationIgnored private var pendingCopy: (source: PostgreSQLMirrorSource, rechecksDatabase: Bool)?
    @ObservationIgnored private var automaticCopiesResumeAt: Duration?
    /// The one copy tried again when the wait after a failed copy ends.
    @ObservationIgnored private var retryCopy: Task<Void, Never>?

    init(clock: any ApplicationClock, copyStore: MirroredVaultCopyStore? = nil) {
        self.clock = clock
        self.copyStore = copyStore
    }

    /// Whether a copy waits for the vault to be still for `settleDelay`.
    var isCopyScheduled: Bool { scheduledCopy != nil }

    /// Whether a failed copy will be tried again by itself when `retryDelay` is over.
    var isRetryScheduled: Bool { retryCopy != nil }

    /// Starts a copy after `settleDelay`, replacing a copy scheduled earlier.
    func schedule(_ source: PostgreSQLMirrorSource) {
        if let automaticCopiesResumeAt, clock.now < automaticCopiesResumeAt { return }
        cancelRetry()
        scheduledCopy?.cancel()
        scheduledCopy = Task { [clock] in
            do { try await clock.sleep(for: Self.settleDelay) } catch { return } // Replaced by a later change, or stopped.
            scheduledCopy = nil
            start(source, rechecksDatabase: false)
        }
    }

    /// Starts a copy now, or as soon as the running one ends, comparing with the database even
    /// when nothing changed in the index.
    func copyNow(_ source: PostgreSQLMirrorSource) {
        scheduledCopy?.cancel()
        cancelRetry()
        automaticCopiesResumeAt = nil
        start(source, rechecksDatabase: true)
    }

    /// Stops copying: the vault closed or the plugin was turned off. A copy in progress is
    /// cancelled, and its transaction is rolled back.
    func stop() {
        scheduledCopy?.cancel()
        runningCopy?.cancel()
        cancelRetry()
        scheduledCopy = nil
        runningCopy = nil
        pendingCopy = nil
        // The wait after a failure ends with its retry, or the next copy would be dropped with nothing left to try it again.
        automaticCopiesResumeAt = nil
        if status == .copying { status = .idle }
    }

    /// Stops copying and forgets how the last copy went, which says nothing of the vault opened next.
    func leaveVault() {
        stop()
        status = .idle
    }

    /// Says why the vault cannot be copied, in the place a failed copy is shown, and copies nothing.
    func refuse(because message: String) {
        stop()
        status = .failed(message, finishedAt: .now)
    }

    private func cancelRetry() {
        retryCopy?.cancel()
        retryCopy = nil
    }

    /// Tries a failed copy once more when the wait after it ends: no later change of the vault is needed to ask again.
    private func scheduleRetry(of source: PostgreSQLMirrorSource) {
        cancelRetry()
        // The wait is counted from the failure, not from when the task first runs, which a busy main actor can delay.
        let retryAt = clock.now + Self.retryDelay
        retryCopy = Task { [clock] in
            do { try await clock.sleep(for: max(retryAt - clock.now, .zero)) } catch { return } // Another copy started, or stopped.
            retryCopy = nil
            start(source, rechecksDatabase: false)
        }
    }

    private func start(_ source: PostgreSQLMirrorSource, rechecksDatabase: Bool) {
        cancelRetry()
        guard runningCopy == nil else {
            pendingCopy = (source, rechecksDatabase || pendingCopy?.rechecksDatabase == true)
            return
        }
        status = .copying
        let readPassword = readPassword
        runningCopy = Task {
            do {
                // The keychain and the vault's small settings files are read off the main thread.
                let password = await Task.detached(priority: .utility) { readPassword() }.value
                let placePropertyNames = await Task.detached(priority: .utility) { PlacedNote.propertyNames(vaultRoot: source.vaultRoot) }.value
                let declaredPropertyTypes = await source.store.propertyTypes()
                let vault = MirroredVault(name: source.vaultName, declaredPropertyTypes: declaredPropertyTypes, placePropertyNames: placePropertyNames,
                                          lastCopy: copyStore?.lastCopy(for: source))
                let report = try await mirror(for: source.configuration, password: password).copy(vault, from: source.index, rechecksDatabase: rechecksDatabase)
                guard !Task.isCancelled else { return }
                if report.didConnect, let vaultIdentifier = source.vaultIdentifier { copyStore?.setLastCopy(report.vaultCopy, ofVault: vaultIdentifier) }
                status = .copied(report, finishedAt: .now)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                status = .failed(Self.message(for: error), finishedAt: .now)
                automaticCopiesResumeAt = clock.now + Self.retryDelay
                scheduleRetry(of: source)
            }
            runningCopy = nil
            if let pendingCopy {
                self.pendingCopy = nil
                start(pendingCopy.source, rechecksDatabase: pendingCopy.rechecksDatabase)
            }
        }
    }

    /// Why the open vault cannot be copied while another vault of this device's library has the same folder name, or nil.
    /// The database keys a vault's rows by its folder name, so that the same vault on the Mac and on the iPad copies into
    /// the same rows; two vaults with one name would share rows, and each copy would delete the other vault's notes.
    static func refusalForSharedName(of vault: KnownVault, among vaults: [KnownVault]) -> String? {
        guard vaults.contains(where: { other in other.id != vault.id && other.name == vault.name }) else { return nil }
        return "Another vault in the vault list is also named “\(vault.name)”. The copy keeps a vault's notes under its folder name, "
            + "so these two would overwrite each other. Rename one of the folders, then copy again."
    }

    /// The server these settings reach, for the settings page's connection test.
    func describeServer(configuration: PostgreSQLMirrorConfiguration, password: String) async throws -> PostgreSQLServerDescription {
        try await PostgreSQLMirror(configuration: configuration, password: password, clock: clock).describeServer()
    }

    /// What the settings page says when a copy, a connection test or saving the password failed:
    /// the server and what it answered, and what to do next.
    static func message(for error: any Error) -> String {
        switch error as? PostgreSQLMirrorError {
        case .connectionRefused(let server, let message):
            "\(server) refused the connection: \(message)"
        case .encryptionUnavailable(let server):
            "\(server) does not offer encryption. Choose another Encryption setting, or turn encryption on in the server."
        case .unreachable(let server, let reason):
            "Graphite could not reach \(server): \(reason). Check the address and the port, and that the server accepts connections from this device."
        case .copyRefused(let message):
            "The server refused the copy: \(message)"
        case .copyStopped(let reason):
            "The copy stopped: \(reason)."
        case nil:
            (error as? LocalizedError)?.errorDescription ?? "The copy to PostgreSQL failed. Try again with Copy Now."
        }
    }

    /// The mirror for these settings: the same one while they stay the same, so it keeps what
    /// it knows about the vault and the database between copies.
    private func mirror(for configuration: PostgreSQLMirrorConfiguration, password: String) -> PostgreSQLMirror {
        if let mirror, let mirrorSettings, mirrorSettings.configuration == configuration, mirrorSettings.password == password { return mirror }
        let newMirror = PostgreSQLMirror(configuration: configuration, password: password, clock: clock)
        mirror = newMirror
        mirrorSettings = (configuration, password)
        return newMirror
    }
}

/// The PostgreSQL Mirror core plugin.
extension WorkspaceModel {
    /// What a copy of the open vault needs, or nil when there is nothing to copy yet: the
    /// plugin is off or not set up, no vault is open, or the index has not read the whole
    /// vault (a note it does not hold yet would be deleted from the database).
    private var postgreSQLMirrorSource: PostgreSQLMirrorSource? {
        guard preferences.isEnabled(.postgreSQLMirror), preferences.postgreSQLMirrorConfiguration.missingSetting == nil, hasCompletedIndexScan,
              let index, let store, let root = folderAccess?.root, let currentVaultIdentifier,
              let vault = vaultLibrary.vault(withIdentifier: currentVaultIdentifier) else { return nil }
        let otherVaultNames = vaultLibrary.vaults.filter { other in other.id != vault.id }.map(\.name)
        return PostgreSQLMirrorSource(vaultName: vault.name, index: index, store: store, vaultRoot: root,
                                      configuration: preferences.postgreSQLMirrorConfiguration, vaultIdentifier: vault.id,
                                      otherVaultNames: Set(otherVaultNames))
    }

    /// Says why the open vault is not copied when its folder name is another vault's too; nil when it may be copied.
    private var postgreSQLMirrorRefusal: String? {
        guard let currentVaultIdentifier, let vault = vaultLibrary.vault(withIdentifier: currentVaultIdentifier) else { return nil }
        return PostgreSQLMirrorController.refusalForSharedName(of: vault, among: vaultLibrary.vaults)
    }

    /// After the index takes in changes.
    func schedulePostgreSQLMirrorCopy() {
        guard let source = postgreSQLMirrorSource else { return }
        if let refusal = postgreSQLMirrorRefusal {
            postgreSQLMirror.refuse(because: refusal)
            return
        }
        postgreSQLMirror.schedule(source)
    }

    /// Copy Now, and after the settings change or the plugin is turned on.
    func copyToPostgreSQLMirrorNow() {
        guard let source = postgreSQLMirrorSource else { return }
        if let refusal = postgreSQLMirrorRefusal {
            postgreSQLMirror.refuse(because: refusal)
            return
        }
        postgreSQLMirror.copyNow(source)
    }
}
