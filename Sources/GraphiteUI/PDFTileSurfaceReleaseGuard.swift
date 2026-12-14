/**
 * File: PDFTileSurfaceReleaseGuard.swift
 * --------------------------------------
 * Layer: UI
 * Description: Keeps PDFKit from stopping the app when it lets go of a page tile it could not
 *              get a surface for (HUNT-414), on the iPad and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */
import Foundation
import PDFKit
import os

/// Keeps PDFKit from stopping the app when it lets go of a page tile it never got a surface for.
///
/// PDFKit draws a PDF's pages in tiles. Each tile is drawn into an IOSurface that
/// `-[PDFTilePool _createTileSurfaceForRequest:]` asks `IOSurfaceCreate` for and keeps in a
/// private `PDFTileSurface` without checking that one came back. When the system has none to
/// give, as when memory runs short, the tile keeps no surface, and once PDFKit replaces the
/// tile, `-[PDFTileSurface releaseSurface]` hands that missing surface to `CFRelease`, which
/// stops the app ("CFRelease() called with NULL"). A tester's iPad stopped so on 2026-12-14,
/// reading a 60 MB notebook in a Graphite that had been open for 16 hours (HUNT-414).
///
/// This puts a check in front of PDFKit's release: a tile surface holding neither a surface nor
/// a picture has nothing to let go of and is left as it is; every other one goes on to PDFKit's
/// own code. A tile that could not be drawn is drawn again with the next tiles PDFKit asks for.
///
/// The class and its fields are found by their names, which are not public. Should PDFKit
/// rename them or change their kinds, nothing is installed and PDFKit releases as it did;
/// `PDFTileSurfaceReleaseGuardTests` fail then.
enum PDFTileSurfaceReleaseGuard {
    static let tileSurfaceClassName = "PDFTileSurface"
    static let releaseSelector = NSSelectorFromString("releaseSurface")

    /// Where a tile surface keeps its IOSurface and its picture, by offset into the object.
    struct HeldSurfaceOffsets: Equatable {
        let ioSurfaceOffset: Int
        let pictureOffset: Int
    }

    /// Puts the check in front of PDFKit's release, once per process; true when it is there.
    /// Called before a PDF view is made, as its tiles are drawn only after.
    @discardableResult
    static func install() -> Bool { isInstalled }

    private static let isInstalled: Bool = {
        guard let tileSurfaceClass = NSClassFromString(tileSurfaceClassName),
              let offsets = heldSurfaceOffsets(of: tileSurfaceClass),
              let releaseMethod = class_getInstanceMethod(tileSurfaceClass, releaseSelector) else {
            Logger(subsystem: "com.graphite.study", category: "PDF")
                .error("PDFKit's tile surface has changed; its release is not guarded")
            return false
        }
        typealias ReleaseFunction = @convention(c) (AnyObject, Selector) -> Void
        let pdfKitRelease = unsafeBitCast(method_getImplementation(releaseMethod), to: ReleaseFunction.self)
        let guardedRelease: @convention(block) (AnyObject) -> Void = { tileSurface in
            guard holdsASurface(tileSurface, at: offsets) else { return }
            pdfKitRelease(tileSurface, releaseSelector)
        }
        method_setImplementation(releaseMethod, imp_implementationWithBlock(guardedRelease))
        return true
    }()

    /// The offsets of the tile surface's IOSurface and picture, when the class still keeps them
    /// as the pointers it kept when this was written.
    static func heldSurfaceOffsets(of tileSurfaceClass: AnyClass) -> HeldSurfaceOffsets? {
        guard let ioSurfaceOffset = pointerOffset(of: "ioSurfaceRef", typeEncoding: "^{__IOSurface=}", in: tileSurfaceClass),
              let pictureOffset = pointerOffset(of: "cgImageRef", typeEncoding: "^{CGImage=}", in: tileSurfaceClass) else { return nil }
        return HeldSurfaceOffsets(ioSurfaceOffset: ioSurfaceOffset, pictureOffset: pictureOffset)
    }

    /// Whether the tile surface holds an IOSurface or a picture, the things PDFKit releases.
    static func holdsASurface(_ tileSurface: AnyObject, at offsets: HeldSurfaceOffsets) -> Bool {
        let object = UnsafeRawPointer(Unmanaged.passUnretained(tileSurface).toOpaque())
        let ioSurface = object.load(fromByteOffset: offsets.ioSurfaceOffset, as: UnsafeRawPointer?.self)
        let picture = object.load(fromByteOffset: offsets.pictureOffset, as: UnsafeRawPointer?.self)
        return ioSurface != nil || picture != nil
    }

    private static func pointerOffset(of instanceVariableName: String, typeEncoding: String, in tileSurfaceClass: AnyClass) -> Int? {
        guard let instanceVariable = class_getInstanceVariable(tileSurfaceClass, instanceVariableName),
              let encoding = ivar_getTypeEncoding(instanceVariable), String(cString: encoding) == typeEncoding else { return nil }
        return ivar_getOffset(instanceVariable)
    }
}
