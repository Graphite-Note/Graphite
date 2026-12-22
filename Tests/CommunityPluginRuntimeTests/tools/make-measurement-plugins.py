#!/usr/bin/env python3
# File: make-measurement-plugins.py
# Layer: Tests
# Description: Writes two made-up plugins that index the vault, standing in for Dataview and Omnisearch when
#   the plugin runtime is measured without downloading and building the released plugins.
# Authors: Bahey Shalash
# Version: 0.1
# Date: 21/12/2026
#
# Usage: tools/make-measurement-plugins.py <folder>
#
# Writes <folder>/compatibility/built/dataview and .../omnisearch; give <folder> to
# CommunityPluginRealVaultMeasurementHostedTests as GRAPHITE_RUNTIME_TESTS_FOLDER, with every other plugin
# in GRAPHITE_PLUGIN_MEASURE_LEAVE_OUT. They carry the released plugins' identifiers because the measurement
# names those, and do the same kind of work: the first reads every note into pages it queries for its code
# blocks and inline queries, the second into a full-text index with each note's text. Their times and sizes
# are not the released plugins'.
import json, os, sys

pages_plugin = r"""'use strict';
const { Plugin } = require('obsidian');
module.exports = class PagesPlugin extends Plugin {
    onload() {
        this.pages = new Map();
        this.api = { pages: () => Array.from(this.pages.values()) };
        window.DataviewAPI = this.api;
        this.indexIsReady = new Promise((resolve) => { this.app.workspace.onLayoutReady(async () => { await this.indexVault(); resolve(); }); });
        this.registerEvent(this.app.vault.on('modify', (file) => this.indexFile(file)));
        this.registerMarkdownCodeBlockProcessor('dataview', async (source, element) => {
            element.setText('Indexing…');
            await this.indexIsReady;
            element.empty();
            this.draw(source, element);
        });
        this.registerMarkdownPostProcessor((element) => {
            for (const code of element.querySelectorAll('code')) if (/^\$?= /.test(code.textContent)) code.replaceWith(createSpan({ text: String(this.pages.size) }));
        });
        this.addCommand({ id: 'rebuild', name: 'Rebuild pages', callback: () => this.indexVault() });
    }
    async indexVault() { for (const file of this.app.vault.getMarkdownFiles()) await this.indexFile(file); }
    async indexFile(file) {
        const text = await this.app.vault.cachedRead(file);
        const page = { path: file.path, name: file.basename, fields: {}, lines: [] };
        const frontmatter = /^---\n([\s\S]*?)\n---/.exec(text);
        if (frontmatter) for (const line of frontmatter[1].split('\n')) { const [key, ...value] = line.split(':'); page.fields[key.trim()] = value.join(':').trim(); }
        text.split('\n').forEach((line, position) => {
            const links = Array.from(line.matchAll(/\[\[([^\]|#]+)/g), (match) => ({ target: match[1], line: position }));
            const tags = Array.from(line.matchAll(/(?:^|\s)#([\w/-]+)/g), (match) => ({ tag: match[1], line: position }));
            if (line.startsWith('- ') || line.startsWith('#') || links.length > 0 || tags.length > 0) page.lines.push({ position: { start: position, end: position }, text: line, links, tags });
        });
        this.pages.set(file.path, page);
    }
    draw(source, element) {
        const folder = /FROM "([^"]+)"/.exec(source);
        const limit = Number((/LIMIT (\d+)/.exec(source) || [])[1] || 30);
        const rows = Array.from(this.pages.values()).filter((page) => !folder || page.path.startsWith(folder[1] + '/')).slice(0, limit);
        const table = element.createEl('table');
        table.createEl('tr', { text: 'File' });
        for (const page of rows) { const row = table.createEl('tr'); row.createEl('td', { text: page.name }); row.createEl('td', { text: page.fields.rating || '' }); }
    }
};
"""

search_plugin = r"""'use strict';
const { Plugin, Modal } = require('obsidian');
module.exports = class SearchPlugin extends Plugin {
    onload() {
        this.documents = new Map();
        this.terms = new Map();
        window.omnisearch = { search: (term) => Array.from((this.terms.get(term) || new Map()).keys()) };
        this.app.workspace.onLayoutReady(() => this.indexVault());
        this.registerEvent(this.app.vault.on('modify', (file) => this.indexFile(file)));
        this.addCommand({ id: 'search', name: 'Search the vault', callback: () => { window.searchWasAsked = true; new Modal(this.app).open(); } });
        this.addRibbonIcon('search', 'Search the vault', () => new Modal(this.app).open());
    }
    async indexVault() { for (const file of this.app.vault.getMarkdownFiles()) await this.indexFile(file); window.searchIndexIsReady = true; }
    async indexFile(file) {
        const text = await this.app.vault.cachedRead(file);
        this.documents.set(file.path, { path: file.path, content: text, cleanedContent: text.toLowerCase() });
        for (const term of text.toLowerCase().split(/[^\p{L}\p{N}]+/u)) {
            if (!term) continue;
            let documents = this.terms.get(term);
            if (!documents) { documents = new Map(); this.terms.set(term, documents); }
            documents.set(file.path, (documents.get(file.path) || 0) + 1);
        }
    }
};
"""

destination = sys.argv[1]
for identifier, name, source in [('dataview', 'Pages (made up)', pages_plugin), ('omnisearch', 'Search (made up)', search_plugin)]:
    folder = os.path.join(destination, 'compatibility', 'built', identifier)
    os.makedirs(folder, exist_ok=True)
    manifest = {'id': identifier, 'name': name, 'version': '1.0.0', 'minAppVersion': '1.0.0', 'description': 'Made up for measuring', 'author': 'Graphite'}
    with open(os.path.join(folder, 'manifest.json'), 'w') as file:
        json.dump(manifest, file)
    with open(os.path.join(folder, 'main.js'), 'w') as file:
        file.write(source)
