'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fileSystem = require('node:fs');
const path = require('node:path');
const { startRuntime, settle, plain } = require('../support/runtime-harness');

test('the vault lists files and folders but not hidden ones', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'a', 'Course/Lecture 1.md': 'b', 'Course/Slides/deck.pdf': 'c', '.obsidian/app.json': '{}', '.trash/old.md': 'd' } });
    try {
        const vault = harness.app.vault;
        assert.deepEqual(plain(vault.getFiles().map((file) => file.path).sort()), ['Course/Lecture 1.md', 'Course/Slides/deck.pdf', 'Note.md']);
        assert.deepEqual(plain(vault.getMarkdownFiles().map((file) => file.basename).sort()), ['Lecture 1', 'Note']);
        const lecture = vault.getAbstractFileByPath('Course/Lecture 1.md');
        assert.ok(lecture instanceof harness.obsidian.TFile);
        assert.equal(lecture.extension, 'md');
        assert.equal(lecture.parent.path, 'Course');
        assert.ok(lecture.parent instanceof harness.obsidian.TFolder);
        assert.equal(vault.getRoot().path, '/');
        assert.ok(vault.getRoot().isRoot());
        assert.equal(vault.getAbstractFileByPath('.obsidian/app.json'), null);
        assert.equal(vault.getFolderByPath('Course/Slides').children.length, 1);
    } finally {
        harness.close();
    }
});

test('reading and modifying a note goes through the vault folder', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'first' } });
    try {
        const vault = harness.app.vault;
        const note = vault.getFileByPath('Note.md');
        const modified = [];
        vault.on('modify', (file) => modified.push(file.path));
        assert.equal(await vault.read(note), 'first');
        await vault.modify(note, 'second');
        assert.equal(harness.readVaultFile('Note.md'), 'second');
        assert.deepEqual(modified, ['Note.md']);
        assert.equal(note.stat.size, 6);
    } finally {
        harness.close();
    }
});

test('a write based on a stale read is refused instead of overwriting', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'original' } });
    try {
        const vault = harness.app.vault;
        const note = vault.getFileByPath('Note.md');
        await vault.read(note);
        harness.writeVaultFile('Note.md', 'changed in another app');
        await assert.rejects(vault.modify(note, 'plugin version'), /changed outside this plugin/);
        assert.equal(harness.readVaultFile('Note.md'), 'changed in another app');
        assert.equal(harness.host.notificationsOf('plugin.writeConflict').length, 1);
    } finally {
        harness.close();
    }
});

test('process reads again when the file changed and applies the change to the new text', async () => {
    const harness = await startRuntime({ files: { 'Log.md': 'one\n' } });
    try {
        const vault = harness.app.vault;
        const log = vault.getFileByPath('Log.md');
        let calls = 0;
        const result = await vault.process(log, (text) => {
            calls += 1;
            if (calls === 1) harness.writeVaultFile('Log.md', 'one\ntwo\n');
            return text + 'three\n';
        });
        assert.equal(result, 'one\ntwo\nthree\n');
        assert.equal(harness.readVaultFile('Log.md'), 'one\ntwo\nthree\n');
        assert.equal(harness.host.notificationsOf('plugin.writeConflict').length, 0);
    } finally {
        harness.close();
    }
});

test('process calls made at the same time each apply, one after another, as in Obsidian', async () => {
    const harness = await startRuntime({ files: { 'Log.md': '' } });
    try {
        const vault = harness.app.vault;
        const log = vault.getFileByPath('Log.md');
        const letters = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
        await Promise.all(letters.map((letter) => vault.process(log, (text) => text + letter + '\n')));
        assert.equal(harness.readVaultFile('Log.md'), letters.map((letter) => letter + '\n').join(''));
        assert.equal(harness.host.notificationsOf('plugin.writeConflict').length, 0);
    } finally {
        harness.close();
    }
});

test('property types a plugin sets without waiting are all written to types.json together', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'a', '.obsidian/types.json': '{\n  "types": {\n    "tags": "tags"\n  }\n}' } });
    try {
        const typeManager = harness.app.metadataTypeManager;
        const names = ['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'];
        // As Tasks does at load: each call starts before the one before it has finished.
        const saves = names.map((name) => typeManager.setType(name, 'checkbox'));
        assert.equal(typeManager.getAssignedType('tenth'), 'checkbox', 'the type is known at once, as in Obsidian');
        await Promise.all(saves);
        const expectedTypes = { tags: 'tags' };
        for (const name of names) expectedTypes[name] = 'checkbox';
        assert.equal(harness.readVaultFile('.obsidian/types.json'), JSON.stringify({ types: expectedTypes }, null, 2));
        assert.equal(harness.host.notificationsOf('plugin.writeConflict').length, 0);
        assert.equal(harness.host.notificationsOf('plugin.failure').length, 0);
    } finally {
        harness.close();
    }
});

test('a property type given in Graphite or another app while plugins run is the one they read', async () => {
    const harness = await startRuntime({ files: { 'Note.md': '---\ndue: 2026-01-01\n---\n', '.obsidian/types.json': '{"types": {"due": "text"}}' } });
    try {
        const typeManager = harness.app.metadataTypeManager;
        assert.equal(typeManager.getAssignedType('due'), 'text');
        harness.writeVaultFile('.obsidian/types.json', '{"types": {"due": "date"}}');
        await harness.send({ operation: 'vault.changes', changes: [{ path: '.obsidian/types.json', isReloadNeeded: true }] });
        assert.equal(typeManager.getAssignedType('due'), 'date');
        assert.equal(typeManager.getPropertyInfo('due').type, 'date');
        // A type a plugin gives as the report comes is kept with the file's.
        harness.writeVaultFile('.obsidian/types.json', '{"types": {"due": "datetime"}}');
        const save = typeManager.setType('stage', 'text');
        await harness.send({ operation: 'vault.changes', changes: [{ path: '.obsidian/types.json', isReloadNeeded: true }] });
        await save;
        assert.deepEqual({ ...typeManager.types }, { due: 'datetime', stage: 'text' });
    } finally {
        harness.close();
    }
});

test('create, rename, copy and delete keep the tree and its events in step', async () => {
    const harness = await startRuntime({ files: { 'Existing.md': 'x' } });
    try {
        const vault = harness.app.vault;
        const events = [];
        for (const name of ['create', 'rename', 'delete']) vault.on(name, (file, oldPath) => events.push(name + ':' + file.path + (oldPath ? '<' + oldPath : '')));
        const created = await vault.create('Folder/New note.md', 'hello');
        assert.equal(created.path, 'Folder/New note.md');
        assert.equal(harness.readVaultFile('Folder/New note.md'), 'hello');
        await assert.rejects(vault.create('Existing.md', 'again'), /File already exists/);
        await vault.rename(created, 'Folder/Renamed.md');
        assert.ok(harness.vaultFileExists('Folder/Renamed.md'));
        assert.equal(created.path, 'Folder/Renamed.md');
        assert.equal(created.basename, 'Renamed');
        const copy = await vault.copy(created, 'Copy.md');
        assert.equal(copy.path, 'Copy.md');
        await vault.delete(copy);
        assert.equal(harness.vaultFileExists('Copy.md'), false);
        assert.deepEqual(events, [
            'create:Folder', 'create:Folder/New note.md', 'rename:Folder/Renamed.md<Folder/New note.md', 'create:Copy.md', 'delete:Copy.md',
        ]);
    } finally {
        harness.close();
    }
});

test('renaming a folder renames everything inside it', async () => {
    const harness = await startRuntime({ files: { 'A/one.md': '1', 'A/B/two.md': '2' } });
    try {
        const vault = harness.app.vault;
        const renamed = [];
        vault.on('rename', (file, oldPath) => renamed.push(oldPath + '>' + file.path));
        await vault.rename(vault.getFolderByPath('A'), 'C');
        assert.ok(vault.getFileByPath('C/B/two.md'));
        assert.equal(vault.getFileByPath('A/one.md'), null);
        assert.deepEqual(renamed.sort(), ['A/B/two.md>C/B/two.md', 'A/B>C/B', 'A/one.md>C/one.md', 'A>C']);
    } finally {
        harness.close();
    }
});

test('the adapter reaches hidden files and binary data', async () => {
    const harness = await startRuntime({ files: { '.obsidian/plugins/example/data.json': '{"count":1}' } });
    try {
        const adapter = harness.app.vault.adapter;
        assert.equal(await adapter.exists('.obsidian/plugins/example/data.json'), true);
        assert.equal(await adapter.exists('.obsidian/plugins/example/missing.json'), false);
        assert.deepEqual(plain(await adapter.list('.obsidian/plugins')), { files: [], folders: ['.obsidian/plugins/example'] });
        const bytes = new Uint8Array([0, 1, 2, 250]);
        await adapter.writeBinary('Images/raw.bin', bytes.buffer);
        const readBack = new Uint8Array(await adapter.readBinary('Images/raw.bin'));
        assert.deepEqual(Array.from(readBack), [0, 1, 2, 250]);
        assert.ok(harness.app.vault.getFileByPath('Images/raw.bin'), 'a visible file written through the adapter joins the tree');
        const stat = await adapter.stat('Images');
        assert.equal(stat.type, 'folder');
    } finally {
        harness.close();
    }
});

test('appendBinary sends only the bytes added, so a file larger than one write is written in pieces', async () => {
    const harness = await startRuntime({ files: { 'Media/clip.bin': Buffer.from([1, 2]) } });
    try {
        const operations = [];
        const handle = harness.host.handle.bind(harness.host);
        harness.host.handle = (message) => { operations.push(message.operation); return handle(message); };
        const adapter = harness.app.vault.adapter;
        await adapter.readBinary('Media/clip.bin');
        await adapter.appendBinary('Media/clip.bin', new Uint8Array([3, 4]).buffer);
        await adapter.appendBinary('Media/new.bin', new Uint8Array([9]).buffer);
        const file = harness.app.vault.getFileByPath('Media/clip.bin');
        await harness.app.vault.appendBinary(file, new Uint8Array([5]).buffer);
        assert.deepEqual(Array.from(fileSystem.readFileSync(path.join(harness.vaultFolder, 'Media/clip.bin'))), [1, 2, 3, 4, 5]);
        assert.deepEqual(Array.from(fileSystem.readFileSync(path.join(harness.vaultFolder, 'Media/new.bin'))), [9], 'a missing file is made');
        assert.ok(harness.app.vault.getFileByPath('Media/new.bin'), 'and joins the tree');
        assert.deepEqual(operations.filter((operation) => operation !== 'vault.stat'), ['vault.read', 'vault.append', 'vault.append', 'vault.append'],
            'nothing read back');
        // The revision read before the appends is forgotten: a later write replaces the grown file.
        await adapter.writeBinary('Media/clip.bin', new Uint8Array([7]).buffer);
        assert.deepEqual(Array.from(fileSystem.readFileSync(path.join(harness.vaultFolder, 'Media/clip.bin'))), [7]);
    } finally {
        harness.close();
    }
});

test('a note that starts with a byte order mark keeps it when a plugin rewrites it', async () => {
    const harness = await startRuntime({ files: { 'Marked.md': Buffer.concat([Buffer.from([0xEF, 0xBB, 0xBF]), Buffer.from('text')]) } });
    try {
        const vault = harness.app.vault;
        const note = vault.getFileByPath('Marked.md');
        assert.equal(await vault.read(note), 'text');
        await vault.modify(note, 'new text');
        const bytes = require('node:fs').readFileSync(require('node:path').join(harness.vaultFolder, 'Marked.md'));
        assert.deepEqual(Array.from(bytes.subarray(0, 3)), [0xEF, 0xBB, 0xBF]);
        assert.equal(bytes.subarray(3).toString('utf8'), 'new text');
    } finally {
        harness.close();
    }
});

test('changes Graphite reports reach the tree as Obsidian events', async () => {
    const harness = await startRuntime({ files: { 'Kept.md': 'a', 'Gone.md': 'b' } });
    try {
        const vault = harness.app.vault;
        const events = [];
        for (const name of ['create', 'modify', 'delete', 'rename']) vault.on(name, (file) => events.push(name + ':' + file.path));
        harness.writeVaultFile('Kept.md', 'edited elsewhere');
        harness.writeVaultFile('Arrived/New.md', 'synced');
        require('node:fs').rmSync(require('node:path').join(harness.vaultFolder, 'Gone.md'));
        await harness.send({ operation: 'vault.changes', changes: [{ path: 'Kept.md', stat: null, isReloadNeeded: true }, { path: 'Arrived', stat: null, isReloadNeeded: true }, { path: 'Gone.md', stat: null }] });
        assert.deepEqual(events, ['modify:Kept.md', 'create:Arrived', 'create:Arrived/New.md', 'delete:Gone.md']);
        await harness.send({ operation: 'vault.changes', moves: [{ path: 'Kept.md', destinationPath: 'Moved.md' }] });
        assert.ok(vault.getFileByPath('Moved.md'));
        assert.equal(events.at(-1), 'rename:Moved.md');
    } finally {
        harness.close();
    }
});

test('paths outside the vault are refused', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        await assert.rejects(harness.app.vault.adapter.read('../outside.txt'), /outside the selected vault|does not exist/);
    } finally {
        harness.close();
    }
});

test('file manager writes frontmatter and generates links with the vault settings', async () => {
    const harness = await startRuntime({ files: { 'Folder/Note.md': '---\ntitle: Old\n---\nBody\n', 'Other.md': 'x' }, configuration: { useMarkdownLinks: false } });
    try {
        const app = harness.app;
        const note = app.vault.getFileByPath('Folder/Note.md');
        await app.fileManager.processFrontMatter(note, (frontmatter) => { frontmatter.title = 'New'; frontmatter.tags = ['a']; });
        assert.equal(harness.readVaultFile('Folder/Note.md'), '---\ntitle: New\ntags:\n  - a\n---\nBody\n');
        await app.fileManager.processFrontMatter(note, () => {});
        assert.equal(harness.readVaultFile('Folder/Note.md'), '---\ntitle: New\ntags:\n  - a\n---\nBody\n');
        await harness.waitForMetadata();
        assert.equal(app.fileManager.generateMarkdownLink(app.vault.getFileByPath('Other.md'), 'Folder/Note.md'), '[[Other]]');
        app.vault.configuration.useMarkdownLinks = true;
        assert.equal(app.fileManager.generateMarkdownLink(app.vault.getFileByPath('Other.md'), 'Folder/Note.md', '#Part', 'Label'), '[Label](Other.md#Part)');
        app.vault.configuration.attachmentFolderPath = './attachments';
        assert.equal(await app.fileManager.getAvailablePathForAttachment('image.png', 'Folder/Note.md'), 'Folder/attachments/image.png');
        await settle();
    } finally {
        harness.close();
    }
});

test('text appended to a file that is not there yet makes the file, and appends made together all stay', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const adapter = harness.app.vault.adapter;
        await Promise.all([adapter.append('Log.md', 'first\n'), adapter.append('Log.md', 'second\n')]);
        assert.equal(harness.readVaultFile('Log.md'), 'first\nsecond\n');
        assert.ok(harness.app.vault.getFileByPath('Log.md'));
        await assert.rejects(adapter.process('Missing.md', (text) => text + 'x'), /does not exist/);
    } finally {
        harness.close();
    }
});

test('a plugin\'s request to delete a file asks first, and keeps the file when declined', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'text\n', 'Other.md': 'text\n' }, configuration: { trashOption: 'local' } });
    try {
        const { app } = harness;
        const buttonNamed = (title) => Array.from(harness.window.document.querySelectorAll('.modal button')).find((button) => button.textContent === title);
        const declined = app.fileManager.promptForDeletion(app.vault.getFileByPath('Note.md'));
        await settle();
        assert.ok(harness.vaultFileExists('Note.md'), 'nothing goes before the answer');
        assert.match(harness.window.document.querySelector('.modal').textContent, /Delete “Note\.md”\?.*\.trash folder/);
        buttonNamed('Cancel').click();
        assert.equal(await declined, false);
        assert.ok(harness.vaultFileExists('Note.md'));

        const confirmed = app.fileManager.promptForDeletion(app.vault.getFileByPath('Note.md'));
        await settle();
        buttonNamed('Delete').click();
        assert.equal(await confirmed, true);
        assert.equal(harness.vaultFileExists('Note.md'), false);
        const removal = harness.host.requests.filter((request) => request.operation === 'vault.remove').at(-1);
        assert.equal(removal.method, 'vaultSetting', 'the file goes where the vault\'s Deleted Files setting says');
        assert.ok(harness.vaultFileExists('.trash/Note.md'));

        // Swiping the panel away, as on iPad and iPhone, is a no.
        const swipedAway = app.fileManager.promptForDeletion(app.vault.getFileByPath('Other.md'));
        await settle();
        await harness.send({ operation: 'surface.closed' });
        assert.equal(await swipedAway, false);
        assert.ok(harness.vaultFileExists('Other.md'));

        app.vault.configuration.promptDelete = false;
        assert.equal(await app.fileManager.promptForDeletion(app.vault.getFileByPath('Other.md')), true);
        assert.equal(harness.vaultFileExists('Other.md'), false);
    } finally {
        harness.close();
    }
});

// The Mac names its screenshots with a narrow no-break space before “PM”. `normalizePath` turns
// it into an ordinary space, as Obsidian's does, so the file has to be found under both.
const screenshotName = 'Screenshot 2026-12-22 at 3.14.00\u202FPM';
const plainScreenshotName = 'Screenshot 2026-12-22 at 3.14.00 PM';

test('a file or folder with a no-break space in its name is found, read and changed under its own name', async () => {
    const harness = await startRuntime({ files: { ['Shots/' + screenshotName + '.md']: 'words', 'Week\u00A01/Monday.md': 'one', 'Links.md': '[[' + screenshotName + ']]' } });
    try {
        const { vault, metadataCache } = harness.app;
        const path = 'Shots/' + screenshotName + '.md';
        const file = vault.getFileByPath(path);
        assert.equal(file.path, path);
        assert.equal(vault.getFileByPath('Shots/' + plainScreenshotName + '.md'), file, 'the normalized name finds the same file');
        assert.equal(await vault.read(file), 'words');
        assert.equal(await vault.adapter.read(harness.obsidian.normalizePath(path)), 'words');
        await vault.process(file, (text) => text + ' more');
        assert.equal(harness.readVaultFile(path), 'words more');

        await vault.create(harness.obsidian.normalizePath('Week\u00A01/Tuesday.md'), 'two');
        assert.equal(harness.readVaultFile('Week\u00A01/Tuesday.md'), 'two', 'a new note goes into the folder that is there');
        assert.equal(harness.vaultFileExists('Week 1'), false, 'no second folder is made');

        await harness.waitForMetadata();
        assert.deepEqual(plain(metadataCache.resolvedLinks['Links.md']), { [path]: 1 });
    } finally {
        harness.close();
    }
});

test('a file with a no-break space in its name follows Graphite\'s changes and can be given the plain name', async () => {
    const path = screenshotName + '.md';
    const harness = await startRuntime({ files: { [path]: 'words' } });
    try {
        const { vault, workspace } = harness.app;
        const paths = () => plain(vault.getFiles().map((file) => file.path));
        await harness.send({ operation: 'vault.changes', changes: [{ path, stat: null, isReloadNeeded: true }] });
        workspace.setActiveDocument({ path, mode: 'source', editorSnapshot: harness.host.openNote(path, 0) });
        assert.deepEqual(paths(), [path], 'neither adds the file a second time');
        assert.equal(workspace.getActiveFile(), vault.getFileByPath(path));
        assert.ok(workspace.activeEditor, 'the open note has its editor');

        await vault.rename(vault.getFileByPath(path), plainScreenshotName + '.md');
        assert.deepEqual(paths(), [plainScreenshotName + '.md']);
        assert.equal(harness.readVaultFile(plainScreenshotName + '.md'), 'words');
        await harness.send({ operation: 'vault.changes', changes: [{ path: plainScreenshotName + '.md', stat: null }] });
        assert.deepEqual(paths(), []);
    } finally {
        harness.close();
    }
});

// Two names that differ only in the kind of space are two files, as when a second “Week 1” was made beside the first.
const noBreakFolder = 'Week\u00A01';

test('a file or folder whose name differs from another only in a no-break space is never taken for it', async () => {
    const harness = await startRuntime({ files: {
        [noBreakFolder + '/Monday.md']: 'no-break Monday', 'Week 1/Monday.md': 'plain Monday', 'Week 1/Friday.md': 'plain Friday', 'Week 1/Sunday.md': 'plain Sunday',
    } });
    try {
        const { vault } = harness.app;
        for (const [path, words] of [[noBreakFolder + '/Monday.md', 'no-break Monday'], ['Week 1/Monday.md', 'plain Monday']]) {
            assert.equal(vault.getFileByPath(path).path, path);
            assert.equal(await vault.adapter.read(path), words);
        }
        assert.equal(vault.getFileByPath(noBreakFolder + '/Friday.md'), null, 'that folder has no such note');
        await vault.create(noBreakFolder + '/Tuesday.md', 'two');
        assert.equal(harness.vaultFileExists(noBreakFolder + '/Tuesday.md'), true);
        assert.equal(harness.vaultFileExists('Week 1/Tuesday.md'), false);
        await vault.adapter.write(noBreakFolder + '/Friday.md', 'no-break Friday');
        assert.equal(harness.readVaultFile('Week 1/Friday.md'), 'plain Friday', 'the note of the other folder is not written over');
        assert.equal(harness.readVaultFile(noBreakFolder + '/Friday.md'), 'no-break Friday');
        await vault.rename(vault.getFileByPath(noBreakFolder + '/Tuesday.md'), noBreakFolder + '/Wednesday.md');
        assert.equal(harness.vaultFileExists(noBreakFolder + '/Wednesday.md'), true, 'a note renamed stays in its folder');

        // A note that is gone is not the other one: what a plugin still writes to it does not go there.
        const goneFile = vault.getFileByPath('Week 1/Monday.md');
        await harness.send({ operation: 'vault.changes', changes: [{ path: goneFile.path, stat: null }] });
        await assert.rejects(vault.modify(goneFile, 'late words'));
        await assert.rejects(vault.process(goneFile, () => 'late words'));
        assert.equal(harness.readVaultFile(noBreakFolder + '/Monday.md'), 'no-break Monday');
    } finally {
        harness.close();
    }
});

test('what Graphite names is that very file, not another whose name has other spaces', async () => {
    const [plainPath, noBreakPath] = ['My note.md', 'My\u00A0note.md'];
    const harness = await startRuntime({ files: { [noBreakPath]: 'no-break' } });
    try {
        const { vault, workspace } = harness.app;
        const heard = [];
        vault.on('rename', (file, oldPath) => heard.push([oldPath, file.path]));
        // Renamed in Graphite to the plain name: the same file, which plugins hear was renamed.
        fileSystem.renameSync(path.join(harness.vaultFolder, noBreakPath), path.join(harness.vaultFolder, plainPath));
        await harness.send({ operation: 'vault.changes', moves: [{ path: noBreakPath, destinationPath: plainPath }], changes: [] });
        assert.deepEqual(plain(heard), [[noBreakPath, plainPath]]);

        // A new note that is open before its creation was reported.
        fileSystem.writeFileSync(path.join(harness.vaultFolder, noBreakPath), 'new');
        workspace.setActiveDocument({ path: noBreakPath, mode: 'source', editorSnapshot: harness.host.openNote(noBreakPath, 0) });
        assert.equal(workspace.getActiveFile().path, noBreakPath);
        assert.equal(workspace.activeEditor.editor.getValue(), 'new');
    } finally {
        harness.close();
    }
});

test('a hidden folder with a no-break space, such as a plugin\'s own, is reached under its name', async () => {
    const harness = await startRuntime({ files: { '.obsidian/plugins/my\u00A0copy/data.json': '{"kept":true}' } });
    try {
        const { adapter } = harness.app.vault;
        const [folder] = (await adapter.list('.obsidian/plugins')).folders.filter((name) => name.includes('copy'));
        assert.equal(await adapter.read(folder + '/data.json'), '{"kept":true}');
        const plugin = new harness.obsidian.Plugin(harness.app, { id: 'my-copy', dir: folder });
        assert.deepEqual(plain(await plugin.loadData()), { kept: true });
        await plugin.saveData({ kept: false });
        assert.equal(JSON.parse(harness.readVaultFile(folder + '/data.json')).kept, false);
        assert.equal(harness.vaultFileExists('.obsidian/plugins/my copy'), false);
    } finally {
        harness.close();
    }
});
