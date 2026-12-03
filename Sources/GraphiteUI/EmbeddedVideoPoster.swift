/**
 * File: EmbeddedVideoPoster.swift
 * -------------------------------
 * Layer: UI
 * Description: What a video embed shows before it plays: a frame of the video, its shape and its length, read once per
 *              version of the file and kept for the views made again for the same embed; and a video that only iCloud
 *              holds, which is not read until Play downloads it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import AVFoundation
import CoreGraphics
import Foundation

/// A video embed's poster: a frame a little way in, the video's shape and length, or why there is none.
struct EmbeddedVideoPoster: @unchecked Sendable {
    // Sendable by hand only for `image`: a CGImage is immutable once made.
    enum Availability: Equatable {
        case playable
        /// A format the system cannot play, such as WebM.
        case unplayable
        /// The file is in the vault, but only iCloud has its contents: AVFoundation reads such a file as not playable, so
        /// it is not read until Play downloads it.
        case inICloud
    }

    let availability: Availability
    let image: CGImage?
    /// Width over height, as the video is shown.
    let aspectRatio: CGFloat
    let durationSeconds: Double?

    static let defaultAspectRatio: CGFloat = 16 / 9
    static let inICloud = EmbeddedVideoPoster(availability: .inICloud, image: nil, aspectRatio: defaultAspectRatio, durationSeconds: nil)
}

/// The posters of the vault's videos, read once per version of each file. Live Preview makes an embed's view again
/// when it scrolls back into view, when the cursor leaves its line and as the note is edited, and the reading view's
/// rows are made again as they scroll: each view read the file and decoded a frame of it again, and started as a
/// 16:9 box until it had, so a note of many clips kept reading them and its blocks changed height as it scrolled.
final class EmbeddedVideoPosters: @unchecked Sendable {
    // Sendable by hand: NSCache is thread-safe, and the class has no other mutable state.
    static let shared = EmbeddedVideoPosters()

    /// Posters are drawn at most this many pixels across, enough for a note's column on a Retina screen.
    static let maximumPixelDimension: CGFloat = 1280

    private final class Entry {
        let fileModificationDate: Date
        let fileByteCount: Int
        let poster: EmbeddedVideoPoster

        init(fileModificationDate: Date, fileByteCount: Int, poster: EmbeddedVideoPoster) {
            self.fileModificationDate = fileModificationDate; self.fileByteCount = fileByteCount; self.poster = poster
        }
    }

    private let entries = NSCache<NSString, Entry>()

    /// Counted in decoded bytes; NSCache also empties itself when the system runs short of memory.
    init(totalCostLimit: Int = 48 * 1024 * 1024) {
        entries.totalCostLimit = totalCostLimit
    }

    /// The poster last read for the file, which may be older than the file: a view made again shows it in its first
    /// frame, at its size, while `poster(for:)` checks it.
    func lastPoster(for location: URL) -> EmbeddedVideoPoster? {
        entries.object(forKey: Self.key(for: location))?.poster
    }

    /// The file's poster as the file is now: the one kept while the file is unchanged, read from the file otherwise.
    /// A file only iCloud has gives `EmbeddedVideoPoster.inICloud` without being read.
    func poster(for location: URL) async -> EmbeddedVideoPoster {
        // A URL keeps the values it read, and a view keeps its URL: read again, so a changed or downloaded file is seen.
        var currentLocation = location
        currentLocation.removeAllCachedResourceValues()
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        let values = try? currentLocation.resourceValues(forKeys: keys) // Unknown: read, and not kept.
        if values?.ubiquitousItemDownloadingStatus == .notDownloaded { return .inICloud }
        let key = Self.key(for: location)
        let modificationDate = values?.contentModificationDate
        let byteCount = values?.fileSize
        if let modificationDate, let byteCount, let entry = entries.object(forKey: key),
           entry.fileModificationDate == modificationDate, entry.fileByteCount == byteCount {
            return entry.poster
        }
        let poster = await Self.read(location)
        if let modificationDate, let byteCount {
            entries.setObject(Entry(fileModificationDate: modificationDate, fileByteCount: byteCount, poster: poster), forKey: key,
                              cost: poster.image.map { image in image.bytesPerRow * image.height } ?? 1)
        }
        return poster
    }

    /// Reads the video's playability, length, shape and a frame a little way in, which avoids the black or title
    /// frames recordings often start with.
    static func read(_ location: URL) async -> EmbeddedVideoPoster {
        let asset = AVURLAsset(url: location)
        if let isPlayable = try? await asset.load(.isPlayable), !isPlayable { // Unknown: tried as playable.
            return EmbeddedVideoPoster(availability: .unplayable, image: nil, aspectRatio: EmbeddedVideoPoster.defaultAspectRatio, durationSeconds: nil)
        }
        var durationSeconds: Double?
        if let duration = try? await asset.load(.duration), duration.seconds.isFinite { durationSeconds = duration.seconds } // Unknown: no length shown.
        var aspectRatio = EmbeddedVideoPoster.defaultAspectRatio
        if let track = try? await asset.loadTracks(withMediaType: .video).first, // No video track: the default shape.
           let (naturalSize, transform) = try? await track.load(.naturalSize, .preferredTransform) { // Unknown size: the default shape.
            let displayedSize = naturalSize.applying(transform)
            if abs(displayedSize.height) > 0 { aspectRatio = abs(displayedSize.width) / abs(displayedSize.height) }
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumPixelDimension, height: maximumPixelDimension)
        let length = durationSeconds ?? 0
        let posterTime = CMTime(seconds: min(length / 2, max(1, min(length * 0.05, 20))), preferredTimescale: 600)
        let image = try? await generator.image(at: posterTime).image // No frame: the box stays black, with its play button.
        return EmbeddedVideoPoster(availability: .playable, image: image, aspectRatio: aspectRatio, durationSeconds: durationSeconds)
    }

    private static func key(for location: URL) -> NSString {
        location.standardizedFileURL.path as NSString
    }
}
