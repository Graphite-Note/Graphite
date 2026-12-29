/**
 * File: ImageZoomOverlay.swift
 * ----------------------------
 * Layer: UI
 * Description: Shows a picture of a note zoomed in over the window, as Obsidian's image zoom does, with arrows to step
 *              through the note's other pictures and videos; the phone and the iPad show the gallery in its place
 *              (`PictureViewerKind`).
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// A picture shown over the whole window on a dark backdrop, fitted to the window, with its
/// file name at the top and a close button, as Obsidian zooms into an image. It replaces a
/// separate full-screen viewer or Quick Look window: the note stays where it was behind it.
/// Pinch, double-tap (double-click on the Mac) and the trackpad zoom further; Escape, the
/// close button or a tap on the picture while it is fitted closes it. Opened from a note, its arrows
/// and the Left and Right Arrow keys step through the note's other pictures and videos (asked
/// 2026-12-09: the Mac has no swipe, so small left and right buttons). A video plays in the note's
/// player of it (`ZoomedVideo`).
struct ImageZoomOverlay: View {
    let location: URL
    let title: String
    /// Opens the drawing editor over the picture; nil where the picture cannot be drawn on.
    var drawOnImage: (() -> Void)?
    /// The pictures of the note the picture was opened from, which the gallery swipes through; nil
    /// shows the picture alone.
    var gallery: PictureGallery?
    /// Takes the picture shown out of its note, or deletes its file; nil where neither can be done.
    var removal: PictureViewerRemoval?
    /// What the picture's name offers; nil shows the name alone.
    var naming: PictureViewerNaming?
    let close: () -> Void
    #if canImport(UIKit)
    /// The picture alone, for the gallery when it was not opened from a note.
    @State private var singlePictureGallery: PictureGallery
    #endif
    /// The appearance of the note behind the zoom, which itself is dark.
    @Environment(\.colorScheme) private var noteColorScheme
    @State private var picture: ZoomedPictureContent?
    /// The file `picture` was read from: stepping on shows no picture but the one stepped to.
    @State private var imageLocation: URL?
    /// How many files had moved when `picture` was read (`PictureViewerNaming.fileMoves`).
    @State private var moveCountWhenRead = 0
    @State private var message: String?
    /// The zoom takes the keyboard from the note behind it, so Escape closes it and typing
    /// does not reach the note.
    @FocusState private var hasKeyboardFocus: Bool

    init(location: URL, title: String, drawOnImage: (() -> Void)? = nil, gallery: PictureGallery? = nil,
         removal: PictureViewerRemoval? = nil, naming: PictureViewerNaming? = nil, close: @escaping () -> Void) {
        self.location = location
        self.title = title
        self.drawOnImage = drawOnImage
        self.gallery = gallery
        self.removal = removal
        self.naming = naming
        self.close = close
        #if canImport(UIKit)
        _singlePictureGallery = State(initialValue: PictureGallery(opening: PictureGallery.Picture(path: nil, fileLocation: location, noteLocation: nil)))
        #endif
    }

    /// The largest side decoded, so a huge photo is sharp when zoomed without holding its
    /// full size in memory.
    static let maximumPixelDimension = 4096

    /// Which viewer this device shows.
    @MainActor private static var viewerKind: PictureViewerKind { PictureViewerKind.shown(on: SettingsDevice.current) }

    /// How the zoom comes and goes: the gallery zooms the picture out of the note and back
    /// itself; elsewhere the zoom fades.
    @MainActor static var transition: AnyTransition { viewerKind == .gallery ? .identity : .opacity }

    /// A video of the note, which plays in the zoom.
    private var isVideo: Bool { NotePictureEmbeds.videoFileExtensions.contains(location.pathExtension.lowercased()) }

    /// The note's pictures the zoom steps through: nil for a picture shown alone or a note with one picture.
    private var steppedGallery: PictureGallery? {
        guard let gallery, gallery.pictures.count > 1, gallery.shows(location) else { return nil }
        return gallery
    }

    var body: some View {
        #if canImport(UIKit)
        if Self.viewerKind == .gallery {
            PictureGalleryOverlay(gallery: galleryShown, drawOnImage: drawOnImage, removal: removal, naming: naming,
                                  isNoteDark: noteColorScheme == .dark, close: close)
                .onChange(of: fileMoves) { followedMoves, moves in singlePictureGallery.follow(Array(moves.dropFirst(followedMoves.count))) }
        } else {
            zoom
        }
        #else
        zoom
        #endif
    }

    #if canImport(UIKit)
    /// The note's pictures when the picture shown is one of them, otherwise the picture alone.
    private var galleryShown: PictureGallery {
        if let gallery, gallery.shows(location) { return gallery }
        return singlePictureGallery
    }
    #endif

    /// Whether the picture's name is a field, which the keys belong to.
    private var isNaming: Bool { naming?.model.isUnderWay == true }

    /// Escape and the Close button: back to the name while it is typed, else back to the note.
    private func closeOrCancelNaming() {
        if let naming, naming.model.isUnderWay { naming.model.cancel() } else { close() }
    }

    /// The picture fitted over the window, as the Mac shows it.
    private var zoom: some View {
        ZStack {
            Color.black.opacity(0.92)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            shownFile
            PictureNamingCatcher(naming: naming)
        }
        .overlay(alignment: .top) { titleBar }
        .overlay(alignment: .bottom) { PictureRenameUndoBar(naming: naming) }
        .overlay(alignment: .leading) { stepButton(by: -1) }
        .overlay(alignment: .trailing) { stepButton(by: 1) }
        .environment(\.colorScheme, .dark)
        .accessibilityAddTraits(.isModal)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboardFocus)
        .onKeyPress(.escape) {
            closeOrCancelNaming()
            return .handled
        }
        .onKeyPress(.leftArrow) { step(by: -1) ? .handled : .ignored }
        .onKeyPress(.rightArrow) { step(by: 1) ? .handled : .ignored }
        .onAppear { if !isNaming { hasKeyboardFocus = true } }
        .onChange(of: isNaming) { _, isNaming in if !isNaming { hasKeyboardFocus = true } }
        #if os(macOS)
        .background { PaletteKeyboardReturn(hasKeyboardWithoutField: true) }
        #endif
        .task(id: location) { await loadImage() }
    }

    /// The video, the picture once read, why it cannot be shown, or a spinner while it is read.
    @ViewBuilder private var shownFile: some View {
        if isVideo {
            ZoomedVideo(location: location, mediaPlayers: gallery?.mediaPlayers)
                .padding(.vertical, 64)
                .padding(.horizontal, 72)
        } else if let picture, isPictureOfLocationRead {
            ZoomedPicture(image: picture.image, isOnWhite: picture.isOnWhite(isNoteDark: noteColorScheme == .dark), closeWhenTappedFitted: close)
                .ignoresSafeArea()
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isImage)
        } else if let message {
            ContentUnavailableView("Can't Show This Image", systemImage: "photo", description: Text(message))
        } else {
            ProgressView().controlSize(.large)
        }
    }

    /// Whether `picture` is the file shown, under the name it had when it was read or the one it has now.
    private var isPictureOfLocationRead: Bool {
        imageLocation.map { readLocation in PictureFileMove.location(readLocation, after: fileMoves.dropFirst(moveCountWhenRead)) } == location
    }

    private var fileMoves: [PictureFileMove] { naming?.fileMoves ?? [] }

    /// Reads the picture shown, sized for the screen; a video plays from its file instead. One that was only renamed stays.
    private func loadImage() async {
        message = nil
        guard !isVideo, !isPictureOfLocationRead else { return }
        do {
            let readLocation = location, moveCount = fileMoves.count
            let readPicture = try await ZoomedPictureContent.load(from: readLocation, maximumPixelDimension: Self.maximumPixelDimension)
            // A large picture stepped past goes on being read, and can end after the one stepped to.
            guard !Task.isCancelled else { return }
            picture = readPicture
            imageLocation = readLocation
            moveCountWhenRead = moveCount
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }

    /// Shows the note's picture `offset` places on (`PictureGallery.step(by:)`); false for a picture alone.
    @discardableResult private func step(by offset: Int) -> Bool {
        guard !isNaming else { return false } // The arrow keys move in the name's field.
        return steppedGallery?.step(by: offset) ?? false
    }

    /// The arrow to the previous or the next picture, at the side of the window; hidden at the first or the last.
    @ViewBuilder private func stepButton(by offset: Int) -> some View {
        if let gallery = steppedGallery, !isNaming {
            let isPrevious = offset < 0
            let hasPicture = gallery.canStep(by: offset)
            Button(isPrevious ? "Previous" : "Next", systemImage: isPrevious ? "chevron.left" : "chevron.right") { step(by: offset) }
                .labelStyle(.iconOnly)
                .buttonStyle(ImageZoomBarButtonStyle())
                .help(isPrevious ? "Previous (←)" : "Next (→)")
                .disabled(!hasPicture)
                .opacity(hasPicture ? 1 : 0)
                .padding(.horizontal, 16)
        }
    }

    /// The file name in the middle, the actions at the right.
    private var titleBar: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            if let drawOnImage, !isNaming {
                Button("Draw on Image", systemImage: "pencil.tip.crop.circle.badge.plus", action: drawOnImage)
                    .labelStyle(.iconOnly)
                    .help("Draw on Image")
            }
            if let removal, !isNaming {
                PictureViewerMoreMenu(removal: removal)
                    .help("More")
            }
            Button(isNaming ? "Cancel Rename" : "Close", systemImage: "xmark", action: closeOrCancelNaming)
                .labelStyle(.iconOnly)
                .keyboardShortcut(.cancelAction)
                .help(isNaming ? "Cancel Rename (Esc)" : "Close (Esc)")
        }
        .buttonStyle(ImageZoomBarButtonStyle())
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                PictureNameTitle(name: title, positionText: steppedGallery?.positionText, naming: naming)
                if let naming { NoticeBanner(notice: naming.notice) }
            }
            .padding(.horizontal, 158)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

/// The viewer's More button, which holds what takes the picture away: two taps, as a button for it on the picture would be hit
/// while swiping or zooming.
struct PictureViewerMoreMenu: View {
    let removal: PictureViewerRemoval

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            // iOS opens the menu over its button, so its first row lands under the finger: a title there takes the second tap
            // of a double tap, which removed the picture.
            Section("Picture in This Note") {
                if let remove = removal.remove {
                    Button(PictureRemovalActions.removeTitle, systemImage: PictureRemovalActions.removeSymbol, action: remove)
                    Divider()
                }
                Button(PictureRemovalActions.deleteTitle, systemImage: PictureRemovalActions.deleteSymbol, role: .destructive, action: removal.delete)
            }
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .menuOrder(.fixed)
    }
}

/// A round button on the dark backdrop.
private struct ImageZoomBarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.3 : 0.16)))
            .contentShape(Circle())
    }
}

/// A video of the note in the zoom, playing with the system's controls in the note's player of it, so it goes on from where
/// the note left it and plays on in the note when the zoom closes on it. A video only the cloud has is downloaded first,
/// and its player counted with the window's videos, as the embed's is (`EmbeddedMediaPlayer.preparedPlayback`).
private struct ZoomedVideo: View {
    let location: URL
    let mediaPlayers: ReadingMediaPlayers?
    @Environment(\.videoDownloads) private var videoDownloads
    @State private var playback: EmbeddedMediaPlayback?
    @State private var aspectRatio = EmbeddedVideoPoster.defaultAspectRatio
    @State private var cannotPlay = false

    var body: some View {
        Group {
            if let playback {
                SystemVideoPlayer(player: playback.player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .accessibilityLabel(location.lastPathComponent)
            } else if cannotPlay {
                ContentUnavailableView("Can't Play This Video", systemImage: "video.slash")
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .task(id: location) {
            playback = nil
            cannotPlay = false
            guard let newPlayback = await preparedPlayback(), !Task.isCancelled else { return }
            playback = newPlayback
            newPlayback.play()
        }
    }

    private func preparedPlayback() async -> EmbeddedMediaPlayback? {
        var poster = await EmbeddedVideoPosters.shared.poster(for: location)
        aspectRatio = poster.aspectRatio
        if let kept = mediaPlayers?.existingPlayback(for: location) { return kept }
        if poster.availability == .inCloud || EmbeddedMediaDownload.isNotDownloaded(location) {
            await EmbeddedMediaDownload.makeLocal(location, evenWhenDownloaded: true)
            poster = await EmbeddedVideoPosters.shared.poster(for: location, wasJustDownloaded: true)
            aspectRatio = poster.aspectRatio
        }
        guard !Task.isCancelled else { return nil }
        guard poster.availability == .playable else {
            cannotPlay = true
            return nil
        }
        let newPlayback = mediaPlayers?.playback(for: location) ?? EmbeddedMediaPlayback(location: location)
        if videoDownloads?.offloadsWhenReleased(location) == true { newPlayback.offloadsWhenReleased = true }
        videoDownloads?.register(newPlayback)
        return newPlayback
    }
}

#if canImport(UIKit)
/// The picture in a scroll view that pinches and double-taps to zoom.
private struct ZoomedPicture: UIViewRepresentable {
    let image: CGImage
    /// Whether a white page is behind the picture (`PicturePage`).
    let isOnWhite: Bool
    let closeWhenTappedFitted: () -> Void

    func makeUIView(context: Context) -> ZoomingImageScrollView {
        let scrollView = ZoomingImageScrollView()
        scrollView.backgroundColor = .clear
        // Fitted to the window, a small picture too, as Obsidian's zoom shows it.
        scrollView.enlargesToFit = true
        scrollView.image = UIImage(cgImage: image)
        scrollView.showsWhitePage = isOnWhite
        scrollView.singleTapWhileFitted = closeWhenTappedFitted
        return scrollView
    }

    func updateUIView(_ scrollView: ZoomingImageScrollView, context: Context) {
        if scrollView.image?.cgImage !== image { scrollView.image = UIImage(cgImage: image) }
        scrollView.showsWhitePage = isOnWhite
        scrollView.singleTapWhileFitted = closeWhenTappedFitted
    }
}
#else
/// The picture in a scroll view that magnifies with a pinch or a double-click.
private struct ZoomedPicture: View {
    let image: CGImage
    /// Whether a white page is behind the picture (`PicturePage`).
    let isOnWhite: Bool
    let closeWhenTappedFitted: () -> Void

    var body: some View {
        MagnifyingImageView(image: image, isOnWhite: isOnWhite, singleClickWhileFitted: closeWhenTappedFitted, enlargesToFit: true)
    }
}
#endif
