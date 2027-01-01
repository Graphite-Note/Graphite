/**
 * File: PDFSessionPictures.swift
 * ------------------------------
 * Layer: UI
 * Description: The picture of a PDF page that is selected for moving, resizing or removing.
 *
 * Authors: Bahey Shalash
 * Version: 0.16
 * Date: 01/01/2027
 */
import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

/// The picture of a PDF page that is selected for moving, resizing or removing.
struct PDFPictureSelection: Equatable {
    let pictureName: String
    let page: PDFHistoryPage

    static func == (leftSelection: PDFPictureSelection, rightSelection: PDFPictureSelection) -> Bool {
        leftSelection.pictureName == rightSelection.pictureName && leftSelection.page === rightSelection.page
    }
}

/// Pictures placed on PDF pages. Each change is an ordinary `PDFEdit` that saving replays
/// on the file, and one step of the PDF's undo history.
extension PDFSession {
    /// A new picture is this wide at most, as a fraction of the page as it is shown.
    static let newPictureWidthFraction = 0.6
    /// A picture is this tall at most, as a fraction of the page as it is shown, so a long
    /// section's picture or a tall screenshot is placed smaller, whole, on the page (HUNT-409).
    static let maximumPictureHeightFraction = 0.9

    func pictures(on page: PDFPage) -> [PDFPicture] {
        PDFPageManager.pictures(on: page)
    }

    /// Where the page's pictures are, without reading the pictures themselves, for what is asked with every scroll step and touch.
    func picturePlacements(on page: PDFPage) -> [PDFPicturePlacement] {
        PDFPageManager.picturePlacements(on: page)
    }

    /// The selected picture's place on its page, while the page still has it.
    func placement(of selection: PDFPictureSelection, on page: PDFPage) -> PDFPicturePlacement? {
        picturePlacements(on: page).first { placement in placement.name == selection.pictureName }
    }

    /// Places an image on the page in view, in the middle of what is shown of it, upright
    /// as the page is read, and selects it so it can be moved into place.
    ///
    /// - Parameters:
    ///   - imageData: Any image ImageIO reads; it is prepared off the main actor.
    ///   - requestedPlacement: Where its middle goes, a page and a point of it in the page's
    ///     coordinates, as where a paste was asked for; the middle of the page in view when nil.
    ///   - preferredWidth: How wide it is shown, in points, when narrower than the 60% of the
    ///     page a picture is at most, as a pasted image keeps its own size. A picture that would
    ///     then be taller than 90% of the page is made smaller to that height and moved wholly
    ///     onto the page.
    ///
    /// - Parameter sectionLinkAddress: For the picture of a note's section, the section's address,
    ///   which the page links to over the picture (`PDFPicture.sectionLinkAddress`).
    func addPicture(imageData: Data, placement requestedPlacement: (pageIndex: Int, center: CGPoint)? = nil, preferredWidth: CGFloat? = nil,
                    sectionLinkAddress: String? = nil, sectionTextDigest: String? = nil) async throws {
        let placement = requestedPlacement ?? visiblePageCenter?()
        let pageIndex = placement?.pageIndex ?? currentPageIndex
        guard pageIndex >= 0, pageIndex < document.pageCount, let page = document.page(at: pageIndex) else {
            throw GraphiteError.invalidFile("Page no longer exists.")
        }
        let cropBox = page.bounds(for: .cropBox)
        let quarterTurns = ((page.rotation / 90) % 4 + 4) % 4
        let isSideways = quarterTurns % 2 == 1
        // The page as it is read: a page turned a quarter is as wide as its box is tall.
        let shownPageWidth = isSideways ? cropBox.height : cropBox.width
        let shownPictureWidth = shownPageWidth * Self.newPictureWidthFraction
        // The picture keeps its own pixels, whatever size it is shown at first: a page is
        // zoomed far past it, the picture can be made larger later, and no other copy is kept.
        let prepared = try await Task.detached(priority: .userInitiated) { try DrawingPictures.pagePicture(from: imageData) }.value
        // The page may have changed while the image was prepared.
        guard page.document === document, document.index(for: page) != NSNotFound else { throw GraphiteError.invalidFile("Page no longer exists.") }
        let shownWidth = min(shownPictureWidth, preferredWidth ?? .infinity)
        let shownPageHeight = isSideways ? cropBox.width : cropBox.height
        let shownSize = Self.shownSize(ofPixelSize: prepared.pixelSize, width: shownWidth, maximumHeight: shownPageHeight * Self.maximumPictureHeightFraction)
        let isMadeSmallerToFit = shownSize.width < shownWidth
        guard Double(shownSize.height) <= DrawingLimits.maximumCanvasHeight else { throw GraphiteError.oversized("This image is too tall to place on a page.") }
        let sizeOnPage = isSideways ? CGSize(width: shownSize.height, height: shownSize.width) : shownSize
        let center = placement?.pageIndex == document.index(for: page) ? placement?.center : nil
        let middle = center ?? CGPoint(x: cropBox.midX, y: cropBox.midY)
        let centered = Self.keepingCenter(of: CGRect(x: middle.x - sizeOnPage.width / 2, y: middle.y - sizeOnPage.height / 2,
                                                     width: sizeOnPage.width, height: sizeOnPage.height), inside: cropBox)
        let bounds = isMadeSmallerToFit ? Self.keepingInside(centered, pageBox: cropBox) : centered
        let picture = PDFPicture(imageData: prepared.imageData, bounds: bounds.integral, quarterTurns: quarterTurns, sectionLinkAddress: sectionLinkAddress,
                                 sectionTextDigest: sectionTextDigest)
        let historyPage = historyPage(for: page)
        try apply(.addPicture(page: document.index(for: page), picture: picture))
        registerStep(named: sectionLinkAddress == nil ? "Add Image" : "Add Section Link") { session in
            try session.removePictureWithoutHistory(picture, on: historyPage)
        } redo: { session in
            try session.apply(.addPicture(page: session.currentIndex(of: historyPage), picture: picture))
        }
        selectedPicture = PDFPictureSelection(pictureName: picture.name, page: historyPage)
    }

    /// Moves or resizes the picture, to bounds before it is turned; undo puts it back where
    /// it was.
    /// - Parameter run: Moves made in a row that are one step.
    func movePicture(_ selection: PDFPictureSelection, to newBounds: CGRect, joining run: PDFHistoryStepRun? = nil) throws {
        guard let page = selection.page.page, let picture = placement(of: selection, on: page) else {
            throw GraphiteError.invalidFile("This image no longer exists.")
        }
        let cropBox = page.bounds(for: .cropBox)
        let bounds = Self.keepingCenter(of: newBounds, inside: cropBox)
        guard bounds != picture.bounds, bounds.width > 0, bounds.height > 0 else { return }
        let previousBounds = picture.bounds
        let historyPage = selection.page
        let pictureName = picture.name
        let rotationRadians = picture.rotationRadians
        func move(in session: PDFSession, from currentBounds: CGRect, to targetBounds: CGRect) throws {
            // The annotation's rectangle is the box around the picture as turned.
            let reference = PDFAnnotationReference(pageIndex: try session.currentIndex(of: historyPage), name: pictureName,
                                                   annotationType: PDFPicture.annotationTypeName,
                                                   bounds: PictureRotation.boundingRectangle(of: currentBounds, turnedBy: -rotationRadians))
            try session.apply(.movePicture(reference, to: targetBounds))
        }
        try move(in: self, from: previousBounds, to: bounds)
        // Converted from the view, a move's size can differ by a rounding.
        let isResized = abs(bounds.width - previousBounds.width) > 0.01 || abs(bounds.height - previousBounds.height) > 0.01
        registerStep(named: isResized ? "Resize Image" : "Move Image", joining: run) { session in
            try move(in: session, from: bounds, to: previousBounds)
        } redo: { session in
            try move(in: session, from: previousBounds, to: bounds)
        }
    }

    /// Removes the picture; undo puts it back exactly, from the bytes its annotation kept, at
    /// its place in the page's stacking order.
    func removePicture(_ selection: PDFPictureSelection) throws {
        guard let page = selection.page.page, let picture = PDFPageManager.picture(named: selection.pictureName, on: page) else {
            throw GraphiteError.invalidFile("This image no longer exists.")
        }
        let historyPage = selection.page
        let formerPlace = place(ofObjectNamed: picture.name, annotationType: PDFPicture.annotationTypeName, on: page)
        try removePictureWithoutHistory(picture, on: historyPage)
        registerStep(named: "Delete Image") { session in
            let pageIndex = try session.currentIndex(of: historyPage)
            try session.apply(.addPicture(page: pageIndex, picture: picture))
            try session.putBack(picture.reference(onPageAt: pageIndex), at: formerPlace)
        } redo: { session in
            try session.removePictureWithoutHistory(picture, on: historyPage)
        }
    }

    private func removePictureWithoutHistory(_ picture: PDFPicture, on page: PDFHistoryPage) throws {
        let pageIndex = try currentIndex(of: page)
        // The picture may have been moved since this step was recorded; its name finds it.
        try apply(.removeAnnotation(PDFAnnotationReference(pageIndex: pageIndex, name: picture.name,
                                                           annotationType: PDFPicture.annotationTypeName, bounds: picture.annotationBounds)))
        if selectedPicture?.pictureName == picture.name { selectedPicture = nil }
    }

    // MARK: Turning, cropping and ordering

    /// Rotates the picture to any angle, in radians, clockwise as the page is shown, about
    /// its middle, as with its rotate handle. The picture's bytes stay as they are.
    func rotatePicture(_ selection: PDFPictureSelection, to rotationRadians: Double) throws {
        let (_, picture) = try pageAndPicture(of: selection)
        var turned = picture
        turned.rotationRadians = PictureRotation.normalized(rotationRadians)
        guard turned != picture else { return }
        try replacePicture(picture, with: turned, on: selection.page, actionName: "Rotate Image")
    }

    /// Moves, resizes and turns the picture at once, as two fingers on it do, to bounds before
    /// it is turned and an angle, as one step named after the largest change: a turn, else a
    /// resize, else a move. It keeps its place in the page's stacking order.
    func transformPicture(_ selection: PDFPictureSelection, to newBounds: CGRect, rotationRadians: Double) throws {
        let (page, picture) = try pageAndPicture(of: selection)
        var transformed = picture
        transformed.bounds = Self.keepingCenter(of: newBounds, inside: page.bounds(for: .cropBox))
        transformed.rotationRadians = PictureRotation.normalized(rotationRadians)
        guard transformed != picture, transformed.bounds.width > 0, transformed.bounds.height > 0 else { return }
        let actionName = transformed.rotationRadians != picture.rotationRadians ? "Rotate Image"
            : transformed.bounds.size != picture.bounds.size ? "Resize Image" : "Move Image"
        try replacePicture(picture, with: transformed, on: selection.page, actionName: actionName)
    }

    /// Rotates the picture a quarter turn clockwise as it is shown, about its middle, as
    /// Rotate Right does in Preview; its angle from the rotate handle stays as it is. The
    /// picture's bytes stay as they are, so turning it four times loses nothing: it is drawn
    /// a quarter turn further (`PDFPicture.quarterTurns`).
    func rotatePictureRight(_ selection: PDFPictureSelection) throws {
        let (page, picture) = try pageAndPicture(of: selection)
        let bounds = picture.bounds
        let turnedBounds = Self.keepingCenter(of: CGRect(x: bounds.midX - bounds.height / 2, y: bounds.midY - bounds.width / 2,
                                                         width: bounds.height, height: bounds.width), inside: page.bounds(for: .cropBox))
        let turned = PDFPicture(name: picture.name, imageData: picture.imageData, bounds: turnedBounds, quarterTurns: picture.quarterTurns - 1,
                                rotationRadians: picture.rotationRadians, sectionLinkAddress: picture.sectionLinkAddress,
                                sectionTextDigest: picture.sectionTextDigest)
        try replacePicture(picture, with: turned, on: selection.page, actionName: "Rotate Image Right")
    }

    /// Keeps the part of the picture shown inside `pageBounds`, a rectangle of the page's
    /// coordinates inside the picture's bounds, given as the bounds are: before the picture
    /// is turned by hand.
    func cropPicture(_ selection: PDFPictureSelection, to pageBounds: CGRect,
                     croppingImage cropImage: @Sendable (Data, CGRect) async throws -> Data = { imageData, imageRegion in
                         try await Task.detached(priority: .userInitiated) { try PictureEditing.cropped(imageData, to: imageRegion) }.value
                     }) async throws {
        let (_, picture) = try pageAndPicture(of: selection)
        let pictureBounds = picture.bounds
        let croppedBounds = pageBounds.intersection(pictureBounds)
        guard !croppedBounds.isNull, croppedBounds != pictureBounds, pictureBounds.width > 0, pictureBounds.height > 0 else { return }
        // The crop as fractions of the picture on the page as it would be shown unturned, from
        // the top-left corner: page coordinates count up from the bottom. The image is drawn
        // turned counterclockwise by `quarterTurns` on that page; the page's own turn, if it
        // has one, turns the picture and the crop alike.
        let unturnedRegion = CGRect(x: (croppedBounds.minX - pictureBounds.minX) / pictureBounds.width,
                                    y: (pictureBounds.maxY - croppedBounds.maxY) / pictureBounds.height,
                                    width: croppedBounds.width / pictureBounds.width, height: croppedBounds.height / pictureBounds.height)
        let imageRegion = PictureEditing.imageRegion(forDisplayedRegion: unturnedRegion, turnedClockwise: -picture.quarterTurns)
        let pictureData = picture.imageData
        var cropped = picture
        cropped.imageData = try await cropImage(pictureData, imageRegion)
        // The bar is back while the crop is worked out; a picture turned or moved meanwhile is not put back as it was.
        guard try pageAndPicture(of: selection).1 == picture else { throw PDFPictureCropError.pictureChangedMeanwhile }
        // The part kept stays where it was shown: a picture of its own, turned as the
        // picture was, about its own middle. Page coordinates count upward, where a
        // clockwise turn is a negative angle.
        cropped.bounds = PictureRotation.rectangle(croppedBounds, withMiddleTurnedBy: -picture.rotationRadians,
                                                   about: CGPoint(x: pictureBounds.midX, y: pictureBounds.midY))
        try replacePicture(picture, with: cropped, on: selection.page, actionName: "Crop Image")
    }

    /// Crops a picture its crop was left on, which may be gone: deleted, or undone.
    func keepCrop(_ crop: CGRect, of selection: PDFPictureSelection) {
        guard let page = selection.page.page, page.document === document,
              placement(of: selection, on: page) != nil else { return }
        Task { [weak self] in
            guard let self else { return }
            do { try await cropPicture(selection, to: crop) } catch { errorMessage.report(error) }
        }
    }

    /// Brings the picture forward or sends it back among the page's objects (`PDFSessionStacking`).
    func arrangePicture(_ selection: PDFPictureSelection, _ arrangement: PDFArrangement) throws {
        guard let (annotation, page) = annotation(of: selection) else { throw PDFStackingError.objectMissing }
        try arrange(annotation, on: page, arrangement)
    }

    /// The arrangements that would move the picture.
    func possibleArrangements(of selection: PDFPictureSelection) -> Set<PDFArrangement> {
        guard let (annotation, page) = annotation(of: selection) else { return [] }
        return possibleArrangements(of: annotation, on: page)
    }

    private func pageAndPicture(of selection: PDFPictureSelection) throws -> (PDFPage, PDFPicture) {
        guard let page = selection.page.page, let picture = PDFPageManager.picture(named: selection.pictureName, on: page) else {
            throw GraphiteError.invalidFile("This image no longer exists.")
        }
        return (page, picture)
    }

    /// One step: the replacement takes the picture's place in the page's stacking order, and undo
    /// puts the former picture back in it.
    private func replacePicture(_ picture: PDFPicture, with replacement: PDFPicture, on historyPage: PDFHistoryPage, actionName: String) throws {
        func replaceAndTell(in session: PDFSession, _ current: PDFPicture, with next: PDFPicture) throws {
            try session.apply(.replacePicture(current.reference(onPageAt: try session.currentIndex(of: historyPage)), with: next))
            NotificationCenter.default.post(name: PDFSession.picturesDidChange, object: session)
        }
        try replaceAndTell(in: self, picture, with: replacement)
        registerStep(named: actionName) { session in
            try replaceAndTell(in: session, replacement, with: picture)
        } redo: { session in
            try replaceAndTell(in: session, picture, with: replacement)
        }
    }

    /// The topmost picture at a point of the page, in the page's coordinates.
    func picture(at pagePoint: CGPoint, on page: PDFPage) -> PDFPicturePlacement? {
        picturePlacements(on: page).last { placement in placement.contains(pagePoint) }
    }

    /// A picture `width` wide in the proportions of `pixelSize`, made smaller, in the same
    /// proportions, where it would be taller than `maximumHeight`.
    static func shownSize(ofPixelSize pixelSize: CGSize, width: CGFloat, maximumHeight: CGFloat) -> CGSize {
        let height = width * pixelSize.height / max(pixelSize.width, 1)
        guard height > maximumHeight, maximumHeight > 0 else { return CGSize(width: width, height: height) }
        return CGSize(width: width * maximumHeight / height, height: maximumHeight)
    }

    /// The rectangle moved as little as puts it wholly inside the page, along each side it is
    /// no longer than the page.
    static func keepingInside(_ rectangle: CGRect, pageBox: CGRect) -> CGRect {
        func origin(_ start: CGFloat, length: CGFloat, from lowest: CGFloat, to highest: CGFloat) -> CGFloat {
            length > highest - lowest ? start : min(max(start, lowest), highest - length)
        }
        return CGRect(x: origin(rectangle.minX, length: rectangle.width, from: pageBox.minX, to: pageBox.maxX),
                      y: origin(rectangle.minY, length: rectangle.height, from: pageBox.minY, to: pageBox.maxY),
                      width: rectangle.width, height: rectangle.height)
    }

    /// The rectangle moved so its middle is on the page: a picture can hang over an edge
    /// but cannot be lost beside the page.
    static func keepingCenter(of rectangle: CGRect, inside pageBox: CGRect) -> CGRect {
        let centerX = min(max(rectangle.midX, pageBox.minX), pageBox.maxX), centerY = min(max(rectangle.midY, pageBox.minY), pageBox.maxY)
        return CGRect(x: centerX - rectangle.width / 2, y: centerY - rectangle.height / 2, width: rectangle.width, height: rectangle.height)
    }
}

/// Why a crop did not happen: what the person is told, typed so a caller can tell it from a failed edit.
enum PDFPictureCropError: LocalizedError, Equatable {
    case pictureChangedMeanwhile

    var errorDescription: String? { "This image changed while it was being cropped. Crop it again." }
}
