/**
 * File: GuideVaultPack.swift
 * --------------------------
 * Layer: UI
 * Description: The Graphite Guide vault of each device as an add-on pack: the files of its folder in Guide/Built at a
 *              pinned commit.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

extension GuideDevice {
    /// The device Graphite is running on.
    @MainActor static var current: GuideDevice {
        #if os(macOS)
        .mac
        #else
        GuideDevice(modelIdentifier: DeviceModelIdentifier.current, isPhone: UIDevice.current.userInterfaceIdiom == .phone)
        #endif
    }
}

/// Files that the guides of `devices` have in common.
struct GuideVaultFileGroup {
    let devices: Set<GuideDevice>
    let files: [AddOnFile]
}

/// The versions of the file at a path that the guides pinned before had.
struct GuideVaultEarlierFile {
    let name: String
    let versions: [(byteCount: Int64, sha256: String)]

    var files: [AddOnFile] {
        versions.map { version in AddOnFile(name: name, byteCount: version.byteCount, sha256: version.sha256) }
    }
}

/// The Graphite Guide vaults (Docs/Guide-vault-todo.md): notes that show each feature beside the syntax that makes it, a
/// vault for each device (section 13). A guide is downloaded the first time the Guide opens it, as the rule for extras asks
/// (a small core, extras fetched on first use), and Settings › General › Add-ons lists it. The pages are written in
/// `Guide/Graphite Guide` and `Guide/Devices`, and `scripts/build-device-guides.py` builds each device's vault from them in
/// `Guide/Built`. `scripts/make-guide-vault.py --pack-revision <commit>` writes the list of their files
/// (`GuideVaultPackFiles.swift`) at that commit; `scripts/check-add-on-packs.py` checks it against the commit and
/// `GuideVaultTests` against the checkout, so a change to a guide is pinned again before it ships.
enum GuideVaultPack {
    /// The note a guide opens at when no other is asked for.
    static let startNote = "Start here"
    private static let identifier = "graphite-guide-vault"

    /// The guide of `device`, on `ownDevice`: the device's own guide keeps the name and place the one guide for every
    /// device had, so it takes over from it; another device's has its own beside it.
    static func pack(for device: GuideDevice, on ownDevice: GuideDevice) -> AddOnPack? {
        guard var baseAddress = URL(string: "https://raw.githubusercontent.com/Graphite-Note/Graphite/\(revision)/Guide/Built") else { return nil }
        baseAddress.appendPathComponent(device.name)
        let isOwn = device == ownDevice
        return AddOnPack(id: isOwn ? identifier : identifier + "-" + device.rawValue,
                         title: isOwn ? "Graphite Guide Vault" : "Graphite Guide Vault for \(device.name)",
                         revision: revision, baseAddress: baseAddress, files: files(for: device))
    }

    /// Every guide, the device's own first.
    static func packs(on ownDevice: GuideDevice) -> [AddOnPack] {
        ([ownDevice] + GuideDevice.allCases.filter { device in device != ownDevice }).compactMap { device in pack(for: device, on: ownDevice) }
    }

    /// The device whose guide the pack is, or nil for another kind of pack.
    static func device(ofPackCalled identifier: AddOnPack.ID, on ownDevice: GuideDevice) -> GuideDevice? {
        if identifier == Self.identifier { return ownDevice }
        guard identifier.hasPrefix(Self.identifier + "-") else { return nil }
        return GuideDevice(rawValue: String(identifier.dropFirst(Self.identifier.count + 1)))
    }

    static func files(for device: GuideDevice) -> [AddOnFile] { filesByDevice[device] ?? [] }

    /// Put together once: a button asks for its pack each time it is drawn.
    private static let filesByDevice = Dictionary(uniqueKeysWithValues: GuideDevice.allCases.map { device in
        (device, fileGroups.filter { group in group.devices.contains(device) }.flatMap(\.files).sorted { first, second in first.name < second.name })
    })

    /// The versions of files that a guide pinned before had and the device's guide does not have now, at a path.
    static func earlierFiles(for device: GuideDevice) -> [AddOnFile] {
        let current = Set(files(for: device))
        return filesPinnedBefore.flatMap(\.files).filter { file in !current.contains(file) }
    }
}
