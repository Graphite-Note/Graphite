#!/bin/bash
# Makes the `graphite` command that Homebrew installs: builds a pushed commit in release, signs it with Developer ID, has
# Apple notarize it, zips it with its skill and licenses, and fills in the formula. With --publish it then creates the
# GitHub release and pushes the formula to Graphite-Note/homebrew-tap. Docs/Homebrew.md explains each step.
#
# Without --publish nothing public changes: the command goes to Apple's notary service, which keeps it private. --publish
# after that releases the very zip that was prepared, so what was tried is what people get.
#
# Apple's cloud keeps the Developer ID key and signs only through Xcode, which exports apps and no bare programs. So the
# command travels inside a small carrier app, and is taken out of it once Apple has signed and notarized both. A program
# cannot carry the notarization ticket (there is no place to staple it), so a Mac asks Apple for it.
#
# The version is CommandLineTool.version, apart from the app's. If the release exists but the formula was not pushed,
# --publish only updates the formula.
#
# Usage: scripts/release-command-line-homebrew.sh <build folder outside iCloud> [--commit <commit>] [--publish]
#   for example: scripts/release-command-line-homebrew.sh /tmp/graphite-command-line
set -euo pipefail

team_identifier=JDP856P5D5
command_identifier=com.graphite.command-line
application_repository=Graphite-Note/Graphite
tap_repository=Graphite-Note/homebrew-tap
# The packages linked into the command, whose licenses ask to come with it.
linked_packages=(GRDB.swift swift-cmark swift-markdown SwiftDraw Yams)

show_usage() { sed -n '2,18p' "$0"; }
stop() { echo "Stopped: $*" >&2; exit 1; }
announce() { printf '\n==> %s\n' "$*"; }

if [ $# -lt 1 ] || [ "${1#-}" != "$1" ]; then show_usage; exit 2; fi
mkdir -p "$1"
build_folder=$(cd "$1" && pwd -P)
shift
commit_name=origin/main
publish=no
while [ $# -gt 0 ]; do
  case "$1" in
    --commit) [ $# -ge 2 ] || { show_usage; exit 2; }; commit_name=$2; shift ;;
    --publish) publish=yes ;;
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
version=$(git -C "$repository_root" show "$commit:Sources/GraphiteCommandLine/CommandLineTool.swift" | sed -n 's/.*static let version = "\([0-9.]*\)".*/\1/p')
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || stop "CommandLineTool.swift names no version (found: $version)"
tag="graphite-cli-$version"
archive_name="$tag.zip"
release_folder="$build_folder/$version-${commit:0:8}"
prepared_zip="$release_folder/$archive_name"
# brew style knows a formula by its Formula folder.
formula_path="$release_folder/Formula/graphite-cli.rb"
mkdir -p "$release_folder/Formula"
# Folders this run fills from nothing; each is new, so no earlier run's files have to be removed.
run_folder=$(mktemp -d "$release_folder/run-$(date +%Y%m%d.%H%M%S)-XXXX")

# Fills in the formula's version and checksum from the template this commit carries.
write_formula() {
  git -C "$repository_root" show "$commit:Homebrew/Formula/graphite-cli.rb" \
    | sed -e "s/graphite-cli-0\.0\.0/graphite-cli-$version/g" -e "s/^  sha256 \".*\"$/  sha256 \"$1\"/" > "$formula_path"
  if ! grep -q "/$tag/$archive_name\"$" "$formula_path" || ! grep -q "^  sha256 \"$1\"$" "$formula_path"; then
    stop "the formula template has no url or sha256 line to fill in"
  fi
  if command -v brew > /dev/null; then brew style "$formula_path"; fi
}

# People get the update once the formula is in the tap, so this comes last, with the checksum of the file GitHub serves.
# Its argument, when given, is the checksum of the file that was uploaded.
publish_formula() {
  local published_folder="$run_folder/published" tap_folder="$run_folder/homebrew-tap" published_checksum
  mkdir -p "$published_folder"
  gh release download "$tag" --repo "$application_repository" --pattern "$archive_name" --dir "$published_folder"
  published_checksum=$(shasum -a 256 "$published_folder/$archive_name" | cut -d ' ' -f 1)
  if [ $# -eq 1 ] && [ "$published_checksum" != "$1" ]; then
    stop "GitHub serves a file with another checksum ($published_checksum, not $1); the formula was not pushed"
  fi
  write_formula "$published_checksum"
  gh repo clone "$tap_repository" "$tap_folder" -- --quiet
  mkdir -p "$tap_folder/Formula"
  cp "$formula_path" "$tap_folder/Formula/graphite-cli.rb"
  git -C "$repository_root" show "$commit:Homebrew/README.md" > "$tap_folder/README.md"
  git -C "$tap_folder" add Formula/graphite-cli.rb README.md
  if git -C "$tap_folder" diff --cached --quiet; then
    echo "The tap already has graphite-cli $version."
  else
    git -C "$tap_folder" commit --quiet -m "graphite-cli $version"
    git -C "$tap_folder" push --quiet origin HEAD
    echo "Pushed graphite-cli $version to $tap_repository."
  fi
}

gh auth status > /dev/null 2>&1 || stop "gh is not signed in to GitHub (gh auth login)"
if gh release view "$tag" --repo "$application_repository" > /dev/null 2>&1; then
  [ "$publish" = yes ] || stop "$tag is already released; raise CommandLineTool.version for a new release"
  released_commit=$(gh api "repos/$application_repository/commits/$tag" --jq .sha)
  [ "$released_commit" = "$commit" ] || stop "$tag was released from ${released_commit:0:8}, not ${commit:0:8}; raise CommandLineTool.version, or pass --commit $released_commit to push that release's formula again"
  announce "$tag is already released; updating the formula only"
  publish_formula
  exit 0
fi

# Builds, signs and notarizes the command, and leaves the finished zip at prepared_zip.
prepare() {
  local source_folder="$run_folder/source" carrier="$run_folder/Carrier.xcarchive/Products/Applications/GraphiteCommandLine.app"
  local built_command command_path signature development_identity notarization_log notarization_deadline package_folder package

  announce "Building graphite $version from ${commit:0:8}"
  mkdir -p "$source_folder"
  git -C "$repository_root" archive "$commit" | tar -x -C "$source_folder"
  local build_arguments=(--package-path "$source_folder" --scratch-path "$release_folder/swiftpm-build" -c release --product graphite)
  swift build "${build_arguments[@]}"
  built_command="$(swift build "${build_arguments[@]}" --show-bin-path)/graphite"
  [ "$(lipo -archs "$built_command")" = arm64 ] || stop "the command is not built for Apple silicon alone, as the formula says"

  announce "Signing with Developer ID and notarizing (Apple usually answers within minutes)"
  mkdir -p "$carrier/Contents/MacOS" "$carrier/Contents/Helpers"
  cp "$built_command" "$carrier/Contents/Helpers/graphite"
  # Debugging symbols are of no use without the build folder and make a third of the file.
  strip -x "$carrier/Contents/Helpers/graphite"
  # The carrier's own program is never run and never leaves the carrier.
  cp "$carrier/Contents/Helpers/graphite" "$carrier/Contents/MacOS/GraphiteCommandLine"
  plutil -create xml1 "$carrier/Contents/Info.plist"
  local property
  for property in CFBundleIdentifier="$command_identifier.carrier" CFBundleName=GraphiteCommandLine CFBundleExecutable=GraphiteCommandLine \
    CFBundlePackageType=APPL CFBundleShortVersionString="$version" CFBundleVersion="$(date +%Y%m%d.%H%M%S)" LSMinimumSystemVersion=26.0; do
    plutil -insert "${property%%=*}" -string "${property#*=}" "$carrier/Contents/Info.plist"
  done
  plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$carrier/Contents/Info.plist"
  # The export replaces these signatures and keeps their identifier and hardened runtime.
  development_identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"$/\1/p' | head -1)
  [ -n "$development_identity" ] || stop "the keychain has no Apple Development certificate; Xcode makes one under Settings, Accounts"
  codesign --force --sign "$development_identity" --options runtime --identifier "$command_identifier" "$carrier/Contents/Helpers/graphite"
  codesign --force --sign "$development_identity" --options runtime "$carrier"
  local archive_information="$run_folder/Carrier.xcarchive/Info.plist"
  plutil -create xml1 "$archive_information"
  plutil -insert ArchiveVersion -integer 2 "$archive_information"
  plutil -insert CreationDate -date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$archive_information"
  plutil -insert Name -string "Graphite command $version" "$archive_information"
  plutil -insert SchemeName -string GraphiteCommandLine "$archive_information"
  plutil -insert ApplicationProperties -json "{\"ApplicationPath\": \"Applications/GraphiteCommandLine.app\", \"Architectures\": [\"arm64\"],
    \"CFBundleIdentifier\": \"$command_identifier.carrier\", \"CFBundleShortVersionString\": \"$version\",
    \"CFBundleVersion\": \"$(plutil -extract CFBundleVersion raw "$carrier/Contents/Info.plist")\", \"Team\": \"$team_identifier\"}" "$archive_information"

  xcodebuild -exportArchive -archivePath "$run_folder/Carrier.xcarchive" -exportPath "$run_folder/upload" \
    -exportOptionsPlist "$repository_root/App/ExportOptions-DeveloperID.plist" -allowProvisioningUpdates
  # Xcode gives the carrier back once Apple has accepted it. Until then it says that the archive is processing.
  notarization_log="$run_folder/notarization.log"
  notarization_deadline=$((SECONDS + 1800))
  until xcodebuild -exportNotarizedApp -archivePath "$run_folder/Carrier.xcarchive" -exportPath "$run_folder/notarized" > "$notarization_log" 2>&1; do
    grep -q "is processing" "$notarization_log" || { cat "$notarization_log" >&2; stop "Apple did not notarize the command; see $notarization_log and Xcode's Organizer"; }
    [ "$SECONDS" -lt "$notarization_deadline" ] || stop "Apple has not answered within 30 minutes; run the same command again"
    sleep 15
  done

  announce "Packing the command"
  package_folder="$run_folder/package"
  package="$package_folder/$tag"
  mkdir -p "$package/licenses"
  command_path="$package/graphite"
  cp "$run_folder/notarized/GraphiteCommandLine.app/Contents/Helpers/graphite" "$command_path"
  cp "$source_folder/LICENSE" "$source_folder/NOTICE" "$package/"
  cp -R "$source_folder/AgentSkills/graphite-vault" "$package/graphite-vault"
  local linked_package license_file
  for linked_package in "${linked_packages[@]}"; do
    license_file=$(find "$release_folder/swiftpm-build/checkouts/$linked_package" -maxdepth 1 \( -iname 'LICENSE*' -o -iname 'COPYING*' \) | head -1)
    [ -n "$license_file" ] || stop "no license found for $linked_package"
    cp "$license_file" "$package/licenses/$linked_package.txt"
  done

  announce "Checking the signed command"
  signature=$(codesign --display --verbose=4 "$command_path" 2>&1)
  grep -q "^Identifier=$command_identifier$" <<< "$signature" || stop "the command's identifier is not $command_identifier"
  grep -q "flags=.*runtime" <<< "$signature" || stop "the command is not signed with the hardened runtime"
  grep -q "^Authority=Developer ID Application: .*($team_identifier)$" <<< "$signature" || stop "the command is not signed with Developer ID"
  grep -q "^Timestamp=" <<< "$signature" || stop "the signature has no secure timestamp"
  codesign --verify --strict --check-notarization -R=notarized --verbose=2 "$command_path" || stop "Apple does not know the command as notarized"
  [ "$("$command_path" version)" = "$version" ] || stop "the command does not say that it is $version"

  ditto -c -k --norsrc --keepParent "$package" "$run_folder/$archive_name"
  mv "$run_folder/$archive_name" "$prepared_zip"
}

if [ -f "$prepared_zip" ]; then
  announce "Using the zip prepared earlier from ${commit:0:8}"
else
  prepare
fi
checksum=$(shasum -a 256 "$prepared_zip" | cut -d ' ' -f 1)
write_formula "$checksum"
echo "Zip:      $prepared_zip"
echo "Checksum: $checksum"
echo "Formula:  $formula_path"

if [ "$publish" = no ]; then
  announce "Nothing was published"
  echo "--publish would create the release $tag of $application_repository at ${commit:0:8} with $archive_name,"
  echo "then push the formula above to $tap_repository."
  exit 0
fi

release_notes_path="$run_folder/release-notes.md"
cat > "$release_notes_path" <<NOTES
The \`graphite\` command $version checks and changes Obsidian and Graphite vaults from Terminal, scripts and AI agents. It is for Macs with Apple silicon and macOS 26 or later, signed with Developer ID and notarized by Apple, and works without the app.

\`\`\`bash
brew install graphite-note/tap/graphite-cli
\`\`\`

[How to use it](https://github.com/$application_repository/blob/$commit/Docs/Agent-CLI.md). SHA-256 of the zip: \`$checksum\`.
NOTES
announce "Publishing the release $tag"
# Not the repository's latest release: that is the app's, and its cask finds new versions by it.
gh release create "$tag" "$prepared_zip" --repo "$application_repository" --target "$commit" \
  --title "graphite command $version" --notes-file "$release_notes_path" --latest=false
publish_formula "$checksum"
announce "Done: brew install graphite-note/tap/graphite-cli installs the graphite command $version"
