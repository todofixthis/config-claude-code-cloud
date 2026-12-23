#!/usr/bin/env python3
"""Print the size of subagents' requests from their Claude Code transcripts.

The figures in docs/subagent-context.md come from a subagent's own usage
records, not from its self-report. A transcript is a JSONL file too large to
read into a session's context, so this prints one line per request instead.
"""

import argparse
import glob
import json
import os
import sys

DEFAULT_TASKS_GLOB = "/tmp/claude-*/*/*/tasks"
EXIT_NO_RECORD = 1
EXIT_BAD_ARGUMENT = 3


def find_transcript(agent_id: str, tasks_dirs: list[str]) -> str | None:
    """Return the transcript of one subagent, or None where there is none."""
    for tasks_dir in tasks_dirs:
        path = os.path.join(tasks_dir, f"{agent_id}.output")
        if os.path.isfile(path):
            return path
    return None


def requests(path: str) -> list[dict]:
    """Return one row per API request in a transcript, oldest first.

    A streamed request is written once per content block, each carrying the
    same usage, so rows are keyed on the message id. Lines that are not JSON,
    or carry no usage, are other record types and are skipped.
    """
    rows: dict[str, dict] = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            try:
                record = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(record, dict):
                continue
            message = record.get("message")
            if not isinstance(message, dict):
                continue
            usage = message.get("usage")
            if not isinstance(usage, dict) or message.get("id") in rows:
                continue
            created = usage.get("cache_creation_input_tokens") or 0
            read = usage.get("cache_read_input_tokens") or 0
            rows[message.get("id")] = {
                "agent_type": record.get("attributionAgent") or "?",
                "cache": record.get("promptCacheRequested") or "?",
                "cache_read": read,
                "input": (usage.get("input_tokens") or 0) + created + read,
                "model": message.get("model") or "?",
                "time": record.get("timestamp") or "?",
                "version": record.get("version") or "?",
            }
    return [row for row in rows.values() if row["input"] > 0]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("agent_ids", nargs="+", help="agentId of each subagent")
    parser.add_argument(
        "--all",
        action="store_true",
        help="print every request, not only each subagent's first",
    )
    parser.add_argument(
        "--tasks-dir",
        action="append",
        help=f"directory holding <agentId>.output (default: {DEFAULT_TASKS_GLOB})",
    )
    try:
        args = parser.parse_args()
    except SystemExit as error:
        return EXIT_BAD_ARGUMENT if error.code else 0

    tasks_dirs = args.tasks_dir or sorted(glob.glob(DEFAULT_TASKS_GLOB))
    print("agent_id\ttype\tmodel\tversion\tcache\tinput_tokens\tcache_read\ttime")
    missing = 0
    for agent_id in args.agent_ids:
        path = find_transcript(agent_id, tasks_dirs)
        rows = requests(path) if path else []
        if not rows:
            reason = "no request with usage in" if path else "no transcript for"
            print(f"❌ {reason} {path or agent_id}", file=sys.stderr)
            missing += 1
            continue
        for row in rows if args.all else rows[:1]:
            print(
                "\t".join(
                    str(value)
                    for value in (
                        agent_id,
                        row["agent_type"],
                        row["model"],
                        row["version"],
                        row["cache"],
                        row["input"],
                        row["cache_read"],
                        row["time"],
                    )
                )
            )
    return EXIT_NO_RECORD if missing else 0


if __name__ == "__main__":
    sys.exit(main())
