/**
 * File: PDFTileSurfaceReleaseGuardTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: PDFKit lets go of a page tile that never got a surface without stopping the app,
 *              and still releases the surface of every other tile (HUNT-414).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import IOSurface
import PDFKit
import XCTest
@testable import GraphiteUI

/// Runs PDFKit's own `PDFTileSurface` on the Mac, whose PDFKit keeps the class as the iPad's does.
/// Without the guard, `testATileThatNeverGotASurfaceIsLetGoWithoutStopping` stops the test
/// process with SIGTRAP, as a tester's iPad stopped on 2026-12-14.
final class PDFTileSurfaceReleaseGuardTests: XCTestCase {
    /// PDFKit's kinds of tile surface drawn into an IOSurface (kind 0 holds a picture).
    private static let ioSurfaceKinds: [Int32] = [1, 2]

    override func setUp() {
        super.setUp()
        // PDFKit registers its private classes once a public one is used.
        _ = PDFView()
    }

    func testTheGuardIsInFrontOfThisPDFKitsRelease() throws {
        XCTAssertTrue(PDFTileSurfaceReleaseGuard.install(), "PDFKit's PDFTileSurface no longer has the fields the guard reads.")
        let tileSurfaceClass: AnyClass = try XCTUnwrap(NSClassFromString(PDFTileSurfaceReleaseGuard.tileSurfaceClassName))
        XCTAssertNotNil(PDFTileSurfaceReleaseGuard.heldSurfaceOffsets(of: tileSurfaceClass))
    }

    func testATileThatNeverGotASurfaceIsLetGoWithoutStopping() throws {
        XCTAssertTrue(PDFTileSurfaceReleaseGuard.install())
        for kind in Self.ioSurfaceKinds {
            let tileSurface = try makeTileSurface(kind: kind)
            tileSurface.perform(PDFTileSurfaceReleaseGuard.releaseSelector)
            XCTAssertNil(try heldIOSurface(of: tileSurface), "Kind \(kind)")
        }
    }

    func testATileWithASurfaceStillHasItReleasedByPDFKit() throws {
        XCTAssertTrue(PDFTileSurfaceReleaseGuard.install())
        for kind in Self.ioSurfaceKinds {
            let tileSurface = try makeTileSurface(kind: kind)
            let surface = try XCTUnwrap(IOSurfaceCreate([kIOSurfaceWidth: 64, kIOSurfaceHeight: 64, kIOSurfaceBytesPerElement: 4,
                                                         kIOSurfacePixelFormat: 0x4247_5241] as CFDictionary))
            // As PDFKit holds it: one reference of the tile's own and one use while drawn into.
            IOSurfaceIncrementUseCount(surface)
            try setHeldIOSurface(Unmanaged.passRetained(surface).toOpaque(), of: tileSurface)

            tileSurface.perform(PDFTileSurfaceReleaseGuard.releaseSelector)

            // PDFKit's own release ran: it ended the use and released and cleared the tile's
            // reference. (Retain counts are not compared: Swift and the system add their own.)
            XCTAssertEqual(IOSurfaceGetUseCount(surface), 0, "PDFKit ended the use. Kind \(kind)")
            XCTAssertNil(try heldIOSurface(of: tileSurface), "PDFKit cleared the tile. Kind \(kind)")
        }
    }

    func testHoldsASurfaceOnlyWhenTheTileKeepsAnIOSurfaceOrAPicture() throws {
        let tileSurface = try makeTileSurface(kind: 1)
        let offsets = try XCTUnwrap(PDFTileSurfaceReleaseGuard.heldSurfaceOffsets(of: type(of: tileSurface)))
        XCTAssertFalse(PDFTileSurfaceReleaseGuard.holdsASurface(tileSurface, at: offsets))
        let surface = try XCTUnwrap(IOSurfaceCreate([kIOSurfaceWidth: 8, kIOSurfaceHeight: 8, kIOSurfaceBytesPerElement: 4] as CFDictionary))
        try setHeldIOSurface(Unmanaged.passUnretained(surface).toOpaque(), of: tileSurface)
        XCTAssertTrue(PDFTileSurfaceReleaseGuard.holdsASurface(tileSurface, at: offsets))
        try setHeldIOSurface(nil, of: tileSurface)
    }

    // MARK: - PDFKit's tile surface, through its fields

    private func makeTileSurface(kind: Int32) throws -> NSObject {
        let tileSurfaceClass = try XCTUnwrap(NSClassFromString(PDFTileSurfaceReleaseGuard.tileSurfaceClassName) as? NSObject.Type)
        let tileSurface = tileSurfaceClass.init()
        let kindVariable = try XCTUnwrap(class_getInstanceVariable(tileSurfaceClass, "type"))
        XCTAssertEqual(ivar_getTypeEncoding(kindVariable).map { encoding in String(cString: encoding) }, "i")
        objectBytes(of: tileSurface).storeBytes(of: kind, toByteOffset: ivar_getOffset(kindVariable), as: Int32.self)
        return tileSurface
    }

    private func heldIOSurface(of tileSurface: NSObject) throws -> UnsafeMutableRawPointer? {
        let offsets = try XCTUnwrap(PDFTileSurfaceReleaseGuard.heldSurfaceOffsets(of: type(of: tileSurface)))
        return objectBytes(of: tileSurface).load(fromByteOffset: offsets.ioSurfaceOffset, as: UnsafeMutableRawPointer?.self)
    }

    private func setHeldIOSurface(_ surface: UnsafeMutableRawPointer?, of tileSurface: NSObject) throws {
        let offsets = try XCTUnwrap(PDFTileSurfaceReleaseGuard.heldSurfaceOffsets(of: type(of: tileSurface)))
        objectBytes(of: tileSurface).storeBytes(of: surface, toByteOffset: offsets.ioSurfaceOffset, as: UnsafeMutableRawPointer?.self)
    }

    private func objectBytes(of tileSurface: NSObject) -> UnsafeMutableRawPointer {
        Unmanaged.passUnretained(tileSurface).toOpaque()
    }
}
