#!/bin/sh
#
# File: check-edit-hook.sh
# ------------------------
# Layer: Agent integration
# Description: Claude Code hook around an edit of a vault's file: "before" notes the problems the file has, "after"
#              tells the agent the problems the edit introduced. Files that are in no vault are left alone.
#
# Authors: Bahey Shalash
# Version: 0.1
# Date: 22/12/2026
#
# Usage: check-edit-hook.sh before|after, with the hook's JSON on standard input.
# GRAPHITE_COMMAND names the command when `graphite` is not on the hook's PATH.

graphite="${GRAPHITE_COMMAND:-graphite}"
input=$(cat)
file=$(printf '%s' "$input" | /usr/bin/jq -r '.tool_input.file_path // empty') || exit 1
session=$(printf '%s' "$input" | /usr/bin/jq -r '.session_id // "session" | gsub("[^A-Za-z0-9_-]"; "_")') || exit 1

case "$file" in
  *.md | *.markdown | *.base | *.canvas) ;;
  *) exit 0 ;;
esac

if ! command -v "$graphite" > /dev/null 2>&1; then
  echo "graphite is not installed or not on the hook's PATH, so $file was not checked." >&2
  exit 1 # Shown to the person; the agent can do nothing about it.
fi

baseline="${TMPDIR:-/tmp}/graphite-baselines/$session"

case "$1" in
  before)
    # A failure never blocks the edit. Whatever caused it, as access that macOS refuses, meets "after" too, which tells the agent.
    "$graphite" check --skip-outside-vault --save-baseline "$baseline" "$file" > /dev/null || exit 1
    ;;
  after)
    report=$("$graphite" check --skip-outside-vault --baseline "$baseline" "$file" 2>&1)
    if [ $? -ne 0 ]; then
      printf '%s\n' "$report" >&2
      exit 2 # Handed to the agent.
    fi
    case "$report" in
      *": warning: "*)
        /usr/bin/jq -n --arg report "$report" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $report}}'
        ;;
    esac
    ;;
  *)
    echo "Usage: check-edit-hook.sh before|after" >&2
    exit 1
    ;;
esac
