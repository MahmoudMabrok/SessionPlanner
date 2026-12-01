---
name: session-planner
description: Schedule, list, and cancel pre-warmed Claude Code sessions using cron so usage windows reset sooner during work hours. Use when the user wants to schedule a Claude Code session, warm up a session ahead of time, list scheduled sessions, cancel or remove scheduled sessions, or troubleshoot SessionPlanner cron jobs.
---

# SessionPlanner

Pre-open Claude Code sessions N hours before a target work time (default: 4h) via persistent `cron` jobs on macOS and Linux.

## Quick start

```bash
# Schedule a session for 9:00 am (opens Claude at 5:00 am)
npx session-planner hello 9am

# Schedule multiple targets with a custom offset
npx session-planner hello 9am 2pm 6pm --offset 2h

# List all scheduled sessions with live countdowns
npx session-planner list

# Remove one target or cancel everything
npx session-planner remove 2pm
npx session-planner remove --all
```

If running from a local clone of the repository, use `node ./session-planner.js <command>` instead of `npx session-planner <command>`.

## Workflows

### 1. Schedule sessions

1. Confirm target time(s) in any supported format (`1am`, `2:30pm`, `14:00`, `0:00`) and optional `--offset Nh` (default `4h`).
2. Run:
   ```bash
   npx session-planner hello <time> [time2 ...] [--offset Nh]
   ```
3. Report back each target time, the actual cron start time (`target - offset`), and remaining time.
4. Note that scheduling replaces any previous SessionPlanner cron entries while preserving unrelated crontab entries.

### 2. List scheduled sessions

```bash
npx session-planner list
```

Displays every scheduled target time, its pre-open session time, remaining countdown, and offset.

### 3. Remove scheduled sessions

- **Single target:** `npx session-planner remove <time>` (matches the exact target time; e.g. `2pm` does not affect `12pm` or `6pm`).
- **All sessions:** `npx session-planner remove --all` (clears all SessionPlanner entries while preserving unrelated cron jobs).
- Verify with `npx session-planner list` after removal.

## Platform notes

- **macOS:** Requires `cron` and Terminal Full Disk Access (`System Settings > Privacy & Security > Full Disk Access`) to write `crontab`. Opens a Terminal window and triggers a notification + sound alert.
- **Linux:** Requires `cron` / `cronie` running; uses desktop terminal + `notify-send` when available, or logs headless runs to `~/.claude/session-planner.log`.
- **Windows:** Native Windows is unsupported (no `cron`). Direct the user to WSL 2.

## Detailed reference

For offset math, crontab entry anatomy, Claude Code plugin commands, and troubleshooting, see [REFERENCE.md](REFERENCE.md).
