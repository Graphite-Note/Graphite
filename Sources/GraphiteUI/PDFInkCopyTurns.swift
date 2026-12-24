/**
 * File: PDFInkCopyTurns.swift
 * ---------------------------
 * Layer: UI
 * Description: One PDF's ink is drawn at a time in the whole app, so the strokes of one copy are let go before the next
 *              PDF's copy is read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation

/// What takes turns: a renderer that keeps a copy of its PDF between two drawings.
protocol PDFInkCopyHolding: AnyObject, Sendable {
    /// Lets go of the copy it kept; it reads the file again for its next drawing.
    func letGoOfTheCopyForAnotherPDF() async
}

/// The turns of the PDFs whose ink is drawn. A copy with its strokes is several times as large as the pictures drawn from
/// it, and a note with eight PDFs opened eight copies at once: 38 MB of the 181 MB at its peak
/// (Docs/Memory-and-speed-iPad-todo.md section 10). A PDF whose turn it is keeps it for its own drawings that wait, so a
/// file is not read again for each of its pages while another PDF waits.
///
/// One for the whole app (`ProcessServices.pdfInkCopyTurns`); every PDF opened in a window carries it
/// (`PDFSession.inkCopyTurns`) to what draws its ink.
actor PDFInkCopyTurns {
    /// Pages on screen are drawn before the thumbnails and previews waiting at the same time.
    enum Purpose: Sendable { case page, thumbnail }

    private struct Waiting {
        let purpose: Purpose
        let owner: ObjectIdentifier
        let turn: CheckedContinuation<Void, Never>
    }

    private var isDrawing = false
    private var waiting: [Waiting] = []
    /// The last to draw, which still has its copy.
    private weak var holder: (any PDFInkCopyHolding)?

    /// Waits for `owner`'s turn, then has the PDF drawn before let go of its copy. Each call is followed by one `end`.
    func begin(_ owner: any PDFInkCopyHolding, for purpose: Purpose) async {
        if isDrawing {
            await withCheckedContinuation { turn in waiting.append(Waiting(purpose: purpose, owner: ObjectIdentifier(owner), turn: turn)) }
        }
        isDrawing = true
        if let holder, holder !== owner { await holder.letGoOfTheCopyForAnotherPDF() }
        holder = owner
    }

    /// Ends `owner`'s turn: a page goes on before a thumbnail, and among pages, or among thumbnails, `owner`'s next one before
    /// the one that has waited longest.
    func end(_ owner: any PDFInkCopyHolding) {
        guard !waiting.isEmpty else { isDrawing = false; return }
        let purpose = waiting.contains { waiter in waiter.purpose == .page } ? Purpose.page : .thumbnail
        let next = waiting.firstIndex { waiter in waiter.purpose == purpose && waiter.owner == ObjectIdentifier(owner) }
            ?? waiting.firstIndex { waiter in waiter.purpose == purpose } ?? 0
        // `isDrawing` stays true for the drawing resumed, so one asked for meanwhile waits behind it.
        waiting.remove(at: next).turn.resume()
    }

    /// How many drawings wait; for tests.
    var waitingCount: Int { waiting.count }
}
