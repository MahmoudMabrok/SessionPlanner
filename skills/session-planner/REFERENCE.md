# SessionPlanner Reference

## How the Session Hack Works

Claude Code enforces rolling usage windows (e.g. 5 hours from the first message in a window). If you start working at 9:00 AM and hit a limit at 11:00 AM, you wait 3 hours until 2:00 PM for the reset.

SessionPlanner registers a daily `cron` job that sends a minimal `"Hello!"` prompt via `claude --print` **N hours before** your target work time (default: `4h`):

```
Session open time = (target_minutes - offset_hours * 60 + 1440) % 1440
```

| Target Time | Offset | Cron Start Time | Effect |
|---|---|---|---|
| `1:00 am` | `4h` | `9:00 pm` (21:00) | Window opens 4h before late-night session |
| `9:00 am` | `4h` | `5:00 am` (05:00) | Window resets ~1h after you start at 9am |
| `2:30 pm` | `2h` | `12:30 pm` (12:30) | Window opens 2h before afternoon block |
| `12:00 am` | `4h` | `8:00 pm` (20:00) | Wraps cleanly across midnight |

## Supported Time Formats

| Input | Parsed 24h | Pretty Format |
|---|---|---|
| `1am` | `01:00` | `1:00 am` |
| `12am` | `00:00` | `12:00 am` |
| `12pm` | `12:00` | `12:00 pm` |
| `2:30pm` | `14:30` | `2:30 pm` |
| `14:30` | `14:30` | `2:30 pm` |
| `0:00` | `00:00` | `12:00 am` |

## Crontab Entry Format

Each scheduled target adds a comment line and a cron line:

```cron
# session-planner: session at 5:00 am → greeting at 9:00 am (offset: 4h)
0 5 * * * /usr/bin/osascript -e 'tell application "Terminal" to do script "/path/to/claude --print Hello! It is now 5:00 am. Session will greet you at 9:00 am."'; /usr/bin/osascript -e 'display notification "Hello! It is now 5:00 am. Session will greet you at 9:00 am." with title "Session Planner"'; /usr/bin/afplay /System/Library/Sounds/Glass.aiff
```

- On desktop Linux, `gnome-terminal`, `konsole`, `xfce4-terminal`, or `xterm` is used when present, plus `notify-send`.
- On headless Linux/servers, output is appended to `~/.claude/session-planner.log`.

## Claude Code Plugin Slash Commands

When installed as a Claude Code plugin:

```
/session-planner:hello 9am 2pm --offset 4h
/session-planner:hello-list
/session-planner:hello-remove 2pm
/session-planner:hello-remove all
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `crontab: Operation not permitted` on macOS | Terminal lacks Full Disk Access | Enable your terminal in `System Settings > Privacy & Security > Full Disk Access` |
| `claude: command not found` when cron fires | `claude` not in PATH when scheduled | Ensure `which claude` resolves before running `hello` |
| `crontab is not available` | Running on native Windows | Use WSL 2 with Ubuntu and `cron` enabled |
| `npx` runs stale version | Local npm `_npx` cache | Run `npx session-planner@latest ...` |
