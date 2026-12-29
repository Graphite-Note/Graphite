/**
 * File: PropertyPictureRequest.swift
 * ----------------------------------
 * Layer: UI
 * Description: The picture picker of a note's property: which property it is open for and what opens once it has gone (the
 *              photo library, Files or the keyboard), kept by the note's session, and what it needs of the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// The property a picture is picked for.
struct PropertyPicturePick: Hashable, Identifiable {
    let key: String
    /// What is taken goes beside what is there: a list, or a value that becomes one. Otherwise it takes the value's place.
    let takesSeveral: Bool

    var id: Self { self }
}

/// Kept by the note's session rather than a property's row: the row is made again with each change of the note, and one just
/// added goes again while it is empty.
@MainActor @Observable
final class PropertyPictureRequest {
    /// The system pickers opened from the picture picker.
    enum Source { case photos, files }

    /// What a picture picker ended with.
    enum Ending: Equatable { case nothingChosen, chosen, source(Source), typing }

    /// The open picture picker's property.
    private(set) var pick: PropertyPicturePick?
    /// The system picker that is open.
    private(set) var source: Source?
    /// The property the open system picker, or the last one, picks for: its pictures arrive after it has closed.
    private(set) var sourcePick: PropertyPicturePick?
    /// The property whose text field Type Instead asks for.
    private(set) var typedPick: PropertyPicturePick?
    @ObservationIgnored private var closing: (pick: PropertyPicturePick, ending: Ending)?

    func open(_ pick: PropertyPicturePick) {
        closing = nil
        self.pick = pick
    }

    /// Closes the picture picker; what its ending asks for waits for `pickerHasClosed`, as a phone shows one sheet at a time.
    func close(_ ending: Ending) {
        guard let pick else { return }
        closing = (pick, ending)
        self.pick = nil
    }

    /// The picture picker has left the screen.
    /// - Returns: The property it was left for with nothing chosen.
    func pickerHasClosed() -> PropertyPicturePick? {
        // Still open: its view was only made again, as with the row it points to.
        guard pick == nil, let closing else { return nil }
        self.closing = nil
        switch closing.ending {
        case .nothingChosen: return closing.pick
        case .chosen: return nil
        case .source(let chosenSource):
            sourcePick = closing.pick
            source = chosenSource
        case .typing: typedPick = closing.pick
        }
        return nil
    }

    func closeSource() { source = nil }

    /// The pick once, for the row of the property to be typed in.
    func takeTypedPick(for key: String) -> PropertyPicturePick? {
        guard let typedPick, typedPick.key == key else { return nil }
        self.typedPick = nil
        return typedPick
    }
}

/// What a property's picture picker needs of the note and its vault, which the Properties panel does not know.
@MainActor
struct PropertyPictureAccess {
    let request: PropertyPictureRequest
    /// Whether the vault's notes link to pictures under a property's name; nil when none writes a value.
    let holdsPicturesInTheVault: (_ name: String) async -> Bool?
    /// The pictures this note links to or embeds, in reading order.
    let picturesOfTheNote: () async -> [VaultPath]
    /// The vault's pictures, newest first, one page after another.
    let newestPictures: (NewestFilesPage.End?) async -> NewestFilesPage
    let picturesMatching: (_ query: String) async -> [VaultPath]
    /// The files the property links to now.
    let linkedFiles: (_ key: String) async -> [VaultPath]
    /// Links the files in the property, all as one change of the note; those from outside the vault are first saved where
    /// it keeps attachments.
    let add: ([PropertyAddedFile], PropertyPicturePick) async -> Void
    /// The file of a picture of this note that was dragged onto a property; nil when the vault has none for it.
    let fileOfPicture: (NotePictureDragItem) async -> VaultPath?
    /// The folder of the note's vault, which tells a file of it from one from outside.
    let vaultRoot: URL
    /// Takes away a property just added whose picker was closed with nothing chosen, as one whose field is left empty.
    let removeIfJustAdded: (_ key: String) -> Void
    let report: (any Error) -> Void

    /// Called as the picture picker leaves the screen.
    func pickerHasClosed() {
        if let leftPick = request.pickerHasClosed() { removeIfJustAdded(leftPick.key) }
    }
}

/// A picture or file on its way into a property.
enum PropertyAddedFile: Sendable {
    /// A file of the vault, linked where it is.
    case vaultFile(VaultPath)
    /// A photo's bytes, which has no name of its own.
    case contents(Data, fileExtension: String)
    /// A file chosen in Files or dropped, copied under its name.
    case file(URL)
}
