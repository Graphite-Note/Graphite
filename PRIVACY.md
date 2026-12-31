# Graphite privacy policy

Last updated: 31 December 2026. It covers Graphite for iPad, iPhone and Mac, listed as Graphite Note on the App Store and made by Bahey Shalash.

## In short

- Graphite collects no data about you. It has no account, no advertising, no analytics and no tracking.
- There is no Graphite server. Notes, PDFs, drawings and recordings stay in the folders you choose.
- Graphite connects to the internet only for the features listed below. Those requests go straight from your device to the service named.

## Your files

A vault is an ordinary folder on your device, in iCloud Drive or with another file provider you choose. If the folder is synced, its provider handles the files under its own privacy policy: Apple's for iCloud Drive.

Graphite keeps a search index, earlier versions of notes (File Recovery), settings and caches in its own storage on your device. Deleting the app removes its own storage from an iPad or iPhone. It does not delete vaults kept in other places.

## What Graphite asks permission for

You can refuse each of these, or withdraw it later in the system's settings. Nothing in this table is sent to the developer.

| Permission | What it is used for |
| --- | --- |
| Camera | Recording video, taking photos for notes and scanning documents. The results are saved in your vault. |
| Microphone | Recording audio and video, saved in your vault. |
| Photos | Saving pictures from Graphite to your photo library. |
| Calendars and reminders | Showing events beside daily notes, making notes from them, and copying dated notes or tasks you choose to Calendar or Reminders. If those sync, their provider receives the copies. |
| Location | Centering a map on where you are. Graphite does not store it. |
| Local network | Pages and pictures your notes show from servers on your own network, community plugins that connect to such servers, and a PostgreSQL server you set up, in versions with PostgreSQL Mirror. |

Transcripts of recordings are made on your device. Apple may provide the speech model for your language as a download.

## When Graphite connects to the internet

As with any web request, the service contacted sees your IP address and what was asked for.

| Feature | Who is contacted | What is sent |
| --- | --- | --- |
| Web content in a note, such as a picture, icon, video or web page | The site the note names, and YouTube for its videos | The request for that content. It can load as soon as the note is shown. Web pages in notes can keep cookies, as in a browser. |
| Titles and previews of links | The linked site | The request for the page |
| Maps and place search | Apple, or the map server a base names | The area shown and the words searched for |
| Add-ons, the guide and its videos, themes, and the list of community plugins | GitHub | The request for the files |
| Import from Notion or Airtable | The service you import from | The access token you enter and requests for your content. The token is kept in the system's keychain. |
| PostgreSQL Mirror, in versions that have it, off until you set it up | The server you name | The content of the vault you mirror. The password is kept in the system's keychain. |
| Community plugins, off until you turn them on | Whatever the plugin contacts | Whatever the plugin sends. See below. |

## Community plugins

Community plugins are made by other people. A plugin you turn on can read and change every file in the vault and send data over the internet. This policy does not cover what a plugin does. Read its developer's own policy, and turn on only plugins you trust. You can report a plugin from Settings › Community Plugins.

## Crashes and diagnostics

Graphite keeps small records of crashes and freezes on your device and does not send them. If you allow Apple to share crash data with developers, or send feedback through TestFlight, Apple passes that report to the developer. It is used only to fix problems.

## Reports you send

Reporting a problem or a plugin opens a form on GitHub. Nothing is sent until you submit it there. What you submit is public and handled under GitHub's privacy policy.

## Children

Graphite collects no data from anyone, children included.

## Changes and questions

Changes are published on this page, and its earlier versions stay in the [page's history](https://github.com/Graphite-Note/Graphite/commits/main/PRIVACY.md). Questions can be asked in [Graphite's issues on GitHub](https://github.com/Graphite-Note/Graphite/issues), which are public.
