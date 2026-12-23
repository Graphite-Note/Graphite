'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRuntime } = require('../support/runtime-harness');

function pressKey(harness, key, modifierFlags) {
    const event = new harness.window.KeyboardEvent('keydown', Object.assign({ key, bubbles: true, cancelable: true }, modifierFlags));
    harness.window.document.dispatchEvent(event);
    return event;
}

test('Scope runs a handler registered with Mod when Command is pressed', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Scope } = harness.obsidian;
        const scope = new Scope();
        let callCount = 0;
        scope.register(['Mod'], 'Enter', () => { callCount += 1; return false; });
        const event = new harness.window.KeyboardEvent('keydown', { key: 'Enter', metaKey: true, cancelable: true });
        assert.equal(scope.handleKeyEvent(event), true);
        assert.equal(callCount, 1);
        assert.equal(event.defaultPrevented, true);
    } finally {
        harness.close();
    }
});

test('Scope matches Mod together with other modifiers in any order', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Scope } = harness.obsidian;
        const scope = new Scope();
        let callCount = 0;
        scope.register(['Shift', 'Mod'], 'k', () => { callCount += 1; return false; });
        scope.handleKeyEvent(new harness.window.KeyboardEvent('keydown', { key: 'K', metaKey: true, shiftKey: true, cancelable: true }));
        assert.equal(callCount, 1);
        scope.handleKeyEvent(new harness.window.KeyboardEvent('keydown', { key: 'K', metaKey: true, cancelable: true }));
        assert.equal(callCount, 1, 'Command alone is not Command and Shift');
    } finally {
        harness.close();
    }
});

test('Scope keeps Ctrl and Meta apart from Mod', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Scope } = harness.obsidian;
        const scope = new Scope();
        const pressed = [];
        scope.register(['Ctrl'], 'Enter', () => { pressed.push('Ctrl'); return false; });
        scope.register(['Meta'], 'Enter', () => { pressed.push('Meta'); return false; });
        scope.handleKeyEvent(new harness.window.KeyboardEvent('keydown', { key: 'Enter', ctrlKey: true, cancelable: true }));
        scope.handleKeyEvent(new harness.window.KeyboardEvent('keydown', { key: 'Enter', metaKey: true, cancelable: true }));
        assert.deepEqual(pressed, ['Ctrl', 'Meta']);
    } finally {
        harness.close();
    }
});

test('A modal runs its Mod+Enter handler when Command-Return is pressed', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Modal } = harness.obsidian;
        const modal = new Modal(harness.app);
        let submitCount = 0;
        modal.scope.register(['Mod'], 'Enter', () => { submitCount += 1; return false; });
        modal.open();
        const event = pressKey(harness, 'Enter', { metaKey: true });
        assert.equal(submitCount, 1);
        assert.equal(event.defaultPrevented, true);
        modal.close();
    } finally {
        harness.close();
    }
});

test('The first handler registered for a key answers it alone, and one put first comes before it', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Scope } = harness.obsidian;
        const heard = [];
        const outer = new Scope();
        outer.register([], 'Enter', () => { heard.push('outer'); });
        const scope = new Scope(outer);
        scope.register(null, null, () => { heard.push('every key'); });
        scope.register([], 'Enter', () => { heard.push('first'); });
        scope.register([], 'Enter', () => { heard.push('second'); return false; });
        const press = (key, flags) => scope.handleKeyEvent(new harness.window.KeyboardEvent('keydown', { key, cancelable: true, ...flags }));
        assert.equal(press('Enter'), false);
        assert.deepEqual(heard.splice(0), ['every key', 'first']);
        scope.keys.unshift(scope.keys.pop());
        assert.equal(press('Enter'), true);
        assert.deepEqual(heard.splice(0), ['second']);
        scope.register(['Alt'], 'k', () => { heard.push('Option K'); return false; });
        press('˚', { altKey: true, keyCode: 75 });
        assert.deepEqual(heard, ['every key', 'Option K'], 'Option makes another character of the key');
    } finally {
        harness.close();
    }
});

test('Keys go to the suggestions of a field before the window it is in, and to the window again after', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Modal, AbstractInputSuggest } = harness.obsidian;
        class FolderSuggest extends AbstractInputSuggest {
            getSuggestions(query) { return ['Work', 'Home'].filter((folder) => folder.startsWith(query)); }
            renderSuggestion(folder, element) { element.setText(folder); }
            selectSuggestion(folder) {
                this.setValue(folder);
                this.textInputEl.trigger('input');
                this.close();
            }
        }
        const { document } = harness.window;
        const modal = new Modal(harness.app);
        const submitted = [];
        const field = modal.contentEl.createEl('input', { type: 'text' });
        modal.scope.register([], 'Enter', () => { submitted.push(field.value); return false; });
        modal.open();
        new FolderSuggest(harness.app, field);
        const list = () => document.querySelector('.suggestion-container');
        field.focus();
        field.value = 'W';
        field.trigger('input');
        assert.notEqual(list(), null);
        pressKey(harness, 'Enter');
        await new Promise((resolve) => setImmediate(resolve));
        assert.deepEqual([field.value, submitted.length], ['Work', 0], 'Return takes the suggestion, not the window');
        assert.equal(list(), null, 'the list closed by the plugin stays closed');

        field.trigger('input');
        pressKey(harness, 'Escape');
        assert.deepEqual([list(), modal.isOpen], [null, true], 'Escape closes the list alone');
        pressKey(harness, 'Enter');
        assert.deepEqual(submitted, ['Work']);
        pressKey(harness, 'Escape');
        assert.equal(modal.isOpen, false);
        assert.equal(harness.app.keymap.scopes.length, 0);
    } finally {
        harness.close();
    }
});

test('Suggestions a plugin draws itself hear the keys while their scope is pushed, however often it was', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const scope = new harness.obsidian.Scope();
        let count = 0;
        scope.register([], 'ArrowDown', () => { count += 1; return false; });
        harness.app.keymap.pushScope(scope);
        harness.app.keymap.pushScope(scope);
        assert.equal(pressKey(harness, 'ArrowDown').defaultPrevented, true);
        assert.equal(count, 1);
        harness.app.keymap.popScope(scope);
        assert.equal(pressKey(harness, 'ArrowDown').defaultPrevented, false);
        assert.equal(count, 1);
    } finally {
        harness.close();
    }
});

test('A plugin\'s view hears the keys pressed in it', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { ItemView, Scope } = harness.obsidian;
        const { workspace } = harness.app;
        const heard = [];
        class BoardView extends ItemView {
            constructor(leaf) {
                super(leaf);
                this.scope = new Scope(this.app.scope);
                this.scope.register([], 'n', () => { heard.push('new card'); return false; });
            }
            getViewType() { return 'board'; }
        }
        const leaf = workspace.createPluginLeaf('tab');
        await leaf.open(new BoardView(leaf));
        harness.window.document.body.appendChild(leaf.containerEl);
        const press = (element) => element.dispatchEvent(new harness.window.KeyboardEvent('keydown', { key: 'n', bubbles: true, cancelable: true }));
        assert.equal(press(leaf.view.contentEl), false);
        assert.equal(press(harness.window.document.body), true);
        assert.deepEqual(heard, ['new card']);
    } finally {
        harness.close();
    }
});

test('A list of suggestions goes with the options it belongs to', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { SettingTab, AbstractInputSuggest } = harness.obsidian;
        class WordSuggest extends AbstractInputSuggest {
            getSuggestions() { return ['One']; }
        }
        let field = null;
        let hasLeft = false;
        class ExampleTab extends SettingTab {
            display() {
                field = this.containerEl.createEl('input', { type: 'text' });
                field.addEventListener('blur', () => { hasLeft = field.isConnected; });
                new WordSuggest(this.app, field);
            }
        }
        const tab = new ExampleTab(harness.app);
        harness.window.GraphitePluginRuntime.pluginSurface.showSettingTab(tab, 'Example');
        field.focus();
        assert.notEqual(harness.window.document.querySelector('.suggestion-container'), null);
        harness.window.GraphitePluginRuntime.pluginSurface.hideSettingTab();
        assert.equal(hasLeft, true, 'the field is let go of before it is taken away');
    } finally {
        harness.close();
    }
});

/// A window with a text field whose suggestions `getSuggestions` gives; `heard` lists the keys the window itself heard.
function openFormWithSuggestions(harness, getSuggestions) {
    const { Modal, AbstractInputSuggest } = harness.obsidian;
    class WordSuggest extends AbstractInputSuggest {
        getSuggestions(query) { return getSuggestions(query); }
        renderSuggestion(word, element) { element.setText(word); }
    }
    const modal = new Modal(harness.app);
    const heard = [];
    modal.scope.register([], 'Enter', () => { heard.push('Enter'); return false; });
    modal.open();
    const field = modal.contentEl.createEl('input', { type: 'text' });
    const otherField = modal.contentEl.createEl('input', { type: 'text' });
    new WordSuggest(harness.app, field);
    return { modal, field, otherField, heard, list: () => harness.window.document.querySelector('.suggestion-container') };
}

test('Escape and Return that belong to characters being composed close no window and send no form', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { modal, heard } = openFormWithSuggestions(harness, () => []);
        for (const key of ['Escape', 'Enter']) {
            assert.equal(pressKey(harness, key, { isComposing: true }).defaultPrevented, false);
            assert.equal(pressKey(harness, key, { keyCode: 229 }).defaultPrevented, false);
        }
        assert.deepEqual([modal.isOpen, heard], [true, []]);
        pressKey(harness, 'Escape');
        assert.equal(modal.isOpen, false);
    } finally {
        harness.close();
    }
});

test('Suggestions that come after the field was left do not show and keep no keys', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        let answer = null;
        const { field, otherField, heard, list } = openFormWithSuggestions(harness, () => new Promise((resolve) => { answer = resolve; }));
        field.focus();
        otherField.focus();
        answer(['late']);
        await new Promise((resolve) => setImmediate(resolve));
        assert.equal(list(), null);
        pressKey(harness, 'Enter');
        assert.deepEqual(heard, ['Enter']);
    } finally {
        harness.close();
    }
});

test('Suggestions close as their field is left, and soon after it was taken off the page', async (context) => {
    const harness = await startRuntime({ files: {} });
    try {
        const { modal, field, otherField, list } = openFormWithSuggestions(harness, () => ['One']);
        field.focus();
        const row = list().querySelector('.suggestion-item');
        assert.equal(row.dispatchEvent(new harness.window.MouseEvent('mousedown', { bubbles: true, cancelable: true })), false, 'a click on a row leaves the keyboard in the field');
        otherField.focus();
        assert.equal(list(), null);
        const hearing = () => harness.app.keymap.scopes.map((scope) => scope === modal.scope).join();
        assert.equal(hearing(), 'true', 'the window alone hears the keys');

        // No blur comes from a field that is removed with the keyboard in it, here as in WebKit.
        let check = null;
        context.mock.method(harness.window, 'setInterval', (callback) => { check = callback; return 1; });
        field.focus();
        check();
        assert.notEqual(list(), null);
        modal.contentEl.empty();
        assert.notEqual(list(), null);
        check();
        assert.equal(list(), null);
        assert.equal(hearing(), 'true');
    } finally {
        harness.close();
    }
});

test('A key a plugin registers for the whole app is heard with no window open', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        let count = 0;
        harness.app.scope.register(['Mod'], 'j', () => { count += 1; return false; });
        assert.equal(pressKey(harness, 'j', { metaKey: true }).defaultPrevented, true);
        assert.equal(count, 1);
    } finally {
        harness.close();
    }
});

test('A window over a form takes the keyboard from its field and gives it back, unless the plugin goes on to another window', async () => {
    const harness = await startRuntime({ files: {} });
    try {
        const { Modal } = harness.obsidian;
        const { document } = harness.window;
        const form = new Modal(harness.app);
        form.open();
        const field = form.contentEl.createEl('input', { type: 'text' });
        field.focus();
        const question = new Modal(harness.app);
        question.open();
        assert.equal(document.activeElement, document.body, 'letters do not go into the field below');
        question.close();
        assert.equal(document.activeElement, field);

        const next = new Modal(harness.app);
        question.onClose = () => next.open();
        question.open();
        question.close();
        assert.equal(document.activeElement, document.body);
        next.close();
        form.close();
        assert.equal(harness.app.keymap.scopes.length, 0);
    } finally {
        harness.close();
    }
});
