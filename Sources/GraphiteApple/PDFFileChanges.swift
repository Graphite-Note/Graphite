/**
 * File: PDFFileChanges.swift
 * --------------------------
 * Layer: Apple
 * Description: What changed between two versions of a PDF file, page by page: only some pages' annotations, which an open
 *              document can take page by page, or the pages themselves, for which the file is read again whole.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 16/12/2026
 */
import CoreGraphics
import Foundation

/// How a PDF file changed between two versions of it, as another device or app wrote it.
public enum PDFFileChange: Equatable, Sendable {
    /// The same pages in the same order, each with the same content, size and turn, and the same outline: only the
    /// annotations of these pages (zero-based) differ, and none of the annotations that differ is a link or a form field.
    case annotations(onPages: [Int])
    /// Anything else: pages added, removed, moved, turned or drawn differently, the outline, a link or a form field
    /// changed, or a version that could not be read.
    case pages
}

/// Compares two versions of a PDF file, as written by Graphite on two devices or by another app.
///
/// A PDF open on the iPad and on the Mac is saved whole by the device written on, and the other device read the whole
/// file again: every page's view and its ink were built again, so ink nobody had changed blinked, and the zoom went back
/// to fitting the width. Knowing which pages changed, an open document takes those pages alone
/// (`PDFPageManager.replacePages`). Each annotation is compared without what a writer makes again for the same
/// annotation (its drawn appearance, its modification date) or what points back at its page, and numbers are compared to
/// a hundredth, as writers round them differently.
public enum PDFFileComparison {
    /// What changed from the file at `oldLocation` to the one at `newLocation`. It reads both files whole, off the main
    /// thread.
    public static func change(from oldLocation: URL, to newLocation: URL) -> PDFFileChange {
        guard let oldFile = PDFFileFingerprint(location: oldLocation), let newFile = PDFFileFingerprint(location: newLocation) else { return .pages }
        // Written again without a change, as when only the file's date is new.
        guard !filesAreIdentical(oldLocation, newLocation) else { return .annotations(onPages: []) }
        return change(from: oldFile, to: newFile)
    }

    /// Compares the files in memory: `FileManager.contentsEqual` took half a second for 46 MB on a busy Mac.
    private static func filesAreIdentical(_ oldLocation: URL, _ newLocation: URL) -> Bool {
        guard let oldBytes = try? Data(contentsOf: oldLocation, options: .mappedIfSafe), // As below.
              let newBytes = try? Data(contentsOf: newLocation, options: .mappedIfSafe) else { return false } // Compared page by page then.
        return oldBytes == newBytes
    }

    /// What changed from one file's fingerprint to another's.
    static func change(from oldFile: PDFFileFingerprint, to newFile: PDFFileFingerprint) -> PDFFileChange {
        guard oldFile.pages.count == newFile.pages.count, oldFile.outline == newFile.outline else { return .pages }
        var changedPageIndices: [Int] = []
        for (pageIndex, (oldPage, newPage)) in zip(oldFile.pages, newFile.pages).enumerated() {
            guard oldPage.content == newPage.content else { return .pages }
            guard oldPage.annotations != newPage.annotations else { continue }
            guard oldPage.linksAndFormFields == newPage.linksAndFormFields else { return .pages }
            changedPageIndices.append(pageIndex)
        }
        // Last, as it can cost the most: a picture drawn again at the same size leaves its page as it was.
        var pictureComparison = PDFPictureComparison(oldFile: oldFile, newFile: newFile)
        guard pictureComparison.picturesAreEqual() else { return .pages }
        return .annotations(onPages: changedPageIndices)
    }
}

/// What a PDF file holds, page by page, as hashes to compare with another version of it (`PDFFileComparison`), and the
/// pictures, whose bytes are only compared once everything else is equal (`PDFPictureComparison`).
struct PDFFileFingerprint {
    /// One page: its content and size, and its annotations in order.
    struct Page {
        /// The page's drawing, boxes, turn and resources, without the bytes of its pictures.
        let content: Int
        /// Each annotation, in the page's order.
        let annotations: [Int]
        /// The links and form fields among them, which an open document cannot take from another one.
        let linksAndFormFields: [Int]
        /// The pictures and figures among its resources, by their place in `pictures`.
        let pictureIndices: [Int]
    }

    let location: URL
    /// Keeps the streams of `pictures` readable.
    private let document: CGPDFDocument
    let pictures: [PDFStoredPicture]
    let pages: [Page]
    /// The outline (table of contents and bookmarks), with each entry's page.
    let outline: Int

    /// Annotation keys left out: what a writer makes again for an unchanged annotation (its appearance, its modification
    /// date, PDFKit's markup copy of an annotation it made, `/AAPL:AKExtras`) and references to its page or to related
    /// annotations, which are compared on their own.
    static let annotationKeysLeftOut: Set<String> = ["AP", "M", "P", "Parent", "Popup", "StructParent", "AAPL:AKExtras"]
    /// Stream keys that say how its bytes are stored, not what they are.
    static let streamKeysLeftOut: Set<String> = ["Length", "Filter", "DecodeParms", "DL"]
    /// The ones among them without which equal stored bytes can stand for different pictures.
    static let compressionKeys = ["Filter", "DecodeParms"]
    /// Outline keys that link the entries together, walked rather than hashed, or say only whether an entry is expanded.
    static let outlineKeysLeftOut: Set<String> = ["Parent", "Prev", "Next", "First", "Last", "Count"]

    /// Reads the file at `location`; nil when it cannot be read or is locked.
    init?(location: URL) {
        guard let document = CGPDFDocument(location as CFURL), document.isUnlocked else { return nil }
        var pageIndicesByDictionary: [CGPDFDictionaryRef: Int] = [:]
        for pageNumber in stride(from: 1, through: document.numberOfPages, by: 1) {
            if let dictionary = document.page(at: pageNumber)?.dictionary { pageIndicesByDictionary[dictionary] = pageNumber - 1 }
        }
        var hashing = PDFObjectHashing(pageIndicesByDictionary: pageIndicesByDictionary)
        var pages: [Page] = []
        pages.reserveCapacity(document.numberOfPages)
        for pageNumber in stride(from: 1, through: document.numberOfPages, by: 1) {
            guard let page = document.page(at: pageNumber), let dictionary = page.dictionary else { return nil }
            pages.append(Self.page(page, dictionary: dictionary, hashing: &hashing))
        }
        self.location = location
        self.document = document
        self.pages = pages
        outline = Self.outline(of: document, hashing: &hashing)
        pictures = hashing.pictures
    }

    private static func page(_ page: CGPDFPage, dictionary: CGPDFDictionaryRef, hashing: inout PDFObjectHashing) -> Page {
        var contentHasher = Hasher()
        contentHasher.combine(page.rotationAngle)
        for box in [CGPDFBox.mediaBox, .cropBox] {
            let rectangle = page.getBoxRect(box)
            for coordinate in [rectangle.minX, rectangle.minY, rectangle.width, rectangle.height] {
                PDFObjectHashing.combine(number: Double(coordinate), into: &contentHasher)
            }
        }
        var contents: CGPDFObjectRef?
        if CGPDFDictionaryGetObject(dictionary, "Contents", &contents), let contents {
            hashing.hash(contents, into: &contentHasher, hashesStreamBytes: true)
        }
        var resources: CGPDFObjectRef?
        // A font's file is compared by its dictionary: other text also changes the drawing that uses it.
        if CGPDFDictionaryGetObject(dictionary, "Resources", &resources), let resources {
            hashing.hash(resources, into: &contentHasher, hashesStreamBytes: false)
        }
        let pictureIndices = hashing.takePictureIndicesMet()
        var annotations: [Int] = []
        var linksAndFormFields: [Int] = []
        var annotationArray: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(dictionary, "Annots", &annotationArray), let annotationArray {
            for annotationIndex in 0..<CGPDFArrayGetCount(annotationArray) {
                var annotation: CGPDFDictionaryRef?
                guard CGPDFArrayGetDictionary(annotationArray, annotationIndex, &annotation), let annotation else { continue }
                var annotationHasher = Hasher()
                hashing.hash(dictionary: annotation, into: &annotationHasher, keysLeftOut: annotationKeysLeftOut, hashesStreamBytes: true)
                let annotationHash = annotationHasher.finalize()
                annotations.append(annotationHash)
                var subtype: UnsafePointer<CChar>?
                if CGPDFDictionaryGetName(annotation, "Subtype", &subtype), let subtype, ["Link", "Widget"].contains(String(cString: subtype)) {
                    linksAndFormFields.append(annotationHash)
                }
            }
        }
        if hashing.isOverBudget { contentHasher.combine(UUID()) } // Too large to compare: counted as changed.
        return Page(content: contentHasher.finalize(), annotations: annotations, linksAndFormFields: linksAndFormFields, pictureIndices: pictureIndices)
    }

    /// The outline's entries in order, each with its title, its place in the tree and its destination.
    private static func outline(of document: CGPDFDocument, hashing: inout PDFObjectHashing) -> Int {
        var hasher = Hasher()
        var outlines: CGPDFDictionaryRef?
        guard let catalog = document.catalog, CGPDFDictionaryGetDictionary(catalog, "Outlines", &outlines), let outlines else { return hasher.finalize() }
        var visited = Set<CGPDFDictionaryRef>()
        var pendingEntries: [(entry: CGPDFDictionaryRef, depth: Int)] = []
        var firstChild: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(outlines, "First", &firstChild), let firstChild { pendingEntries.append((firstChild, 0)) }
        while let (entry, depth) = pendingEntries.popLast(), visited.insert(entry).inserted, !hashing.isOverBudget {
            hasher.combine(depth)
            hashing.hash(dictionary: entry, into: &hasher, keysLeftOut: outlineKeysLeftOut, hashesStreamBytes: true)
            // The next sibling waits under the entry's children, so the entries are read in order.
            var nextSibling: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(entry, "Next", &nextSibling), let nextSibling { pendingEntries.append((nextSibling, depth)) }
            var child: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(entry, "First", &child), let child { pendingEntries.append((child, depth + 1)) }
        }
        if hashing.isOverBudget { hasher.combine(UUID()) }
        return hasher.finalize()
    }
}

/// Hashes PDF objects by what they mean: numbers to a hundredth, text whichever way it is encoded, streams by their
/// decoded bytes, a page by its index.
struct PDFObjectHashing {
    /// Each page's dictionary and its zero-based index: an object pointing to a page is hashed as the page's index.
    let pageIndicesByDictionary: [CGPDFDictionaryRef: Int]
    /// How many objects are read at most in a file. A file this large is not compared page by page.
    static let maximumObjectCount = 20_000_000
    /// How deep nested objects are followed, which keeps a reference cycle from going on for ever.
    static let maximumDepth = 24
    private var objectsLeft = maximumObjectCount
    /// The pictures and figures among the pages' resources, in the order they were met.
    private(set) var pictures: [PDFStoredPicture] = []
    private var pictureIndicesByStream: [CGPDFStreamRef: Int] = [:]
    private var pictureIndicesMet: [Int] = []

    init(pageIndicesByDictionary: [CGPDFDictionaryRef: Int]) {
        self.pageIndicesByDictionary = pageIndicesByDictionary
    }

    /// Whether the file held more objects than are read.
    var isOverBudget: Bool { objectsLeft <= 0 }

    /// A number written as an integer or as a real, to a hundredth.
    static func combine(number: Double, into hasher: inout Hasher) {
        hasher.combine((number * 100).rounded())
    }

    mutating func hash(_ object: CGPDFObjectRef, into hasher: inout Hasher, hashesStreamBytes: Bool, depth: Int = 0) {
        objectsLeft -= 1
        guard objectsLeft > 0, depth < Self.maximumDepth else { return }
        let type = CGPDFObjectGetType(object)
        hasher.combine(type == .integer ? CGPDFObjectType.real.rawValue : type.rawValue)
        switch type {
        case .boolean:
            var boolean: CGPDFBoolean = 0
            if CGPDFObjectGetValue(object, .boolean, &boolean) { hasher.combine(boolean) }
        case .integer, .real:
            var real: CGPDFReal = 0
            if CGPDFObjectGetValue(object, .real, &real) { Self.combine(number: Double(real), into: &hasher) }
        case .name:
            var name: UnsafePointer<CChar>?
            if CGPDFObjectGetValue(object, .name, &name), let name { hasher.combine(String(cString: name)) }
        case .string:
            var string: CGPDFStringRef?
            if CGPDFObjectGetValue(object, .string, &string), let string { Self.combine(string, into: &hasher) }
        case .array:
            var array: CGPDFArrayRef?
            if CGPDFObjectGetValue(object, .array, &array), let array {
                hash(array: array, into: &hasher, hashesStreamBytes: hashesStreamBytes, depth: depth + 1)
            }
        case .dictionary:
            var dictionary: CGPDFDictionaryRef?
            if CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary {
                hash(dictionary: dictionary, into: &hasher, keysLeftOut: [], hashesStreamBytes: hashesStreamBytes, depth: depth + 1)
            }
        case .stream:
            var stream: CGPDFStreamRef?
            if CGPDFObjectGetValue(object, .stream, &stream), let stream {
                hash(stream: stream, into: &hasher, hashesStreamBytes: hashesStreamBytes, depth: depth + 1)
            }
        case .null:
            break
        @unknown default:
            break
        }
    }

    private mutating func hash(array: CGPDFArrayRef, into hasher: inout Hasher, hashesStreamBytes: Bool, depth: Int) {
        let count = CGPDFArrayGetCount(array)
        hasher.combine(count)
        for elementIndex in 0..<count {
            var element: CGPDFObjectRef?
            guard CGPDFArrayGetObject(array, elementIndex, &element), let element else { continue }
            hash(element, into: &hasher, hashesStreamBytes: hashesStreamBytes, depth: depth)
        }
    }

    /// A stream by its dictionary, without how its bytes are stored, and, `hashesStreamBytes`, its decoded bytes. The bytes of
    /// a picture or a figure are not read here: it is added to `pictures`, for `PDFPictureComparison`.
    private mutating func hash(stream: CGPDFStreamRef, into hasher: inout Hasher, hashesStreamBytes: Bool, depth: Int) {
        guard hashesStreamBytes || !Self.isPictureOrFigure(stream) else {
            let pictureIndex = pictureIndicesByStream[stream] ?? addPicture(stream, depth: depth)
            hasher.combine(pictures[pictureIndex].dictionaryHash)
            pictureIndicesMet.append(pictureIndex)
            return
        }
        hash(dictionaryOf: stream, into: &hasher, hashesStreamBytes: hashesStreamBytes, depth: depth)
        guard hashesStreamBytes else { return }
        autoreleasepool {
            var format = CGPDFDataFormat.raw
            guard let bytes = CGPDFStreamCopyData(stream, &format) as Data? else { return }
            hasher.combine(format.rawValue)
            // Every byte: `Data`'s own hash may read only the first of them.
            bytes.withUnsafeBytes { buffer in hasher.combine(bytes: buffer) }
        }
    }

    /// Reads a picture's dictionary once, however many pages show it, as a logo on every page.
    private mutating func addPicture(_ stream: CGPDFStreamRef, depth: Int) -> Int {
        let pictureIndex = pictures.count
        // Before it is read: a figure can name itself among its own resources.
        pictures.append(PDFStoredPicture(stream: stream))
        pictureIndicesByStream[stream] = pictureIndex
        let pictureIndicesMetBefore = pictureIndicesMet
        pictureIndicesMet = []
        var pictureHasher = Hasher()
        hash(dictionaryOf: stream, into: &pictureHasher, hashesStreamBytes: false, depth: depth)
        pictures[pictureIndex].dictionaryHash = pictureHasher.finalize()
        pictures[pictureIndex].compressionHash = compressionHash(of: stream, depth: depth)
        pictures[pictureIndex].nestedPictureIndices = pictureIndicesMet
        pictureIndicesMet = pictureIndicesMetBefore
        return pictureIndex
    }

    /// The hash of how a stream's bytes are to be decompressed.
    private mutating func compressionHash(of stream: CGPDFStreamRef, depth: Int) -> Int {
        var hasher = Hasher()
        guard let dictionary = CGPDFStreamGetDictionary(stream) else { return hasher.finalize() }
        for key in PDFFileFingerprint.compressionKeys {
            var object: CGPDFObjectRef?
            guard CGPDFDictionaryGetObject(dictionary, key, &object), let object else { continue }
            hasher.combine(key)
            hash(object, into: &hasher, hashesStreamBytes: true, depth: depth)
        }
        return hasher.finalize()
    }

    /// The pictures and figures met since the last call, by their place in `pictures`.
    mutating func takePictureIndicesMet() -> [Int] {
        defer { pictureIndicesMet = [] }
        return pictureIndicesMet
    }

    private static func isPictureOrFigure(_ stream: CGPDFStreamRef) -> Bool {
        var subtype: UnsafePointer<CChar>?
        guard let dictionary = CGPDFStreamGetDictionary(stream), CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return false }
        return ["Image", "Form"].contains(String(cString: subtype))
    }

    private mutating func hash(dictionaryOf stream: CGPDFStreamRef, into hasher: inout Hasher, hashesStreamBytes: Bool, depth: Int) {
        guard let dictionary = CGPDFStreamGetDictionary(stream) else { return }
        hash(dictionary: dictionary, into: &hasher, keysLeftOut: PDFFileFingerprint.streamKeysLeftOut, hashesStreamBytes: hashesStreamBytes, depth: depth)
    }

    /// Hashes a dictionary's entries in the order of their keys; a page's dictionary is hashed as its index.
    mutating func hash(dictionary: CGPDFDictionaryRef, into hasher: inout Hasher, keysLeftOut: Set<String>, hashesStreamBytes: Bool, depth: Int = 0) {
        if let pageIndex = pageIndicesByDictionary[dictionary] {
            hasher.combine("page")
            hasher.combine(pageIndex)
            return
        }
        var entries: [(key: String, object: CGPDFObjectRef)] = []
        CGPDFDictionaryApplyBlock(dictionary, { key, object, _ in
            let keyName = String(cString: key)
            if !keysLeftOut.contains(keyName) { entries.append((keyName, object)) }
            return true
        }, nil)
        entries.sort { leftEntry, rightEntry in leftEntry.key < rightEntry.key }
        hasher.combine(entries.count)
        for entry in entries {
            hasher.combine(entry.key)
            hash(entry.object, into: &hasher, hashesStreamBytes: hashesStreamBytes, depth: depth)
        }
    }

    /// Text by its characters, whether written in PDFDocEncoding or UTF-16; bytes that are not text by themselves.
    private static func combine(_ string: CGPDFStringRef, into hasher: inout Hasher) {
        if let text = CGPDFStringCopyTextString(string) {
            hasher.combine(text as String)
        } else if let bytes = CGPDFStringGetBytePtr(string) {
            hasher.combine(Data(bytes: bytes, count: CGPDFStringGetLength(string)))
        }
    }
}
