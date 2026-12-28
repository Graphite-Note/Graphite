/**
 * File: PictureGalleryOverlay.swift
 * ---------------------------------
 * Layer: UI
 * Description: The picture viewer of the phone and the iPad over the window: the pages of pictures, with Close, the picture's name,
 *              "3 of 7", Draw on Image and More above them, and the decoding of the pictures around the one shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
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
    /// Whether the note behind the viewer is dark, which itself always is.
    let isNoteDark: Bool
    let close: () -> Void
    @State private var viewer = PictureViewerReference()
    @FocusState private var hasKeyboardFocus: Bool

    /// The side of each button, the smallest target a finger hits surely.
    static let buttonSide: CGFloat = 44

    var body: some View {
        PictureGalleryRepresentable(gallery: gallery, viewer: viewer, isNoteDark: isNoteDark, close: close)
            .ignoresSafeArea()
            .overlay(alignment: .top) { topBar }
            .environment(\.colorScheme, .dark)
            .accessibilityAddTraits(.isModal)
            .focusable()
            .focusEffectDisabled()
            .focused($hasKeyboardFocus)
            .onKeyPress(.escape) {
                viewer.view?.closeToNote()
                return .handled
            }
            .onKeyPress(.leftArrow) {
                viewer.view?.turnPage(by: -1)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                viewer.view?.turnPage(by: 1)
                return .handled
            }
            .onAppear { hasKeyboardFocus = true }
    }

    /// Close at the left, the picture's name and its place among the note's in the middle, Draw on Image and More at the right.
    private var topBar: some View {
        HStack(spacing: 12) {
            Button("Close", systemImage: "xmark") { viewer.view?.closeToNote() }
                .keyboardShortcut(.cancelAction)
            VStack(spacing: 2) {
                Text(gallery.current.fileLocation.lastPathComponent)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let positionText = gallery.positionText {
                    Text(positionText)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityElement(children: .combine)
            if let drawOnImage {
                Button("Draw on Image", systemImage: "pencil.tip.crop.circle.badge.plus", action: drawOnImage)
            }
            if let removal { PictureViewerMoreMenu(removal: removal) }
            if drawOnImage == nil, removal == nil {
                // Keeps the name in the middle.
                Color.clear.frame(width: Self.buttonSide, height: Self.buttonSide).accessibilityHidden(true)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PictureViewerButtonStyle())
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .opacity(gallery.chromeOpacity)
        .allowsHitTesting(gallery.chromeOpacity > 0.5)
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
    private var loadsByFile: [URL: Task<Void, Never>] = [:]
    /// Files whose decoding failed, which are not tried again while the viewer is open.
    private var failedFiles: Set<URL> = []

    func picture(at fileLocation: URL) -> ZoomedPictureContent? { picturesByFile[fileLocation] }

    /// Decodes a file unless it is decoded or decoding, and hands the result to `completion`: the
    /// picture, or nil when it cannot be decoded.
    func load(_ fileLocation: URL, completion: @escaping (ZoomedPictureContent?) -> Void) {
        if let picture = picturesByFile[fileLocation] { return completion(picture) }
        if failedFiles.contains(fileLocation) { return completion(nil) }
        loadsByFile[fileLocation]?.cancel()
        loadsByFile[fileLocation] = Task { [weak self] in
            let largestSide = ImageZoomOverlay.maximumPixelDimension
            let picture = try? await ZoomedPictureContent.load(from: fileLocation, maximumPixelDimension: largestSide) // nil: "Can't Show This Image".
            guard !Task.isCancelled, let self else { return }
            self.loadsByFile[fileLocation] = nil
            if let picture { self.picturesByFile[fileLocation] = picture } else { self.failedFiles.insert(fileLocation) }
            completion(picture)
        }
    }

    /// Drops the pictures and decodings of every file but these.
    func keep(only fileLocations: [URL]) {
        let kept = Set(fileLocations)
        picturesByFile = picturesByFile.filter { file, _ in kept.contains(file) }
        for (file, load) in loadsByFile where !kept.contains(file) {
            load.cancel()
            loadsByFile[file] = nil
        }
    }
}
#endif
