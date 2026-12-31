#!/bin/zsh
# File: record-guide-videos-mac.sh
# Layer: Scripts
# Description: Records the Graphite Guide's short videos (Docs/Guide-videos-todo.md) on the Mac, without the Screen Recording
#              permission and without a window on the screen: GuideVideosMacHostedTests plays each scene of Guide/Videos in a test
#              copy of the app with a bundle identifier of its own and writes the pictures its window draws, and
#              scripts/guide-videos.py makes the clip from them, with the scene's words and the pointer.
# Authors: Bahey Shalash
# Version: 0.1
# Date: 31/12/2026
#
# The Mac can be used meanwhile: scripts/unseen-windows-for-one-app.m keeps the copy's windows out of sight and silent. Its
# display has to be on, or the window's animations stop. Look at the contact sheets (<work folder>/<topic>-mac-frames.jpg)
# before anything is published. Each recording is a folder of its own in the work folder, which can be deleted afterwards.
#
# Usage:
#   scripts/record-guide-videos-mac.sh <derived data folder> <work folder> <videos folder> [topic…]
# <videos folder> is a checkout of the videos' repository. Without topics, every scene with steps for the Mac is recorded.
# GUIDE_VIDEOS_COMMIT names the commit recorded, when the folder is no Git checkout. GUIDE_VIDEOS_BUILT=1 uses the build of
# before in the derived data folder.

set -e
if [[ $# -lt 3 ]]; then sed -n '2,21p' "$0"; exit 2; fi
derived="${1:A}"; work="${2:A}"; site="${3:A}"
shift 3
repository="${0:A:h:h}"
topics=("$@")
if (( ! ${#topics} )); then topics=($(python3 -I -c 'import json, pathlib, sys
print("\n".join(path.stem for path in sorted(pathlib.Path(sys.argv[1]).glob("*.json")) if "mac" in json.loads(path.read_text())))' "$repository/Guide/Videos")); fi
commit="${GUIDE_VIDEOS_COMMIT:-$(git -C "$repository" rev-parse HEAD)}"
mkdir -p "$work" "$site"
pictures="$(mktemp -d "$work/pictures.XXXXXX")"
cd "$repository"

settings=(-project Graphite.xcodeproj -scheme Graphite -destination "platform=macOS,arch=arm64" -derivedDataPath "$derived"
  -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER=com.graphite.study.guidevideos ARCHS=arm64)
if [[ -z "$GUIDE_VIDEOS_BUILT" ]]; then
  xcodebuild build-for-testing "${settings[@]}" > "$work/build.log" 2>&1 || { grep "error:" "$work/build.log" | sort -u >&2; exit 1; }
fi
clang -dynamiclib -fobjc-arc -framework AppKit -o "$work/unseen-windows.dylib" scripts/unseen-windows-for-one-app.m
export TEST_RUNNER_DYLD_INSERT_LIBRARIES="$work/unseen-windows.dylib:$(xcode-select -p)/Platforms/MacOSX.platform/Developer/usr/lib/libXCTestBundleInject.dylib"
export TEST_RUNNER_GRAPHITE_GUIDE_VIDEOS_MAC="$pictures"

failed=()
for topic in "${topics[@]}"; do
  # A home folder of its own, new for each scene: Documents, settings and caches stay in the work folder.
  export TEST_RUNNER_CFFIXED_USER_HOME="$pictures/$topic-home"
  mkdir -p "$TEST_RUNNER_CFFIXED_USER_HOME/Documents" "$TEST_RUNNER_CFFIXED_USER_HOME/Library"
  if ! TEST_RUNNER_GRAPHITE_GUIDE_VIDEO_SCENE="$topic" xcodebuild test-without-building "${settings[@]}" \
      -only-testing:GraphiteIntegrationTests/GuideVideosMacHostedTests/testPlayASceneOfTheGuidesVideosAndWriteItsPictures > "$work/$topic.log" 2>&1; then
    grep -E ": error: |hung" "$work/$topic.log" | head -5 >&2
    print -u2 "$topic: the scene did not play to its end, no clip made"
    failed+=("$topic")
    continue
  fi
  grep "GRAPHITE-GUIDE-VIDEO" "$work/$topic.log"
  # The pictures as they are, each for as long as it was seen.
  ffmpeg -loglevel error -y -f concat -safe 0 -i "$pictures/$topic/frames.txt" -c copy "$pictures/$topic.mov"
  python3 scripts/guide-videos.py make-clip --site "$site" --topic "$topic" --device mac --recording "$pictures/$topic.mov" \
    --commit "$commit" --times "$pictures/$topic/times.json" --contact-sheet "$work/$topic-mac-frames.jpg"
done
(( ! ${#failed} )) || { print -u2 "Not recorded: ${failed[*]}"; exit 1; }
