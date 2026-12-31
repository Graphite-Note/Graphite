/**
 * File: MainRunLoopRest.swift
 * ---------------------------
 * Layer: UI
 * Description: The moment at which what a window was just given is on the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation

/// The main run loop's next rest: the last thing it does once it has nothing left to do, after the windows' layout and drawing.
/// A task alone runs before them (measured 2026-12-29).
@MainActor
enum MainRunLoopRest {
    /// Runs `action` right after the next rest begins.
    static func whenReached(_ action: @escaping @MainActor () -> Void) {
        let beforeRest = CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, beforeRest, false, CFIndex.max) { _, _ in
            Task { @MainActor in action() } // never cancelled: it only runs the action
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        // Asked for in this very moment of rest, the observer would otherwise wait for the next event.
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    static func next() async {
        await withCheckedContinuation { continuation in whenReached { continuation.resume() } }
    }
}
