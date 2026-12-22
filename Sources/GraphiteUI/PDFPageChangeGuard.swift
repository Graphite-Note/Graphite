/**
 * File: PDFPageChangeGuard.swift
 * ------------------------------
 * Layer: UI
 * Description: Keeps PDFKit from stopping the app when a page is added to or removed from a PDF on screen
 *              while PDFKit hands over pictures of its pages, on the iPad and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation
import PDFKit
import os

/// Keeps PDFKit from stopping the app when a page is added to or removed from a PDF on screen.
///
/// PDFKit's document view keeps the views of the pages near the screen in a dictionary. A queue of PDFKit's own reads it
/// to hand over the coarse pictures shown while a page is drawn, so PDFKit locks the dictionary where it reads it and
/// where scrolling adds and removes page views. `-[PDFDocumentView didInsertPage:atIndex:]` and
/// `didRemovePage:atIndex:`, run on the main thread by `PDFDocument.insert(_:at:)` and `removePage(at:)`, change it
/// without the lock. When the dictionary grew at that moment, the queue read the memory it had left, and the app stopped
/// in `-[__NSDictionaryM objectForKey:]`. One view of the PDF is enough.
///
/// This puts PDFKit's own two locks around those two methods. The lock of the object that makes the pictures comes first
/// and the dictionary's second, the order in which PDFKit's queue takes them: with the dictionary's alone, the main
/// thread and the queue waited for each other for ever.
///
/// The classes, fields and methods are found by their names, which are not public. Should PDFKit rename them or change
/// their kinds, nothing is installed and PDFKit works as it did; `PDFPageChangeGuardTests` fail then.
enum PDFPageChangeGuard {
    static let documentViewClassName = "PDFDocumentView"
    static let pageChangeSelectors = [NSSelectorFromString("didInsertPage:atIndex:"), NSSelectorFromString("didRemovePage:atIndex:")]

    /// Where a document view keeps what its page changes have to lock.
    struct LockedFields {
        let documentViewState: Ivar
        let pageBackgroundManager: Ivar
        let pageViews: Ivar
    }

    /// Puts the locks around PDFKit's page changes, once per process; true when they are there.
    /// Called before a PDF view is made.
    @discardableResult
    static func install() -> Bool { isInstalled }

    private static let isInstalled: Bool = {
        guard let documentViewClass = NSClassFromString(documentViewClassName),
              let fields = lockedFields(of: documentViewClass),
              let pageChangeMethods = pageChangeMethods(of: documentViewClass) else {
            Logger(subsystem: "com.graphite.study", category: "PDF")
                .error("PDFKit's document view has changed; its page changes are not guarded")
            return false
        }
        typealias PageChangeFunction = @convention(c) (AnyObject, Selector, AnyObject?, UInt) -> Void
        for pageChangeMethod in pageChangeMethods {
            let selector = method_getName(pageChangeMethod)
            let pdfKitPageChange = unsafeBitCast(method_getImplementation(pageChangeMethod), to: PageChangeFunction.self)
            let guardedPageChange: @convention(block) (AnyObject, AnyObject?, UInt) -> Void = { documentView, page, pageIndex in
                holdingLocks(of: documentView, in: fields) { pdfKitPageChange(documentView, selector, page, pageIndex) }
            }
            method_setImplementation(pageChangeMethod, imp_implementationWithBlock(guardedPageChange))
        }
        return true
    }()

    /// The fields of the document view, when the class still keeps them as it did when this was written.
    static func lockedFields(of documentViewClass: AnyClass) -> LockedFields? {
        guard let stateClass = NSClassFromString("PDFDocumentViewPrivate"),
              let documentViewState = field("_private", typeEncoding: "@\"PDFDocumentViewPrivate\"", in: documentViewClass),
              let pageBackgroundManager = field("pageBackgroundManager", typeEncoding: "@\"PDFPageBackgroundManager\"", in: stateClass),
              let pageViews = field("pageViews", typeEncoding: "@\"NSMutableDictionary\"", in: stateClass) else { return nil }
        return LockedFields(documentViewState: documentViewState, pageBackgroundManager: pageBackgroundManager, pageViews: pageViews)
    }

    /// The objects a page change of `documentView` locks, in the order PDFKit's queue locks them. A document view without a
    /// PDF has no object that makes pictures.
    static func lockedObjects(of documentView: AnyObject, in fields: LockedFields) -> [AnyObject] {
        guard let state = object_getIvar(documentView, fields.documentViewState) as AnyObject? else { return [] }
        return [fields.pageBackgroundManager, fields.pageViews].compactMap { field in object_getIvar(state, field) as AnyObject? }
    }

    private static func holdingLocks(of documentView: AnyObject, in fields: LockedFields, _ pageChange: () -> Void) {
        let lockedObjects = lockedObjects(of: documentView, in: fields)
        for lockedObject in lockedObjects { objc_sync_enter(lockedObject) }
        defer { for lockedObject in lockedObjects.reversed() { objc_sync_exit(lockedObject) } }
        pageChange()
    }

    private static func pageChangeMethods(of documentViewClass: AnyClass) -> [Method]? {
        let methods = pageChangeSelectors.compactMap { selector -> Method? in
            guard let method = class_getInstanceMethod(documentViewClass, selector),
                  let encoding = method_getTypeEncoding(method), String(cString: encoding) == "v32@0:8@16Q24" else { return nil }
            return method
        }
        return methods.count == pageChangeSelectors.count ? methods : nil
    }

    private static func field(_ instanceVariableName: String, typeEncoding: String, in ownerClass: AnyClass) -> Ivar? {
        guard let instanceVariable = class_getInstanceVariable(ownerClass, instanceVariableName),
              let encoding = ivar_getTypeEncoding(instanceVariable), String(cString: encoding) == typeEncoding else { return nil }
        return instanceVariable
    }
}
