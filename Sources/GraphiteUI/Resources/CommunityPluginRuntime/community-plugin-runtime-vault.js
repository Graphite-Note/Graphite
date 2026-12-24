/**
 * File: community-plugin-runtime-vault.js
 * ---------------------------------------
 * Layer: UI
 * Description: Obsidian's Vault, DataAdapter and FileManager for plugins, over Graphite's vault bridge.
 *
 * Authors: Bahey Shalash
 * Version: 0.16
 * Date: 24/12/2026
 */

// Obsidian's vault for plugins: the file tree (`TFile`, `TFolder`), `Vault`, the low-level
// `DataAdapter`, and `FileManager`. Contents are never kept here: every read asks Graphite,
// and every write goes through Graphite's coordinated, revision-checked writer.
(function installRuntimeVault(globalScope) {
    'use strict';

    const runtime = globalScope.GraphitePluginRuntime;
    const exportedApi = runtime.obsidianModule;
    const { Events, normalizePath, arrayBufferToBase64, base64ToArrayBuffer, parseYaml, getFrontMatterInfo } = exportedApi;
    const { composedPath, hostBridge } = runtime;
    const noBreakSpacePattern = /[\u00A0\u202F]/;

    // MARK: Files and folders

    class TAbstractFile {
        constructor(vault, path, parent) {
            this.vault = vault;
            this.path = path;
            this.name = path === '/' ? '' : path.slice(path.lastIndexOf('/') + 1);
            this.parent = parent || null;
        }
    }

    class TFile extends TAbstractFile {
        constructor(vault, path, parent, stat) {
            super(vault, path, parent);
            this.stat = stat || { ctime: 0, mtime: 0, size: 0 };
            this.updateNameParts();
        }
        /// The extension is in small letters, as in Obsidian, however the file writes it: plugins ask for "png" and "md",
        /// and a camera's picture is "IMG_0231.JPG".
        updateNameParts() {
            const dotPosition = this.name.lastIndexOf('.');
            const hasExtension = dotPosition > 0 && dotPosition < this.name.length - 1;
            this.basename = hasExtension ? this.name.slice(0, dotPosition) : this.name;
            this.extension = hasExtension ? this.name.slice(dotPosition + 1).toLowerCase() : '';
        }
    }

    /// A file outside the vault (Obsidian desktop opens them). Graphite has none.
    class TExternalFile extends TFile {
        getRealPath() { return this.path; }
    }

    class TFolder extends TAbstractFile {
        constructor(vault, path, parent) {
            super(vault, path, parent);
            this.children = [];
        }
        isRoot() {
            return this.path === '/';
        }
    }

    function parentPath(path) {
        const separatorPosition = path.lastIndexOf('/');
        return separatorPosition === -1 ? '/' : path.slice(0, separatorPosition);
    }

    function isHiddenPath(path) {
        return path.split('/').some((component) => component.startsWith('.'));
    }

    /// Obsidian's `DataWriteOptions` times as a write sends them: the file is given them in the same
    /// coordinated write (Importer marks each imported note with its source's time, and on importing
    /// again tells an edited note from an untouched one by it).
    function writtenTimes(options) {
        const times = {};
        if (options && Number.isFinite(options.mtime)) times.modified = options.mtime;
        if (options && Number.isFinite(options.ctime)) times.created = options.ctime;
        return times;
    }

    function statFromHost(hostStat) {
        if (!hostStat) return null;
        return { ctime: hostStat.created || hostStat.modified || 0, mtime: hostStat.modified || 0, size: hostStat.size || 0 };
    }

    /// The entries of a `vault.list` answer, which comes as one JSON text of parallel lists.
    function decodedHostEntries(response) {
        if (!response.encodedEntries) return [];
        const columns = JSON.parse(response.encodedEntries);
        return columns.paths.map((path, position) => ({
            path,
            isFolder: columns.isFolder[position] === 1,
            size: columns.sizes[position],
            modified: columns.modified[position],
            created: columns.created[position],
        }));
    }

    function pathDepth(path) {
        let depth = 1;
        for (let position = 0; position < path.length; position += 1) {
            if (path[position] === '/') depth += 1;
        }
        return depth;
    }

    function textFromData(data) {
        if (typeof data === 'string') return data;
        throw new TypeError('Expected text to write.');
    }

    function conflictError(path) {
        const error = new Error('“' + path + '” changed outside this plugin after the plugin read it, so Graphite did not overwrite it. Read the file again and retry.');
        error.kind = 'conflict';
        return error;
    }

    /// Obsidian's values for settings `.obsidian/app.json` does not hold, for the keys
    /// plugins read most (`vault.getConfig`).
    const obsidianDefaultConfiguration = {
        attachmentFolderPath: '/', newLinkFormat: 'shortest', useMarkdownLinks: false, newFileLocation: 'root', newFileFolderPath: '/',
        alwaysUpdateLinks: false, trashOption: 'system', promptDelete: true, showInlineTitle: true, readableLineLength: true,
        strictLineBreaks: false, useTab: true, tabSize: 4, spellcheck: true, autoPairBrackets: true, autoPairMarkdown: true,
        smartIndentList: true, foldHeading: true, foldIndent: true, showLineNumber: false, livePreview: true, defaultViewMode: 'source',
        showFrontmatter: false, propertiesInDocument: 'visible', userIgnoreFilters: [], fileSortOrder: 'alphabetical', vimMode: false,
        theme: 'system', accentColor: '', cssTheme: '', enabledCssSnippets: [], textFontFamily: '', interfaceFontFamily: '',
        monospaceFontFamily: '', baseFontSize: 16, baseFontSizeAction: false, translucency: false,
    };

    /// The `.obsidian/appearance.json` keys Graphite writes when a plugin sets them; Graphite
    /// shows the change too. Everything else in that file is read only.
    const graphiteWrittenAppearanceKeys = new Set(['cssTheme', 'enabledCssSnippets', 'textFontFamily', 'interfaceFontFamily',
        'monospaceFontFamily', 'baseFontSize', 'baseFontSizeAction']);

    // MARK: Data adapter

    /// A file's stat, or none for a path no file can be at: outside the vault ("../x", which
    /// isomorphic-git looks in for a parent repository) or not a valid path. Obsidian's adapter
    /// answers these as missing too, rather than failing.
    async function statOrNothing(path) {
        try {
            return await hostBridge.send('vault.stat', { path });
        } catch (error) {
            if (error.kind === 'outsideVault' || error.kind === 'invalidPath') return { stat: null };
            throw error;
        }
    }

    /// The vault's file system as Obsidian mobile's adapter exposes it: paths relative to the
    /// vault, including hidden ones such as the configuration folder.
    class DataAdapter {
        constructor(vault) {
            this.vault = vault;
            this.revisionsByPath = new Map();
            this.processCallsByPath = new Map();
        }
        getName() {
            return this.vault.vaultName;
        }
        /// A path as the adapter takes it: the vault's root may be named "/" or "." (isomorphic-git,
        /// which Git uses on mobile, asks for "/"), and is "" for Graphite.
        adapterPath(path) {
            const storedPath = this.vault.storedPath(path);
            return storedPath === '/' || storedPath === '.' ? '' : storedPath;
        }
        async exists(path, isCaseSensitive) {
            const normalizedPath = this.adapterPath(path);
            if (normalizedPath === '') return true;
            const response = await statOrNothing(normalizedPath);
            if (!response.stat) return false;
            if (isCaseSensitive && response.storedPath && response.storedPath !== normalizedPath) return false;
            return true;
        }
        async stat(path) {
            const response = await statOrNothing(this.adapterPath(path));
            if (!response.stat) return null;
            return { type: response.stat.isFolder ? 'folder' : 'file', ctime: response.stat.created || 0, mtime: response.stat.modified || 0, size: response.stat.size || 0 };
        }
        async list(path) {
            const normalizedPath = this.vault.storedPath(path);
            const response = await hostBridge.send('vault.listFolder', { path: normalizedPath === '/' ? '' : normalizedPath });
            return { files: response.files || [], folders: response.folders || [] };
        }
        async read(path) {
            const normalizedPath = this.vault.storedPath(path);
            let response;
            try {
                response = await hostBridge.send('vault.read', { path: normalizedPath, encoding: 'text' });
            } catch (error) {
                const settingsFileText = error.kind === 'missing' ? this.absentObsidianSettingsFileText(normalizedPath) : null;
                if (settingsFileText !== null) return settingsFileText;
                throw error;
            }
            this.revisionsByPath.set(normalizedPath, response.revision);
            return response.text;
        }
        /// Obsidian writes its own settings files in every vault it opens, and plugins read
        /// them as they are (Make.md reads `app.json` at load). A vault Obsidian never opened
        /// has none, so these read as the empty settings Obsidian starts from; nothing is
        /// written until a plugin writes them.
        absentObsidianSettingsFileText(normalizedPath) {
            const configurationFolder = this.vault.configDir || '.obsidian';
            const settingsFiles = ['app.json', 'appearance.json', 'hotkeys.json'];
            for (const fileName of settingsFiles) {
                if (normalizedPath === configurationFolder + '/' + fileName) return '{}';
            }
            return null;
        }
        async readBinary(path) {
            const normalizedPath = this.vault.storedPath(path);
            const response = await hostBridge.send('vault.read', { path: normalizedPath, encoding: 'binary' });
            this.revisionsByPath.set(normalizedPath, response.revision);
            return base64ToArrayBuffer(response.base64);
        }
        /// The revision a write expects: the one this runtime last read or wrote, so a file
        /// changed since then is not overwritten, or whatever is there now otherwise.
        writeExpectation(path) {
            const revision = this.revisionsByPath.get(path);
            return revision ? { kind: 'revision', revision } : { kind: 'replace' };
        }
        /// Writes `payload` (`{ text }` or `{ base64 }`). `isReportingConflict` is false while
        /// `process` can still read and try again. The plugin is named by the caller when the
        /// write follows an `await`, after which the stack no longer shows the plugin's code.
        async writeData(path, payload, expectation, isReportingConflict = true, pluginIdentifier = runtime.callingPluginIdentifier()) {
            let response;
            runtime.notePluginWrite(path, pluginIdentifier);
            try {
                response = await hostBridge.send('vault.write', Object.assign({ path, expectation }, payload));
            } catch (error) {
                if (error.kind === 'conflict') {
                    if (expectation.kind === 'absent') throw new Error('File already exists.');
                    if (isReportingConflict) hostBridge.notify('plugin.writeConflict', { path, pluginIdentifier });
                    throw conflictError(path);
                }
                throw error;
            }
            this.revisionsByPath.set(path, response.revision);
            this.vault.reconcileWrittenPath(path, response.stat);
            return response;
        }
        /// Runs this runtime's writes to one path one after another, each expecting the revision
        /// the one before it left. Plugins write the same file again before the last write is
        /// done (two quick `saveData` calls); in Obsidian both succeed and the last one stays,
        /// where expecting the revision from before the first would refuse the second.
        writeInTurn(path, write) {
            if (!this.writesByPath) this.writesByPath = new Map();
            const previous = this.writesByPath.get(path) || Promise.resolve();
            const next = previous.catch(() => {}).then(write);
            const settled = next.catch(() => {});
            this.writesByPath.set(path, settled);
            settled.then(() => { if (this.writesByPath.get(path) === settled) this.writesByPath.delete(path); });
            return next;
        }
        async write(path, data, options) {
            const normalizedPath = this.vault.storedPath(path);
            const pluginIdentifier = runtime.callingPluginIdentifier();
            const text = textFromData(data);
            const payload = Object.assign({ text }, writtenTimes(options));
            await this.writeInTurn(normalizedPath, () => this.writeData(normalizedPath, payload, this.writeExpectation(normalizedPath), true,
                pluginIdentifier));
        }
        /// A plugin's own `saveData`, which replaces its settings file whatever another app or
        /// device left there, as in Obsidian: the plugin holds its settings in memory and has
        /// no way to act on a refusal, so it would stop saving for the rest of the run.
        async writeReplacing(path, text) {
            const normalizedPath = this.vault.storedPath(path);
            const pluginIdentifier = runtime.callingPluginIdentifier();
            await this.writeInTurn(normalizedPath, () => this.writeData(normalizedPath, { text }, { kind: 'replace' }, true, pluginIdentifier));
        }
        async writeBinary(path, data, options) {
            const normalizedPath = this.vault.storedPath(path);
            const pluginIdentifier = runtime.callingPluginIdentifier();
            const base64 = arrayBufferToBase64(data);
            const payload = Object.assign({ base64 }, writtenTimes(options));
            await this.writeInTurn(normalizedPath, () => this.writeData(normalizedPath, payload, this.writeExpectation(normalizedPath), true,
                pluginIdentifier));
        }
        /// A file not there yet is made, as in Obsidian (plugins start a log or a journal this way).
        async append(path, data, options) {
            const addedText = textFromData(data);
            await this.processInTurn(path, (existingText) => existingText + addedText, options, true);
        }
        /// Sends only the bytes added, which Graphite appends to the file in place (made empty
        /// first when missing), so a file larger than one write is written in pieces without
        /// being read back. The revision kept for the file is forgotten, since Graphite does not
        /// read the grown file to give one: the next write replaces whatever is there.
        async appendBinary(path, data, options) {
            const normalizedPath = this.vault.storedPath(path);
            const payload = Object.assign({ path: normalizedPath, base64: arrayBufferToBase64(data) }, writtenTimes(options));
            await this.writeInTurn(normalizedPath, async () => {
                const response = await hostBridge.send('vault.append', payload);
                this.revisionsByPath.delete(normalizedPath);
                this.vault.reconcileWrittenPath(normalizedPath, response.stat);
            });
        }
        /// A file's full path, as Obsidian mobile's adapter gives it. Plugins use it to keep
        /// names within the system's path length (ReadItLater); Graphite gives the path under the
        /// vault's name, without saying where the vault is on the device, which plugins cannot
        /// reach directly anyway.
        getFullPath(path) {
            return '/' + this.vault.vaultName + '/' + normalizePath(path);
        }
        /// Calls for the same file run one after another, as in Obsidian, where `process` reads
        /// and writes in one step: each transform sees the text the one before it wrote.
        async process(path, transform, options) {
            return this.processInTurn(path, transform, options, false);
        }
        async processInTurn(path, transform, options, isCreatingMissingFile) {
            const normalizedPath = this.vault.storedPath(path);
            const pluginIdentifier = runtime.callingPluginIdentifier();
            const previousCall = this.processCallsByPath.get(normalizedPath) || Promise.resolve();
            const call = previousCall.catch(() => {}).then(() => this.processNow(normalizedPath, transform, options, pluginIdentifier, isCreatingMissingFile));
            this.processCallsByPath.set(normalizedPath, call);
            try {
                return await call;
            } finally {
                if (this.processCallsByPath.get(normalizedPath) === call) this.processCallsByPath.delete(normalizedPath);
            }
        }
        async processNow(normalizedPath, transform, options, pluginIdentifier, isCreatingMissingFile) {
            // A file changed between the read and the write is read and transformed again,
            // so the transform always applies to the file as it is. Graphite saves a note open
            // with unsaved text before the read, and refuses a write that would come under text
            // typed since, but for the last attempt (`isChangingInPlace`).
            for (let attempt = 0; attempt < 3; attempt += 1) {
                let response;
                try {
                    response = await hostBridge.send('vault.read', { path: normalizedPath, encoding: 'text', isChangingInPlace: true });
                } catch (error) {
                    if (!isCreatingMissingFile || error.kind !== 'missing') throw error;
                    response = { text: '', revision: null };
                }
                if (response.revision) this.revisionsByPath.set(normalizedPath, response.revision);
                const existingText = response.text;
                const transformedText = transform(existingText);
                if (transformedText === existingText && response.revision) return transformedText;
                // The write expects the revision this attempt read, whatever other reads of the
                // file recorded meanwhile.
                const expectation = response.revision ? { kind: 'revision', revision: response.revision } : { kind: 'absent' };
                try {
                    const payload = Object.assign({ text: transformedText, isChangingInPlace: attempt < 2 }, writtenTimes(options));
                    await this.writeData(normalizedPath, payload, expectation, attempt === 2, pluginIdentifier);
                    return transformedText;
                } catch (error) {
                    if (attempt === 2 || !/changed outside this plugin|File already exists/.test(error.message)) throw error;
                }
            }
            throw conflictError(normalizedPath);
        }
        getResourcePath(path) {
            return exportedApi.Platform.resourcePathPrefix + this.vault.storedPath(path).split('/').map(encodeURIComponent).join('/');
        }
        async mkdir(path) {
            const normalizedPath = this.vault.storedPath(path);
            const response = await hostBridge.send('vault.createFolder', { path: normalizedPath });
            this.vault.reconcileWrittenPath(normalizedPath, response.stat);
        }
        async trashSystem(path) {
            const normalizedPath = this.vault.storedPath(path);
            const response = await hostBridge.send('vault.remove', { path: normalizedPath, method: 'system' });
            this.forgetRemovedPath(normalizedPath);
            return response.outcome === 'systemTrash';
        }
        async trashLocal(path) {
            const normalizedPath = this.vault.storedPath(path);
            await hostBridge.send('vault.remove', { path: normalizedPath, method: 'local' });
            this.forgetRemovedPath(normalizedPath);
        }
        async rmdir(path, isRecursive) {
            const normalizedPath = this.vault.storedPath(path);
            await hostBridge.send('vault.remove', { path: normalizedPath, method: 'permanent', isRecursive: Boolean(isRecursive), isFolderExpected: true });
            this.forgetRemovedPath(normalizedPath);
        }
        async remove(path) {
            const normalizedPath = this.vault.storedPath(path);
            await hostBridge.send('vault.remove', { path: normalizedPath, method: 'permanent', isFolderExpected: false });
            this.forgetRemovedPath(normalizedPath);
        }
        async rename(path, newPath) {
            const normalizedPath = this.vault.storedPath(path);
            const normalizedNewPath = this.vault.storedPathForNewName(newPath);
            await hostBridge.send('vault.rename', { path: normalizedPath, destinationPath: normalizedNewPath });
            this.moveRevisions(normalizedPath, normalizedNewPath);
            this.vault.reconcileMovedPath(normalizedPath, normalizedNewPath);
        }
        async copy(path, newPath) {
            const normalizedNewPath = this.vault.storedPath(newPath);
            const response = await hostBridge.send('vault.copy', { path: this.vault.storedPath(path), destinationPath: normalizedNewPath });
            this.vault.reconcileWrittenPath(normalizedNewPath, response.stat);
        }
        forgetRemovedPath(path) {
            for (const knownPath of Array.from(this.revisionsByPath.keys())) {
                if (knownPath === path || knownPath.startsWith(path + '/')) this.revisionsByPath.delete(knownPath);
            }
            this.vault.reconcileRemovedPath(path);
        }
        moveRevisions(oldPath, newPath) {
            for (const knownPath of Array.from(this.revisionsByPath.keys())) {
                if (knownPath === oldPath || knownPath.startsWith(oldPath + '/')) {
                    const revision = this.revisionsByPath.get(knownPath);
                    this.revisionsByPath.delete(knownPath);
                    this.revisionsByPath.set(newPath + knownPath.slice(oldPath.length), revision);
                }
            }
        }
    }

    /// Obsidian mobile's adapter class. Graphite's adapter is one, so plugins that check
    /// `instanceof CapacitorAdapter` take their mobile path.
    class CapacitorAdapter extends DataAdapter {}

    /// Obsidian's desktop adapter. Graphite never creates one; plugins test against it.
    class FileSystemAdapter extends DataAdapter {
        constructor() {
            super(null);
            runtime.unsupported('FileSystemAdapter', 'Graphite runs plugins as Obsidian mobile does, without direct file system access.');
        }
    }

    // MARK: Vault

    class Vault extends Events {
        on(name, callback, context) {
            runtime.notePluginActivity('listens:vault:' + name);
            return super.on(name, callback, context);
        }
        constructor() {
            super();
            this.vaultName = '';
            this.configDir = '.obsidian';
            this.configuration = {};
            this.adapter = new CapacitorAdapter(this);
            this.abstractFilesByPath = new Map();
            /// The paths with a no-break space, by the form plugins write them in (`normalizePath`).
            this.storedPathsByNormalizedPath = new Map();
            this.root = new TFolder(this, '/', null);
            this.abstractFilesByPath.set('/', this.root);
        }

        // Paths as plugins write them.

        /// The vault's own path for `path`. As in Obsidian, plugins see and write an ordinary space where a name
        /// has a no-break one, and still reach the file, and what they make in such a folder goes in it. The tree
        /// does not list hidden files, so their paths are taken as written, as in Obsidian.
        storedPath(path) {
            const writtenPath = composedPath(path);
            if (this.abstractFilesByPath.has(writtenPath) || isHiddenPath(writtenPath)) return writtenPath;
            const normalizedPath = normalizePath(writtenPath);
            if (this.storedPathsByNormalizedPath.size === 0) return normalizedPath;
            // A folder written with its no-break space is that one, not another that has an ordinary space there.
            const folderPath = parentPath(writtenPath);
            const isFolderExact = noBreakSpacePattern.test(folderPath) && this.abstractFilesByPath.has(folderPath);
            return [normalizedPath, this.storedPathsByNormalizedPath.get(normalizedPath)].find((candidate) =>
                this.abstractFilesByPath.has(candidate) && (!isFolderExact || parentPath(candidate) === folderPath))
                || this.storedPathForNewName(writtenPath);
        }
        /// The path a file gets that is moved to `path`: its folder as the vault has it, and the name as given.
        storedPathForNewName(path) {
            const writtenPath = composedPath(path);
            const separatorPosition = writtenPath.lastIndexOf('/');
            if (separatorPosition < 1) return normalizePath(writtenPath);
            return this.storedPath(writtenPath.slice(0, separatorPosition)) + '/' + normalizePath(writtenPath.slice(separatorPosition + 1));
        }
        /// The file or folder Graphite names `path`, or null: never another whose name has other spaces.
        itemNamed(path) { return this.abstractFilesByPath.get(composedPath(path)) || null; }
        /// The path of a file a plugin holds. Once that file is gone, its path must not lead to another whose name
        /// has other spaces: a plugin's late save would write over that one.
        pathOf(file) {
            const writtenPath = composedPath(file.path);
            const storedPath = this.storedPath(writtenPath);
            const isAnotherFile = storedPath !== writtenPath && this.abstractFilesByPath.has(storedPath);
            if (file instanceof TFile && isAnotherFile) throw new Error('“' + file.path + '” no longer exists.');
            return file.path;
        }
        keepInTree(abstractFile) {
            const path = abstractFile.path;
            this.abstractFilesByPath.set(path, abstractFile);
            if (noBreakSpacePattern.test(path)) this.storedPathsByNormalizedPath.set(normalizePath(path), path);
        }
        takeOutOfTree(path) {
            this.abstractFilesByPath.delete(path);
            if (!noBreakSpacePattern.test(path)) return;
            const normalizedPath = normalizePath(path);
            if (this.storedPathsByNormalizedPath.get(normalizedPath) === path) this.storedPathsByNormalizedPath.delete(normalizedPath);
        }

        // Loading and reconciling the tree.

        /// Reads the vault's file tree from Graphite: names and sizes only.
        async loadFileTree() {
            await this.addListedEntries({}, false);
        }

        /// Asks for a listing page by page, so a large vault's list never crosses to this page
        /// as one message, which the app would build and hand over on its main thread.
        async addListedEntries(listing, isTriggeringEvents) {
            let response = await hostBridge.send('vault.list', listing);
            let isTruncated = response.isTruncated;
            this.addHostEntries(decodedHostEntries(response), isTriggeringEvents);
            while (response.nextPage) {
                response = await hostBridge.send('vault.list', { nextPage: response.nextPage });
                this.addHostEntries(decodedHostEntries(response), isTriggeringEvents);
            }
            if (isTruncated) {
                console.warn('Graphite listed only part of this vault to plugins, because it holds more files than the plugin runtime keeps in its file list.');
            }
        }

        addHostEntries(entries, isTriggeringEvents) {
            // Each path's depth is counted once, not twice per comparison: 31,748 entries make
            // about 470,000 comparisons.
            const entriesWithDepth = entries.map((entry) => ({ entry, depth: pathDepth(entry.path) }));
            entriesWithDepth.sort((first, second) => first.depth - second.depth);
            for (const { entry } of entriesWithDepth) {
                if (isHiddenPath(entry.path)) continue;
                this.addAbstractFile(entry.path, entry.isFolder, statFromHost(entry), isTriggeringEvents);
            }
        }

        addAbstractFile(path, isFolder, stat, isTriggeringEvents) {
            const existing = this.abstractFilesByPath.get(path);
            if (existing) return existing;
            const parent = this.ensureFolder(parentPath(path), isTriggeringEvents);
            const abstractFile = isFolder ? new TFolder(this, path, parent) : new TFile(this, path, parent, stat);
            parent.children.push(abstractFile);
            this.keepInTree(abstractFile);
            if (isTriggeringEvents) this.trigger('create', abstractFile);
            return abstractFile;
        }

        ensureFolder(path, isTriggeringEvents) {
            if (path === '/' || path === '') return this.root;
            const existing = this.abstractFilesByPath.get(path);
            if (existing instanceof TFolder) return existing;
            return this.addAbstractFile(path, true, null, isTriggeringEvents);
        }

        removeAbstractFile(abstractFile, isTriggeringEvents) {
            if (abstractFile instanceof TFolder) {
                for (const child of abstractFile.children.slice()) this.removeAbstractFile(child, isTriggeringEvents);
            }
            if (abstractFile.parent) abstractFile.parent.children.remove(abstractFile);
            this.takeOutOfTree(abstractFile.path);
            if (isTriggeringEvents) this.trigger('delete', abstractFile);
        }

        /// After a write by a plugin: the file is created or updated in the tree, with the
        /// events Obsidian sends for it.
        reconcileWrittenPath(path, hostStat) {
            if (isHiddenPath(path)) return;
            const existing = this.abstractFilesByPath.get(path);
            const stat = statFromHost(hostStat);
            if (existing instanceof TFile) {
                if (stat) existing.stat = stat;
                this.trigger('modify', existing);
            } else if (!existing) {
                this.addAbstractFile(path, Boolean(hostStat && hostStat.isFolder), stat, true);
            }
        }

        reconcileRemovedPath(path) {
            const existing = this.abstractFilesByPath.get(path);
            if (existing) this.removeAbstractFile(existing, true);
        }

        reconcileMovedPath(oldPath, newPath) {
            const abstractFile = this.abstractFilesByPath.get(oldPath);
            if (!abstractFile) {
                if (!isHiddenPath(newPath)) this.reconcileChangedPaths([{ path: newPath, stat: null, isReloadNeeded: true }]);
                return;
            }
            if (isHiddenPath(newPath)) {
                this.removeAbstractFile(abstractFile, true);
                return;
            }
            const newParent = this.ensureFolder(parentPath(newPath), true);
            if (abstractFile.parent) abstractFile.parent.children.remove(abstractFile);
            newParent.children.push(abstractFile);
            abstractFile.parent = newParent;
            const movedFiles = [];
            const collect = (item) => { movedFiles.push(item); if (item instanceof TFolder) item.children.forEach(collect); };
            collect(abstractFile);
            const oldPaths = new Map(movedFiles.map((item) => [item, item.path]));
            for (const item of movedFiles) {
                this.takeOutOfTree(item.path);
                item.path = newPath + item.path.slice(oldPath.length);
                item.name = item.path.slice(item.path.lastIndexOf('/') + 1);
                if (item instanceof TFile) item.updateNameParts();
                this.keepInTree(item);
            }
            for (const item of movedFiles) this.trigger('rename', item, oldPaths.get(item));
        }

        /// Changes Graphite reports: other apps, Graphite's own editors, file providers.
        /// Each path comes with what is there now (nothing when it is gone).
        async reconcileChangedPaths(changes) {
            for (const change of changes) {
                const path = composedPath(change.path);
                if (isHiddenPath(path)) continue;
                const existing = this.abstractFilesByPath.get(path);
                // The revision a plugin read stays: a write based on that read must not
                // replace what changed since, even though the plugin was told of the change.
                if (!change.stat && !change.isReloadNeeded) {
                    if (existing) this.removeAbstractFile(existing, true);
                    continue;
                }
                let hostStat = change.stat;
                if (!hostStat) hostStat = (await hostBridge.send('vault.stat', { path })).stat;
                if (!hostStat) { if (existing) this.removeAbstractFile(existing, true); continue; }
                if (existing instanceof TFile && !hostStat.isFolder) {
                    const isOnlyTouched = existing.stat.mtime === hostStat.modified && existing.stat.size === hostStat.size;
                    existing.stat = statFromHost(hostStat);
                    // A sync reports every file it uploads, downloads or sets an attribute of. Obsidian tells
                    // plugins of a change when a file's size or date moved; a plugin that reads a file at
                    // each `modify` would otherwise read a whole folder again for nothing.
                    if (isOnlyTouched) runtime.app.metadataCache.readIfItWasInTheCloud(existing);
                    else this.trigger('modify', existing);
                } else if (existing && Boolean(hostStat.isFolder) !== (existing instanceof TFolder)) {
                    this.removeAbstractFile(existing, true);
                    this.addAbstractFile(path, hostStat.isFolder, statFromHost(hostStat), true);
                } else if (!existing) {
                    this.addAbstractFile(path, hostStat.isFolder, statFromHost(hostStat), true);
                    if (hostStat.isFolder) await this.addListedEntries({ folder: path }, true);
                }
            }
        }

        // Obsidian's public API.

        getName() { return this.vaultName; }
        getRoot() { return this.root; }
        getAbstractFileByPath(path) {
            return this.abstractFilesByPath.get(this.storedPath(path)) || null;
        }
        getAbstractFileByPathInsensitive(path) {
            const exact = this.getAbstractFileByPath(path);
            if (exact) return exact;
            const lowercasedPath = normalizePath(path).toLowerCase();
            for (const [knownPath, abstractFile] of this.abstractFilesByPath) { if (knownPath.toLowerCase() === lowercasedPath) return abstractFile; }
            return null;
        }
        getFileByPath(path) {
            const abstractFile = this.getAbstractFileByPath(path);
            return abstractFile instanceof TFile ? abstractFile : null;
        }
        getFolderByPath(path) {
            const abstractFile = this.getAbstractFileByPath(path);
            return abstractFile instanceof TFolder ? abstractFile : null;
        }
        /// A path for a new file that no file has yet: `Untitled.md`, then `Untitled 1.md`,
        /// … (undocumented; Templater names the notes it creates with it).
        getAvailablePath(pathWithoutExtension, extension) {
            const base = normalizePath(pathWithoutExtension);
            const suffix = extension ? '.' + extension : '';
            for (let number = 0; number < 100000; number += 1) {
                const candidate = (number === 0 ? base : base + ' ' + number) + suffix;
                if (!this.getAbstractFileByPathInsensitive(candidate)) return candidate;
            }
            throw new Error('Choose another name.');
        }
        getAllLoadedFiles() { return Array.from(this.abstractFilesByPath.values()); }
        getAllFolders(isIncludingRoot) {
            return Array.from(this.abstractFilesByPath.values()).filter((abstractFile) => abstractFile instanceof TFolder && (isIncludingRoot || !abstractFile.isRoot()));
        }
        getFiles() {
            return Array.from(this.abstractFilesByPath.values()).filter((abstractFile) => abstractFile instanceof TFile);
        }
        getMarkdownFiles() {
            return this.getFiles().filter((file) => file.extension === 'md');
        }
        static recurseChildren(folder, callback) {
            callback(folder);
            if (folder instanceof TFolder) for (const child of folder.children) Vault.recurseChildren(child, callback);
        }

        async read(file) { return this.adapter.read(this.pathOf(file)); }
        async cachedRead(file) { return this.adapter.read(this.pathOf(file)); }
        async readBinary(file) { return this.adapter.readBinary(this.pathOf(file)); }

        async create(path, data, options) {
            const normalizedPath = this.storedPath(path);
            if (this.abstractFilesByPath.has(normalizedPath)) throw new Error('File already exists.');
            const text = textFromData(data);
            await this.adapter.writeData(normalizedPath, Object.assign({ text }, writtenTimes(options)), { kind: 'absent' });
            const file = this.getFileByPath(normalizedPath);
            if (runtime.app && runtime.app.metadataCache.indexWrittenText) runtime.app.metadataCache.indexWrittenText(file, text);
            return file;
        }
        async createBinary(path, data, options) {
            const normalizedPath = this.storedPath(path);
            if (this.abstractFilesByPath.has(normalizedPath)) throw new Error('File already exists.');
            await this.adapter.writeData(normalizedPath, Object.assign({ base64: arrayBufferToBase64(data) }, writtenTimes(options)), { kind: 'absent' });
            return this.getFileByPath(normalizedPath);
        }
        async createFolder(path) {
            const normalizedPath = this.storedPath(path);
            if (this.abstractFilesByPath.has(normalizedPath)) throw new Error('Folder already exists.');
            await this.adapter.mkdir(normalizedPath);
            return this.getFolderByPath(normalizedPath);
        }
        async modify(file, data, options) {
            await this.adapter.write(this.pathOf(file), data, options);
            if (runtime.app && runtime.app.metadataCache.indexWrittenText) runtime.app.metadataCache.indexWrittenText(file, textFromData(data));
        }
        async modifyBinary(file, data, options) { await this.adapter.writeBinary(this.pathOf(file), data, options); }
        async append(file, data, options) { await this.adapter.append(this.pathOf(file), data, options); }
        async appendBinary(file, data, options) { await this.adapter.appendBinary(this.pathOf(file), data, options); }
        async process(file, transform, options) { return this.adapter.process(this.pathOf(file), transform, options); }
        async delete(file) {
            await hostBridge.send('vault.remove', { path: file.path, method: 'permanent', isRecursive: true, isFolderExpected: file instanceof TFolder });
            this.adapter.forgetRemovedPath(file.path);
        }
        async trash(file, isUsingSystemTrash) {
            await hostBridge.send('vault.remove', { path: file.path, method: isUsingSystemTrash ? 'system' : 'local' });
            this.adapter.forgetRemovedPath(file.path);
        }
        async rename(file, newPath) {
            const normalizedNewPath = this.storedPathForNewName(newPath);
            if (this.abstractFilesByPath.has(normalizedNewPath) && normalizedNewPath.toLowerCase() !== file.path.toLowerCase()) throw new Error('Destination file already exists!');
            await this.adapter.rename(this.pathOf(file), normalizedNewPath);
        }
        async copy(file, newPath) {
            const normalizedNewPath = this.storedPath(newPath);
            if (this.abstractFilesByPath.has(normalizedNewPath)) throw new Error('Destination file already exists!');
            await this.adapter.copy(this.pathOf(file), normalizedNewPath);
            return this.getAbstractFileByPath(normalizedNewPath);
        }
        getResourcePath(file) {
            return this.adapter.getResourcePath(file.path) + '?' + (file.stat ? file.stat.mtime : 0);
        }
        /// Obsidian's settings object (undocumented): `app.json` and `appearance.json` merged
        /// over Obsidian's defaults. Make.md reads the theme from it as it loads.
        get config() {
            return Object.assign({}, obsidianDefaultConfiguration, { cssTheme: '', theme: globalScope.document.body.hasClass('theme-dark') ? 'obsidian' : 'moonstone', baseFontSize: 16 }, this.appearanceConfiguration || {}, this.configuration);
        }
        /// Obsidian's settings from `.obsidian/app.json` and `.obsidian/appearance.json`
        /// (undocumented but widely used).
        getConfig(key) {
            if (Object.prototype.hasOwnProperty.call(this.configuration, key)) return this.configuration[key];
            const appearance = this.appearanceConfiguration || {};
            if (Object.prototype.hasOwnProperty.call(appearance, key)) return appearance[key];
            return Object.prototype.hasOwnProperty.call(obsidianDefaultConfiguration, key) ? obsidianDefaultConfiguration[key] : null;
        }
        /// Appearance settings Graphite shares are written through Graphite. `theme` (light,
        /// dark or the system's) is kept here only: Graphite's own appearance setting decides
        /// light or dark, and the page follows it.
        setConfig(key, value) {
            if (key === 'theme') {
                this.appearanceConfiguration = Object.assign({}, this.appearanceConfiguration, { theme: value });
                return;
            }
            if (graphiteWrittenAppearanceKeys.has(key)) {
                this.appearanceConfiguration = Object.assign({}, this.appearanceConfiguration, { [key]: value });
                hostBridge.notify('appearance.setConfig', { key, value });
                return;
            }
            // Other settings are Graphite's own: a plugin's change lasts until the plugins
            // restart, for the plugins that read it back, and is reported, without failing the
            // plugin (make.md, Linter).
            runtime.reportUnsupportedFeature('Changing Obsidian settings from a plugin (“' + key + '”)');
            if (value === undefined || value === null) delete this.configuration[key];
            else this.configuration[key] = value;
        }
    }

    // MARK: File manager

    class FileManager {
        constructor(app) {
            this.app = app;
            this.vault = app.vault;
        }

        getNewFileParent(sourcePath) {
            const location = this.vault.getConfig('newFileLocation') || 'root';
            if (location === 'current' && sourcePath) {
                const sourceFile = this.vault.getAbstractFileByPath(sourcePath);
                if (sourceFile && sourceFile.parent) return sourceFile.parent;
            }
            if (location === 'folder') {
                const folder = this.vault.getFolderByPath(this.vault.getConfig('newFileFolderPath') || '/');
                if (folder) return folder;
            }
            return this.vault.getRoot();
        }

        async renameFile(file, newPath) {
            // Graphite renames the file and rewrites links to it per the vault's
            // "Automatically update internal links" setting, as Obsidian does here.
            const normalizedNewPath = this.vault.storedPathForNewName(newPath);
            const path = file.path;
            await hostBridge.send('workspace.renameFile', { path, destinationPath: normalizedNewPath });
            // Graphite may have told of the move before it answered.
            if (file.path === normalizedNewPath && path !== normalizedNewPath) return;
            this.vault.adapter.moveRevisions(path, normalizedNewPath);
            this.vault.reconcileMovedPath(path, normalizedNewPath);
        }

        async trashFile(file) {
            await hostBridge.send('vault.remove', { path: file.path, method: 'vaultSetting' });
            this.vault.adapter.forgetRemovedPath(file.path);
        }

        /// Asks first unless "Confirm File Deletion" is off, and answers whether the file went.
        async promptForDeletion(file) {
            if (this.vault.getConfig('promptDelete') !== false && !(await this.isDeletionConfirmed(file))) return false;
            await this.trashFile(file);
            return true;
        }
        /// Older names of the same request (undocumented).
        async promptForFileDeletion(file) { return this.promptForDeletion(file); }
        async promptForFolderDeletion(folder) { return this.promptForDeletion(folder); }

        isDeletionConfirmed(file) {
            const destinations = {
                system: 'It goes to the trash, where it can be recovered.', local: 'It goes to the vault\'s .trash folder.',
                none: 'It is deleted for good. This cannot be undone.',
            };
            const holdsFiles = file instanceof TFolder && file.children.length > 0;
            return new Promise((resolve) => {
                let isConfirmed = false;
                const question = new exportedApi.ConfirmationModal(this.app);
                question.setTitle('Delete “' + file.name + '”?');
                question.setContent((holdsFiles ? 'The folder is not empty. ' : '') + (destinations[this.vault.getConfig('trashOption')] || destinations.system));
                question.addButton((button) => button.setButtonText('Delete').setDestructive().onClick(() => { isConfirmed = true; }));
                question.addCancelButton();
                question.setCloseCallback(() => resolve(isConfirmed));
                question.open();
            });
        }

        generateMarkdownLink(file, sourcePath, subpath, alias) {
            const { metadataCache } = this.app;
            // A file no Wikilink reaches, as one in a folder `C#` may be, gets a Markdown link, as Graphite writes one itself.
            const useMarkdownLinks = Boolean(this.vault.getConfig('useMarkdownLinks'))
                || !runtime.isWritableInWikilink(metadataCache.fileToLinktext(file, sourcePath, true));
            const linktext = metadataCache.fileToLinktext(file, sourcePath, !useMarkdownLinks);
            const subpathText = subpath || '';
            const isWithinNote = file.path === sourcePath && subpathText !== '';
            // A link, never an embed, whatever the file: as in Obsidian, the plugin adds the `!` it wants
            // (Importer embeds a database's base as `!` and this link).
            if (useMarkdownLinks) {
                const markdownPath = isWithinNote ? '' : encodeURI(linktext).replace(/\(/g, '%28').replace(/\)/g, '%29')
                    .replace(/#/g, '%23');
                return '[' + (alias || file.basename.replace(/`/g, "\\`")) + '](' + markdownPath + encodeURI(subpathText) + ')';
            }
            const target = isWithinNote ? subpathText : linktext + subpathText;
            // A name that differs from the link by its capitals alone is the link.
            if (alias && alias.toLowerCase() === target.toLowerCase()) return '[[' + alias + ']]';
            return '[[' + target + (alias ? '|' + alias : '') + ']]';
        }

        /// Where an attachment named `filename` goes for the note at `sourcePath`, from the
        /// vault's "Default location for new attachments", with a number added when taken.
        async getAvailablePathForAttachment(filename, sourcePath) {
            const configuredFolder = this.vault.getConfig('attachmentFolderPath') || '/';
            const sourceFolder = sourcePath ? parentPath(normalizePath(sourcePath)) : '/';
            let folder;
            if (configuredFolder === '/' || configuredFolder === '') folder = '';
            else if (configuredFolder === './' || configuredFolder === '.') folder = sourceFolder === '/' ? '' : sourceFolder;
            else if (configuredFolder.startsWith('./')) folder = normalizePath((sourceFolder === '/' ? '' : sourceFolder + '/') + configuredFolder.slice(2));
            else folder = normalizePath(configuredFolder);
            if (folder === '/') folder = '';
            const dotPosition = filename.lastIndexOf('.');
            const stem = dotPosition > 0 ? filename.slice(0, dotPosition) : filename;
            const extension = dotPosition > 0 ? filename.slice(dotPosition) : '';
            for (let suffix = 0; suffix < 100000; suffix += 1) {
                const candidateName = suffix === 0 ? stem + extension : stem + ' ' + suffix + extension;
                const candidatePath = folder ? folder + '/' + candidateName : candidateName;
                if (!(await this.vault.adapter.exists(candidatePath))) {
                    if (folder && !this.vault.getFolderByPath(folder) && !(await this.vault.adapter.exists(folder))) await this.vault.createFolder(folder);
                    return candidatePath;
                }
            }
            throw new Error('Choose another name.');
        }

        /// Obsidian's `processFrontMatter`: the frontmatter as an object, changed in place by
        /// `transform`, then written back (`yamlWithChanges`). An unchanged object leaves the note untouched, and a file that
        /// is no note is left alone, as in Obsidian: properties written into a canvas or a base would break it. Sentences or
        /// a list between two rules at the top of a note are its text: the properties go above them, where Obsidian writes
        /// over them.
        async processFrontMatter(file, transform, options) {
            if (file.extension !== 'md') return;
            await this.vault.adapter.process(this.vault.pathOf(file), (existingText) => {
                let information = getFrontMatterInfo(existingText);
                const written = information.exists ? parseYaml(information.frontmatter) : null;
                const isTextBetweenRules = Array.isArray(written) || (written !== null && typeof written !== 'object');
                if (isTextBetweenRules) information = { exists: false, frontmatter: '', from: 0, to: 0, contentStart: 0 };
                const frontmatter = isTextBetweenRules || !written ? {} : written;
                const before = JSON.stringify(frontmatter);
                transform(frontmatter);
                if (JSON.stringify(frontmatter) === before) return existingText;
                const lineEnding = /^[^\n]*\r\n/.test(existingText) ? '\r\n' : '\n';
                const yaml = runtime.yamlWithChanges(information.frontmatter, JSON.parse(before), frontmatter, lineEnding);
                // Without a property left the block goes, as in Obsidian.
                if (yaml.trim() === '') return existingText.slice(information.contentStart);
                if (information.exists) return existingText.slice(0, information.from) + yaml + existingText.slice(information.to);
                return '---' + lineEnding + yaml + '---' + lineEnding + existingText;
            }, options);
        }

        getAllProperties() {
            return this.app.metadataCache.getAllPropertyInfos();
        }
    }

    Object.assign(exportedApi, { TAbstractFile, TFile, TExternalFile, TFolder, Vault, DataAdapter, CapacitorAdapter, FileSystemAdapter, FileManager });
    runtime.isHiddenPath = isHiddenPath;
    runtime.parentPath = parentPath;
})(globalThis);
