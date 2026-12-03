# Graphite's own folder in iCloud Drive: implementation TODO

Created: 2026-12-03.

Status: 2026-12-03, section 1 done ([#311](https://github.com/Graphite-Note/Graphite/issues/311)); section 2 ([#312](https://github.com/Graphite-Note/Graphite/issues/312)) needs a signed-in iPhone, iPad and Mac.

## Request

Asked 2026-12-03, with a screenshot of the iPhone's Settings › Apple Account › iCloud › Apps Syncing to iCloud Drive listing Books, Preview, Obsidian and WhatsApp: "why is Graphite not there?", then "Yes, add it" to giving Graphite a container of its own.

That list shows apps that own an iCloud Drive container. Obsidian has one, which is the "Obsidian" folder in iCloud Drive. Graphite had none: the iOS build carried no entitlements and the Mac's had no iCloud key, so Graphite only reached iCloud Drive through a folder the user picked in Files or Finder.

## What exists today (2026-12-03)

- A vault's saved place (`VaultLocation`, `Sources/GraphiteCore/VaultList.swift`) is either a bookmark of a picked folder or a path inside Graphite's Documents folder ("On My iPad › Graphite", iOS only).
- New Vault (`NewVaultForm`, `Sources/GraphiteUI/VaultSwitcher.swift`) creates the folder in Graphite's Documents folder or in a picked folder; on the Mac a folder has to be picked, because the Mac hides an app's Documents folder.
- `VaultLocator` (`Sources/GraphiteApple/FolderAccess.swift`) makes and resolves those places.

## Decisions

- The container is `iCloud.com.graphite.study`, shown in iCloud Drive as "Graphite" (`NSUbiquitousContainers`, public, folders at any depth), on iOS, iPadOS and the Mac (default, 2026-12-03).
- A vault in Graphite's iCloud Drive folder is saved by its path inside that folder, not by a bookmark, so every device finds it in its own copy of the container (default, 2026-12-03).
- New Vault offers "iCloud Drive › Graphite" first and chooses it when iCloud Drive is available, as Obsidian's "Store in iCloud" does; "On My iPad › Graphite" and any picked folder stay (default, 2026-12-03).
- Nothing is moved: vaults already open stay where they are.

## 1. Graphite's iCloud Drive folder

Issue: [#311](https://github.com/Graphite-Note/Graphite/issues/311)

- [x] The iCloud Documents entitlement (`com.apple.developer.icloud-container-identifiers`, `icloud-services` CloudDocuments, `ubiquity-container-identifiers`) on the iOS and Mac builds, and the container declared in `App/Info.plist` (`NSUbiquitousContainers`), so iCloud Drive shows a Graphite folder and Settings lists Graphite under Apps Syncing to iCloud Drive. Done 2026-12-03: `App/Graphite-iOS.entitlements` (new; the iOS and simulator SDKs sign with it), the three keys added to `App/Graphite.entitlements`, and `NSUbiquitousContainers` in `App/Info.plist` (public, named Graphite, folders at any depth). Tests: `GraphiteEntitlementsTests` (the Mac set, the iOS set, the container declaration), `InfoPropertyListDeclarationsTests`.
- [x] A vault place in Graphite's iCloud Drive folder (`VaultLocation.Anchor.applicationICloudDocuments`), resolved off the main thread, with a plain error when iCloud is signed out or iCloud Drive is off for Graphite. A folder picked inside Graphite's iCloud folder (Open Folder as Vault, or Choose Folder… in New Vault) is bookmarked as any other: nothing may be awaited before a pick joins the vault-switch queue (`VaultSwitchQueueTests`), and a bookmark serves this device's list as well. Done 2026-12-03: `ApplicationICloudFolder` (GraphiteApple) finds the container's Documents folder with `url(forUbiquityContainerIdentifier:)` in a detached task and creates it; `VaultLocator.access` and `createVaultFolder` take the new anchor; a missing folder throws `GraphiteError.applicationICloudFolderUnavailable`. Tests: `VaultLocatorTests` (made at the top and in a subfolder, found again in another device's copy, a folder beside it bookmarked, the error), also run hosted in an iPad simulator (iPad Air 13-inch (M4), 7 of 7).
- [x] New Vault offers iCloud Drive › Graphite, On My iPad › Graphite (iOS) and a chosen folder, iCloud first when available; the Mac gets a default place for the first time. Done 2026-12-03: `NewVaultPlace` and a Location picker in `NewVaultForm`; the form asks `WorkspaceModel.isApplicationICloudFolderAvailable()` when it appears. Tests: `NewVaultPlaceTests`, `PhoneWelcomeAndHomeTests` (the iPhone's line for each place), `UiWorkspaceModelFixTests`. Seen in the iPad simulator without an iCloud account: Location shows On My iPad › Graphite with Choose Folder… and the earlier footer. The iCloud choice itself needs a signed-in device (section 2).
- [x] The vault list names the place "iCloud Drive › Graphite › …". Done 2026-12-03: `VaultList.readableLocation` names the anchor iCloud Drive › Graphite › …, and a bookmarked folder inside the container (`iCloud~com~graphite~study`) the same way. Test: `VaultListTests.testLocationsReadAsTheFilesApp`.
- [x] Tests: locator tests for creating and reopening a vault in the iCloud folder (a temporary folder stands for it), the saved format of the new place, and its readable name. Done 2026-12-03: the classes named above, `VaultListPersistedFormatTests.testVaultInGraphitesICloudFolderIsStoredByItsAnchorAndPath`, and the full Mac package suite (Read Aloud, speech, dictation, audio and recording left out).

## 2. Checked on devices

Issue: [#312](https://github.com/Graphite-Note/Graphite/issues/312)

- [x] Signed builds for iOS and the Mac carry the entitlement (the App ID and container registered by automatic signing). Done 2026-12-03: Release builds for a generic iOS device and for the Mac with `-allowProvisioningUpdates`; automatic signing added iCloud to the App ID `com.graphite.study` and the container `iCloud.com.graphite.study` (the iOS profile lists it for Development and Production), and `codesign -d --entitlements` shows the three keys in both apps.
- [ ] On an iPhone or iPad: Graphite appears in Apps Syncing to iCloud Drive, Files shows iCloud Drive › Graphite, and a vault created there opens.
- [ ] On the Mac: Finder shows iCloud Drive › Graphite, a vault made there opens, and a vault made on the iPad or iPhone is in that folder and opens with Open Folder as Vault.
- [ ] Signed out of iCloud, or with iCloud Drive off for Graphite: New Vault does not offer the iCloud place, and a vault kept there says why it can't open.
