/**
 * File: plugin-activity.test.js
 * -----------------------------
 * Layer: Tests
 * Description: What the runtime tells Graphite each plugin does, for starting plugins on first use.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

// What the runtime tells Graphite each plugin does (`plugin.activity`), from which Graphite decides
// whether the plugin may wait for its first use the next time the vault opens: the events it
// listens to, whether it writes vault files outside its own folder, offers editor suggestions or
// shows files of its own types. Each activity is told once per plugin.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRuntime, installAndLoadPlugin, settle } = require('../support/runtime-harness');

function pluginSource(body) {
    return `"use strict";
var obsidian = require("obsidian");
${body}
module.exports = ExamplePlugin;`;
}

function manifestOf(identifier) {
    return { id: identifier, name: identifier, version: '1.0.0', minAppVersion: '1.0.0', description: 'Test', author: 'Graphite' };
}

function activitiesOf(harness, identifier) {
    return harness.host.notificationsOf('plugin.activity')
        .filter((notification) => notification.pluginIdentifier === identifier)
        .map((notification) => notification.activity);
}

test('the events a plugin listens to are told once each, under the plugin that registered them', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'Note.\n' } });
    try {
        await installAndLoadPlugin(harness, { manifest: manifestOf('listener'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    onload() {
        this.registerEvent(this.app.vault.on('modify', () => {}));
        this.registerEvent(this.app.vault.on('modify', () => {}));
        this.registerEvent(this.app.metadataCache.on('resolved', () => {}));
        this.registerEvent(this.app.workspace.on('file-open', () => {}));
    }
}`) });
        await installAndLoadPlugin(harness, { manifest: manifestOf('quiet'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    onload() { this.registerMarkdownCodeBlockProcessor('quiet', (source, element) => { element.setText(source); }); }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'listener').sort(),
            ['listens:metadataCache:resolved', 'listens:vault:modify', 'listens:workspace:file-open']);
        assert.deepEqual(activitiesOf(harness, 'quiet'), [], 'a plugin that only draws tells nothing');
    } finally {
        harness.close();
    }
});

test('writing a note is told, writing the plugin\'s own data is not', async () => {
    const harness = await startRuntime({ files: { 'Note.md': 'Note.\n' } });
    try {
        await installAndLoadPlugin(harness, { manifest: manifestOf('keeper'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    async onload() { await this.saveData({ count: 1 }); }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'keeper'), [], 'its data.json is in its own folder');

        await installAndLoadPlugin(harness, { manifest: manifestOf('writer'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    async onload() { await this.app.vault.create('Made.md', 'Made.\\n'); }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'writer'), ['writes']);
    } finally {
        harness.close();
    }
});

test('editor suggestions and files of a plugin\'s own types are told', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        await installAndLoadPlugin(harness, { manifest: manifestOf('suggester'), mainSource: pluginSource(`
class Suggest extends obsidian.EditorSuggest { onTrigger() { return null; } getSuggestions() { return []; } renderSuggestion() {} selectSuggestion() {} }
class ExamplePlugin extends obsidian.Plugin {
    onload() {
        this.registerEditorSuggest(new Suggest(this.app));
        this.registerExtensions(['board'], 'board-view');
    }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'suggester').sort(), ['showsFiles', 'suggests']);
    } finally {
        harness.close();
    }
});
