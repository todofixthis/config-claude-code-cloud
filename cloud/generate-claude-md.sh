#!/bin/bash
# Regenerates cloud/CLAUDE.md from cloud/CLAUDE.cloud-only.md
# (todofixthis/config-claude-code-cloud) and CLAUDE.shared.md, fetched live
# from todofixthis/config-claude (private — never mirrored into
# todofixthis/config-claude-code-cloud) via the GitHub Contents API, at
# CONFIG_CLAUDE_REF (default: main). Locally this uses your own
# `gh auth login`. In CI, cloud/publish-claude-md.sh runs it; see that file
# for which workflows call it and the token each one uses. Change the output
# here only: nothing else builds it.

set -euo pipefail
cd "$(dirname "$0")"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

{
    echo "<!-- GENERATED FILE — do not edit directly. Edit cloud/CLAUDE.cloud-only.md in todofixthis/config-claude-code-cloud, or CLAUDE.shared.md in todofixthis/config-claude, then merge a pull request: a workflow regenerates this file. Running cloud/generate-claude-md.sh writes a preview here; revert it before committing. -->"
    echo
    cat CLAUDE.cloud-only.md
    echo
    gh api "repos/todofixthis/config-claude/contents/CLAUDE.shared.md?ref=${CONFIG_CLAUDE_REF:-main}" --jq '.content' | base64 -d
} > "$tmp"

mv "$tmp" CLAUDE.md
echo "cloud/CLAUDE.md regenerated"
