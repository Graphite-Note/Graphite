/**
 * File: PDFTapeAccessibility.swift
 * --------------------------------
 * Layer: UI
 * Description: The strips of tape over an iPad PDF page as VoiceOver, Switch Control and Voice Control find them: one
 *              element each, which says whether it covers or is uncovered and is activated to change that.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
import PDFKit
import GraphiteApple

/// One strip of tape of the page an objects view draws (`PDFPageObjectsOverInkView`).
final class PDFTapeAccessibilityElement: UIAccessibilityElement {
    fileprivate(set) var annotation: PDFAnnotation
    private let toggle: @MainActor (PDFAnnotation) -> Void

    init(annotation: PDFAnnotation, container: UIView, toggle: @escaping @MainActor (PDFAnnotation) -> Void) {
        self.annotation = annotation
        self.toggle = toggle
        super.init(accessibilityContainer: container)
        accessibilityLabel = "Tape"
        accessibilityTraits = .button
        describe()
    }

    /// Says what the strip shows now.
    func describe() {
        let isUncovered = annotation.isUncoveredTape
        accessibilityValue = isUncovered ? "Uncovered" : "Covering"
        accessibilityHint = isUncovered ? "Covers this part of the page again" : "Shows what is under it"
    }

    override func accessibilityActivate() -> Bool {
        toggle(annotation)
        describe()
        return true
    }
}

/// The elements of a page's strips, kept while the strips are redrawn so that VoiceOver stays on the one it activated.
@MainActor
struct PDFTapeAccessibilityElements {
    private(set) var elements: [PDFTapeAccessibilityElement] = []

    /// Follows the strips an objects view draws now.
    mutating func follow(_ strips: [PDFAnnotation], in container: UIView, toggle: @escaping @MainActor (PDFAnnotation) -> Void) {
        guard !strips.isEmpty || !elements.isEmpty else { return }
        let former = elements
        elements = strips.map { strip in
            guard let name = strip.persistentName, let kept = former.first(where: { element in element.annotation.persistentName == name }) else {
                return PDFTapeAccessibilityElement(annotation: strip, container: container, toggle: toggle)
            }
            kept.annotation = strip
            kept.describe()
            return kept
        }
        container.accessibilityElements = elements.isEmpty ? nil : elements
    }

    /// Puts each element where its strip shows, through the transform from the page to the container.
    func place(_ pageToContainer: CGAffineTransform) {
        for element in elements { element.accessibilityFrameInContainerSpace = element.annotation.bounds.applying(pageToContainer) }
    }
}
#endif
