/**
 * File: PDFManualScrollObservation.swift
 * --------------------------------------
 * Layer: UI
 * Description: Tells when a person scrolls or pinches a PDF view by hand, on the iPad, the iPhone and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import PDFKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Tells when the pages are scrolled or pinched by hand, not by the app: what follows a reading or a recording stops
/// moving the pages then.
@MainActor
final class PDFManualScrollObservation: NSObject {
    var scrollBegan: (() -> Void)?
    private weak var view: PDFView?
    #if canImport(UIKit)
    private weak var observedScrollView: UIScrollView?
    #else
    private var scrollMonitor: Any?
    #endif

    init(view: PDFView) {
        self.view = view
        super.init()
    }

    /// Starts, or goes on with the scroll view the PDF view has now.
    func start() {
        #if canImport(UIKit)
        guard let scrollView = view?.documentView?.enclosingScrollView, scrollView !== observedScrollView else { return }
        stop()
        observedScrollView = scrollView
        // A pinch pauses following as a scroll does: following took back every pinch.
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(manualScrollBegan(_:)))
        scrollView.pinchGestureRecognizer?.addTarget(self, action: #selector(manualScrollBegan(_:)))
        #else
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // AppKit calls a local monitor on the main thread, before the window gets the event.
            MainActor.assumeIsolated {
                guard let self, let view = self.view, event.window === view.window,
                      view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return }
                self.scrollBegan?()
            }
            return event
        }
        #endif
    }

    func stop() {
        #if canImport(UIKit)
        observedScrollView?.panGestureRecognizer.removeTarget(self, action: #selector(manualScrollBegan(_:)))
        observedScrollView?.pinchGestureRecognizer?.removeTarget(self, action: #selector(manualScrollBegan(_:)))
        observedScrollView = nil
        #else
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        #endif
    }

    #if canImport(UIKit)
    @objc private func manualScrollBegan(_ recognizer: UIGestureRecognizer) {
        if recognizer.state == .began { scrollBegan?() }
    }
    #endif
}
