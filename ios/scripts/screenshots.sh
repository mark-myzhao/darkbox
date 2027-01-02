#!/bin/bash
# Takes one screenshot per scene on a booted simulator.
# Usage: screenshots.sh <simulator id> <Darkbox.app> <output folder>
set -euo pipefail
device="$1"; app="$2"; out="$3"; id=io.github.mark-myzhao.darkbox
fixtures="$(cd "$(dirname "$0")/../DarkboxTests/Fixtures" && pwd)"
scenes="${SCENES-start load shoot continue ready developed viewing viewed circled choosing bin large film reversal rolls negative developing border export settings}"
dark="${DARK-start film shoot load viewing}"
mkdir -p "$out"

shoot() { # file name, scene, appearance
  xcrun simctl ui "$device" appearance "$3"
  xcrun simctl uninstall "$device" "$id" || true
  xcrun simctl install "$device" "$app"
  xcrun simctl launch "$device" "$id" -scene "$2" -fixtures "$fixtures" >/dev/null
  sleep 8
  xcrun simctl io "$device" screenshot --type=jpeg "$out/$1.jpg" >/dev/null 2>&1
}
for s in $scenes; do shoot "$s" "$s" light; done
for s in $dark; do shoot "$s-dark" "$s" dark; done
