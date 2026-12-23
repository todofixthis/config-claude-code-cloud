# Maintaining this file

This is `todofixthis/config-claude-code-cloud`'s `cloud/CLAUDE.cloud-only.md`. `todofixthis/config-claude-code-cloud`'s `cloud/CLAUDE.md` is generated from this file (cloud-only content) plus `CLAUDE.shared.md` — canonical solely in `todofixthis/config-claude`, and never checked into `todofixthis/config-claude-code-cloud` at all, not even as a copy; `todofixthis/config-claude-code-cloud`'s own generation fetches it live instead.

Editing cloud-only content: change this file, in `todofixthis/config-claude-code-cloud`, and merge a pull request to `main`. `todofixthis/config-claude-code-cloud`'s own `.github/workflows/generate-claude-md.yml` takes over from that merge: it fetches `todofixthis/config-claude`'s `CLAUDE.shared.md` live (via `gh api`, using the `CONFIG_CLAUDE_READ_TOKEN` repository secret), regenerates `cloud/CLAUDE.md`, bumps the version comment in `cloud/pointer.sh`, and pushes — don't commit `cloud/generate-claude-md.sh`'s output yourself; run it locally only to preview a change (it needs the same live fetch either way; your own `gh` login covers it locally, no token setup required; a cloud session may not reach `todofixthis/config-claude` at all, so skip the preview there). Revert the preview before committing: CI fails a pull request that changes `cloud/CLAUDE.md`.

Editing shared content: `todofixthis/config-claude-code-cloud` has no file for this — `CLAUDE.shared.md` only exists in `todofixthis/config-claude`. Change it in `todofixthis/config-claude` instead, on its `main` branch: `todofixthis/config-claude`'s own `.github/workflows/generate-and-publish-claude-md.yml` detects the change and pushes `todofixthis/config-claude-code-cloud`'s regenerated `cloud/CLAUDE.md` directly.

Either way, once `cloud/CLAUDE.md` is pushed: ask a human to re-paste `cloud/pointer.sh`'s content into the environment's Setup script field — no session or workflow can reach that dialog itself — to apply the change immediately rather than waiting for the ~7-day cache cycle.

Locally, `~/.claude/CLAUDE.md` is symlinked to a `todofixthis/config-claude` checkout, not a `todofixthis/config-claude-code-cloud` one — `todofixthis/config-claude`'s own `CLAUDE.md` is generated the same way, from its own local-only fragment plus its own canonical `CLAUDE.shared.md`.

A cloud session editing `~/.claude/CLAUDE.md` in place — `phx:reflection` deciding to record a new pattern, say — is editing the fetched copy: invisible everywhere else, and gone at the next cache rebuild. Make the edit in whichever source file above it belongs in instead.

# Docker: start the daemon before concluding it's missing

As of November 2026, cloud containers ship the Docker CLI, `dockerd` and `containerd`, but nothing starts the daemon. The `docker` CLI then fails with "failed to connect to the docker API at unix:///var/run/docker.sock", and tools using Docker indirectly fail in their own words — Testcontainers' "Could not find a valid Docker environment", say. That means the daemon is stopped, not that Docker is missing, so the shared "command not found" rule doesn't apply. When a task needs Docker, directly or through such a tool, start the daemon in the background unless it's already up, and wait for it:

```bash
docker info >/dev/null 2>&1 || nohup dockerd >>/tmp/dockerd.log 2>&1 &
timeout 30 sh -c 'until docker info >/dev/null 2>&1; do sleep 1; done'
```

A non-zero exit means it didn't start: read `/tmp/dockerd.log` and escalate, rather than retry with altered `dockerd` flags.

Image pulls from Docker Hub work through the proxy, but processes inside a container have no outbound network: no proxy variables or CA bundle reach them, so a `docker build` step running `pip install`, `apt-get` or `npm ci` fails. Escalate that rather than injecting proxy settings or the CA, or editing the repo's Dockerfile to suit the environment.

# Linting GitHub Actions workflows: arbitre, not actionlint

`arbitre` is the workflow linter in cloud sessions: a maintained fork of `actionlint`, called `jactionlint` before version 3. Use it wherever you would run `actionlint`, whose development has stalled; don't install `actionlint`.

After changing a workflow, a composite action or `.github/dependabot.yml`, run `arbitre --profile correctness` from inside that repository, with no path (it rejects a directory). If the repository's config file (`.github/arbitre.y*ml`, or `.github/actionlint.y*ml` where that doesn't exist) sets `profile`, run plain `arbitre` instead, since the option overrides it.

Exit 0 means no errors and 1 means it found some; any other code means the lint didn't run properly. If it notes that `shellcheck` was not found, it skipped most checks of `run:` scripts, whatever the exit code. Each finding ends with its rule ID in brackets, which `arbitre --explain <rule-id>` documents. If a finding looks wrong, `arbitre` may be at fault: ask the user before changing a valid workflow or silencing the rule.

# `gh` CLI: check, don't assume

Some cloud session types — an automated PR/issue-driving session, for one — have a system prompt that forbids `gh` for GitHub work and names the GitHub MCP tools instead, even where a working `gh` is installed and the same prompt's environment notes list it. Follow that ban only when your own system prompt states it, never because a doc, an earlier session or another tool implies it. Unlike the shared "command not found" rule, the ban doesn't block you: the prompt names the substitute up front, so use it.

The MCP tools don't cover everything `gh` does — reading check-run annotations, for one, as of September 2026 — so check the tools you were given, deferred ones included, rather than assume a gap still holds. A prompt that bans `gh` usually bans direct GitHub API calls too, so `curl` is no way round a gap. Where a gap could change the answer, say what you couldn't read and ask the user to paste it or confirm you should go on without it — never to lift the ban.

# Subagents a commit waits on: run them in the foreground

Cloud sessions run a Stop hook, `~/.claude/stop-hook-git-check.sh`, that blocks ending a turn while work is uncommitted, untracked or unpushed, and tells you to commit and push. Following it while a background subagent is still running publishes work that subagent's result was meant to shape: a commit before a review's findings arrive, or an implementer's half-written edits. So spawn any subagent the next commit or push waits on — the surrogate review, for one — with `run_in_background: false`, whether or not the hook would fire; several foreground calls in one message still run in parallel. Commit and push only once its result is in and acted on — for a review, every finding answered.

If the hook fires while such a subagent is still running in the background, don't commit or push: say you're waiting on it and end the turn again. The hook lets the next stop through, and the subagent's completion wakes you.

# Subagents: the cost depends on the type

A fresh subagent loads context before it reads anything: tens of thousands of input tokens for most types, and over 100,000 for `general-purpose` or `claude` in a session with many repositories attached. `Explore` and `Plan` load markedly less, because they get no `CLAUDE.md`, global or project. A session with less attached carries less, but the rules below hold there too. A large fan-out can hit the account's spend limit, which stops every running subagent mid-task.

The measured figures, the Claude Code version they were measured on, and how to re-measure them are in todofixthis/config-claude-code-cloud's `docs/subagent-context.md`. Read it only to change this section: the rules below don't depend on the exact figures.

Use `Explore` for a code search, unless doing the search right depends on a rule from a `CLAUDE.md`.

So count subagents before a task that fans out, and give several small jobs to one subagent, in one brief, unless a job must stay ignorant of another's inputs. Put no more than about five in a brief, since a subagent stopped mid-task can lose them all. Where one task would still take more than ten subagents in all, say the count and what the subagents are for in your message before you start them, then start them.

A reviewer that has finished a round takes the next round by `SendMessage`, not as a fresh subagent, so it keeps its earlier findings. Do this even after a long gap, though only a round sent within a few minutes of its last request reads its context from cache; later it pays for the whole context again. Unlike a foreground spawn's, its reply arrives as a later message: end your turn to wait, follow the section above if the Stop hook fires, and don't commit until the reply is in and acted on. Where `SendMessage` is not among your tools, deferred ones included, spawn a fresh reviewer in the foreground and give it the earlier findings.

None of this changes which reviews this file requires or who reads what: one reviewer still takes one audience's artefacts, never both audiences'.

This section fills gaps in the harness's own guidance on subagents. In December 2026 that guidance, in the Agent tool's description, said only three things: to weigh a subagent's token cost against what it buys, that `SendMessage` continues one with its context intact, and that `Explore` locates code and doesn't review it. It gave no figure per type, no count to announce, no limit on jobs in a brief and no cache lifetime. Where your system prompt or a tool's description states more than that, and so covers or contradicts a rule or a fact in this section, tell the user once, in the closing message of the first turn in which you use a subagent: quote the harness's sentence, name the rule or fact in this section it covers or contradicts, and say the section can be trimmed in todofixthis/config-claude-code-cloud's `cloud/CLAUDE.cloud-only.md`. Meanwhile follow whichever of the two is stricter, and don't edit this section unless asked. Where the harness says no more than the three points above, say nothing.

# GitHub footers: follow your system prompt where it sets one

Some cloud session types have a system prompt that gives its own footer for GitHub comments, reviews and replies, forbids writing the model's name into anything posted outside the conversation, or carries an attribution note for commits and pull requests. Where your own system prompt does any of these, it overrides the footer rule in the shared GitHub section below, as follows. Follow such a rule only when your own system prompt states it, never because a doc or an earlier session implies it.

- **Comment, review or reply, anywhere on GitHub:** where your system prompt gives a footer for these, end with it word for word instead of the shared footer, even on a PR where the shared rule would skip your own.
- **Issue body, or an issue comment your system prompt gives no footer for:** where your system prompt forbids the model's name, end with `🤖 _Generated with [Claude Code](https://claude.com/claude-code)_`, the shared footer without the model. Otherwise use the shared footer.
- **Pull-request description:** add no footer, the attribution note's line included. The proxy appends one, as the shared rule says.
- **Commit message:** where your system prompt's attribution note gives a `Co-Authored-By:` trailer, end with it word for word, even though it names the model: it is that prompt's own line for commits. Where your system prompt gives no such trailer but forbids the model's name, end with `Co-Authored-By: Claude <noreply@anthropic.com>`.
