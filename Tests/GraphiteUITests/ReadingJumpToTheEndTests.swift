/**
 * File: ReadingJumpToTheEndTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A jump that stands where the reading view's stack counted the end, while the note is longer, is short. A
 *              scroll by fingers, a jump elsewhere and a scroll back up are not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import Testing
@testable import GraphiteUI

@Suite("Reading's jump to the note's end")
struct ReadingJumpToTheEndTests {
    @Test("A jump to the counted end is short once the note turns out to be longer, and only once")
    func theNoteGrowsAfterTheJump() {
        var jump = ReadingJumpToTheEnd()
        let isShortAtOnce = jump.isShort(from: 0, end: 5_867, to: 5_867, end: 5_867, height: 700)
        #expect(!isShortAtOnce, "The stack still counts the end there")
        let isShortOnceLonger = jump.isShort(from: 5_867, end: 5_867, to: 5_867, end: 22_877, height: 700)
        #expect(isShortOnceLonger)
        let isShortAgain = jump.isShort(from: 5_867, end: 22_877, to: 5_867, end: 23_000, height: 700)
        #expect(!isShortAgain, "One request for one jump")
    }

    @Test("A jump and the longer note in one step are short")
    func theNoteGrowsWithTheJump() {
        var jump = ReadingJumpToTheEnd()
        let isShort = jump.isShort(from: 0, end: 5_867, to: 5_867, end: 22_877, height: 700)
        #expect(isShort)
    }

    @Test("Small steps, as a finger scrolls, never are")
    func aScrollByFingers() {
        var jump = ReadingJumpToTheEnd()
        var offset = 0.0
        while offset < 6_000 {
            let isShort = jump.isShort(from: offset, end: offset + 300, to: offset + 300, end: offset + 900, height: 700)
            #expect(!isShort)
            offset += 300
        }
    }

    @Test("A jump that ends elsewhere, was scrolled back or was given up is not", arguments: ["elsewhere", "scrolled back", "given up"])
    func noJumpToTheEnd(afterwards: String) {
        var jump = ReadingJumpToTheEnd()
        let end = 5_867.0
        let place = afterwards == "elsewhere" ? 3_000.0 : end
        _ = jump.isShort(from: 0, end: end, to: place, end: end, height: 700)
        if afterwards == "scrolled back" {
            _ = jump.isShort(from: place, end: end, to: place - 50, end: end, height: 700)
            _ = jump.isShort(from: place - 50, end: end, to: place, end: end, height: 700)
        } else if afterwards == "given up" {
            jump.end()
        }
        let isShort = jump.isShort(from: place, end: end, to: place, end: 22_877, height: 700)
        #expect(!isShort)
    }
}
