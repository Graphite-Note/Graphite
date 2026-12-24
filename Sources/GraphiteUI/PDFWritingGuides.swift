/**
 * File: PDFWritingGuides.swift
 * ----------------------------
 * Layer: UI
 * Description: The writing guides of an open PDF, its own and not another's, remembered for each vault on the
 *              device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The writing guides chosen for each vault's PDFs, read from the device's preferences once per vault and written back
/// when they change. Every view of a PDF reads them here, so a PDF shown in a tab and embedded in a note has the same.
@MainActor @Observable
final class WritingGuideStore {
    @ObservationIgnored private let defaults: UserDefaults
    private var memories: [UUID: WritingGuideMemory] = [:]
    /// Where the PDFs open now have their guides, so that a PDF renamed or moved while it is open keeps them.
    @ObservationIgnored private let openPlaces = NSHashTable<PDFWritingGuides.Place>.weakObjects()

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func key(for vaultIdentifier: UUID) -> String {
        "GraphitePDFWritingGuides." + vaultIdentifier.uuidString
    }

    /// The guides of one of a vault's PDFs, for what draws or changes them.
    func guides(ofPDFAt path: VaultPath, inVault vaultIdentifier: UUID) -> PDFWritingGuides.Place {
        // Read here rather than while a view is drawn, where reading may change nothing.
        if memories[vaultIdentifier] == nil { memories[vaultIdentifier] = storedMemory(forVault: vaultIdentifier) }
        let place = PDFWritingGuides.Place(store: self, vaultIdentifier: vaultIdentifier, path: path)
        openPlaces.add(place)
        return place
    }

    fileprivate func guides(at place: PDFWritingGuides.Place) -> WritingGuides {
        memories[place.vaultIdentifier]?.guides(of: place.path) ?? .plain
    }

    fileprivate func choose(_ guides: WritingGuides, at place: PDFWritingGuides.Place) {
        change(place.vaultIdentifier) { memory in memory.choose(guides, for: place.path) }
    }

    func followMove(from oldPath: VaultPath, to newPath: VaultPath, inVault vaultIdentifier: UUID) {
        for place in openPlaces.allObjects where place.vaultIdentifier == vaultIdentifier && place.path.isInside(oldPath) {
            place.path = (try? place.path.replacingPrefix(oldPath, with: newPath)) ?? place.path // Cannot be named there: it stays.
        }
        change(vaultIdentifier) { memory in memory.followMove(from: oldPath, to: newPath) }
    }

    func forget(inside removedPath: VaultPath, inVault vaultIdentifier: UUID) {
        change(vaultIdentifier) { memory in memory.forget(inside: removedPath) }
    }

    /// Forgets a vault's guides, in memory and on the device, as when the vault is removed.
    func forgetVault(_ vaultIdentifier: UUID) {
        memories[vaultIdentifier] = nil
        defaults.removeObject(forKey: Self.key(for: vaultIdentifier))
    }

    private func change(_ vaultIdentifier: UUID, by changing: (inout WritingGuideMemory) -> Void) {
        let current = memories[vaultIdentifier] ?? storedMemory(forVault: vaultIdentifier)
        var changed = current
        changing(&changed)
        guard changed != current else { return }
        memories[vaultIdentifier] = changed
        guard let data = try? JSONEncoder().encode(changed) else { return } // Not encoded, the guides last until Graphite quits.
        defaults.set(data, forKey: Self.key(for: vaultIdentifier))
    }

    private func storedMemory(forVault vaultIdentifier: UUID) -> WritingGuideMemory {
        defaults.data(forKey: Self.key(for: vaultIdentifier))
            .flatMap { data in try? JSONDecoder().decode(WritingGuideMemory.self, from: data) } // Damaged, the pages show none.
            ?? WritingGuideMemory()
    }
}

/// The guides an open PDF shows while it is written on (`PDFSession.writingGuides`).
@MainActor @Observable
final class PDFWritingGuides {
    /// Where the guides of a vault's PDF are remembered.
    @MainActor
    final class Place {
        let store: WritingGuideStore
        let vaultIdentifier: UUID
        /// Changes only as the file moves (`WritingGuideStore.followMove`).
        fileprivate(set) var path: VaultPath

        fileprivate init(store: WritingGuideStore, vaultIdentifier: UUID, path: VaultPath) {
            self.store = store
            self.vaultIdentifier = vaultIdentifier
            self.path = path
        }
    }

    /// Nil for a PDF outside a vault, whose guides last while it is open.
    var place: Place?
    private var unrememberedGuides = WritingGuides.plain

    var chosen: WritingGuides {
        get { place.map { place in place.store.guides(at: place) } ?? unrememberedGuides }
        set {
            if let place { place.store.choose(newValue, at: place) } else { unrememberedGuides = newValue }
        }
    }
}

extension WorkspaceModel {
    /// Where the guides of the PDF at `path` are remembered, in the vault open now.
    func writingGuidesPlace(ofPDFAt path: VaultPath?) -> PDFWritingGuides.Place? {
        guard let path, let currentVaultIdentifier else { return nil }
        return processServices.writingGuideStore.guides(ofPDFAt: path, inVault: currentVaultIdentifier)
    }
}
