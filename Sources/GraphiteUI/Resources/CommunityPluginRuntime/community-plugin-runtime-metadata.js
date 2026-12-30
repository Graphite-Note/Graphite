/**
 * File: community-plugin-runtime-metadata.js
 * ------------------------------------------
 * Layer: UI
 * Description: Obsidian's MetadataCache for plugins: notes read when asked for, and the whole vault only for a
 *              plugin that needs it.
 *
 * Authors: Bahey Shalash
 * Version: 0.16
 * Date: 30/12/2026
 */

// Obsidian's `MetadataCache` for plugins: the headings, links, embeds, tags, sections,
// list items, blocks and frontmatter of every note, with Obsidian's positions (line,
// column, and offset in UTF-16 code units), and the vault's resolved and unresolved links.
// A note is read when something asks for it (a plugin's `getFileCache`, a base's rows, the
// note being opened) and again when it changes; the whole vault is read, behind everything a
// person waits for, only once a plugin asks for what needs all of it. Only the metadata is
// kept, never the text (its strings are copied out of it). Notes a file provider has not downloaded are not read.
(function installRuntimeMetadata(globalScope) {
    'use strict';

    const runtime = globalScope.GraphitePluginRuntime;
    const exportedApi = runtime.obsidianModule;
    const { Events, TFile, parseLinktext, parseYaml, getFrontMatterInfo, stripHeading } = exportedApi;
    const hostBridge = runtime.hostBridge;

    /// Notes larger than this are not read for metadata, so one huge file cannot hold
    /// the background reading up or fill memory.
    const maximumIndexedNoteBytes = 4 * 1024 * 1024;
    /// How many notes something is waiting for are read at once.
    const concurrentNoteReads = 4;
    /// The pass over the whole vault goes behind those: fewer at once, with a pause after every
    /// few reads, so a person opening and typing in notes never waits on it. A pause after each
    /// read was most of the time the pass took.
    const concurrentBackgroundReads = 2;
    const backgroundReadPauseMilliseconds = 10;
    const backgroundReadsBetweenPauses = 8;
    /// How long the pass waits after it is asked for, and after a person's last action: a
    /// launch or an open note goes first.
    const backgroundReadDelayMilliseconds = 4000;
    /// Asking for more unread notes than this means a plugin is going over the vault note by
    /// note (it would never get far one miss at a time), so the pass runs for it.
    const unreadNotesThatMeanAScan = 64;
    /// A read without an answer for this long is overdue, as one that waits for a file provider can be without end: others
    /// are read meanwhile, and its answer is still taken when it comes.
    const overdueReadMilliseconds = 10000;
    /// Each overdue read holds a thread of the app, which has a limited number for every file it reads. With this many
    /// overdue the pass over the vault ends without the notes left, and with the second number no note is read until one answers.
    const overdueReadsThatEndThePass = 8;
    const overdueReadsThatHoldEveryRead = 16;

    // MARK: Parsing one note

    function lineStartOffsets(text) {
        const offsets = [0];
        for (let offset = 0; offset < text.length; offset += 1) {
            if (text.charCodeAt(offset) === 10) offsets.push(offset + 1);
        }
        return offsets;
    }

    /// A string of its own with the same characters. JavaScriptCore cuts a substring
    /// (`slice`, a match, a YAML value) as a view into the string it came from, so one
    /// heading kept in the metadata keeps its note's whole text alive: measured on 1,363
    /// notes (76 MB), the cache held 171 MB that way and 59 MB with its strings copied.
    /// Only a JSON round trip copies reliably there (`(' ' + text).slice(1)`, `repeat` and
    /// `toWellFormed` still share), and it is the fastest of those that do.
    function copyOfString(text) {
        return text.length === 0 ? text : JSON.parse(JSON.stringify(text));
    }

    /// Gives every string in the metadata (and in its frontmatter) its own storage, in
    /// place, so the note's text can go once it is parsed. Frontmatter can share objects
    /// (YAML aliases), so each object is visited once.
    function copyStringsOutOfNoteText(metadata) {
        const visitedObjects = new Set();
        const visit = (container) => {
            if (container === null || typeof container !== 'object' || visitedObjects.has(container)) return;
            visitedObjects.add(container);
            const keys = Array.isArray(container) ? container.keys() : Object.keys(container);
            for (const key of keys) {
                const entry = container[key];
                if (typeof entry === 'string') container[key] = copyOfString(entry);
                else visit(entry);
            }
        };
        visit(metadata);
        return metadata;
    }

    /// The code block a line of a quote or a list opens, after the quote's and the items' own marks (`> 1. ```), with the
    /// number of quotes it is in; null for a line that opens none, as a code span of three backticks.
    function innerFenceOpened(line) {
        const match = /^((?:\s*(?:>|(?:[-*+]|\d{1,9}[.)])(?=\s)(?:\s*\[.\](?=\s))?))*)\s*(?:(`{3,})[^`]*|(~{3,}).*)$/.exec(line);
        return match ? { marker: match[2] || match[3], quoteDepth: quoteMarkCount(match[1]) } : null;
    }

    function quoteMarkCount(text) { return (text.match(/>/g) || []).length; }

    /// The column after `whitespace` that starts at `startColumn`: a tab goes to the next multiple of four.
    function columnAfter(whitespace, startColumn) {
        let column = startColumn;
        for (const character of whitespace) column += character === '\t' ? 4 - column % 4 : 1;
        return column;
    }

    /// Whether `whitespace` still starts code once a list item's `removedColumns` are taken off it. Obsidian takes a tab off
    /// whole, and wants four spaces or a tab after that.
    function startsCodeAfter(removedColumns, whitespace) {
        let index = 0;
        for (let column = 0; column < removedColumns; index += 1) {
            if (index >= whitespace.length) return false;
            column = columnAfter(whitespace[index], column);
        }
        return /^(?: {4}|\t)/.test(whitespace.slice(index));
    }

    /// The list items the lines of a note, or of a quote in it, are in, which decide whether a line is code by its
    /// indentation: as `ListItemContainers` follows them for the app's own reading. Told each line outside fenced code in
    /// order. Where CommonMark and Obsidian part, a line is text: only what is code for both is left out of the metadata.
    class ListItemContainers {
        constructor(isTextAbove) {
            /// Innermost last: the column an item's text starts at, and the columns Obsidian takes off the lines below it.
            this.items = [];
            /// Whether the line above is text, which goes on in an indented line.
            this.isTextAbove = isTextAbove;
            /// Whether that text is a quote's, and whether a quote stands in the list, which ends the list for CommonMark and
            /// not for Obsidian: nothing below it is certain to be an item's code.
            this.isQuoteAbove = false;
            this.isListCutByQuote = false;
            /// Whether the last line starts an item whose own text is code: `-     code`.
            this.isItemOfCode = false;
            /// Whether the last line starts an item of `items`; text that goes on can look like one.
            this.isItemStarted = false;
        }

        /// The column the outermost item's text starts at; 0 outside lists.
        get outermostColumn() { return this.items.length > 0 ? this.items[0].column : 0; }
        get innermostColumn() { return this.items.length > 0 ? this.items[this.items.length - 1].column : 0; }

        /// The metadata's entry of the innermost item, which `parseBody` gives it.
        get innermostListItem() { return this.items.length > 0 ? this.items[this.items.length - 1].listItem : undefined; }

        /// A footnote's text goes on in lines of four spaces.
        startFootnote() {
            this.items = [{ column: 4, removedColumns: 4 }];
            this.isTextAbove = true;
        }

        /// Whether `text`, which starts at `startColumn` of its line, is code by its indentation.
        isCode(text, startColumn = 0) {
            this.isItemOfCode = false;
            this.isItemStarted = false;
            const isQuoteAbove = this.isQuoteAbove;
            this.isQuoteAbove = false;
            if (text.trim() === '') { this.isTextAbove = false; return false; }
            const whitespace = /^[ \t]*/.exec(text)[0];
            const content = text.slice(whitespace.length);
            const indentation = columnAfter(whitespace, startColumn) - startColumn;
            let reachedCount = this.items.length;
            while (reachedCount > 0 && this.items[reachedCount - 1].column > indentation) reachedCount -= 1;
            const container = reachedCount > 0 ? this.items[reachedCount - 1] : { column: 0, removedColumns: 0 };
            const isIndentedAsCode = indentation >= container.column + 4;
            if (!isIndentedAsCode && content.startsWith('>')) {
                this.isTextAbove = /[^>\s]/.test(content);
                this.isQuoteAbove = this.isTextAbove;
                this.isListCutByQuote = this.items.length > 0;
                return false;
            }
            const isWholeBlock = !isIndentedAsCode && /^(?:#{1,6}(?:\s|$)|`{3,}|~{3,}|([-*_])(?:[ \t]*\1){2,}[ \t]*$)/.test(content);
            const markerMatch = isIndentedAsCode || isWholeBlock ? null : /^([-*+]|(\d{1,9})[.)])([ \t]+|$)/.exec(content);
            const hasItemText = markerMatch !== null && content.length > markerMatch[0].length;
            // Inside a paragraph only `1.` starts a numbered list, and no empty item does.
            const startsItem = markerMatch !== null && (!this.isTextAbove || isQuoteAbove || reachedCount < this.items.length
                || (hasItemText && (markerMatch[2] === undefined || Number(markerMatch[2]) === 1)));
            // Text goes on in a line that is not indented enough for its item, too.
            if (this.isTextAbove && !startsItem && !isWholeBlock) { this.isQuoteAbove = isQuoteAbove; return false; }
            this.items.length = reachedCount;
            if (reachedCount === 0) this.isListCutByQuote = false;
            if (isIndentedAsCode && startsCodeAfter(container.removedColumns, whitespace)) return true;
            this.isTextAbove = !isWholeBlock || this.isListCutByQuote;
            if (startsItem) this.startItem(markerMatch, hasItemText, indentation, startColumn, container);
            return false;
        }

        startItem(markerMatch, hasText, indentation, startColumn, container) {
            const [, marker, , spacing] = markerMatch;
            const markerEnd = indentation + marker.length;
            const spacingWidth = columnAfter(spacing, startColumn + markerEnd) - startColumn - markerEnd;
            // After five columns or more the item's text is code, and starts one column after the marker.
            const textWidth = hasText && spacingWidth <= 4 ? spacingWidth : 1;
            let ownColumns = Math.max(0, indentation - container.removedColumns) + marker.length + textWidth;
            // Obsidian takes an even number of columns off the lines of `1.` to `9.`.
            if (Number(marker) < 10 && ownColumns % 2 === 1) ownColumns += 1;
            this.items.push({ column: markerEnd + textWidth, removedColumns: container.removedColumns + ownColumns });
            this.isItemStarted = true;
            this.isItemOfCode = hasText && !this.isListCutByQuote && spacingWidth > 4 && startsCodeAfter(1, spacing);
            if (this.isItemOfCode) this.isTextAbove = false;
        }
    }

    class NoteParser {
        constructor(text) {
            this.text = text;
            this.lineOffsets = lineStartOffsets(text);
            this.lines = text.split('\n').map((line) => line.replace(/\r$/, ''));
            /// What `nextWrittenLine` found last.
            this.nextWrittenLineNumber = -1;
        }

        location(offset) {
            let low = 0;
            let high = this.lineOffsets.length - 1;
            while (low < high) {
                const middle = Math.ceil((low + high) / 2);
                if (this.lineOffsets[middle] <= offset) low = middle; else high = middle - 1;
            }
            return { line: low, col: offset - this.lineOffsets[low], offset };
        }

        position(startOffset, endOffset) {
            return { start: this.location(startOffset), end: this.location(endOffset) };
        }

        lineEndOffset(lineNumber) {
            return this.lineOffsets[lineNumber] + this.lines[lineNumber].length;
        }

        linePosition(firstLine, lastLine) {
            return this.position(this.lineOffsets[firstLine], this.lineEndOffset(lastLine));
        }

        parse() {
            const metadata = {};
            let bodyStartLine = 0;
            const frontmatterInformation = getFrontMatterInfo(this.text);
            if (frontmatterInformation.exists) {
                const closingLine = this.location(frontmatterInformation.to).line;
                bodyStartLine = closingLine + 1;
                metadata.frontmatterPosition = this.linePosition(0, closingLine);
                metadata.sections = [{ type: 'yaml', position: metadata.frontmatterPosition }];
                try {
                    const frontmatter = parseYaml(frontmatterInformation.frontmatter);
                    if (frontmatter && typeof frontmatter === 'object' && !Array.isArray(frontmatter)) {
                        metadata.frontmatter = frontmatter;
                        const frontmatterLinks = [];
                        collectFrontmatterLinks(frontmatter, '', frontmatterLinks);
                        if (frontmatterLinks.length > 0) metadata.frontmatterLinks = frontmatterLinks;
                    }
                } catch (error) {
                    // Obsidian keeps the position of frontmatter it cannot read, without values.
                }
            }
            this.parseBody(bodyStartLine, metadata);
            for (const key of ['links', 'embeds', 'tags', 'headings', 'sections', 'listItems', 'footnotes', 'footnoteRefs', 'referenceLinks']) {
                if (metadata[key] && metadata[key].length === 0) delete metadata[key];
            }
            if (metadata.blocks && Object.keys(metadata.blocks).length === 0) delete metadata.blocks;
            return copyStringsOutOfNoteText(metadata);
        }

        /// The line, or the last one above it that is not empty.
        lastWrittenLine(lineNumber) {
            let lastLine = lineNumber;
            while (lastLine > 0 && this.lines[lastLine].trim() === '') lastLine -= 1;
            return lastLine;
        }

        parseBody(startLine, metadata) {
            const sections = metadata.sections || (metadata.sections = []);
            const headings = metadata.headings = [];
            const listItems = metadata.listItems = [];
            const blocks = metadata.blocks = {};
            const inline = { links: metadata.links = [], embeds: metadata.embeds = [], tags: metadata.tags = [], footnoteRefs: metadata.footnoteRefs = [] };
            const footnotes = metadata.footnotes = [];
            const referenceLinks = metadata.referenceLinks = [];
            let currentSection = null;
            let fence = null;
            let isInMathBlock = false;
            let isInComment = false;
            /// A code block inside a quote, a callout or a list item: its section is theirs, and nothing in it is a link or a tag.
            let innerFence = null;
            const listParents = [];
            let listFirstLine = null;
            let listMarkerKind = null;
            const endList = () => { listParents.length = 0; listFirstLine = null; };
            const containers = new ListItemContainers(false);
            /// The same inside the quote the lines are in, for its number of marks.
            let quoteContainers = null;
            let quoteDepth = 0;
            /// The item this line is in, which may be one around the last item, goes on to it.
            const extendItem = (lineNumber) => {
                const item = containers.innermostListItem || listItems[listItems.length - 1];
                if (item) item.position = this.position(item.position.start.offset, this.lineEndOffset(lineNumber));
            };

            const closeSection = (lastLine) => {
                if (!currentSection) return;
                currentSection.position = this.linePosition(currentSection.firstLine, lastLine);
                const blockIdentifier = currentSection.blockIdentifier;
                const section = { type: currentSection.type, position: currentSection.position };
                if (blockIdentifier) {
                    section.id = blockIdentifier;
                    blocks[blockIdentifier.toLowerCase()] = { id: blockIdentifier, position: currentSection.position };
                }
                sections.push(section);
                currentSection = null;
            };
            const openSection = (type, lineNumber) => {
                if (currentSection) closeSection(this.lastWrittenLine(lineNumber - 1));
                currentSection = { type, firstLine: lineNumber, blockIdentifier: null };
            };

            for (let lineNumber = startLine; lineNumber < this.lines.length; lineNumber += 1) {
                const line = this.lines[lineNumber];
                const lineOffset = this.lineOffsets[lineNumber];

                if (fence) {
                    const closingFence = new RegExp('^\\s{0,3}' + fence.marker[0] + '{' + fence.marker.length + ',}\\s*$');
                    if (closingFence.test(line)) { fence = null; closeSection(lineNumber); }
                    continue;
                }
                if (isInMathBlock) {
                    if (/\$\$\s*$/.test(line)) { isInMathBlock = false; closeSection(lineNumber); }
                    continue;
                }
                if (isInComment) {
                    if (line.includes('%%')) { isInComment = false; closeSection(lineNumber); }
                    continue;
                }

                const leadingColumns = columnAfter(/^\s*/.exec(line)[0], 0);
                const quoteMatch = leadingColumns <= 3 ? /^(?:\s{0,3}>)+\s?/.exec(line) : null;
                if (innerFence && this.isInsideFence(innerFence, line)) {
                    if (currentSection && currentSection.type === 'list') extendItem(lineNumber);
                    containers.isTextAbove = false;
                    if (quoteContainers) quoteContainers.isTextAbove = false;
                    const { marker, quoteDepth: fenceQuoteDepth } = innerFence;
                    if (new RegExp('^(?:\\s*>){' + fenceQuoteDepth + '}\\s*' + marker[0] + '{' + marker.length + ',}\\s*$').test(line)) innerFence = null;
                    continue;
                }
                innerFence = null;

                const isInList = currentSection !== null && currentSection.type === 'list';
                const isTextAbove = containers.isTextAbove;
                if (containers.isCode(line)) {
                    if (isInList) extendItem(lineNumber);
                    else if (!currentSection || currentSection.type !== 'code') openSection('code', lineNumber);
                    continue;
                }
                if (line.trim() === '') {
                    if (isInList && this.continuesList(lineNumber, containers.outermostColumn, listMarkerKind)) continue;
                    if (currentSection && currentSection.type === 'code' && this.continuesCode(lineNumber)) continue;
                    if (currentSection) closeSection(this.lastWrittenLine(lineNumber - 1));
                    if (listFirstLine !== null && !this.continuesList(lineNumber, containers.outermostColumn, listMarkerKind)) endList();
                    continue;
                }
                if (currentSection && currentSection.type === 'code') closeSection(this.lastWrittenLine(lineNumber - 1));

                const fenceMatch = /^(\s{0,3})(`{3,}|~{3,})/.exec(line);
                // Indented as far as its text, a code block is the item's.
                const isFenceOfItem = isInList && containers.innermostColumn > 0 && leadingColumns >= containers.innermostColumn;
                if (fenceMatch && !isFenceOfItem) {
                    openSection('code', lineNumber);
                    fence = { marker: fenceMatch[2] };
                    continue;
                }
                if (/^\s{0,3}\$\$/.test(line)) {
                    openSection('math', lineNumber);
                    if (!/^\s{0,3}\$\$.*\$\$\s*$/.test(line) || line.trim() === '$$') isInMathBlock = true;
                    else closeSection(lineNumber);
                    continue;
                }
                if (/^\s{0,3}%%/.test(line)) {
                    openSection('comment', lineNumber);
                    if ((line.match(/%%/g) || []).length === 1) isInComment = true;
                    else closeSection(lineNumber);
                    continue;
                }
                const headingMatch = /^\s{0,3}(#{1,6})[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$|^\s{0,3}(#{1,6})$/.exec(line);
                if (headingMatch) {
                    openSection('heading', lineNumber);
                    const level = (headingMatch[1] || headingMatch[3]).length;
                    const headingText = (headingMatch[2] || '').trim();
                    headings.push({ heading: headingText, level, position: this.linePosition(lineNumber, lineNumber) });
                    this.parseInline(line, lineOffset, inline);
                    closeSection(lineNumber);
                    endList();
                    continue;
                }

                const setextMatch = /^\s{0,3}(=+|-+)\s*$/.exec(line);
                if (setextMatch && currentSection && currentSection.type === 'paragraph' && currentSection.firstLine === lineNumber - 1) {
                    currentSection.type = 'heading';
                    const headingLine = lineNumber - 1;
                    headings.push({ heading: this.lines[headingLine].trim(), level: setextMatch[1][0] === '=' ? 1 : 2, position: this.linePosition(headingLine, lineNumber) });
                    closeSection(lineNumber);
                    continue;
                }

                if (/^\s{0,3}([-*_])(\s*\1){2,}\s*$/.test(line)) {
                    openSection('thematicBreak', lineNumber);
                    closeSection(lineNumber);
                    endList();
                    continue;
                }

                const footnoteMatch = /^\[\^([^\]\s]+)\]:\s?/.exec(line);
                if (footnoteMatch) {
                    openSection('footnoteDefinition', lineNumber);
                    containers.startFootnote();
                    footnotes.push({ id: footnoteMatch[1], position: this.linePosition(lineNumber, lineNumber) });
                    this.parseInline(line.slice(footnoteMatch[0].length), lineOffset + footnoteMatch[0].length, inline);
                    continue;
                }

                const referenceMatch = /^\s{0,3}\[([^\]^][^\]]*)\]:\s*(<[^>]*>|\S+)/.exec(line);
                if (referenceMatch && !(currentSection && currentSection.type === 'paragraph')) {
                    const destination = referenceMatch[2].replace(/^<|>$/g, '');
                    referenceLinks.push({ id: referenceMatch[1], link: destination, original: line.trim(), displayText: referenceMatch[1], position: this.linePosition(lineNumber, lineNumber) });
                    continue;
                }

                const listMatch = /^(\s*)([-*+]|\d{1,9}[.)])(\s+|$)(\[(.)\](?:\s|$))?/.exec(line);
                if (listMatch) {
                    const indentation = listMatch[1].replace(/\t/g, '    ').length;
                    while (listParents.length > 0 && listParents[listParents.length - 1].indentation >= indentation) listParents.pop();
                    if (listParents.length === 0) {
                        // Another kind of mark, `*` after `-`, starts another list.
                        const markerKind = listMatch[2].slice(-1);
                        if (isInList && markerKind !== listMarkerKind) closeSection(this.lastWrittenLine(lineNumber - 1));
                        if (listFirstLine === null || markerKind !== listMarkerKind) listFirstLine = lineNumber;
                        listMarkerKind = markerKind;
                    }
                    if (!currentSection || currentSection.type !== 'list') openSection('list', lineNumber);
                    // A top-level item's parent is minus the line of the list's first item, and -1 for the note's first line.
                    const parent = listParents.length > 0 ? listParents[listParents.length - 1].line : -(listFirstLine || 1);
                    const listItem = { parent, position: this.linePosition(lineNumber, lineNumber) };
                    if (listMatch[4] !== undefined) listItem.task = listMatch[5];
                    const blockMatch = /\s\^([A-Za-z0-9-]+)\s*$/.exec(line);
                    if (blockMatch) {
                        listItem.id = blockMatch[1];
                        blocks[blockMatch[1].toLowerCase()] = { id: blockMatch[1], position: listItem.position };
                    }
                    listItems.push(listItem);
                    listParents.push({ indentation, line: lineNumber });
                    if (containers.isItemStarted) containers.items[containers.items.length - 1].listItem = listItem;
                    if (containers.isItemOfCode) continue;
                    innerFence = innerFenceOpened(line);
                    if (innerFence) continue;
                    this.parseInline(line, lineOffset, inline);
                    continue;
                }
                if (isInList && /^\s+\S/.test(line)) {
                    extendItem(lineNumber);
                    innerFence = innerFenceOpened(line);
                    if (!innerFence) this.parseInline(line, lineOffset, inline);
                    continue;
                }

                if (quoteMatch) {
                    if (!currentSection || (currentSection.type !== 'blockquote' && currentSection.type !== 'callout')) {
                        openSection(/^\s{0,3}>\s*\[![^\]]+\]/.test(line) ? 'callout' : 'blockquote', lineNumber);
                        if (!isTextAbove) quoteContainers = null;
                    }
                    const markCount = quoteMarkCount(quoteMatch[0]);
                    if (!quoteContainers || markCount !== quoteDepth) quoteContainers = new ListItemContainers(quoteContainers !== null || isTextAbove);
                    quoteDepth = markCount;
                    if (quoteContainers.isCode(line.slice(quoteMatch[0].length), columnAfter(quoteMatch[0], 0)) || quoteContainers.isItemOfCode) continue;
                    innerFence = innerFenceOpened(line);
                    // Its marks are no part of the text: `>#tag` is a tag.
                    if (!innerFence) this.parseInline(' '.repeat(quoteMatch[0].length) + line.slice(quoteMatch[0].length), lineOffset, inline);
                    continue;
                }
                if (/^\s{0,3}\|/.test(line) || (currentSection && currentSection.type === 'table')) {
                    if (!currentSection || currentSection.type !== 'table') {
                        const nextLine = this.lines[lineNumber + 1] || '';
                        if (/^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/.test(nextLine)) openSection('table', lineNumber);
                    }
                }
                if (/^\s{0,3}<[A-Za-z!/]/.test(line) && (!currentSection || currentSection.type === 'html')) {
                    if (!currentSection) openSection('html', lineNumber);
                    continue;
                }
                if (!currentSection || ['heading', 'list', 'blockquote', 'callout', 'thematicBreak', 'html'].includes(currentSection.type)) {
                    if (currentSection && currentSection.type === 'list' && !/^\s/.test(line)) {
                        // A lazy continuation line of the last list item.
                        extendItem(lineNumber);
                        this.parseInline(line, lineOffset, inline);
                        continue;
                    }
                    openSection('paragraph', lineNumber);
                }
                this.parseInline(line, lineOffset, inline);
            }
            if (fence || isInMathBlock || isInComment) closeSection(this.lines.length - 1);
            else closeSection(this.lines.length - 1);
            // A paragraph's block identifier is the `^id` at the end of its last line.
            for (const section of sections) {
                if (section.id || !['paragraph', 'blockquote', 'callout', 'table', 'heading'].includes(section.type)) continue;
                const lastLine = this.lines[section.position.end.line];
                const blockMatch = /(?:^|\s)\^([A-Za-z0-9-]+)\s*$/.exec(lastLine);
                if (blockMatch) {
                    section.id = blockMatch[1];
                    blocks[blockMatch[1].toLowerCase()] = { id: blockMatch[1], position: section.position };
                }
            }
        }

        /// A quote's code block ends with the quote it is in, a list item's at the first line that is not indented.
        isInsideFence(fence, line) {
            if (fence.quoteDepth > 0) return quoteMarkCount(/^(?:\s*>)*/.exec(line)[0]) >= fence.quoteDepth;
            return line.trim() === '' || /^\s/.test(line);
        }

        /// The next line that is not empty; null after the last one.
        nextWrittenLine(lineNumber) {
            // Asked for each line of a run of empty ones, which is gone through once.
            if (this.nextWrittenLineNumber <= lineNumber) {
                let nextLine = lineNumber + 1;
                while (nextLine < this.lines.length && this.lines[nextLine].trim() === '') nextLine += 1;
                this.nextWrittenLineNumber = nextLine;
            }
            return this.nextWrittenLineNumber < this.lines.length ? this.lines[this.nextWrittenLineNumber] : null;
        }

        /// Whether a list goes on after an empty line: with an item of the same kind, or with a line indented as far as the
        /// text of its outermost item.
        continuesList(blankLineNumber, outermostColumn, markerKind) {
            const line = this.nextWrittenLine(blankLineNumber);
            if (line === null) return false;
            const whitespace = /^[ \t]*/.exec(line)[0];
            if (outermostColumn > 0 && columnAfter(whitespace, 0) >= outermostColumn) return true;
            const markerMatch = /^\s*(?:[-*+]|\d{1,9}[.)])(?=\s|$)/.exec(line);
            return markerMatch !== null && markerMatch[0].slice(-1) === markerKind;
        }

        /// Whether code marked by its indentation goes on after an empty line.
        continuesCode(blankLineNumber) {
            const line = this.nextWrittenLine(blankLineNumber);
            return line !== null && startsCodeAfter(0, /^[ \t]*/.exec(line)[0]);
        }

        /// Links, embeds, tags and footnote references on one line, outside code and math.
        parseInline(line, lineOffset, inline) {
            const masked = maskCodeAndMath(line);
            const wikilinkPattern = /(!?)\[\[([^\]\n]+?)\]\]/g;
            let match;
            const linkRanges = [];
            while ((match = wikilinkPattern.exec(masked)) !== null) {
                const original = line.slice(match.index, match.index + match[0].length);
                const inner = line.slice(match.index + match[1].length + 2, match.index + match[0].length - 2);
                const pipePosition = inner.indexOf('|');
                const link = (pipePosition === -1 ? inner : inner.slice(0, pipePosition)).trim();
                const reference = { link, original, position: this.position(lineOffset + match.index, lineOffset + match.index + match[0].length) };
                if (pipePosition !== -1) reference.displayText = inner.slice(pipePosition + 1);
                else reference.displayText = link;
                (match[1] ? inline.embeds : inline.links).push(reference);
                linkRanges.push([match.index, match.index + match[0].length]);
            }
            // A link's text may hold brackets in pairs, and pictures, `[![[a.png|200]]](Note.md)`: each is an embed, and the
            // link around them a link.
            const wikilinkRanges = linkRanges.slice();
            const markdownLinkPattern = /(!?)\[((?:!\[\[[^\]\n]*\]\]|!\[(?:[^\]\\\n]|\\.)*\]\([^()\n]*\)|\[[^\[\]\n]*\](?!\()|[^\[\]\\\n]|\\.)*)\]\(\s*(<[^>\n]*>|(?:[^()\s]|\([^()\s]*\))+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/g;
            while ((match = markdownLinkPattern.exec(masked)) !== null) {
                if (wikilinkRanges.some((range) => match.index >= range[0] && match.index < range[1])) continue;
                if (match[2].includes('![')) markdownLinkPattern.lastIndex = match.index + match[1].length + 1;
                const destination = decodedMarkdownDestination(match[3]);
                if (destination === null) continue;
                const original = line.slice(match.index, match.index + match[0].length);
                const reference = { link: destination, original, displayText: match[2], position: this.position(lineOffset + match.index, lineOffset + match.index + match[0].length) };
                (match[1] ? inline.embeds : inline.links).push(reference);
                linkRanges.push([match.index, match.index + match[0].length]);
            }
            const tagPattern = /(^|[\s,;!?()[\]{}"'])#([^\s#!"$%&'()*+,.:;<=>?@^`{|}~[\]\\]+)/gu;
            while ((match = tagPattern.exec(masked)) !== null) {
                const tagStart = match.index + match[1].length;
                if (linkRanges.some((range) => tagStart >= range[0] && tagStart < range[1])) continue;
                const tagName = match[2];
                if (/^[0-9]+$/.test(tagName) || tagName.startsWith('/')) continue;
                inline.tags.push({ tag: '#' + tagName, position: this.position(lineOffset + tagStart, lineOffset + tagStart + 1 + tagName.length) });
            }
            const footnoteReferencePattern = /\[\^([^\]\s]+)\](?!:)/g;
            while ((match = footnoteReferencePattern.exec(masked)) !== null) {
                inline.footnoteRefs.push({ id: match[1], position: this.position(lineOffset + match.index, lineOffset + match.index + match[0].length) });
            }
        }
    }

    /// The line with code spans and inline math replaced by spaces, so their contents
    /// are never read as links or tags while every position stays where it was.
    function maskCodeAndMath(line) {
        let masked = line.replace(/(`+)([\s\S]*?[^`])\1(?!`)/g, (span) => ' '.repeat(span.length));
        masked = masked.replace(/(^|[^\\$])\$(?!\s)([^$\n]*?[^\s\\$])\$(?!\d)/g, (span, before) => before + ' '.repeat(span.length - before.length));
        masked = masked.replace(/%%[\s\S]*?%%/g, (span) => ' '.repeat(span.length));
        return masked;
    }

    /// A Markdown link's destination as a link's text; null for a web or app address. An escaped `#` of its path stays
    /// `%23`, as in Obsidian: a link's path ends at a `#` (`resolveLinkpath` reads it).
    function decodedMarkdownDestination(written) {
        const destination = written.replace(/^<|>$/g, '');
        if (/^[a-z][a-z0-9+.-]*:/i.test(destination)) return null;
        const { path, subpath } = parseLinktext(destination);
        try { return decodeURIComponent(path.replace(/%23/g, '%2523') + subpath); } catch (error) { return destination; }
    }

    function collectFrontmatterLinks(value, keyPath, frontmatterLinks) {
        if (typeof value === 'string') {
            const wikilinkPattern = /^\s*\[\[([^\]\n]+?)\]\]\s*$/.exec(value);
            if (wikilinkPattern) {
                const inner = wikilinkPattern[1];
                const pipePosition = inner.indexOf('|');
                const link = (pipePosition === -1 ? inner : inner.slice(0, pipePosition)).trim();
                frontmatterLinks.push({ key: keyPath, link, original: value.trim(), displayText: pipePosition === -1 ? link : inner.slice(pipePosition + 1) });
                return;
            }
            // Obsidian lists a value that is a Markdown link too, which Graphite writes where no Wikilink reaches the file.
            const markdownLink = /^\[((?:[^\]\\\n]|\\.)*)\]\(\s*(<[^>\n]*>|(?:[^()\s]|\([^()\s]*\))+)\s*\)$/.exec(value.trim());
            const destination = markdownLink ? decodedMarkdownDestination(markdownLink[2]) : null;
            if (destination !== null) frontmatterLinks.push({ key: keyPath, link: destination, original: value.trim(), displayText: markdownLink[1] });
            return;
        }
        if (Array.isArray(value)) {
            value.forEach((entry, entryPosition) => collectFrontmatterLinks(entry, keyPath + '.' + entryPosition, frontmatterLinks));
            return;
        }
        if (value && typeof value === 'object') {
            for (const key of Object.keys(value)) collectFrontmatterLinks(value[key], keyPath ? keyPath + '.' + key : key, frontmatterLinks);
        }
    }

    // MARK: The cache

    class MetadataCache extends Events {
        constructor(app) {
            super();
            this.app = app;
            this.vault = app.vault;
            this.metadataByPath = new Map();
            this.resolvedLinksBySource = {};
            this.unresolvedLinksBySource = {};
            this.filesByLowercasedName = new Map();
            this.isInitialReadComplete = false;
            this.resolutionTimer = null;
            /// Reads something is waiting for.
            this.readQueue = [];
            /// The pass over the whole vault, read when `readQueue` is empty.
            this.backgroundReadQueue = [];
            this.activeReadCount = 0;
            this.activeBackgroundReadCount = 0;
            this.overdueReadCount = 0;
            this.overdueReadMilliseconds = overdueReadMilliseconds;
            /// The newest read asked for each note whose read is queued or in flight.
            this.newestReadByFile = new Map();
            /// Notes read, or found unreadable (too large, not downloaded), since they last
            /// changed: asking again for one with no metadata does not read it again.
            this.readAttemptedPaths = new Set();
            this.isFollowingNotes = false;
            this.unreadNotesAskedFor = 0;
            this.wholeVaultRead = null;
            this.wholeVaultReadTimer = null;
            this.backgroundReadTimer = null;
            this.backgroundReadsWaitUntil = 0;
            this.backgroundReadsBetweenPauses = backgroundReadsBetweenPauses;
            /// How many reads of the pass may still start before its next pause.
            this.backgroundReadsUntilPause = 0;
        }

        // Obsidian's public API.

        /// A note not read yet has no metadata now; it is read at once, and `changed` says so.
        getFileCache(file) {
            if (!file) return null;
            const metadata = this.metadataByPath.get(file.path);
            if (!metadata) this.notePluginAskedFor(file);
            return metadata || null;
        }
        getCache(path) {
            const normalizedPath = this.vault.storedPath(path);
            const metadata = this.metadataByPath.get(normalizedPath);
            if (!metadata) this.notePluginAskedFor(this.vault.getFileByPath(normalizedPath));
            return metadata || null;
        }
        /// Plugins that wait for `resolved` want every note read, so asking for it starts the
        /// pass over the vault.
        on(eventName, callback, context) {
            runtime.notePluginActivity('listens:metadataCache:' + eventName);
            if (eventName === 'resolved' || eventName === 'resolve') this.requestWholeVaultRead();
            return super.on(eventName, callback, context);
        }
        get resolvedLinks() {
            this.requestWholeVaultRead();
            return this.resolvedLinksBySource;
        }
        get unresolvedLinks() {
            this.requestWholeVaultRead();
            return this.unresolvedLinksBySource;
        }
        /// The paths of every note read so far (undocumented, widely used).
        getCachedFiles() {
            this.requestWholeVaultRead();
            return Array.from(this.metadataByPath.keys());
        }
        isUserIgnored() {
            return false;
        }
        fileToLinktext(file, sourcePath, isOmittingMarkdownExtension) {
            const linktext = this.linktextInConfiguredFormat(file, sourcePath, isOmittingMarkdownExtension);
            // Obsidian answers `C#/Topic`, a link to a note C: the folder is left out where that still reaches the file.
            const unwritable = isOmittingMarkdownExtension === false ? /#/ : unwritableInWikilink;
            return unwritable.test(linktext) ? this.linktextAroundUnwritableFolders(file, sourcePath, isOmittingMarkdownExtension) || linktext : linktext;
        }
        /// The end of the path, the longest first, or the path from the note, that reaches `file` and holds nothing that ends
        /// a link's path (`LinkRewriter.pathPartsAroundUnwritableFolders`); null when there is none.
        linktextAroundUnwritableFolders(file, sourcePath, isOmittingMarkdownExtension) {
            const linkPath = isOmittingMarkdownExtension !== false && file.extension === 'md' ? file.path.slice(0, -3) : file.path;
            const components = linkPath.split('/');
            const endings = components.slice(1).map((component, position) => components.slice(position + 1).join('/'));
            const relativePath = relativeLinkPath(sourcePath || '', linkPath);
            const candidates = endings.concat(relativePath.startsWith('../') ? relativePath : './' + relativePath);
            return candidates.find((candidate) => !unwritableInWikilink.test(candidate) && this.resolveLinkpath(candidate, sourcePath) === file) || null;
        }
        linktextInConfiguredFormat(file, sourcePath, isOmittingMarkdownExtension) {
            const isOmitting = isOmittingMarkdownExtension !== false;
            const linkPath = isOmitting && file.extension === 'md' ? file.path.slice(0, -3) : file.path;
            const linkName = isOmitting && file.extension === 'md' ? file.basename : file.name;
            const format = this.vault.getConfig('newLinkFormat') || 'shortest';
            if (format === 'absolute') return linkPath;
            if (format === 'relative') return relativeLinkPath(sourcePath || '', linkPath);
            const sameNamed = this.filesByLowercasedName.get(file.name.toLowerCase()) || [];
            return sameNamed.length <= 1 ? linkName : linkPath;
        }
        getFirstLinkpathDest(linkpath, sourcePath) {
            return this.resolveLinkpath(linkpath, sourcePath);
        }
        getLinkpathDest(linkpath, sourcePath) {
            const destination = this.resolveLinkpath(linkpath, sourcePath);
            return destination ? [destination] : [];
        }
        getTags() {
            this.requestWholeVaultRead();
            const counts = {};
            for (const metadata of this.metadataByPath.values()) {
                for (const tag of exportedApi.getAllTags(metadata) || []) counts[tag] = (counts[tag] || 0) + 1;
            }
            return counts;
        }
        getBacklinksForFile(file) {
            this.requestWholeVaultRead();
            const data = new Map();
            for (const [sourcePath, metadata] of this.metadataByPath) {
                const references = [].concat(metadata.links || [], metadata.embeds || [], metadata.frontmatterLinks || []);
                const linking = references.filter((reference) => this.resolveLinkpath(parseLinktext(reference.link).path, sourcePath) === file);
                if (linking.length > 0) data.set(sourcePath, linking);
            }
            return { data, keys: () => Array.from(data.keys()), get: (key) => data.get(key) || null, count: () => data.size };
        }
        getAllPropertyInfos() {
            this.requestWholeVaultRead();
            const properties = {};
            for (const metadata of this.metadataByPath.values()) {
                for (const key of Object.keys(metadata.frontmatter || {})) {
                    const lowercasedKey = key.toLowerCase();
                    const information = properties[lowercasedKey] || (properties[lowercasedKey] = { name: key, type: propertyType(metadata.frontmatter[key]), occurrences: 0 });
                    information.occurrences += 1;
                }
            }
            return properties;
        }
        getFrontmatterPropertyValuesForKey(key) {
            this.requestWholeVaultRead();
            const values = new Set();
            for (const metadata of this.metadataByPath.values()) {
                const value = metadata.frontmatter ? metadata.frontmatter[key] : undefined;
                if (value === undefined || value === null) continue;
                for (const entry of Array.isArray(value) ? value : [value]) values.add(String(entry));
            }
            return Array.from(values);
        }

        // Link resolution, as Obsidian does it (getLinkpathDest, 1.14.5): `./` and `../` from
        // the note's folder only, `/` from the vault root only; otherwise the path from the vault
        // root, then every file the name or the end of the path matches, ignoring case: those
        // whose path starts with the note's folder first, the shortest path first within each.

        resolveLinkpath(linkpath, sourcePath) {
            const target = normalizeLinkTarget(linkpath);
            const file = this.fileReachedBy(target, sourcePath);
            // A Markdown link to `C#/Topic.md` keeps its `%23` (`decodedMarkdownDestination`).
            return file || !target.includes('%23') ? file : this.fileReachedBy(target.replace(/%23/g, '#').replace(/%25/g, '%'), sourcePath);
        }

        fileReachedBy(target, sourcePath) {
            if (target === '') return sourcePath ? this.vault.getFileByPath(sourcePath) : null;
            const sourceFolder = sourcePath && sourcePath.includes('/') ? sourcePath.slice(0, sourcePath.lastIndexOf('/')) : '';
            const isRelative = target.startsWith('./') || target.startsWith('../');
            const directPath = isRelative ? joinRelative(sourceFolder, target) : target;
            const directFile = this.findFileIgnoringCase(directPath) || this.findFileIgnoringCase(directPath + '.md');
            if (directFile || isRelative) return directFile;
            const lowercasedTarget = target.toLowerCase();
            const lastComponent = lowercasedTarget.slice(lowercasedTarget.lastIndexOf('/') + 1);
            const sameNamed = (this.filesByLowercasedName.get(lastComponent) || []).concat(this.filesByLowercasedName.get(lastComponent + '.md') || []);
            const matching = sameNamed.filter((file) => {
                const lowercasedPath = file.path.toLowerCase();
                return lowercasedPath === lowercasedTarget || lowercasedPath === lowercasedTarget + '.md'
                    || lowercasedPath.endsWith('/' + lowercasedTarget) || lowercasedPath.endsWith('/' + lowercasedTarget + '.md');
            });
            if (matching.length === 0) return null;
            const lowercasedSourceFolder = sourceFolder.toLowerCase();
            const isNearSource = (file) => file.path.toLowerCase().startsWith(lowercasedSourceFolder);
            matching.sort((firstFile, secondFile) => isNearSource(secondFile) - isNearSource(firstFile)
                || firstFile.path.length - secondFile.path.length || (firstFile.path < secondFile.path ? -1 : 1));
            return matching[0];
        }

        findFileIgnoringCase(path) {
            const exact = this.vault.getFileByPath(path);
            if (exact) return exact;
            const lowercasedPath = path.toLowerCase();
            const name = lowercasedPath.slice(lowercasedPath.lastIndexOf('/') + 1);
            return (this.filesByLowercasedName.get(name) || []).find((file) => file.path.toLowerCase() === lowercasedPath) || null;
        }

        rebuildNameIndex() {
            this.filesByLowercasedName.clear();
            for (const file of this.vault.getFiles()) this.addToNameIndex(file);
        }
        addToNameIndex(file) {
            const key = file.name.toLowerCase();
            const files = this.filesByLowercasedName.get(key) || [];
            if (!files.includes(file)) files.push(file);
            this.filesByLowercasedName.set(key, files);
        }
        removeFromNameIndex(file, name) {
            const key = (name || file.name).toLowerCase();
            const files = (this.filesByLowercasedName.get(key) || []).filter((candidate) => candidate !== file);
            if (files.length > 0) this.filesByLowercasedName.set(key, files); else this.filesByLowercasedName.delete(key);
        }

        resolveLinksOf(sourcePath) {
            const metadata = this.metadataByPath.get(sourcePath);
            const resolved = {};
            const unresolved = {};
            if (metadata) {
                const references = [].concat(metadata.links || [], metadata.embeds || [], metadata.frontmatterLinks || []);
                for (const reference of references) {
                    const linkpath = parseLinktext(reference.link).path;
                    const destination = this.resolveLinkpath(linkpath, sourcePath);
                    if (destination) resolved[destination.path] = (resolved[destination.path] || 0) + 1;
                    else if (linkpath) unresolved[linkpath] = (unresolved[linkpath] || 0) + 1;
                }
            }
            this.resolvedLinksBySource[sourcePath] = resolved;
            this.unresolvedLinksBySource[sourcePath] = unresolved;
        }

        resolveAllLinks() {
            this.resolvedLinksBySource = {};
            this.unresolvedLinksBySource = {};
            for (const file of this.vault.getMarkdownFiles()) {
                this.resolveLinksOf(file.path);
                this.trigger('resolve', file);
            }
            this.trigger('resolved');
        }

        scheduleLinkResolution() {
            if (this.resolutionTimer !== null) globalScope.clearTimeout(this.resolutionTimer);
            this.resolutionTimer = globalScope.setTimeout(() => {
                this.resolutionTimer = null;
                if (this.isInitialReadComplete) this.resolveAllLinks();
            }, 200);
        }

        // Reading notes.

        /// Ready to read notes. None is read yet: a vault with no plugin that uses metadata
        /// never reads one, however many notes it holds.
        startFollowingNotes() {
            this.rebuildNameIndex();
            this.isFollowingNotes = true;
        }

        /// The pass over the whole vault, wanted by a plugin; `resolved` fires when it is done.
        /// It starts after a pause, so what the person is opening goes first.
        requestWholeVaultRead() {
            if (this.wholeVaultRead || this.wholeVaultReadTimer !== null || !this.isFollowingNotes) return;
            this.wholeVaultReadTimer = globalScope.setTimeout(() => {
                this.wholeVaultReadTimer = null;
                this.readWholeVaultNow();
            }, backgroundReadDelayMilliseconds);
        }

        /// Reads every note not read yet, behind any read something waits for.
        readWholeVaultNow() {
            if (this.wholeVaultRead) return this.wholeVaultRead;
            if (this.wholeVaultReadTimer !== null) globalScope.clearTimeout(this.wholeVaultReadTimer);
            this.wholeVaultReadTimer = null;
            const notes = this.vault.getMarkdownFiles();
            this.wholeVaultRead = new Promise((resolve) => {
                let remaining = notes.length;
                const finish = () => {
                    this.isInitialReadComplete = true;
                    this.resolveAllLinks();
                    resolve();
                };
                if (notes.length === 0) { finish(); return; }
                const finishOne = () => {
                    remaining -= 1;
                    if (remaining === 0) finish();
                };
                for (const note of notes) {
                    const queuedRead = { file: note, isChange: false, completion: finishOne, isBackground: true, isOverdue: false };
                    if (!this.newestReadByFile.has(note)) this.newestReadByFile.set(note, queuedRead);
                    this.backgroundReadQueue.push(queuedRead);
                }
                this.pumpReadQueue();
            });
            return this.wholeVaultRead;
        }

        /// The person just did something (opened a note, typed): the pass waits.
        holdBackgroundReads() {
            this.backgroundReadsWaitUntil = Date.now() + backgroundReadDelayMilliseconds;
        }

        /// Something asked for a note with no metadata: it goes ahead of the pass. A plugin
        /// listening for `changed` hears when it arrives. False when no read was needed.
        readOnDemand(file) {
            if (!file || file.extension !== 'md' || !this.isFollowingNotes || this.readAttemptedPaths.has(file.path)) return false;
            const newestRead = this.newestReadByFile.get(file);
            // A second read of a file whose first is overdue would only wait beside it.
            if (newestRead && (!newestRead.isBackground || newestRead.isOverdue)) {
                // A read for someone waiting (a block about to draw) is under way: the plugin that
                // found no metadata meanwhile hears `changed` when it ends, as Obsidian, which has
                // every note's metadata before plugins draw, never leaves one without it (Meta Bind
                // reads a note's frontmatter once, then follows `changed`).
                newestRead.isChange = true;
                return false;
            }
            this.enqueueRead(file, true);
            return true;
        }

        notePluginAskedFor(file) {
            if (!this.readOnDemand(file)) return;
            this.unreadNotesAskedFor += 1;
            if (this.unreadNotesAskedFor > unreadNotesThatMeanAScan) this.requestWholeVaultRead();
        }

        /// Reads these notes now, for one who waits for the answer (a base about to draw its
        /// rows): the promise settles when every note was read, found unreadable, or is overdue; `changed` then tells of an
        /// overdue one.
        readNow(files) {
            const isOverdue = (file) => { const newestRead = this.newestReadByFile.get(file); return newestRead !== undefined && newestRead.isOverdue; };
            const unread = (files || []).filter((file) => file && file.extension === 'md' && !this.metadataByPath.has(file.path)
                && !this.readAttemptedPaths.has(file.path) && !isOverdue(file));
            return Promise.all(unread.map((file) => new Promise((resolve) => this.enqueueRead(file, false, resolve))));
        }

        /// Only the newest read asked for a note stores what it finds, as answers can arrive
        /// out of order. A plugin's write indexes its text at once and has asked for a read of
        /// the note before that (through the vault's `create` or `modify` event), so an older
        /// read never replaces the written text.
        enqueueRead(file, isChange, completion) {
            const queuedRead = { file, isChange, completion, isBackground: false, isOverdue: false };
            this.newestReadByFile.set(file, queuedRead);
            this.readQueue.push(queuedRead);
            this.pumpReadQueue();
        }

        pumpReadQueue() {
            const mayRead = this.overdueReadCount < overdueReadsThatHoldEveryRead;
            while (mayRead && this.activeReadCount < concurrentNoteReads && this.readQueue.length > 0) this.startRead(this.readQueue.shift());
            // Whoever waits for a note held back goes on without it, and hears `changed` once it is read.
            if (!mayRead) for (const queued of this.readQueue) { queued.isChange = true; this.complete(queued); }
            if (this.overdueReadCount >= overdueReadsThatEndThePass) this.endPassWithoutTheNotesLeft();
            this.continueThePass();
        }

        /// The notes left count as done, so `resolved` comes, but not as read: a plugin that asks for one has it read.
        endPassWithoutTheNotesLeft() {
            for (const queued of this.backgroundReadQueue.splice(0)) {
                if (this.newestReadByFile.get(queued.file) === queued) this.newestReadByFile.delete(queued.file);
                this.complete(queued);
            }
        }

        /// Tells whoever waits for this read that it is over for them, once.
        complete(queued) {
            const completion = queued.completion;
            queued.completion = null;
            if (completion) completion();
        }

        /// The next reads of the pass: a few in a row, then a pause, while nothing else waits and
        /// the person has been still for long enough.
        continueThePass() {
            if (this.backgroundReadTimer !== null) return;
            const mayStartAnother = () => this.readQueue.length === 0 && this.backgroundReadQueue.length > 0
                && this.activeBackgroundReadCount < concurrentBackgroundReads;
            while (mayStartAnother() && this.backgroundReadsUntilPause > 0 && this.backgroundReadsWaitUntil <= Date.now()) {
                this.backgroundReadsUntilPause -= 1;
                this.startRead(this.backgroundReadQueue.shift());
            }
            if (!mayStartAnother()) return;
            const pause = Math.max(backgroundReadPauseMilliseconds, this.backgroundReadsWaitUntil - Date.now());
            this.backgroundReadTimer = globalScope.setTimeout(() => {
                this.backgroundReadTimer = null;
                this.backgroundReadsUntilPause = this.backgroundReadsBetweenPauses;
                this.continueThePass();
            }, pause);
        }

        startRead(queued) {
            if (queued.isBackground) this.activeBackgroundReadCount += 1;
            this.activeReadCount += 1;
            const giveSlotBack = () => {
                this.activeReadCount -= 1;
                if (queued.isBackground) this.activeBackgroundReadCount -= 1;
                this.complete(queued);
            };
            // The read stays the newest of its note, so its late answer counts unless a newer one was asked for.
            const overdueTimer = globalScope.setTimeout(() => {
                queued.isOverdue = true;
                this.overdueReadCount += 1;
                giveSlotBack();
                this.pumpReadQueue();
            }, this.overdueReadMilliseconds);
            this.readNote(queued).catch((error) => console.warn('Graphite could not read “' + queued.file.path + '” for plugins.', error)).finally(() => {
                globalScope.clearTimeout(overdueTimer);
                if (this.newestReadByFile.get(queued.file) === queued) this.newestReadByFile.delete(queued.file);
                if (queued.isOverdue) this.overdueReadCount -= 1; else giveSlotBack();
                this.pumpReadQueue();
            });
        }

        async readNote(queuedRead) {
            const file = queuedRead.file;
            const isNewestRead = () => this.newestReadByFile.get(file) === queuedRead;
            if (file.extension !== 'md' || this.vault.getFileByPath(file.path) !== file || !isNewestRead()) return;
            // The pass does not read again what something already asked for.
            if (queuedRead.isBackground && this.readAttemptedPaths.has(file.path)) return;
            const response = await hostBridge.send('vault.read', { path: file.path, encoding: 'text', isSkippingCloudFiles: true, maximumBytes: maximumIndexedNoteBytes });
            if (this.vault.getFileByPath(file.path) === file && isNewestRead()) this.readAttemptedPaths.add(file.path);
            if (response.isNotDownloaded || response.isTooLarge || typeof response.text !== 'string') return;
            if (this.vault.getFileByPath(file.path) !== file || !isNewestRead()) return;
            const metadata = new NoteParser(response.text).parse();
            this.metadataByPath.set(file.path, metadata);
            // Nobody was told of an overdue note when its read was given up.
            if (queuedRead.isChange || queuedRead.isOverdue) {
                this.resolveLinksOf(file.path);
                this.trigger('changed', file, response.text, metadata);
                this.trigger('resolve', file);
                // A plugin takes `resolved` to mean every note is indexed, as in Obsidian.
                if (this.isInitialReadComplete) this.trigger('resolved');
            }
        }

        /// A note a plugin just wrote through the vault: its metadata is known at once, as in
        /// Obsidian, so the plugin's next step sees it (Excalidraw creates a drawing, then opens
        /// it, and decides by its frontmatter which view shows it).
        indexWrittenText(file, text) {
            if (!file || file.extension !== 'md' || typeof text !== 'string') return;
            this.metadataByPath.set(file.path, new NoteParser(text).parse());
            this.readAttemptedPaths.add(file.path);
            this.resolveLinksOf(file.path);
        }

        // Following the vault.

        /// A note reported again with the size and date it had: read when it could not be before, as
        /// when it was only in the cloud, whose arrival changes neither.
        readIfItWasInTheCloud(file) {
            if (file.extension !== 'md' || !this.readAttemptedPaths.has(file.path) || this.metadataByPath.has(file.path)) return;
            this.readAttemptedPaths.delete(file.path);
            this.enqueueRead(file, true);
        }

        observeVault() {
            this.vault.on('create', (abstractFile) => {
                if (!(abstractFile instanceof TFile)) return;
                this.addToNameIndex(abstractFile);
                this.readAttemptedPaths.delete(abstractFile.path);
                if (abstractFile.extension === 'md') this.enqueueRead(abstractFile, true);
                this.scheduleLinkResolution();
            });
            this.vault.on('modify', (abstractFile) => {
                if (abstractFile instanceof TFile && abstractFile.extension === 'md') {
                    this.readAttemptedPaths.delete(abstractFile.path);
                    this.enqueueRead(abstractFile, true);
                }
            });
            this.vault.on('delete', (abstractFile) => {
                if (!(abstractFile instanceof TFile)) return;
                this.removeFromNameIndex(abstractFile);
                const previousMetadata = this.metadataByPath.get(abstractFile.path) || null;
                this.metadataByPath.delete(abstractFile.path);
                this.readAttemptedPaths.delete(abstractFile.path);
                delete this.resolvedLinksBySource[abstractFile.path];
                delete this.unresolvedLinksBySource[abstractFile.path];
                this.trigger('deleted', abstractFile, previousMetadata);
                this.scheduleLinkResolution();
            });
            this.vault.on('rename', (abstractFile, oldPath) => {
                if (!(abstractFile instanceof TFile)) return;
                this.removeFromNameIndex(abstractFile, oldPath.slice(oldPath.lastIndexOf('/') + 1));
                this.addToNameIndex(abstractFile);
                const metadata = this.metadataByPath.get(oldPath);
                if (metadata) {
                    this.metadataByPath.delete(oldPath);
                    this.metadataByPath.set(abstractFile.path, metadata);
                }
                if (this.readAttemptedPaths.delete(oldPath)) this.readAttemptedPaths.add(abstractFile.path);
                delete this.resolvedLinksBySource[oldPath];
                delete this.unresolvedLinksBySource[oldPath];
                this.scheduleLinkResolution();
            });
        }
    }

    /// What ends a Wikilink's path or the link (`LinkRewriter.canBeWrittenInWikilink`).
    const unwritableInWikilink = /[#^[\]|`]/;
    runtime.isWritableInWikilink = (linktext) => !unwritableInWikilink.test(linktext);

    function normalizeLinkTarget(linkpath) {
        let target = String(linkpath || '').trim();
        if (target.startsWith('/')) target = target.replace(/^\/+/, '');
        return target.normalize('NFC');
    }

    function joinRelative(folder, relativePath) {
        const components = folder ? folder.split('/') : [];
        for (const component of relativePath.split('/')) {
            if (component === '..') components.pop();
            else if (component !== '.' && component !== '') components.push(component);
        }
        return components.join('/');
    }

    function relativeLinkPath(sourcePath, targetPath) {
        const sourceComponents = sourcePath.split('/').slice(0, -1);
        const targetComponents = targetPath.split('/');
        let sharedCount = 0;
        while (sharedCount < sourceComponents.length && sharedCount < targetComponents.length - 1 && sourceComponents[sharedCount] === targetComponents[sharedCount]) sharedCount += 1;
        const upward = sourceComponents.slice(sharedCount).map(() => '..');
        return upward.concat(targetComponents.slice(sharedCount)).join('/');
    }

    function propertyType(value) {
        if (Array.isArray(value)) return value.some((entry) => typeof entry === 'string' && entry.startsWith('#')) ? 'tags' : 'multitext';
        if (typeof value === 'number') return 'number';
        if (typeof value === 'boolean') return 'checkbox';
        if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) return 'date';
        if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(value)) return 'datetime';
        return 'text';
    }

    /// Obsidian's `resolveSubpath`: the heading or block a `#subpath` names in a note.
    function resolveSubpath(cache, subpath) {
        if (!cache || !subpath) return null;
        const parts = subpath.replace(/^#/, '').split('#').filter((part) => part.length > 0);
        if (parts.length === 0) return null;
        if (parts[0].startsWith('^')) {
            const blockIdentifier = parts[0].slice(1).toLowerCase();
            const block = cache.blocks ? cache.blocks[blockIdentifier] : null;
            const listItem = (cache.listItems || []).find((item) => item.id && item.id.toLowerCase() === blockIdentifier);
            return block ? { type: 'block', block, list: listItem || null, start: block.position.start, end: block.position.end } : null;
        }
        const headings = cache.headings || [];
        let searchStart = 0;
        let found = null;
        for (const part of parts) {
            const wanted = stripHeading(part).toLowerCase();
            const position = headings.findIndex((heading, headingPosition) => headingPosition >= searchStart && stripHeading(heading.heading).toLowerCase() === wanted);
            if (position === -1) return null;
            found = position;
            searchStart = position + 1;
        }
        const current = headings[found];
        const next = headings.slice(found + 1).find((heading) => heading.level <= current.level) || null;
        return { type: 'heading', current, next, start: current.position.start, end: next ? next.position.start : null };
    }

    function iterateRefs(references, callback) {
        for (const reference of references || []) { if (callback(reference)) return true; }
        return false;
    }

    function iterateCacheRefs(cache, callback) {
        if (!cache) return false;
        return iterateRefs(cache.links, callback) || iterateRefs(cache.embeds, callback) || iterateRefs(cache.frontmatterLinks, callback);
    }

    Object.assign(exportedApi, { MetadataCache, resolveSubpath, iterateRefs, iterateCacheRefs });
    runtime.NoteParser = NoteParser;
})(globalThis);
