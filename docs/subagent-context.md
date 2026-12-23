# Subagent context: measurements, and how to re-measure them

The section "Subagents: the cost depends on the type" in `cloud/CLAUDE.cloud-only.md` gives rules and no figures. The figures behind those rules are here, because they describe the Claude Code cloud harness and can change with any release. This file is not loaded into sessions.

## What the rules rest on

The section's rules hold while these four premises hold. A re-measurement that leaves all four standing changes this file only.

1. `Explore` and `Plan` load markedly less context than `general-purpose`.
2. `Explore` and `Plan` get no `CLAUDE.md`, global or project.
3. A subagent's prompt cache lasts minutes, not hours.
4. `SendMessage` continues a finished subagent with its earlier context.

## Measurements

Each figure is one subagent's first request: uncached input, cache creation and cache read added together, taken from the subagent's own usage record. Each is a single run.

**2026-12-22, Claude Code 2.1.356, 12 project `CLAUDE.md` files loaded:**

| Type | `CLAUDE.md` files | First-request input tokens |
|---|---|---|
| `general-purpose`, `claude` | yes | 136,000 |
| `claude-code-guide` | yes | 98,000 |
| `statusline-setup` | yes | 80,000 |
| `Explore`, `Plan` | no | 57,000 |
| `web-fetch` | no | 4,500 |
| `fork` | inherited | 166,000, of which 161,000 was a cache read |

`claude-code-guide` and `web-fetch` ran on a smaller model than the session's, so their rows do not isolate the effect of type.

A second round sent to a subagent straight away read from cache. One sent after about six minutes read nothing.

**2026-12-18 and 2026-12-23, a second session, five then six repositories attached:**

- `general-purpose`, Claude Code 2.1.352: 95,000, the same on a smaller model set by a model override. This session fanned out a dozen or more subagents at a time and hit the account's spend limit twice.
- `Explore`, Claude Code 2.1.356: 56,500. It answered that it could see neither a global nor a project `CLAUDE.md` heading, and that it could see the skill listing. It ran on a different model from the session's.
- Every subagent request recorded a five-minute cache. A subagent continued 2 to 4 minutes after its last request read 96,000 to 148,000 tokens from cache. One continued after 4.5 hours read none and created 166,000.
- Subagents started in the same minute shared a cached prefix: each first request created about 43,000 tokens and read 48,000. So the figures above are input tokens, not cost, and a burst costs less per subagent than one alone.

Not measured: Workflow agents, custom agent types, isolated subagents, and what fills the context beyond `CLAUDE.md` files.

## What the harness said itself

The section tells a session to report when the harness's own guidance covers or contradicts a rule or a fact in it, measured against this baseline. When a session reports that, trim the section and update this baseline and the section's own summary of it in the same pull request.

**2026-12-23, Claude Code 2.1.356, the Agent tool's description:**

- "Several at once spend tokens in a burst the user didn't ask for. Weigh those tokens against the accuracy they buy"
- "Use SendMessage with the agent's ID or name to continue a previously spawned agent with its context intact; a new Agent call starts fresh"
- On `Explore`: "It reads excerpts rather than whole files, so it locates code; it doesn't review or audit it." Nothing says which types get a `CLAUDE.md`.

It gave no token figure for any type, no number of subagents to announce, no limit on jobs in one brief, and no cache lifetime.

## When to re-measure

Re-measure before changing a rule in that section, and when the newest dated block under Measurements is more than three months old. The Claude Code version is no trigger: only its third number moves from release to release, so it cannot tell a release that changed subagents from one that did not.

Nothing checks that age. No session loads this file, so a re-measurement happens only when a person or a scheduled task asks for one.

## How to re-measure

A run spawns three subagents and continues two of them, about 350,000 input tokens at the figures above. Say so before starting. Probe `general-purpose`, `Explore` and `Plan` only; probe another type only where the section's rules name it.

1. Spawn one subagent of each of the three types, in the foreground, with this prompt and nothing else. The two headings must exist in the session's loaded instructions: the first is in `cloud/CLAUDE.cloud-only.md`, and for the second take any heading from a project `CLAUDE.md` the session has loaded. Where the session has loaded no project `CLAUDE.md`, as with only todofixthis/config-claude-code-cloud attached, leave question (2) out and record in the new block that only the global file was tested.

   ```text
   Use no tools. Answer from what is already in your context, in under 60 words: (1) Does your context contain a section headed "Docker: start the daemon before concluding it's missing"? yes or no. (2) Does it contain the heading "<a project CLAUDE.md heading>"? yes or no. (3) Does it contain a list of available skills? yes or no. Say no unless you can see the text.
   ```

   The `general-purpose` answer is the control: it must be yes to each heading question asked. If it is not, the headings are wrong and the other two answers show nothing.

2. Read each first request, giving the `agentId` each spawn returned. Never read a transcript file itself: it is large enough to fill your context.

   ```bash
   python3 docs/subagent_first_request.py <agentId> <agentId> <agentId>
   ```

   Exit 0 means every subagent has a row. Exit 3 is a bad argument. Exit 1 means one has no transcript or no request in it, named on stderr. Run the command once more, since a transcript can lag the reply. If it is still 1, the transcripts have moved: find one with the command below and pass its directory with `--tasks-dir`. If that prints nothing, stop and report that the transcripts could not be found.

   ```bash
   timeout 30 find /tmp -maxdepth 5 -name '<agentId>.output' 2>/dev/null | head -n 5
   ```

3. Test the cache. Where `SendMessage` is not among your tools, deferred ones included, skip this step, record that premises 3 and 4 were not tested, and do not spawn a fresh subagent in its place: a fresh one tests nothing here. Otherwise, within two minutes of step 1, send the `Explore` subagent the message "Reply with the word ok." by `SendMessage`, and wait for its reply. Seven minutes or more after that reply, send the `Plan` subagent the same, and wait for its reply. Wait with one background `sleep 420`, not a loop. Once both have replied:

   ```bash
   python3 docs/subagent_first_request.py --all <Explore agentId> <Plan agentId>
   ```

   Each subagent must show two rows or more; one row means its reply is not in yet. Compare the last row's `cache_read` with the same subagent's first-row `input_tokens`. Within a hundred tokens of it, or above it, means the cache held: the whole of its first context was read back. Anything lower means its own context had expired; what it still read is a prefix shared with other subagents, which another subagent's request keeps warm. So start no other subagent between the two messages. The `cache` column is the lifetime the request asked for.

4. Add a dated block to Measurements with the Claude Code version from the `version` column, and delete a block only where a newer one covers the same types. Where a premise above no longer holds, change the section in `cloud/CLAUDE.cloud-only.md` in the same pull request, and follow that file's "Maintaining this file".
