# App Review: what the first App Store release needs: TODO

Created: 2026-12-31.

## Request

Requested 2026-12-31: publish Graphite on the App Store once the running work is done, and first prepare the privacy policy and a way to report community plugins. The product page itself (pictures, description, keywords) has its own record.

## What Apple asks for

Read in the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) on 2026-12-31:

- 5.1.1 (i): a link to the privacy policy in App Store Connect and within the app.
- 4.7: plug-ins that are not in the binary are allowed as HTML5 and JavaScript. The app answers for them: it needs a way to filter objectionable material, to report content and to act on reports (4.7.1), consent before data is shared with a plug-in (4.7.3), an index with links to all of them (4.7.4), and a way to identify and restrict software above the app's age rating (4.7.5).

## Decisions

- Decided 2026-12-31: the privacy policy is `PRIVACY.md` in this repository, read on GitHub. It has a public history and needs no website.
- Decided 2026-12-31: a report is a form on GitHub, filled in with the plugin's name, identifier and installed version. Nothing is sent by the app, and the person sees everything before sending it. It needs a GitHub account.
- Decided 2026-12-31: questions about privacy go to GitHub's issues, the only contact the policy gives.

## 1. Privacy policy

Issue: [#668](https://github.com/Graphite-Note/Graphite/issues/668)

- [x] `PRIVACY.md`, written from the app's code: what stays on the device, each permission, each feature that uses the internet and what it sends. Settings › General › About links to it. Done 2026-12-31: `ProjectAddresses.privacyPolicy` and the link, tested in `CommunityPluginReportTests`, seen on an iPhone simulator. The address opens once the file is on `main`.
- [x] The policy's address and the App Privacy answers in App Store Connect. Done 2027-01-01: the address of `PRIVACY.md` on `main` is set for the app, and App Privacy is published with Data Not Collected.
- ~~A private address for questions about privacy.~~ Dropped 2026-12-31: GitHub is enough.
- [x] The lines about PostgreSQL Mirror taken out of `PRIVACY.md`. Done 2027-01-01: the app has had no mirror since TestFlight version 76, and the first App Store version comes without it.

## 2. Community plugins

Issue: [#669](https://github.com/Graphite-Note/Graphite/issues/669)

- [x] Report on each installed plugin, and Report Plugin and View on GitHub on each plugin of the browser. Done 2026-12-31: `CommunityPluginReport`, `CommunityPluginAboutMenu` and the form `plugin_report.yml`, tested in `CommunityPluginReportTests` (8), seen on an iPhone and an iPad simulator with iOS 26.5. Report Plugin was followed on the iPhone as far as GitHub's sign-in. The filled-in form itself can be checked only once it is on `main`.
- [x] Settings, the browser and the question before plugins run say that Graphite does not check plugins and that they have no age rating. Done 2026-12-31: seen in Settings and the browser on an iPhone and an iPad simulator. The question is covered by a test only.
- [ ] A list of refused plugins, read from this repository like `Plugins/graphite-plugins.json`, so that a reported plugin can be taken out of the browser without a new version of the app.
- [ ] The age rating in App Store Connect answered with plugins and web pages in notes in mind, and whether 4.7.5 also needs an age check before plugins are turned on.
- [x] Notes for App Review: what community plugins are, that they are off until turned on, and how to try one. Done 2027-01-01: in the App Review notes of iOS 1.0.3 and macOS 1.0.3 in App Store Connect.
