# Mac Tidy

A careful, privacy-first Mac cleanup app. It frees lasting disk space (big and old
files, apps you no longer use and their leftovers, Xcode build files, old
`node_modules`, old installers), shows exactly what it found with sizes, ticks nothing
for you, and moves your own files to the Trash instead of deleting them.

**Download:** [latest release](https://github.com/prabhathawale/mac-tidy/releases/latest)
(MacTidy-x.y.zip). Unzip, drag **Mac Tidy** to Applications, and the first time use
System Settings › Privacy & Security › **Open Anyway** (the app isn't notarized yet).

Works on Apple silicon and Intel Macs, macOS 12 or later. User guide:
[docs/Read Me First.txt](docs/Read%20Me%20First.txt).

## What's in here

```
Mac Tidy.app/Contents/
  Info.plist                 version (CFBundleShortVersionString) lives here
  MacOS/MacTidy              launcher
  Resources/
    tidy.sh                  the app: scanning, cleaning, uninstalling, updates, privacy mode
    ui.js                    native windows (JavaScript for Automation + Cocoa)
    server.js                the "Mac Tidy" window app, compiled on the user's Mac with osacompile
    menubar.js, stats.sh     menu bar monitor and its stats helper
    announce-status.sh       "Show Status on iPhone" (Phone Tidy's Your Mac card, Bonjour)
    update-url.txt           update feed address (filled in by publish-release.sh)
scripts/
  publish-release.sh         sign and build a release (creates your key on first run)
  make-shareable.sh          Apple notarization, for when there's a paid developer account
docs/
  Read Me First.txt          the user guide shipped with each release
```

There is no build step: the `.app` folder is the app. To try a change, copy
`Mac Tidy.app` into /Applications and open it.

## Safety rules

- Nothing is pre-ticked except an app you chose to uninstall and files carrying its exact
  bundle ID. Guesses and name-only matches are always unticked and labelled.
- User files go to the Trash with Finder-style unique names; nothing is overwritten.
- The admin password is only used to move an uninstalled app's system files to the
  Trash. The command is passed to macOS directly (no script file), and there is no
  permanent-delete fallback.
- No system-cache cleaning and no "free memory" button.
- Every run writes a full list of what it removed to `~/Library/Logs/MacTidy/`.
- Privacy mode: folder and app-control access is removed when you quit.

## Releasing (signed updates)

Installed copies check `releases/latest/download/latest.json` once a day and only install
updates signed with the developer's key.

1. Raise `CFBundleShortVersionString` in `Mac Tidy.app/Contents/Info.plist`.
2. Copy the app to /Applications, then run:
   `bash scripts/publish-release.sh "/Applications/Mac Tidy.app" prabhathawale/mac-tidy "What's new"`
3. Create a GitHub release tagged `v<version>` and attach `MacTidy-<version>.zip` and
   `latest.json` from the `release-<version>` folder.

The private signing key lives only in `~/.mactidy-signing` on the publisher's Mac and is
never committed (see `.gitignore`).

## Works with Phone Tidy

[Phone Tidy](https://github.com/ajinkyasirsikar/phone-tidy) is the iPhone companion.
With **Show Status on iPhone** turned on, Mac Tidy announces read-only numbers (free
disk, CPU, memory, last clean) over Bonjour (`_mactidy._tcp`, TXT format v1) for Phone
Tidy's "Your Mac" card.
