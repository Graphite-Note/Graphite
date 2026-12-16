/**
 * File: MacPDFDragLoopRelease.swift
 * ---------------------------------
 * Layer: UI
 * Description: Ends PDFKit's own drag loop on the Mac when the mouse button is up but the loop never read the
 *              mouse-up, which left the app selecting and autoscrolling a PDF until it was force-quit (HUNT-436).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 16/12/2026
 */

#if os(macOS)
import AppKit

/// Watches the primary mouse button while PDFKit follows a drag in its own loop, and ends the
/// loop with a mouse-up once the button has been up for a moment.
///
/// A PDFView whose subclass overrides `mouseDown(with:)`, as `GraphiteMacPDFView` does, follows
/// a drag on text in a loop of its own (`-[PDFViewController trackStandardTextSelection:]`) that
/// returns only when it reads a mouse-up, and the loop does not read the button itself. Sampled
/// in a release build on 2026-12-16, the loop ran with the button up, autoscrolling past the
/// PDF's edge and selecting every page again on each pass: 100 % of the main thread, memory from
/// 24 GB to 57 GB in two minutes, never back without a force quit. Held past an edge, the loop
/// autoscrolls about a page a second and each pass costs more as the selection grows.
@MainActor
final class MacPDFDragLoopRelease: NSObject {
    /// How often the button is read while the loop runs.
    static let checkIntervalSeconds: TimeInterval = 0.1
    /// Readings in a row with the button up before the mouse-up is sent: a mouse-up already on
    /// its way usually ends the loop first.
    static let checksWithButtonUpBeforeRelease = 2

    private static let primaryMouseButtonMask = 1
    /// The queue keeps an event's time to within a microsecond or so.
    private static let sameTimeToleranceSeconds: TimeInterval = 0.000_5

    private let pressedMouseButtons: () -> Int
    private weak var window: NSWindow?
    private var pressTimestamp: TimeInterval = 0
    private var checksWithButtonUp = 0
    /// The mouse-up sent during the last drag. It carries the press's own time, which no mouse-up of a
    /// person's has, and is known by it: AppKit keeps only 16 bits of an event's number.
    private var sentRelease: NSEvent?

    var hasSentRelease: Bool { sentRelease != nil }

    /// - Parameter pressedMouseButtons: the buttons held down, `NSEvent.pressedMouseButtons` outside tests.
    init(pressedMouseButtons: @escaping () -> Int = { NSEvent.pressedMouseButtons }) {
        self.pressedMouseButtons = pressedMouseButtons
        super.init()
    }

    var isPrimaryButtonDown: Bool { pressedMouseButtons() & Self.primaryMouseButtonMask != 0 }

    /// Runs `followDrag` (PDFKit's `mouseDown(with:)` for `press`) with the button watched from the
    /// run loop, which runs while PDFKit waits for the drag's next event.
    func follow(_ press: NSEvent, in window: NSWindow?, _ followDrag: () -> Void) {
        guard let window else {
            followDrag()
            return
        }
        self.window = window
        pressTimestamp = press.timestamp
        checksWithButtonUp = 0
        sentRelease = nil
        let timer = Timer(timeInterval: Self.checkIntervalSeconds, target: self, selector: #selector(checkButton), userInfo: nil, repeats: true)
        // The common modes include the event-tracking mode PDFKit's loop waits in.
        RunLoop.main.add(timer, forMode: .common)
        followDrag()
        timer.invalidate()
        if hasSentRelease { takeAwayUnreadRelease() }
    }

    /// Whether `event` is the mouse-up sent here: PDFKit's loop ends on a mouse-up it leaves in the queue, so one
    /// sent after the real one reaches the view later.
    func isRelease(_ event: NSEvent) -> Bool {
        guard let sentRelease, event.type == .leftMouseUp else { return false }
        return abs(event.timestamp - sentRelease.timestamp) < Self.sameTimeToleranceSeconds && event.windowNumber == sentRelease.windowNumber
    }

    @objc private func checkButton() {
        guard !hasSentRelease, let window else { return }
        checksWithButtonUp = isPrimaryButtonDown ? 0 : checksWithButtonUp + 1
        guard checksWithButtonUp >= Self.checksWithButtonUpBeforeRelease else { return }
        sendRelease(in: window, pressTimestamp: pressTimestamp)
    }

    func sendRelease(in window: NSWindow, pressTimestamp: TimeInterval) {
        guard let release = NSEvent.mouseEvent(with: .leftMouseUp, location: window.mouseLocationOutsideOfEventStream, modifierFlags: [],
                                               timestamp: pressTimestamp, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else { return }
        sentRelease = release
        NSApp.postEvent(release, atStart: false)
    }

    /// Takes the mouse-up sent here out of the queue when it is the next one there, where PDFKit's loop leaves the
    /// mouse-up it ends on: the view would read it as a second letting go.
    func takeAwayUnreadRelease() {
        while let queued = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .eventTracking, dequeue: false),
              isRelease(queued) {
            _ = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .eventTracking, dequeue: true)
        }
    }
}
#endif
