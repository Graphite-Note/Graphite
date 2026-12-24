// `Vault.process` and `FileManager.processFrontMatter`: how many times a changed file is read
// again, what is written, and how a note's line endings and dates come back.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRuntime } = require('../support/runtime-harness');

function writesTo(harness, vaultPath) {
    return harness.host.requests.filter((message) => message.operation === 'vault.write' && message.path === vaultPath);
}

test('process reads again up to three times, applies the transform to the latest text, and writes on the third', async () => {
    const harness = await startRuntime({ files: { 'Log.md': 'one\n' } });
    try {
        const vault = harness.app.vault;
        const log = vault.getFileByPath('Log.md');
        const textsTransformed = [];
        const result = await vault.process(log, (text) => {
            textsTransformed.push(text);
            // Another app changes the note after each of the first two reads.
            if (textsTransformed.length === 1) harness.writeVaultFile('Log.md', 'one\ntwo\n');
            if (textsTransformed.length === 2) harness.writeVaultFile('Log.md', 'one\ntwo\nthree\n');
            return text + 'plugin\n';
        });
        assert.deepEqual(textsTransformed, ['one\n', 'one\ntwo\n', 'one\ntwo\nthree\n'], 'each attempt transforms the text just read');
        assert.equal(result, 'one\ntwo\nthree\nplugin\n');
        assert.equal(harness.readVaultFile('Log.md'), 'one\ntwo\nthree\nplugin\n');
        assert.equal(harness.host.notificationsOf('plugin.writeConflict').length, 0, 'the retried conflicts are not reported');
        assert.equal(writesTo(harness, 'Log.md').length, 3, 'two refused writes and the one that stayed');
    } finally {
        harness.close();
    }
});

test('process gives up after three reads and reports the conflict only for the last attempt', async () => {
    const harness = await startRuntime({ files: { 'Log.md': 'start\n' } });
    try {
        const vault = harness.app.vault;
        const log = vault.getFileByPath('Log.md');
        let attempts = 0;
        await assert.rejects(vault.process(log, (text) => {
            attempts += 1;
            harness.writeVaultFile('Log.md', 'changed ' + attempts + '\n');
            return text + 'plugin\n';
        }), /changed outside this plugin/);
        assert.equal(attempts, 3);
        assert.equal(harness.readVaultFile('Log.md'), 'changed 3\n', 'the plugin\'s text never overwrote the other app\'s');
        const conflicts = harness.host.notificationsOf('plugin.writeConflict');
        assert.equal(conflicts.length, 1, 'only the last attempt is reported');
        assert.equal(conflicts[0].path, 'Log.md');
    } finally {
        harness.close();
    }
});

test('process writes nothing when the transform returns the text it was given', async () => {
    const harness = await startRuntime({ files: { 'Log.md': 'same\n' } });
    try {
        const vault = harness.app.vault;
        const log = vault.getFileByPath('Log.md');
        assert.equal(await vault.process(log, (text) => text), 'same\n');
        assert.equal(writesTo(harness, 'Log.md').length, 0);
    } finally {
        harness.close();
    }
});

test('processFrontMatter writes nothing for an unchanged object', async () => {
    const harness = await startRuntime({ files: { 'Note.md': '---\ntitle: A\n---\nBody\n' } });
    try {
        const note = harness.app.vault.getFileByPath('Note.md');
        await harness.app.fileManager.processFrontMatter(note, (frontmatter) => { frontmatter.title = 'A'; });
        assert.equal(writesTo(harness, 'Note.md').length, 0);
        assert.equal(harness.readVaultFile('Note.md'), '---\ntitle: A\n---\nBody\n');
    } finally {
        harness.close();
    }
});

test('processFrontMatter keeps the note\'s CRLF line endings, reads a date as text and writes it back as it was', async () => {
    const harness = await startRuntime({ files: { 'Note.md': '---\r\ndate: 2024-05-01\r\ntags:\r\n  - a\r\n---\r\nBody\r\n' } });
    try {
        const note = harness.app.vault.getFileByPath('Note.md');
        await harness.app.fileManager.processFrontMatter(note, (frontmatter) => {
            assert.equal(frontmatter.date, '2024-05-01', 'the core schema reads a date as text, not as a Date');
            frontmatter.status = 'done';
        });
        assert.equal(harness.readVaultFile('Note.md'), "---\r\ndate: 2024-05-01\r\ntags:\r\n  - a\r\nstatus: done\r\n---\r\nBody\r\n");
    } finally {
        harness.close();
    }
});

test('processFrontMatter dumps long values on one line and adds frontmatter to a note without any', async () => {
    const harness = await startRuntime({ files: { 'Plain.md': 'Body\n', 'Long.md': '---\ntitle: A\n---\nBody\n' } });
    try {
        const longValue = 'word '.repeat(40).trim();
        const long = harness.app.vault.getFileByPath('Long.md');
        await harness.app.fileManager.processFrontMatter(long, (frontmatter) => { frontmatter.summary = longValue; });
        assert.equal(harness.readVaultFile('Long.md'), '---\ntitle: A\nsummary: ' + longValue + '\n---\nBody\n', 'no line wrapping');

        const plain = harness.app.vault.getFileByPath('Plain.md');
        await harness.app.fileManager.processFrontMatter(plain, (frontmatter) => { frontmatter.status = 'new'; });
        assert.equal(harness.readVaultFile('Plain.md'), '---\nstatus: new\n---\nBody\n');
    } finally {
        harness.close();
    }
});

test('processFrontMatter leaves the properties a plugin did not change as Obsidian leaves them', async () => {
    const properties = 'due: 2026-12-01\nstatus:\nanswer: yes\nlink: "[[Notes, second]]"\nword: "null"\nitems:\n  -\n  - one\n';
    const harness = await startRuntime({ files: { 'Note.md': '---\n' + properties + '---\nBody\n' } });
    try {
        const note = harness.app.vault.getFileByPath('Note.md');
        await harness.app.fileManager.processFrontMatter(note, (frontmatter) => { frontmatter.done = true; });
        assert.equal(harness.readVaultFile('Note.md'), '---\n' + properties + 'done: true\n---\nBody\n');
    } finally {
        harness.close();
    }
});

test('processFrontMatter writes dates and moments, one list twice, and leaves out what was set to undefined', async () => {
    const harness = await startRuntime({ files: { 'Note.md': '---\nold: 1\n---\n' } });
    try {
        const note = harness.app.vault.getFileByPath('Note.md');
        await harness.app.fileManager.processFrontMatter(note, (frontmatter) => {
            const people = ['Ada'];
            Object.assign(frontmatter, { old: undefined, made: new harness.window.Date(0), due: harness.window.moment.utc('2026-12-01'), authors: people, readers: people });
        });
        assert.equal(harness.readVaultFile('Note.md'),
            '---\nmade: 1970-01-01T00:00:00.000Z\ndue: 2026-12-01T00:00:00.000Z\nauthors:\n  - Ada\nreaders:\n  - Ada\n---\n');
    } finally {
        harness.close();
    }
});

/// `changes`, each: the properties before, what the plugin does to them, and the note after it.
async function assertPropertyChanges(changes) {
    const harness = await startRuntime({ files: Object.fromEntries(changes.map(([before], position) => ['Note ' + position + '.md', before])) });
    try {
        for (const [position, [, transform, after]] of changes.entries()) {
            const name = 'Note ' + position + '.md';
            await harness.app.fileManager.processFrontMatter(harness.app.vault.getFileByPath(name), transform);
            assert.equal(harness.readVaultFile(name), after);
        }
    } finally {
        harness.close();
    }
}

test('processFrontMatter writes anew only the lines of what a plugin changed', async () => {
    const above = '# About the book\ntitle: "Dune" # working title\nphone: 0262033844\nversion: 1.10\ngenres: [a, b]\n\nauthors:\n- Ada\n# later\n- Bob\n';
    await assertPropertyChanges([
        ['---\n' + above + 'status: open # mine\nnote: |\n  # text\n  more\n# end\n---\nBody\n',
            (frontmatter) => { frontmatter.status = 'done'; frontmatter.note = 'short'; frontmatter.rating = 5; },
            '---\n' + above + 'status: done # mine\nnote: short\nrating: 5\n# end\n---\nBody\n'],
        ['---\r\na: 1.10\r\nb: # list\r\n  - x\r\n  # below\r\nc: 0123\r\n---\r\nBody\n',
            (frontmatter) => { frontmatter.b.push('y'); delete frontmatter.a; },
            '---\r\nb: # list\r\n  - x\r\n  - y\r\n  # below\r\nc: 0123\r\n---\r\nBody\n'],
        // Renamed in its place, as a plugin does by writing every key again, and sorted.
        ['---\none: 01\n# two\ntwo: 02\nthree: 03\n---\n',
            (frontmatter) => { for (const [key, value] of Object.entries(frontmatter)) { delete frontmatter[key]; frontmatter[key === 'two' ? 'second' : key] = value; } },
            '---\none: 01\nsecond: 2\n# two\nthree: 03\n---\n'],
        ['---\nb: 01\n# a\na: 02\n---\n',
            (frontmatter) => { const { b: moved } = frontmatter; delete frontmatter.b; frontmatter.b = moved; },
            '---\n# a\na: 02\nb: 01\n---\n'],
    ]);
});

test('processFrontMatter writes all properties anew where their lines cannot be told apart', async () => {
    await assertPropertyChanges([
        ['---\n{a: 1, b: x}\n---\n', (frontmatter) => { frontmatter.b = 'y'; }, '---\na: 1\nb: y\n---\n'],
        ['---\nbase: &list\n  - x\nother: *list\n---\n', (frontmatter) => { delete frontmatter.base; }, '---\nother:\n  - x\n---\n'],
        ['---\nbase: &list\n  - x\nother: *list # kept\n---\n', (frontmatter) => { frontmatter.done = true; }, '---\nbase: &list\n  - x\nother: *list # kept\ndone: true\n---\n'],
    ]);
});

test('processFrontMatter fills an empty block, takes away one without properties, and follows the line endings of the block', async () => {
    await assertPropertyChanges([
        ['---\n---\nBody', (frontmatter) => { frontmatter.status = 'new'; }, '---\nstatus: new\n---\nBody'],
        ['---\nstatus: new\n---\nBody', (frontmatter) => { delete frontmatter.status; }, 'Body'],
        ['---\n# mine\nstatus: new\n---\nBody', (frontmatter) => { delete frontmatter.status; }, '---\n# mine\n---\nBody'],
        ['---\na: 1\n---\nPasted\r\ntext\n', (frontmatter) => { frontmatter.b = 2; }, '---\na: 1\nb: 2\n---\nPasted\r\ntext\n'],
    ]);
});

test('processFrontMatter keeps the text of a note that begins between two rules', async () => {
    const markDone = (frontmatter) => { frontmatter.status = 'done'; };
    const above = '---\nstatus: done\n---\n';
    const notes = ['---\n# First thoughts\nMore of them.\n---\nBody\n', '---\n- one\n- two\n---\nBody\n'];
    await assertPropertyChanges(notes.map((note) => [note, markDone, above + note]));
});
