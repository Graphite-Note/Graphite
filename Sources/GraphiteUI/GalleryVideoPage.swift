/**
 * File: GalleryVideoPage.swift
 * ----------------------------
 * Layer: UI
 * Description: A video among the pages of the picture viewer of the phone and the iPad: its poster, then the system's player,
 *              which plays it while it is the page shown, so a video full screen swipes on to the note's other pictures and
 *              videos.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 28/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// A page of the picture viewer (`PictureGalleryView`): a picture that zooms, or a video that plays.
@MainActor
protocol PictureGalleryPage: UIView {
    /// Not zoomed in: a horizontal swipe turns the page and a pull down closes the viewer.
    var isFitted: Bool { get }
    /// What the page shows, for the picture that travels into the note as the viewer closes or follows a finger pulling
    /// it down; nil until it is read.
    var stillImage: UIImage? { get }
    /// Where the page shows its picture or video, in `view`'s coordinates.
    func shownImageFrame(in view: UIView) -> CGRect
    /// The page became the one shown (after the swipe settled), or another one did.
    func showsAsCurrent(_ isCurrent: Bool)
}

extension ZoomingImageScrollView: PictureGalleryPage {
    var stillImage: UIImage? { image }
    func showsAsCurrent(_ isCurrent: Bool) {}

    /// Says that the page's file cannot be read as a picture.
    func showFailure() {
        let label = UILabel()
        label.text = "Can't Show This Image"
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.sizeToFit()
        label.center = CGPoint(x: bounds.midX, y: bounds.midY)
        addSubview(label)
    }
}

/// A video page: the video's poster until the page is the one shown, then the system's player with its controls, playing.
/// A video only the cloud has is downloaded first. Turning to another page pauses it; the page leaving the viewer lets
/// its player go. A video plays in the note's player of it (`MarkdownSession.mediaPlayers`), or in the embed's own for the
/// video the viewer was opened on, so it goes on from where it was and the note's player shows where it stopped.
@MainActor
final class GalleryVideoPage: UIView, PictureGalleryPage {
    let fileLocation: URL
    private let openedPlayback: EmbeddedMediaPlayback?
    private weak var videoDownloads: VideoDownloads?
    private let mediaPlayers: ReadingMediaPlayers?
    private let posterView = UIImageView()
    private let statusLabel = UILabel()
    private var playerController: UIViewController?
    /// The video's player while the page has one.
    private(set) var playback: EmbeddedMediaPlayback?
    private var poster: EmbeddedVideoPoster?
    private var preparation: Task<Void, Never>?
    /// The page is the one shown, so its video plays.
    private(set) var isCurrent = false

    init(frame: CGRect, fileLocation: URL, openedPlayback: EmbeddedMediaPlayback?, videoDownloads: VideoDownloads?, mediaPlayers: ReadingMediaPlayers? = nil) {
        self.fileLocation = fileLocation
        self.openedPlayback = openedPlayback?.plays(fileLocation) == true ? openedPlayback : nil
        self.videoDownloads = videoDownloads
        self.mediaPlayers = mediaPlayers
        super.init(frame: frame)
        backgroundColor = .clear
        posterView.contentMode = .scaleAspectFit
        posterView.accessibilityIgnoresInvertColors = true
        addSubview(posterView)
        statusLabel.textColor = .secondaryLabel
        statusLabel.font = .preferredFont(forTextStyle: .headline)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        addSubview(statusLabel)
        isAccessibilityElement = false
        Task { [weak self] in await self?.readPoster() }
    }

    required init?(coder: NSCoder) { nil }

    var isFitted: Bool { true }
    var stillImage: UIImage? { posterView.image }

    func shownImageFrame(in view: UIView) -> CGRect {
        convert(Self.videoFrame(aspectRatio: poster?.aspectRatio ?? EmbeddedVideoPoster.defaultAspectRatio, in: bounds), to: view)
    }

    /// Where a video of `aspectRatio` (width over height) is drawn in `bounds`: as large as fits, in the middle.
    static func videoFrame(aspectRatio: CGFloat, in bounds: CGRect) -> CGRect {
        guard aspectRatio > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let width = min(bounds.width, bounds.height * aspectRatio)
        let height = width / aspectRatio
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        posterView.frame = Self.videoFrame(aspectRatio: poster?.aspectRatio ?? EmbeddedVideoPoster.defaultAspectRatio, in: bounds)
        statusLabel.frame = bounds.insetBy(dx: 24, dy: 0)
        playerController?.view.frame = bounds
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { letGoOfPlayer() }
    }

    func showsAsCurrent(_ isCurrent: Bool) {
        guard isCurrent != self.isCurrent else { return }
        self.isCurrent = isCurrent
        if isCurrent {
            preparation?.cancel()
            preparation = Task { [weak self] in await self?.play() }
        } else {
            preparation?.cancel()
            preparation = nil
            playback?.player.pause()
        }
    }

    /// Lets the video's player go as the viewer closes. The video shown plays on in the note, as a video left full screen
    /// does (`keepsPlaying`); another is paused.
    func letGoOfPlayer(keepsPlaying: Bool = false) {
        preparation?.cancel()
        preparation = nil
        isCurrent = false
        if !keepsPlaying { playback?.player.pause() }
        playerController?.willMove(toParent: nil)
        playerController?.view.removeFromSuperview()
        playerController?.removeFromParent()
        playerController = nil
        playback = nil
    }

    // MARK: Poster and player

    private func readPoster() async {
        let readPoster = await EmbeddedVideoPosters.shared.poster(for: fileLocation)
        show(readPoster)
    }

    private func show(_ readPoster: EmbeddedVideoPoster) {
        poster = readPoster
        posterView.image = readPoster.image.map { image in UIImage(cgImage: image) }
        switch readPoster.availability {
        case .unplayable: statusLabel.text = "Can't Play This Video"
        case .inCloud, .playable: statusLabel.text = nil
        }
        setNeedsLayout()
    }

    /// Plays the video in the system's player over the poster, downloading it first when only the cloud has it.
    private func play() async {
        if playback == nil {
            guard let newPlayback = await preparedPlayback(), !Task.isCancelled, isCurrent else { return }
            playback = newPlayback
            showPlayer(of: newPlayback)
        }
        playback?.play()
    }

    /// The video's player once its file is here: the embed's own for the video the viewer was opened on, else the note's
    /// player of it, else a new one. Nil when the file stays in the cloud or cannot be played.
    private func preparedPlayback() async -> EmbeddedMediaPlayback? {
        if let openedPlayback { return openedPlayback }
        if let kept = mediaPlayers?.existingPlayback(for: fileLocation) { return kept }
        if poster == nil { await readPoster() }
        if poster?.availability == .inCloud || EmbeddedMediaDownload.isNotDownloaded(fileLocation) {
            statusLabel.text = "Downloading from \(EmbeddedMediaDownload.cloudName(of: fileLocation))…"
            await EmbeddedMediaDownload.makeLocal(fileLocation, evenWhenDownloaded: true)
            show(await EmbeddedVideoPosters.shared.poster(for: fileLocation, wasJustDownloaded: true))
        }
        guard poster?.availability == .playable else { return nil }
        let newPlayback = mediaPlayers?.playback(for: fileLocation) ?? EmbeddedMediaPlayback(location: fileLocation)
        if videoDownloads?.offloadsWhenReleased(fileLocation) == true { newPlayback.offloadsWhenReleased = true }
        videoDownloads?.register(newPlayback)
        return newPlayback
    }

    /// Shows the system's player, with its controls, in the page, as a child of the view controller the viewer is in.
    private func showPlayer(of playback: EmbeddedMediaPlayback) {
        let controller = SystemVideoPlayerController.make(playing: playback.player)
        let parent = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { responder in responder as? UIViewController }.first
        parent?.addChild(controller)
        controller.view.frame = bounds
        addSubview(controller.view)
        controller.didMove(toParent: parent)
        playerController = controller
    }
}
#endif
