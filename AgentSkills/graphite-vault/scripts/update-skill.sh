#!/bin/sh
#
# File: update-skill.sh
# ---------------------
# Layer: Agent integration
# Description: Brings the `graphite` command and this copy of the skill up to date with Homebrew, at most once in 30
#              days. A copy that is newer than the package's is kept.
#
# Authors: Bahey Shalash
# Version: 0.1
# Date: 24/12/2026
#
# Usage: update-skill.sh [--now]. With --now it looks even when it looked in the last 30 days.

skill=$(dirname "$0")/..
last_check="$skill/.last-update-check"

if [ "$1" != --now ] && [ -n "$(find "$last_check" -mtime -30 2> /dev/null)" ]; then
  exit 0
fi

if ! command -v brew > /dev/null 2>&1 || ! [ -d "$(brew --prefix)/opt/graphite-cli" ]; then
  echo "graphite was not installed with Homebrew, so it was not updated. The latest version: https://github.com/Graphite-Note/Graphite/releases"
  touch "$last_check"
  exit 0
fi

# Only Graphite's own tap is brought up to date: the rest of Homebrew is not this script's to change. Nobody can answer a
# question here, so none is asked.
update() {
  git -C "$(brew --repository graphite-note/tap)" pull --quiet --ff-only &&
    HOMEBREW_NO_ASK=1 HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew upgrade graphite-note/tap/graphite-cli
}
if ! report=$(GIT_TERMINAL_PROMPT=0 update 2>&1 < /dev/null); then
  printf '%s\n' "$report" | tail -5 >&2
  echo "graphite could not be updated. The installed version still works." >&2
  exit 1
fi

version_of() { sed -n 's/^  version: "\(.*\)"$/\1/p' "$1/SKILL.md"; }

package="$(brew --prefix)/opt/graphite-cli/share/graphite-cli/graphite-vault"
installed_version=$(version_of "$skill")
package_version=$(version_of "$package")
newest=$(printf '%s\n%s\n' "$installed_version" "$package_version" | sort -V | tail -1)

if [ -n "$package_version" ] && [ "$package_version" != "$installed_version" ] && [ "$newest" = "$package_version" ]; then
  # Each file is replaced in one step, as this script is one of them. What was there stays beside it, in case it was edited.
  (cd "$package" && find . -type f) | while IFS= read -r file; do
    cmp -s "$package/$file" "$skill/$file" && continue
    mkdir -p "$(dirname "$skill/$file")" && cp -p "$package/$file" "$skill/$file.new" || exit 1
    if [ -f "$skill/$file" ]; then cp -p "$skill/$file" "$skill/$file.old" || exit 1; fi
    mv "$skill/$file.new" "$skill/$file" || exit 1
  done || { echo "The skill could not be replaced in $skill." >&2; exit 1; }
  echo "The graphite-vault skill is now version $package_version. Read SKILL.md again; the files it replaced end in .old."
fi
touch "$last_check"
