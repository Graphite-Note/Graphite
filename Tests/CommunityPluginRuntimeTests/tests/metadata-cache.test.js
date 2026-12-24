/**
 * File: metadata-cache.test.js
 * ----------------------------
 * Layer: Tests
 * Description: The plugin runtime's metadata cache against a vault on disk, in jsdom.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRuntime, plain, waitUntil } = require('../support/runtime-harness');

const lectureNote = [
    '---',
    'aliases: [Signals]',
    'tags: [course, ee/signals]',
    'related: "[[Fourier]]"',
    '---',
    '# Lecture 3',
    '',
    'Sampling links to [[Fourier#Transform|the transform]] and ![[diagram.png]].',
    'See [notes](Notes/Extra%20notes.md) and https://example.com, plus #exam and `#notatag`.',
    '',
    '## Exercises',
    '- [ ] first task ^task-one',
    '    - nested item',
    '- [x] done',
    '',
    '```python',
    '# not a heading [[NotALink]] #nottag',
    '```',
    '',
    'Closing paragraph. ^closing',
    '',
    'Footnote reference[^1].',
    '',
    '[^1]: The footnote.',
].join('\n');

test('a note is read into Obsidian\'s cached metadata with positions', async () => {
    const harness = await startRuntime({ files: { 'Course/Lecture 3.md': lectureNote, 'Fourier.md': '# Transform', 'Notes/Extra notes.md': 'x', 'diagram.png': 'png' } });
    try {
        await harness.waitForMetadata();
        const cache = plain(harness.app.metadataCache.getCache('Course/Lecture 3.md'));
        assert.deepEqual(cache.frontmatter, { aliases: ['Signals'], tags: ['course', 'ee/signals'], related: '[[Fourier]]' });
        assert.deepEqual(cache.frontmatterPosition, { start: { line: 0, col: 0, offset: 0 }, end: { line: 4, col: 3, offset: lectureNote.indexOf('\n---', 4) + 4 } });
        assert.deepEqual(cache.frontmatterLinks, [{ key: 'related', link: 'Fourier', original: '[[Fourier]]', displayText: 'Fourier' }]);
        assert.deepEqual(cache.headings.map((heading) => [heading.heading, heading.level, heading.position.start.line]), [['Lecture 3', 1, 5], ['Exercises', 2, 10]]);
        assert.deepEqual(cache.links.map((link) => [link.link, link.displayText]), [['Fourier#Transform', 'the transform'], ['Notes/Extra notes.md', 'notes']]);
        const wikilink = cache.links[0];
        assert.deepEqual(wikilink.position.start, { line: 7, col: 18, offset: lectureNote.indexOf('[[Fourier#') });
        assert.deepEqual(cache.embeds.map((embed) => embed.link), ['diagram.png']);
        assert.deepEqual(cache.tags.map((tag) => tag.tag), ['#exam']);
        const examOffset = lectureNote.indexOf('#exam');
        assert.deepEqual(cache.tags[0].position, { start: { line: 8, col: examOffset - lectureNote.indexOf('See [notes]'), offset: examOffset }, end: { line: 8, col: examOffset - lectureNote.indexOf('See [notes]') + 5, offset: examOffset + 5 } });
        assert.deepEqual(cache.listItems.map((item) => [item.position.start.line, item.parent, item.task === undefined ? null : item.task, item.id || null]), [
            [11, -11, ' ', 'task-one'], [12, 11, null, null], [13, -11, 'x', null],
        ]);
        assert.deepEqual(Object.keys(cache.blocks).sort(), ['closing', 'task-one']);
        assert.equal(cache.blocks.closing.position.start.line, 19);
        assert.deepEqual(cache.sections.map((section) => section.type), ['yaml', 'heading', 'paragraph', 'heading', 'list', 'code', 'paragraph', 'paragraph', 'footnoteDefinition']);
        assert.deepEqual(cache.footnotes.map((footnote) => footnote.id), ['1']);
        assert.deepEqual(cache.footnoteRefs.map((reference) => reference.id), ['1']);
        assert.deepEqual(plain(harness.obsidian.getAllTags(harness.app.metadataCache.getCache('Course/Lecture 3.md'))), ['#course', '#ee/signals', '#exam']);
    } finally {
        harness.close();
    }
});

test('a picture that is a link is an embed, and the link around it a link', async () => {
    const note = [
        '[![[badge.png|200]]](Course/Lecture.md) and [![](badge.png)](Course/Lecture.md)',
        '[see ![[badge.png]] here](Course/Lecture.md), [![](badge.png)](https://example.com)',
        '[![](badge.png) open, [plain [1] text](Course/Lecture.md)',
        '`[![[code.png]]](Course/Lecture.md)`',
    ].join('\n');
    const harness = await startRuntime({ files: { 'Badges.md': note, 'Course/Lecture.md': 'x', 'badge.png': 'png' } });
    try {
        await harness.waitForMetadata();
        const cache = plain(harness.app.metadataCache.getCache('Badges.md'));
        assert.deepEqual(cache.embeds.map((embed) => [embed.link, embed.position.start.line]).sort((left, right) => left[1] - right[1]),
            [['badge.png', 0], ['badge.png', 0], ['badge.png', 1], ['badge.png', 1], ['badge.png', 2]]);
        assert.deepEqual(cache.links.map((link) => [link.link, link.position.start.line, link.displayText]), [
            ['Course/Lecture.md', 0, '![[badge.png|200]]'], ['Course/Lecture.md', 0, '![](badge.png)'], ['Course/Lecture.md', 1, 'see ![[badge.png]] here'],
            ['Course/Lecture.md', 2, 'plain [1] text'],
        ]);
        assert.equal(cache.links[1].original, '[![](badge.png)](Course/Lecture.md)');
    } finally {
        harness.close();
    }
});

test('a note in a folder with a number sign is linked and reached (HUNT-905)', async () => {
    const harness = await startRuntime({ files: {
        'C.md': 'the letter',
        'Topic.md': 'another topic',
        'C#/Topic.md': '# Pointers',
        'C#/Only Here.md': 'unique',
        'C#/Week 1/Topic.md': 'deeper',
        'Notes/Source.md': '---\nup: "[Topic](C%23/Topic.md)"\n---\n[Topic](C%23/Topic.md#Pointers) [web](https://example.com/a%23b)',
    } });
    try {
        await harness.waitForMetadata();
        const { metadataCache, vault, fileManager, workspace } = harness.app;
        const topic = vault.getFileByPath('C#/Topic.md');
        const { links, frontmatterLinks } = metadataCache.getCache('Notes/Source.md');
        assert.deepEqual(plain(links.map((link) => link.link)), ['C%23/Topic.md#Pointers'], 'the # of the folder stays escaped, as in Obsidian');
        assert.deepEqual(plain(frontmatterLinks), [{ key: 'up', link: 'C%23/Topic.md', original: '[Topic](C%23/Topic.md)', displayText: 'Topic' }]);
        assert.deepEqual(plain(metadataCache.resolvedLinks['Notes/Source.md']), { 'C#/Topic.md': 2 });
        assert.deepEqual(plain(metadataCache.getBacklinksForFile(topic).keys()), ['Notes/Source.md']);

        const linktext = (path, source) => metadataCache.fileToLinktext(vault.getFileByPath(path), source);
        assert.equal(linktext('C#/Only Here.md', 'Notes/Source.md'), 'Only Here');
        assert.equal(linktext('C#/Week 1/Topic.md', 'Notes/Source.md'), 'Week 1/Topic', 'the folder is left out where the rest still reaches the note');
        assert.equal(linktext('C#/Topic.md', 'C#/Only Here.md'), './Topic');
        const generated = (path, source, subpath, alias) => fileManager.generateMarkdownLink(vault.getFileByPath(path), source, subpath, alias);
        assert.equal(generated('C#/Week 1/Topic.md', 'Notes/Source.md'), '[[Week 1/Topic]]');
        assert.equal(generated('C#/Topic.md', 'Notes/Source.md', '#Pointers', 'See'), '[See](C%23/Topic.md#Pointers)');
        vault.configuration.useMarkdownLinks = true;
        assert.equal(generated('C#/Topic.md', 'Notes/Source.md'), '[Topic](C%23/Topic.md)');

        await workspace.openLinkText('C#/Topic.md', 'Notes/Source.md');
        await workspace.openLinkText(links[0].link, 'Notes/Source.md');
        await workspace.openLinkText('C#Heading', 'Notes/Source.md');
        assert.deepEqual(plain(harness.host.openedFiles.map((request) => [request.linktext, request.resolvedPath, request.isMarkdownLink])), [
            ['C%23/Topic.md', 'C#/Topic.md', true], ['C%23/Topic.md#Pointers', 'C#/Topic.md', true], ['C#Heading', 'C.md', null],
        ]);
    } finally {
        harness.close();
    }
});

test('links resolve as in Obsidian: from the root, then near the note, then by name, ignoring case', async () => {
    const harness = await startRuntime({ files: {
        'A/Topic.md': 'beside',
        'Topic.md': 'root',
        'Deep/Nested/Unique Name.md': 'deep',
        'Images/Photo.PNG': 'png',
        'A/Source.md': '[[Topic]] [[unique name]] [[Nested/Unique Name]] [[photo.png]] [[Missing]] [[../Topic]]',
        'B/Source.md': '[[Topic]]',
        'Near/Sub/Shared.md': 'near but deeper',
        'Far/Shared.md': 'far but shorter',
        'Near/Source.md': '[[Shared]]',
    } });
    try {
        await harness.waitForMetadata();
        const metadataCache = harness.app.metadataCache;
        assert.equal(metadataCache.getFirstLinkpathDest('Topic', 'A/Source.md').path, 'Topic.md');
        assert.equal(metadataCache.getFirstLinkpathDest('./Topic', 'A/Source.md').path, 'A/Topic.md');
        assert.equal(metadataCache.getFirstLinkpathDest('Shared', 'Near/Source.md').path, 'Near/Sub/Shared.md');
        assert.equal(metadataCache.getFirstLinkpathDest('Shared', 'Source.md').path, 'Far/Shared.md');
        assert.equal(metadataCache.getFirstLinkpathDest('Topic', 'B/Source.md').path, 'Topic.md');
        assert.equal(metadataCache.getFirstLinkpathDest('unique name', 'A/Source.md').path, 'Deep/Nested/Unique Name.md');
        assert.equal(metadataCache.getFirstLinkpathDest('Nested/Unique Name', 'A/Source.md').path, 'Deep/Nested/Unique Name.md');
        assert.equal(metadataCache.getFirstLinkpathDest('photo.png', 'A/Source.md').path, 'Images/Photo.PNG');
        assert.equal(metadataCache.getFirstLinkpathDest('../Topic', 'A/Source.md').path, 'Topic.md');
        assert.equal(metadataCache.getFirstLinkpathDest('Missing', 'A/Source.md'), null);
        assert.deepEqual(plain(metadataCache.resolvedLinks['A/Source.md']), { 'Deep/Nested/Unique Name.md': 2, 'Images/Photo.PNG': 1, 'Topic.md': 2 });
        assert.deepEqual(plain(metadataCache.unresolvedLinks['A/Source.md']), { Missing: 1 });
        assert.equal(metadataCache.fileToLinktext(harness.app.vault.getFileByPath('Deep/Nested/Unique Name.md'), 'A/Source.md'), 'Unique Name');
        assert.equal(metadataCache.fileToLinktext(harness.app.vault.getFileByPath('A/Topic.md'), 'B/Source.md'), 'A/Topic', 'a name two files share is written as a path');
    } finally {
        harness.close();
    }
});

test('a changed note is read again, and plugins hear of it', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'Before [[Old]]', 'New.md': '' } });
    try {
        await harness.waitForMetadata();
        const changes = [];
        harness.app.metadataCache.on('changed', (file, text, cache) => changes.push([file.path, text, cache.links.map((link) => link.link)]));
        await harness.app.vault.modify(harness.app.vault.getFileByPath('Note.md'), 'After [[New]]');
        await waitUntil(() => changes.length === 1);
        assert.deepEqual(plain(changes), [['Note.md', 'After [[New]]', ['New']]]);
        assert.deepEqual(plain(harness.app.metadataCache.resolvedLinks['Note.md']), { 'New.md': 1 });
    } finally {
        harness.close();
    }
});

test('notes a file provider keeps only in the cloud are not downloaded for metadata', async () => {
    const harness = await startRuntime({ files: { 'Local.md': '# Here', 'Cloud.md': '# There' }, isStarting: false });
    try {
        harness.host.notDownloadedPaths.add('Cloud.md');
        await harness.send({ operation: 'runtime.start', vault: { name: 'Test', identifier: 'cloud', configuration: {} }, device: {}, recentFiles: [] });
        harness.app = harness.runtime.app;
        await harness.waitForMetadata();
        assert.ok(harness.app.metadataCache.getCache('Local.md'));
        assert.equal(harness.app.metadataCache.getCache('Cloud.md'), null);
        const cloudReads = harness.host.requests.filter((request) => request.operation === 'vault.read' && request.path === 'Cloud.md');
        assert.ok(cloudReads.every((request) => request.isSkippingCloudFiles === true));
    } finally {
        harness.close();
    }
});

test('resolveSubpath finds headings and blocks', async () => {
    const harness = await startRuntime({ files: { 'Note.md': '# One\ntext\n## Two\nmore ^block\n# Three\n' } });
    try {
        await harness.waitForMetadata();
        const cache = harness.app.metadataCache.getCache('Note.md');
        const heading = harness.obsidian.resolveSubpath(cache, '#One#Two');
        assert.equal(heading.type, 'heading');
        assert.equal(heading.current.heading, 'Two');
        assert.equal(heading.next.heading, 'Three');
        const block = harness.obsidian.resolveSubpath(cache, '#^block');
        assert.equal(block.type, 'block');
        assert.equal(block.start.line, 3);
        assert.equal(harness.obsidian.resolveSubpath(cache, '#Nowhere'), null);
    } finally {
        harness.close();
    }
});

// BUG-RUNTIME-06: an older read that answered late replaced the text a plugin had just written.
test('a note\'s metadata is not replaced by an older read that answers after a plugin\'s write', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'Before [[Old]]', 'Old.md': '', 'New.md': '' } });
    try {
        await harness.waitForMetadata();
        // The next read of the note is answered with the text it found, but only once the
        // test releases it, as a large note's answer can arrive after a later small one.
        let releaseHeldRead = null;
        let isHoldingNextRead = true;
        const answerMessage = harness.host.handle.bind(harness.host);
        harness.host.handle = async (message) => {
            const answer = await answerMessage(message);
            if (message.operation !== 'vault.read' || message.path !== 'Note.md' || !isHoldingNextRead) return answer;
            isHoldingNextRead = false;
            await new Promise((resolve) => { releaseHeldRead = resolve; });
            return answer;
        };
        const changes = [];
        harness.app.metadataCache.on('changed', (file, text, cache) => changes.push(cache.links.map((link) => link.link)));
        // Another app changes the note and Graphite reports it: the cache reads it, and that read is held.
        harness.writeVaultFile('Note.md', 'Changed elsewhere [[Old]]');
        await harness.send({ operation: 'vault.changes', changes: [{ path: 'Note.md', stat: null, isReloadNeeded: true }] });
        await waitUntil(() => releaseHeldRead !== null);
        // A plugin writes the note; its own read of the written text answers at once.
        await harness.app.vault.modify(harness.app.vault.getFileByPath('Note.md'), 'After [[New]]');
        await waitUntil(() => changes.length === 1);
        releaseHeldRead();
        // The held read's answer (the old text) arrives last.
        await waitUntil(() => harness.app.metadataCache.activeReadCount === 0);
        assert.deepEqual(plain(harness.app.metadataCache.getCache('Note.md').links.map((link) => link.link)), ['New']);
        assert.deepEqual(plain(changes), [['New']], 'plugins hear of the written text once, and never of the older text');
        assert.deepEqual(plain(harness.app.metadataCache.resolvedLinks['Note.md']), { 'New.md': 1 });
    } finally {
        harness.close();
    }
});

test('code in a list of a callout, in a quote within a quote and in a quote of a list item ends where it does', async () => {
    const harness = await startRuntime({ files: {
        'Steps.md': '> 1. ```sh\n>    #no [[No]]\n>    ```\n> 2. then #yes [[Yes]]\n',
        'Quotes.md': '> > ```\n> > #no\n> after #yes [[Yes]]\n',
        'Item.md': '- item\n  > ```\n  > #no\n  > ```\n  #yes [[Yes]]\n',
        'Task.md': '- [ ] ```js\n  #no [[No]]\n  ```\n  #yes [[Yes]]\n',
        'Longer.md': '> ````\n> ```\n> > ````\n> #no [[No]]\n> ````\n>#yes [[Yes]]\n',
    } });
    try {
        await harness.app.metadataCache.readWholeVaultNow();
        for (const name of ['Steps', 'Quotes', 'Item', 'Task', 'Longer']) {
            const metadata = plain(harness.app.metadataCache.getCache(name + '.md'));
            assert.deepEqual([metadata.tags.map((entry) => entry.tag), metadata.links.map((entry) => entry.link)], [['#yes'], ['Yes']], name);
        }
    } finally {
        harness.close();
    }
});

test('code inside a callout, a quote or a list item holds no links, tags or items', async () => {
    const harness = await startRuntime({ files: { 'Code.md': [
        '> [!example] Listing #kept',
        '> ```c',
        '> #include <stdio.h> [[NotALink]]',
        '> ```',
        '> After [[Link]]',
        '',
        '- step',
        '    ```sh',
        '    - not an item #nottag',
        '',
        '    echo [[NotALink]]',
        '    ```',
        '- ```sh',
        '  #nottag',
        '  ```',
        '- last #end `#code`',
        '',
        '> ```',
        '> #nottag',
        'Outside the quote #outside',
    ].join('\n') } });
    try {
        await harness.app.metadataCache.readWholeVaultNow();
        const metadata = plain(harness.app.metadataCache.getCache('Code.md'));
        assert.deepEqual(metadata.tags.map((entry) => entry.tag), ['#kept', '#end', '#outside']);
        assert.deepEqual(metadata.links.map((entry) => entry.link), ['Link']);
        assert.deepEqual(metadata.listItems.map((item) => [item.position.start.line, item.position.end.line]), [[6, 11], [12, 14], [15, 15]]);
        assert.deepEqual(metadata.sections.map((section) => section.type), ['callout', 'list', 'blockquote', 'paragraph']);
    } finally {
        harness.close();
    }
});

/// The tags and links of each note, by its name.
async function tagsAndLinks(notes) {
    const harness = await startRuntime({ files: Object.fromEntries(Object.entries(notes).map(([name, lines]) => [name + '.md', lines.join('\n')])) });
    try {
        await harness.app.metadataCache.readWholeVaultNow();
        return Object.fromEntries(Object.keys(notes).map((name) => {
            const metadata = plain(harness.app.metadataCache.getCache(name + '.md'));
            return [name, [...(metadata.tags || []).map((entry) => entry.tag), ...(metadata.links || []).map((entry) => entry.link)].join(' ')];
        }));
    } finally {
        harness.close();
    }
}

test('code marked by four spaces holds no links or tags, in a list, a quote and outside them', async () => {
    const found = await tagsAndLinks({
        outside: ['Text #kept', '', '    #include [[NotALink]]', '', '\t- x #nottag', '', 'After #kept'],
        afterHeading: ['# Listing', '    #nottag'],
        bullet: ['- step', '', '      #nottag [[NotALink]]', '', '  more #kept', '- next #kept'],
        numbered: ['1. step', '', '        #nottag', '', '    more #kept'],
        nested: ['- a', '\t- b #kept', '', '\t\t\t#nottag'],
        item: ['-     #nottag', '- b #kept'],
        callout: ['> [!note] Title', '> - a', '>', '>       #nottag', '>', '>     more #kept'],
        footnote: ['Text[^1]', '', '[^1]: note', '', '    more #kept', '', '        #nottag'],
        folded: ['- a', 'goes on', '', '    more #kept', '', '      #nottag'],
    });
    for (const [name, text] of Object.entries(found)) {
        assert.equal(text, name === 'afterHeading' ? '' : ['outside', 'bullet'].includes(name) ? '#kept #kept' : '#kept', name);
    }
});

test('an indented line that is text keeps its links and tags', async () => {
    const found = await tagsAndLinks({
        paragraph: ['Text', '    goes on #kept'],
        secondParagraph: ['- a', '', '    more #kept'],
        withTab: ['- a', '', '\tmore #kept'],
        tabThenSpaces: ['- a', '', '\t  more #kept'],
        numbered: ['1. a', '', '       more #kept'],
        deepItem: ['- a', '    - b', '        - c', '', '            more #kept'],
        directlyBelow: ['- a', '      more #kept'],
        quote: ['> a', '>', '>\tmore #kept'],
        belowQuote: ['- a', '> quote', '', '    more #kept'],
        notAnItem: ['Text', '      - goes on', '      more #kept'],
        calloutTitle: ['> [!note] Title', '>     more #kept'],
    });
    assert.deepEqual(found, Object.fromEntries(Object.keys(found).map((name) => [name, '#kept'])));
});

test('a list goes on over empty lines, and each item over what is indented to it', async () => {
    const harness = await startRuntime({ files: { 'List.md': [
        '- a',
        '  - b',
        '',
        '  more of a',
        '',
        '  ```',
        '  code',
        '  ```',
        '',
        '- c',
        '',
        '      code',
        '',
        '* another list',
        '',
        '    of one item',
        '',
        'Text',
        '',
        '    code',
        '',
        '    code',
        '',
    ].join('\n') } });
    try {
        await harness.app.metadataCache.readWholeVaultNow();
        const metadata = plain(harness.app.metadataCache.getCache('List.md'));
        assert.deepEqual(metadata.sections.map((section) => [section.type, section.position.start.line, section.position.end.line]),
            [['list', 0, 11], ['list', 13, 15], ['paragraph', 17, 17], ['code', 19, 21]]);
        assert.deepEqual(metadata.listItems.map((item) => [item.parent, item.position.start.line, item.position.end.line]),
            [[-1, 0, 7], [0, 1, 1], [-1, 9, 11], [-13, 13, 15]]);
    } finally {
        harness.close();
    }
});

test('a list followed by thousands of empty lines is read at once', { timeout: 20000 }, async () => {
    const harness = await startRuntime({ files: { 'Empty.md': '- a\n' + '\n'.repeat(200000) + '- b\n' } });
    try {
        await harness.app.metadataCache.readWholeVaultNow();
        assert.equal(harness.app.metadataCache.getCache('Empty.md').listItems.length, 2);
    } finally {
        harness.close();
    }
});
