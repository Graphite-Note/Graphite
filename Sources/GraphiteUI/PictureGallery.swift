/**
 * File: PictureGallery.swift
 * --------------------------
 * Layer: UI
 * Description: The pictures and videos of a note the picture gallery (phone and iPad) swipes through and the Mac's zoom steps
 *              through, which one shows, and opening and closing the folds of the note that hide one.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// The pictures a picture viewer swipes through: every picture and video of the note it was opened
/// from, in reading order, each file once (`NotePictureEmbeds.media`), with the one shown. It starts
/// with the picture tapped (or the video opened full screen) alone and takes in the note's others
/// once they are found, so the viewer opens at once.
@MainActor @Observable
final class PictureGallery {
    /// One picture: its file, and where it is embedded in the note.
    struct Picture: Equatable {
        /// The picture's path in the vault; nil for a file outside it, which the note cannot show.
        let path: VaultPath?
        let fileLocation: URL
        /// The offset of its embed in the note's text; nil where it did not come from the note's text.
        let noteLocation: Int?

        /// A video, shown as a page that plays it (`GalleryVideoPage`).
        var isVideo: Bool { NotePictureEmbeds.videoFileExtensions.contains(fileLocation.pathExtension.lowercased()) }

        /// The same picture embedded elsewhere in the note, or nowhere.
        func embedded(at location: Int?) -> Picture { Picture(path: path, fileLocation: fileLocation, noteLocation: location) }

        /// The same picture after its file moved.
        func following(_ moves: some Sequence<PictureFileMove>) -> Picture {
            Picture(path: path.map { path in PictureFileMove.path(path, after: moves) },
                    fileLocation: PictureFileMove.location(fileLocation, after: moves), noteLocation: noteLocation)
        }
    }

    private(set) var pictures: [Picture]
    /// The files the note shows more than once, each of them one picture here.
    private var filesShownTwice: Set<URL> = []
    /// The picture shown, by its place in `pictures`.
    private(set) var currentIndex = 0
    /// The moves of the files shown since the viewer opened, oldest first, by which its pages keep what they show.
    private(set) var fileMoves: [PictureFileMove] = []
    /// The last search for the note's pictures.
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    /// How much of the buttons shows: 1 open, 0 while the viewer opens, closes, or its picture is pulled away whole.
    var chromeOpacity: Double = 0
    /// Unfolds the note's folded sections and callouts that hide a picture; nil where none fold.
    @ObservationIgnored let folds: PictureNoteFolds?
    /// Tells the window which picture is shown, so the viewer's title and "Draw on Image" follow it.
    @ObservationIgnored var currentPictureDidChange: ((VaultPath) -> Void)?
    /// The note's players (`MarkdownSession.mediaPlayers`): a video played here goes on from there in the note.
    @ObservationIgnored var mediaPlayers: ReadingMediaPlayers?
    #if canImport(UIKit)
    /// The player of the video the viewer was opened on from its embed, which its page plays on; the other videos get
    /// players of their own.
    @ObservationIgnored var openedPlayback: EmbeddedMediaPlayback?
    /// The window's videos on this device, which download a video only the cloud has before it plays and count when it
    /// was watched for the device's offload delay; nil plays the files as they are.
    @ObservationIgnored var videoDownloads: VideoDownloads?
    #endif

    init(opening picture: Picture, folds: PictureNoteFolds? = nil) {
        pictures = [picture]
        self.folds = folds
    }

    var current: Picture { pictures[currentIndex] }

    /// Whether the note shows the current picture once, so that taking it out of the note can mean only that one.
    var showsCurrentOnce: Bool { !filesShownTwice.contains(current.fileLocation) }

    /// "3 of 7", nil with a single picture.
    var positionText: String? { NotePictureEmbeds.positionText(index: currentIndex, count: pictures.count) }

    /// Whether this gallery was opened on, or has swiped to, the file at `fileLocation`.
    func shows(_ fileLocation: URL) -> Bool {
        current.fileLocation.standardizedFileURL == fileLocation.standardizedFileURL
    }

    /// Shows the picture at `index`, when there is one.
    func show(index: Int) {
        guard pictures.indices.contains(index), index != currentIndex else { return }
        currentIndex = index
        if let path = current.path { currentPictureDidChange?(path) }
    }

    /// Whether there is a picture `offset` places on from the one shown.
    func canStep(by offset: Int) -> Bool { pictures.indices.contains(currentIndex + offset) }

    /// Shows the picture `offset` places on, as the Mac's zoom does with its arrows and the arrow keys; false at the first
    /// or the last. A video stepped away from pauses in the note's player; one the zoom closes on plays on in the note.
    @discardableResult func step(by offset: Int) -> Bool {
        guard canStep(by: offset) else { return false }
        if current.isVideo { mediaPlayers?.existingPlayback(for: current.fileLocation)?.player.pause() }
        show(index: currentIndex + offset)
        return true
    }

    /// Takes in the note's pictures in reading order. The picture shown stays shown, at its place
    /// among them; when the note does not embed it (it came from an embedded note, or its link was left on a name the file
    /// had before), the pictures stay as they are and only learn their places.
    func takeNotePictures(_ notePictures: [Picture]) {
        filesShownTwice = Set(Dictionary(grouping: notePictures, by: \.fileLocation).filter { _, embeds in embeds.count > 1 }.keys)
        let distinctPictures = Self.distinctByFile(notePictures)
        guard let index = distinctPictures.firstIndex(where: { picture in picture.fileLocation == current.fileLocation }) else {
            pictures = pictures.map { picture in
                picture.embedded(at: distinctPictures.first { found in found.fileLocation == picture.fileLocation }?.noteLocation)
            }
            return
        }
        pictures = distinctPictures
        currentIndex = index
    }

    /// Goes on showing files that got another place.
    func follow(_ moves: [PictureFileMove]) {
        guard !moves.isEmpty else { return }
        pictures = pictures.map { picture in picture.following(moves) }
        filesShownTwice = Set(filesShownTwice.map { file in PictureFileMove.location(file, after: moves) })
        fileMoves += moves
    }

    /// Starts finding the note's pictures in its text, in place of a search still running.
    func readNotePictures(noteText: String, root: URL, resolve: @escaping (NotePictureEmbed) async -> VaultPath?) {
        reading?.cancel()
        reading = Task { [weak self] in await self?.loadNotePictures(noteText: noteText, root: root, resolve: resolve) }
    }

    /// Finds the pictures and videos of a note's text and takes them in: the text is read away from
    /// the main thread, and each embed resolved as the note resolves its links.
    func loadNotePictures(noteText: String, root: URL, resolve: (NotePictureEmbed) async -> VaultPath?) async {
        let embeds = await Task.detached(priority: .userInitiated) { NotePictureEmbeds.media(inNoteText: noteText) }.value
        var notePictures: [Picture] = []
        for embed in embeds {
            guard !Task.isCancelled else { return }
            guard let path = await resolve(embed), let fileLocation = try? path.url(in: root) else { continue } // Missing: not shown.
            notePictures.append(Picture(path: path, fileLocation: fileLocation, noteLocation: embed.location))
        }
        guard !Task.isCancelled else { return }
        takeNotePictures(notePictures)
    }

    /// The pictures with each file once, where it comes first.
    static func distinctByFile(_ pictures: [Picture]) -> [Picture] {
        var seenFiles: Set<URL> = []
        return pictures.filter { picture in seenFiles.insert(picture.fileLocation).inserted }
    }
}

/// The folds of a note a picture can hide in: folded headings and list items, and collapsed callouts.
@MainActor
struct PictureNoteFolds {
    /// What was unfolded to show a picture, to fold it again when the viewer moves on to another.
    struct Unfolded: Equatable {
        var headingKeys: Set<String> = []
        var calloutKeys: [String] = []
        var isEmpty: Bool { headingKeys.isEmpty && calloutKeys.isEmpty }
    }

    /// Unfolds what hides the note's text at an offset, and says what it unfolded.
    let unfold: (Int) -> Unfolded
    /// Folds again what `unfold` opened.
    let refold: (Unfolded) -> Void

    /// The folds of a note open in `session`, whose callouts' expansion `calloutFolds` keeps.
    static func note(_ session: MarkdownSession, calloutFolds: CalloutFoldStore) -> PictureNoteFolds {
        let notePath = session.path.rawValue
        return PictureNoteFolds(unfold: { [weak session] location in
            guard let session else { return Unfolded() }
            let foldedBefore = session.foldedKeys
            session.unfold(toShow: HeadingScrollRequest(anchor: "", textRange: NSRange(location: location, length: 0)))
            let calloutKeys = CalloutFoldKeys.collapsedCalloutKeys(hiding: location, in: session.text, calloutExpansion: calloutFolds.expansion(for: notePath),
                                                                    device: SettingsDevice.current.calloutDevice)
            for key in calloutKeys { calloutFolds.setExpanded(true, notePath: notePath, key: key) }
            return Unfolded(headingKeys: foldedBefore.subtracting(session.foldedKeys), calloutKeys: calloutKeys)
        }, refold: { [weak session] unfolded in
            session?.foldedKeys.formUnion(unfolded.headingKeys)
            for key in unfolded.calloutKeys { calloutFolds.setExpanded(false, notePath: notePath, key: key) }
        })
    }
}

extension PictureGallery {
    /// The viewer's pictures for a picture tapped in the note open in `session`: the phone's and the iPad's gallery swipes
    /// through them, the Mac's zoom steps through them with its arrows. The note's other pictures are found after
    /// the viewer opens, each embed resolved by `resolve` (a target and whether it is a wikilink),
    /// and `showPicture` tells the window which one is shown as the pages turn.
    static func forNote(_ session: MarkdownSession, opening path: VaultPath, root: URL?, calloutFolds: CalloutFoldStore,
                        resolve: @escaping (String, Bool) async -> VaultPath?, showPicture: @escaping (VaultPath) -> Void) -> PictureGallery? {
        guard let root, let fileLocation = try? path.url(in: root) else { return nil } // No file: no viewer.
        let gallery = PictureGallery(opening: Picture(path: path, fileLocation: fileLocation, noteLocation: nil),
                                     folds: .note(session, calloutFolds: calloutFolds))
        gallery.currentPictureDidChange = showPicture
        gallery.readNotePictures(noteText: session.text, root: root) { embed in await resolve(embed.target, embed.isWiki) }
        return gallery
    }
}

/// The picture zoomed in over the window, and the pictures of the note it was opened from, which
/// the phone's viewer swipes through: kept together in `WorkspaceModel.viewedPicture`, so closing the
/// zoom or opening a picture from a canvas or a file drops the note's pictures with it.
@MainActor
struct ViewedPicture {
    private(set) var path: VaultPath
    /// The note's pictures; nil for a picture opened alone.
    private(set) var gallery: PictureGallery?
    /// The name at the top of the viewer while it is typed.
    let naming = PictureNaming()
    /// The moves of the files shown since the viewer opened, oldest first.
    private(set) var fileMoves: [PictureFileMove] = []

    init(path: VaultPath, gallery: PictureGallery? = nil) {
        self.path = path
        self.gallery = gallery
    }

    /// The same viewer turned to another of its pictures, keeping the note's pictures.
    mutating func turn(to shownPath: VaultPath) {
        path = shownPath
    }

    /// The same viewer after a file or a folder moved: the picture shown, and those beside it, at their new places.
    mutating func followMove(from oldPath: VaultPath, to newPath: VaultPath, root: URL) {
        let shownPaths = Set([path] + (gallery?.pictures.compactMap(\.path) ?? []))
        let moves = shownPaths.compactMap { shownPath -> PictureFileMove? in
            guard shownPath.isInside(oldPath),
                  let movedPath = try? shownPath.replacingPrefix(oldPath, with: newPath), // No place for it: it keeps the path it had.
                  let location = try? shownPath.url(in: root), let movedLocation = try? movedPath.url(in: root) // Outside the vault: so too.
            else { return nil }
            return PictureFileMove(from: shownPath, to: movedPath, fromLocation: location, toLocation: movedLocation)
        }
        guard !moves.isEmpty else { return }
        path = PictureFileMove.path(path, after: moves)
        fileMoves += moves
        gallery?.follow(moves)
    }
}
