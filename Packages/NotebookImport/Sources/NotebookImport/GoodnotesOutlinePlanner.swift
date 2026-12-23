import CoreGraphics
import Foundation

/// Plans a Goodnotes notebook's outline (`GoodnotesNotebook.outlineEntries`, already in Goodnotes' order) as PDF outline
/// entries: each names its page by the page's place in the notebook and a point on it in page points (Goodnotes units
/// times 6/11, the same origin and direction, scaled as the page is). An entry whose page is not among the notebook's pages, such as a
/// deleted page, is left out and counted.
public enum GoodnotesOutlinePlanner {
    public static func plan(_ notebook: GoodnotesNotebook) -> ImportedOutlinePlan {
        var pageNumberByIdentifier: [String: Int] = [:]
        var paperSizeByIdentifier: [String: CGSize] = [:]
        for (pageIndex, page) in notebook.pages.enumerated() where pageNumberByIdentifier[page.identifier] == nil {
            pageNumberByIdentifier[page.identifier] = pageIndex + 1
            paperSizeByIdentifier[page.identifier] = page.paper?.sizeInPoints
        }
        var entries: [ImportedOutlineEntry] = []
        var withoutPageCount = 0
        for entry in notebook.outlineEntries {
            guard let pageNumber = pageNumberByIdentifier[entry.pageIdentifier] else {
                withoutPageCount += 1
                continue
            }
            let point = pointInPoints(entry.pointOnPage, paperSize: paperSizeByIdentifier[entry.pageIdentifier])
            entries.append(ImportedOutlineEntry(title: entry.title, sourcePageNumber: pageNumber, pointInPoints: point))
        }
        return ImportedOutlinePlan(entries: entries, report: withoutPageCount > 0 ? [.outlineEntriesWithoutPage(count: withoutPageCount)] : [])
    }

    /// Goodnotes stores an infinite point for an entry that names the page as a whole.
    private static func pointInPoints(_ unitPoint: CGPoint, paperSize: CGSize?) -> CGPoint? {
        guard unitPoint.x.isFinite, unitPoint.y.isFinite else { return nil }
        let point = CGPoint(x: unitPoint.x * GoodnotesPagePlanner.pointsPerUnit, y: unitPoint.y * GoodnotesPagePlanner.pointsPerUnit)
        // A page without a usable size is left out, and its entries with it.
        guard let paperSize, paperSize.width.isFinite, paperSize.height.isFinite, paperSize.width > 0, paperSize.height > 0 else { return point }
        return ImportedPageScale(fitting: paperSize).point(point)
    }
}
