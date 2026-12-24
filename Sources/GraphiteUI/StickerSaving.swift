/**
 * File: StickerSaving.swift
 * -------------------------
 * Layer: UI
 * Description: One sticker being saved from the name form: what the form shows of it, and who is told when it fails.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Observation

/// A picture about to become a sticker: its PNG is made off the main actor once the name is given.
struct StickerDraft: Sendable {
    let makePNG: @Sendable () throws -> Data
}

/// Saving a draft under the name typed. A failure shows under the name; once the form is gone, as after a click beside
/// the Mac's popover, it shows as the window's message instead.
@MainActor @Observable
final class StickerSaving {
    @ObservationIgnored private let draft: StickerDraft
    @ObservationIgnored private let stickers: StickerCollection
    @ObservationIgnored private var isFormShown = true
    private(set) var problem: String?
    private(set) var isUnderWay = false

    init(draft: StickerDraft, stickers: StickerCollection) {
        self.draft = draft
        self.stickers = stickers
    }

    /// Saves the draft, one save at a time; says whether the sticker is there.
    func save(named name: String) async -> Bool {
        guard !isUnderWay else { return false }
        isUnderWay = true
        problem = nil
        defer { isUnderWay = false }
        do {
            try await stickers.save(named: name, makePNG: draft.makePNG)
            return true
        } catch {
            if isFormShown { problem.report(error) } else { stickers.reportFailedSave(error) }
            return false
        }
    }

    /// The form closed: a save under way goes on.
    func formDidClose() { isFormShown = false }
}
