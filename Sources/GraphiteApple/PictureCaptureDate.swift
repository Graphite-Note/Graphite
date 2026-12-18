/**
 * File: PictureCaptureDate.swift
 * ------------------------------
 * Layer: Apple
 * Description: Whether a picture's bytes record when it was taken, read from its metadata without decoding its pixels.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import Foundation
import ImageIO

/// When a picture was taken, as its own bytes record it. The photo library reads that date itself, with the time zone
/// the camera wrote, so Save All Images to Photos gives a date only to a picture that records none.
public enum PictureCaptureDate {
    /// Whether `pictureData` records a date the photo library reads: Exif's original or digitized time, or TIFF's date
    /// (all three seen read by Photos in an iOS 27.2 simulator, 2026-12-18). Only the metadata is read, never the pixels.
    public static func isRecorded(in pictureData: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(pictureData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return false } // Bytes ImageIO cannot read record no date it can see: the photo library decides.
        // Asked through the metadata, which finds a date wherever the file keeps it: the Mac's ImageIO leaves a JPEG's TIFF
        // date out of the picture's properties (seen 2026-12-18) and shows it only here.
        let dateProperties = [(kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal),
                              (kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeDigitized),
                              (kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFDateTime)]
        return dateProperties.contains { dictionary, property in
            CGImageMetadataCopyTagMatchingImageProperty(metadata, dictionary, property) != nil
        }
    }
}
