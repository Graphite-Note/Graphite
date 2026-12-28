/**
 * File: ScrollBarDragToTheEndTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The editor's scroll bar dragged to the note's end is remembered while the end moves on and the view springs
 *              back, and forgotten once the view scrolls up. Flings never count.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import Testing
@testable import GraphiteUI

@Suite("The editor's scroll bar dragged to the end")
struct ScrollBarDragToTheEndTests {
    private func draggedToTheEnd() -> ScrollBarDragToTheEnd {
        var drag = ScrollBarDragToTheEnd()
        drag.follow(offset: 0, end: 30_000, height: 700, isTracking: true)
        drag.follow(offset: 15_000, end: 30_000, height: 700, isTracking: true)
        drag.follow(offset: 30_400, end: 30_000, height: 700, isTracking: true)
        return drag
    }

    @Test("It stays at the end while the view springs back and the note grows")
    func theNoteGrows() {
        var drag = draggedToTheEnd()
        #expect(drag.isAtEnd)
        drag.follow(offset: 30_200, end: 30_000, height: 700, isTracking: false)
        drag.follow(offset: 30_000, end: 31_000, height: 700, isTracking: false)
        #expect(drag.isAtEnd)
        drag.follow(offset: 31_000, end: 31_600, height: 700, isTracking: false)
        #expect(drag.isAtEnd)
    }

    @Test("A note that turns out shorter takes the view with it")
    func theNoteShrinks() {
        var drag = draggedToTheEnd()
        drag.follow(offset: 28_000, end: 28_000, height: 700, isTracking: false)
        #expect(drag.isAtEnd)
    }

    @Test("Scrolled up, by the same finger or later, it is not at the end", arguments: [true, false])
    func scrolledUp(isTracking: Bool) {
        var drag = draggedToTheEnd()
        drag.follow(offset: 29_500, end: 30_000, height: 700, isTracking: isTracking)
        #expect(!drag.isAtEnd)
        drag.follow(offset: 29_500, end: 31_000, height: 700, isTracking: false)
        #expect(!drag.isAtEnd)
    }

    @Test("A fling to the end and a jump without a finger do not count")
    func otherWaysToTheEnd() {
        var fling = ScrollBarDragToTheEnd()
        for offset in stride(from: 0.0, through: 3_000, by: 300) { fling.follow(offset: offset, end: 3_000, height: 700, isTracking: offset < 600) }
        #expect(!fling.isAtEnd)
        var jump = ScrollBarDragToTheEnd()
        jump.follow(offset: 0, end: 30_000, height: 700, isTracking: false)
        jump.follow(offset: 30_000, end: 30_000, height: 700, isTracking: false)
        #expect(!jump.isAtEnd)
    }
}
