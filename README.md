# Mac Tidy

A free, careful Mac cleanup app. It frees lasting disk space and shows exactly what it found, with sizes, before anything moves. It's the Mac half of a pair: **[Phone Tidy](https://github.com/prabhathawale/phone-tidy)** (private repo for now) is the iPhone companion, and the two follow the same rules.

Everything runs on your Mac. There are no accounts, no servers, no analytics, and no "speed boost" tricks. The only network use is the once-a-day update check, plus the optional, off-by-default status for Phone Tidy on your own Wi-Fi.

**[⬇ Download the latest release](https://github.com/prabhathawale/mac-tidy/releases/latest)** · Apple silicon and Intel · macOS 12 Monterey or later · [User guide](docs/Read%20Me%20First.txt) · [What's new](CHANGELOG.md)

---

## Start here

0. **Just want to use it?** Follow [Install](#install) (2 minutes).
1. **[The rules](#the-rules-it-follows):** what Mac Tidy promises, and how it keeps each promise.
2. **[What it does](#what-it-does):** every tool on the home screen.
3. **[How it works](docs/how-it-works.md):** a tour of the code, the remove flow, privacy mode, signed updates, and why things were built the way they were.
4. **[Phone Tidy status format](docs/phone-tidy-status.md):** what "Show Status on iPhone" announces over Wi-Fi.
5. **[Releasing an update](#releasing-an-update-signed):** for the publisher.

---

## The rules it follows

| Rule | How Mac Tidy keeps it |
|---|---|
| Show everything, with sizes | Every list shows each item's size and where it lives. Nothing is lumped into a vague "junk" number. |
| Nothing pre-ticked | Every list starts with nothing ticked. The one exception is an app you chose to uninstall, plus files carrying that app's exact bundle ID. Name-only matches and guesses are always unticked and labelled. |
| Your files go to the Trash | Anything you might want back (installers, large files, old `node_modules`, uninstalled apps) is moved to the Trash with Finder-style names like `file (2).dmg`. Nothing is overwritten. |
| A record of everything removed | Every run writes a full list to `~/Library/Logs/MacTidy/removed-*.txt` (the last 20 are kept). |
| No fake "junk" or "memory boost" features | No system-cache cleaning, no `purge`, no "free RAM" button. Those are risky or make a Mac slower. Heavy apps are only listed, never quit for you. |
| Access only while you're using it | No Full Disk Access. macOS asks before Mac Tidy looks in Downloads, Desktop or Documents. When you quit, Mac Tidy resets that access ([privacy mode](#privacy-mode)). |
| Admin password only when unavoidable | Asked for only when an uninstalled app left files in system folders, and then only to move those to the Trash. There is no permanent-delete fallback. |
| Signed updates only | An update installs only if it is signed with the publisher's key and the app inside really is the newer version it claims to be. Unsigned, tampered, re-keyed or replayed older releases are refused. |

---

## What it does

The home screen lists every tool. Click a row to open it.

### Large & Old Files (most space)
- Lists files over **500 MB**, plus files over **100 MB** you haven't opened in a year.
- Each row shows the size, the folder and when the file was last opened. Nothing is ticked.
- Ticked files go to the Trash.

### Uninstall Apps
- Lists your apps with size and last-used date, biggest first.
- **Never listed:** Apple's apps, anything in `/System`, and menu bar, background and sync apps (Magnet, Dropbox, 1Password, Bartender and others). These are never offered, so they can't be removed by mistake.
- Before anything moves you see every leftover: preferences, caches, containers, logs, launch agents.
  - **Ticked for you:** the app itself, and files named with its exact bundle ID.
  - **Not ticked:** folders that only match the app's name, and "possible leftovers from deleted apps". The guesses are limited to caches and settings.
- If the app is running, Mac Tidy asks it to quit first.

### Scan & Clean
Lasting-space items come first, and nothing is ticked:

| Item | What's removed |
|---|---|
| Developer files | Xcode DerivedData, simulator caches, and iPhone debug symbols (iOS DeviceSupport) older than 90 days. Simulator devices and their data are never touched. |
| Old `node_modules` folders | Only in projects with a `package.json` where **none** of the project's own files changed in 90 days. Moved to the Trash; `npm install` rebuilds them. |
| Old installers in Downloads | `.dmg` and `.pkg` files older than 14 days, moved to the Trash. |
| Homebrew & npm download caches | Download caches only. Installed packages are never touched. |
| Logs & crash reports | Older than 7 days. |
| Mail attachment copies, old Trash items | Shown only when present. Mail's originals stay in Mail. |
| App caches | **Listed last on purpose.** Apps rebuild them within days, and macOS clears them itself when space runs low, so clearing them only helps if you need room right now. |
| Time Machine local snapshots | Thinned only if you tick it. macOS clears these on its own too. |

Afterwards Mac Tidy lists apps using a lot of CPU (40%+) or memory (1.5 GB+). Nothing is ticked: quitting an app only helps if it's misbehaving.

### Menu Bar Monitor
- Shows CPU and memory in the menu bar. Click it for disk space, the busiest apps, and a **Scan & Clean…** shortcut.
- Kept deliberately light. A small helper writes the numbers every 5 seconds, and the monitor restarts itself if it ever grows past 120 MB.
- Starts when you log in. Turn it off from the same row.

### Weekly Auto-Clean
- Runs every **Sunday at 10 AM**. It removes logs older than a week, Xcode build products, and Homebrew/npm download caches.
- It never clears app caches, never asks for a password, never quits apps and never touches your documents. Every file is still recorded in the removal log.

### Show Status on iPhone (off by default)
- Lets **[Phone Tidy](https://github.com/prabhathawale/phone-tidy)**'s "Your Mac" card show this Mac's free disk, CPU, memory, and the time and size of the last clean.
- It is **read-only**: Mac Tidy only announces numbers on your Wi-Fi over Bonjour (`_mactidy._tcp`), and nothing can be changed from the phone.
- Anyone on the same Wi-Fi could see the numbers and the Mac's name, so turn it off on public networks. Format: [docs/phone-tidy-status.md](docs/phone-tidy-status.md).

### Preview a Clean
Walks through every screen with sample numbers. Nothing is deleted. It's also the easiest way to show a friend what the app does, even on a Mac that's already clean.

### Check for Updates
Mac Tidy checks once a day when you open it and asks before installing. You can also check by hand from the home screen.

**Shortcuts:** ⌘Q quits straight away from any window, and the access cleanup still runs before it closes.

---

## Privacy mode

Mac Tidy gets access only while you use it:

1. **While open:** macOS asks before Mac Tidy can look in Downloads, Desktop or Documents, or quit another app. You approve each one when it's needed. Looking is not removing.
2. **When you quit:** Mac Tidy resets its folder and app-control permissions (`tccutil reset` for its own bundle ID only) and shows a short checklist. Next time, macOS asks again.
3. **Never:** Full Disk Access. If an older version was given it, Mac Tidy shows how to switch it off.

The weekly auto-clean and the menu bar monitor need no special access.

---

## Install

1. Download **MacTidy-x.y.zip** from the [latest release](https://github.com/prabhathawale/mac-tidy/releases/latest) and unzip it.
2. Drag **Mac Tidy** into **Applications**.
3. Open it. The first time, macOS says it can't verify the app, because Mac Tidy isn't notarized yet. Click **Done**.
4. Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to "Mac Tidy was blocked".

The first time it opens, Mac Tidy builds its small window app on your Mac. This takes a few seconds, and it's what shows "Mac Tidy" in the menu bar and the Dock.

### Uninstall Mac Tidy
1. In Mac Tidy, turn off Weekly Auto-Clean, Menu Bar Monitor and Show Status on iPhone.
2. Drag Mac Tidy to the Trash.
3. Optional: delete `~/Library/Application Support/MacTidy`, `~/Library/Logs/MacTidy` and `~/Library/Logs/MacTidy.log`.

### Troubleshooting

| You see | Fix |
|---|---|
| "Mac Tidy Not Opened" / can't be verified | Use **Open Anyway** ([Install](#install), step 4). |
| "Mac Tidy hit a problem" | The window shows **Details**. Send them along with the last lines of `~/Library/Logs/MacTidy.log`. |
| A list is short or empty | Your Mac is already tidy. Use **Preview a Clean** to see every screen. |
| macOS keeps asking for Downloads access | That's privacy mode working: access is reset each time you quit. |
| Phone Tidy doesn't find the Mac | Turn on **Show Status on iPhone**, keep both on the same Wi-Fi, and on the iPhone check **Settings › Privacy & Security › Local Network › Phone Tidy**. |
| "Update refused" | The download didn't match the publisher's signature. Nothing was installed. Try again later, or download from the releases page. |

Logs: `~/Library/Logs/MacTidy.log` (activity and errors, rotated at 1 MB) and `~/Library/Logs/MacTidy/` (what each run removed).

---

## What's been tested, and what hasn't

| Thing | Status |
|---|---|
| Installs and runs on a MacBook Air (M1) on macOS 27.2 | ✅ Used by the owner |
| Uninstall Apps (including leftovers and admin-folder items) | ✅ Owner-tested after the "Next did nothing" fix in the 2.x betas |
| Every flow end to end (scan, clean, uninstall, large files, cancel paths) | ✅ Dry-run harness with stubbed macOS tools. It caught a crash on an empty free-space reading, pre-ticked guesses, stale previews and unlabelled controls; all fixed. |
| Signed updates | ✅ The 1.1 release verifies against the 1.0 key, and the files on GitHub match the signed ones byte for byte. 1.2 also refuses a download whose real version doesn't match. |
| Light and dark appearance; windows not floating above other apps | ✅ Owner-checked |
| Show Status on iPhone | ⚠️ The announcer script is checked against Phone Tidy's format, and Phone Tidy's side works against it. Not yet tried end to end from inside Mac Tidy. Since 1.2 the version shown on the phone follows updates. |
| Intel Macs, macOS 12–14 | ⚠️ Expected to work (shell + JavaScript for Automation, no compiled code), but not tried yet. |
| Notarization | ❌ Not yet. It needs a paid Apple Developer account; `scripts/make-shareable.sh` is ready for when there is one. |

---

## Project layout

There is no build step: the `.app` folder *is* the app. To try a change, copy `Mac Tidy.app` to /Applications and open it.

```
Mac Tidy.app/Contents/
  Info.plist                 version (CFBundleShortVersionString), bundle ID local.mactidy
  MacOS/MacTidy              launcher: runs Resources/tidy.sh
  Resources/
    tidy.sh                  the app: scanning, cleaning, uninstalling, updates, privacy mode
    ui.js                    native windows (JavaScript for Automation + Cocoa): checklists, menus, progress
    server.js                the "Mac Tidy" window app, compiled on the user's Mac with osacompile
    menubar.js               menu bar monitor
    stats.sh                 its stats helper (writes numbers every 5 s)
    announce-status.sh       Show Status on iPhone (Bonjour announcer for Phone Tidy)
    update-pubkey.pem        public key updates must be signed with (added to the released copy by publish-release.sh)
    update-url.txt           update feed address
    AppIcon.icns
scripts/
  publish-release.sh         sign and package a release (creates your signing key on first run)
  make-shareable.sh          Apple notarization, for when there's a paid developer account
docs/
  Read Me First.txt          the user guide shipped in every release
  how-it-works.md            architecture and design decisions
  phone-tidy-status.md       the Bonjour status format
CHANGELOG.md                 what changed in each version
```

**What it adds to a Mac:**

| Item | When |
|---|---|
| `~/Library/LaunchAgents/local.mactidy.weekly.plist` | Weekly Auto-Clean is on |
| `~/Library/LaunchAgents/local.mactidy.menubar.plist` | Menu Bar Monitor is on |
| `~/Library/LaunchAgents/local.mactidy.announce.plist` | Show Status on iPhone is on |
| `~/Library/Application Support/MacTidy/` | Always: the window app, settings, `last_run.json` |
| `~/Library/Logs/MacTidy.log`, `~/Library/Logs/MacTidy/` | Always: activity and removal records |

---

## Releasing an update (signed)

Installed copies read `releases/latest/download/latest.json` once a day. They install an update only if its signature verifies against the public key inside the copy already installed, its SHA-256 matches, it carries the same key, and the version inside the downloaded app matches `latest.json` and is newer than the installed one.

1. Raise `CFBundleShortVersionString` (and `CFBundleVersion`) in `Mac Tidy.app/Contents/Info.plist`, and add an entry to `CHANGELOG.md`.
2. Copy the app to /Applications, then run:

   ```bash
   bash scripts/publish-release.sh "/Applications/Mac Tidy.app" prabhathawale/mac-tidy "What's new in one line"
   ```

   This creates `release-<version>/` containing `MacTidy-<version>.zip` and a signed `latest.json`.
3. On GitHub, go to **Releases › Draft a new release**, tag it `v<version>`, attach both files, and tick **Set as the latest release**.
4. Push the source changes to `main`.

**The signing key** lives only in `~/.mactidy-signing/` on the publisher's Mac and is never committed (see `.gitignore`). Back it up: without it, existing installs can't be updated, because a new key is refused by design.

---

## Working together

1. **Fork** this repo, then clone your fork:

   ```bash
   git clone https://github.com/<you>/mac-tidy.git
   cd mac-tidy
   git remote add upstream https://github.com/prabhathawale/mac-tidy.git
   ```

2. **Make changes on a branch**, test them with **Preview a Clean** and on a real Mac, then open a pull request:

   ```bash
   git switch -c my-change
   git commit -am "Describe the change"
   git push -u origin my-change
   ```

3. **Stay in sync:**

   ```bash
   git fetch upstream
   git switch main && git merge upstream/main && git push
   ```

**House rules:**
- Nothing is ever pre-ticked except an app the user chose to uninstall and its exact-bundle-ID files.
- User files (including `node_modules`) go through `to_trash`. Permanent deletes are only for logs, caches and build products, and are always recorded.
- Admin commands go through `admin_run`, and only to move things to the Trash.
- No new network code beyond the update check and the opt-in Bonjour status.
- Never commit `~/.mactidy-signing` or any `private.pem`.

For questions or bugs, open a GitHub issue on this repo.
