/**
 * File: LivePhotoLibrary.swift
 * ----------------------------
 * Layer: Apple
 * Description: The device's photo library through the Photos framework, on the iPhone and the iPad: add-only access, asked
 *              at the first save, and one picture added per change.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 17/12/2026
 */

#if os(iOS)
import Foundation
import Photos

/// The device's photo library. It asks only for add-only access, which lets Graphite add pictures without seeing the
/// library, and asks at the first save, never at launch. Each picture is one change of the library, so a picture the
/// library refuses leaves the others added.
public struct LivePhotoLibrary: PhotoLibrary {
    public init() {}

    public func requestAddAccess() async -> PhotoLibraryAddAccess {
        Self.access(for: await PHPhotoLibrary.requestAuthorization(for: .addOnly))
    }

    public func addPicture(_ pictureData: Data, fileName: String) async throws {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = fileName
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: pictureData, options: options)
            }
        } catch let photosError as PHPhotosError where photosError.code == .accessUserDenied || photosError.code == .accessRestricted {
            // The person refused, or a restriction stops Graphite: no picture can be added until that changes.
            throw PhotoLibraryFailure.accessRefused
        } catch {
            throw PhotoLibraryFailure.notAdded(photosErrorCode: (error as NSError).code)
        }
    }

    static func access(for status: PHAuthorizationStatus) -> PhotoLibraryAddAccess {
        switch status {
        case .notDetermined: .notAsked
        case .authorized, .limited: .granted
        case .denied: .refused
        case .restricted: .restricted
        @unknown default: .refused
        }
    }
}
#endif
