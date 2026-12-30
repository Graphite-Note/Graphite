/**
 * File: overdue-note-reads.test.js
 * --------------------------------
 * Layer: Tests
 * Description: Reads of notes that a file provider answers late or never do not hold up the reading of the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

// A read that waits for a file provider can take minutes or never end. After a time limit the others go on without it, only
// so many of them wait at once, and an answer that comes after all is still taken.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRuntime, settle } = require('../support/runtime-harness');

const overdueReadsThatEndThePass = 8;
const overdueReadsThatHoldEveryRead = 16;
const concurrentNoteReads = 4;
const overdueReadMilliseconds = 40;

const noteNames = (count) => Array.from({ length: count }, (_, position) => 'Note ' + position + '.md');

/// The runtime on `count` notes, where the reads of `stuck` wait until the test answers or refuses them.
async function startWithStuckReads(count, stuck) {
    const files = {};
    for (const name of noteNames(count)) files[name] = '# ' + name + '\n[[Note 0]]\n';
    const harness = await startRuntime({ files });
    const cache = harness.app.metadataCache;
    cache.overdueReadMilliseconds = overdueReadMilliseconds;
    const reads = { stuck: new Set(stuck), waiting: [], asked: [] };
    const answerMessage = harness.host.handle.bind(harness.host);
    harness.host.handle = (message) => {
        if (message.operation !== 'vault.read') return answerMessage(message);
        reads.asked.push(message.path);
        if (!reads.stuck.has(message.path)) return answerMessage(message);
        return new Promise((resolve, reject) => reads.waiting.push({ path: message.path, resolve, reject }));
    };
    const heard = [];
    for (const name of ['changed', 'resolve']) cache.on(name, (file) => heard.push(name + ' ' + file.path));
    cache.on('resolved', () => heard.push('resolved'));
    const note = (name) => harness.app.vault.getFileByPath(name);
    const answer = (path, text) => {
        const read = reads.waiting.splice(reads.waiting.findIndex((waiting) => waiting.path === path), 1)[0];
        read.resolve({ text, stat: harness.host.stat(harness.host.location(path)) });
    };
    /// A newer version of a note arrives, as from another device, and the app reports it with its new size and date.
    const replace = async (path, text) => {
        harness.writeVaultFile(path, text);
        await harness.send({ operation: 'vault.changes', changes: [{ path, stat: harness.host.stat(harness.host.location(path)) }] });
    };
    return { harness, cache, reads, heard, note, answer, replace };
}

async function until(description, isTrue) {
    for (let attempt = 0; attempt < 400; attempt += 1) {
        if (isTrue()) return;
        await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.fail('waited in vain until ' + description);
}

for (const stuckCount of [1, 2, 4]) {
    test(stuckCount + ' reads that never answer do not keep the pass from ending', async () => {
        const { harness, cache, heard } = await startWithStuckReads(40, noteNames(stuckCount));
        try {
            await harness.waitForMetadata();
            assert.equal(cache.metadataByPath.size, 40 - stuckCount, 'every other note is read');
            assert.ok(heard.includes('resolved'), 'before this a plugin that waits for `resolved` waited without end');
            assert.equal(cache.activeReadCount, 0, 'every slot is free again');
            assert.equal(cache.overdueReadCount, stuckCount);
        } finally {
            harness.close();
        }
    });
}

test('four asked-for reads that never answer do not keep another note from being read', async () => {
    const { harness, cache, note } = await startWithStuckReads(6, noteNames(4));
    try {
        for (const name of noteNames(4)) cache.getFileCache(note(name));
        cache.getFileCache(note('Note 5.md'));
        await until('the fifth note is read', () => cache.metadataByPath.has('Note 5.md'));
    } finally {
        harness.close();
    }
});

test('with eight reads overdue the pass ends, and a note it left out is read when a plugin asks for it', async () => {
    const { harness, cache, reads, note } = await startWithStuckReads(40, noteNames(20));
    try {
        await harness.waitForMetadata();
        await until('its last reads are overdue too', () => cache.activeReadCount === 0);
        assert.ok(cache.overdueReadCount >= overdueReadsThatEndThePass && cache.overdueReadCount <= overdueReadsThatEndThePass + 1);
        assert.equal(reads.asked.length, cache.overdueReadCount, 'no further read is started');
        assert.equal(cache.getFileCache(note('Note 30.md')), null);
        await until('the note asked for is read', () => cache.metadataByPath.has('Note 30.md'));
    } finally {
        harness.close();
    }
});

test('with sixteen reads overdue no other starts until one answers, and nobody waits for those held back', async () => {
    const { harness, cache, reads, heard, note, answer } = await startWithStuckReads(40, noteNames(30));
    try {
        for (const name of noteNames(30)) cache.getFileCache(note(name));
        await until('the limit is reached', () => cache.overdueReadCount >= overdueReadsThatHoldEveryRead && cache.activeReadCount === 0);
        assert.ok(cache.overdueReadCount < overdueReadsThatHoldEveryRead + concurrentNoteReads);
        const startedCount = reads.asked.length;
        await cache.readNow([note('Note 35.md')]);
        assert.equal(cache.metadataByPath.has('Note 35.md'), false);
        assert.equal(reads.asked.length, startedCount, 'the note is held back');

        reads.stuck.clear();
        while (cache.overdueReadCount >= overdueReadsThatHoldEveryRead) {
            answer(reads.waiting[0].path, '# Late\n');
            await settle();
        }
        await until('the note held back is read', () => cache.metadataByPath.has('Note 35.md'));
        assert.ok(heard.includes('changed Note 35.md'), 'a base drawn without it draws again');
    } finally {
        harness.close();
    }
});

test('a late answer is stored, its links are resolved, and plugins hear of it', async () => {
    const { harness, cache, heard, answer, note } = await startWithStuckReads(3, ['Note 1.md']);
    try {
        await harness.waitForMetadata();
        assert.equal(cache.getFileCache(note('Note 1.md')), null);
        heard.length = 0;
        answer('Note 1.md', '# Late\n[[Note 2]]\n');
        await settle();
        assert.equal(cache.getFileCache(note('Note 1.md')).headings[0].heading, 'Late');
        assert.deepEqual(Object.keys(cache.resolvedLinks['Note 1.md']), ['Note 2.md']);
        assert.deepEqual(heard, ['changed Note 1.md', 'resolve Note 1.md', 'resolved']);
        assert.equal(cache.overdueReadCount, 0);
        assert.equal(cache.activeReadCount, 0, 'its slot was given back once only');
    } finally {
        harness.close();
    }
});

test('an overdue note is not read a second time when it is asked for', async () => {
    const { harness, cache, reads, note } = await startWithStuckReads(3, ['Note 1.md']);
    try {
        await harness.waitForMetadata();
        const startedCount = reads.asked.length;
        assert.equal(cache.getFileCache(note('Note 1.md')), null);
        await cache.readNow([note('Note 1.md')]);
        assert.equal(reads.asked.length, startedCount);
    } finally {
        harness.close();
    }
});

test('a late answer does not replace what a newer read of a changed note found', async () => {
    const { harness, cache, reads, note, answer, replace } = await startWithStuckReads(3, ['Note 1.md']);
    try {
        await harness.waitForMetadata();
        reads.stuck.clear();
        await replace('Note 1.md', '# The newer version\n');
        await until('the newer version is read', () => cache.metadataByPath.has('Note 1.md'));
        answer('Note 1.md', '# The older version\n');
        await settle();
        assert.equal(cache.getFileCache(note('Note 1.md')).headings[0].heading, 'The newer version');
        assert.equal(cache.overdueReadCount, 0);
    } finally {
        harness.close();
    }
});

test("a late answer does not replace a plugin's own write", async () => {
    const { harness, cache, reads, note, answer } = await startWithStuckReads(3, ['Note 1.md']);
    try {
        await harness.waitForMetadata();
        reads.stuck.clear();
        await harness.app.vault.modify(note('Note 1.md'), '# Written by a plugin\n');
        answer('Note 1.md', '# The older version\n');
        await settle();
        assert.equal(cache.getFileCache(note('Note 1.md')).headings[0].heading, 'Written by a plugin');
    } finally {
        harness.close();
    }
});

test('an overdue read that is refused in the end no longer counts, and the note is read when asked for again', async () => {
    const { harness, cache, reads, note } = await startWithStuckReads(3, ['Note 1.md']);
    try {
        await harness.waitForMetadata();
        reads.stuck.clear();
        reads.waiting[0].reject(new Error('The file provider gave up.'));
        await settle();
        assert.equal(cache.overdueReadCount, 0);
        assert.equal(cache.activeReadCount, 0);
        cache.getFileCache(note('Note 1.md'));
        await until('the note is read', () => cache.metadataByPath.has('Note 1.md'));
    } finally {
        harness.close();
    }
});

test('a note already read and then replaced by a newer version is read again', async () => {
    const { harness, cache, heard, note, replace } = await startWithStuckReads(3, []);
    try {
        await harness.waitForMetadata();
        assert.equal(cache.getFileCache(note('Note 1.md')).headings[0].heading, 'Note 1.md');
        await replace('Note 1.md', '# From another device\n');
        await until('plugins hear of it', () => heard.includes('changed Note 1.md'));
        assert.equal(cache.getFileCache(note('Note 1.md')).headings[0].heading, 'From another device');
    } finally {
        harness.close();
    }
});
