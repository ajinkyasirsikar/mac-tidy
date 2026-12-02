#!/bin/bash
# Mac Tidy status announcer for Phone Tidy ("Your Mac" card). Based on Phone Tidy's
# docs/mac-tidy/announce-status.sh (step 4), built into Mac Tidy behind the
# "Show Status on iPhone" switch (off by default).
#
# Announces a Bonjour service "_mactidy._tcp" on the local network whose TXT record
# carries a few numbers: disk, CPU, memory, last clean. Read-only: nothing listens on
# the port and nothing can be sent back to the Mac. No user, file or app names are sent.
#
# Usage:
#   announce-status.sh            keep announcing (re-checks every 60 s); SIGTERM stops
#   announce-status.sh --print    print the TXT record once and exit (for testing)
#
# Environment (set by Mac Tidy's launch agent):
#   MACTIDY_VERSION   version string to announce
#   MACTIDY_SUPPORT   Mac Tidy's support folder (default: ~/Library/Application Support/MacTidy)

export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
SERVICE="_mactidy._tcp"
PORT=47391                       # Bonjour needs a port number; nothing listens on it
INTERVAL=60                      # seconds between checks
REFRESH=300                      # re-announce at least this often so "updated" stays fresh
SUPPORT="${MACTIDY_SUPPORT:-$HOME/Library/Application Support/MacTidy}"
HERE="$(cd "$(dirname "$0")" && pwd)"
VERSION="${MACTIDY_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$HERE/../Info.plist" 2>/dev/null)}"

# Reads one field from last_run.json ({"date":"…","freed_kb":N}), which Mac Tidy writes.
# (plutil can't read JSON, so this is a plain text match on Mac Tidy's own fixed format.)
json_field(){ sed -nE "s/.*\"$1\":\"?([^\",}]*)\"?.*/\1/p" "$2" 2>/dev/null | head -1; }

# Prints one key=value per line.
status_txt(){
  local total free ncpu cpu memtotal pagesize active wired compressed used level pressure last="" freed=""
  read -r total free < <(df -k /System/Volumes/Data | awk 'NR==2{print $2, $4}')
  ncpu=$(sysctl -n hw.ncpu)
  cpu=$(ps -A -o %cpu= | awk -v n="$ncpu" '{gsub(",",".",$1); s+=$1} END{v=s/n; if(v>100)v=100; printf "%d", v}')
  memtotal=$(( $(sysctl -n hw.memsize) / 1048576 ))
  pagesize=$(vm_stat | awk '/page size of/{print $8}')
  active=$(vm_stat | awk '/Pages active/{gsub("\\.","",$3); print $3}')
  wired=$(vm_stat | awk '/Pages wired down/{gsub("\\.","",$4); print $4}')
  compressed=$(vm_stat | awk '/occupied by compressor/{gsub("\\.","",$5); print $5}')
  used=$(( (active + wired + compressed) * pagesize / 1048576 ))
  level=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)
  case "$level" in 4) pressure=critical ;; 2) pressure=warn ;; *) pressure=normal ;; esac
  if [ -f "$SUPPORT/last_run.json" ]; then
    last=$(json_field date "$SUPPORT/last_run.json")
    freed=$(json_field freed_kb "$SUPPORT/last_run.json")
  elif [ -f "$SUPPORT/last_run" ]; then
    # Older Mac Tidy writes display text like "Nov 30 · freed 1.0 GB".
    last=$(stat -f '%Sm' -t '%Y-%m-%dT%H:%M:%S%z' "$SUPPORT/last_run" 2>/dev/null)
    freed=$(sed -nE 's/.*freed ([0-9.]+) (GB|MB|KB).*/\1 \2/p' "$SUPPORT/last_run" 2>/dev/null |
      awk '{m=($2=="GB")?1048576:($2=="MB")?1024:1; printf "%d", $1*m}')
  fi
  case "$freed" in *[!0-9]*) freed="" ;; esac
  printf '%s\n' "v=1" "ver=${VERSION:-?}" "disk_free_kb=$free" "disk_total_kb=$total" "cpu=$cpu" \
    "mem_used_mb=$used" "mem_total_mb=$memtotal" "mem_pressure=$pressure" \
    "last_clean=$last" "last_freed_kb=$freed" "updated=$(date +%Y-%m-%dT%H:%M:%S%z)"
}

# A coarse version of the numbers, so tiny changes don't cause constant re-announcing.
signature(){
  awk -F= '
    $1=="disk_free_kb"{printf "d%d ", $2/1048576}       # whole GB
    $1=="cpu"{printf "c%d ", $2/10}                     # 10% steps
    $1=="mem_used_mb"{printf "m%d ", $2/512}            # 512 MB steps
    $1=="mem_pressure"||$1=="last_clean"{printf "%s ", $2}'
}

if [ "${1:-}" = "--print" ]; then status_txt; exit 0; fi

NAME="$(scutil --get ComputerName 2>/dev/null || hostname -s)"
pid=""; last_sig=""; last_time=0
stop(){ [ -n "$pid" ] && kill "$pid" 2>/dev/null; exit 0; }
trap stop INT TERM EXIT

while :; do
  txt="$(status_txt)"
  sig="$(printf '%s\n' "$txt" | signature)"
  now=$(date +%s)
  if [ "$sig" != "$last_sig" ] || [ $((now - last_time)) -ge $REFRESH ] || ! kill -0 "$pid" 2>/dev/null; then
    [ -n "$pid" ] && kill "$pid" 2>/dev/null
    # one TXT entry per line, none contain spaces
    dns-sd -R "$NAME" "$SERVICE" local "$PORT" $(printf '%s\n' "$txt") >/dev/null 2>&1 &
    pid=$!
    last_sig="$sig"; last_time=$now
  fi
  # Sleep in the background and wait, so SIGTERM runs stop() right away.
  sleep "$INTERVAL" & wait $!
done
