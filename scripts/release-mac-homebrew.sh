#!/bin/bash
# Makes the Mac app that Homebrew installs: archives a pushed commit in Release, signs it with Developer ID, has Apple
# notarize it, staples the ticket, zips it, computes the checksum and fills in the cask. With --publish it then creates
# the GitHub release and pushes the cask to Graphite-Note/homebrew-tap. Docs/Homebrew.md explains each step.
#
# The app is the one the App Store gets: same source, version, features and sandbox; only the signature differs. The
# source is exported from the commit (origin/main unless --commit names another), so uncommitted edits never ship.
#
# Without --publish nothing public changes: the app goes to Apple's notary service, which keeps it private.
# --dry-run sends nothing anywhere. It also works before the Developer ID certificate exists; its zip is then signed for
# development, opens on this Mac only and must not be given to anyone.
#
# Needed once (Docs/Homebrew.md): a "Developer ID Application" certificate of team JDP856P5D5 in the keychain, and
# notary credentials saved in the keychain as the profile "graphite-notary" (GRAPHITE_NOTARY_PROFILE names another).
#
# A second run with the same folder and commit reuses the archive. If the release exists but the cask was not pushed,
# --publish only updates the cask.
#
# --allow-size-growth is the exception accepted for the first Homebrew release only (Docs/Homebrew-todo.md, Decisions): it
# passes over scripts/app-size-budget.json up to first_release_megabytes, and is refused once a release has the app's zip.
#
# Usage: scripts/release-mac-homebrew.sh <build folder outside iCloud> [--commit <commit>] [--dry-run | --publish] [--allow-size-growth]
#   for example: scripts/release-mac-homebrew.sh /tmp/graphite-homebrew --dry-run
set -euo pipefail

team_identifier=JDP856P5D5
bundle_identifier=com.graphite.study
application_repository=Graphite-Note/Graphite
tap_repository=Graphite-Note/homebrew-tap
# The accepted 87.9 MB and the 1 % scripts/app-size-budget.py tolerates.
first_release_megabytes=88.8
notary_profile=${GRAPHITE_NOTARY_PROFILE:-graphite-notary}

show_usage() { sed -n '2,23p' "$0"; }
stop() { echo "Stopped: $*" >&2; exit 1; }
announce() { printf '\n==> %s\n' "$*"; }

if [ $# -lt 1 ] || [ "${1#-}" != "$1" ]; then show_usage; exit 2; fi
mkdir -p "$1"
build_folder=$(cd "$1" && pwd -P)
shift
commit_name=origin/main
mode=prepare
allow_size_growth=no
while [ $# -gt 0 ]; do
  case "$1" in
    --commit) [ $# -ge 2 ] || { show_usage; exit 2; }; commit_name=$2; shift ;;
    --dry-run) [ "$mode" = prepare ] || stop "--dry-run and --publish exclude each other"; mode=dry-run ;;
    --publish) [ "$mode" = prepare ] || stop "--dry-run and --publish exclude each other"; mode=publish ;;
    --allow-size-growth) allow_size_growth=yes ;;
    *) echo "Unknown option $1" >&2; show_usage; exit 2 ;;
  esac
  shift
done
case "$build_folder/" in
  "$HOME/Desktop/"*|"$HOME/Documents/"*|"$HOME/Library/Mobile Documents/"*) stop "$build_folder may be in iCloud, where codesign fails; name a folder outside it" ;;
esac

repository_root=$(cd "$(dirname "$0")/.." && pwd)
git -C "$repository_root" fetch --quiet origin main
commit=$(git -C "$repository_root" rev-parse --verify "$commit_name^{commit}")
git -C "$repository_root" merge-base --is-ancestor "$commit" origin/main || stop "$commit_name is not on origin/main; a release is made from pushed code only"
version=$(git -C "$repository_root" show "$commit:Graphite.xcodeproj/project.pbxproj" | sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' | sort -u)
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || stop "the project does not name exactly one MARKETING_VERSION (found: $version)"
tag="v$version"
release_folder="$build_folder/$version-${commit:0:8}"
archive_name="Graphite-$version.zip"
# brew style knows a cask by its Casks folder.
cask_path="$release_folder/Casks/graphite.rb"
mkdir -p "$release_folder/Casks"
# Folders this run fills from nothing; each is new, so no earlier run's files have to be removed.
run_folder=$(mktemp -d "$release_folder/run-$(date +%Y%m%d.%H%M%S)-XXXX")

# Holds an archive or an app to the size budget, or to the first release's exception when that was asked for.
check_app_size() {
  local report megabytes
  if report=$(python3 "$repository_root/scripts/app-size-budget.py" "$1"); then echo "$report"; return; fi
  echo "$report"
  [ "$allow_size_growth" = yes ] || stop "the app grew past scripts/app-size-budget.json (see above)"
  megabytes=$(awk '$1 == "app" { print $2; exit }' <<< "$report")
  [[ "$megabytes" =~ ^[0-9]+\.[0-9]+$ ]] || stop "the app's size could not be read from the report above"
  awk -v measured="$megabytes" -v limit="$first_release_megabytes" 'BEGIN { exit !(measured <= limit) }' \
    || stop "the app has $megabytes MB, more than the $first_release_megabytes MB accepted for the first release; that needs a new decision (Docs/Homebrew-todo.md)"
  echo "Over the size budget, within the exception for the first Homebrew release ($first_release_megabytes MB)."
}

# Fills in the cask's version and checksum from the template this commit carries.
write_cask() {
  git -C "$repository_root" show "$commit:Homebrew/Casks/graphite.rb" \
    | sed -e "s/^  version \".*\"$/  version \"$version\"/" -e "s/^  sha256 \".*\"$/  sha256 \"$1\"/" > "$cask_path"
  if ! grep -q "^  version \"$version\"$" "$cask_path" || ! grep -q "^  sha256 \"$1\"$" "$cask_path"; then
    stop "the cask template has no version or sha256 line to fill in"
  fi
  if command -v brew > /dev/null; then brew style "$cask_path"; fi
}

# People get the update once the cask is in the tap, so this comes last, with the checksum of the file GitHub serves.
# Its argument, when given, is the checksum of the file that was uploaded.
publish_cask() {
  local published_folder="$run_folder/published" tap_folder="$run_folder/homebrew-tap" published_checksum
  mkdir -p "$published_folder"
  gh release download "$tag" --repo "$application_repository" --pattern "$archive_name" --dir "$published_folder"
  published_checksum=$(shasum -a 256 "$published_folder/$archive_name" | cut -d ' ' -f 1)
  if [ $# -eq 1 ] && [ "$published_checksum" != "$1" ]; then
    stop "GitHub serves a file with another checksum ($published_checksum, not $1); the cask was not pushed"
  fi
  write_cask "$published_checksum"
  gh repo clone "$tap_repository" "$tap_folder" -- --quiet
  mkdir -p "$tap_folder/Casks"
  cp "$cask_path" "$tap_folder/Casks/graphite.rb"
  git -C "$repository_root" show "$commit:Homebrew/README.md" > "$tap_folder/README.md"
  git -C "$tap_folder" add Casks/graphite.rb README.md
  if git -C "$tap_folder" diff --cached --quiet; then
    echo "The tap already has Graphite $version."
  else
    git -C "$tap_folder" commit --quiet -m "Graphite $version"
    git -C "$tap_folder" push --quiet origin HEAD
    echo "Pushed Graphite $version to $tap_repository."
  fi
}

release_exists=no
if [ "$mode" != dry-run ]; then
  gh auth status > /dev/null 2>&1 || stop "gh is not signed in to GitHub (gh auth login)"
  if gh release view "$tag" --repo "$application_repository" > /dev/null 2>&1; then release_exists=yes; fi
fi
if [ "$mode" = publish ]; then
  gh repo view "$tap_repository" > /dev/null 2>&1 || stop "$tap_repository does not exist yet (Docs/Homebrew.md)"
fi
if [ "$release_exists" = yes ]; then
  [ "$mode" = publish ] || stop "$tag is already released; raise MARKETING_VERSION for a new release"
  released_commit=$(gh api "repos/$application_repository/commits/$tag" --jq .sha)
  [ "$released_commit" = "$commit" ] || stop "$tag was released from ${released_commit:0:8}, not ${commit:0:8}; raise MARKETING_VERSION, or pass --commit $released_commit to push that release's cask again"
  announce "$tag is already released; updating the cask only"
  publish_cask
  exit 0
fi

if [ "$allow_size_growth" = yes ]; then
  earlier_releases=$(gh api "repos/$application_repository/releases" --paginate \
    --jq '.[] | select(any(.assets[]; .name | test("^Graphite-[0-9.]+[.]zip$"))) | .tag_name') \
    || stop "GitHub did not say whether this is the first Homebrew release, which --allow-size-growth is limited to"
  [ -z "$earlier_releases" ] || stop "--allow-size-growth was for the first Homebrew release only, and there is one already: $(echo $earlier_releases)"
fi

announce "Checking the certificate and the notary credentials"
has_certificate=no
installed_identities=$(security find-identity -v -p codesigning)
if grep -q "\"Developer ID Application: .*($team_identifier)\"" <<< "$installed_identities"; then has_certificate=yes; fi
if [ "$has_certificate" = yes ]; then
  echo "Developer ID Application certificate: found"
elif [ "$mode" = dry-run ]; then
  echo "Developer ID Application certificate: missing; this dry run keeps the development signature"
else
  stop "no Developer ID Application certificate of team $team_identifier in the keychain (Docs/Homebrew.md)"
fi
if [ "$mode" != dry-run ]; then
  xcrun notarytool history --keychain-profile "$notary_profile" > /dev/null || stop "the notary profile \"$notary_profile\" does not work (Docs/Homebrew.md)"
  echo "Notary credentials: working"
fi

announce "Archiving Graphite $version from ${commit:0:8}"
archive_record="$release_folder/archive-path"
if [ -f "$archive_record" ] && [ -d "$(cat "$archive_record")" ]; then
  echo "Reusing the archive of an earlier run."
else
  mkdir -p "$run_folder/source" "$run_folder/build"
  git -C "$repository_root" archive "$commit" | tar -x -C "$run_folder/source"
  "$run_folder/source/scripts/archive-for-testflight.sh" "$run_folder/build" --macos --archive-only
  ls -d "$run_folder/build/"Graphite-macOS-*.xcarchive > "$archive_record"
fi
archive_path=$(cat "$archive_record")

# The archive script lets --archive-only pass over the budget; a release does not.
check_app_size "$archive_path"

announce "Signing"
export_folder="$run_folder/export"
if [ "$has_certificate" = yes ]; then
  xcodebuild -exportArchive -archivePath "$archive_path" -exportPath "$export_folder" \
    -exportOptionsPlist "$repository_root/App/ExportOptions-DeveloperID.plist" -allowProvisioningUpdates
else
  mkdir -p "$export_folder"
  ditto "$archive_path/Products/Applications/Graphite.app" "$export_folder/Graphite.app"
fi
application_path="$export_folder/Graphite.app"

announce "Checking the signed app"
check_app_size "$application_path"
codesign --verify --deep --strict --verbose=1 "$application_path"
signature=$(codesign --display --verbose=4 "$application_path" 2>&1)
entitlements_path="$run_folder/entitlements.plist"
codesign --display --entitlements - --xml "$application_path" 2> /dev/null > "$entitlements_path"
read_entitlement() { /usr/libexec/PlistBuddy -c "Print :$1" "$entitlements_path" 2> /dev/null || true; }
read_information() { /usr/libexec/PlistBuddy -c "Print :$1" "$application_path/Contents/Info.plist"; }
[ "$(read_information CFBundleIdentifier)" = "$bundle_identifier" ] || stop "the app's bundle identifier is not $bundle_identifier"
[ "$(read_information CFBundleShortVersionString)" = "$version" ] || stop "the app's version is not $version"
grep -q "flags=.*runtime" <<< "$signature" || stop "the app is not signed with the hardened runtime"
[ "$(read_entitlement com.apple.security.app-sandbox)" = true ] || stop "the app is not sandboxed"
# Every entitlement the App Store build asks for must still be there, or a feature would be missing from this channel.
requested_entitlements=$(plutil -convert json -o - "$repository_root/App/Graphite.entitlements" | python3 -c 'import json, sys; print("\n".join(json.load(sys.stdin)))')
while read -r entitlement; do
  [ -n "$(read_entitlement "$entitlement")" ] || stop "signing dropped the entitlement $entitlement"
done <<< "$requested_entitlements"
if [ "$has_certificate" = yes ]; then
  grep -q "^Authority=Developer ID Application: .*($team_identifier)$" <<< "$signature" || stop "the app is not signed with Developer ID"
  [ "$(read_entitlement com.apple.security.get-task-allow)" != true ] || stop "the app allows debuggers (get-task-allow), which notarization refuses"
fi
echo "Bundle identifier, version, hardened runtime, sandbox and entitlements are as expected."

if [ "$mode" != dry-run ]; then
  announce "Notarizing (Apple usually answers within minutes)"
  submission_path="$run_folder/notarization-upload.zip"
  result_path="$run_folder/notarization-result.json"
  log_path="$run_folder/notarization-log.json"
  ditto -c -k --keepParent "$application_path" "$submission_path"
  # Its exit status says too little: the answer is read from the result, and the log says why when it is a refusal.
  xcrun notarytool submit "$submission_path" --keychain-profile "$notary_profile" --wait --output-format json > "$result_path" || true
  notarization_status=$(plutil -extract status raw -o - "$result_path" 2> /dev/null || echo "no answer")
  if submission_identifier=$(plutil -extract id raw -o - "$result_path" 2> /dev/null); then
    xcrun notarytool log "$submission_identifier" --keychain-profile "$notary_profile" "$log_path" || true
  fi
  [ "$notarization_status" = Accepted ] || stop "Apple's notary service: $notarization_status; see $result_path and $log_path"
  # A zip cannot carry the ticket, so the app itself is stapled and zipped again below.
  xcrun stapler staple "$application_path"
  xcrun stapler validate "$application_path"
  spctl --assess --type execute --verbose=2 "$application_path"
fi

announce "Zipping and filling in the cask"
zip_path="$run_folder/$archive_name"
ditto -c -k --sequesterRsrc --keepParent "$application_path" "$zip_path"
checksum=$(shasum -a 256 "$zip_path" | cut -d ' ' -f 1)
write_cask "$checksum"
echo "Zip:      $zip_path"
echo "Checksum: $checksum"
echo "Cask:     $cask_path"

release_notes_path="$run_folder/release-notes.md"
cat > "$release_notes_path" <<NOTES
Graphite $version for Macs with Apple silicon and macOS 26 or later, signed with Developer ID and notarized by Apple.

\`\`\`bash
brew install --cask graphite-note/tap/graphite
\`\`\`

What is new: [release notes](https://github.com/$application_repository/blob/$commit/Sources/GraphiteUI/Resources/ReleaseNotes.md). SHA-256 of the zip: \`$checksum\`.
NOTES

if [ "$mode" != publish ]; then
  announce "Nothing was published"
  echo "--publish would create the release $tag of $application_repository at ${commit:0:8} with $archive_name,"
  echo "then push the cask above to $tap_repository."
  if [ "$has_certificate" = no ]; then echo "This zip is signed for development: do not give it to anyone."; fi
  exit 0
fi

announce "Publishing the release $tag"
gh release create "$tag" "$zip_path" --repo "$application_repository" --target "$commit" \
  --title "Graphite $version" --notes-file "$release_notes_path" --latest
publish_cask "$checksum"
announce "Done: brew install --cask graphite-note/tap/graphite installs Graphite $version"
