/**
 * File: FilledAreaLookupTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The erased area of a stroke, read once for many points, answers as Core Graphics answers for each.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */
import CoreGraphics
import XCTest
@testable import GraphiteApple

final class FilledAreaLookupTests: XCTestCase {
    private static let tolerance: CGFloat = 0.01

    /// Compares every point of a grid over the path and around it, but those on its very edge, where the two may differ.
    private func assertAnswersAsCoreGraphics(_ path: CGPath, step: CGFloat, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let lookup = FilledAreaLookup(path, tolerance: Self.tolerance)
        let edge = path.copy(strokingWithWidth: Self.tolerance * 4, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let area = path.boundingBoxOfPath.insetBy(dx: -3, dy: -3)
        var insideCount = 0, wrongPoints: [CGPoint] = []
        // An uneven start keeps the grid off the round heights the paths are drawn at.
        for y in stride(from: area.minY + 0.137, through: area.maxY, by: step) {
            for x in stride(from: area.minX + 0.211, through: area.maxX, by: step) {
                let point = CGPoint(x: x, y: y)
                let isInside = path.contains(point, using: .winding)
                if isInside { insideCount += 1 }
                if lookup.contains(point) != isInside, !edge.contains(point, using: .winding) { wrongPoints.append(point) }
            }
        }
        XCTAssertEqual(wrongPoints, [], name, file: file, line: line)
        XCTAssertGreaterThan(insideCount, 0, name, file: file, line: line)
    }

    func testAnAreaRubbedOverAgainAndAgain() {
        var area = CGPath(rect: CGRect(x: 0, y: 0, width: 120, height: 40), transform: nil)
        for pass in 0..<6 {
            var sweep = PixelEraserSweep(width: 2)
            for step in 0..<30 {
                let distance = CGFloat(step)
                let point = CGPoint(x: 10 + CGFloat(pass) * 15 + distance * 0.8, y: 20 + 17 * sin(distance / 2 + CGFloat(pass)))
                if let swept = sweep.extend(through: [point]) { area = area.subtracting(swept) }
            }
        }
        assertAnswersAsCoreGraphics(area, step: 0.7, "A rubbed area")
    }

    func testHolesOverlapsAndOpenPartsFillByTheNonzeroRule() {
        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: 0, y: 0, width: 40, height: 30))
        ring.addArc(center: CGPoint(x: 20, y: 15), radius: 8, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        assertAnswersAsCoreGraphics(ring, step: 0.5, "An ellipse and a circle drawn over it")

        let overlapping = CGMutablePath()
        overlapping.addRect(CGRect(x: 0, y: 0, width: 20, height: 20))
        overlapping.addRect(CGRect(x: 10, y: 10, width: 20, height: 20))
        overlapping.move(to: CGPoint(x: 26, y: 26))
        overlapping.addLines(between: [CGPoint(x: 26, y: 26), CGPoint(x: 12, y: 28), CGPoint(x: 14, y: 12)])
        assertAnswersAsCoreGraphics(overlapping, step: 0.5, "Two rectangles and an open triangle")

        let star = CGMutablePath()
        star.addLines(between: (0..<5).map { corner in
            let angle = CGFloat(corner) * 4 * .pi / 5
            return CGPoint(x: 20 * cos(angle), y: 20 * sin(angle))
        })
        star.closeSubpath()
        star.addLine(to: CGPoint(x: 40, y: 5))
        star.addLine(to: CGPoint(x: 30, y: 25))
        assertAnswersAsCoreGraphics(star, step: 0.5, "A star, and a part begun where it closed")
    }

    func testAPathThatHoldsNothing() {
        for (name, path) in [("empty", CGPath(rect: .null, transform: nil)), ("level", CGPath(rect: CGRect(x: 0, y: 5, width: 10, height: 0), transform: nil)),
                             ("nothing", CGMutablePath() as CGPath)] {
            XCTAssertFalse(FilledAreaLookup(path).contains(CGPoint(x: 5, y: 5)), name)
        }
    }
}
