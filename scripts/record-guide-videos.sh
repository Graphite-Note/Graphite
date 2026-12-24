#!/bin/zsh
# File: record-guide-videos.sh
# Layer: Scripts
# Description: Records the Graphite Guide's short videos (Docs/Guide-videos-todo.md) in an iPad or iPhone simulator:
#              GuideVideosHostedTests plays each scene of Guide/Videos in Graphite's window on the guide vault while the
#              simulator's screen is recorded, and scripts/guide-videos.py makes the clip with the scene's words, its poster, its page and its
#              contact sheet, and keeps the clip of before when nothing in it changed. No clip has a sound track.
# Authors: Bahey Shalash
# Version: 0.2
# Date: 23/12/2026
#
# The simulator must be one of your own. The hosted tests are built into the derived data folder given, which takes a while
# the first time and is quick when the build of before is still there. The test runs through run-hosted-suite-silently.sh, which stops it if the simulator's audio output opens.
# Look at the contact sheets (<work folder>/<topic>-<device>-frames.jpg) before anything is published.
#
# Usage:
#   scripts/record-guide-videos.sh <simulator UDID> <derived data folder> <work folder> <videos folder> [topic…]
# <videos folder> is a checkout of the videos' repository. Without topics, every scene of Guide/Videos is recorded.
# GUIDE_VIDEOS_COMMIT names the commit recorded, when the folder is no Git checkout.

set -e
setopt null_glob
device="$1"; derived="${2:A}"; work="${3:A}"; site="${4:A}"
if [[ $# -lt 4 ]]; then sed -n '2,20p' "$0"; exit 2; fi
shift 4
repository="${0:A:h:h}"
topics=("$@")
if (( ! ${#topics} )); then topics=("$repository"/Guide/Videos/*.json(:t:r)); fi
commit="${GUIDE_VIDEOS_COMMIT:-$(git -C "$repository" rev-parse HEAD)}"
mkdir -p "$work" "$site"
marks="$work/marks.txt"
rm -f "$work"/*.mov "$work"/*.log "$work"/*.pid "$marks" "$marks".*

xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl spawn "$device" defaults write com.apple.Preferences KeyboardClicks -bool false
# The keyboard's one-time introductions would cover the first scene that types.
for introduction in DidShowContinuousPathIntroduction DidShowGestureKeyboardIntroduction KeyboardDidShowProductivityTutorial; do
  xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences "$introduction" -bool true
  xcrun simctl spawn "$device" defaults write com.apple.Preferences "$introduction" -bool true
done
# Nothing may be recorded, whatever a scene touches.
xcrun simctl privacy "$device" revoke microphone com.graphite.study 2>/dev/null || true
xcrun simctl ui "$device" appearance light
# The same clock and battery in every clip, so a recording again differs only where the app does.
xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
family="$(xcrun simctl list devices -j | python3 -I -c 'import json, sys
devices = [device for runtime in json.load(sys.stdin)["devices"].values() for device in runtime if device["udid"] == sys.argv[1]]
print("iphone" if "iPhone" in devices[0]["deviceTypeIdentifier"] else "ipad")' "$device")"

# The test writes "<topic> begin" and "<topic> end" ("stopped" for a scene that could not go on) into the marks file and waits for an answer: each scene is recorded
# on its own, from when recordVideo says it has started to when the test says the scene is done.
touch "$marks"
(
  tail -n +1 -f "$marks" | while read -r topic phase; do
    if [[ "$phase" == begin ]]; then
      xcrun simctl io "$device" recordVideo --codec=h264 --force "$work/$topic.mov" > "$work/$topic.log" 2>&1 &
      print $! > "$work/$topic.pid"
      until grep -q "Recording started" "$work/$topic.log" 2>/dev/null; do sleep 0.05; done
      touch "$marks.begin-$topic"
    else
      kill -INT "$(cat "$work/$topic.pid")"
      while kill -0 "$(cat "$work/$topic.pid")" 2>/dev/null; do sleep 0.1; done
      rm -f "$work/$topic.pid"
      touch "$marks.$phase-$topic"
    fi
  done
) &
listener=$!

cd "$repository"
TEST_RUNNER_GRAPHITE_GUIDE_VIDEOS="$marks" TEST_RUNNER_GRAPHITE_GUIDE_VIDEO_SCENES="${(j:,:)topics}" \
  scripts/run-hosted-suite-silently.sh "$device" "$derived" -jobs 6 ARCHS=arm64 \
  -only-testing:GraphiteIntegrationTests/GuideVideosHostedTests/testPlayTheScenesOfTheGuidesVideosForTheirRecordings || test_status=$?
for child in $(pgrep -P "$listener"); do kill "$child" 2>/dev/null || true; done
kill "$listener" 2>/dev/null || true
for pid_file in "$work"/*.pid; do kill -INT "$(cat "$pid_file")" 2>/dev/null || true; done

for topic in "${topics[@]}"; do
  [[ -f "$work/$topic.mov" ]] || { print "$topic: no scene for $family"; continue; }
  [[ -f "$marks.end-$topic" ]] || { print "$topic: stopped before its end, no clip made"; continue; }
  python3 scripts/guide-videos.py make-clip --site "$site" --topic "$topic" --device "$family" --recording "$work/$topic.mov" \
    --commit "$commit" --times "$marks.times-$topic.json" --contact-sheet "$work/$topic-$family-frames.jpg"
done
if [[ -n "${test_status:-}" ]]; then echo "The test failed ($test_status)." >&2; exit "$test_status"; fi
