#!/bin/bash
# Mac Tidy menu bar monitor helper: writes system numbers to a small file every
# 5 seconds. Runs as a child of the monitor and exits as soon as the monitor does.
out="$1"; mon=$PPID
n=$(sysctl -n hw.ncpu); total=$(sysctl -n hw.memsize); pg=$(sysctl -n hw.pagesize)
while kill -0 "$mon" 2>/dev/null; do
  {
    echo "cpu=$(ps -A -o %cpu= | tr , . | awk -v n="$n" '{s+=$1} END{printf "%d", s/n}')"
    echo "cores=$n"
    echo "memtotal=$total"
    echo "memused=$(vm_stat | awk -v ps="$pg" '{gsub(/\./,"")} /Pages active/{a=$3} /Pages wired down/{w=$4} /occupied by compressor/{c=$5} END{printf "%.0f", (a+w+c)*ps}')"
    echo "memfree=$(sysctl -n kern.memorystatus_level 2>/dev/null)"
    df -k /System/Volumes/Data | awk 'NR==2{printf "disktotal=%.0f\ndiskfree=%.0f\n", $2*1024, $4*1024}'
    ps -Aceo pcpu=,comm= -r | head -3 | awk '{c=$1; $1=""; sub(/^ /,""); printf "top=%s\t%s\n", $0, c}'
    echo "selfkb=$(ps -o rss= -p "$mon" | tr -d ' ')"
  } > "$out.tmp" 2>/dev/null && mv -f "$out.tmp" "$out"
  sleep 5
done
rm -f "$out" "$out.tmp"
