# What's new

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
