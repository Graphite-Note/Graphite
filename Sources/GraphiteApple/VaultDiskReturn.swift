/**
 * File: VaultDiskReturn.swift
 * ---------------------------
 * Layer: Apple
 * Description: Has the open vaults of an external or network disk hear changes again once the disk is back, on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit

/// Listens for disks for as long as its owner holds it. A disk goes when it is ejected, unplugged or, with some
/// enclosures and servers, whenever the Mac sleeps; macOS tells a file presenter neither that nor its return.
public final class VaultDiskReturn {
    private let notificationCenter: NotificationCenter
    private let observation: NSObjectProtocol

    /// - Parameter notificationCenter: The workspace's own; tests give one they post to.
    @MainActor
    public init(notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.notificationCenter = notificationCenter
        observation = notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { notification in
            guard let volume = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            Task { @MainActor in VaultMonitor.listenAgain(onVolumeAt: volume) }
        }
    }

    deinit { notificationCenter.removeObserver(observation) }
}

extension VaultMonitor {
    /// Registers again every monitor whose vault is on the disk at `volume`, and has each report its vault as changed
    /// somewhere, since anything may have changed on the disk while it was away.
    ///
    /// All of them are taken out before the first is put back. A monitor registered before the disk went hears again by
    /// itself, but one registered beside it afterwards, as for a further window, hears nothing, also once the older one
    /// has gone (seen with a disk image on macOS 27.2). On the main actor, where the monitors are made and stopped, so
    /// none stopped meanwhile is put back.
    @MainActor
    static func listenAgain(onVolumeAt volume: URL) {
        let monitors = NSFileCoordinator.filePresenters
            .compactMap { presenter in presenter as? VaultMonitor }
            .filter { monitor in monitor.isOnVolume(at: volume) }
        for monitor in monitors { NSFileCoordinator.removeFilePresenter(monitor) }
        for monitor in monitors { NSFileCoordinator.addFilePresenter(monitor) }
        for monitor in monitors { monitor.presentedItemDidChange() }
    }

    /// By the paths alone. Following links would ask every vault's disk, on the main thread, and a server that has gone
    /// answers that after a minute or never.
    private func isOnVolume(at volume: URL) -> Bool {
        guard let vaultFolder = presentedItemURL else { return false }
        let volumeComponents = volume.standardizedFileURL.pathComponents
        return vaultFolder.standardizedFileURL.pathComponents.starts(with: volumeComponents)
    }
}
#endif
