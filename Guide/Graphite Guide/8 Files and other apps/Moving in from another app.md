# Moving in from another app

Your notes don't have to stay behind. Get them out of the old app, hand them to Graphite, and they become ordinary Markdown notes with their files, tags, dates and links.

Coming from Notion, Goodnotes, Notability or Obsidian? They have pages of their own: [[Moving in from Notion]], [[Moving in from Goodnotes and Notability]], [[What Graphite opens]].

## Step 1: get your notes out of the old app

Find yours in the list. You only need that one line.

- **Apple Notes**: ⟦mac: nothing to export. Quit Notes, and see *Apple Notes* below.⟧⟦iphone ipad duo: this one is easiest on a Mac, see *Apple Notes* below.⟧
- **Evernote**: on a computer, open a notebook's menu, choose **Export** and the format **ENEX**. Each notebook gives one `.enex` file.
- **OneNote**: in OneNote on Windows, choose **File** › **Export** › **Section** › **OneNote 2010-2016 Section**, once for each section. Take a section's password off first.
- **Bear**: in Bear on the Mac, choose **File** › **Backup Notes**. You get one `.bear2bk` file.
- **Google Keep**: at `takeout.google.com`, select **Keep** alone and make the export. Google gives you a `.zip` file.
- **Apple Journal**: in the Settings app, open **Apps** › **Journal** and choose **Export All Entries**.
- **Roam Research**: in the **•••** menu, choose **Export All** and the format **JSON**.
- **Logseq**: nothing to export. You need the graph's own folder, the one that holds `journals` and `pages`.
- **Tomboy or Gnote**: nothing to export. You need the folder that holds the `.note` files.
- **Airtable**: at `airtable.com/create/tokens`, make a token with the scopes `data.records:read` and `schema.bases:read`, and add your bases under **Access**.
- **Anything else**: if it can save Markdown, HTML or CSV files, that will do. A CSV file becomes a base with a note for each row.

⟦iphone ipad duo: Made the export on a computer? Put it in iCloud Drive, and you will find it in the Files app here.

⟧## Step 2: bring them in

1. Choose ⟦iphone: **•••** › **New…** › **Import from Another App** in your files⟧⟦ipad: **New** › **Import from Another App**⟧⟦duo: **New** › **Import from Another App** (closed: **•••** › **New…** in your files)⟧⟦mac: File › **Import from Another App…**⟧.
2. Under **From**, pick the app you come from. The sheet repeats the steps for it, so you don't have to remember them.
3. Choose **Choose Export…** and pick what you got in step 1. Several files at once are fine. For Airtable, paste the token instead.

Everything goes into a new folder with the old app's name, and nothing already in the vault is changed. You can keep working while it runs.

At the end, **Open the Import Report** shows what was simplified or left out. Read it once: it is your list of things to check.

## Apple Notes

⟦mac: Notes has no export that keeps everything, so Graphite reads the folder where the Mac keeps your notes. It only reads it.

1. Quit Notes.
2. In Graphite, choose File › **Import from Another App…** and pick **Apple Notes** under **From**.
3. Choose **Choose Export…** and, in the window that opens, press ⇧⌘G, type `~/Library/Group Containers` and press Return.
4. Choose the folder `group.com.apple.notes`.⟧⟦iphone ipad duo: Notes has no export that keeps everything, so Graphite reads the folder where a Mac keeps your notes. If you have Graphite on a Mac, import there, into a vault in iCloud Drive, and the notes show up here too.

Without Graphite on the Mac, copy the folder instead: quit Notes on the Mac, choose Go › **Go to Folder…** in the Finder, type `~/Library/Group Containers`, and copy the folder `group.com.apple.notes` to iCloud Drive. Then choose that copy in step 2.⟧

Locked notes stay where they are. The report names them, so you can unlock those in Notes and copy them over by hand.

**Turn it off.** Don't need this any more? Switch it off in Settings › ⟦iphone duo: Features⟧⟦ipad mac: Core Plugins⟧ › **Import from Other Apps**.

Next: [[Backups]].
