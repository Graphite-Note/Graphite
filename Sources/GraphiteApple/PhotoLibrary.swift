/**
 * File: PhotoLibrary.swift
 * ------------------------
 * Layer: Apple
 * Description: The person's photo library as Graphite uses it, adding pictures and nothing else: whether it may add, and
 *              adding one picture with its file's bytes and, for a picture that records no date, the date to file it under.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation

/// Whether Graphite may add pictures to the photo library. Graphite asks only to add, never to read the library.
public enum PhotoLibraryAddAccess: Equatable, Sendable {
    /// The person has not answered yet; the first save asks.
    case notAsked
    case granted
    /// The person said no; Settings › Privacy & Security › Photos changes it.
    case refused
    /// A restriction of the device, such as Screen Time, takes the choice away from the person.
    case restricted
}

/// Why the photo library did not take a picture.
public enum PhotoLibraryFailure: Error, Equatable, Sendable {
    /// Graphite may not add to the library: the person refused, or a restriction stops it.
    case accessRefused
    /// The library refused the picture, as for bytes it cannot read as a picture; `photosErrorCode` is the Photos
    /// framework's code, kept for the log.
    case notAdded(photosErrorCode: Int)
}

/// The photo library Graphite adds pictures to. A protocol because the tests answer for it: no test asks for access to,
/// or adds to, the photo library of the device that runs it.
public protocol PhotoLibrary: Sendable {
    /// Asks the person for permission to add pictures when they have not answered yet, and returns the answer;
    /// otherwise returns the earlier answer without asking.
    func requestAddAccess() async -> PhotoLibraryAddAccess
    /// Adds one picture with the bytes of its file, under `fileName`, which the library keeps as the original's name.
    /// `creationDate` is the date to file it under. Nil leaves the library to read the date and place the bytes record,
    /// or to use the moment of saving. Throws `PhotoLibraryFailure`.
    func addPicture(_ pictureData: Data, fileName: String, creationDate: Date?) async throws
}
