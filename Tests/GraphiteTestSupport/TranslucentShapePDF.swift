/**
 * File: TranslucentShapePDF.swift
 * -------------------------------
 * Layer: Tests
 * Description: A one-page PDF with one translucent shape, written out as other applications write theirs, and the
 *              colours its page shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import CoreGraphics
import PDFKit

public enum TranslucentShapePDF {
    /// Where the shape is on the 300-point page.
    public static let shapeRectangle = CGRect(x: 40, y: 40, width: 120, height: 80)
    /// A point of the page well inside the shape.
    public static let middle = CGPoint(x: 100, y: 80)

    /// The file with one `/Square` or `/Line`.
    /// - Parameters:
    ///   - entries: What the annotation's dictionary holds beside its rectangle, such as `/CA 0.4`.
    ///   - appearance: The commands that draw it, which can use the graphics state `/Half` (both opacities one half);
    ///     none when nil.
    public static func data(subtype: String = "Square", entries: String, appearance: String?) -> Data {
        let rectangle = shapeRectangle
        var objects = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                       "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Annots [4 0 R] >>",
                       "<< /Type /Annot /Subtype /\(subtype) /Rect [\(Int(rectangle.minX)) \(Int(rectangle.minY)) \(Int(rectangle.maxX)) "
                           + "\(Int(rectangle.maxY))] /F 4 \(entries)\(appearance == nil ? "" : " /AP << /N 5 0 R >>") >>"]
        if let appearance {
            objects.append("<< /Type /XObject /Subtype /Form /BBox [0 0 \(Int(rectangle.width)) \(Int(rectangle.height))] "
                + "/Resources << /ExtGState << /Half << /CA 0.5 /ca 0.5 >> >> >> /Length \(appearance.utf8.count) >>\nstream\n\(appearance)\nendstream")
        }
        var file = "%PDF-1.7\n"
        var offsets: [Int] = []
        for (objectIndex, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(objectIndex + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { file += String(format: "%010d 00000 n \n", offset) }
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        return Data(file.utf8)
    }

    /// The red, green and blue, from 0 to 1, that a page shows at one of its points on white paper.
    public static func shownColor(at pagePoint: CGPoint, on page: PDFPage) -> [Double]? {
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        context.translateBy(x: -pagePoint.x, y: -pagePoint.y)
        page.draw(with: .mediaBox, to: context)
        guard let pixel = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return (0..<3).map { componentIndex in Double(pixel[componentIndex]) / 255 }
    }
}
