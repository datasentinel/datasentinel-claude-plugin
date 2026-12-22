#!/usr/bin/env bash
# Replace skills/datasentinel/ with the skill of the datasentinel-skill repository.
#
# Usage: scripts/sync_skill.sh [ref]      (default: origin/main)
#   SKILL_REPO=<path>   checkout of datasentinel-skill (default: ../datasentinel-skill)
#
# git archive applies the export-ignore rules of the skill repository, so its
# internal files (internals/, CLAUDE.md, AGENTS.md) are never copied here.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
repo="${SKILL_REPO:-$root/../datasentinel-skill}"
ref="${1:-origin/main}"

git -C "$repo" fetch --quiet --tags origin
commit="$(git -C "$repo" rev-parse --verify "$ref^{commit}")"

# Extract next to the target first: a failed archive leaves the current copy untouched.
tmp="$(mktemp -d "$root/skills/.sync.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
git -C "$repo" -c core.autocrlf=false archive --format=tar "$commit" | tar -x -C "$tmp"
test -f "$tmp/SKILL.md"

rm -rf "$root/skills/datasentinel"
mkdir "$root/skills/datasentinel"
cp -R "$tmp/." "$root/skills/datasentinel/"

tag="$(git -C "$repo" tag --points-at "$commit" | tail -n 1)"
echo "datasentinel-skill ${tag:-untagged} $commit" > "$root/SKILL_SOURCE"
cat "$root/SKILL_SOURCE"
echo "Raise \"version\" in the four manifests before pushing (.claude-plugin, .cursor-plugin, .antigravity-plugin, gemini-extension.json): users receive nothing until it changes."
