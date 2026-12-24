/**
 * File: LivePreviewCalloutBody.swift
 * ----------------------------------
 * Layer: UI
 * Description: A Live Preview callout drawn as a box, and the reading-view blocks of its body or of an embedded note.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.7
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// A callout drawn as a box, as in Obsidian's Live Preview. Its title folds it; a tap on
/// its body shows the source.
struct LivePreviewCalloutView: View {
    let type: String
    let title: String
    let folding: CalloutFolding
    let bodyBlocks: [NotePreviewBlock]
    /// The body's blocks with where their lines are in the callout's source, and what the note
    /// around the callout says about them; nil where the callout is not part of the note.
    var bodyLocated: [NotePreviewDocument.LocatedBlock]? = nil
    var noteReading: RenderedBlockNoteReading? = nil
    /// Which of the callouts with this type and title it is, which its fold key holds.
    var foldOccurrence = 0
    /// False in an embedded note, whose callouts embed no further notes either (`LivePreviewBlockStack.allowsNoteEmbeds`).
    var allowsNoteEmbeds = true
    let environment: LivePreviewEnvironment
    let revealSource: () -> Void
    /// How the body's tables are edited in place; nil leaves them drawn as in the reading view.
    var tableEditing: LivePreviewCalloutTableEditing? = nil

    var body: some View {
        switch environment.drawsCalloutLayouts ? CalloutLayout(type: type) : .box {
        case .box: box
        case .columns: layoutWithoutBox(arrangesColumns: true)
        case .contentOnly: layoutWithoutBox(arrangesColumns: false)
        }
    }

    /// A multi-column or blank callout: its blocks without title or box, side by side for columns, each paragraph,
    /// list or quote a column of its own as in the reading view. A tap shows the source.
    private func layoutWithoutBox(arrangesColumns: Bool) -> some View {
        let sectioned = arrangesColumns ? bodyLocated.map(NotePreviewDocument.dividedIntoSections) : bodyLocated
        // Each column's weight from its callout header in the callout's source (`> > [!blank|wide-2]`).
        let source = noteReading.map { reading in reading.sourceMarkdown as NSString }
        let weights = (sectioned ?? []).map { column -> Int in
            guard case .callout = column.block, let source else { return 1 }
            return CalloutColumnArrangement.weight(ofColumnStartingAt: column.startOffset, in: source)
        }
        return LivePreviewBlockStack(blocks: sectioned?.map(\.block) ?? bodyBlocks, located: sectioned, noteReading: noteReading, environment: environment,
                                     allowsNoteEmbeds: allowsNoteEmbeds, revealSource: revealSource,
                                     tableEditing: tableEditing,
                                     arrangesColumns: arrangesColumns, columnWeights: weights)
            .contentShape(Rectangle())
            .onTapGesture(perform: revealSource)
            .environment(\.calloutFoldNote, environment.calloutFoldNote)
    }

    private var box: some View {
        CalloutView(type: type, title: LivePreviewText.prepared(title, colorsEnabled: environment.colorsEnabled, paletteHexByName: environment.paletteHexByName,
                                                               formulaDefinitions: environment.formulaDefinitions),
                    folding: folding, root: environment.root, textSize: environment.textSize, navigate: environment.follow,
                    foldKeyTitle: title, foldOccurrence: foldOccurrence) {
            // A tap on a table's cell edits it (the table's own tap), elsewhere it shows the source.
            LivePreviewBlockStack(blocks: bodyBlocks, located: bodyLocated, noteReading: noteReading, environment: environment,
                                  allowsNoteEmbeds: allowsNoteEmbeds, revealSource: revealSource, tableEditing: tableEditing)
                .contentShape(Rectangle())
                .onTapGesture(perform: revealSource)
        }
        .environment(\.calloutFoldNote, environment.calloutFoldNote)
    }
}

/// Reading-view blocks inside a Live Preview view: a callout's body or an embedded note.
struct LivePreviewBlockStack: View {
    let blocks: [NotePreviewBlock]
    /// `blocks` with where their lines are in the source of the callout they are the body of,
    /// when that callout is part of the note.
    var located: [NotePreviewDocument.LocatedBlock]? = nil
    var noteReading: RenderedBlockNoteReading? = nil
    let environment: LivePreviewEnvironment
    /// Embedded notes are shown one level deep, so notes that embed each other end.
    let allowsNoteEmbeds: Bool
    let revealSource: () -> Void
    /// How the tables of a callout's body are edited in place, for every depth of its callouts.
    var tableEditing: LivePreviewCalloutTableEditing? = nil
    /// Lays the blocks out side by side (`CalloutColumnsLayout`), for a multi-column callout.
    var arrangesColumns = false
    /// The columns' weights, from `wide-2` to `wide-5`; empty for even columns.
    var columnWeights: [Int] = []

    var body: some View {
        if arrangesColumns {
            CalloutColumnsLayout(weights: columnWeights) { blockViews }
        } else {
            VStack(alignment: .leading, spacing: 8) { blockViews }
        }
    }

    private var blockViews: some View {
        // Each block's formulas know what those of the blocks before it define.
        let formulaDefinitions = environment.formulaDefinitions.readings(beforeEachOf: blocks)
        return ForEach(Array(blocks.enumerated()), id: \.offset) { blockIndex, block in
            view(for: block, at: blockIndex, environment: environment.with(formulaDefinitions[blockIndex]))
        }
    }

    /// Where the Markdown of the body block at `index` is in the note, when the callout is part of it.
    private func place(ofBlockAt index: Int) -> RenderedBlockPlace? {
        guard let noteReading, let located, located.indices.contains(index) else { return nil }
        return RenderedBlockPlace(reading: noteReading, lineOffsets: located[index].lineStartOffsets)
    }

    /// Which of the callouts with its type and title the callout body block at `index` is.
    private func foldOccurrence(ofCalloutAt index: Int) -> Int {
        guard let noteReading, let located, located.indices.contains(index) else { return 0 }
        return noteReading.calloutOccurrence(atSourceOffset: located[index].startOffset)
    }

    /// The Markdown run at `index` cut at its tables, each table edited in place; nil when its
    /// tables are not edited here or it holds none.
    private func calloutRun(_ markdown: String, at index: Int, environment: LivePreviewEnvironment) -> LivePreviewCalloutRun? {
        guard let tableEditing, let located, located.indices.contains(index) else { return nil }
        let lines = markdown.components(separatedBy: "\n")
        guard lines.count == located[index].lineStartOffsets.count else { return nil }
        let pieces = CalloutTables.pieces(ofRunLines: lines)
        guard pieces.contains(where: \.isTable) else { return nil }
        // Its pieces are drawn each on its own: all of them know what one of them defines.
        return LivePreviewCalloutRun(lines: lines, located: located[index], pieces: pieces, noteReading: noteReading,
                                     environment: environment.with(environment.formulaDefinitions.reading(after: markdown)),
                                     tableEditing: tableEditing)
    }

    /// Type-erased, because a callout can contain callouts.
    private func view(for block: NotePreviewBlock, at index: Int, environment: LivePreviewEnvironment) -> AnyView {
        switch block {
        case .markdown(let markdown):
            calloutRun(markdown, at: index, environment: environment).map { run in AnyView(run) }
                ?? AnyView(RenderedMarkdownBlock(markdown: markdown, environment: environment,
                                                 place: place(ofBlockAt: index)))
        case .heading(let level, let text, _):
            AnyView(RenderedMarkdownBlock(markdown: String(repeating: "#", count: level) + " " + text, environment: environment))
        case .callout(let type, let title, let folding, let bodyBlocks):
            AnyView(LivePreviewCalloutView(type: type, title: title, folding: folding, bodyBlocks: bodyBlocks,
                                           bodyLocated: located?.indices.contains(index) == true ? located?[index].body : nil, noteReading: noteReading,
                                           foldOccurrence: foldOccurrence(ofCalloutAt: index), allowsNoteEmbeds: allowsNoteEmbeds,
                                           environment: environment, revealSource: revealSource, tableEditing: tableEditing))
        case .embed(let embed):
            if let video = WebVideo(embed: embed) { AnyView(WebVideoCard(video: video, writtenTitle: embed.title, revealSource: revealSource)) }
            else { AnyView(LivePreviewEmbedView(embed: embed, environment: environment, allowsNoteEmbeds: allowsNoteEmbeds, revealSource: revealSource)) }
        case .baseDefinition(let yaml):
            AnyView(BaseCodeBlockView(yaml: yaml, context: environment.baseContext))
        case .displayMath(let markdown):
            AnyView(RenderedMarkdownBlock(markdown: markdown, environment: environment).frame(maxWidth: .infinity))
        case .pluginCodeBlock(let language, let source):
            // Blocks here are split without plugin languages, so this does not occur; shown as code.
            AnyView(RenderedMarkdownBlock(markdown: "```" + language + "\n" + source + "\n```", environment: environment))
        case .mermaidDiagram(let source):
            AnyView(LivePreviewDiagramView(source: source, environment: environment, revealSource: revealSource))
        case .webFrame(let frame): AnyView(LivePreviewWebFrameView(frame: frame, textSize: CGFloat(environment.textSize), revealSource: revealSource))
        // Blocks here are split without taking picture rows out, so this does not occur; each picture shown on its own.
        case .pictureRow(let embeds):
            AnyView(VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(embeds.enumerated()), id: \.offset) { _, embed in
                    LivePreviewEmbedView(embed: embed, environment: environment, allowsNoteEmbeds: allowsNoteEmbeds, revealSource: revealSource)
                }
            })
        }
    }
}
