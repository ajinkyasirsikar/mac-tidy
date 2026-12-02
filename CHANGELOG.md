# What's new

## 1.2 — 2 December 2026

- **Old `node_modules` folders now go to the Trash** instead of being deleted, as the user guide always said. They're offered only if **no** file in the project changed in 90 days; before, only `package.json` and the folder's own date were checked, so a project still in use could be listed.
- **Safer updates:** after unzipping, Mac Tidy checks that the app inside really is the version `latest.json` promised and is newer than yours. The signature covers the zip but not the version number, so an older signed release could otherwise have been passed off as new.
- **Uninstall Apps no longer catches a sibling app's files.** Files named `<app ID>.something` count as leftovers only if the ID has 3+ parts and no other installed app owns that name (uninstalling `com.dev.app` no longer lists `com.dev.app.pro`'s settings).
- **Fixed:** after an automatic update, Phone Tidy kept showing the old Mac Tidy version. The status launch agent no longer stores a version number; it's rewritten on update, and on first launch for anyone who already had the switch on.

## 1.1 — 1 December 2026

- **Show Status on iPhone** (off by default). The Phone Tidy iPhone app's "Your Mac" card can now show this Mac's free space, CPU, memory, and the last clean over your Wi-Fi. It's read-only: only numbers and the Mac's name are announced, and nothing can be changed from the phone. Format: [docs/phone-tidy-status.md](docs/phone-tidy-status.md).
- Mac Tidy now saves the date and size of each clean as `last_run.json` for the status card.
- Fixed: the status announcer couldn't read the last-clean file (`plutil` can't read JSON).

## 1.0 — November 2026

First public release.

- **Large & Old Files:** files over 500 MB, and files over 100 MB not opened in a year.
- **Uninstall Apps:** shows each app's leftovers. Exact-bundle-ID files are ticked; name-only matches and orphan guesses are not. Apple, background, menu bar and sync apps are never listed.
- **Scan & Clean:** developer files, old `node_modules`, old installers, package caches, logs, app caches (listed last, with a note), and Time Machine local snapshots. Nothing is pre-ticked.
- **Menu Bar Monitor:** CPU, memory, disk and the busiest apps, kept under 120 MB.
- **Weekly Auto-Clean:** logs, Xcode build products and download caches only.
- **Privacy mode:** no Full Disk Access, and folder and app-control access is reset when you quit.
- **Signed automatic updates** from GitHub Releases.
- Native checkbox windows that follow light or dark mode, don't float above other apps, and support ⌘Q everywhere.
- A record of every removal in `~/Library/Logs/MacTidy/`.

### Before 1.0
Private betas (numbered 2.x) were shared with a few friends. Their feedback and a full safety review shaped 1.0:

- The Uninstall **Next** button now always responds.
- The admin step no longer uses a script file and has no permanent-delete fallback.
- Trash moves never overwrite.
- System cleaning and the "free memory" step were removed.
