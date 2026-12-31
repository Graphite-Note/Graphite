/**
 * File: PDFDateText.swift
 * -----------------------
 * Layer: Apple
 * Description: A date as the text PDFKit writes for an annotation's date, made without the date formatter PDFKit
 *              builds again for each annotation.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */
import Foundation

/// The text of a date in a PDF as PDFKit writes it into a document read from a file: to the second, in the device's
/// time zone and with its offset, `D:20261231000536+02'00'`, or `D:20261230220536Z00'00'` where the offset is zero.
enum PDFDateText {
    static func text(for date: Date) -> String {
        var time = time_t(date.timeIntervalSince1970.rounded(.down))
        var parts = tm()
        localtime_r(&time, &parts)
        let digits = String(format: "%04d%02d%02d%02d%02d%02d", Int(parts.tm_year) + 1_900, Int(parts.tm_mon) + 1, Int(parts.tm_mday),
                            Int(parts.tm_hour), Int(parts.tm_min), Int(parts.tm_sec))
        let offsetMinutes = parts.tm_gmtoff / 60
        guard offsetMinutes != 0 else { return "D:\(digits)Z00'00'" }
        let offset = String(format: "%02d'%02d'", abs(offsetMinutes) / 60, abs(offsetMinutes) % 60)
        return "D:\(digits)\(offsetMinutes < 0 ? "-" : "+")\(offset)"
    }

    /// The date of a text as made here, whatever its offset; nil for any other text.
    static func date(from text: String) -> Date? {
        let characters = Array(text.utf8)
        guard characters.count == 23, text.hasPrefix("D:"), characters[19] == UInt8(ascii: "'"), characters[22] == UInt8(ascii: "'") else { return nil }
        func number(_ start: Int, _ length: Int) -> Int32? {
            characters[start..<start + length].reduce(Int32?(0)) { number, character in
                guard let number, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(character) else { return nil }
                return number * 10 + Int32(character - UInt8(ascii: "0"))
            }
        }
        guard let year = number(2, 4), let month = number(6, 2), let day = number(8, 2), let hour = number(10, 2), let minute = number(12, 2),
              let second = number(14, 2), let offsetHours = number(17, 2), let offsetMinutes = number(20, 2) else { return nil }
        let direction: Int
        switch characters[16] {
        case UInt8(ascii: "+"), UInt8(ascii: "Z"): direction = 1
        case UInt8(ascii: "-"): direction = -1
        default: return nil
        }
        var parts = tm()
        parts.tm_year = year - 1_900
        parts.tm_mon = month - 1
        parts.tm_mday = day
        parts.tm_hour = hour
        parts.tm_min = minute
        parts.tm_sec = second
        return Date(timeIntervalSince1970: TimeInterval(timegm(&parts) - direction * (Int(offsetHours) * 60 + Int(offsetMinutes)) * 60))
    }
}
