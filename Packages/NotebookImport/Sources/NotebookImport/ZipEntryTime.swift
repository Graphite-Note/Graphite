/**
 * File: ZipEntryTime.swift
 * ------------------------
 * Layer: Apple
 * Description: When a file in a ZIP archive was last changed, as its entry in the archive's directory says it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The times an entry records: the format's own, on the clock of whoever made the archive and to two seconds, and the
/// exact one that the Finder and `zip` add in an extra field.
struct ZipEntryTime: Sendable, Equatable {
    /// Bits 0–4 the seconds halved, 5–10 the minute, 11–15 the hour.
    private let time: UInt16
    /// Bits 0–4 the day, 5–8 the month, 9–15 the years since 1980.
    private let day: UInt16
    private let secondsSince1970: Int32?

    /// Midnight of 1 January 1980, the earliest the format can say.
    private static let firstMoment: (day: UInt16, time: UInt16) = (0x21, 0)
    /// The extra fields that hold a time counted from 1970: "UT", after a byte whose first bit says it is there, and the
    /// older "UX" of the Finder, after the time the file was last read.
    private static let timeFieldIdentifier: UInt16 = 0x5455, olderTimeFieldIdentifier: UInt16 = 0x5855

    init(time: UInt16, day: UInt16, extraFields: UnsafeRawBufferPointer) {
        self.time = time
        self.day = day
        secondsSince1970 = Self.secondsSince1970(inExtraFields: extraFields)
    }

    /// Nil when the entry has no time, or one that is no date.
    func date(in timeZone: TimeZone) -> Date? {
        if let secondsSince1970 { return Date(timeIntervalSince1970: TimeInterval(secondsSince1970)) }
        // Written by programs that keep no time.
        guard (day, time) != Self.firstMoment else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(calendar: calendar, year: 1980 + Int(day >> 9), month: Int(day >> 5 & 0xF), day: Int(day & 0x1F),
                                        hour: Int(time >> 11), minute: Int(time >> 5 & 0x3F), second: Int(time & 0x1F) * 2)
        guard components.isValidDate else { return nil }
        return components.date
    }

    /// Each extra field is its identifier, its length and that many bytes.
    private static func secondsSince1970(inExtraFields fields: UnsafeRawBufferPointer) -> Int32? {
        var offset = 0
        while let identifier = LittleEndianInteger.read(UInt16.self, in: fields, at: offset),
              let byteCount = LittleEndianInteger.read(UInt16.self, in: fields, at: offset + 2) {
            let contents = offset + 4, end = contents + Int(byteCount)
            guard end <= fields.count else { return nil }
            if identifier == timeFieldIdentifier, byteCount >= 5, fields[contents] & 1 != 0 {
                return LittleEndianInteger.read(Int32.self, in: fields, at: contents + 1)
            }
            if identifier == olderTimeFieldIdentifier, byteCount >= 8 { return LittleEndianInteger.read(Int32.self, in: fields, at: contents + 4) }
            offset = end
        }
        return nil
    }
}
