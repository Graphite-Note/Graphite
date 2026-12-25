/**
 * File: ViewModeSwitchDemoVault.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A small made-up vault for the view switching tests: one long note of headings, wrapped paragraphs,
 *              lists, a picture, formulas, a table, a callout, code and an embedded note, every line of text marked
 *              with a token of its own (K100, K101, ...) that a test finds on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A made-up vault: nothing in it comes from a real note.
public enum ViewModeSwitchDemoVault {
    public static let notePath = "Signals/Long lecture.md"
    public static let embeddedNotePath = "Signals/Sampling summary.md"
    public static let picturePath = "Signals/Attachments/Spectrum.png"

    /// The long note's text. Each paragraph, item and table row starts with its own token, and a long paragraph has a
    /// token of its own every few words (K101a, K101b, ...), so a test can tell which line is where on screen whatever
    /// the view and however it wraps.
    public static var noteText: String {
        var marker = 100
        func nextMarker() -> String {
            defer { marker += 1 }
            return "K\(marker)"
        }
        // Each wrapped line of a long paragraph holds a token of its own.
        func filler(_ paragraphMarker: String) -> String {
            let words = ("a periodic signal is written as a sum of sines whose frequencies are whole multiples of the fundamental, "
                + "and the coefficients follow from the inner product of the signal with each sine over one period").split(separator: " ")
            var text: [String] = []
            for (wordIndex, word) in words.enumerated() {
                if wordIndex % 5 == 4 { text.append(paragraphMarker + String(UnicodeScalar(UInt8(97 + wordIndex / 5)))) }
                text.append(String(word))
            }
            // And the last line, however short.
            text.append(paragraphMarker + "z")
            return text.joined(separator: " ")
        }
        var sections: [String] = ["# Signals and systems", ""]
        for sectionNumber in 1...12 {
            sections.append("## Part \(sectionNumber)")
            sections.append("")
            let firstMarker = nextMarker()
            sections.append("\(firstMarker) The first paragraph of this part says that \(filler(firstMarker)).")
            sections.append("")
            sections.append("\(nextMarker()) A short paragraph.")
            sections.append("")
            switch sectionNumber % 6 {
            case 1:
                sections.append("![[Spectrum.png]]")
                sections.append("")
                let underMarker = nextMarker()
                sections.append("\(underMarker) Under the picture, \(filler(underMarker)).")
            case 2:
                sections.append("$$")
                sections.append("x(t) = \\sum_{k=-\\infty}^{\\infty} c_k e^{j k \\omega_0 t}")
                sections.append("$$")
                sections.append("")
                sections.append("\(nextMarker()) After the formula.")
                sections.append("")
                // Inline math draws its line taller in one view than in another: no token on it, whose place would be
                // read off a taller line.
                sections.append("With inline math $c_k = \\frac{1}{T} \\int_0^T x(t) dt$ in the line.")
            case 3:
                sections.append("| Name | Value |")
                sections.append("| --- | --- |")
                sections.append("| \(nextMarker()) rate | 48 kHz |")
                sections.append("| \(nextMarker()) bits | 24 |")
                sections.append("")
                sections.append("\(nextMarker()) After the table.")
            case 4:
                sections.append("![[Sampling summary]]")
                sections.append("")
                sections.append("\(nextMarker()) After the embedded note.")
            case 5:
                sections.append("> [!note] A callout")
                let calloutMarker = nextMarker()
                sections.append("> \(calloutMarker) Inside the callout, \(filler(calloutMarker)).")
                sections.append("")
                sections.append("```swift")
                // A token of its own family, K9 and the part's number, which leaves the others' numbers as they are.
                sections.append("let samples = (0..<64).map { index in sin(Double(index)) } // K9\(String(format: "%02d", sectionNumber))")
                sections.append("```")
                sections.append("")
                sections.append("\(nextMarker()) After the code.")
            default:
                let itemMarker = nextMarker()
                sections.append("- \(itemMarker) The first item of a list, \(filler(itemMarker)).")
                sections.append("- \(nextMarker()) The second item.")
                sections.append("    - \(nextMarker()) A nested item.")
                sections.append("1. \(nextMarker()) A numbered item.")
            }
            sections.append("")
            let lastMarker = nextMarker()
            // The paragraph's last line ends with its last token, as every paragraph's does.
            sections.append("\(lastMarker) The last paragraph of part \(sectionNumber) ends the part: \(filler(lastMarker)).")
            sections.append("")
        }
        return sections.joined(separator: "\n")
    }

    /// The markers of lines that are not paragraphs the person reads in every view: table rows and callout lines, which
    /// Live Preview and the reading view draw as blocks of their own size.
    public static var markersOutsideParagraphs: Set<String> {
        var markers: Set<String> = []
        for line in noteText.components(separatedBy: "\n") where line.hasPrefix("|") || line.hasPrefix(">") {
            var searchStart = line.startIndex
            while let range = line.range(of: #"K\d{3}[a-z]?"#, options: .regularExpression, range: searchStart..<line.endIndex) {
                markers.insert(String(line[range]))
                searchStart = range.upperBound
            }
        }
        return markers
    }

    /// The markers of the code's lines, which Live Preview and Source draw as lines of text and the reading view as a
    /// block of its own size.
    public static var markersInCode: Set<String> {
        var markers: Set<String> = []
        var isInCode = false
        for line in noteText.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                isInCode.toggle()
                continue
            }
            guard isInCode, let range = line.range(of: #"K\d{3}"#, options: .regularExpression) else { continue }
            markers.insert(String(line[range]))
        }
        return markers
    }

    public static let embeddedNoteText = "Sampling above twice the highest frequency keeps every component.\n\nAliasing folds the rest back.\n"

    /// Writes the note, the note it embeds and its picture.
    public static func write(into vault: TemporaryVault) throws {
        try vault.writeFile(notePath, text: noteText)
        try vault.writeFile(embeddedNotePath, text: embeddedNoteText)
        try vault.writeFile(picturePath, data: try picture(width: 640, height: 280))
    }

    /// A grey PNG with a darker band, a picture as wide as a lecture's figure.
    public static func picture(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        context.setFillColor(CGColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.3, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: height / 3, width: width, height: height / 3))
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}

/// Which line a switch between the views must leave where it was, for the tests on the Mac and on the devices.
public struct ViewModeSwitchLineRule: Sendable {
    /// How far a line may move and still count as where it was.
    public let allowedMovePoints: CGFloat
    /// How far below the pane's top a line's middle is, at least, when the top edge does not cut it.
    public let cutLineMargin: CGFloat

    public init(allowedMovePoints: CGFloat, cutLineMargin: CGFloat) {
        self.allowedMovePoints = allowedMovePoints
        self.cutLineMargin = cutLineMargin
    }

    /// A marker of each line taken as the line read at the top, `readTop`, from the markers shown below it by
    /// the y of their line's middle: the first line, and with it the line below when the top edge cuts the first by a few
    /// points. The views take a line cut that much as read or not (NoteViewSwitchPlacement.isRead) and keep it or the
    /// next line still, the other moving by the views' different spacing; a test, whose place for the cut line is read
    /// off the letters that show, checks that one of the two stays. A line holds several markers on one row (K148g and
    /// K148z): the line below is the first marker on another row, not the second marker.
    public func linesRead(_ shownMarkers: [String: CGFloat], readTop: CGFloat) -> [(marker: String, y: CGFloat)] {
        let markers: [(marker: String, y: CGFloat)] = shownMarkers.map { marker, y in (marker: marker, y: y) }
        let sorted = markers.sorted { (first: (marker: String, y: CGFloat), second: (marker: String, y: CGFloat)) -> Bool in
            first.y == second.y ? first.marker < second.marker : first.y < second.y
        }
        guard let first = sorted.first else { return [] }
        guard first.y < readTop + cutLineMargin, let lineBelow = sorted.first(where: { marker in marker.y > first.y + allowedMovePoints }) else {
            return [first]
        }
        return [first, lineBelow]
    }

    /// Whether a frame of a switch shows a line read at the top (`linesRead`) where it was, by any marker of its row: the
    /// text recognition misses one now and then. A blank frame shows none, and another part of the note none there.
    public func showsLinesRead(of shownMarkers: [String: CGFloat], readTop: CGFloat, in frame: [String: CGFloat]) -> Bool {
        linesRead(shownMarkers, readTop: readTop).contains { line in
            shownMarkers.contains { marker, y in
                abs(y - line.y) <= allowedMovePoints && frame[marker].map { yInFrame in abs(yInFrame - y) <= allowedMovePoints } ?? false
            }
        }
    }

    /// Why `marker`, at `yBefore` before the switch, did not stay through it, nil when it stayed: shown where it was once
    /// the view settled, and in a frame before that where it was or not at all.
    public func moveFailure(of marker: String, from yBefore: CGFloat, in samples: [(moment: String, positions: [String: CGFloat])],
                            through switchName: String) -> String? {
        let report = samples.map { sample in
            "\(sample.moment): " + (sample.positions[marker].map { y in String(format: "%+.1f", y - yBefore) } ?? "not shown")
        }.joined(separator: ", ")
        guard let settled = samples.last?.positions[marker] else { return "\(marker) is shown after \(switchName) (\(report))" }
        guard abs(settled - yBefore) <= allowedMovePoints else { return "\(marker) stays through \(switchName) (\(report))" }
        let seenElsewhere = samples.dropLast().contains { sample in
            sample.positions[marker].map { y in abs(y - yBefore) > allowedMovePoints } ?? false
        }
        return seenElsewhere ? "\(marker) is not seen elsewhere first through \(switchName) (\(report))" : nil
    }
}
