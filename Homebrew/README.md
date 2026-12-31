# Graphite for Homebrew

This is the Homebrew tap of [Graphite](https://github.com/Graphite-Note/Graphite), a native note-taking app for Markdown notes and PDFs. A tap is a list of install recipes that Homebrew reads. The recipes here download the notarized Mac app and the notarized `graphite` command from Graphite's GitHub releases. Either works without the other.

Both need a Mac with Apple silicon and macOS 26 or later.

## The `graphite` command

It checks and changes Obsidian and Graphite vaults from Terminal, scripts and AI agents. [How to use it](https://github.com/Graphite-Note/Graphite/blob/main/Docs/Agent-CLI.md).

```bash
brew install graphite-note/tap/graphite-cli
```

The formula also installs Tab completion of the commands, their options and paths for zsh, bash and fish, from version 0.1.2 on. The shell has to read [Homebrew's completions](https://docs.brew.sh/Shell-Completion).

Updating, after `brew update`:

```bash
brew upgrade graphite-cli
```

Removing:

```bash
brew uninstall graphite-cli
```

Its index of each vault stays in `~/Library/Caches/graphite-command-line` and can be deleted at any time.

## The Mac app

### Install

```bash
brew install --cask graphite-note/tap/graphite
```

The full name matters: it adds this tap and tells Homebrew to trust this one recipe. Since version 6, Homebrew refuses recipes from other people's taps until they are trusted, so `brew tap graphite-note/tap` followed by `brew install --cask graphite` stops with "Refusing to load cask".

### Update

Graphite does not update itself when it comes from Homebrew.

```bash
brew update
```

```bash
brew upgrade --cask graphite
```

Homebrew quits Graphite before it replaces the app and opens it again afterwards.

### Remove

```bash
brew uninstall --cask graphite-note/tap/graphite
```

This removes the app and keeps its settings. To remove the settings and caches too:

```bash
brew uninstall --zap --cask graphite-note/tap/graphite
```

Neither command deletes notes. Vaults stay where they are, in iCloud Drive too, and so do unsaved drafts, recovery copies, saved signatures and an edited copy of the Guide, in `~/Library/Containers/com.graphite.study`. Delete that folder in Finder only if nothing in it is needed.

### Changing between Homebrew, the App Store and TestFlight

All of them install the same app, `Graphite.app`, in Applications, so a Mac has one copy at a time. If one is already there, Homebrew stops with "It seems there is already an App" and changes nothing.

1. Quit Graphite.
2. Remove the copy that is installed: with the first command under Remove if it came from Homebrew, otherwise by moving Graphite from Applications to the Trash.
3. Install the other one.

Both copies use the same settings folder. macOS may ask once whether Graphite may use the data of the earlier copy, and Graphite may ask for a vault's folder again. Open it with Open Folder as Vault. The notes are not affected.
