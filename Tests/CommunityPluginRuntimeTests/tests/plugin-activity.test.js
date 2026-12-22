/**
 * File: plugin-activity.test.js
 * -----------------------------
 * Layer: Tests
 * Description: What the runtime tells Graphite each plugin does, for starting plugins on first use.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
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

const library = { manifest: manifestOf('library'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    onload() { this.api = { answer: 42 }; window.LibraryAPI = this.api; window.__libraryInternals = {}; }
}`) };

test('a plugin\'s own views and the globals it sets as it loads are told', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        await installAndLoadPlugin(harness, library);
        await installAndLoadPlugin(harness, { manifest: manifestOf('viewer'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    onload() { this.registerView('example-view', (leaf) => new obsidian.ItemView(leaf)); }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'library'), ['setsGlobal:LibraryAPI'], 'names starting with an underscore are a library\'s own');
        assert.deepEqual(activitiesOf(harness, 'viewer'), ['registersView:example-view']);
    } finally {
        harness.close();
    }
});

test('asking for a plugin that waits is told once under the plugin that asks, and finds nothing until it has loaded', async () => {
    const waitingPlugins = [{ manifestText: JSON.stringify(manifestOf('library')), globalNames: ['LibraryAPI'] }, { manifestText: JSON.stringify(manifestOf('other')), globalNames: [] }];
    for (const question of ['this.app.plugins.getPlugin("library")', 'this.app.plugins.plugins["library"]', 'this.app.plugins.plugins.library?.api', 'window.LibraryAPI']) {
        const harness = await startRuntime({ files: {}, waitingPlugins });
        try {
            assert.equal(harness.app.plugins.enabledPlugins.has('library'), true, 'a waiting plugin is enabled');
            assert.equal(harness.app.plugins.manifests.library.id, 'library');
            await installAndLoadPlugin(harness, { manifest: manifestOf('asker'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    ask() { return ${question}; }
    onload() { window.firstAnswer = this.ask() ?? 'nothing'; this.ask(); this.app.plugins.getPlugin('not-installed'); }
}`) });
            await settle();
            assert.equal(harness.window.firstAnswer, 'nothing', question);
            assert.deepEqual(activitiesOf(harness, 'asker').filter((activity) => activity.startsWith('uses:')), ['uses:library'], question);

            await installAndLoadPlugin(harness, library);
            assert.ok(harness.app.plugins.getPlugin('asker').ask(), question + ' finds the plugin once it has loaded');
            assert.equal(harness.window.LibraryAPI.answer, 42, 'the plugin\'s own global replaced the stand-in');
        } finally {
            harness.close();
        }
    }
});

test('Graphite\'s own work asks for no waiting plugin, and one turned off is waited for no more', async () => {
    const harness = await startRuntime({ files: {}, waitingPlugins: [{ manifestText: JSON.stringify(manifestOf('library')), globalNames: ['LibraryAPI'] }] });
    try {
        await harness.send({ operation: 'plugins.layoutReady' });
        assert.deepEqual(harness.host.notificationsOf('plugin.activity'), []);
        await harness.send({ operation: 'plugin.unload', pluginIdentifier: 'library' });
        assert.equal(harness.app.plugins.enabledPlugins.has('library'), false);
        assert.equal('LibraryAPI' in harness.window, false);
        await installAndLoadPlugin(harness, { manifest: manifestOf('asker'), mainSource: pluginSource(`
class ExamplePlugin extends obsidian.Plugin {
    onload() { this.app.plugins.getPlugin('library'); }
}`) });
        await settle();
        assert.deepEqual(activitiesOf(harness, 'asker'), []);
    } finally {
        harness.close();
    }
});

test('a plugin that gives the page classes, variables or styles for notes is told, one that styles only its own components is not', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const stylings = {
            'body-class': 'document.body.classList.add("minimal-scheme");',
            'body-class-helper': 'document.body.toggleClass("minimal-scheme", true);',
            'body-class-name': 'document.body.className += " minimal-scheme";',
            'body-variable': 'document.body.style.setProperty("--accent", "red");',
            'body-style': 'document.body.setAttribute("style", "--accent: red");',
            'empty-style': 'this.styleTag = document.createElement("style"); document.getElementsByTagName("head")[0].appendChild(this.styleTag);',
            'note-style': 'const style = document.createElement("style"); style.textContent = "h1 { color: red; }"; document.head.append(style);',
            'component-style': 'const style = document.createElement("style"); style.textContent = "b.svelte-1x2y3z { color: red; }\\ni.svelte-1x2y3z { color: red; }"; document.head.appendChild(style);',
            'own-element': 'document.body.appendChild(document.createElement("div")).classList.add("own");',
            'modal': 'new obsidian.Modal(this.app).open();',
        };
        for (const [identifier, styling] of Object.entries(stylings)) {
            await installAndLoadPlugin(harness, { manifest: manifestOf(identifier), styles: '.' + identifier + ' { color: red; }',
                mainSource: pluginSource('class ExamplePlugin extends obsidian.Plugin { onload() { ' + styling + ' } }') });
        }
        await settle();
        const styling = Object.keys(stylings).filter((identifier) => activitiesOf(harness, identifier).includes('styles'));
        assert.deepEqual(styling, ['body-class', 'body-class-helper', 'body-class-name', 'body-variable', 'body-style', 'empty-style', 'note-style']);
        assert.equal(harness.window.document.body.classList.contains('minimal-scheme'), true, 'the calls still do what they did');
        assert.match(harness.window.document.body.getAttribute('style'), /--accent: red/);
    } finally {
        harness.close();
    }
});
