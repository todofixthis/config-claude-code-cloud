#!/bin/bash
# Regenerates cloud/CLAUDE.md, bumps cloud/pointer.sh's version comment, and
# commits and pushes both to main, retrying if main moves underneath. CI only:
# it resets the checkout to origin/main, and refuses a checkout holding
# commits main lacks, such as a dispatch from a feature branch, rather than
# push them to main.
#
# Two workflows run it, from a checkout of this repo that can push to main:
# this repo's generate-claude-md.yml, with GH_TOKEN from the
# CONFIG_CLAUDE_READ_TOKEN secret (see README.md for how to create it), and
# todofixthis/config-claude's generate-and-publish-claude-md.yml, with its own
# GITHUB_TOKEN. Both call it by this path, with no arguments and GH_TOKEN set.
# config-claude's workflow runs only when CLAUDE.shared.md changes, so a
# broken call there can go unnoticed for weeks. To rename this script or
# change its call: add the new form alongside the old, switch config-claude's
# workflow and dispatch it, then remove the old form. Search both repos for
# the old path: docs and this repo's workflow `paths:` name it too.

set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${GITHUB_ACTIONS:-}" != "true" ]; then
    echo "❌ CI only: this resets the checkout to origin/main. Run cloud/generate-claude-md.sh to preview."
    exit 1
fi

git fetch origin main
if ! git merge-base --is-ancestor HEAD origin/main; then
    echo "❌ checkout holds commits main lacks; run this workflow from main"
    exit 1
fi
git reset --hard origin/main

git config user.name "config-claude-md-bot[bot]"
git config user.email "config-claude-md-bot[bot]@users.noreply.github.com"

for attempt in 1 2 3 4 5; do
    # Pin the last commit on config-claude's main that changed
    # CLAUDE.shared.md, so the commit message names the edit fetched rather
    # than a later bot commit.
    CONFIG_CLAUDE_REF="$(gh api "repos/todofixthis/config-claude/commits?sha=main&path=CLAUDE.shared.md&per_page=1" --jq '.[0].sha')"
    export CONFIG_CLAUDE_REF
    bash cloud/generate-claude-md.sh
    git add cloud/CLAUDE.md
    if git diff --cached --quiet; then
        echo "⏭️ no changes to cloud/CLAUDE.md"
        exit 0
    fi
    # Keep the "# Bootstrap version:" prefix in cloud/pointer.sh in step with this.
    version="$(date -u +%Y-%m-%d)-$(git rev-parse --short HEAD)"
    sed -i "s/^# Bootstrap version: .*/# Bootstrap version: ${version}/" cloud/pointer.sh
    git add cloud/pointer.sh
    git commit -m "Regenerate cloud/CLAUDE.md from config-claude@${CONFIG_CLAUDE_REF}"
    if git push origin HEAD:main; then
        echo "✅ pushed regenerated cloud/CLAUDE.md"
        exit 0
    fi
    echo "⚠️ push rejected (attempt ${attempt}/5) — re-syncing with origin/main and retrying"
    git fetch origin main
    git reset --hard origin/main
    sleep 2
done
echo "❌ giving up after 5 attempts"
exit 1
