/**
 * File: FakePhotoLibrary.swift
 * ----------------------------
 * Layer: Tests
 * Description: A photo library in memory that answers for the Photos framework as Save All Images to Photos uses it, so no
 *              test asks for access to the real library or adds to it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import Foundation
import GraphiteApple

/// A photo library that keeps what is added in memory. Like the device's, it adds nothing without access, asks the
/// person once, and can refuse a picture, which here is named by its file.
public actor FakePhotoLibrary: PhotoLibrary {
    /// One picture the library took.
    public struct AddedPicture: Equatable, Sendable {
        public let fileName: String
        public let pictureData: Data
        /// The date the picture was filed under, nil when the library was left to read it from the bytes.
        public let creationDate: Date?

        public init(fileName: String, pictureData: Data, creationDate: Date? = nil) {
            self.fileName = fileName
            self.pictureData = pictureData
            self.creationDate = creationDate
        }
    }

    /// The code the fake gives a picture it refuses, standing for the Photos framework's own.
    public static let refusalErrorCode = -1

    private var currentAccess: PhotoLibraryAddAccess
    private let answer: PhotoLibraryAddAccess
    private let refusedFileNames: Set<String>
    private let waitBeforeTaking: (@Sendable () async -> Void)?
    public private(set) var questionCount = 0
    public private(set) var addedPictures: [AddedPicture] = []

    /// - Parameter answer: What the person answers when asked.
    /// - Parameter refusedFileNames: Files whose pictures the library refuses, as it refuses bytes it cannot read.
    /// - Parameter waitBeforeTaking: Awaited before each picture is taken, for a test of what happens while a save runs.
    public init(access: PhotoLibraryAddAccess, answer: PhotoLibraryAddAccess = .granted, refusedFileNames: Set<String> = [],
                waitBeforeTaking: (@Sendable () async -> Void)? = nil) {
        currentAccess = access
        self.answer = answer
        self.refusedFileNames = refusedFileNames
        self.waitBeforeTaking = waitBeforeTaking
    }

    public func requestAddAccess() -> PhotoLibraryAddAccess {
        guard currentAccess == .notAsked else { return currentAccess }
        questionCount += 1
        currentAccess = answer
        return currentAccess
    }

    public func addPicture(_ pictureData: Data, fileName: String, creationDate: Date?) async throws {
        await waitBeforeTaking?()
        guard currentAccess == .granted else { throw PhotoLibraryFailure.accessRefused }
        guard !refusedFileNames.contains(fileName) else { throw PhotoLibraryFailure.notAdded(photosErrorCode: Self.refusalErrorCode) }
        addedPictures.append(AddedPicture(fileName: fileName, pictureData: pictureData, creationDate: creationDate))
    }
}
