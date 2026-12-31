/**
 * File: PictureGalleryOverlay.swift
 * ---------------------------------
 * Layer: UI
 * Description: The picture viewer of the phone and the iPad over the window: the pages of pictures, with Close, the picture's name,
 *              "3 of 7", Draw on Image and More above them, and the decoding of the pictures around the one shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore
import GraphiteApple

/// The pictures of a note over the whole window on the phone and the iPad (`PictureGalleryView`), with its
/// buttons at the top, 44 points each. Escape and the close button zoom the picture back into
/// the note; the arrow keys turn the pages.
struct PictureGalleryOverlay: View {
    let gallery: PictureGallery
    /// Opens the drawing editor over the picture shown; nil where it cannot be drawn on.
    var drawOnImage: (() -> Void)?
    /// Takes the picture shown out of its note, or deletes its file; nil where neither can be done.
    var removal: PictureViewerRemoval?
    /// What the picture's name offers; nil shows the name alone.
    var naming: PictureViewerNaming?
    /// Whether the note behind the viewer is dark, which itself always is.
    let isNoteDark: Bool
    let close: () -> Void
    @State private var viewer = PictureViewerReference()
    @FocusState private var hasKeyboardFocus: Bool

    /// The side of each button, the smallest target a finger hits surely.
    static let buttonSide: CGFloat = 44

    /// Whether the picture's name is a field, which the keys belong to.
    private var isNaming: Bool { naming?.model.isUnderWay == true }

    var body: some View {
        PictureGalleryRepresentable(gallery: gallery, viewer: viewer, isNoteDark: isNoteDark, close: close)
            .ignoresSafeArea()
            .overlay { PictureNamingCatcher(naming: naming) }
            .overlay(alignment: .top) { topBar }
            .overlay(alignment: .bottom) { PictureRenameUndoBar(naming: naming).opacity(gallery.chromeOpacity) }
            .environment(\.colorScheme, .dark)
            .accessibilityAddTraits(.isModal)
            .focusable()
            .focusEffectDisabled()
            .focused($hasKeyboardFocus)
            .onKeyPress(.escape) {
                closeOrCancelNaming()
                return .handled
            }
            .onKeyPress(.leftArrow) {
                guard !isNaming else { return .ignored }
                viewer.view?.turnPage(by: -1)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard !isNaming else { return .ignored }
                viewer.view?.turnPage(by: 1)
                return .handled
            }
            .onAppear { if !isNaming { hasKeyboardFocus = true } }
            .onChange(of: isNaming) { _, isNaming in if !isNaming { hasKeyboardFocus = true } }
    }

    /// Escape and the Close button: back to the name while it is typed, else back to the note.
    private func closeOrCancelNaming() {
        if let naming, naming.model.isUnderWay { naming.model.cancel() } else { viewer.view?.closeToNote() }
    }

    /// Close at the left, the picture's name and its place among the note's in the middle, Draw on Image and More at the right.
    /// The name's field has the room of the two.
    private var topBar: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Button(isNaming ? "Cancel Rename" : "Close", systemImage: "xmark", action: closeOrCancelNaming)
                    .keyboardShortcut(.cancelAction)
                    .labelStyle(.iconOnly)
                    .buttonStyle(PictureViewerButtonStyle())
                PictureNameTitle(name: gallery.current.fileLocation.lastPathComponent, positionText: gallery.positionText, naming: naming)
                    .frame(maxWidth: .infinity)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                if !isNaming { actionButtons.labelStyle(.iconOnly).buttonStyle(PictureViewerButtonStyle()) }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            if let naming { NoticeBanner(notice: naming.notice) }
        }
        .opacity(gallery.chromeOpacity)
        .allowsHitTesting(gallery.chromeOpacity > 0.5)
    }

    @ViewBuilder private var actionButtons: some View {
        if let drawOnImage {
            Button("Draw on Image", systemImage: "pencil.tip.crop.circle.badge.plus", action: drawOnImage)
        }
        if let removal { PictureViewerMoreMenu(removal: removal) }
        if drawOnImage == nil, removal == nil {
            // Keeps the name in the middle.
            Color.clear.frame(width: Self.buttonSide, height: Self.buttonSide).accessibilityHidden(true)
        }
    }
}

/// A round button on the dark backdrop, 44 points across.
private struct PictureViewerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            // The symbol stays inside its circle at the largest text sizes; the circle is the target.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(.white)
            .frame(width: PictureGalleryOverlay.buttonSide, height: PictureGalleryOverlay.buttonSide)
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.3 : 0.16)))
            .contentShape(Circle())
    }
}

/// The viewer's UIKit view, for the buttons and keys above it.
@MainActor
final class PictureViewerReference {
    weak var view: PictureGalleryView?
}

private struct PictureGalleryRepresentable: UIViewRepresentable {
    let gallery: PictureGallery
    let viewer: PictureViewerReference
    let isNoteDark: Bool
    let close: () -> Void

    func makeUIView(context: Context) -> PictureGalleryView {
        let view = PictureGalleryView(gallery: gallery, isNoteDark: isNoteDark, close: close)
        viewer.view = view
        return view
    }

    func updateUIView(_ view: PictureGalleryView, context: Context) {
        view.close = close
        // Read here so the view hears when the note's pictures are found.
        _ = gallery.pictures
        view.picturesDidChange()
    }
}

/// The decoded pictures around the one shown: each file decoded once, away from the main thread,
/// at most `ImageZoomOverlay.maximumPixelDimension` on its longer side, and dropped once the
/// viewer has moved two pages away.
@MainActor
final class PictureGalleryImages {
    private var picturesByFile: [URL: ZoomedPictureContent] = [:]
    private var loadsByFile: [URL: Load] = [:]
    /// A decoding under way, and who waits for it.
    private struct Load {
        let task: Task<Void, Never>
        var completion: (ZoomedPictureContent?) -> Void
    }
    /// Files whose decoding failed, which are not tried again while the viewer is open.
    private var failedFiles: Set<URL> = []
    private let decode: (URL) async throws -> ZoomedPictureContent

    /// - Parameter decode: Decodes a file, away from the main thread.
    init(decode: @escaping (URL) async throws -> ZoomedPictureContent = { fileLocation in
        try await ZoomedPictureContent.load(from: fileLocation, maximumPixelDimension: ImageZoomOverlay.maximumPixelDimension)
    }) {
        self.decode = decode
    }

    func picture(at fileLocation: URL) -> ZoomedPictureContent? { picturesByFile[fileLocation] }

    /// Decodes a file unless it is decoded or decoding, and hands the result to `completion`: the
    /// picture, or nil when it cannot be decoded. A page made anew while its file is decoding, as the pages are when the
    /// note's pictures are found, waits for that decoding in place of the page before it.
    func load(_ fileLocation: URL, completion: @escaping (ZoomedPictureContent?) -> Void) {
        if let picture = picturesByFile[fileLocation] { return completion(picture) }
        if failedFiles.contains(fileLocation) { return completion(nil) }
        guard loadsByFile[fileLocation] == nil else {
            loadsByFile[fileLocation]?.completion = completion
            return
        }
        let task = Task { [weak self, decode] in
            let picture = try? await decode(fileLocation) // nil: "Can't Show This Image".
            guard !Task.isCancelled, let self else { return }
            let load = self.loadsByFile.removeValue(forKey: fileLocation)
            if let picture { self.picturesByFile[fileLocation] = picture } else { self.failedFiles.insert(fileLocation) }
            load?.completion(picture)
        }
        loadsByFile[fileLocation] = Load(task: task, completion: completion)
    }

    /// Keeps what is known of the files under their new places, and decodes again from there what the move cut off.
    func follow(_ moves: [PictureFileMove]) {
        func moved<Kept>(_ kept: [URL: Kept]) -> [URL: Kept] {
            Dictionary(kept.map { file, value in (PictureFileMove.location(file, after: moves), value) }, uniquingKeysWith: { first, _ in first })
        }
        picturesByFile = moved(picturesByFile)
        failedFiles = Set(failedFiles.map { file in PictureFileMove.location(file, after: moves) })
        for (file, load) in loadsByFile {
            let movedFile = PictureFileMove.location(file, after: moves)
            guard movedFile != file else { continue }
            load.task.cancel()
            loadsByFile[file] = nil
            self.load(movedFile, completion: load.completion)
        }
    }

    /// Drops the pictures and decodings of every file but these.
    func keep(only fileLocations: [URL]) {
        let kept = Set(fileLocations)
        picturesByFile = picturesByFile.filter { file, _ in kept.contains(file) }
        for (file, load) in loadsByFile where !kept.contains(file) {
            load.task.cancel()
            loadsByFile[file] = nil
        }
    }
}
#endif
