/**
 * File: PDFTextBoxTextConversion.swift
 * ------------------------------------
 * Layer: UI
 * Description: A text box's runs as the attributed text of the view it is typed in, on the iPad and the Mac, and back.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 13/11/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore
import GraphiteApple

/// A text box's runs as the attributed text of the view it is typed in, and back. The view
/// shows the box at the PDF's zoom: every size is the box's times `scale`, so the text is
/// laid out as on the page and drawn as sharp as the screen.
enum PDFTextBoxTextConversion {
    /// Where the looks of a run are kept in the attributed text, so a family the font does
    /// not name the same (a family this device lacks) comes back as the box had it.
    static let attributesKey = NSAttributedString.Key("GraphiteTextBoxAttributes")

    static func attributedText(of runs: [PDFTextRun], style: PDFTextBoxStyle, scale: CGFloat) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for run in runs {
            text.append(NSAttributedString(string: run.text, attributes: textAttributes(of: run.attributes, style: style, scale: scale)))
        }
        return text
    }

    /// The attributes text typed with these looks takes, at `scale`.
    static func textAttributes(of attributes: PDFTextAttributes, style: PDFTextBoxStyle, scale: CGFloat) -> [NSAttributedString.Key: Any] {
        let postScriptFont = PDFTextBoxFonts.postScriptFont(for: attributes, scale: Double(scale))
        let font = PlatformFont(name: postScriptFont.name, size: CGFloat(postScriptFont.pointSize))
            ?? PlatformFont.systemFont(ofSize: CGFloat(attributes.fontSize) * scale)
        var textAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: platformColor(attributes.color),
            .paragraphStyle: paragraphStyle(of: style),
            attributesKey: PDFTextAttributesBox(attributes, scale: scale),
        ]
        if attributes.isUnderlined { textAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if let link = attributes.link { textAttributes[.link] = link }
        return textAttributes
    }

    static func paragraphStyle(of style: PDFTextBoxStyle) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        case .justified: .justified
        }
        paragraph.lineHeightMultiple = CGFloat(style.lineSpacing)
        return paragraph
    }

    /// The runs of the attributed text, sizes taken back to the page's by the zoom each was set at, else by `scale`. Bold,
    /// italic and underline changed in the text view (⌘B, its menu) are read from the font and
    /// the underline; the rest of each run's looks from what it was typed with.
    static func runs(of text: NSAttributedString, scale: CGFloat, typingDefaults: PDFTextAttributes) -> [PDFTextRun] {
        var runs: [PDFTextRun] = []
        let string = text.string as NSString
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let setLooks = attributes[attributesKey] as? PDFTextAttributesBox
            let scaleOfRun = setLooks?.scale ?? scale
            var looks = setLooks?.attributes ?? typingDefaults
            if let font = attributes[.font] as? PlatformFont {
                looks.isBold = isBold(font)
                looks.isItalic = isItalic(font)
                if scaleOfRun > 0 { looks.fontSize = min(max(Double(font.pointSize / scaleOfRun), PDFTextAttributes.fontSizeRange.lowerBound),
                                                         PDFTextAttributes.fontSizeRange.upperBound) }
            }
            looks.isUnderlined = ((attributes[.underlineStyle] as? Int) ?? 0) != 0
            if let color = (attributes[.foregroundColor] as? PlatformColor).flatMap(textColor(of:)) { looks.color = color }
            looks.link = attributes[.link] as? URL ?? (attributes[.link] as? String).flatMap(URL.init(string:))
            runs.append(PDFTextRun(text: string.substring(with: range), attributes: looks))
        }
        return PDFTextRun.normalized(runs)
    }

    /// Whether some of the text was set at another zoom than `scale`: Undo in the text view brings text back as it was
    /// when it was deleted, before the PDF was zoomed.
    static func holdsText(of text: NSAttributedString, setAtAnotherScaleThan scale: CGFloat) -> Bool {
        var isFound = false
        text.enumerateAttribute(attributesKey, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            guard let setLooks = value as? PDFTextAttributesBox, abs(setLooks.scale - scale) > 0.001 else { return }
            isFound = true
            stop.pointee = true
        }
        return isFound
    }

    #if canImport(UIKit)
    private static func platformColor(_ color: PDFTextColor) -> UIColor { UIColor(cgColor: PDFTextBoxLayout.cgColor(color)) }
    private static func isBold(_ font: UIFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.traitBold) }
    private static func isItalic(_ font: UIFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.traitItalic) }
    #else
    private static func platformColor(_ color: PDFTextColor) -> NSColor { NSColor(cgColor: PDFTextBoxLayout.cgColor(color)) ?? .black }
    private static func isBold(_ font: NSFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.bold) }
    private static func isItalic(_ font: NSFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.italic) }
    #endif

    private static func textColor(of color: PlatformColor) -> PDFTextColor? {
        guard let components = color.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                                       intent: .defaultIntent, options: nil)?.components, components.count >= 3 else { return nil }
        return PDFTextColor(red: Double(components[0]), green: Double(components[1]), blue: Double(components[2]))
    }
}

/// A run's looks kept as an attribute value of attributed text, which takes objects.
final class PDFTextAttributesBox: NSObject {
    let attributes: PDFTextAttributes
    /// The zoom the run's font was made for.
    let scale: CGFloat

    init(_ attributes: PDFTextAttributes, scale: CGFloat) {
        self.attributes = attributes
        self.scale = scale
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PDFTextAttributesBox else { return false }
        return other.attributes == attributes && other.scale == scale
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(attributes)
        hasher.combine(scale)
        return hasher.finalize()
    }
}
