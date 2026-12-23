/**
 * File: PDFDrawingSettingsGuard.swift
 * -----------------------------------
 * Layer: UI
 * Description: Keeps PDFKit from stopping the app when a view is given a PDF whose pages are being drawn, as with one PDF
 *              on both sides of a split, on the iPad and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation
import PDFKit
import os

/// Keeps PDFKit from stopping the app when a view is given a PDF whose pages are being drawn.
///
/// A PDF keeps the drawing settings of the view it was given to last. `-[PDFView setDocument:]` replaces them on the main
/// thread, while each page drawn, on a queue of PDFKit's or for a thumbnail, reads them. Neither side takes a lock. While
/// the Objective-C runtime replaces such an object it puts an address there that nothing may read (0x400000000000bad0), so
/// a page drawn at that moment stopped the app in `-[PDFPage renderingProperties]`. It takes a second view of the PDF, or a
/// page drawn before its first view: opening the PDF on the other side of a split, and `PDFSession.showPagesAgain(at:)`.
///
/// This puts one lock around reading and replacing the settings. Nothing else is done while it is held, so nothing can wait
/// for it for long.
///
/// The two methods are found by their names, which are not public. Should PDFKit rename them or change their kinds, nothing
/// is installed and PDFKit works as it did; `PDFDrawingSettingsGuardTests` fail then.
enum PDFDrawingSettingsGuard {
    static let readingSelector = NSSelectorFromString("renderingProperties")
    static let replacingSelector = NSSelectorFromString("setRenderingProperties:")

    /// Recursive: a PDFKit whose one method called the other would find the lock its own thread holds, not stop the app.
    private static let settingsLock = NSRecursiveLock()

    /// Puts the lock around PDFKit's two methods, once per process; true when it is there.
    /// Called before a PDF view is made.
    @discardableResult
    static func install() -> Bool { isInstalled }

    private static let isInstalled: Bool = {
        guard let readingMethod = method(readingSelector, typeEncoding: "@16@0:8"),
              let replacingMethod = method(replacingSelector, typeEncoding: "v24@0:8@16") else {
            Logger(subsystem: "com.graphite.study", category: "PDF")
                .error("PDFKit's document has changed; its drawing settings are not guarded")
            return false
        }
        typealias ReadingFunction = @convention(c) (AnyObject, Selector) -> AnyObject?
        typealias ReplacingFunction = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let pdfKitReading = unsafeBitCast(method_getImplementation(readingMethod), to: ReadingFunction.self)
        let pdfKitReplacing = unsafeBitCast(method_getImplementation(replacingMethod), to: ReplacingFunction.self)
        let guardedReading: @convention(block) (AnyObject) -> AnyObject? = { document in
            settingsLock.withLock { pdfKitReading(document, readingSelector) }
        }
        let guardedReplacing: @convention(block) (AnyObject, AnyObject?) -> Void = { document, settings in
            // The settings replaced are let go of after the lock, as that can run code of PDFKit's.
            let replacedSettings = settingsLock.withLock {
                let replacedSettings = pdfKitReading(document, readingSelector)
                pdfKitReplacing(document, replacingSelector, settings)
                return replacedSettings
            }
            withExtendedLifetime(replacedSettings) {}
        }
        method_setImplementation(readingMethod, imp_implementationWithBlock(guardedReading))
        method_setImplementation(replacingMethod, imp_implementationWithBlock(guardedReplacing))
        return true
    }()

    private static func method(_ selector: Selector, typeEncoding: String) -> Method? {
        guard let method = class_getInstanceMethod(PDFDocument.self, selector),
              let encoding = method_getTypeEncoding(method), String(cString: encoding) == typeEncoding else { return nil }
        return method
    }
}
