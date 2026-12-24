/**
 * File: PadMotionHostedTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: What moves on the iPad moves instead of jumping: the split's divider, a side that opens, the tools of an
 *              embedded PDF, and the drawing editor's bar and saving card.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import PencilKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Read from the layers as they are drawn (`CALayer.presentation`): a change without motion has no place on the way.
@MainActor
final class PadMotionHostedTests: SettingsHostedTestCase {
    // MARK: Reading what is drawn

    private func views<Found: UIView>(_ type: Found.Type, in view: UIView) -> [Found] {
        ((view as? Found).map { found in [found] } ?? []) + view.subviews.flatMap { child in views(type, in: child) }
    }

    /// Where the view is drawn in its window now, on its way included.
    private func drawnOrigin(of view: UIView) -> CGPoint {
        var origin = CGPoint.zero
        var layer: CALayer? = view.layer
        while let current = layer, let parent = current.superlayer {
            let drawn = current.presentation() ?? current
            let parentBounds = (parent.presentation() ?? parent).bounds
            origin.x += drawn.frame.minX - parentBounds.minX
            origin.y += drawn.frame.minY - parentBounds.minY
            layer = parent
        }
        return origin
    }

    private func drawnOpacity(of view: UIView) -> CGFloat {
        var opacity: Float = 1
        var layer: CALayer? = view.layer
        while let current = layer {
            opacity = min(opacity, (current.presentation() ?? current).opacity)
            layer = current.superlayer
        }
        return CGFloat(opacity)
    }

    /// Makes a change and gives back what `measure` read between where it began and where it came to rest.
    private func placesOnTheWay(_ description: String, atLeast distance: CGFloat, measure: () -> CGFloat?,
                                change: () async throws -> Void) async throws -> [CGFloat] {
        let start = measure()
        try await change()
        var places: [CGFloat] = [], restingSince = ContinuousClock.now
        try await waitUntil("\(description) has come to rest", pollingIntervalSeconds: 0.004) {
            guard let place = measure() else { return false }
            if let last = places.last, abs(last - place) < 0.01 {
                return ContinuousClock.now - restingSince > .milliseconds(700) && abs(place - (start ?? 0)) >= distance
            }
            places.append(place)
            restingSince = ContinuousClock.now
            return false
        }
        let end = try XCTUnwrap(places.last), first = start ?? 0
        return places.filter { place in abs(place - end) > distance * 0.02 && abs(place - first) > distance * 0.02 }
    }

    private func openVault(_ files: [String: String], pdfs: [String] = []) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "PadMotion", files: files, for: self)
        for name in pdfs {
            try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled), pageCount: 2).write(to: vault.root.appendingPathComponent(name))
        }
        try await workspace.openFolderAsVault(vault.root)
        return workspace
    }

    private func editors(in controller: UIViewController) -> [UITextView] {
        views(UITextView.self, in: controller.view).filter { view in view.bounds.height > 200 }
            .sorted { first, second in drawnOrigin(of: first).x < drawnOrigin(of: second).x }
    }

    // MARK: Splits (PAD-13)

    func testASideThatOpensFadesInAndTheDividerTravels() async throws {
        guard !isPhone else { return }
        let workspace = try await openVault(["Left.md": "# Left\n\nOne side.\n", "Right.md": "# Right\n\nThe other.\n"])
        await workspace.open(try VaultPath("Left.md"))
        let controller = try host(WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {}))
        try await waitUntil("the note is shown") { editors(in: controller).count == 1 }

        let opacities = try await placesOnTheWay("the side that opens", atLeast: 0.9) {
            let shown = editors(in: controller)
            return shown.count == 2 ? shown.last.map(drawnOpacity) : nil
        } change: {
            await workspace.open(try VaultPath("Right.md"), placement: .otherGroup)
        }
        XCTAssertFalse(opacities.isEmpty, "The side that opens fades in.")

        let divider = try await element(in: controller, "the divider") { object in object.accessibilityLabel == "Divider between the two sides" }
        let places = try await placesOnTheWay("the divider", atLeast: 20) {
            editors(in: controller).last.map { editor in drawnOrigin(of: editor).x }
        } change: {
            // One step of the divider, which a double tap sets to the middle through the same function.
            divider.accessibilityIncrement()
        }
        XCTAssertFalse(places.isEmpty, "The divider travels to its new place.")
    }

    // MARK: Tools of an embedded PDF (PAD-20)

    func testTheToolsOfAnEmbeddedPDFSlideIn() async throws {
        guard !isPhone else { return }
        let workspace = try await openVault([:], pdfs: ["Slides.pdf"])
        let location = try XCTUnwrap(workspace.folderAccess?.root).appendingPathComponent("Slides.pdf")
        let preferences = try IsolatedDeviceState.make(prefix: "PadMotion", for: self).preferences
        preferences.set(PencilToolbarStyle.fixed.rawValue, forKey: PencilToolbarStyle.preferenceKey)
        let controller = try host(EmbeddedPDFViewer(location: location, openInPane: { _ in }).defaultAppStorage(preferences))
        try await waitUntil("the PDF is shown") { views(PDFView.self, in: controller.view).contains { view in view.document != nil } }
        let annotate = try await element(in: controller, "the Annotate button") { object in
            object.accessibilityLabel == "Annotate" && !object.accessibilityTraits.contains(.notEnabled)
        }
        let places = try await placesOnTheWay("the PDF under its tools", atLeast: 20) {
            views(PDFView.self, in: controller.view).first.map { view in drawnOrigin(of: view).y }
        } change: {
            XCTAssertTrue(annotate.accessibilityActivate())
        }
        XCTAssertFalse(places.isEmpty, "The page moves down as the tools slide in above it.")
    }

    // MARK: Drawing editor (PAD-19)

    /// Whether and how the saving card shows while a drawing takes `seconds` to be written.
    private func savingCardOpacities(whileSavingTakes seconds: Double) async throws -> [CGFloat] {
        let points = (0..<20).map { step in
            PKStrokePoint(location: CGPoint(x: 100 + step * 10, y: 100), timeOffset: Double(step) * 0.01, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 0)))
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                           title: "New Drawing", initialStrokeData: PKDrawing(strokes: [stroke]).dataRepresentation(), canvasWidth: 760,
                                           background: .white, format: .png)
        var hasSaved = false
        let controller = try host(DrawingEditor(request: request, save: { _, _ in
            try await LiveApplicationClock().sleep(for: .seconds(seconds))
            hasSaved = true
        }, exportCopy: { _, _ in throw CocoaError(.featureUnsupported) }, preserveDraft: { _ in }, removeDraft: {}))
        let insert = try await element(in: controller, "the Insert button") { object in
            object.accessibilityLabel == "Insert" && !object.accessibilityTraits.contains(.notEnabled)
        }
        XCTAssertTrue(insert.accessibilityActivate())
        var opacities: [CGFloat] = []
        try await waitUntil("the drawing is saved", pollingIntervalSeconds: 0.004) {
            if let spinner = views(UIActivityIndicatorView.self, in: controller.view).first { opacities.append(drawnOpacity(of: spinner)) }
            return hasSaved
        }
        return opacities
    }

    func testTheSavingCardComesOnlyForADrawingThatTakesAWhile() async throws {
        guard !isPhone else { return }
        let quick = try await savingCardOpacities(whileSavingTakes: DelayedAppearance.delaySeconds / 6)
        XCTAssertLessThan(quick.max() ?? 0, 0.1, "A drawing written at once shows no card.")
        let slow = try await savingCardOpacities(whileSavingTakes: DelayedAppearance.delaySeconds + 1.5)
        XCTAssertEqual(slow.max() ?? 0, 1, accuracy: 0.01, "A drawing that takes a while says so.")
        XCTAssertTrue(slow.contains { opacity in opacity > 0.02 && opacity < 0.98 }, "The card fades in.")
    }

    func testTheDrawingEditorsToolsLeaveWithMotion() async throws {
        guard !isPhone else { return }
        let preferences = try IsolatedDeviceState.make(prefix: "PadMotion", for: self).preferences
        preferences.set(PencilToolbarStyle.fixed.rawValue, forKey: PencilToolbarStyle.preferenceKey)
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                           title: "New Drawing", initialStrokeData: Data(), canvasWidth: 760, background: .white, format: .png)
        let controller = try host(DrawingEditor(request: request, save: { _, _ in }, exportCopy: { _, _ in throw CocoaError(.featureUnsupported) },
                                                preserveDraft: { _ in }, removeDraft: {}).defaultAppStorage(preferences))
        _ = try await element(in: controller, "the Hide Tools button") { object in object.accessibilityLabel == "Hide Tools" }
        var before = try topOfTheWindow(), stillSince = ContinuousClock.now
        try await waitUntil("the bar is drawn and still") {
            let picture = try topOfTheWindow()
            if !picture.contains(where: { byte in byte < 200 }) || differingPixels(before, picture) > 0 {
                before = picture
                stillSince = ContinuousClock.now
            }
            return ContinuousClock.now - stillSince > .milliseconds(600)
        }
        // Found again: the bar may have been made anew as it settled.
        let hide = try await element(in: controller, "the Hide Tools button at rest") { object in object.accessibilityLabel == "Hide Tools" }
        await follow(hide)
        var pictures: [[UInt8]] = [before]
        var restingSince = ContinuousClock.now
        try await waitUntil("the bar has gone", pollingIntervalSeconds: 0.004) {
            let picture = try topOfTheWindow()
            if let last = pictures.last, differingPixels(last, picture) == 0 {
                return pictures.count > 1 && ContinuousClock.now - restingSince > .milliseconds(700)
            }
            pictures.append(picture)
            restingSince = ContinuousClock.now
            return false
        }
        let after = try XCTUnwrap(pictures.last)
        XCTAssertTrue(pictures.contains { picture in differingPixels(picture, before) > 40 && differingPixels(picture, after) > 40 },
                      "The bar slides and fades away.")
    }

    /// The window's top, where the drawing editor's bars are, at half its size.
    private func topOfTheWindow() throws -> [UInt8] {
        let window = try XCTUnwrap(self.window)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: window.bounds.width / 2, height: 110)
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(x: 0, y: 0, width: window.bounds.width / 2, height: window.bounds.height / 2), afterScreenUpdates: false)
        }
        let image = try XCTUnwrap(picture.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private func differingPixels(_ first: [UInt8], _ second: [UInt8]) -> Int {
        stride(from: 0, to: min(first.count, second.count), by: 4).count { index in abs(Int(first[index]) - Int(second[index])) > 16 }
    }
}
#endif
