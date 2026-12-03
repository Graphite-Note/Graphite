/**
 * File: ApplicationICloudFolder.swift
 * -----------------------------------
 * Layer: Apple
 * Description: Finds Graphite's own folder in iCloud Drive, the Documents folder of its iCloud container.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

/// Graphite's folder in iCloud Drive: the Documents folder of the app's iCloud container
/// (`iCloud.com.graphite.study`, declared in the entitlements and in Info.plist's
/// `NSUbiquitousContainers`). Files and Finder show it as "iCloud Drive › Graphite", and it is
/// the folder Settings counts when it lists Graphite under Apps Syncing to iCloud Drive.
public enum ApplicationICloudFolder {
    /// The folder, created on first use; nil when nobody is signed in to iCloud, iCloud Drive
    /// is off for Graphite, or the build carries no iCloud entitlement (package tests).
    /// iCloud may set up the container on the first call and block meanwhile, so this must
    /// not run on the main thread: use `documentsFolderInBackground()` from the main actor.
    public static func documentsFolder() throws -> URL? {
        // nil picks the first container of the entitlement, so the identifier lives in one place.
        guard let containerFolder = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let documentsFolder = containerFolder.appendingPathComponent("Documents", isDirectory: true)
        // Only the "Documents" folder of a container shows in iCloud Drive.
        try FileManager.default.createDirectory(at: documentsFolder, withIntermediateDirectories: true)
        return documentsFolder
    }

    /// `documentsFolder()` run off the main thread.
    public static func documentsFolderInBackground() async throws -> URL? {
        try await Task.detached(priority: .userInitiated) { try documentsFolder() }.value
    }

    /// The folder `documentsFolder()` found, or the error that says why there is none.
    public static func requiredFolder(_ documentsFolder: URL?) throws -> URL {
        guard let documentsFolder else { throw GraphiteError.applicationICloudFolderUnavailable }
        return documentsFolder
    }
}
