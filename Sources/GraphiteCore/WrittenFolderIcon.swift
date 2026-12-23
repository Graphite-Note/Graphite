/**
 * File: WrittenFolderIcon.swift
 * -----------------------------
 * Layer: Core
 * Description: The picture a folder last had as its icon in the Finder, remembered on the device, which tells a picture
 *              removed in the Finder from one that has not been written there yet.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// The files behind a folder's icon, by the numbers the file system gives them. A folder put in the place of another, as
/// from a backup or by sync, has a number of its own.
public struct FolderIconFiles: Equatable, Sendable {
    public let folderNumber: UInt64
    /// The number of Finder's custom icon file, new each time an icon is written; nil without one.
    public let iconFileNumber: UInt64?

    public init(folderNumber: UInt64, iconFileNumber: UInt64?) {
        self.folderNumber = folderNumber
        self.iconFileNumber = iconFileNumber
    }
}

/// The picture of Graphite's a folder last had as Finder's custom icon.
public struct WrittenFolderIcon: Codable, Equatable, Sendable {
    /// The picture's path in the vault, which names its content, and how it is laid out.
    private let picturePath: String
    private let pictureLayout: String
    private let folderNumber: UInt64
    /// The icon file Graphite wrote on this device; nil for an icon found on the folder, which may be the person's own.
    private let iconFileNumber: UInt64?

    /// - Parameter isWrittenHere: True when Graphite has just written the icon, false when it was found beside the style.
    public init(_ picture: FolderPicture, files: FolderIconFiles, isWrittenHere: Bool) {
        picturePath = picture.path.rawValue
        pictureLayout = picture.layout.rawValue
        folderNumber = files.folderNumber
        iconFileNumber = isWrittenHere ? files.iconFileNumber : nil
    }

    /// Whether this is about the folder that is there now.
    public func isOfFolder(_ files: FolderIconFiles) -> Bool { folderNumber == files.folderNumber }

    /// What this says of a folder whose style has `picture`. `.unknown` when the folder is another one, and when the icon of
    /// another picture is not for certain the one Graphite wrote.
    public func lastIcon(besides picture: FolderPicture, files: FolderIconFiles) -> LastFolderIcon {
        guard isOfFolder(files) else { return .unknown }
        if picturePath == picture.path.rawValue, pictureLayout == picture.layout.rawValue { return .samePicture }
        return iconFileNumber != nil && iconFileNumber == files.iconFileNumber ? .anotherPicture : .unknown
    }
}

/// What is known of the icon a folder last had, beside the picture its style has now.
public enum LastFolderIcon: Equatable, Sendable {
    /// Nothing, as on another device or for a folder never listed with its picture: the vault's style counts.
    case unknown
    /// The style's picture was the folder's icon, so a folder without an icon lost it in Finder.
    case samePicture
    /// Graphite's icon of an earlier picture is still on the folder: the style's picture came from another device.
    case anotherPicture

    /// Whether the style's picture was removed in Finder, which takes both the icon file and its flag away. One of them
    /// alone is no removal: sync brings them apart, and iOS clears the flag where the file has not arrived.
    func wasRemoved(from finder: FinderFolderLook, stored: FolderStyle) -> Bool {
        self == .samePicture && stored.picture != nil && !finder.hasCustomIconFile && !finder.hasCustomIconFlag
    }
}

extension FolderStyle {
    /// What is left of the style when its picture was removed in Finder: the color Finder shows, in Graphite's own shade
    /// while that is still the tag color nearest to it.
    func withoutPicture(asShownBy finder: FinderFolderLook) -> FolderStyle {
        var remainingStyle = finder.style
        if let color, FinderTagColor(nearestTo: color) == finder.color { remainingStyle.color = color }
        return remainingStyle
    }
}
