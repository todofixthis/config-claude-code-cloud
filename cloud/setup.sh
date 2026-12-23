#!/bin/bash
# Fetched and run by cloud/pointer.sh — see that file for how this wires
# into the environment dialog, and README.md for the full picture.
#
# Runs once as root on a fresh Ubuntu 24.04 VM, before Claude Code launches.
# Anthropic snapshots the filesystem afterwards and reuses it for future
# sessions in this environment.
#
# Everything here is best-effort: a single flaky download must never stop
# the session from starting, so each stage is wrapped and failures are
# logged rather than propagated. Nothing here is a secret — GPG signing and
# PyPI publishing were deliberately left out of cloud sessions, since cloud
# environments have no secrets store.
#
# Requires "Custom" network access with the Trusted defaults included, plus
# rekor.sigstore.dev and tuf-repo-cdn.sigstore.dev (for verifying
# arbitre's and trufflehog's signatures).

set -uo pipefail

# Stage 1's installs each run in a background subshell, whose PID the wait
# after them must list. Most are guarded by `|| log` (uv's, apt's and the
# signed tools' log per step), and bash ignores set -e in a subshell on the
# left of ||, so adding it there silently changes nothing. An install that must
# stop at its first failure instead ends every step but the last with &&, so a
# failure skips the rest and logs the warning; cleanup goes in an EXIT trap, so
# the chain stays the subshell's last command. A subshell holding several such
# chains, as apt's and the signed tools' do, wraps each in { } with its own `||
# log` instead, so no warning depends on which chain runs last.

log() { echo "[setup] $*"; }

# A stalled download would hold up stage 1's wait, and with it the session's
# start, so curl gets a connect timeout and an overall limit. The limit leaves
# room for the largest download here, cosign at about 130 MB, on a slow link;
# to give one call longer, pass --max-time on that call, since curl takes the
# last one given. As a shell function, this covers curl called by name here
# and in the stage subshells, but not curl run via xargs, env, timeout or
# bash -c, nor inside a vendor script piped to a shell: give those their own
# limits. Other network steps carry their own limit (git clone, cosign) or
# rely on their tool's timeouts (apt, uv, pip).
curl() { command curl --connect-timeout 20 --max-time 600 "$@"; }

# Prints a GitHub repo's latest release tag, or nothing. Release assets whose
# names carry the version need the tag first, and pinning one tag also stops a
# release landing between two downloads, so prefer it for any new release
# binary. GitHub redirects any name under releases/latest/download to the
# tagged release, and this platform's session proxy can deny the
# releases/latest page itself. Callers check for empty output: sed exits 0 on
# no match. If every install using this starts failing at once, suspect the
# redirect: GitHub may have stopped redirecting names it doesn't host.
latest_release_tag() {
    curl -sS -o /dev/null -w '%{redirect_url}' "https://github.com/$1/releases/latest/download/tag-probe" \
        | sed -n 's|.*/releases/download/\([^/]*\)/.*|\1|p'
}

REPO_RAW="https://raw.githubusercontent.com/todofixthis/config-claude-code-cloud/main/cloud"

## --- Stage 1: independent installs, run in parallel ---

# apt-based tools: GitHub CLI (gh) and shellcheck.
# Not pre-installed on the cloud image (unlike jq/make/unzip/gnupg, which
# already are). Any other apt package goes in this stage too: a parallel
# apt-get would race it for the dpkg lock, and this trap's cleanup. Each tool
# is its own { } || log step (see the top of the file), so neither failure
# takes out the other or goes unreported. Give a new package a step shaped
# like shellcheck's, after gh's chain: it reuses the package lists that chain
# fetched, and fetches them itself if its install fails. shellcheck
# comes from Ubuntu's archive (0.9.0 on 24.04) rather than upstream's newer
# GitHub releases, which publish no checksums to verify against. apt's
# cleanup runs on exit, whatever the outcome.
(
    set -uo pipefail
    trap 'apt-get clean; rm -rf /var/lib/apt/lists/*' EXIT
    {
        apt-get update -y &&
        apt-get install -y --no-install-recommends apt-transport-https ca-certificates gnupg &&
        curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
            | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg &&
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
            | tee /etc/apt/sources.list.d/github-cli.list > /dev/null &&
        apt-get update -y &&
        apt-get install -y --no-install-recommends gh
    } || log "warning: gh install failed, continuing"
    {
        apt-get install -y --no-install-recommends shellcheck ||
        { apt-get update -y && apt-get install -y --no-install-recommends shellcheck; }
    } || log "warning: shellcheck install failed, continuing"
) &
APT_PID=$!

# lefthook: git hooks manager, single binary from the latest release, verified
# against that release's checksum file. Steps are chained with && (see the top
# of the file).
(
    LEFTHOOK_TMP=$(mktemp -d) || exit 1
    trap 'rm -rf "${LEFTHOOK_TMP}"' EXIT
    LEFTHOOK_TAG=$(latest_release_tag evilmartians/lefthook) &&
    [ -n "${LEFTHOOK_TAG}" ] &&
    LEFTHOOK_BIN="lefthook_${LEFTHOOK_TAG#v}_Linux_$(uname -m)" &&
    LEFTHOOK_URL="https://github.com/evilmartians/lefthook/releases/download/${LEFTHOOK_TAG}" &&
    curl -sSfLo "${LEFTHOOK_TMP}/${LEFTHOOK_BIN}" "${LEFTHOOK_URL}/${LEFTHOOK_BIN}" &&
    curl -sSfLo "${LEFTHOOK_TMP}/checksums.txt" "${LEFTHOOK_URL}/lefthook_checksums.txt" &&
    # Exact-match lookup: fails on a missing entry, not only a wrong hash
    awk -v f="${LEFTHOOK_BIN}" -v d="${LEFTHOOK_TMP}" \
        '{ sub(/^\*/, "", $2) } $2 == f { print $1 "  " d "/" f; found = 1 } END { exit !found }' \
        "${LEFTHOOK_TMP}/checksums.txt" | sha256sum -c - &&
    install -m 0755 "${LEFTHOOK_TMP}/${LEFTHOOK_BIN}" /usr/local/bin/lefthook
) || log "warning: lefthook install failed, continuing" &
LEFTHOOK_PID=$!

# hadolint: Dockerfile linter, single binary from GitHub releases, verified
# against the release's checksum file. A release landing between the two
# downloads fails the check and is logged, never installed. Steps are chained
# with && (see the top of the file).
(
    HADOLINT_ARCH=$([ "$(uname -m)" = "aarch64" ] && echo "arm64" || echo "x86_64")
    HADOLINT_BIN="hadolint-linux-${HADOLINT_ARCH}"
    HADOLINT_URL="https://github.com/hadolint/hadolint/releases/latest/download"
    HADOLINT_TMP=$(mktemp -d) || exit 1
    trap 'rm -rf "${HADOLINT_TMP}"' EXIT
    curl -sSfLo "${HADOLINT_TMP}/${HADOLINT_BIN}" "${HADOLINT_URL}/${HADOLINT_BIN}" &&
    curl -sSfLo "${HADOLINT_TMP}/checksums.sha256" "${HADOLINT_URL}/checksums.sha256" &&
    # Exact-match lookup: fails on a missing entry, not only a wrong hash
    awk -v f="${HADOLINT_BIN}" -v d="${HADOLINT_TMP}" \
        '{ sub(/^\*/, "", $2) } $2 == f { print $1 "  " d "/" f; found = 1 } END { exit !found }' \
        "${HADOLINT_TMP}/checksums.sha256" | sha256sum -c - &&
    install -m 0755 "${HADOLINT_TMP}/${HADOLINT_BIN}" /usr/local/bin/hadolint
) || log "warning: hadolint install failed, continuing" &
HADOLINT_PID=$!

# arbitre and trufflehog, the two tools with a keyless cosign signature to
# verify. They share a stage so that cosign, their largest download, is fetched
# once. Each is its own { } || log step (see the top of the file), so neither
# failure takes out the other; if cosign's step fails, both do. cosign itself
# is checked only against its own release's checksums: an accepted bootstrap
# exception, since verifying cosign needs a cosign already trusted. cosign and
# its Sigstore cache (TUF_ROOT) live in the stage's temp directory, so neither
# outlives the stage. Verifying needs rekor.sigstore.dev and
# tuf-repo-cdn.sigstore.dev; without them neither tool is installed. Both
# certificate identities are ones the user confirmed, as in
# todofixthis/config-paddock's baseline image: if one stops matching, ask the
# user rather than changing it.
#
# cosign is pinned here, unlike this file's other tools (arbitre follows
# ci.yml's pin), so a release dropping the flags trufflehog's step uses can't
# arrive unannounced and silently stop it installing. Keep COSIGN_TAG at
# todofixthis/config-paddock's COSIGN_VERSION (here with a v prefix: v3.1.3
# for 3.1.3), which Renovate bumps and that repo's CI tests. Renovate tracks
# COSIGN_TAG too, holding each bump on its Dependency Dashboard: approve it
# only after todofixthis/config-paddock's has merged. Keep the line as
# COSIGN_TAG=vX.Y.Z, unquoted: renovate.json's regex matches it literally, and
# silently stops tracking cosign otherwise. ci.yml's Workflows job reads it too.
#
# arbitre: GitHub Actions workflow linter, a maintained fork of actionlint.
# Unlike latest_release_tag's tools, it installs the ARBITRE_VERSION this
# repo's ci.yml pins on main, so sessions lint with CI's release, not a newer
# one CI hasn't been checked against. A Renovate bump of that pin reaches
# sessions only once setup re-runs (see README.md, "Making changes"). Its
# identity names a branch, not a tag, so cosign alone accepts a genuine archive
# of any other version: hence the comparison of the signed version with the pin.
#
# trufflehog: secret scanner, from the latest release's tarball, verified
# against that release's checksum file (its install script is served from
# the repo's main branch, unpinned), and that checksum file against
# trufflehog's signature. cosign warns that --certificate and --signature
# are deprecated, which is expected while trufflehog publishes no
# .sigstore.json bundle.
(
    ARCH=$(dpkg --print-architecture)
    SIGNED_TMP=$(mktemp -d) || {
        log "warning: no temp directory for arbitre and trufflehog, skipping both"
        exit 1
    }
    trap 'rm -rf "${SIGNED_TMP}"' EXIT
    export TUF_ROOT="${SIGNED_TMP}/sigstore"
    COSIGN_TAG=v3.1.7
    COSIGN_BIN="cosign-linux-${ARCH}"
    COSIGN_URL="https://github.com/sigstore/cosign/releases/download/${COSIGN_TAG}"
    {
        curl -sSfLo "${SIGNED_TMP}/${COSIGN_BIN}" "${COSIGN_URL}/${COSIGN_BIN}" &&
        curl -sSfLo "${SIGNED_TMP}/cosign_checksums.txt" "${COSIGN_URL}/cosign_checksums.txt" &&
        # Exact-match lookup: fails on a missing entry, not only a wrong hash
        awk -v f="${COSIGN_BIN}" -v d="${SIGNED_TMP}" \
            '{ sub(/^\*/, "", $2) } $2 == f { print $1 "  " d "/" f; found = 1 } END { exit !found }' \
            "${SIGNED_TMP}/cosign_checksums.txt" | sha256sum -c - &&
        install -m 0755 "${SIGNED_TMP}/${COSIGN_BIN}" "${SIGNED_TMP}/cosign"
    } || log "warning: cosign download failed, so arbitre and trufflehog will fail too"
    {
        # ci.yml's Workflows job reads this line, so that a new identity can't
        # pass CI without reaching sessions: keep it on its own line, unquoted.
        ARBITRE_IDENTITY=https://github.com/jdx/arbitre/.github/workflows/release-v3.yaml@refs/heads/main
        # The same job runs this expression, read from this line, to check the pin
        # stays readable: keep it a single-quoted one-line assignment, and the sed
        # below reading it as is.
        ARBITRE_VERSION_SED='s/^ *ARBITRE_VERSION: *\([0-9.]*\) *$/\1/p'
        ARBITRE_VERSION=$(curl -fsSL "${REPO_RAW%/cloud}/.github/workflows/ci.yml" \
            | sed -n "${ARBITRE_VERSION_SED}") &&
        [ -n "${ARBITRE_VERSION}" ] &&
        ARBITRE_TARBALL="arbitre_${ARBITRE_VERSION}_linux_${ARCH}.tar.gz" &&
        ARBITRE_URL="https://github.com/jdx/arbitre/releases/download/v${ARBITRE_VERSION}" &&
        curl -sSfLo "${SIGNED_TMP}/${ARBITRE_TARBALL}" "${ARBITRE_URL}/${ARBITRE_TARBALL}" &&
        curl -sSfLo "${SIGNED_TMP}/packslip.sigstore.json" "${ARBITRE_URL}/packslip.sigstore.json" &&
        timeout 120 "${SIGNED_TMP}/cosign" verify-blob-attestation \
            --bundle "${SIGNED_TMP}/packslip.sigstore.json" \
            --type https://packslip.dev/release/v1 \
            --certificate-identity "${ARBITRE_IDENTITY}" \
            --certificate-oidc-issuer https://token.actions.githubusercontent.com \
            "${SIGNED_TMP}/${ARBITRE_TARBALL}" &&
        [ "$(jq -r '.dsseEnvelope.payload | @base64d | fromjson | .predicate.version' "${SIGNED_TMP}/packslip.sigstore.json")" = "${ARBITRE_VERSION}" ] &&
        tar -xzf "${SIGNED_TMP}/${ARBITRE_TARBALL}" -C "${SIGNED_TMP}" arbitre &&
        install -m 0755 "${SIGNED_TMP}/arbitre" /usr/local/bin/arbitre
    } || log "warning: arbitre install failed, continuing"
    {
        TRUFFLEHOG_TAG=$(latest_release_tag trufflesecurity/trufflehog) &&
        [ -n "${TRUFFLEHOG_TAG}" ] &&
        TRUFFLEHOG_VERSION="${TRUFFLEHOG_TAG#v}" &&
        TRUFFLEHOG_TARBALL="trufflehog_${TRUFFLEHOG_VERSION}_linux_${ARCH}.tar.gz" &&
        TRUFFLEHOG_URL="https://github.com/trufflesecurity/trufflehog/releases/download/${TRUFFLEHOG_TAG}" &&
        curl -sSfLo "${SIGNED_TMP}/${TRUFFLEHOG_TARBALL}" "${TRUFFLEHOG_URL}/${TRUFFLEHOG_TARBALL}" &&
        curl -sSfLo "${SIGNED_TMP}/checksums.txt" "${TRUFFLEHOG_URL}/trufflehog_${TRUFFLEHOG_VERSION}_checksums.txt" &&
        curl -sSfLo "${SIGNED_TMP}/checksums.txt.sig" "${TRUFFLEHOG_URL}/trufflehog_${TRUFFLEHOG_VERSION}_checksums.txt.sig" &&
        curl -sSfLo "${SIGNED_TMP}/checksums.txt.pem" "${TRUFFLEHOG_URL}/trufflehog_${TRUFFLEHOG_VERSION}_checksums.txt.pem" &&
        timeout 120 "${SIGNED_TMP}/cosign" verify-blob \
            --certificate "${SIGNED_TMP}/checksums.txt.pem" \
            --signature "${SIGNED_TMP}/checksums.txt.sig" \
            --certificate-identity "https://github.com/trufflesecurity/trufflehog/.github/workflows/release.yml@refs/tags/${TRUFFLEHOG_TAG}" \
            --certificate-oidc-issuer https://token.actions.githubusercontent.com \
            "${SIGNED_TMP}/checksums.txt" &&
        # Exact-match lookup: fails on a missing entry, not only a wrong hash
        awk -v f="${TRUFFLEHOG_TARBALL}" -v d="${SIGNED_TMP}" \
            '{ sub(/^\*/, "", $2) } $2 == f { print $1 "  " d "/" f; found = 1 } END { exit !found }' \
            "${SIGNED_TMP}/checksums.txt" | sha256sum -c - &&
        tar -xzf "${SIGNED_TMP}/${TRUFFLEHOG_TARBALL}" -C "${SIGNED_TMP}" trufflehog &&
        install -m 0755 "${SIGNED_TMP}/trufflehog" /usr/local/bin/trufflehog
    } || log "warning: trufflehog install failed, continuing"
) &
SIGNED_PID=$!

# uv is already pre-installed in cloud sessions, but the snapshot can lag
# upstream releases enough to warn on directives (e.g. `system-certs`) that
# newer uv versions renamed or reinterpreted. `uv self update` needs GitHub's
# release API, which this platform's own session proxy can deny even though
# the rest of this script's GitHub traffic goes through fine — fall back to
# PyPI (confirmed always reachable) and copy the fresh binary over the
# pre-installed one so PATH keeps resolving to the update, not the original.
# Update before adding the extra Python versions and semgrep on top — each
# step logged separately so a failure in one doesn't get lost in, or masked
# by, the others.
(
    UV_BIN="$(command -v uv || true)"
    if ! uv self update; then
        log "warning: uv self-update failed, falling back to pip install --upgrade uv"
        if pip install --upgrade uv; then
            PIP_UV_BIN="$(python3 -c 'import sysconfig; print(sysconfig.get_path("scripts"))')/uv"
            if [ -n "$UV_BIN" ] && [ -x "$PIP_UV_BIN" ] && [ "$UV_BIN" != "$PIP_UV_BIN" ]; then
                cp "$PIP_UV_BIN" "$UV_BIN"
            fi
        else
            log "warning: pip install --upgrade uv also failed, continuing with pre-installed uv"
        fi
    fi
    uv python install 3.12 3.13 3.14 || log "warning: uv python install failed, continuing"
    uv tool install --python 3.13 semgrep || log "warning: uv tool install semgrep failed, continuing"
) &
UV_PID=$!

wait "$APT_PID" "$LEFTHOOK_PID" "$HADOLINT_PID" "$SIGNED_PID" "$UV_PID"

# The image ships Node 24 in /opt/node24 beside its default Node 22, which
# current Renovate can't run on. The session's PATH is baked into
# environment-manager with /opt/node22/bin on it and /opt/node24/bin absent,
# but /root/.local/bin comes first, so linking Node 24 there makes it the
# default without touching PATH. Node 24's npm would derive its global prefix
# from its own node, putting `npm install -g` in /opt/node24/bin, off PATH;
# its global npmrc pins the prefix to /opt/node22 instead, whose bin holds the
# entries for the image's global CLIs (eslint, tsc, prettier, ...), which now
# run under Node 24. One trap: `npm install -g npm` then upgrades Node 22's
# npm, not the Node 24 npm that runs. The image marks its own default with
# /usr/local/bin/node, which this block doesn't shadow for anything reading
# it directly, so the block skips itself once that stops pointing at Node 22;
# delete it when the setup log shows it skipping.
if [ -x /opt/node24/bin/node ] && [ "$(readlink -f /usr/local/bin/node)" = /opt/node22/bin/node ]; then
    if mkdir -p /opt/node24/etc /root/.local/bin &&
        printf 'prefix=/opt/node22\n' > /opt/node24/etc/npmrc &&
        ln -sf /opt/node24/bin/corepack /opt/node24/bin/node /opt/node24/bin/npm /opt/node24/bin/npx /root/.local/bin/; then
        log "node 24 linked ahead of node 22"
    else
        log "warning: linking node 24 failed, leaving node 22 as the default"
    fi
else
    log "warning: no /opt/node24, or the image's default node is no longer 22; leaving it alone"
fi

log "stage 1 complete"

## --- Stage 2: config files, fetched from this repo so edits stay diffable
##     and reviewable instead of living only in the environment dialog ---

mkdir -p ~/.config/gh
if curl -fsSL "${REPO_RAW}/gh-config.yml" -o ~/.config/gh/config.yml; then
    log "gh config written"
else
    log "warning: failed to fetch gh-config.yml, gh will use its defaults"
fi

mkdir -p ~/.claude
if curl -fsSL "${REPO_RAW}/CLAUDE.md" -o ~/.claude/CLAUDE.md; then
    log "user CLAUDE.md written"
else
    log "warning: failed to fetch CLAUDE.md, continuing without it"
fi

log "stage 2 complete"

## --- Stage 3: plugins, synced straight into the skills-dir ---
# The marketplace path (`claude plugin install`) clones the plugin into
# ~/.claude/plugins/cache fine, but run non-interactively from this script
# it never persists the "installed" record: installed_plugins.json comes
# out empty and none of the plugins' skills load, even though
# settings.json's enabledPlugins looks correct and the same command
# registers correctly when run interactively inside a live session.
#
# Bypass that path entirely. Claude Code also auto-loads any directory at
# ~/.claude/skills/<name>/ that carries a .claude-plugin/plugin.json, as
# "<name>@skills-dir" — no marketplace, no `claude plugin install`, no
# settings.json entry, and (confirmed live) it shows up in the skill
# listing immediately, without a restart. phx and superpowers already
# ship exactly the directory shape this mechanism expects, so mirror each
# straight from its own repo — not the superpowers-marketplace repo, which
# is just a pointer catalogue with no skill content of its own.
#
# Mirror the whole tree bar .git, as a marketplace install does. A plugin's
# tools can depend on files at its root: phx:writing-adrs builds its venv
# from the root pyproject.toml and uv.lock, and an allowlist of component
# directories left those behind, so the tool and its hooks were off in
# every session.
#
# Don't also register these two via extraKnownMarketplaces/enabledPlugins:
# an installed marketplace plugin takes precedence over a skills-dir plugin
# of the same name, so the copy synced below would silently stop loading.
sync_skills_dir_plugin() {
    local name="$1" repo_url="$2" tmp
    tmp="$(mktemp -d)"

    if ! timeout 300 git clone --depth 1 --quiet "$repo_url" "$tmp"; then
        log "warning: failed to clone $repo_url for $name, leaving skills/$name untouched"
        rm -rf "$tmp"
        return
    fi

    local dest=~/.claude/skills/"$name"
    rm -rf "$tmp/.git" "$dest"
    mkdir -p "$dest"
    # -a keeps symlinks as symlinks; "/." takes dotfiles such as .claude-plugin.
    if cp -a "$tmp/." "$dest/"; then
        log "$name synced to skills-dir"
    else
        log "warning: failed to copy $name, plugin may be incomplete"
    fi
    rm -rf "$tmp"
}

sync_skills_dir_plugin phx "https://github.com/todofixthis/phx-claude-siat.git"
sync_skills_dir_plugin superpowers "https://github.com/obra/superpowers.git"

# Build phx:writing-adrs's venv into the snapshot with the plugin's own
# launcher, so a session's first ADR command needs no network. It doubles as
# the check that the synced tree is one the launcher can build from. The
# data-directory argument is empty because only a plugins/cache install
# reads it.
PHX_ADR_SYNC_SH=~/.claude/skills/phx/skills/writing-adrs/sync.sh
if [ -f "$PHX_ADR_SYNC_SH" ]; then
    if timeout 300 sh "$PHX_ADR_SYNC_SH" "" >/dev/null; then
        log "phx:writing-adrs environment built"
    else
        log "warning: phx:writing-adrs could not build its environment, its ADR tool and hooks will be off"
    fi
else
    log "warning: phx:writing-adrs has no sync.sh at $PHX_ADR_SYNC_SH, its environment was not built"
fi

log "stage 3 complete: plugins synced to skills-dir"
log "setup script finished"
exit 0
