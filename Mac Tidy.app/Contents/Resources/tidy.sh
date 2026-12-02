#!/bin/bash
# Mac Tidy 1.0 — a careful, CleanMyMac-style cleanup for macOS.
# Tools: Scan & Clean, Uninstall Apps, Large & Old Files, Menu Bar Monitor,
# Weekly Auto-Clean, auto-update.
#
# Interactive run (double-click the app) — native windows drawn by ui.js:
#   1. No special access up front (privacy mode; see "Privacy mode" below).
#   2. Scans and shows what it found, with sizes. You pick what to clean.
#   3. Cleans: old caches, logs, developer/package caches, Mail attachment
#      copies, old Trash items, Time Machine local snapshots; installers in
#      Downloads go to the Trash (never deleted outright).
#   4. (No system-cache or "free memory" step: risky or counter-productive. The password
#      is only used to move an uninstalled app's system files to the Trash.)
#   5. Lists apps using lots of CPU or RAM (not merely open a long time); quits the ones you
#      tick (normal Quit, so apps still ask to save your work).
#
# Scheduled run (--auto, weekly via launchd): only the safe steps, no password,
# never quits apps; sends a notification with the result.

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

MODE="interactive"; [ "${1:-}" = "--auto" ] && MODE="auto"
START_TOOL=""; [ "${1:-}" = "--clean" ] && START_TOOL="clean"
DEMO=0; [ "${1:-}" = "--demo" ] && DEMO=1
BADGE=""; [ "$DEMO" = 1 ] && BADGE="PREVIEW · NOTHING IS DELETED"

APP="Mac Tidy"
SUPPORT="$HOME/Library/Application Support/MacTidy"
LOG="$HOME/Library/Logs/MacTidy.log"
AGENT_LABEL="local.mactidy.weekly"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_EXEC="$(cd "$SELF_DIR/../MacOS" && pwd)/MacTidy"

# ---- Settings (edit to taste) ---------------------------------------------
CACHE_DAYS=7            # delete cache files untouched for this many days
LOG_DAYS=7              # delete log files older than this
INSTALLER_DAYS=14       # installers in Downloads older than this -> Trash
AUTO_INSTALLER_DAYS=30  # same, for the weekly automatic run
TRASH_DAYS=30           # empty Trash items that have sat there this long
MAILDL_DAYS=30          # Mail's temporary attachment copies
DEVICESUPPORT_DAYS=90   # old iPhone debug symbols (Xcode)
APP_HOURS=24            # (shown for context only; long-open apps aren't a problem by themselves)
APP_CPU=40              # ...or using more CPU % than this
APP_MEM_MB=1500         # ...or more RAM (MB) than this
NEVER_QUIT="Finder|Claude|Mac Tidy|System Settings|Activity Monitor"
LARGE_MB=500            # Large & Old Files: anything this big
OLD_MB=100              # ...or this big and not opened in OLD_DAYS
OLD_DAYS=365
# ---------------------------------------------------------------------------

mkdir -p "$SUPPORT" "$(dirname "$LOG")"
# Keep the log small: start a fresh one past ~1 MB (previous one kept as .old)
if [ "$(stat -f %z "$LOG" 2>/dev/null || echo 0)" -gt 1048576 ]; then mv -f "$LOG" "$LOG.old"; fi
LOCK="$SUPPORT/running.lock"
take_lock(){   # returns 1 if another Mac Tidy (interactive or weekly) is already running
  if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; return 0; fi
  if ! kill -0 "$(cat "$LOCK/pid" 2>/dev/null)" 2>/dev/null; then rm -rf "$LOCK"; mkdir "$LOCK" && echo $$ > "$LOCK/pid" && return 0; fi
  return 1
}
release_lock(){ [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ] && rm -rf "$LOCK"; }
log(){ echo "$(date '+%F %T') [$MODE] $*" >> "$LOG"; }

# ---- UI helpers (native windows drawn by ui.js) -----------------------------
UI="$SELF_DIR/ui.js"; ICON="$SELF_DIR/AppIcon.icns"
js(){ local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\t'/ }"; printf '"%s"' "$s"; }
# ---- The "Mac Tidy" window app -------------------------------------------------
# Built once on this Mac from ui.js + server.js with macOS's own osacompile, so the
# menu bar shows "Mac Tidy", the Dock shows its icon and Command-Q works.
# If it can't be built or started, Mac Tidy falls back to classic windows.
UI_SERVER=0; UI_PID=""
UIAPP_DIR="$SUPPORT/UI"; UIAPP="$UIAPP_DIR/MacTidyUI.app"; UIDIR="$SUPPORT/ui"
build_ui_app(){
  local stamp="$UIAPP_DIR/built-for" pl want
  want="$(cksum "$SELF_DIR/ui.js" "$SELF_DIR/server.js" 2>/dev/null | awk '{print $1}' | tr '\n' '-')"
  [ -x "$UIAPP/Contents/MacOS/applet" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$want" ] && return 0
  rm -rf "$UIAPP_DIR"; mkdir -p "$UIAPP_DIR" || return 1
  touch "$UIAPP_DIR/.metadata_never_index"                 # keep it out of Spotlight
  cat "$SELF_DIR/ui.js" "$SELF_DIR/server.js" > "$UIAPP_DIR/src.js"
  osacompile -l JavaScript -s -o "$UIAPP" "$UIAPP_DIR/src.js" >>"$LOG" 2>&1 || return 1
  pl="$UIAPP/Contents/Info.plist"
  plutil -replace CFBundleName -string "Mac Tidy" "$pl" 2>>"$LOG"
  plutil -replace CFBundleDisplayName -string "Mac Tidy" "$pl" 2>>"$LOG"
  plutil -replace CFBundleIdentifier -string "local.mactidy.ui" "$pl" 2>>"$LOG"
  plutil -remove NSRequiresAquaSystemAppearance "$pl" >/dev/null 2>&1   # never pin the window app to light mode
  cp "$SELF_DIR/AppIcon.icns" "$UIAPP/Contents/Resources/applet.icns" 2>/dev/null
  codesign --force --deep -s - "$UIAPP" >>"$LOG" 2>&1     # re-seal after the edits
  printf '%s' "$want" > "$stamp"
  log "Built the Mac Tidy window app"
}
start_ui_server(){
  build_ui_app || { log "Window app build failed; using classic windows"; return 1; }
  rm -rf "$UIDIR"; mkdir -p "$UIDIR" || return 1
  echo $$ > "$UIDIR/bash.pid"; echo "$APP_BUNDLE" > "$UIDIR/main_app"
  open -n "$UIAPP" >>"$LOG" 2>&1 || return 1
  local i
  for i in $(seq 1 100); do [ -s "$UIDIR/ready" ] && break; sleep 0.1; done
  if [ ! -s "$UIDIR/ready" ]; then
    log "Window app didn't start; using classic windows. $(log show --last 1m --style compact --predicate 'process == "applet"' 2>/dev/null | tail -2 | tr '\n' ' ')"
    pkill -f "MacTidyUI.app/Contents/MacOS/applet" >/dev/null 2>&1
    return 1
  fi
  UI_PID=$(cat "$UIDIR/ready"); UI_SERVER=1
}
stop_ui_server(){
  [ "$UI_SERVER" = 1 ] || return 0
  UI_SERVER=0
  [ -n "$UI_PID" ] && kill "$UI_PID" 2>/dev/null
}
server_call(){
  local id out="" n=0
  id="$(date +%s)-$(od -An -N4 -tu4 /dev/urandom | tr -d ' ')"   # unique per request
  printf '%s\n%s\n%s' "$id" "$1" "$2" > "$UIDIR/req.tmp" && mv -f "$UIDIR/req.tmp" "$UIDIR/req"
  while :; do
    if [ -f "$UIDIR/resp" ] && [ "$(head -n 1 "$UIDIR/resp")" = "$id" ]; then
      out=$(tail -n +2 "$UIDIR/resp"); rm -f "$UIDIR/resp"; break
    fi
    if [ -f "$UIDIR/quit" ]; then out="QUIT"; break; fi
    n=$((n+1))
    if [ $((n % 10)) -eq 0 ] && ! kill -0 "$UI_PID" 2>/dev/null; then out="QUIT"; break; fi
    sleep 0.1
  done
  printf '%s\n' "$out"
}

ui(){
  local f out rc
  if [ "$UI_SERVER" = 1 ]; then
    out=$(server_call "$1" "$2")
    case "$out" in ERROR*) log "Window '$1' error: $out"; out="CANCEL" ;; esac
  else
    f=$(mktemp "${TMPDIR:-/tmp}/mactidy.XXXXXX") || return 1
    printf '%s' "$2" > "$f"
    out=$(osascript -l JavaScript "$UI" "$1" "@$f" 2>"$f.err"); rc=$?
    grep -v 'Window move completed' "$f.err" >> "$LOG" 2>/dev/null
    if [ $rc -ne 0 ]; then
      local why; why=$(grep -v 'Window move completed' "$f.err" | tail -1 | cut -c1-200)
      log "Window '$1' failed to open (status $rc): $why"
      osascript - "$why" >/dev/null 2>&1 <<'EOF'
on run a
  display alert "Mac Tidy hit a problem" message "A window couldn't open, so nothing was changed." & return & return & "Details: " & (item 1 of a) as warning
end run
EOF
      rm -f "$f" "$f.err"; echo "CANCEL"; return 1
    fi
    rm -f "$f" "$f.err"
  fi
  if [ "$out" = "QUIT" ]; then           # Command-Q: stop the main Mac Tidy process
    kill -TERM $$ 2>/dev/null; echo "CANCEL"; return 0
  fi
  [ "$1" = "checklist" ] && log "List window returned: $(printf '%s' "$out" | head -c 300 | tr '\n' ';')"
  printf '%s\n' "$out"
}

notify(){
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run a
  display notification (item 1 of a) with title "Mac Tidy"
end run
EOF
}

# msg TITLE SUBTITLE BODY "Btn1|Btn2|Primary" [BIG] -> prints the button clicked
msg(){
  local btns="" b
  local IFS='|'
  for b in $4; do btns="$btns${btns:+,}$(js "$b")"; done
  unset IFS
  ui message "{\"icon\":$(js "$ICON"),\"title\":$(js "$1"),\"subtitle\":$(js "$2"),\"body\":$(js "$3"),\"big\":$(js "${5:-}"),\"badge\":$(js "$BADGE"),\"buttons\":[$btns]}"
}

# check TITLE SUBTITLE PRIMARY CANCEL SHOWSIZE(true|false) LINES
#   LINES: key|title|detail|right|kb|on(true|false), one per line
#   -> prints ticked keys, one per line, or CANCEL
check(){
  local items="" key title detail right kb on dis
  while IFS='|' read -r key title detail right kb on dis; do
    [ -z "$key" ] && continue
    items="$items${items:+,}{\"key\":$(js "$key"),\"title\":$(js "$title"),\"detail\":$(js "$detail"),\"right\":$(js "$right"),\"kb\":${kb:-0},\"on\":${on:-false},\"disabled\":${dis:-false}}"
  done <<< "$6"
  ui checklist "{\"icon\":$(js "$ICON"),\"title\":$(js "$1"),\"subtitle\":$(js "$2"),\"primary\":$(js "$3"),\"cancel\":$(js "$4"),\"showSize\":$5,\"badge\":$(js "$BADGE"),\"items\":[$items]}"
}

PROG_PID=""
progress_start(){
  if [ "$UI_SERVER" = 1 ]; then server_call progress "{\"title\":$(js "$1"),\"body\":$(js "$2")}" >/dev/null; return; fi
  progress_stop
  osascript -l JavaScript "$UI" progress "{\"title\":$(js "$1"),\"body\":$(js "$2"),\"ppid\":$$}" >/dev/null 2>&1 & PROG_PID=$!
}
progress_stop(){
  if [ "$UI_SERVER" = 1 ]; then kill -0 "$UI_PID" 2>/dev/null && server_call endprogress "{}" >/dev/null; return; fi
  [ -n "$PROG_PID" ] && { kill "$PROG_PID" 2>/dev/null; wait "$PROG_PID" 2>/dev/null; }; PROG_PID=""
}
# Command-Q (or the app being told to quit): stop now, remove session access quietly, exit.
on_force_quit(){
  trap '' TERM                     # ignore repeats while we tidy up
  UI_SERVER_WAS=$UI_SERVER; UI_SERVER=0
  [ -n "$PROG_PID" ] && kill "$PROG_PID" 2>/dev/null
  if [ -f "$SESSION_FLAG" ]; then
    for s in SystemPolicyDownloadsFolder SystemPolicyDesktopFolder SystemPolicyDocumentsFolder AppleEvents; do
      tccutil reset "$s" "$BUNDLE_ID" >/dev/null 2>&1
    done
    rm -f "$SESSION_FLAG"
    notify "Mac Tidy quit. The folder and app access it used were removed."
  fi
  log "Quit with Command-Q"
  [ "$UI_SERVER_WAS" = 1 ] && [ -n "$UI_PID" ] && kill "$UI_PID" 2>/dev/null
  exit 0
}
trap 'progress_stop; stop_ui_server; release_lock' EXIT

# ---- Size helpers ----------------------------------------------------------
hr(){ awk -v k="${1:-0}" 'BEGIN{ if(k>=1048576) printf "%.1f GB",k/1048576; else if(k>=1024) printf "%.0f MB",k/1024; else printf "%d KB",k }'; }
free_kb(){   # free space in KB; never empty (falls back to the home folder's disk, then 0)
  local v; v=$(df -k /System/Volumes/Data 2>/dev/null | awk 'NR==2{print $4}')
  [ -n "$v" ] || v=$(df -k "$HOME" 2>/dev/null | awk 'NR==2{print $4}')
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  echo "$v"
}
# macOS frees deleted space a moment later; re-measure until the number stops changing (max ~6 s)
settle_free(){ local a b i; a=$(free_kb); for i in 1 2 3 4 5 6; do sleep 1; b=$(free_kb); [ "$b" = "$a" ] && break; a=$b; done; echo "${b:-$a}"; }
sum_kb(){ xargs -0 stat -f %b 2>/dev/null | awk '{s+=$1} END{printf "%d", s/2}'; }   # stdin: -print0 list
dir_kb(){ local t=0 p n; for p in "$@"; do [ -e "$p" ] || continue; n=$(du -sk "$p" 2>/dev/null | awk '{s+=$1} END{print s+0}'); t=$((t+n)); done; echo $t; }
# Full Disk Access check: any one of these protected places being readable proves it.
has_fda(){
  local f
  for f in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Safari/Bookmarks.plist" \
           "$HOME/Library/Containers/com.apple.Safari" "$HOME/Library/Mail" "$HOME/Library/Messages"; do
    [ -e "$f" ] || continue
    if [ -d "$f" ]; then ls "$f" >/dev/null 2>&1 && return 0
    else head -c 1 "$f" >/dev/null 2>&1 && return 0; fi
  done
  return 1
}

# ---- Record of everything removed (one file per run, last 20 kept) ----------
REMOVED_DIR="$HOME/Library/Logs/MacTidy"
MANIFEST=""
start_manifest(){
  mkdir -p "$REMOVED_DIR" 2>/dev/null || return 0
  MANIFEST="$REMOVED_DIR/removed-$(date +%Y-%m-%d_%H%M%S)-$$.txt"
  printf '# Mac Tidy %s — everything removed in this run (action<TAB>path)\n' "${MODE}" > "$MANIFEST"
  ls -1t "$REMOVED_DIR"/removed-*.txt 2>/dev/null | tail -n +21 | while IFS= read -r f; do rm -f "$f"; done
}
record(){ [ -n "$MANIFEST" ] && printf '%s\t%s\n' "$1" "$2" >> "$MANIFEST"; }
record_stream(){ if [ -n "$MANIFEST" ]; then awk -v a="$1" '{print a "\t" $0}' >> "$MANIFEST"; else cat >/dev/null; fi; }
manifest_note(){ [ -n "$MANIFEST" ] && [ "$(grep -vc '^#' "$MANIFEST")" -gt 0 ] && echo "Full list of what was removed: $(pretty "$MANIFEST")"; }

# A Trash name that is free right now, Finder-style: "name", "name (1)", "name (2)"…
unique_trash_dest(){
  local b="$1" d n=1
  d="$HOME/.Trash/$b"
  while [ -e "$d" ] || [ -L "$d" ]; do d="$HOME/.Trash/$b ($n)"; n=$((n+1)); done
  printf '%s' "$d"
}
# Move one item to the Trash. Never overwrites; succeeds only if the item really moved.
to_trash(){
  local f="$1" d
  [ -e "$f" ] || [ -L "$f" ] || return 1
  mkdir -p "$HOME/.Trash" 2>/dev/null
  d=$(unique_trash_dest "$(basename "$f")")
  mv -n -- "$f" "$d" 2>/dev/null
  if [ -e "$f" ] || [ -L "$f" ] || { [ ! -e "$d" ] && [ ! -L "$d" ]; }; then
    log "Couldn't move to Trash: $f"; return 1
  fi
  log "Moved to Trash: $f"; record trashed "$f  ->  $d"
  [ -n "${TRASH_RECORD:-}" ] && printf '%s\n' "$d" >> "$TRASH_RECORD"
  return 0
}

# ---- Cleanup categories ----------------------------------------------------
# Each category has size_<key> (KB) and clean_<key>.

# 1. User caches
find_caches(){
  find "$HOME/Library/Caches" -type f -mtime +$CACHE_DAYS \
    -not -path '*/CloudKit/*' -not -path '*/com.apple.bird/*' \
    -not -path '*/com.apple.akd/*' -not -path '*/com.apple.homed/*' \
    -not -path '*/FamilyCircle/*' "$@" 2>/dev/null
}
size_caches(){ find_caches -print0 | sum_kb; }
clean_caches(){
  find_caches -delete -print | record_stream deleted
  find "$HOME/Library/Caches" -mindepth 2 -type d -empty -delete 2>/dev/null
  qlmanage -r cache >/dev/null 2>&1
}

# 2. User logs and crash reports
find_logs(){ find "$HOME/Library/Logs" -type f -mtime +$LOG_DAYS -not -name 'MacTidy.log' "$@" 2>/dev/null; }
size_logs(){ find_logs -print0 | sum_kb; }
clean_logs(){ find_logs -delete -print | record_stream deleted; }

# 3. Installers in Downloads (moved to Trash, never deleted)
INST_DAYS=$INSTALLER_DAYS; [ "$MODE" = "auto" ] && INST_DAYS=$AUTO_INSTALLER_DAYS
find_inst(){
  [ -d "$HOME/Downloads" ] || return 0
  find "$HOME/Downloads" -maxdepth 2 -type f \( -iname '*.dmg' -o -iname '*.pkg' \
    -o -iname '*.mpkg' -o -iname '*.xip' -o -iname '*.iso' \) -ctime +$INST_DAYS "$@" 2>/dev/null
}
size_inst(){ find_inst -print0 | sum_kb; }
clean_inst(){ find_inst -print0 | while IFS= read -r -d '' f; do to_trash "$f"; done; }

# 4. Old Trash items (ctime = when it was moved to the Trash)
find_trash(){ find "$HOME/.Trash" -mindepth 1 -maxdepth 1 -ctime +$TRASH_DAYS "$@" 2>/dev/null; }
size_trash(){ local t=0 p; while IFS= read -r -d '' p; do t=$((t+$(dir_kb "$p"))); done < <(find_trash -print0); echo $t; }
clean_trash(){
  find_trash -print0 | while IFS= read -r -d '' p; do rm -rf -- "$p" && record deleted "$p"; done
  log "Emptied Trash items older than $TRASH_DAYS days"
}

# 5. Developer caches (the "Developer" storage category)
DD="$HOME/Library/Developer/Xcode/DerivedData"
SIMC="$HOME/Library/Developer/CoreSimulator/Caches"
DSUP="$HOME/Library/Developer/Xcode/iOS DeviceSupport"
find_dsup(){ [ -d "$DSUP" ] && find "$DSUP" -mindepth 1 -maxdepth 1 -type d -mtime +$DEVICESUPPORT_DAYS "$@" 2>/dev/null; }
size_dev(){ local t; t=$(dir_kb "$DD" "$SIMC"); while IFS= read -r -d '' p; do t=$((t+$(dir_kb "$p"))); done < <(find_dsup -print0); echo $t; }
# Build products and caches only. Simulator devices and their data are never touched.
clean_dev(){
  local d p
  for d in "$DD" "$SIMC"; do
    [ -d "$d" ] || continue
    for p in "$d"/* "$d"/.[!.]*; do [ -e "$p" ] || continue; rm -rf -- "$p" && record deleted "$p"; done
  done
  find_dsup -print0 | while IFS= read -r -d '' p; do rm -rf -- "$p" && record deleted "$p"; done
}

# 6. Package-manager caches (Homebrew, npm)
# Download caches only. Installed Homebrew packages (old versions included) are never removed.
NPMC="$HOME/.npm/_cacache"
brew_cache(){   # only trusted if it's the normal per-user cache folder
  local c; command -v brew >/dev/null 2>&1 || return 0
  c="$(brew --cache 2>/dev/null)"
  case "$c" in "$HOME/Library/Caches/Homebrew"|"$HOME/Library/Caches/Homebrew/"*) printf '%s' "$c" ;; esac
}
size_pkg(){ local b; b=$(brew_cache); dir_kb ${b:+"$b"} "$NPMC"; }
clean_pkg(){
  local b; b=$(brew_cache)
  [ -n "$b" ] && [ -d "$b" ] && find "$b" -mindepth 1 \( -type f -o -type l \) -delete -print | record_stream deleted
  [ -d "$NPMC" ] && rm -rf -- "$NPMC" && record deleted "$NPMC"
}

# 6b. Old project dependencies: node_modules in projects untouched for NODE_DAYS+ days.
# A project counts as untouched only if NONE of its own files (outside node_modules) changed
# in NODE_DAYS days, not just package.json. Folders go to the Trash; "npm install" rebuilds them.
NODE_DAYS=90
find_node(){
  find "$HOME" -maxdepth 7 \( -path "$HOME/Library" -o -path "$HOME/.Trash" -o -name '*.photoslibrary' \
       -o -name '*.musiclibrary' -o -name '*.app' -o -path "$HOME/.npm" -o -path "$HOME/.nvm" \) -prune \
       -o -type d -name node_modules -prune -print 2>/dev/null | while IFS= read -r d; do
    safe_entry "$d" || continue
    [ -f "${d%/node_modules}/package.json" ] || continue
    [ -n "$(find "$d" -maxdepth 0 -mtime +$NODE_DAYS 2>/dev/null)" ] || continue
    [ -n "$(find "${d%/node_modules}/package.json" -mtime +$NODE_DAYS 2>/dev/null)" ] || continue
    project_recent "${d%/node_modules}" && continue
    printf '%s\n' "$d"
  done
}
# True if any file in the project (skipping node_modules folders) changed in the last NODE_DAYS days.
project_recent(){
  [ -n "$(find "$1" -maxdepth 8 -name node_modules -prune -o -type f -mtime -$NODE_DAYS -print 2>/dev/null | head -1)" ]
}
size_node(){ local t=0 d; while IFS= read -r d; do [ -n "$d" ] && t=$((t+$(dir_kb "$d"))); done < <(find_node); echo $t; }
clean_node(){ local d; NODE_TRASHED=0; while IFS= read -r d; do [ -n "$d" ] && to_trash "$d" && NODE_TRASHED=$((NODE_TRASHED+1)); done < <(find_node); }

# 7. Mail's temporary copies of opened attachments
MAILDL="$HOME/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"
find_maildl(){ [ -d "$MAILDL" ] && find "$MAILDL" -type f -mtime +$MAILDL_DAYS "$@" 2>/dev/null; }
size_maildl(){ find_maildl -print0 | sum_kb; }
clean_maildl(){ find_maildl -delete -print | record_stream deleted; find "$MAILDL" -mindepth 1 -type d -empty -delete 2>/dev/null; }

# 8. Time Machine local snapshots (macOS also removes these on its own when space is low)
count_tm(){ tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple'; }
clean_tm(){ tmutil thinlocalsnapshots / 999999999999999 4 >/dev/null 2>&1; log "Thinned Time Machine local snapshots"; record thinned "Time Machine local snapshots"; }

# (The old "System caches & memory" step was removed. Deleting system caches as
# administrator is the riskiest thing a cleaner can do for very little gain, and forcing
# memory empty with purge makes a Mac briefly slower. The password is now only used to
# move an uninstalled app's system-level files to the Trash.)

# Runs as root after your password. The command is built here and handed to macOS
# directly (never through a file another program could change).
admin_run(){   # $1 = prompt, $2 = bash command; prints the command's output
  osascript - "$1" "$2" 2>>"$LOG" <<'EOF'
on run a
  do shell script "/bin/bash -c " & quoted form of (item 2 of a) with prompt (item 1 of a) with administrator privileges without altering line endings
end run
EOF
}

# Things only reported, never removed automatically
report_only(){
  local out="" n
  n=$(dir_kb "$HOME/Library/Messages/Attachments")
  [ "$n" -gt 512000 ] && out="$out• Messages attachments: $(hr $n) — review in System Settings › General › Storage › Messages.\n"
  n=$(dir_kb "$HOME/Library/Application Support/MobileSync/Backup")
  [ "$n" -gt 512000 ] && out="$out• iPhone/iPad backups: $(hr $n) — delete old ones in Finder › your device › Manage Backups.\n"
  n=$(dir_kb "$HOME/.minikube" "$HOME/Library/Containers/com.docker.docker")
  [ "$n" -gt 1048576 ] && out="$out• Docker/minikube: $(hr $n) — prune from those tools if you no longer need the images.\n"
  n=$(dir_kb "$HOME/.cache")
  [ "$n" -gt 1048576 ] && out="$out• ~/.cache (dev tools, AI models): $(hr $n) — check before deleting.\n"
  printf "%b" "$out"
}

# ---- Apps Mac Tidy never offers to quit or uninstall ----------------------------
# Apple's own apps, menu bar / background agents, and sync, backup, window and
# security tools that are meant to keep running in the background.
PROTECTED_NAMES='Dropbox|Google Drive|Google Drive File Stream|OneDrive|Box|Box Drive|Box Sync|pCloud Drive|Sync|Resilio Sync|Synology Drive Client|Nextcloud|ownCloud|Tresorit|MEGAsync|MEGA|Backblaze|Arq|Carbon Copy Cloner|SuperDuper!|ChronoSync|Magnet|Rectangle|Moom|BetterSnapTool|Spectacle|Amethyst|yabai|Bartender 4|Bartender 5|Bartender|Ice|Hidden Bar|Dozer|AltTab|Karabiner-Elements|BetterTouchTool|Alfred 5|Alfred 4|Alfred|Raycast|1Password|1Password 7|Bitwarden|Dashlane|LastPass|Little Snitch|LuLu|Micro Snitch|Malwarebytes|Logi Options+|Logi Options|AlDente|Amphetamine|Caffeine|Lungo'
is_protected_app(){  # $1 = path to .app
  local a="$1" info bid ui bg
  case "$a" in /System/*) return 0 ;; esac
  printf '%s\n' "$(basename "$a" .app)" | grep -Eqx "$PROTECTED_NAMES" && return 0
  info="$a/Contents/Info.plist"
  bid=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info" 2>/dev/null)
  case "$bid" in com.apple.*|local.mactidy*) return 0 ;; esac
  ui=$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$info" 2>/dev/null)
  bg=$(/usr/libexec/PlistBuddy -c 'Print :LSBackgroundOnly' "$info" 2>/dev/null)
  case "$ui$bg" in *true*|*1*|*YES*) return 0 ;; esac
  return 1
}

# ---- Long-running / heavy apps ---------------------------------------------
# prints: name<TAB>hours<TAB>label
heavy_apps(){
  ps -axo pid=,etime=,%cpu=,rss=,comm= | while read -r pid et cpu rss comm; do
    case "$comm" in
      /Applications/*.app/Contents/MacOS/*|/System/Applications/*.app/Contents/MacOS/*|"$HOME"/Applications/*.app/Contents/MacOS/*) ;;
      *) continue ;;
    esac
    local tail="${comm#*.app/Contents/MacOS/}"
    case "$tail" in */*) continue ;; esac               # helper binaries
    local apppath="${comm%%.app/Contents/MacOS/*}"
    case "$apppath" in *.app/*) continue ;; esac         # app nested in another app
    local name; name="$(basename "$apppath")"
    echo "$name" | grep -Eqx "$NEVER_QUIT" && continue
    is_protected_app "$apppath.app" && continue
    local hours mb
    cpu=$(printf '%s' "$cpu" | tr ',' '.' | awk '{printf "%d", $1}')
    hours=$(awk -v e="$et" 'BEGIN{d=0; if(index(e,"-")){split(e,a,"-"); d=a[1]; e=a[2]} n=split(e,t,":"); h=(n==3)?t[1]+0:0; print d*24+h}')
    mb=$((rss/1024))
    if [ "$cpu" -ge "$APP_CPU" ] || [ "$mb" -ge "$APP_MEM_MB" ]; then   # heavy right now; age alone isn't a reason
      local age; if [ "$hours" -ge 24 ]; then age="$((hours/24))d $((hours%24))h"; else age="${hours}h"; fi
      printf "%s\t%s\tOpen %s  ·  %s memory  ·  %s%% CPU\n" "$name" "$hours" "$age" "$(hr $rss)" "$cpu"
    fi
  done | sort -t$'\t' -k1,1 -u
}

quit_app(){
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run a
  with timeout of 30 seconds
    tell application (item 1 of a) to quit
  end timeout
end run
EOF
  log "Asked to quit: $1"
}

# ---- Weekly schedule (launchd) ----------------------------------------------
schedule_menu(){
  local state="Off" r
  [ -f "$AGENT_PLIST" ] && state="On — every Sunday at 10 AM"
  r=$(msg "Weekly auto-clean" "Currently: $state" "The weekly run removes only things that come back on their own and free lasting space: logs older than $LOG_DAYS days, Xcode build products, and Homebrew/npm download caches. It doesn't clear app caches (they rebuild within days, so that would only slow apps down). It never touches your documents, Downloads, Mail, simulators or installed packages, needs no special access, and every file it removes is listed in ~/Library/Logs/MacTidy.

It never asks for your password and never quits apps. You get a notification with how much space it freed. If your Mac is asleep at 10 AM, it runs when it wakes." "Back|Turn Off|Turn On")
  case "$r" in
    "Turn On")
      mkdir -p "$(dirname "$AGENT_PLIST")"
      cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$APP_EXEC</string><string>--auto</string></array>
  <key>StartCalendarInterval</key>
  <dict><key>Weekday</key><integer>0</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
</dict>
</plist>
EOF
      launchctl bootout "gui/$(id -u)/$AGENT_LABEL" >/dev/null 2>&1
      if launchctl bootstrap "gui/$(id -u)" "$AGENT_PLIST" >/dev/null 2>&1; then
        log "Weekly schedule turned on"
        msg "Auto-clean is on" "Every Sunday at 10 AM" "Keep Mac Tidy in the same folder. If you move it, turn this off and on again." "Done" >/dev/null
      else
        msg "Couldn't turn it on" "" "Details are in ~/Library/Logs/MacTidy.log." "OK" >/dev/null
      fi ;;
    "Turn Off")
      launchctl bootout "gui/$(id -u)/$AGENT_LABEL" >/dev/null 2>&1
      rm -f "$AGENT_PLIST"; log "Weekly schedule turned off"
      msg "Auto-clean is off" "" "You can turn it back on any time from Schedule." "Done" >/dev/null ;;
  esac
}


# ---- Shared helpers for the tools --------------------------------------------
TILDE='~'
pretty(){ local p="$1"; printf '%s' "${p/#$HOME/$TILDE}"; }
month_of(){ date -j -f %s "$1" "+%b %Y" 2>/dev/null; }
# last time a file/app was opened (epoch), or empty
last_used_epoch(){
  local v; v=$(mdls -raw -name kMDItemLastUsedDate "$1" 2>/dev/null)
  case "$v" in ""|"(null)") return 0 ;; esac
  date -j -f "%Y-%m-%d %H:%M:%S %z" "$v" +%s 2>/dev/null
}
# Move to Trash through Finder (handles apps owned by the system, keeps "Put Back")
finder_trash(){
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run a
  tell application "Finder" to delete (POSIX file (item 1 of a) as alias)
end run
EOF
  [ ! -e "$1" ] && { log "Moved to Trash (Finder): $1"; record trashed "$1  ->  Trash (via Finder)"; }
}
# Items that need the admin password: moved to the Trash as root, then handed back to you.
# Never deletes permanently: anything that can't be moved is reported and left in place.
ADMIN_FAILED=0
admin_trash(){
  [ $# -gt 0 ] || return 0
  local cmd p me out line
  me="$(id -un)"
  cmd="t=$(printf '%q' "$HOME/.Trash"); me=$(printf '%q' "$me")"
  for p in "$@"; do
    cmd="$cmd
p=$(printf '%q' "$p")"
    case "$p" in /Library/LaunchDaemons/*) cmd="$cmd
launchctl bootout system \"\$p\" 2>/dev/null" ;; esac
    cmd="$cmd"'
b=$(basename "$p"); d="$t/$b"; n=1
while [ -e "$d" ] || [ -L "$d" ]; do d="$t/$b ($n)"; n=$((n+1)); done
if mv -n -- "$p" "$d" 2>/dev/null && [ ! -e "$p" ] && [ ! -L "$p" ]; then chown -hR "$me" "$d"; echo "OK	$p	$d"; else echo "FAIL	$p"; fi'
  done
  out=$(admin_run "Mac Tidy needs your password to move items that belong to the system to the Trash." "$cmd")
  ADMIN_FAILED=0
  while IFS=$'\t' read -r line p d; do
    case "$line" in
      OK) log "Moved to Trash (admin): $p"; record trashed "$p  ->  $d" ;;
      FAIL) log "Couldn't move (admin): $p"; ADMIN_FAILED=$((ADMIN_FAILED+1)) ;;
    esac
  done <<< "$out"
  [ -z "$out" ] && { log "Admin step cancelled or failed"; ADMIN_FAILED=$#; }
}
app_running(){
  osascript - "$1" 2>/dev/null <<'EOF'
on run a
  if application id (item 1 of a) is running then return "yes"
  return "no"
end run
EOF
}
quit_bid(){
  [ "$(app_running "$1")" = "yes" ] || return 0
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run a
  with timeout of 30 seconds
    tell application id (item 1 of a) to quit
  end timeout
end run
EOF
  sleep 1
}

# ---- App uninstaller ---------------------------------------------------------
USER_LIB="$HOME/Library"
# prints: path<TAB>bundle id<TAB>name  (Apple's own apps and Mac Tidy are skipped)
list_apps(){
  find /Applications "$HOME/Applications" -maxdepth 2 -name '*.app' -prune 2>/dev/null | while IFS= read -r a; do
    local bid
    bid=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$a/Contents/Info.plist" 2>/dev/null)
    [ -n "$bid" ] || continue
    is_protected_app "$a" && continue
    printf '%s\t%s\t%s\n' "$a" "$bid" "$(basename "$a" .app)"
  done | sort -t$'\t' -k3,3f
}
app_kb(){
  local b; b=$(mdls -raw -name kMDItemPhysicalSize "$1" 2>/dev/null)
  case "$b" in ""|"(null)") dir_kb "$1" ;; *) echo $((b/1024)) ;; esac
}
app_last(){
  local e; e=$(last_used_epoch "$1")
  if [ -n "$e" ]; then echo "Last opened $(month_of "$e")"; else echo "No record of being opened"; fi
}
# Leftovers for an app being uninstalled. Prints "<how><TAB><path>" where how is:
#   id   = folder/file named exactly after the app's bundle ID (or ID-prefixed helpers)
#   name = folder named exactly like the app, in YOUR Application Support/Caches/Logs only
# Names are compared as plain text (no wildcards). System folders are matched by ID only.
valid_bid(){ printf '%s' "$1" | grep -Eq '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'; }
GENERIC_NAMES='Google|Microsoft|Adobe|Apple|Mozilla|JetBrains|Python|Java|Oracle|Electron|Steam|Unity|Logs|Caches|Data|Cache|Helper|Updater|Update|App|Application|Support'
safe_entry(){ case "$1" in *'|'*|*$'\n'*|*$'\t'*) return 1 ;; esac; return 0; }
# "com.dev.app.something" counts as com.dev.app's file only if the ID has 3+ parts and
# no OTHER installed app owns that name (e.g. com.dev.app.pro is a different app).
# OTHER_BIDS is the list of installed bundle IDs, filled once per uninstall.
prefix_ok(){   # $1 = bid being removed, $2 = entry name starting with "$1."
  local bid="$1" n="$2" ob parts
  parts=$(printf '%s' "$bid" | awk -F. '{print NF}')
  [ "$parts" -ge 3 ] || return 1
  n="${n%.plist}"; n="${n%.savedState}"; n="${n%.binarycookies}"
  while IFS= read -r ob; do
    [ -n "$ob" ] && [ "$ob" != "$bid" ] || continue
    case "$n" in "$ob"|"$ob".*) return 1 ;; esac
  done <<< "$OTHER_BIDS"
  return 0
}
leftovers_for(){
  local bid="$1" name="$2" d e b
  valid_bid "$bid" || { log "Skipped leftover search: unusual app ID '$bid'"; return 0; }
  for d in "$USER_LIB/Application Support" "$USER_LIB/Caches" "$USER_LIB/Logs" \
           "$USER_LIB/Preferences" "$USER_LIB/Preferences/ByHost" "$USER_LIB/Containers" \
           "$USER_LIB/Application Scripts" "$USER_LIB/Saved Application State" "$USER_LIB/HTTPStorages" \
           "$USER_LIB/WebKit" "$USER_LIB/Cookies" "$USER_LIB/LaunchAgents" \
           "/Library/Application Support" "/Library/Caches" "/Library/Logs" \
           "/Library/Preferences" "/Library/LaunchAgents" "/Library/LaunchDaemons" "/Library/PrivilegedHelperTools"; do
    [ -d "$d" ] || continue
    for e in "$d"/* "$d"/.[!.]*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      b="${e##*/}"
      case "$b" in
        "$bid"|"$bid".plist|"$bid".savedState|"$bid".binarycookies) safe_entry "$e" && printf 'id\t%s\n' "$e" ;;
        "$bid".*) prefix_ok "$bid" "$b" && safe_entry "$e" && printf 'id\t%s\n' "$e" ;;
      esac
    done
  done
  if [ -d "$USER_LIB/Group Containers" ]; then
    for e in "$USER_LIB/Group Containers"/*; do
      b="${e##*/}"
      case "$b" in
        *."$bid"|"group.$bid") safe_entry "$e" && printf 'id\t%s\n' "$e" ;;
        "group.$bid".*) prefix_ok "$bid" "${b#group.}" && safe_entry "$e" && printf 'id\t%s\n' "$e" ;;
      esac
    done
  fi
  # Exact-name folders: only in your own Library, only for distinctive names
  if [ "${#name}" -ge 4 ] && ! printf '%s\n' "$name" | grep -Eqix "$GENERIC_NAMES"; then
    for d in "$USER_LIB/Application Support" "$USER_LIB/Caches" "$USER_LIB/Logs"; do
      e="$d/$name"
      { [ -e "$e" ] || [ -L "$e" ]; } && safe_entry "$e" && printf 'name\t%s\n' "$e"
    done
  fi
}
leftover_kind(){
  case "$1" in
    *"/Application Support/"*) echo "Settings & data" ;;
    */Caches/*) echo "Cache" ;;
    */Preferences/*) echo "Preferences" ;;
    *"/Group Containers/"*) echo "Shared app data" ;;
    */Containers/*|*"/Application Scripts/"*) echo "App data" ;;
    *"/Saved Application State/"*) echo "Saved window state" ;;
    */Logs/*) echo "Logs" ;;
    */LaunchAgents/*|*/LaunchDaemons/*) echo "Background helper" ;;
    */PrivilegedHelperTools/*) echo "Helper tool" ;;
    *) echo "Web data" ;;
  esac
}
installed_bids(){
  mdfind "kMDItemContentType == 'com.apple.application-bundle'" -attr kMDItemCFBundleIdentifier 2>/dev/null \
    | sed -n 's/.*kMDItemCFBundleIdentifier = //p' | grep -v '(null)'
  find /Applications "$HOME/Applications" /Library/Application\ Support "$HOME/Library/Application Support" -maxdepth 5 -name Info.plist -path '*.app/Contents/Info.plist' 2>/dev/null | \
    while IFS= read -r f; do /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$f" 2>/dev/null; done
}
# POSSIBLE leftovers from apps that are no longer installed. This is a best guess
# (an app installed somewhere unusual, or a command-line tool, can look "deleted"),
# so these are shown unticked and labelled as guesses. To lower the odds of a wrong
# guess, an item only counts if NO installed app shares its developer prefix.
find_orphans(){
  local vend d e id v
  vend=$(installed_bids | awk -F. 'NF>=2{print tolower($1"."$2)}' | sort -u)
  # Caches, settings and window state only. App data (Containers, Application Support) is never guessed at.
  for d in "$USER_LIB/Caches" "$USER_LIB/Preferences" "$USER_LIB/Saved Application State" \
           "$USER_LIB/HTTPStorages" "$USER_LIB/WebKit"; do
    [ -d "$d" ] || continue
    ls -1 "$d" 2>/dev/null | while IFS= read -r e; do
      id="${e%.plist}"; id="${id%.savedState}"; id="${id%.binarycookies}"
      printf '%s' "$id" | grep -Eq '^[A-Za-z0-9-]+\.[A-Za-z0-9-]+\.[A-Za-z0-9.-]+$' || continue
      case "$id" in com.apple.*|*.apple.*|local.mactidy*|group.*) continue ;; esac
      safe_entry "$d/$e" || continue
      v=$(printf '%s' "$id" | awk -F. '{print tolower($1"."$2)}')
      printf '%s\n' "$vend" | grep -Fxq "$v" && continue
      printf '%s\t%s\n' "$d/$e" "$id"
    done
  done
}

uninstall_flow(){
  progress_start "Looking at your apps…" "Measuring each app and checking when you last opened it."
  local apps lines="" a bid name kb orph="" orphn=0 orphkb=0
  apps=$(list_apps)
  OTHER_BIDS=$( { installed_bids; printf '%s\n' "$apps" | cut -f2; } | grep -v '^$' | sort -u )
  while IFS=$'\t' read -r a bid name; do
    [ -n "$a" ] || continue
    case "$a" in *'|'*) continue ;; esac
    kb=$(app_kb "$a")
    lines="$lines$a|$name|$(app_last "$a")|$(hr $kb)|$kb|false|false"$'\n'
  done <<< "$apps"
  # Leftovers from deleted apps, measured once and grouped by app ID: id<TAB>kb<TAB>path
  local orphtsv="" p id
  orph=$(find_orphans)
  while IFS=$'\t' read -r p id; do
    [ -n "$p" ] || continue
    case "$p" in *'|'*) continue ;; esac
    orphtsv="$orphtsv$id"$'\t'"$(dir_kb "$p")"$'\t'"$p"$'\n'
  done <<< "$orph"
  if [ -n "$orphtsv" ]; then
    orphn=$(printf '%s' "$orphtsv" | cut -f1 | sort -u | wc -l | tr -d ' ')
    orphkb=$(printf '%s' "$orphtsv" | awk -F'\t' '{s+=$2} END{print s+0}')
    lines="__orphans__|Possible leftovers from deleted apps|Best guess: caches and settings of $orphn app IDs with no installed app. You'll review each one, nothing pre-ticked.|$(hr $orphkb)|$orphkb|false|false"$'\n'"$lines"
  fi
  progress_stop

  local sel
  sel=$(check "Uninstall apps" "Tick the apps to remove completely, along with the settings, caches and support files they leave behind. Apple's apps and menu bar, background and sync apps (like Magnet or Dropbox) aren't listed, so nothing running in the background breaks." "Next" "Back" true "$lines")
  { [ "$sel" = "CANCEL" ] || [ -z "$sel" ]; } && return 0

  progress_start "Finding leftovers…" "Checking your Library folders for files that belong to the selected apps."
  local review="" k p where bids=""
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    if [ "$k" = "__orphans__" ]; then
      # one row per deleted app: "orphan:<id>"
      review="$review$(printf '%s' "$orphtsv" | awk -F'\t' '
        { n[$1]++; kb[$1]+=$2; p=$3; sub(/\/[^\/]*$/,"",p); sub(/.*\//,"",p); if (index(w[$1], p)==0) w[$1]=(w[$1]=="" ? p : w[$1] ", " p) }
        END { for (id in n) printf "%d\t%s\t%d\t%s\n", kb[id], id, n[id], w[id] }' | sort -rn | \
        while IFS=$'\t' read -r kb id cnt where; do
          printf 'orphan:%s|%s|Best guess: no installed app uses this ID · %s item(s) in %s|%s|%s|false|false\n' "$id" "$id" "$cnt" "$where" "$(hr $kb)" "$kb"
        done)"$'\n'
      continue
    fi
    bid=$(printf '%s\n' "$apps" | awk -F'\t' -v k="$k" '$1==k{print $2; exit}')
    name=$(basename "$k" .app)
    bids="$bids$bid"$'\n'
    kb=$(app_kb "$k")
    review="$review$k|$name|The app · $(pretty "${k%/*}")|$(hr $kb)|$kb|true|false"$'\n'
    local how tick
    while IFS=$'\t' read -r how p; do
      [ -n "$p" ] || continue
      safe_entry "$p" || { log "Skipped odd file name: $p"; continue; }
      kb=$(dir_kb "$p"); where="$(leftover_kind "$p") · $(pretty "${p%/*}")"; tick=true
      [ "$how" = "name" ] && { where="Matched by name only, check before removing · $where"; tick=false; }
      case "$p" in /Library/*) where="$where · needs password" ;; esac
      review="$review$p|$(basename "$p")|$where|$(hr $kb)|$kb|$tick|false"$'\n'
    done < <(leftovers_for "$bid" "$name" | sort -u -t$'\t' -k2)
  done <<< "$sel"
  progress_stop

  local rsel
  rsel=$(check "Review what will be removed" "Everything ticked goes to the Trash. Untick anything you want to keep." "Uninstall" "Back" true "$review")
  { [ "$rsel" = "CANCEL" ] || [ -z "$rsel" ]; } && return 0

  # Turn "orphan:<id>" rows back into the files they stand for
  local targets="" k2
  while IFS= read -r k2; do
    [ -n "$k2" ] || continue
    case "$k2" in
      orphan:*) targets="$targets$(printf '%s' "$orphtsv" | awk -F'\t' -v id="${k2#orphan:}" '$1==id{print $3}')"$'\n' ;;
      *) targets="$targets$k2"$'\n' ;;
    esac
  done <<< "$rsel"
  rsel="$targets"
  while IFS= read -r bid; do [ -n "$bid" ] && quit_bid "$bid"; done <<< "$bids"
  progress_start "Uninstalling…" "Moving the selected apps and their leftovers to the Trash."
  local admin=() n=0 total=0
  while IFS= read -r p; do
    [ -e "$p" ] || continue
    kb=$(dir_kb "$p")
    case "$p" in "$USER_LIB/LaunchAgents/"*) launchctl bootout "gui/$(id -u)" "$p" >/dev/null 2>&1 ;; esac
    case "$p" in
      /Library/*) admin+=("$p"); n=$((n+1)); total=$((total+kb)); continue ;;
      *.app) if [ -d "$p/Contents" ]; then finder_trash "$p" || to_trash "$p"; else to_trash "$p"; fi ;;
      *) to_trash "$p" ;;
    esac
    if [ -e "$p" ]; then admin+=("$p"); fi
    n=$((n+1)); total=$((total+kb))
  done <<< "$rsel"
  progress_stop
  [ ${#admin[@]} -gt 0 ] && admin_trash "${admin[@]}"

  local left=0
  while IFS= read -r p; do [ -n "$p" ] && [ -e "$p" ] && left=$((left+1)); done <<< "$rsel"
  local body="Moved $((n-left)) item(s) to the Trash. Nothing was deleted permanently. Your free space goes up once you empty the Trash (right-click the Trash in your Dock › Empty Trash)."
  body="$body

$(manifest_note)"
  [ "$left" -gt 0 ] && body="$body

$left item(s) were left in place (password cancelled, protected by macOS, or couldn't be moved safely). Details are in ~/Library/Logs/MacTidy.log."
  log "Uninstall: $(echo "$rsel" | tr '\n' ';')"
  msg "Uninstall complete" "" "$body" "Done" "$(hr $total) removed" >/dev/null
}

# ---- Large & old files ---------------------------------------------------------
user_file_filter(){
  grep -v -E "^$HOME/Library/|/\.Trash/|\.photoslibrary/|\.musiclibrary/|\.tvlibrary/|\.app/|/\.[^/]+/" | \
  while IFS= read -r p; do [ -f "$p" ] && printf '%s\n' "$p"; done
}
large_flow(){
  progress_start "Looking for large & old files…" "Searching your home folder. Your Photos and Music libraries are left out."
  local cand
  cand=$( { mdfind -onlyin "$HOME" "kMDItemFSSize >= $((LARGE_MB*1048576))"
            mdfind -onlyin "$HOME" "kMDItemFSSize >= $((OLD_MB*1048576)) && kMDItemFSContentChangeDate <= \$time.today(-$OLD_DAYS)"
          } 2>/dev/null | user_file_filter | sort -u)
  if [ -z "$cand" ]; then   # Spotlight off or not indexed: slower search
    cand=$(find "$HOME" \( -path "$HOME/Library" -o -path "$HOME/.Trash" -o -name '*.photoslibrary' -o -name '*.app' -o -name '.*' \) -prune \
             -o -type f -size +$((OLD_MB*1024*2)) -print 2>/dev/null | head -500)
  fi
  local now rows="" p kb e age detail
  now=$(date +%s)
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in *'|'*) continue ;; esac                         # can't list safely
    kb=$(( $(stat -f %b "$p" 2>/dev/null || echo 0) / 2 ))
    [ "$kb" -ge $((OLD_MB*1024)) ] || continue                  # skip cloud-only placeholders
    e=$(last_used_epoch "$p")
    if [ -n "$e" ]; then detail="Last opened $(month_of "$e")"
    else e=$(stat -f %m "$p" 2>/dev/null); detail="Never opened · added $(month_of "$e")"; fi
    age=$(( (now - ${e:-$now}) / 86400 ))
    [ "$kb" -ge $((LARGE_MB*1024)) ] || [ "$age" -ge "$OLD_DAYS" ] || continue
    rows="$rows$kb|$p|$(basename "$p" | tr '|' ' ')|$(pretty "${p%/*}") · $detail"$'\n'
  done <<< "$cand"
  local lines
  lines=$(printf '%s' "$rows" | sort -t'|' -k1,1rn | head -80 | while IFS='|' read -r kb k t d; do
    [ -n "$k" ] && printf '%s|%s|%s|%s|%s|false|false\n' "$k" "$t" "$d" "$(hr $kb)" "$kb"
  done)
  progress_stop

  if [ -z "$lines" ]; then
    msg "Large & old files" "Nothing found" "No files over $LARGE_MB MB, and nothing over $OLD_MB MB you haven't opened in a year. Nice and tidy." "Done" >/dev/null
    return 0
  fi
  local sel
  sel=$(check "Large & old files" "Files over $LARGE_MB MB, plus files over $OLD_MB MB you haven't opened in a year. Nothing is ticked: choose what to move to the Trash." "Move to Trash" "Back" true "$lines")
  { [ "$sel" = "CANCEL" ] || [ -z "$sel" ]; } && return 0

  local rec="$SUPPORT/trash_record" n=0 total=0
  : > "$rec"; TRASH_RECORD="$rec"
  while IFS= read -r p; do
    [ -f "$p" ] || continue
    kb=$(( $(stat -f %b "$p" 2>/dev/null || echo 0) / 2 ))
    to_trash "$p" && { n=$((n+1)); total=$((total+kb)); }
  done <<< "$sel"
  TRASH_RECORD=""
  local r
  r=$(msg "Moved to the Trash" "$n file(s)" "They're in the Trash, so you can still drag them back. Empty just these files now to free the space? (The rest of your Trash isn't touched.)" "Keep in Trash|Empty These Now" "$(hr $total)")
  if [ "$r" = "Empty These Now" ]; then
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      [ "${p%/*}" = "$HOME/.Trash" ] || { log "Refused to empty (not directly in Trash): $p"; continue; }
      rm -rf -- "$p" && record deleted "$p"
    done < "$rec"
    log "Permanently deleted $n file(s) from Trash ($(hr $total))"
    msg "Space freed" "" "Those files are gone for good." "Done" "$(hr $total) freed" >/dev/null
  fi
  rm -f "$rec"
}

# ---- Menu bar monitor (runs at login via launchd) ------------------------------
MB_LABEL="local.mactidy.menubar"
MB_PLIST="$HOME/Library/LaunchAgents/$MB_LABEL.plist"
APP_BUNDLE="$(cd "$SELF_DIR/../.." && pwd)"
mb_running(){ pgrep -f "MacTidy.*menubar.js|Resources/menubar.js" >/dev/null 2>&1; }
monitor_on(){
  mkdir -p "$(dirname "$MB_PLIST")"
  cat > "$MB_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$MB_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/usr/bin/osascript</string><string>-l</string><string>JavaScript</string><string>$SELF_DIR/menubar.js</string><string>$APP_BUNDLE</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)/$MB_LABEL" >/dev/null 2>&1
  launchctl bootstrap "gui/$(id -u)" "$MB_PLIST" >/dev/null 2>&1
}
monitor_off(){
  launchctl bootout "gui/$(id -u)/$MB_LABEL" >/dev/null 2>&1
  rm -f "$MB_PLIST"; pkill -f "Resources/menubar.js" >/dev/null 2>&1
}
monitor_menu(){
  local state="Off" r
  { [ -f "$MB_PLIST" ] || mb_running; } && state="On"
  r=$(msg "Menu bar monitor" "Currently: $state" "Shows CPU and memory use in your menu bar. Click it for disk space, memory pressure, the busiest apps, a one-click Quick Clean, and a shortcut back to Mac Tidy.

It starts automatically when you log in and checks every 5 seconds. Its own memory use is shown at the bottom of its menu; it restarts itself if that ever grows past 120 MB." "Back|Turn Off|Turn On")
  case "$r" in
    "Turn On") monitor_on; sleep 1
      if mb_running; then log "Menu bar monitor on"; msg "Monitor is on" "Look at the top-right of your screen" "Click the gauge in your menu bar for details. You can turn it off here any time, or choose Quit Monitor from its menu." "Done" >/dev/null
      else msg "Couldn't start the monitor" "" "Details are in ~/Library/Logs/MacTidy.log." "OK" >/dev/null; fi ;;
    "Turn Off") monitor_off; log "Menu bar monitor off"; msg "Monitor is off" "" "Turn it back on any time from the home screen." "Done" >/dev/null ;;
  esac
}

# ---- Show status on iPhone (Phone Tidy "Your Mac" card) ------------------------------
# Off by default. When on, a small launch agent announces read-only numbers (free disk,
# CPU, memory, last clean) over Bonjour on your Wi-Fi as "_mactidy._tcp". Nothing listens
# on the network and nothing can be changed or deleted from the phone.
AN_LABEL="local.mactidy.announce"
AN_PLIST="$HOME/Library/LaunchAgents/$AN_LABEL.plist"
write_last_run_json(){   # $1 = KB freed; read by announce-status.sh
  printf '{"date":"%s","freed_kb":%d}\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$(( ${1:-0} + 0 ))" > "$SUPPORT/last_run.json"
}
announce_running(){ pgrep -f "Resources/announce-status.sh" >/dev/null 2>&1; }
# The announcer reads the version from the app's own Info.plist, so nothing version-specific
# goes in the launch agent (an old MACTIDY_VERSION here kept showing the old version after updates).
write_announce_plist(){   # $1 = path of announce-status.sh to run
  mkdir -p "$(dirname "$AN_PLIST")"
  cat > "$AN_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$AN_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$1</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
</dict></plist>
EOF
}
announce_on(){
  write_announce_plist "$SELF_DIR/announce-status.sh"
  launchctl bootout "gui/$(id -u)/$AN_LABEL" >/dev/null 2>&1
  launchctl bootstrap "gui/$(id -u)" "$AN_PLIST" >/dev/null 2>&1
}
announce_off(){
  launchctl bootout "gui/$(id -u)/$AN_LABEL" >/dev/null 2>&1
  rm -f "$AN_PLIST"; pkill -f "Resources/announce-status.sh" >/dev/null 2>&1
}
announce_menu(){
  local state="Off" r
  [ -f "$AN_PLIST" ] && state="On"
  r=$(msg "Show Status on iPhone" "Currently: $state" "Lets Phone Tidy on your iPhone show this Mac's free space, CPU, memory and last clean-up over your Wi-Fi.

Read-only: nothing can be changed or deleted from the phone, and no names or files are shared, only numbers and this Mac's name. Anyone on the same Wi-Fi could see these numbers, so turn it off on café or office networks. It stays on, even after a restart, until you turn it off here." "Back|Turn Off|Turn On")
  case "$r" in
    "Turn On") announce_on; sleep 1
      if announce_running; then log "Status for iPhone on"; msg "Status for iPhone is on" "Open Phone Tidy and tap Show My Mac" "Your iPhone needs to be on the same Wi-Fi. Turn this off here any time." "Done" >/dev/null
      else msg "Couldn't turn it on" "" "Details are in ~/Library/Logs/MacTidy.log." "OK" >/dev/null; fi ;;
    "Turn Off") announce_off; log "Status for iPhone off"; msg "Status for iPhone is off" "" "This Mac no longer shows up in Phone Tidy." "Done" >/dev/null ;;
  esac
}

# ---- Auto-update ------------------------------------------------------------------
# Resources/update-url.txt holds the address of latest.json, e.g.
#   https://github.com/YOU/mac-tidy/releases/latest/download/latest.json
# latest.json: {"version":"2.4","url":"https://…/MacTidy-2.4.zip","sha256":"…","sig":"<base64>","notes":"…"}
# Every update must be SIGNED: "sig" is an RSA-SHA256 signature of the zip made with the
# developer's private key (publish-update.sh). The matching public key ships inside the
# app (Resources/update-pubkey.pem). No key in the app = updates switched off. The
# checksum alone only catches damaged downloads; the signature proves who made it.
PUBKEY="$SELF_DIR/update-pubkey.pem"
CURL_SAFE=(--proto =https --proto-redir =https -fsSL)
CUR_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null)
version_gt(){ awk -v a="$1" -v b="$2" 'BEGIN{n=split(a,x,".");m=split(b,y,".");for(i=1;i<=(n>m?n:m);i++){if((x[i]+0)>(y[i]+0)){exit 0}if((x[i]+0)<(y[i]+0)){exit 1}}exit 1}'; }
# Read one text field from a JSON file. Uses macOS's built-in JavaScript (plutil can't read JSON).
json_get(){
  osascript -l JavaScript - "$1" "$2" 2>/dev/null <<'EOF'
function run(a) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(a[0], 4, null);
  if (!s || s.isNil()) return '';
  try { var v = JSON.parse(s.js)[a[1]]; return (typeof v === 'string' || typeof v === 'number') ? String(v) : ''; }
  catch (e) { return ''; }
}
EOF
}
# Sets NEW_VERSION/NEW_URL/NEW_SHA/NEW_NOTES and returns 0 when a newer version exists
update_available(){
  local feed tmp
  feed=$(tr -d '[:space:]' < "$SELF_DIR/update-url.txt" 2>/dev/null)
  case "$feed" in https://*) ;; *) return 1 ;; esac
  [ -s "$PUBKEY" ] || { log "Updates off: no signing key in this copy"; return 1; }
  tmp="$SUPPORT/latest.json"
  curl "${CURL_SAFE[@]}" --max-time 10 "$feed" -o "$tmp" 2>/dev/null || return 1
  NEW_VERSION=$(json_get "$tmp" version); NEW_URL=$(json_get "$tmp" url)
  NEW_SHA=$(json_get "$tmp" sha256 | tr 'A-F' 'a-f'); NEW_NOTES=$(json_get "$tmp" notes); NEW_SIG=$(json_get "$tmp" sig)
  rm -f "$tmp"
  case "$NEW_URL" in https://*) ;; *) return 1 ;; esac
  [ -n "$NEW_VERSION" ] && [ -n "$NEW_SHA" ] && [ -n "$NEW_SIG" ] && version_gt "$NEW_VERSION" "${CUR_VERSION:-0}"
}
install_update(){
  local work zip new
  work="$(mktemp -d)"; zip="$work/update.zip"
  progress_start "Updating Mac Tidy…" "Downloading version $NEW_VERSION."
  if ! curl "${CURL_SAFE[@]}" --max-time 300 "$NEW_URL" -o "$zip"; then
    progress_stop; msg "Update failed" "" "Couldn't download the update. Check your internet connection and try again." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  printf '%s' "$NEW_SIG" | openssl base64 -d -A > "$work/update.sig" 2>/dev/null
  if ! openssl dgst -sha256 -verify "$PUBKEY" -signature "$work/update.sig" "$zip" >/dev/null 2>&1; then
    progress_stop; log "Update REFUSED: signature check failed"; msg "Update stopped" "" "This update isn't signed by Mac Tidy's developer, so it wasn't installed. Nothing was changed." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  if [ "$(shasum -a 256 "$zip" | awk '{print $1}' | tr 'A-F' 'a-f')" != "$NEW_SHA" ]; then
    progress_stop; log "Update checksum mismatch"; msg "Update stopped" "" "The download didn't match its fingerprint, so it wasn't installed. Nothing was changed." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  ditto -x -k "$zip" "$work/x" 2>/dev/null
  new=$(find "$work/x" -maxdepth 3 -name 'Mac Tidy.app' -type d | head -1)
  # The new version must carry the same signing key (stops a key swap via a hijacked feed)
  if [ -n "$new" ] && ! cmp -s "$PUBKEY" "$new/Contents/Resources/update-pubkey.pem"; then
    progress_stop; log "Update REFUSED: signing key changed"; msg "Update stopped" "" "The new version uses a different signing key, so it wasn't installed. Nothing was changed." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  if [ -z "$new" ] || [ ! -x "$new/Contents/MacOS/MacTidy" ]; then
    progress_stop; msg "Update failed" "" "The download didn't contain Mac Tidy." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  # The signature covers the zip, not latest.json's version number, so an older signed release
  # could be offered as "new". Check the version inside the app itself.
  local real; real=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$new/Contents/Info.plist" 2>/dev/null)
  if [ "$real" != "$NEW_VERSION" ] || ! version_gt "$real" "${CUR_VERSION:-0}"; then
    progress_stop; log "Update REFUSED: offered $NEW_VERSION, download is ${real:-unknown}, installed $CUR_VERSION"
    msg "Update stopped" "" "The download isn't the newer version it claimed to be, so it wasn't installed. Nothing was changed." "OK" >/dev/null; rm -rf "$work"; return 1
  fi
  # Swap the app in place (old copy goes to the Trash), keeping schedules pointed at the same path
  local parent old; parent="$(dirname "$APP_BUNDLE")"
  old="$HOME/.Trash/Mac Tidy $CUR_VERSION $(date +%s).app"
  if mv "$APP_BUNDLE" "$old"; then
    if ! ditto "$new" "$parent/Mac Tidy.app"; then mv "$old" "$APP_BUNDLE"; fi
  fi
  if [ -x "$parent/Mac Tidy.app/Contents/MacOS/MacTidy" ] && [ -e "$old" ]; then
    log "Updated $CUR_VERSION -> $NEW_VERSION"
    [ -f "$MB_PLIST" ] && { launchctl bootout "gui/$(id -u)/$MB_LABEL" >/dev/null 2>&1; launchctl bootstrap "gui/$(id -u)" "$MB_PLIST" >/dev/null 2>&1; }
    [ -f "$AN_PLIST" ] && write_announce_plist "$parent/Mac Tidy.app/Contents/Resources/announce-status.sh"
    [ -f "$AN_PLIST" ] && { launchctl bootout "gui/$(id -u)/$AN_LABEL" >/dev/null 2>&1; launchctl bootstrap "gui/$(id -u)" "$AN_PLIST" >/dev/null 2>&1; }
    progress_stop; rm -rf "$work"
    open -n "$parent/Mac Tidy.app"; exit 0
  fi
  progress_stop; rm -rf "$work"
  msg "Update failed" "" "Couldn't replace the app. Try dragging the new version into Applications yourself." "OK" >/dev/null
}
# Interactive: ask at most once a day
maybe_update(){
  local stamp="$SUPPORT/last_update_check"
  [ -f "$stamp" ] && [ -z "$(find "$stamp" -mtime +0 2>/dev/null)" ] && return 0
  touch "$stamp"
  update_available || return 0
  local r
  r=$(msg "Update available" "Mac Tidy $NEW_VERSION (you have $CUR_VERSION)" "${NEW_NOTES:-A new version is ready.}" "Later|Update Now")
  [ "$r" = "Update Now" ] && install_update
}


# ---- Privacy mode: access only for the length of a session ----------------------
# Mac Tidy works without Full Disk Access. macOS asks for folder access or app
# control only when a tool needs it; when you quit, Mac Tidy resets those grants
# so macOS asks again next time. The admin password is never stored.
SESSION_FLAG="$SUPPORT/session_used_access"
BUNDLE_ID="local.mactidy"
mark_access(){ touch "$SESSION_FLAG"; }
# Reset one permission for Mac Tidy; prints ok|fail
reset_perm(){ if tccutil reset "$1" "$BUNDLE_ID" >/dev/null 2>&1; then echo ok; else echo fail; fi; }
end_session(){
  [ -f "$SESSION_FLAG" ] || has_fda || return 0
  local folders apps body fdaline r tick='✓' warn='⚠︎'
  folders="ok"
  for s in SystemPolicyDownloadsFolder SystemPolicyDesktopFolder SystemPolicyDocumentsFolder; do
    [ "$(reset_perm "$s")" = ok ] || folders="fail"
  done
  apps=$(reset_perm AppleEvents)
  log "Session access reset: folders=$folders appcontrol=$apps"

  fdaline="$tick  Full Disk Access: not used"
  if has_fda; then
    r=$(msg "One more step" "Switch off Full Disk Access for Mac Tidy" "Mac Tidy doesn't need Full Disk Access anymore, and macOS only lets you switch it off yourself (no app can do it for you).

Click Open Settings, switch off Mac Tidy (or select it and click −), then come back and click Done." "Skip|Open Settings")
    if [ "$r" = "Open Settings" ]; then
      open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
      msg "Waiting for you" "Switch off Mac Tidy under Full Disk Access" "Click Done once it's off." "Done" >/dev/null
    fi
    if has_fda; then fdaline="$warn  Full Disk Access: still on. Switch it off in System Settings › Privacy & Security › Full Disk Access."
    else fdaline="$tick  Full Disk Access: off"; fi
  fi

  body="$( [ "$folders" = ok ] && echo "$tick  Folder access (Downloads, Desktop, Documents): removed" || echo "$warn  Folder access: couldn't reset automatically. Remove it in System Settings › Privacy & Security › Files & Folders.")
$( [ "$apps" = ok ] && echo "$tick  Permission to control Finder and quit apps: removed" || echo "$warn  App control: couldn't reset automatically. Remove it in System Settings › Privacy & Security › Automation.")
$tick  Administrator password: never stored. macOS forgot it right after each step.
$fdaline

Next time you clean up, macOS will ask again before Mac Tidy can touch anything."
  if [ "$folders" = ok ] && [ "$apps" = ok ] && ! has_fda; then
    msg "Access removed" "Mac Tidy is back to no special access" "$body" "Done" >/dev/null
  else
    msg "Almost done" "Some access needs a click from you" "$body" "Done" >/dev/null
  fi
  rm -f "$SESSION_FLAG"
}

# ---- Runs -------------------------------------------------------------------
run_auto(){
  if ! take_lock; then log "Weekly run skipped: Mac Tidy is already running"; return 0; fi
  start_manifest
  log "Weekly run started"
  if [ -f "$AN_PLIST" ] && grep -q MACTIDY_VERSION "$AN_PLIST" 2>/dev/null; then announce_on; log "Status for iPhone: launch agent no longer pins the version"; fi
  local before after freed trashed apps msg
  before=$(free_kb)
  clean_logs; clean_dev; clean_pkg   # no app caches: they rebuild within days, so clearing them weekly only slows apps down
  trashed=0   # Downloads and Mail need permissions, so the weekly run leaves them alone
  after=$(free_kb); freed=$((after-before)); [ "$freed" -lt 0 ] && freed=0
  msg="Freed about $(hr $freed)."
  [ "$trashed" -gt 0 ] && msg="$msg Moved $trashed old installer(s) to the Trash."
  apps=$(heavy_apps | cut -f1 | paste -sd, - | sed 's/,/, /g')
  [ -n "$apps" ] && msg="$msg Using a lot of memory or CPU: $apps."
  update_available && msg="$msg Mac Tidy $NEW_VERSION is available. Open Mac Tidy to update."
  echo "$(date '+%b %-d') · freed $(hr $freed)" > "$SUPPORT/last_run"
  write_last_run_json "$freed"
  notify "$msg"; log "$msg $(manifest_note)"
}

clean_flow(){
  local r
  progress_start "Scanning your Mac…" "Measuring developer files, old projects, installers, logs and caches. This can take a minute."
  local lines="" n
  # item key title detail kb on  -> greyed out automatically when there's nothing to clean
  item(){
    if [ "$4" -ge 64 ]; then lines="$lines$1|$2|$3|$(hr $4)|$4|$5|false"$'\n'
    else lines="$lines$1|$2|Nothing to clean right now.|Clean|0|false|true"$'\n'; fi
  }
  local CACHE_NOTE="Only frees space for a few days: apps rebuild these, and macOS clears them itself when space runs low. Worth it if you need room right now."
  if [ "$DEMO" = 1 ]; then
    sleep 2
    item dev    "Developer files" "Xcode build products and caches. Simulators and their data are never touched." 2569011 false
    item node   "Old node_modules folders" "3 projects with no changes in $NODE_DAYS+ days. Moved to the Trash; npm install rebuilds them." 1468006 false
    item inst   "Old installers in Downloads" ".dmg and .pkg files older than $INSTALLER_DAYS days. Moved to the Trash. macOS may ask for Downloads access." 1782579 false
    item pkg    "Homebrew & npm download caches" "Download caches only. Installed packages are never touched." 901775 false
    item logs   "Logs & crash reports" "Older than $LOG_DAYS days." 318767 false
    item caches "App caches" "$CACHE_NOTE" 2411724 false
    lines="${lines}tm|Time Machine local snapshots|macOS also clears these on its own when space runs low.|3 found|0|false|false"$'\n'
  else
    item dev    "Developer files" "Xcode build products and caches. Simulators and their data are never touched." "$(size_dev)" false
    local nn; nn=$(find_node | grep -c .)
    item node   "Old node_modules folders" "$nn project(s) with no changes in $NODE_DAYS+ days. Moved to the Trash; npm install rebuilds them." "$(size_node)" false
    item inst   "Old installers in Downloads" ".dmg and .pkg files older than $INSTALLER_DAYS days. Moved to the Trash. macOS may ask for Downloads access." "$(size_inst)" false
    item pkg    "Homebrew & npm download caches" "Download caches only. Installed packages are never touched." "$(size_pkg)" false
    item logs   "Logs & crash reports" "Older than $LOG_DAYS days." "$(size_logs)" false
    item caches "App caches" "$CACHE_NOTE" "$(size_caches)" false
    n=$(count_tm)
    if [ "$n" -gt 0 ]; then lines="${lines}tm|Time Machine local snapshots|macOS also clears these on its own when space runs low.|$n found|0|false|false"$'\n'
    else lines="${lines}tm|Time Machine local snapshots|None right now.|Clean|0|false|true"$'\n'; fi
    if has_fda; then
      item maildl "Mail attachment copies" "Copies of attachments you opened, $MAILDL_DAYS+ days old. Originals stay in Mail." "$(size_maildl)" false
      item trash  "Old Trash items" "In the Trash for $TRASH_DAYS+ days. Deleted for good." "$(size_trash)" false
    fi
  fi
  progress_stop

  local sel
  sel=$(check "Here's what I found" "Nothing is ticked. The top items free lasting space; tick what you want gone." "Clean" "Cancel" true "$lines")
  [ "$sel" = "CANCEL" ] && return 0
  has(){ printf '%s\n' "$sel" | grep -Fxq -- "$1"; }

  local before after freed trashed=0 k; NODE_TRASHED=0
  if [ "$DEMO" = 1 ]; then
    progress_start "Cleaning…" "Preview: this is where Mac Tidy would remove the items you ticked."
    sleep 3
    local apps; apps=$(printf 'Google Chrome\t76\tOpen 3d 4h  ·  4.1 GB memory  ·  12%% CPU\nFigma\t3\tOpen 3h  ·  1.6 GB memory  ·  45%% CPU\n')
    freed=$(printf '%s\n' "$sel" | L="$lines" awk 'BEGIN{n=split(ENVIRON["L"],r,"\n"); for(i=1;i<=n;i++){split(r[i],f,"|"); kb[f[1]]=f[5]}} {s+=kb[$1]} END{print s+0}')
    has inst && trashed=4; has node && NODE_TRASHED=3
    progress_stop
  else
  before=$(free_kb)
  progress_start "Cleaning…" "Removing the items you selected."
  for k in dev node pkg logs caches maildl trash tm; do
    has "$k" && { log "Cleaning: $k"; "clean_$k"; }
  done
  if has inst; then trashed=$(find_inst | wc -l | tr -d ' '); log "Cleaning: inst"; clean_inst; fi
  after=$(settle_free); freed=$((after-before)); [ "$freed" -lt 0 ] && freed=0
  local apps; apps=$(heavy_apps)
  progress_stop
  fi

  # Apps open too long, or heavy on CPU/memory
  local quitlist=""
  if [ -n "$apps" ]; then
    local alines asel
    alines=$(printf '%s\n' "$apps" | awk -F'\t' '{gsub(/\|/," ",$1); printf "%s|%s|%s||0|false\n", $1, $1, $3}')
    asel=$(check "Apps using a lot of memory or CPU" "macOS manages memory well by itself, so quitting only helps if one of these is misbehaving (for example a browser that keeps growing). Nothing is ticked; apps still ask to save open work." "Quit Selected" "Keep All" false "$alines")
    if [ "$asel" != "CANCEL" ] && [ -n "$asel" ]; then
      while IFS= read -r name; do
        [ -n "$name" ] || continue
        [ "$DEMO" = 1 ] || quit_app "$name"; quitlist="$quitlist$name, "
      done <<< "$asel"
    fi
  fi

  local body="" extra
  [ "$trashed" -gt 0 ] && body="${body}Moved $trashed old installer(s) to the Trash. Empty the Trash to free that space too."$'\n'
  [ "${NODE_TRASHED:-0}" -gt 0 ] && body="${body}Moved $NODE_TRASHED old node_modules folder(s) to the Trash. Empty the Trash to free that space too."$'\n'
  [ -n "$quitlist" ] && body="${body}Quit: ${quitlist%, }."$'\n'
  extra=$(report_only)
  [ -n "$extra" ] && body="${body}"$'\n'"Worth a look (not touched):"$'\n'"$extra"
  [ -z "$body" ] && body="Your Mac is tidy."
  [ "$DEMO" = 1 ] || { local mn; mn=$(manifest_note); [ -n "$mn" ] && body="$body"$'\n'"$mn"; }
  [ "$DEMO" = 1 ] && body="This was a preview with sample numbers. Nothing was deleted and no apps were quit."$'\n\n'"$body"
  [ "$DEMO" = 1 ] || { echo "$(date '+%b %-d') · freed $(hr $freed)" > "$SUPPORT/last_run"; write_last_run_json "$freed"; }
  log "Preview=$DEMO. Freed $(hr $freed). $(echo "$body" | tr '\n' ' ')"
  msg "All done" "$(hr "$(free_kb)") now available" "$body" "Done" "$(hr $freed) freed" >/dev/null
}


# ---- Home screen ------------------------------------------------------------------
mitem(){ # key title detail icon badge badgeAccent(true|false) primary(true|false)
  printf '{"key":%s,"title":%s,"detail":%s,"icon":%s,"badge":%s,"badgeAccent":%s,"primary":%s}' \
    "$(js "$1")" "$(js "$2")" "$(js "$3")" "$(js "$4")" "$(js "${5:-}")" "${6:-false}" "${7:-false}"
}
home_menu(){
  local sched="Off" mon="Off" foot items
  [ -f "$AGENT_PLIST" ] && sched="On · Sundays"
  { [ -f "$MB_PLIST" ] || mb_running; } && mon="On"
  foot="Version ${CUR_VERSION:-?}"; [ -f "$SUPPORT/last_run" ] && foot="Last clean: $(cat "$SUPPORT/last_run")   ·   $foot"
  items="$(mitem large "Large & Old Files" "Big files and files you haven't opened in a year" doc.text.magnifyingglass "Most space" true true)"
  items="$items,$(mitem uninstall "Uninstall Apps" "Remove apps completely, including their leftovers" trash)"
  items="$items,$(mitem clean "Scan & Clean" "Developer files, old projects and installers, logs, caches" sparkles)"
  items="$items,$(mitem monitor "Menu Bar Monitor" "Live CPU and memory use in your menu bar" gauge.with.dots.needle.50percent "$mon" "$([ "$mon" = On ] && echo true || echo false)")"
  local ann="Off"; [ -f "$AN_PLIST" ] && ann="On"
  items="$items,$(mitem announce "Show Status on iPhone" "Free space, CPU, memory and last clean in Phone Tidy" iphone "$ann" "$([ "$ann" = On ] && echo true || echo false)")"
  items="$items,$(mitem schedule "Weekly Auto-Clean" "Logs, Xcode build files and download caches, every Sunday" calendar.badge.clock "$sched" "$([ "$sched" = Off ] && echo false || echo true)")"
  items="$items,$(mitem preview "Preview a Clean" "Walk through every screen with sample data. Nothing is deleted." eye)"
  if [ -s "$SELF_DIR/update-url.txt" ]; then items="$items,$(mitem update "Check for Updates" "You have version ${CUR_VERSION:-?}" arrow.down.circle)"; fi
  local avail big delta
  avail=$(free_kb); big="$(hr "$avail") available"
  delta=$(( avail - ${START_FREE:-$avail} ))
  [ "$delta" -ge 102400 ] && big="$big  (+$(hr "$delta") freed)"
  ui menu "{\"icon\":$(js "$ICON"),\"title\":\"Mac Tidy\",\"subtitle\":\"Keep your Mac clean, quick and roomy. Privacy mode: access is only used during a cleanup and removed when you quit.\",\"big\":$(js "$big"),\"footer\":$(js "$foot"),\"cancel\":\"Quit\",\"items\":[$items]}"
}

run_interactive(){
  trap on_force_quit TERM
  if ! take_lock; then
    osascript -e 'display alert "Mac Tidy is already running" message "Finish or quit the other Mac Tidy window first (a weekly clean may be running in the background)."' >/dev/null 2>&1
    exit 0
  fi
  start_ui_server
  START_FREE=$(free_kb)
  start_manifest
  if [ -f "$MB_PLIST" ] && ! grep -q SuccessfulExit "$MB_PLIST" 2>/dev/null; then monitor_on; log "Menu bar monitor refreshed to the lighter version"; fi
  if [ -f "$AN_PLIST" ] && grep -q MACTIDY_VERSION "$AN_PLIST" 2>/dev/null; then announce_on; log "Status for iPhone: launch agent no longer pins the version"; fi
  maybe_update
  if [ "$DEMO" = 1 ]; then clean_flow; DEMO=0; BADGE=""; fi
  if [ "$START_TOOL" = "clean" ]; then mark_access; clean_flow; fi
  local k r
  while :; do
    k=$(home_menu)
    case "$k" in
      clean) mark_access; clean_flow ;;
      uninstall) mark_access; uninstall_flow ;;
      large) mark_access; large_flow ;;
      monitor) monitor_menu ;;
      announce) announce_menu ;;
      schedule) schedule_menu ;;
      preview) DEMO=1; BADGE="PREVIEW · NOTHING IS DELETED"; clean_flow; DEMO=0; BADGE="" ;;
      update)
        if update_available; then
          r=$(msg "Update available" "Mac Tidy $NEW_VERSION (you have $CUR_VERSION)" "${NEW_NOTES:-A new version is ready.}" "Later|Update Now")
          [ "$r" = "Update Now" ] && install_update
        else
          msg "You're up to date" "Mac Tidy $CUR_VERSION" "This is the latest version." "OK" >/dev/null
        fi ;;
      *) end_session; exit 0 ;;
    esac
  done
}

if [ "$MODE" = "auto" ]; then run_auto; else run_interactive; fi
