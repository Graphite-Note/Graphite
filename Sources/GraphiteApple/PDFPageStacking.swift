/**
 * File: PDFPageStacking.swift
 * ---------------------------
 * Layer: Apple
 * Description: The stacking order of a PDF page's pictures, text boxes, shapes and Pencil ink in its annotations
 *              (`PDFStackingOrder`): arranging an object, keeping an edited object in its place, and where new
 *              strokes and pictures go.
 *
 * Authors: Bahey Shalash
 * Version: 0.52
 * Date: 01/01/2027
 */
import Foundation
import PDFKit
import GraphiteCore

/// Why an arrangement was not made.
public enum PDFStackingError: Error, LocalizedError, Equatable {
    /// The object the arrangement names is no longer on its page, as after an undo.
    case objectMissing
    /// The annotation is not a picture, text box or shape Graphite arranges.
    case notArrangeable

    public var errorDescription: String? {
        switch self {
        case .objectMissing: "This object no longer exists."
        case .notArrangeable: "Only images, text boxes and shapes can be arranged."
        }
    }
}

/// Where a deleted object, or a mark on text, was on its page, for Undo to put it back there (`PDFEdit.putBack`).
public struct PDFObjectPlace: Equatable, Sendable {
    enum Neighbour: Equatable, Sendable {
        /// The page's ink, of which the shown document and the written one can have other annotations.
        case ink
        /// `position` tells it from those lower on the page that are alike: other applications often name none.
        case annotation(PDFAnnotationReference, position: Int)
    }

    /// Its place among the page's layers (`PDFStackingOrder.layers`); nil for a mark, which is none.
    let layerPosition: Int?
    /// What lay right over it; nil when nothing did.
    let neighbourOver: Neighbour?
}

/// A page's stacking order is its annotation order, which every reader follows, so the order is
/// kept in the ordinary file. PDFKit only appends annotations: a change takes the page's last
/// layers off and adds them back (`PDFStackingOrder.change(to:)`). When a shape or text box of another
/// application is among them, the marks that lay over it are taken off and added back too, so that
/// application's annotations keep their order (`addingMarksOverOthersObjects`); an object that is
/// changed, or put back by Undo, goes under what lay over it, so those are taken off and added back
/// too, which leaves everything they hold as it was.
extension PDFPageManager {
    /// What an annotation is to the stacking order.
    static func stackingEntry(of annotation: PDFAnnotation) -> PDFStackingEntry {
        if annotation.value(forAnnotationKey: groupKey) != nil { return .ink }
        if let ownerName = (annotation.value(forAnnotationKey: textBoxLinkOwnerKey) ?? annotation.value(forAnnotationKey: sectionLinkOwnerKey)) as? String {
            return .attached(ownerName: ownerName)
        }
        if isPicture(annotation) { return .object(.picture, name: annotation.persistentName) }
        if annotation.type == PDFTextBox.annotationTypeName { return .object(.textBox, name: annotation.persistentName) }
        if PDFShape.isShape(annotation) { return .object(PDFShape.isTape(annotation) ? .tape : .shape, name: annotation.persistentName) }
        return .fixed
    }

    /// The page's annotations and their stacking order.
    static func stacking(of page: PDFPage) -> (annotations: [PDFAnnotation], order: PDFStackingOrder) {
        let annotations = page.annotations
        return (annotations, PDFStackingOrder(entries: annotations.map(stackingEntry(of:))))
    }

    /// The annotations that are over the ink, or over where a first stroke goes, which new strokes
    /// go under, with the marks over another application's objects among them. Only the annotations after the last stroke
    /// are read, so a stroke costs the same on a full page (FR-104): of such objects with more than
    /// `maximumMarksTakenOffForAStroke` marks over them, none is taken off, and the stroke goes over them.
    public static func annotationsOverInk(of page: PDFPage) -> [PDFAnnotation] {
        let annotations = page.annotations
        let start = annotations.lastIndex { annotation in annotation.value(forAnnotationKey: groupKey) != nil } ?? annotations.startIndex
        let tail = Array(annotations[start...])
        let order = PDFStackingOrder(entries: tail.map(stackingEntry(of:)))
        let overInk = order.annotationIndicesOverInk
        let withMarks = addingMarksOverOthersObjects(to: overInk, of: tail, entries: order.entries)
        guard withMarks.count - overInk.count > maximumMarksTakenOffForAStroke else { return withMarks.map { index in tail[index] } }
        return overInk.filter { index in !mayBeOthersObject(tail[index], entry: order.entries[index]) }.map { index in tail[index] }
    }

    /// Taking an annotation off its page and adding it back takes PDFKit about 0.1 ms, and more on a page of thousands.
    static let maximumMarksTakenOffForAStroke = 100

    /// Whether the annotation is a shape or text box that may be another application's. Nothing in a shape says whose it is.
    private static func mayBeOthersObject(_ annotation: PDFAnnotation, entry: PDFStackingEntry) -> Bool {
        guard case .object(let kind, _) = entry else { return false }
        return switch kind {
        case .picture, .tape: false
        case .textBox: !PDFTextBox.hasRecord(annotation)
        case .shape: true
        }
    }

    /// The annotations taken off the page and added back, by index and in that order, with the marks that lay over a shape or
    /// text box of another application among them, each still over what it lay over. Without them the object would come to
    /// lie over its own application's marks.
    private static func addingMarksOverOthersObjects(to indicesAddedBack: [Int], of annotations: [PDFAnnotation], entries: [PDFStackingEntry]) -> [Int] {
        var indicesInOrder = Set(indicesAddedBack.filter { index in mayBeOthersObject(annotations[index], entry: entries[index]) })
        guard let lowestObject = indicesInOrder.min() else { return indicesAddedBack }
        var addedBack = indicesAddedBack
        for markIndex in (lowestObject + 1)..<annotations.count where entries[markIndex] == .fixed && isDrawnOnThePage(annotations[markIndex]) {
            guard let lastUnder = addedBack.lastIndex(where: { index in index < markIndex && indicesInOrder.contains(index) }) else { continue }
            var position = lastUnder + 1
            // Over Graphite's own objects it lay over too.
            while position < addedBack.count, addedBack[position] < markIndex { position += 1 }
            addedBack.insert(markIndex, at: position)
            indicesInOrder.insert(markIndex)
        }
        return addedBack
    }

    /// Puts the layers in `newOrder`.
    static func reorder(_ page: PDFPage, annotations: [PDFAnnotation], from order: PDFStackingOrder, to newOrder: [PDFStackingOrder.Layer]) {
        let addedBack = addingMarksOverOthersObjects(to: order.change(to: newOrder).annotationIndicesAddedBack, of: annotations, entries: order.entries)
            .map { index in annotations[index] }
        for annotation in addedBack { page.removeAnnotation(annotation) }
        for annotation in addedBack { page.addBack(annotation) }
    }

    /// Arranges a picture, text box or shape (`PDFEdit.arrange`).
    static func arrange(_ reference: PDFAnnotationReference, _ arrangement: PDFArrangement, on page: PDFPage) throws {
        guard let annotation = referencedAnnotation(reference, on: page) else { throw PDFStackingError.objectMissing }
        let (annotations, order) = stacking(of: page)
        guard let annotationIndex = annotations.firstIndex(where: { candidate in candidate === annotation }),
              let layer = order.layer(ofObjectAt: annotationIndex) else { throw PDFStackingError.notArrangeable }
        guard let newOrder = order.arranged(layer, arrangement) else { return }
        reorder(page, annotations: annotations, from: order, to: newOrder)
    }

    /// Arranges the page's ink as one layer (`PDFEdit.arrangeInk`).
    static func arrangeInk(_ arrangement: PDFArrangement, on page: PDFPage) {
        let (annotations, order) = stacking(of: page)
        guard let newOrder = order.arranged(.ink, arrangement) else { return }
        reorder(page, annotations: annotations, from: order, to: newOrder)
    }

    /// The object layers of the annotations the references name; throws when one is no longer on the page.
    private static func objectLayers(of references: [PDFAnnotationReference], on page: PDFPage, annotations: [PDFAnnotation],
                                     order: PDFStackingOrder) throws -> [PDFStackingOrder.Layer] {
        try references.map { reference in
            guard let annotation = referencedAnnotation(reference, on: page) else { throw PDFStackingError.objectMissing }
            guard let layer = annotations.firstIndex(where: { candidate in candidate === annotation }).flatMap(order.layer(ofObjectAt:)) else {
                throw PDFStackingError.notArrangeable
            }
            return layer
        }
    }

    /// Arranges several pictures, text boxes and shapes of a page together (`PDFEdit.arrangeTogether`).
    static func arrangeTogether(_ references: [PDFAnnotationReference], _ arrangement: PDFArrangement, on page: PDFPage) throws {
        let (annotations, order) = stacking(of: page)
        let group = try objectLayers(of: references, on: page, annotations: annotations, order: order)
        guard let newOrder = order.arranged(together: Set(group), arrangement) else { return }
        reorder(page, annotations: annotations, from: order, to: newOrder)
    }

    /// Puts several objects at these places among the page's layers (`PDFEdit.placeObjects`).
    static func place(_ references: [PDFAnnotationReference], at positions: [Int], on page: PDFPage) throws {
        let (annotations, order) = stacking(of: page)
        let layers = try objectLayers(of: references, on: page, annotations: annotations, order: order)
        guard let newOrder = order.placing(Array(zip(layers, positions)).map { layer, position in (layer: layer, position: position) }) else { return }
        reorder(page, annotations: annotations, from: order, to: newOrder)
    }

    /// The object layers of the annotations that are a page's objects; the others are left out.
    private static func objectLayers(of objectAnnotations: [PDFAnnotation], annotations: [PDFAnnotation],
                                     order: PDFStackingOrder) -> Set<PDFStackingOrder.Layer> {
        Set(objectAnnotations.compactMap { objectAnnotation in
            annotations.firstIndex { candidate in candidate === objectAnnotation }.flatMap(order.layer(ofObjectAt:))
        })
    }

    /// The arrangements that would move some of these objects arranged together, for the menus
    /// that offer them; annotations that are not objects of the page are left out.
    public static func possibleArrangements(of objectAnnotations: [PDFAnnotation], on page: PDFPage) -> Set<PDFArrangement> {
        let (annotations, order) = stacking(of: page)
        let group = objectLayers(of: objectAnnotations, annotations: annotations, order: order)
        let arrangements: [PDFArrangement] = [.bringToFront, .bringForward, .sendBackward, .sendToBack]
        return Set(arrangements.filter { arrangement in order.arranged(together: group, arrangement) != nil })
    }

    /// The annotations that are objects of the page, each once, in the page's stacking order, the lowest first.
    public static func objectAnnotations(among candidates: [PDFAnnotation], on page: PDFPage) -> [PDFAnnotation] {
        let (annotations, order) = stacking(of: page)
        let group = objectLayers(of: candidates, annotations: annotations, order: order)
        return order.layers.compactMap { layer in
            guard group.contains(layer), case .object(let annotationIndex) = layer else { return nil }
            return annotations[annotationIndex]
        }
    }

    /// Where the object is among the page's layers (`PDFStackingOrder.layers`), or nil when it is not one.
    public static func stackingPosition(of annotation: PDFAnnotation, on page: PDFPage) -> Int? {
        let (annotations, order) = stacking(of: page)
        return annotations.firstIndex { candidate in candidate === annotation }
            .flatMap(order.layer(ofObjectAt:)).flatMap(order.position(of:))
    }

    /// Where the annotation a reference names is among the page's layers, or nil when it is not an object.
    public static func stackingPosition(of reference: PDFAnnotationReference, on page: PDFPage) -> Int? {
        referencedAnnotation(reference, on: page).flatMap { annotation in stackingPosition(of: annotation, on: page) }
    }

    /// The arrangements that would move the object, for the menus that offer them.
    public static func possibleArrangements(of annotation: PDFAnnotation, on page: PDFPage) -> Set<PDFArrangement> {
        let (annotations, order) = stacking(of: page)
        guard let layer = annotations.firstIndex(where: { candidate in candidate === annotation }).flatMap(order.layer(ofObjectAt:)) else { return [] }
        let arrangements: [PDFArrangement] = [.bringToFront, .bringForward, .sendBackward, .sendToBack]
        return Set(arrangements.filter { arrangement in order.arranged(layer, arrangement) != nil })
    }

    /// Where the page's ink is among its layers, or nil on a page without ink.
    public static func inkStackingPosition(on page: PDFPage) -> Int? {
        stacking(of: page).order.position(of: .ink)
    }

    /// Ink to Front and Ink to Back, those that would move the page's ink.
    public static func possibleInkArrangements(on page: PDFPage) -> Set<PDFArrangement> {
        let order = stacking(of: page).order
        let arrangements: [PDFArrangement] = [.bringToFront, .sendToBack]
        return Set(arrangements.filter { arrangement in order.arranged(.ink, arrangement) != nil })
    }

    /// The objects of the page, Graphite's pictures and text boxes and every shape, the topmost
    /// first, for finding what is under a point.
    public static func objectAnnotationsTopmostFirst(on page: PDFPage) -> [PDFAnnotation] {
        let (annotations, order) = stacking(of: page)
        return order.layers.reversed().compactMap { layer in
            guard case .object(let annotationIndex) = layer else { return nil }
            return annotations[annotationIndex]
        }
    }

    /// Whether the annotation covers what is under it. Links, form fields and the windows of comments do not, and keep
    /// their places.
    static func isDrawnOnThePage(_ annotation: PDFAnnotation) -> Bool {
        if case .fixed = stackingEntry(of: annotation) { return !["Link", "Widget", "Popup"].contains(annotation.type) }
        return true
    }

    /// An object and the links over its text.
    private static func objectWithItsLinks(_ object: PDFAnnotation, among annotations: [PDFAnnotation]) -> [PDFAnnotation] {
        guard let name = object.persistentName else { return [object] }
        return [object] + annotations.filter { annotation in stackingEntry(of: annotation) == .attached(ownerName: name) }
    }

    /// What is drawn over an object: every annotation after it but its own links, the lowest first.
    private static func annotationsOver(_ object: PDFAnnotation, on page: PDFPage) -> [PDFAnnotation] {
        let annotations = page.annotations
        guard let index = annotations.firstIndex(where: { candidate in candidate === object }) else { return [] }
        let annotationsAfter = annotations[(index + 1)...]
        let links = objectWithItsLinks(object, among: Array(annotationsAfter)).dropFirst()
        return annotationsAfter.filter { annotation in isDrawnOnThePage(annotation) && !links.contains { link in link === annotation } }
    }

    /// Takes an object off the page, with `removeFormer`, and adds what replaces it, with
    /// `addReplacement`, which adds it on top; the replacement goes where the former was, under
    /// everything that lay over it, another application's marks among them: at once, or with the objects it is replaced
    /// together with (`replacingObjectsTogether`).
    static func replaceKeepingItsPlace(_ former: PDFAnnotation, on page: PDFPage, removeFormer: () -> Void, addReplacement: () throws -> Void) rethrows {
        if let replacementsTogether = page.document?.replacementsTogether {
            return try replacementsTogether.replace(former, on: page, removeFormer: removeFormer, addReplacement: addReplacement)
        }
        let annotationsOver = annotationsOver(former, on: page)
        removeFormer()
        try addReplacement()
        for annotation in annotationsOver { page.removeAnnotation(annotation) }
        for annotation in annotationsOver { page.addBack(annotation) }
    }

    /// Where an object is on its page, or nil when the annotation is not one.
    public static func place(of object: PDFAnnotation, on page: PDFPage) -> PDFObjectPlace? {
        page.document?.replacementsTogether?.putInOrder()
        guard let layerPosition = stackingPosition(of: object, on: page) else { return nil }
        let neighbour = annotationsOver(object, on: page).first.map { annotation in neighbourPlace(annotation, over: object, on: page) }
        return PDFObjectPlace(layerPosition: layerPosition, neighbourOver: neighbour)
    }

    /// Where a highlight, underline or strikethrough is on its page. Nil when nothing but Graphite's ink covers any of it:
    /// it looks the same on top then, and nothing has to be taken off the page to put it back.
    public static func place(ofMark mark: PDFAnnotation, on page: PDFPage) -> PDFObjectPlace? {
        page.document?.replacementsTogether?.putInOrder()
        let annotationsOver = annotationsOver(mark, on: page)
        let isCovered = annotationsOver.contains { annotation in annotation.bounds.intersects(mark.bounds) && stackingEntry(of: annotation) != .ink }
        guard isCovered, let lowestOver = annotationsOver.first else { return nil }
        return PDFObjectPlace(layerPosition: nil, neighbourOver: neighbourPlace(lowestOver, over: mark, on: page))
    }

    private static func neighbourPlace(_ annotation: PDFAnnotation, over annotationUnder: PDFAnnotation, on page: PDFPage) -> PDFObjectPlace.Neighbour {
        if stackingEntry(of: annotation) == .ink { return .ink }
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: 0)
        let annotationsUnder = page.annotations.prefix { candidate in candidate !== annotation }
        return .annotation(reference, position: annotationsUnder.count { candidate in candidate !== annotationUnder && reference.matches(candidate) })
    }

    /// Where the object a reference names is on its page.
    public static func place(of reference: PDFAnnotationReference, on page: PDFPage) -> PDFObjectPlace? {
        referencedAnnotation(reference, on: page).flatMap { annotation in place(of: annotation, on: page) }
    }

    /// Puts an object just added back to a page where it was before it was deleted (`PDFEdit.putBack`). When what lay over
    /// it is not on the page, it goes to its place among the page's layers, and a mark stays on top.
    static func putBack(_ reference: PDFAnnotationReference, at place: PDFObjectPlace, on page: PDFPage) throws {
        guard let object = referencedAnnotation(reference, on: page) else { throw PDFStackingError.objectMissing }
        let annotations = page.annotations
        let objectWithItsLinks = objectWithItsLinks(object, among: annotations)
        let others = annotations.filter { annotation in !objectWithItsLinks.contains { member in member === annotation } }
        let neighbourIndex: Int? = switch place.neighbourOver {
        case nil: nil
        case .ink: others.firstIndex { annotation in stackingEntry(of: annotation) == .ink }
        case .annotation(let neighbour, let position): others.indices.filter { index in neighbour.matches(others[index]) }.dropFirst(position).first
        }
        guard let neighbourIndex else {
            if let layerPosition = place.layerPosition { try arrange(reference, .position(layerPosition), on: page) }
            return
        }
        let addedBack = objectWithItsLinks + others[neighbourIndex...].filter(isDrawnOnThePage)
        for annotation in addedBack { page.removeAnnotation(annotation) }
        for annotation in addedBack { page.addBack(annotation) }
    }

    /// Adds an annotation on top of the page and puts it right under the ink, where a new picture goes.
    static func addUnderTheInk(_ annotation: PDFAnnotation, to page: PDFPage) {
        let inkPosition = stacking(of: page).order.inkPosition
        page.addAnnotation(annotation)
        let (annotations, order) = stacking(of: page)
        guard let newOrder = order.placingTopLayer(at: inkPosition) else { return }
        reorder(page, annotations: annotations, from: order, to: newOrder)
    }
}
