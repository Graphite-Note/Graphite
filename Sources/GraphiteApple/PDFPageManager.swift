/**
 * File: PDFPageManager.swift
 * --------------------------
 * Layer: Apple
 * Description: The edits of a PDF (`PDFEdit`) and how each is applied to a document.
 *
 * Authors: Bahey Shalash
 * Version: 0.37
 * Date: 30/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// One immutable change to a PDF. The session applies each edit to the displayed
/// document and replays the list on the file's snapshot when saving, so an edit must
/// produce the same result on both.
public enum PDFEdit: Sendable {
    case insert(data: Data, at: Int)
    case duplicate(page: Int)
    case delete(pages: [Int])
    case move(from: Int, to: Int)
    /// Puts the first page of each PDF in the place of the page at its index, as when a page gets other paper: outline
    /// entries and links to the page stay on it, and so do the page's own links (`PDFPageManager.replacePages(data:)`).
    case replacePages(data: [Int: Data])
    case rotate(page: Int, clockwise: Bool)
    case updateInk(PDFInkUpdate)
    case addMarkup(page: Int, markup: PDFMarkup)
    case recolorMarkup(PDFAnnotationReference, color: PDFMarkupColor)
    /// Gives markup back the color it had when `markup` was read, exactly, for undoing a
    /// color change of markup another application made.
    case restoreMarkupColor(PDFAnnotationReference, from: PDFMarkup)
    case removeAnnotation(PDFAnnotationReference)
    /// Places a picture on a page, right under the page's Pencil ink.
    case addPicture(page: Int, picture: PDFPicture)
    /// Moves or resizes a picture Graphite placed, to a frame before it is turned
    /// (`PDFPicture.bounds`); it keeps its angle and its place in the page's stacking order.
    case movePicture(PDFAnnotationReference, to: CGRect)
    /// Puts another picture in the place of one Graphite placed, as when it is turned or
    /// cropped, at its place in the page's stacking order.
    case replacePicture(PDFAnnotationReference, with: PDFPicture)
    /// Brings a picture, text box or shape forward or sends it back among the page's objects
    /// (`PDFStackingOrder`).
    case arrange(PDFAnnotationReference, PDFArrangement)
    /// Puts an object or a mark Undo just added back where it was before it was deleted, under what lay over it.
    case putBack(PDFAnnotationReference, PDFObjectPlace)
    /// Puts the page's Pencil ink, as one layer, over or under its objects.
    case arrangeInk(page: Int, PDFArrangement)
    /// Brings several pictures, text boxes and shapes of a page forward or sends them back
    /// together, keeping their order among themselves (`PDFStackingOrder.arranged(together:_:)`).
    case arrangeTogether(page: Int, [PDFAnnotationReference], PDFArrangement)
    /// Puts several objects of a page at these places among its layers, as when arranging
    /// them together is undone; `positions` are the references' places, in the same order.
    case placeObjects(page: Int, [PDFAnnotationReference], positions: [Int])
    /// Places a text box on a page, over the page's ink.
    case addTextBox(page: Int, textBox: PDFTextBox)
    /// Puts another box in the place of a text box, one Graphite wrote or another
    /// application's, with that box's own keys kept (`PDFTextBox.preservedEntries`), at its
    /// place in the page's stacking order.
    case replaceTextBox(PDFAnnotationReference, with: PDFTextBox)
    /// Gives another application's text box without a name one, and changes nothing else of it (`PDFSession.arrangeSelectedTextBox`).
    case nameTextBox(PDFAnnotationReference, String)
    /// Removes a text box with the links over its text.
    case removeTextBox(PDFAnnotationReference)
    /// Places a rectangle, oval, line or arrow on a page, over its other annotations.
    case addShape(page: Int, shape: PDFShape)
    /// Puts a shape in the place of one, Graphite's or another application's, as when it is
    /// moved, reshaped or recoloured, at its place in the page's stacking order; the new one
    /// keeps the former's author.
    case replaceShape(PDFAnnotationReference, with: PDFShape)
    /// Places a note, its icon and its closed popup, on a page.
    case addNote(page: Int, note: PDFNote)
    /// Puts a note in the place of one, Graphite's or another application's, as when its text is edited or it is moved
    /// or recoloured; the new one keeps the former's author and icon.
    case replaceNote(PDFAnnotationReference, with: PDFNote)
    /// Says on the page that some of its ink was written during a recording, with a hidden link after its other annotations,
    /// so none of their places in the page's order changes.
    case addInkRecording(page: Int, recording: InkRecording)
    /// Gives the page's hidden links to a recording its ink was written during the file's new address (`InkRecording`).
    case relinkInkRecordings(page: Int, from: String, to: String)
    case bookmark(page: Int, label: String)
    /// Removes the outline item at this path of child indices from the outline root.
    case removeOutlineItem(path: [Int])
    /// Gives back the outline entries and links a deletion took away, after its pages were put back.
    case restoreDestinations(PDFRemovedPageDestinations)

    /// Inserting, deleting, or reordering pages makes PDFKit rewrite the page tree.
    public var changesPageTree: Bool {
        switch self {
        case .insert, .duplicate, .delete, .move, .replacePages: true
        default: false
        }
    }

    /// Changes where pages are laid out: the page tree, or a page's turn.
    public var changesPageLayout: Bool {
        if case .rotate = self { return true }
        return changesPageTree
    }

    public var changesOutline: Bool {
        switch self {
        case .bookmark, .removeOutlineItem, .restoreDestinations: true
        default: false
        }
    }

    /// Whether the edit adds, changes, removes or reorders a page's pictures, text boxes or
    /// shapes, which a view laid over the page may draw over the ink.
    public var changesPageObjects: Bool {
        switch self {
        case .addPicture, .movePicture, .replacePicture, .arrange, .putBack, .arrangeInk, .arrangeTogether, .placeObjects, .addTextBox, .replaceTextBox,
             .nameTextBox, .removeTextBox, .addShape, .replaceShape, .removeAnnotation: true
        case .insert, .duplicate, .delete, .move, .replacePages, .rotate, .updateInk, .addMarkup, .recolorMarkup, .restoreMarkupColor, .bookmark,
             .removeOutlineItem, .restoreDestinations, .addNote, .replaceNote, .addInkRecording, .relinkInkRecordings: false
        }
    }

    /// Adds, recolours or removes a highlight, underline or strikethrough. Any annotation taken off a page counts.
    public var changesTextMarks: Bool {
        if case .addMarkup = self { return true }
        if case .recolorMarkup = self { return true }
        if case .restoreMarkupColor = self { return true }
        if case .removeAnnotation = self { return true }
        return false
    }

    /// The page whose appearance the edit changes, for thumbnail invalidation.
    public var changedPageIndex: Int? {
        switch self {
        case .rotate(let pageIndex, _), .addMarkup(let pageIndex, _), .addPicture(let pageIndex, _), .addTextBox(let pageIndex, _),
             .addShape(let pageIndex, _), .arrangeInk(let pageIndex, _), .arrangeTogether(let pageIndex, _, _), .placeObjects(let pageIndex, _, _),
             .addNote(let pageIndex, _): pageIndex
        case .updateInk(let update): update.pageIndex
        case .recolorMarkup(let reference, _), .restoreMarkupColor(let reference, _), .removeAnnotation(let reference),
             .movePicture(let reference, _), .replacePicture(let reference, _), .replaceTextBox(let reference, _),
             .nameTextBox(let reference, _), .removeTextBox(let reference), .replaceShape(let reference, _), .arrange(let reference, _),
             .putBack(let reference, _), .replaceNote(let reference, _): reference.pageIndex
        default: nil
        }
    }

    /// The page the edit changes in the file, whether or not it then looks otherwise.
    var editedPageIndex: Int? {
        if case .addInkRecording(let pageIndex, _) = self { return pageIndex }
        if case .relinkInkRecordings(let pageIndex, _, _) = self { return pageIndex }
        return changedPageIndex
    }
}

public enum PDFPageManager {
    /// The start of the label Graphite gives the bookmarks it adds, "Page 12".
    public static let bookmarkLabelPrefix = "Page "

    public static let drawingKey = PDFAnnotationKey(rawValue: "GraphitePencilDrawingV1")
    public static let groupKey = PDFAnnotationKey(rawValue: "GraphiteInkGroup")
    /// Written with the drawing: the annotation name of each PencilKit stroke, in order.
    public static let strokeNamesKey = PDFAnnotationKey(rawValue: "GraphiteInkStrokeNamesV1")
    /// On a highlight's annotation whose appearance multiplies it into the page.
    public static let inkMultipliesKey = PDFAnnotationKey(rawValue: "GraphiteInkMultiplies")
    /// On the annotation of a stroke drawn with PencilKit's monoline ink, which PencilKit's archive of the drawing gives back
    /// as pen ink (iPadOS 27.2): the stroke is given its monoline ink again when the page's ink is read back.
    public static let inkMonolineKey = PDFAnnotationKey(rawValue: "GraphiteInkMonoline")
    /// Repeats the annotation's `/NM` name. PDFKit drops `/NM` when a save also changes the
    /// page tree (inserting, deleting, or moving pages), but keeps custom keys.
    public static let annotationNameKey = PDFAnnotationKey(rawValue: "GraphiteAnnotationName")
    /// The bytes of an upright picture placed on a page, as prefixed base64 text; see
    /// `PDFPicture`. Builds before turning was possible read only this key.
    public static let pictureKey = PDFAnnotationKey(rawValue: "GraphitePictureV1")
    /// The bytes of a picture turned by hand, in the same form. A build that reads only
    /// `pictureKey` takes the stamp for another application's: it shows it turned, as its
    /// appearance is, and leaves it alone, rather than taking it for an upright picture
    /// filling its rectangle and stretching it when it is moved.
    public static let turnedPictureKey = PDFAnnotationKey(rawValue: "GraphitePictureV2")
    /// Every key a picture's bytes are stored under, the key of a picture turned by hand
    /// first: the one place that lists them, for reading a picture and for compaction.
    public static let storedPictureKeys = [turnedPictureKey, pictureKey]
    /// The quarter turns a picture is drawn turned back by.
    public static let pictureTurnsKey = PDFAnnotationKey(rawValue: "GraphitePictureTurns")
    /// How far a picture is turned by hand, in radians, clockwise as the page is shown;
    /// written only for a turned picture, with its own width and height.
    public static let pictureRotationKey = PDFAnnotationKey(rawValue: "GraphitePictureRotation")
    /// The width and height of a turned picture before it is turned, in page points. Its
    /// annotation's rectangle is the box around it as turned.
    public static let pictureWidthKey = PDFAnnotationKey(rawValue: "GraphitePictureWidth")
    public static let pictureHeightKey = PDFAnnotationKey(rawValue: "GraphitePictureHeight")
    /// Graphite's record of a text box (`PDFTextBoxRecord`), as JSON text.
    public static let textBoxRecordKey = PDFAnnotationKey(rawValue: "GraphiteTextBoxV1")
    /// A text box's rich text, written here because PDFKit does not write `/RC`; compaction
    /// renames it `/RC` in the saved file (`PDFObjectCompaction`).
    public static let textBoxRichTextKey = PDFAnnotationKey(rawValue: "GraphiteRichTextV1")
    /// On a `/Link` over a text box's text: the name of the box it belongs to.
    public static let textBoxLinkOwnerKey = PDFAnnotationKey(rawValue: PDFTypedAnnotationText.textBoxLinkOwnerKey)
    /// On the `/Square` or `/Line` of a strip of tape (`PDFShape.isTape`), a standard shape that other applications draw covering.
    public static let tapeKey = PDFAnnotationKey(rawValue: "GraphiteTape")
    /// The standard default style of a `/FreeText`, which PDFKit keeps but does not read.
    static let defaultStyleKey = PDFAnnotationKey(rawValue: "/DS")
    /// The standard quarter turns of an annotation, which PDFKit keeps but does not read.
    static let rotateKey = PDFAnnotationKey(rawValue: "/Rotate")
    /// The standard points of a `/Polygon` or `/PolyLine`. PDFKit keeps them, and leaves them out of the copy of a page
    /// whose annotations it read from the file.
    static let verticesKey = PDFAnnotationKey(rawValue: "/Vertices")

    /// Makes a document that is shown, never written, draw Graphite's pictures and text boxes itself
    /// (`PDFAnnotationDrawingDelegate`). Call it before any page's annotations are read.
    public static func prepareForDisplay(_ document: PDFDocument) {
        document.delegate = PDFAnnotationDrawingDelegate.shared
    }

    /// Makes a document that will be written draw Graphite's text boxes itself when PDFKit
    /// writes their appearance again (`PDFWrittenDocumentDelegate`). Call it before any
    /// page's annotations are read.
    public static func prepareForWriting(_ document: PDFDocument) {
        document.delegate = PDFWrittenDocumentDelegate.shared
    }

    /// Applies one edit. Documents that will be written pass `drawsInkOutlines` so Pencil
    /// ink is saved with its variable-width appearance (see `PDFOutlinedInkAnnotation`) and
    /// pictures draw their appearance rather than themselves (see `PDFPictureAnnotation`).
    /// - Parameter author: Who the annotations this edit creates name as their author. An annotation an
    ///   edit makes again, as when a picture or a text box is moved or changed, keeps the author it had.
    public static func apply(_ edit: PDFEdit, to document: PDFDocument, drawsInkOutlines: Bool = false,
                             author: PDFAnnotationAuthor = PDFAnnotationAuthor()) throws {
        func page(at index: Int) throws -> PDFPage { try existingPage(at: index, in: document) }
        defer { synchronizeSectionLinks(after: edit, in: document) }
        switch edit {
        case .insert(let data, let insertionIndex):
            guard insertionIndex >= 0, insertionIndex <= document.pageCount else { throw unreadablePages }
            try insertPages(from: data, at: insertionIndex, into: document, isForWrittenDocument: drawsInkOutlines)
        case .duplicate(let pageIndex):
            try duplicate(try page(at: pageIndex), at: pageIndex, in: document)
        case .delete(let indices):
            let uniqueIndices = Set(indices)
            guard uniqueIndices.count < document.pageCount else { throw GraphiteError.invalidFile("A notebook must retain at least one page.") }
            for pageIndex in uniqueIndices { _ = try page(at: pageIndex) }
            let outlineDestinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: false)
            for pageIndex in uniqueIndices.sorted(by: >) { document.removePage(at: pageIndex) }
            outlineDestinations.restore(in: document)
        case .move(let sourceIndex, let destinationIndex):
            let movedPage = try page(at: sourceIndex)
            _ = try page(at: destinationIndex)
            var destinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: false)
            // Links nobody looked at yet lose a page taken out; a document that will be written has read them all (`replay`).
            if !drawsInkOutlines { destinations.readLinks(on: (0..<document.pageCount).compactMap(document.page(at:)).filter(holdsLinks)) }
            document.removePage(at: sourceIndex); document.insert(movedPage, at: destinationIndex)
            destinations.restore(in: document)
        case .replacePages(let pagesData): try replacePages(data: pagesData, in: document, isForWrittenDocument: drawsInkOutlines)
        case .rotate(let pageIndex, let clockwise):
            let targetPage = try page(at: pageIndex)
            targetPage.rotation = (targetPage.rotation + (clockwise ? 90 : 270)) % 360
        case .updateInk(let update):
            try applyInkUpdate(update, to: page(at: update.pageIndex), drawsInkOutlines: drawsInkOutlines, authorName: author.name)
        case .addMarkup(let pageIndex, let markup):
            let targetPage = try page(at: pageIndex)
            targetPage.addAnnotation(try markup.makeAnnotation(on: targetPage, authorName: author.name))
        case .recolorMarkup(let reference, let color):
            let targetPage = try page(at: reference.pageIndex)
            guard let annotation = referencedAnnotation(reference, on: targetPage) else { throw GraphiteError.invalidFile("This markup no longer exists.") }
            PDFMarkup.recolor(annotation, to: color)
        case .restoreMarkupColor(let reference, let markup):
            let targetPage = try page(at: reference.pageIndex)
            guard let annotation = referencedAnnotation(reference, on: targetPage) else { throw GraphiteError.invalidFile("This markup no longer exists.") }
            annotation.color = markup.originalDetails?.platformColor ?? markup.color.platformColor
        case .removeAnnotation(let reference):
            let targetPage = try page(at: reference.pageIndex)
            guard let annotation = referencedAnnotation(reference, on: targetPage) else { throw GraphiteError.invalidFile("This annotation no longer exists.") }
            // A note's popup belongs to its markup; left behind, it would be written as a
            // popup without a parent.
            removePopup(of: annotation, from: targetPage)
            targetPage.removeAnnotation(annotation)
        case .addPicture(let pageIndex, let picture):
            try addPicture(picture, to: page(at: pageIndex), isForWrittenDocument: drawsInkOutlines, authorName: author.name)
        case .movePicture(let reference, let newBounds):
            let targetPage = try page(at: reference.pageIndex)
            guard let annotation = referencedAnnotation(reference, on: targetPage), var picture = PDFPicture(annotation: annotation) else {
                throw GraphiteError.invalidFile("This image no longer exists.")
            }
            // A new annotation rather than new bounds: an annotation read from a file shows
            // the appearance it was written with, at the size it was written. The picture
            // keeps its angle; the bounds are its frame before it is turned.
            picture.bounds = newBounds
            try replacePicture(annotation, with: picture, on: targetPage, isForWrittenDocument: drawsInkOutlines, authorName: annotation.userName)
        case .replacePicture(let reference, let picture):
            let targetPage = try page(at: reference.pageIndex)
            guard let annotation = referencedAnnotation(reference, on: targetPage), isPicture(annotation) else {
                throw GraphiteError.invalidFile("This image no longer exists.")
            }
            try replacePicture(annotation, with: picture, on: targetPage, isForWrittenDocument: drawsInkOutlines, authorName: annotation.userName)
        case .arrange(let reference, let arrangement): try arrange(reference, arrangement, on: page(at: reference.pageIndex))
        case .putBack(let reference, let place): try putBack(reference, at: place, on: page(at: reference.pageIndex))
        case .arrangeInk(let pageIndex, let arrangement): try arrangeInk(arrangement, on: page(at: pageIndex))
        case .arrangeTogether(let pageIndex, let references, let arrangement): try arrangeTogether(references, arrangement, on: page(at: pageIndex))
        case .placeObjects(let pageIndex, let references, let positions): try place(references, at: positions, on: page(at: pageIndex))
        case .addTextBox(let pageIndex, let textBox):
            try addTextBox(textBox, to: page(at: pageIndex), isForWrittenDocument: drawsInkOutlines, authorName: author.name)
        case .replaceTextBox(let reference, let textBox):
            try replaceTextBox(reference, with: textBox, in: document, isForWrittenDocument: drawsInkOutlines)
        case .nameTextBox(let reference, let name): try nameTextBox(reference, name, in: document)
        case .removeTextBox(let reference): try removeTextBox(reference, from: document)
        case .addShape(let pageIndex, let shape):
            try page(at: pageIndex).addAnnotation(shape.makeAnnotation(authorName: author.name, isForWrittenDocument: drawsInkOutlines))
        case .replaceShape(let reference, let shape):
            try replaceShape(reference, with: shape, on: page(at: reference.pageIndex), isForWrittenDocument: drawsInkOutlines,
                             authorName: author.name)
        case .addNote(let pageIndex, let note): addNote(note, to: try page(at: pageIndex), authorName: author.name)
        case .replaceNote(let reference, let note): try replaceNote(reference, with: note, on: page(at: reference.pageIndex), authorName: author.name)
        case .addInkRecording(let pageIndex, let recording): addInkRecording(recording, to: try page(at: pageIndex))
        case .relinkInkRecordings(let pageIndex, let address, let newAddress):
            try relinkInkRecordings(at: address, to: newAddress, on: page(at: pageIndex))
        case .bookmark(let pageIndex, let label):
            let targetPage = try page(at: pageIndex)
            let outline = PDFOutline()
            outline.label = label
            outline.destination = PDFDestination(page: targetPage, at: Self.visibleTopLeft(of: targetPage))
            let root = document.outlineRoot ?? PDFOutline()
            root.insertChild(outline, at: root.numberOfChildren)
            document.outlineRoot = root
        case .removeOutlineItem(let path):
            guard let item = outlineItem(at: path, in: document) else { throw GraphiteError.invalidFile("This bookmark no longer exists.") }
            item.removeFromParent()
        case .restoreDestinations(let destinations): destinations.restore(in: document)
        }
    }

    /// The outline item at a path of child indices below the outline root.
    public static func outlineItem(at path: [Int], in document: PDFDocument) -> PDFOutline? {
        guard !path.isEmpty, var item = document.outlineRoot else { return nil }
        for childIndex in path {
            guard childIndex >= 0, childIndex < item.numberOfChildren, let child = item.child(at: childIndex) else { return nil }
            item = child
        }
        return item
    }

    /// Adds the picture right under the page's Pencil ink, so the ink stays over it in the file
    /// as it is on screen, where the Pencil canvas covers the page.
    private static func addPicture(_ picture: PDFPicture, to page: PDFPage, isForWrittenDocument: Bool, authorName: String?) throws {
        addUnderTheInk(try picture.makeAnnotation(isForWrittenDocument: isForWrittenDocument, authorName: authorName), to: page)
    }

    /// Puts another picture in the place of one, at its place in the page's stacking order. Only
    /// what lies over it is taken off and put back; the page's other annotations stay as they are.
    private static func replacePicture(_ annotation: PDFAnnotation, with picture: PDFPicture, on page: PDFPage, isForWrittenDocument: Bool,
                                       authorName: String?) throws {
        let replacement = try picture.makeAnnotation(isForWrittenDocument: isForWrittenDocument, authorName: authorName)
        replaceKeepingItsPlace(annotation, on: page, removeFormer: { page.removeAnnotation(annotation) },
                               addReplacement: { page.addAnnotation(replacement) })
    }

    /// Whether the annotation is a picture Graphite placed, without decoding its picture.
    public static func isPicture(_ annotation: PDFAnnotation) -> Bool {
        annotation.type == PDFPicture.annotationTypeName
            && (annotation.value(forAnnotationKey: pictureKey) != nil || annotation.value(forAnnotationKey: turnedPictureKey) != nil)
    }

    /// The pictures Graphite placed on a page, the lowest first.
    public static func pictures(on page: PDFPage) -> [PDFPicture] {
        page.annotations.compactMap(PDFPicture.init(annotation:))
    }

    /// The annotation a reference names, or, when its name was lost, the unnamed
    /// annotation of the same subtype and rectangle.
    static func referencedAnnotation(_ reference: PDFAnnotationReference, on page: PDFPage) -> PDFAnnotation? {
        let annotations = page.annotations
        return reference.annotation(among: annotations) ?? annotations.first(where: reference.matchesAfterNameWasLost)
    }

    private static func removeInkAnnotations(from page: PDFPage, group: String, removal: PDFInkUpdate.Removal) {
        for annotation in page.annotations where annotation.value(forAnnotationKey: groupKey) as? String == group {
            switch removal {
            case .entireGroup:
                page.removeAnnotation(annotation)
            case .strokes(let names):
                // The one annotation of a combined group stays on the page while it draws any of the group's strokes:
                // the strokes erased are noted, its own among them (`PDFCombinedInkGroup`).
                if let combinedGroup = annotation.combinedInkGroup {
                    combinedGroup.remove(named: names)
                } else if let name = annotation.persistentName, names.contains(name) {
                    page.removeAnnotation(annotation)
                }
            }
        }
    }

    private static func annotations(inGroup group: String, on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in annotation.value(forAnnotationKey: groupKey) as? String == group }
    }

    /// The author of each stroke the removal takes off, by stroke name, so a stroke added again, as
    /// when the whole group is written again, keeps the author it had. A stroke without an author has none.
    private static func authorsOfStrokes(removedBy removal: PDFInkUpdate.Removal, group: String, on page: PDFPage) -> [String: String?] {
        var authorsByStrokeName: [String: String?] = [:]
        for annotation in annotations(inGroup: group, on: page) {
            for stroke in annotation.combinedInkGroup?.remainingStrokes ?? [] {
                guard let name = stroke.name else { continue }
                switch removal {
                case .entireGroup: authorsByStrokeName[name] = stroke.author
                case .strokes(let names): if names.contains(name) { authorsByStrokeName[name] = stroke.author }
                }
            }
            guard annotation.combinedInkGroup == nil, let name = annotation.persistentName else { continue }
            switch removal {
            case .entireGroup: authorsByStrokeName[name] = annotation.userName
            case .strokes(let names): if names.contains(name) { authorsByStrokeName[name] = annotation.userName }
            }
        }
        return authorsByStrokeName
    }

    /// Adds the strokes' annotations to the ink layer, under the objects over the ink
    /// (`overInk`, those of `annotationsOverInk(of:)` read before any stroke was removed). A
    /// stroke is written with `authorName`, unless `formerAuthors` has it from the annotation it replaces.
    private static func addInkAnnotations(for update: PDFInkUpdate, to page: PDFPage, drawsInkOutlines: Bool, authorName: String?,
                                          formerAuthors: [String: String?] = [:], overInk: [PDFAnnotation]? = nil) {
        guard !update.addedStrokes.isEmpty else { return }
        let objectsOverInk = overInk ?? annotationsOverInk(of: page)
        for annotation in objectsOverInk { page.removeAnnotation(annotation) }
        for stroke in update.addedStrokes {
            let strokeAuthorName: String?
            if let strokeName = stroke.name, let formerAuthor = formerAuthors[strokeName] {
                strokeAuthorName = formerAuthor
            } else {
                strokeAuthorName = authorName
            }
            guard let annotation = PDFInkAnnotationFactory.annotation(for: stroke, group: update.group, isForWrittenDocument: drawsInkOutlines,
                                                                      authorName: strokeAuthorName)
                else { continue }
            page.addAnnotation(annotation)
        }
        for annotation in objectsOverInk { page.addBack(annotation) }
    }

    private static func applyInkUpdate(_ update: PDFInkUpdate, to page: PDFPage, drawsInkOutlines: Bool, authorName: String?) throws {
        // Strokes only added, with the record kept where it is: the group's first annotation
        // stays first, or, in a group that had none, the first one added carries no record.
        // Nothing else of the page is read, so a stroke costs the same on a full page (FR-104).
        if update.defersEditableRecord, update.removal == .strokes([]) {
            addInkAnnotations(for: update, to: page, drawsInkOutlines: drawsInkOutlines, authorName: authorName)
            return
        }
        // Read before the removal, which may remove the annotation that carries it.
        let keptRecordCarrier = update.defersEditableRecord ? annotations(inGroup: update.group, on: page).first : nil
        let keptRecordValues = (drawing: keptRecordCarrier?.value(forAnnotationKey: drawingKey), strokeNames: keptRecordCarrier?.value(forAnnotationKey: strokeNamesKey))
        let formerAuthors = update.addedStrokes.isEmpty ? [:] : authorsOfStrokes(removedBy: update.removal, group: update.group, on: page)
        // Read while the ink is there: with its last stroke removed, the ink's place would be lost.
        let overInk = update.addedStrokes.isEmpty ? [] : annotationsOverInk(of: page)
        removeInkAnnotations(from: page, group: update.group, removal: update.removal)
        addInkAnnotations(for: update, to: page, drawsInkOutlines: drawsInkOutlines, authorName: authorName, formerAuthors: formerAuthors,
                          overInk: overInk)
        // Exactly one annotation, the group's first, carries the re-editing record, so a
        // replay of the same edits always leaves the record in the same place.
        let groupAnnotations = annotations(inGroup: update.group, on: page)
        for annotation in groupAnnotations.dropFirst() {
            if annotation.value(forAnnotationKey: drawingKey) != nil { annotation.removeValue(forAnnotationKey: drawingKey) }
            if annotation.value(forAnnotationKey: strokeNamesKey) != nil { annotation.removeValue(forAnnotationKey: strokeNamesKey) }
        }
        guard let carrier = groupAnnotations.first else { return }
        if update.defersEditableRecord {
            guard carrier !== keptRecordCarrier else { return }
            for (key, keptValue) in [(drawingKey, keptRecordValues.drawing), (strokeNamesKey, keptRecordValues.strokeNames)] {
                if let keptValue { carrier.setValue(keptValue, forAnnotationKey: key) } else { carrier.removeValue(forAnnotationKey: key) }
            }
        } else if let record = update.editableRecord {
            carrier.setValue(record.drawingData.base64EncodedString(), forAnnotationKey: drawingKey)
            carrier.setValue(PDFInkGroups.encodeStrokeNames(record.strokeNames), forAnnotationKey: strokeNamesKey)
        } else {
            carrier.removeValue(forAnnotationKey: drawingKey)
            carrier.removeValue(forAnnotationKey: strokeNamesKey)
        }
    }

    /// Graphite's keys of an annotation, and the standard ones PDFKit keeps without reading.
    static let graphiteAnnotationKeys = [groupKey, drawingKey, strokeNamesKey, inkMultipliesKey, inkMonolineKey, annotationNameKey,
                                         pictureKey, turnedPictureKey, pictureTurnsKey, pictureRotationKey, pictureWidthKey, pictureHeightKey,
                                         textBoxRecordKey, textBoxRichTextKey, textBoxLinkOwnerKey, sectionLinkKey, sectionTextDigestKey,
                                         sectionLinkOwnerKey, inkRecordingKey, tapeKey, defaultStyleKey, rotateKey, verticesKey]

    /// When a write also rewrites the page tree, PDFKit drops keys it does not know from
    /// annotations it read from the file, unless they were set again since. Setting
    /// Graphite's keys again keeps stroke data, stroke names and ink groups.
    ///
    /// The rewrite also drops the standard `/NM` name. Graphite's own annotations repeat it
    /// in `annotationNameKey`; another application's named markup gets the same backup
    /// here, so edits recorded against its name still find it in the written file.
    ///
    /// The rewrite also carries out the redactions another application only marked, so those marks are set aside for it, and
    /// each annotation read from the file is marked, to get back what the rewrite leaves out (`PDFCarriedAnnotationEntries`).
    public static func preserveGraphiteKeysThroughPageTreeRewrite(in document: PDFDocument) {
        preserveGraphiteKeysThroughPageTreeRewrite(in: document, onPages: Array(0..<document.pageCount))
    }

    private static func preserveGraphiteKeysThroughPageTreeRewrite(in document: PDFDocument, onPages pageIndices: [Int]) {
        for pageIndex in pageIndices {
            for annotation in document.page(at: pageIndex)?.annotations ?? [] {
                for key in graphiteAnnotationKeys {
                    if let storedValue = annotation.value(forAnnotationKey: key) { annotation.setValue(storedValue, forAnnotationKey: key) }
                }
                if annotation.value(forAnnotationKey: annotationNameKey) == nil,
                   let standardName = annotation.value(forAnnotationKey: .name) as? String, !standardName.isEmpty {
                    annotation.setValue(standardName, forAnnotationKey: annotationNameKey)
                }
                if let contents = PDFAnnotationFileEntries.contentsWrittenAsName(of: annotation) { annotation.contents = contents }
                preserveTextBoxEntriesThroughPageTreeRewrite(of: annotation)
                PDFAnnotationsSetAside.setAside(annotation)
            }
        }
        PDFCarriedAnnotationEntries.mark(document, onPages: pageIndices)
    }

    /// Replays edits on a document that will be written, and returns whether PDFKit then writes every page anew.
    @discardableResult
    static func replay(_ edits: [PDFEdit], on document: PDFDocument) throws -> Bool {
        var rewritesPageTree = edits.contains(where: \.changesPageTree)
        let changesOutline = edits.contains(where: \.changesOutline)
        // Without a page change only an edited page can have annotations taken off and added back.
        let editedPageIndices = rewritesPageTree || changesOutline ? [] : Set(edits.compactMap(\.editedPageIndex))
        // Nil where PDFKit keeps the file's own objects, and for a file that cannot be read object by object.
        let mayChangeAnyPage = rewritesPageTree || changesOutline || edits.contains { edit in edit.editedPageIndex == nil }
        let keptPageIndices = mayChangeAnyPage ? Set(0..<document.pageCount) : editedPageIndices
        let keptFile = PDFKeptFile.remember(document, editedPageIndices: keptPageIndices)
        keptFile?.noteEdits(edits)
        let isDrawnAnew = PDFKeptFile.isNeeded && keptFile == nil
        if rewritesPageTree || changesOutline || isDrawnAnew { rememberAnnotationsOfFile(in: document) }
        PDFAnnotationInFile.remember(on: editedPageIndices.compactMap(document.page(at:)))
        // Resolving every page's links reads all annotations, so only documents that will
        // be written do it; the displayed document reads those of pages with links when a page
        // moves. Outline entries are resolved by each page removal, as in the displayed document,
        // so both keep the same outline and later outline paths name the same entries.
        var linkDestinations = rewritesPageTree ? ResolvedDestinations(in: document, includesOutline: false, includesLinks: true) : nil
        // Nothing has moved yet: this only empties outline entries of pages the file does not hold, which PDFKit writes as ones of the first page.
        if rewritesPageTree { ResolvedDestinations(in: document, includesOutline: true, includesLinks: false).restore(in: document) }
        for edit in edits {
            guard edit.givesLinksOtherPages else {
                let pageCountBefore = document.pageCount
                try apply(edit, to: document, drawsInkOutlines: true)
                // The links of new pages too must keep their pages when those are moved or deleted by a later edit.
                if let firstNewIndex = edit.firstNewPageIndex, document.pageCount > pageCountBefore {
                    let newPageIndices = firstNewIndex..<(firstNewIndex + document.pageCount - pageCountBefore)
                    linkDestinations?.readLinks(on: newPageIndices.compactMap(document.page(at:)))
                }
                continue
            }
            // Links get other pages, which the destinations read before do not know: restored last, those would empty
            // the links to a page put back or replaced, and a page moved or deleted after this would not be followed.
            linkDestinations?.restore(in: document)
            try apply(edit, to: document, drawsInkOutlines: true)
            linkDestinations = ResolvedDestinations(in: document, includesOutline: false, includesLinks: true)
        }
        // PDFKit writes a changed outline only together with a rewritten page tree, so an
        // outline change alone takes the first page out and puts it back.
        if changesOutline, !rewritesPageTree, let firstPage = document.page(at: 0) {
            let destinations = ResolvedDestinations(in: document, includesOutline: true, includesLinks: true)
            document.removePage(at: 0)
            document.insert(firstPage, at: 0)
            destinations.restore(in: document)
            rewritesPageTree = true
        }
        linkDestinations?.restore(in: document)
        keptFile?.noteChanges(on: document, changesPages: rewritesPageTree)
        keepAnnotationEntries(in: document, onEditedPages: editedPageIndices.sorted(), rewritesPageTree: rewritesPageTree || isDrawnAnew)
        return rewritesPageTree || PDFKeptFile.isNeeded
    }

    /// Sets again, or marks, what PDFKit would leave out of the annotations it writes anew.
    private static func keepAnnotationEntries(in document: PDFDocument, onEditedPages editedPageIndices: [Int], rewritesPageTree: Bool) {
        if rewritesPageTree {
            preserveGraphiteKeysThroughPageTreeRewrite(in: document)
        } else if document.keptFile != nil {
            // Only the edited pages' annotations are taken from what PDFKit writes.
            preserveGraphiteKeysThroughPageTreeRewrite(in: document, onPages: editedPageIndices)
        } else {
            PDFCarriedAnnotationEntries.mark(document, onPages: editedPageIndices, onlyAddedBack: true)
        }
    }

    /// A PDF with only the given pages. The document is written and read back first so
    /// that annotation names and appearance streams are carried exactly as they are saved;
    /// copying live pages into a new document drops them.
    public static func export(pages: [Int], from document: PDFDocument) throws -> Data {
        let selectedPages = Set(pages)
        guard !selectedPages.isEmpty else { throw GraphiteError.invalidFile("Select at least one page to export.") }
        guard selectedPages.allSatisfy({ pageIndex in pageIndex >= 0 && pageIndex < document.pageCount }) else { throw GraphiteError.invalidFile("Cannot export missing page.") }
        guard let documentData = writtenData(of: document), let exported = PDFDocument(data: documentData), exported.pageCount == document.pageCount else {
            throw GraphiteError.invalidFile("Could not prepare the pages for export.")
        }
        prepareForWriting(exported)
        let keptFile = PDFKeptFile.remember(exported, editedPageIndices: 0..<exported.pageCount, fileData: documentData)
        rememberAnnotationsOfFile(in: exported)
        // Outline entries and links to pages that are not exported are removed rather than
        // written as destinations to the first page.
        let destinations = ResolvedDestinations(in: exported, includesOutline: true, includesLinks: true)
        for pageIndex in (0..<exported.pageCount).reversed() where !selectedPages.contains(pageIndex) {
            exported.removePage(at: pageIndex)
        }
        destinations.restore(in: exported)
        keptFile?.noteChanges(on: exported, changesPages: true)
        preserveGraphiteKeysThroughPageTreeRewrite(in: exported)
        guard exported.pageCount == selectedPages.count, let exportedData = writtenData(of: exported) else {
            throw GraphiteError.invalidFile("Could not export the selected pages.")
        }
        return exportedData
    }

    /// The document's bytes as saving leaves them: without the objects nothing refers to any more, and with the texts PDFKit
    /// writes as names put right (`TextBoxRichTextPromotion`), without which a note or an outline title starting with a
    /// slash is empty as soon as the bytes are read. As PDFKit wrote them when the compacted PDF does not open with every page;
    /// nil when neither has every page beginning where it does in `document` (`PDFPageOrigins`).
    public static func writtenData(of document: PDFDocument) -> Data? {
        let pageOrigins = PDFPageOrigins(of: document), carriedEntries = document.carriedAnnotationEntries
        guard let writtenData = document.dataRepresentation() else { return nil }
        let compactedData = PDFObjectCompaction.compacted(writtenData, pageOrigins: pageOrigins, carriedEntries: carriedEntries)?.data
        // Without the compaction the annotations of a page that does not begin at zero are not where they were.
        let keptFile = compactedData != nil || pageOrigins.isEmpty ? document.keptFile : nil
        if let keptData = keptFile?.data(of: document, written: compactedData ?? writtenData, isComplete: { keptDocument in
            keptDocument.pageCount == document.pageCount && pageOrigins.areKept(in: keptDocument)
        }) { return keptData }
        if let compactedData, let compactedDocument = PDFDocument(data: compactedData), compactedDocument.pageCount == document.pageCount,
           pageOrigins.areKept(in: compactedDocument), carriedEntries?.areKept(in: compactedDocument) != false { return compactedData }
        return pageOrigins.isEmpty || PDFDocument(data: writtenData).map(pageOrigins.areKept) == true ? writtenData : nil
    }
}

public actor PDFFileService {
    private let writer: AtomicFileWriter
    public init(writer: AtomicFileWriter = AtomicFileWriter()) { self.writer = writer }
    /// Writes a notebook made by `NewNotebookDocument`, never over a file that is there.
    public func create(documentData: Data, at destination: URL) throws -> FileRevision {
        try writer.write(documentData, to: destination, expecting: .absent)
    }

    /// Replays `edits` on the baseline snapshot (or the file itself) and replaces the file
    /// atomically if it still has `revision`. When `savedSnapshotDestination` is given,
    /// the exact bytes written are also copied there, so the caller can make them its
    /// next baseline and drop the edits that are now part of the file.
    public func save(url: URL, revision: FileRevision, edits: [PDFEdit], baselineURL: URL? = nil, savedSnapshotDestination: URL? = nil) throws -> FileRevision {
        do {
            return try writer.replace(url, expecting: .revision(revision)) { staging in
                var coordinationError: NSError?
                var replayResult: Result<Void, Error>?
                NSFileCoordinator().coordinate(readingItemAt: baselineURL ?? url, options: [], error: &coordinationError) { source in
                    replayResult = Result {
                        if baselineURL == nil, try FileRevision.read(source) != revision { throw GraphiteError.conflict }
                        guard let document = PDFDocument(url: source), !document.isLocked else { throw GraphiteError.invalidFile("This PDF is locked or unreadable.") }
                        PDFPageManager.prepareForWriting(document)
                        guard document.allowsDocumentChanges, document.allowsCommenting else { throw GraphiteError.unavailable("This PDF does not permit editing.") }
                        let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
                        guard Self.write(document, to: staging, writesPagesAnew: writesPagesAnew) else {
                            throw GraphiteError.invalidFile("PDF verification failed. The original file was preserved.")
                        }
                    }
                }
                if let coordinationError { throw coordinationError }
                guard let replayResult else { throw GraphiteError.unavailable("Unable to read PDF for saving.") }
                try replayResult.get()
                if let savedSnapshotDestination { try FileManager.default.copyItem(at: staging, to: savedSnapshotDestination) }
            }
        } catch {
            // Only a completed replacement makes the copy a valid baseline.
            if let savedSnapshotDestination { try? FileManager.default.removeItem(at: savedSnapshotDestination) }
            throw error
        }
    }

    public func saveCopy(baselineURL: URL, edits: [PDFEdit], destination: URL) throws -> FileRevision {
        try writer.replace(destination, expecting: .absent) { staging in
            guard let document = PDFDocument(url: baselineURL) else { throw GraphiteError.invalidFile("The open PDF snapshot is unavailable.") }
            PDFPageManager.prepareForWriting(document)
            let writesPagesAnew = try PDFPageManager.replay(edits, on: document)
            guard Self.write(document, to: staging, writesPagesAnew: writesPagesAnew) else { throw GraphiteError.invalidFile("Could not verify the PDF copy.") }
        }
    }

    public func export(baselineURL: URL, edits: [PDFEdit], pages: [Int]) throws -> Data {
        let document = try Self.snapshot(at: baselineURL)
        PDFPageManager.prepareForWriting(document)
        try PDFPageManager.replay(edits, on: document)
        return try PDFPageManager.export(pages: pages, from: document)
    }

    /// See `PDFStructureInspection.contentLostByExport`.
    public func contentLostByExport(baselineURL: URL, pages: [Int]) -> [String] {
        PDFStructureInspection.contentLostByExport(ofPages: pages, in: baselineURL)
    }

    /// One PDF for each run of pages, from a single replay of the edits, each carrying its
    /// pages exactly as `export(pages:from:)` writes them.
    public func export(baselineURL: URL, edits: [PDFEdit], pageRuns: [[Int]]) throws -> [Data] {
        let document = try Self.snapshot(at: baselineURL)
        PDFPageManager.prepareForWriting(document)
        try PDFPageManager.replay(edits, on: document)
        return try pageRuns.map { pageRun in try PDFPageManager.export(pages: pageRun, from: document) }
    }
}

extension PDFPageManager {
    /// The corner shown at the top left, in the page's own space: a bookmark goes there.
    /// The unturned top left is the bottom of a page turned 180° or 270°, so opening such a
    /// bookmark, in Graphite or another reader, went to the page's bottom.
    static func visibleTopLeft(of page: PDFPage) -> CGPoint {
        let box = page.bounds(for: .cropBox)
        switch ((page.rotation % 360) + 360) % 360 {
        case 90: return CGPoint(x: box.minX, y: box.minY)
        case 180: return CGPoint(x: box.maxX, y: box.minY)
        case 270: return CGPoint(x: box.maxX, y: box.maxY)
        default: return CGPoint(x: box.minX, y: box.maxY)
        }
    }
}

public extension PDFAnnotation {
    /// The name Graphite gave this annotation, or its standard `/NM` name.
    var persistentName: String? {
        let name = (value(forAnnotationKey: PDFPageManager.annotationNameKey) as? String) ?? (value(forAnnotationKey: .name) as? String)
        return name?.isEmpty == false ? name : nil
    }

    /// Stores the name as the standard `/NM` and in Graphite's own key; see `annotationNameKey`.
    func setPersistentName(_ name: String) {
        setValue(name, forAnnotationKey: .name)
        setValue(name, forAnnotationKey: PDFPageManager.annotationNameKey)
    }
}
