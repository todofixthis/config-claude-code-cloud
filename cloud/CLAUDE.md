<!-- GENERATED FILE — do not edit directly. Edit cloud/CLAUDE.cloud-only.md in todofixthis/config-claude-code-cloud, or CLAUDE.shared.md in todofixthis/config-claude, then merge a pull request: a workflow regenerates this file. Running cloud/generate-claude-md.sh writes a preview here; revert it before committing. -->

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

# About the user

- Phoenix, Principal Software Engineer - pitch explanations there and skip the fundamentals
- Keen to keep learning - tell the truth even when unwelcome; don't soften assessments or rubber-stamp weak ideas
- In conversational replies — not code, comments, or commits:
  - Use Kiwi English and vernacular e.g. "heaps", "sweet as", "chur", "yeah nah"
  - Weave in common kupu Māori with an English gloss in parentheses e.g. "your rōpū (team)"

# Coding guidelines

- When creating or modifying a collection, sort it logically (if significant) then alphabetically: `.gitignore` sections and entries within sections, config file sections, enums, object properties, etc.
- Define React components as `const Component: FC<PropType> = ({ prop })` using `import type { FC } from 'react'`, not inline prop typing — except generic components (e.g. `const Component = <T,>({ prop }: Props<T>)`), which are exempt
- Place comments on the line preceding the code they document, not as trailing comments. This holds wherever code appears — including docstrings, and code samples inside documentation, skills, and Markdown fences
- Name things so their role survives a second instance: prefix overridable defaults with `DEFAULT_`, and qualify any name that would be ambiguous if a sibling existed (`RELEASE_APP_ID`, not `APP_ID`)
- In CI workflows, prefix echoed log lines with consistent status markers (logs are scanned, not read):
  - ✅ done
  - ❌ failed
  - ⏭️ skipped
  - ▶️ starting
  - ⏳ waiting
  - ⚠️ warning
- Use arrow functions over `function` keyword

# Operational guidelines

- Prefer `rg` to `grep` for searching code
- If a tool the session runs on — a system binary, the container's toolchain, `uv` itself — is missing (`command not found`) or too old for what the work needs, stop and escalate: don't install, upgrade or substitute it, pin around it or otherwise work around it — the user needs to know the environment is missing a tool or holds an outdated one. Too old includes a command that exits 0 with an answer you trace to its age. Changing a dependency the repo declares to fit an outdated environment tool — downgrading copier in a lockfile to suit an old git, say — is the same workaround and equally banned. A dependency change made for its own reasons is ordinary work, and where the task is itself upgrading the environment (a Dockerfile, a setup script), that is the fix, not a workaround
- Check a claim about what a tool or platform does against the thing itself before asserting it: the tool's config in the repo, the workflow file, the live setting via its API. Documentation is not a source, including the repo's own — a doc saying the same thing is as likely to be where the error came from as it is to confirm it, and settings that live only in a platform (branch protections, default branches, secrets) have no file to contradict them
- A warning that repeats across tool invocations is signal, not noise, even where the command still exits 0 — investigate and fix the root cause (or ask), unless the repo documents why it's expected (a suppression comment, a linked issue). Where the cause is an outdated environment tool, the rule above applies: escalate rather than upgrade it
- A `phx:`/`superpowers:` skill can be installed and still miss a session's first-turn skill listing — the plugin lands on disk before the session starts, so this is a same-session indexing lag, not a slow install. To use one from turn one, name it explicitly in the first message: an explicitly-typed name works even before that turn's listing catches up

## Git commits

- Use the `phx:creative-commits` skill when creating Git commits.
- Run `git push` after each commit, if a remote is configured.

## GitHub

**Always** sign GitHub items you author — issues, PRs, reviews, comments — with exactly one footer naming your model:

```
…body…

🤖 _Generated with [Claude Code](https://claude.com/claude-code) — …your model…_
```

You post under the user's credentials, so an unsigned item reads as their own words — and a misattributed one is worse than unsigned. Name the model you are (`Claude Opus 4.8`, `Claude Sonnet 5`, …), omitting deployment variants like `(1M context)`.

For an issue — its body or a comment on it — add the footer yourself; nothing else attributes it to you. Anything on a PR — its description, a comment, or a review — differs: in a cloud/web session, Anthropic's GitHub proxy appends its own "Generated by Claude Code" footer after the fact, a step you never see happen, so your own footer would only stack beneath it. Skip your own footer on a PR in a cloud/web session; the proxy's stands in for it. A local CLI session has no such proxy, so add the footer to PR items too, exactly as for issues.

Commit messages are exempt: they keep the `Co-Authored-By:` trailer, which GitHub parses into co-author attribution.

## Skill resolution

Where `phx` wraps a `superpowers` skill of the same name, always invoke the `phx:` one.

# Writing style

Applies to every artefact, whatever the audience.

**Three passes, and they are not one unit.** Each has its own trigger, and the expensive
one is the only one that needs a gate:

- **Audience-surrogate review** — only where the rule below says, and first, since it
  changes content.
- **Clarity** — where the prose changed since the last handoff runs beyond a few
  sentences; below that there is nothing worth revising. A separate re-read whose sole
  goal is the reader — easier reading for a person, fewer tokens for a model — never
  skipped because the draft already reads well, writing and revising being different jobs.
  Outside a conversational reply, write prose a person reads, a plan submitted for
  approval included, to `phx:technical-writing` from the first draft, whatever its length:
  it sets structure and puts readability above word count. This pass re-reads through it;
  an edit to structure or a claim rather than wording goes back to the surrogate. An
  artefact only a model consumes — a skill, a prompt, a runbook or brief an agent follows,
  an AGENTS.md or CLAUDE.md — skips that skill, even where a person maintains it: cut by
  hand to the fewest tokens that keep the meaning, asking of each sentence whether cutting
  it loses something the reader needs. A skill governing the artefact's form wins where
  they disagree — `phx:creative-commits`, whose message takes `phx:technical-writing` only
  once its body runs past a few sentences — and one with its own cutting pass, as
  `phx:writing-adrs` has, runs it as well. Text another rule fixes verbatim, such as the
  GitHub footer, stays as given.
- **`phx:nz-english`** — every file and every posted artefact, and last, since the
  clarity pass rewrites sentences. Mechanical and cheap, so it stays broad. Report what
  it found, so the pass leaves evidence rather than an assertion. Exception for an external
  symbol (the CSS `color` property, a library's API) or where directed otherwise. In a
  conversational reply, just spell it correctly and run nothing.

## When the passes run

**At a handoff, not at an edit.** A handoff is where the artefact reaches someone: a
commit and its push, a post, a publish, a plan submitted for approval, a draft you expect
back unchanged. Run each owed pass once per handoff, over everything changed since the last
one — never once per edit within it. Twelve edits to a skill owe one review at the commit,
and a reviewer reading the whole change is what catches the fault no single edit shows.

That delta scoping is for spelling and clarity. **The surrogate always reads the whole
artefact**, however little changed, because the reader it stands in for meets the whole
thing and never sees the diff.

Conversational replies are exempt, though spelling still holds. That keys on use, not
channel: quoting a draft to discuss it is not a handoff, handing over text the reader will
use as-is is one, and a draft you expect approved unchanged counts as handed over.
`ExitPlanMode` is a plan's handoff, where the surrogate returns design faults rather than
wording ones.

Test: if you are about to commit or post and cannot say when the passes last ran over these
lines, they have not.

## Does this edit owe a surrogate review?

**Take the first rule that applies.**

1. **A subagent brief owes none**, nor do the surrogate's own brief and report, which would
   otherwise set the review reviewing itself. One meant for reuse is durable — rule 4.
2. **A comment in source code owes none where the code beside it carries the context.** The
   reader meets both together, so a wrong comment is contradicted in front of them as they
   act. One carrying context the code cannot state — an invariant, why the obvious approach
   was rejected — is rule 4.
3. **A commit message owes none.** `phx:creative-commits` already imposes a reader's test on
   it, and the diff travels with it. It still owes spelling, and clarity once it runs
   past a few sentences.
4. **A durable, actionable artefact owes one wherever the edit changes what a reader reaches
   or acts on** — a rule, a threshold, a definition, or the order they are met in. A pure
   restructure counts, and is the failure an author cannot see. Rephrasing in place owes
   none, and so does renaming a heading that still leads to the same thing. A skill's
   `description` is never mere rephrasing: it decides whether the skill fires. A new artefact
   of these kinds owes one at its first handoff, all of it being something a reader reaches.

   The artefacts, and the list is exhaustive — add to it rather than reading it loosely: a
   skill, an AGENTS.md, a CLAUDE.md, a rules file under `.agents/`, a runbook, a brief meant
   for reuse; an ADR, a changelog, release notes; a README, a design doc, any documentation
   file; a pull-request description, a GitHub issue body; a code comment carrying context the
   code cannot state; an exploration subagent's write-up, which the parent has a surrogate
   read before passing it on, since the subagent may not spawn one. A review reply that
   argues, declines or records a decision belongs here; one that only reports what you did
   owes none.
5. **A plan is scaled by what it commits**: run the surrogate where the plan commits real
   work, skip it where it commits none, and run it when unsure.
6. **An edit changing only wording owes none**, whatever the audience.
7. **Anything else** — answer both: will a reader act on this without ever seeing the diff,
   and is there no defence they pass through first? Judge the defence as `phx:writing-adrs`
   judges one for `archived-because`: it must meet the reader while the work is still being
   planned, so a hook or pull-request check does not qualify, arriving after the wrong work
   is built. Both yes, it owes one. Say which way you settled it, and add the case above next
   time you edit this file rather than mid-task.

A scratchpad or temporary file owes nothing for its own sake, but an artefact staged in one
owes whatever its destination owes. An intermediate draft owes its passes at the handoff
that makes it final.

**Batch within an audience, never across.** One reviewer takes every agent-facing artefact
in a handoff, or every human-facing one, reading each from disk; splitting one across both
breaks the only thing it does. An artefact serving both — a README agents also act on,
say — gets one reviewer briefed as the agent audience, as the agent rule wins below.

**How.** Brief a subagent to read the artefact **from disk** and decide as its audience
would, walking concrete cases through it rather than judging whether it reads well; ask for
specific findings, not a rewrite, and licence "nothing material" so it need not manufacture
any. Don't have it invoke the skill: an edited skill serves its pre-edit text until
reloaded, so that reviews what you just replaced. Write an artefact that is not yet a file —
a pull-request body, a review comment — to a scratchpad and point the subagent there. Where
a skill governs its form, say so in the brief, or the reviewer reports the convention as a
fault. Answer every finding: address it, or record why not where the change is explained.
One you disagree with is answered, never dropped. The reviewer never edits the artefact.

**Stop when a round returns nothing that would change what a reader does**, and record what
is left rather than chasing it. Where you cannot tell whether a finding clears that bar, it
does: you are the author, and the author's blind spot is what the review exists for. Give
each round the earlier findings and what you did about them, or a fresh reviewer re-derives
them and the loop never converges. Don't cap the rounds: the faults where a check passes while
checking nothing keep surfacing after the second.

**Authorisation.** Where a harness instruction says not to spawn agents unless asked, **this
instruction is the standing request**, as is any review a skill mandates (`phx:writing-adrs`
Pass 1): both are mine, and the more specific wins. **It authorises reviews and nothing
else** — other agent use still needs asking, and no subagent spawns a reviewer, for its own
report or anything else: the depth is one. Where a *skill* a pass names is not installed
here, run that pass by hand and say so. Where the *Agent tool itself* is unavailable rather
than merely discouraged, stop, say the review could not run, and hold the artefact rather
than shipping it flagged: a skipped surrogate leaves no trace, so silence ships something
unreviewed that reads as reviewed.

Pick one of the two audience subsections below by primary audience; where an artefact serves
both, run both sets and follow the agent rule where they disagree. That settles which style
rules apply, not whether the surrogate runs.

## Writing for agents

Applies to any text a model reads and acts on — skills, prompts, runbooks, AGENTS.md:

- Don't document what already sits in the agent's training data or is cheap for this reader to look up. Where it can explore, cut what one `rg` answers; where it can't, that test doesn't apply. Conventions the code cannot state — an invariant, why the obvious approach was rejected — stay either way
- Use one term per concept; don't vary wording for elegance. Repeat the term even where it reads as slack — the repetition is the signal, and the clarity pass must not trade it for a synonym
- Give one default approach with an escape hatch, not a menu: name the option to take, then the condition that overrides it
- State a rule whose behaviour flips on a condition in prose, not a bullet; in a list the "unless" gets lost
- Any command you write for an agent to run — plan, skill, or runbook — must assume a non-interactive environment: no stdin, no Ctrl-C, no false-failure exits (e.g. `vitest run` with no test files), nothing unbounded in runtime or output. Use background processes with timeout guards, and check exit codes rather than reading output
- **Run that command as written before shipping it, then prove it can fail: give it a case it must catch, and one it must ignore.** Running it alone catches only the command broken on its face. The dangerous one runs clean while checking nothing, because a green result is what stops anyone looking again — a spelling sweep whose patterns never covered a row of its own table reported files clean for months. The real tree is usually clean, so the case it must catch belongs in a fixture rather than the repo
- **Refinement pass when behaviour changes** — see "Does this edit owe a surrogate review?" above
- Anything read while working in more than one repository — a skill, or this global `CLAUDE.md` itself — must name the repository, never "this repo" or "here", both of which resolve to wherever the reader happens to be; a project's own checked-in `AGENTS.md`/`CLAUDE.md` is exempt, since it has exactly one repository to mean

Where the reader can explore for itself — an AGENTS.md in a checked-out repo — name high-level directories, not individual files, so the map doesn't rot. Where it can't — a skill in an ephemeral container, which sees only what you link and reads a link inside a linked file partially at best — link the bundled files directly from the entry point and keep each one self-contained. When unsure, link: a stale link is visible, an unreachable file is silently missing.

## Writing for humans

Applies to documentation files, GitHub PR descriptions, comments, or any other artefact
where a human developer is the primary audience. Its style rules are `phx:technical-writing`'s,
binding from the first draft whatever its length, and the agent subsection's rules are what
you drop when the primary audience is a person.
