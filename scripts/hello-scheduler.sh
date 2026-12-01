#!/usr/bin/env bash
# scripts/hello-scheduler.sh
# Schedule Claude Code sessions to start at specific times.
# Each session starts N hours before the chosen time (default: 4h).
#
# When installed as a plugin, this script lives at:
#   ~/.claude/plugins/session-planner/scripts/hello-scheduler.sh
#
# Usage:
#   hello-scheduler.sh 1am
#   hello-scheduler.sh 9am 2pm 6pm
#   hello-scheduler.sh 14:00 --offset 2h
#   hello-scheduler.sh --list
#   hello-scheduler.sh --remove 2pm
#   hello-scheduler.sh --remove-all
#   hello-scheduler.sh --help

set -euo pipefail

# ── defaults ──────────────────────────────────────────────────────────────────
OFFSET_HOURS=4
TIMES=()
LIST_MODE=false
REMOVE_ALL=false
REMOVE_TIME=""

# crontab is not available on Windows/Git Bash — detect once and guard all calls
if command -v crontab >/dev/null 2>&1; then
  HAS_CRONTAB=true
else
  HAS_CRONTAB=false
fi

# ── colours (disabled when not a tty, e.g. inside cron) ──────────────────────
if [[ -t 1 ]]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
  BOLD='\033[1m'; RESET='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BOLD=''; RESET=''
fi

# ── helpers ───────────────────────────────────────────────────────────────────

usage() {
  cat <<EOF
${BOLD}hello-scheduler${RESET} — Schedule Claude Code sessions to start

${BOLD}USAGE${RESET}
  hello-scheduler.sh <time> [time2 ...] [--offset Nh]
  hello-scheduler.sh --list
  hello-scheduler.sh --remove <time>
  hello-scheduler.sh --remove-all

${BOLD}TIME FORMATS${RESET}
  1am   2pm   12:00   9:30am   14:30

${BOLD}OPTIONS${RESET}
  --offset Nh     Start session N hours before target time (default: 4)
  --list          Show all scheduled Claude sessions
  --remove <time> Remove the session for a specific target time
  --remove-all    Cancel all scheduled Claude sessions
  --help          Show this help

${BOLD}EXAMPLES${RESET}
  hello-scheduler.sh 1am
  hello-scheduler.sh 9am 2pm 6pm
  hello-scheduler.sh 14:00 --offset 2h
  hello-scheduler.sh --remove 2pm
  hello-scheduler.sh --list
EOF
  exit 0
}

error() { echo -e "${RED}ERROR:${RESET} $1" >&2; exit 1; }

# Cross-platform date → epoch (GNU date -d  OR  BSD/macOS date -j)
timestamp_for() {
  local s="$1"
  date -d "$s" +%s 2>/dev/null \
    || date -j -f "%Y-%m-%d %H:%M:%S" "$s" +%s 2>/dev/null \
    || error "Cannot parse date '$s'. Is 'date' available?"
}

# Parse any supported time format → sets PARSED_HOUR, PARSED_MIN
parse_time() {
  local raw=$(echo "$1" | tr '[:upper:]' '[:lower:]')
  PARSED_HOUR=""; PARSED_MIN=0

  # 24-hour  H:MM or HH:MM
  if [[ "$raw" =~ ^([0-9]{1,2}):([0-9]{2})$ ]]; then
    PARSED_HOUR=$((10#${BASH_REMATCH[1]}))
    PARSED_MIN=$((10#${BASH_REMATCH[2]}))

  # 12-hour with minutes  H:MMam / H:MMpm
  elif [[ "$raw" =~ ^([0-9]{1,2}):([0-9]{2})(am|pm)$ ]]; then
    local h=$((10#${BASH_REMATCH[1]})) m=$((10#${BASH_REMATCH[2]})) ap=${BASH_REMATCH[3]}
    [[ $h -lt 1 || $h -gt 12 ]] && error "Hour must be 1-12 for am/pm (got: $1)"
    [[ $m -gt 59 ]]              && error "Minutes must be 00-59 (got: $1)"
    [[ "$ap" == "am" ]] && PARSED_HOUR=$(( h==12 ? 0 : h )) || PARSED_HOUR=$(( h==12 ? 12 : h+12 ))
    PARSED_MIN=$m

  # 12-hour no minutes  Ham / Hpm
  elif [[ "$raw" =~ ^([0-9]{1,2})(am|pm)$ ]]; then
    local h=$((10#${BASH_REMATCH[1]})) ap=${BASH_REMATCH[2]}
    [[ $h -lt 1 || $h -gt 12 ]] && error "Hour must be 1-12 for am/pm (got: $1)"
    [[ "$ap" == "am" ]] && PARSED_HOUR=$(( h==12 ? 0 : h )) || PARSED_HOUR=$(( h==12 ? 12 : h+12 ))
    PARSED_MIN=0

  else
    error "Unrecognised time format: '$1'. Try: 1am  2:30pm  14:00"
  fi

  if [[ $PARSED_HOUR -gt 23 ]]; then
    error "Hour out of range 0-23 (got: $1)"
  fi
}

# 24h hour+min → pretty 12h string
pretty_time() {
  local h=$1 m=$2 suffix ph
  if   [[ $h -eq 0  ]]; then ph=12; suffix="am"
  elif [[ $h -lt 12 ]]; then ph=$h;        suffix="am"
  elif [[ $h -eq 12 ]]; then ph=12;        suffix="pm"
  else ph=$(( h-12 )); suffix="pm"
  fi
  printf "%d:%02d %s" $ph $m $suffix
}

send_notification() {
  local msg="$1"
  local title="Session Planner"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    osascript -e "display notification \"$msg\" with title \"$title\""
  elif command -v notify-send >/dev/null; then
    notify-send "$title" "$msg"
  fi
}

# Seconds until next occurrence of HH:MM (today or tomorrow)
seconds_until() {
  local th=$1 tm=$2
  local now today target_ts
  now=$(date +%s)
  today=$(date +%Y-%m-%d)
  target_ts=$(timestamp_for "$today $(printf '%02d:%02d' "$th" "$tm"):00")
  [[ $target_ts -le $now ]] && target_ts=$(( target_ts + 86400 ))
  echo $(( target_ts - now ))
}

# Format seconds as hh:mm:ss
format_duration() {
  local total_seconds=$1
  local hours=$(( total_seconds / 3600 ))
  local minutes=$(( (total_seconds % 3600) / 60 ))
  local seconds=$(( total_seconds % 60 ))
  printf "%02d:%02d:%02d" $hours $minutes $seconds
}

# ── argument parsing ──────────────────────────────────────────────────────────

if [[ $# -eq 0 ]]; then
  usage
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help|-h)     usage ;;
    --list|-l)     LIST_MODE=true; shift ;;
    --remove-all)  REMOVE_ALL=true; shift ;;
    --remove)
      [[ -z "${2:-}" ]] && error "--remove requires a time (e.g. --remove 2pm)"
      REMOVE_TIME="$2"; shift 2 ;;
    --offset)
      [[ -z "${2:-}" ]] && error "--offset requires a value (e.g. 2h or 2)"
      val="${2//h/}"
      [[ "$val" =~ ^[0-9]+$ ]] || error "--offset must be a number (e.g. 2h or 2)"
      OFFSET_HOURS=$val; shift 2 ;;
    --offset=*)
      val="${1#*=}"; val="${val//h/}"
      [[ "$val" =~ ^[0-9]+$ ]] || error "--offset must be a number (e.g. --offset=2h)"
      OFFSET_HOURS=$val; shift ;;
    -*)  error "Unknown option: $1" ;;
    *)   TIMES+=("$1"); shift ;;
  esac
done

# ── --list ────────────────────────────────────────────────────────────────────

if $LIST_MODE; then
  if ! $HAS_CRONTAB; then
    echo -e "  ${YELLOW}crontab is not available on this system (Windows?). Scheduling is not supported.${RESET}"
    exit 0
  fi
  echo -e "${BOLD}Scheduled Claude sessions:${RESET}"
  echo ""

  # Get all session-planner cron entries
  CRON_ENTRIES=$((((crontab -l 2>/dev/null || true) || true) || true) | grep "# session-planner" || true)

  if [[ -z "$CRON_ENTRIES" ]]; then
    echo -e "  ${YELLOW}No Claude sessions scheduled.${RESET}"
    echo -e ""
    echo -e "  ${BOLD}Tip:${RESET} Run ${GREEN}/hello <time>${RESET} to schedule a session."
    exit 0
  fi

  # Parse and display each job with remaining time
  while IFS= read -r line; do
    # Skip empty lines
    [[ -z "$line" ]] && continue

    # Parse the comment line: "# session-planner: session at <sched> → greeting at <target> (offset: <offset>h)"
    if [[ "$line" =~ "# session-planner: session at " ]]; then
      # Extract parts using string manipulation
      TEMP="${line/\# session-planner: session at /}"
      SCHED_TIME="${TEMP%% → greeting at*}"
      TEMP="${TEMP##* → greeting at }"
      TARGET_TIME="${TEMP%% \(offset*}"
      OFFSET_INFO="${TEMP#*\(offset: }"
      OFFSET_INFO="${OFFSET_INFO%)}"

      # Parse the scheduled time to get hour and minute
      SCHED_PRETTY="$SCHED_TIME"
      if [[ "$SCHED_PRETTY" =~ ([0-9]+):([0-9]+)\ ([ap]m) ]]; then
        SCHED_H="${BASH_REMATCH[1]}"
        SCHED_M="${BASH_REMATCH[2]}"
        SCHED_AP="${BASH_REMATCH[3]}"

        # Convert to 24-hour format
        if [[ "$SCHED_AP" == "pm" ]] && [[ $SCHED_H -ne 12 ]]; then
          SCHED_H=$(( SCHED_H + 12 ))
        elif [[ "$SCHED_AP" == "am" ]] && [[ $SCHED_H -eq 12 ]]; then
          SCHED_H=0
        fi

        # Calculate remaining time
        LOOP_SECS=$(seconds_until "$SCHED_H" "$SCHED_M")
        REMAINING=$(format_duration $LOOP_SECS)

        # Display the job
        echo -e "  ${GREEN}•${RESET} ${BOLD}${TARGET_TIME}${RESET} (session starts at ${SCHED_PRETTY})"
        echo -e "    ${YELLOW}Time remaining: ${REMAINING}${RESET}"
        echo -e "    Offset: ${OFFSET_INFO}"
        echo ""
      fi
    fi
  done <<< "$CRON_ENTRIES"

  exit 0
fi

# ── --remove-all ──────────────────────────────────────────────────────────────

if $REMOVE_ALL; then
  if ! $HAS_CRONTAB; then
    echo -e "${YELLOW}crontab not available — nothing to remove.${RESET}"
    exit 0
  fi
  tmp=$(mktemp)
  (crontab -l 2>/dev/null || true) \
    | grep -v "# session-planner" \
    | grep -v "session-planner" \
    | grep -v "Hello! It is now.*Session will greet you at" \
    > "$tmp" || true
  cat "$tmp" | crontab -; rm -f "$tmp"
  echo -e "${GREEN}✓${RESET} All scheduled Claude sessions removed."
  exit 0
fi

# ── --remove <time> ───────────────────────────────────────────────────────────

if [[ -n "$REMOVE_TIME" ]]; then
  if ! $HAS_CRONTAB; then
    echo -e "${YELLOW}crontab not available — nothing to remove.${RESET}"
    exit 0
  fi
  parse_time "$REMOVE_TIME"
  TARGET_PRETTY=$(pretty_time "$PARSED_HOUR" "$PARSED_MIN")
  tmp=$(mktemp)
  (crontab -l 2>/dev/null || true) \
    | grep -v "# session-planner:.*→ greeting at ${TARGET_PRETTY} (" \
    | grep -v "Session will greet you at ${TARGET_PRETTY}\." \
    > "$tmp" || true
  cat "$tmp" | crontab -; rm -f "$tmp"
  echo -e "${GREEN}✓${RESET} Removed Claude session for ${BOLD}${TARGET_PRETTY}${RESET}."
  exit 0
fi

# ── validate at least one time was given ─────────────────────────────────────

if [[ ${#TIMES[@]} -eq 0 ]]; then
  error "Please provide at least one time. E.g: hello-scheduler.sh 1am"
fi

# ── ensure log dir ────────────────────────────────────────────────────────────

mkdir -p "$HOME/.claude"
LOG="$HOME/.claude/session-planner.log"

# ── find tool paths for cron ──────────────────────────────────────────────────
CLAUDE_PATH=$(which claude 2>/dev/null || echo "claude")
UNAME_PATH=$(which uname 2>/dev/null || echo "uname")
OS_NAME=$("$UNAME_PATH")
USER_SHELL="${SHELL:-/bin/bash}"

# ── load crontab, strip existing session-planner entries ─────────────────────

if ! $HAS_CRONTAB; then
  echo -e "${YELLOW}WARNING: crontab is not available on this system.${RESET}"
  echo -e "${YELLOW}Session scheduling requires cron (Linux/macOS). On Windows, use WSL or Task Scheduler.${RESET}"
  exit 1
fi

tmp=$(mktemp)
(crontab -l 2>/dev/null || true) \
  | grep -v "# session-planner" \
  | grep -v "session-planner" \
  | grep -v "Hello! It is now.*Session will greet you at" \
  > "$tmp" || true

# ── process each time ─────────────────────────────────────────────────────────

JOBS_JSON="["
FIRST=true
SOONEST_SECS=999999999
SOONEST_TARGET=""
SOONEST_SESSION=""

for T in "${TIMES[@]}"; do
  parse_time "$T"
  TARGET_H=$PARSED_HOUR
  TARGET_M=$PARSED_MIN

  # Calculate session-open time = target − offset
  TOTAL=$(( TARGET_H*60 + TARGET_M ))
  SCHED=$(( (TOTAL - OFFSET_HOURS*60 + 1440) % 1440 ))
  SCHED_H=$(( SCHED/60 ))
  SCHED_M=$(( SCHED%60 ))

  TARGET_PRETTY=$(pretty_time "$TARGET_H" "$TARGET_M")
  SCHED_PRETTY=$(pretty_time "$SCHED_H" "$SCHED_M")

  # cron job: claude --print fires at session-open time + notification
  MSG="Hello! It is now ${SCHED_PRETTY}. Session will greet you at ${TARGET_PRETTY}."
  CRON_EXPR="${SCHED_M} ${SCHED_H} * * *"

  # On macOS: open a Terminal window so claude inherits the full user env
  # On Linux: open a new terminal window (same idea — full user env, sessions appear in history)
  # Windows/WSL: opens a new cmd/wt window
  if [[ "$OS_NAME" == "Darwin" ]]; then
    TERMINAL_CMD="${CLAUDE_PATH} --print ${MSG}"
    LAUNCH_CMD="/usr/bin/osascript -e 'tell application \"Terminal\" to do script \"${TERMINAL_CMD}\"'"
    NOTIF_CMD="/usr/bin/osascript -e 'display notification \"${MSG}\" with title \"Session Planner\"'; /usr/bin/afplay /System/Library/Sounds/Glass.aiff"
    CRON_LINE="${CRON_EXPR} ${LAUNCH_CMD}; ${NOTIF_CMD}"
  else
    # Detect available terminal emulator on Linux/WSL
    TERM_LAUNCH=""
    if command -v gnome-terminal >/dev/null 2>&1; then
      TERM_LAUNCH="gnome-terminal -- ${USER_SHELL} -lc '${CLAUDE_PATH} --print \"${MSG}\"; exec ${USER_SHELL}'"
    elif command -v konsole >/dev/null 2>&1; then
      TERM_LAUNCH="konsole -e ${USER_SHELL} -lc '${CLAUDE_PATH} --print \"${MSG}\"; exec ${USER_SHELL}'"
    elif command -v xfce4-terminal >/dev/null 2>&1; then
      TERM_LAUNCH="xfce4-terminal -e \"${USER_SHELL} -lc '${CLAUDE_PATH} --print \\\"${MSG}\\\"; exec ${USER_SHELL}'\""
    elif command -v xterm >/dev/null 2>&1; then
      TERM_LAUNCH="xterm -e '${CLAUDE_PATH} --print \"${MSG}\"; exec ${USER_SHELL}'"
    fi

    # Notification
    NOTIF_CMD=""
    if command -v notify-send >/dev/null 2>&1; then
      NOTIF_CMD="notify-send \"Session Planner\" \"${MSG}\""
    fi

    if [[ -n "$TERM_LAUNCH" ]]; then
      # Open new terminal window (same as macOS behaviour)
      CRON_LINE="${CRON_EXPR} ${TERM_LAUNCH}; ${NOTIF_CMD}"
    else
      # Headless fallback (no display / server)
      CRON_LINE="${CRON_EXPR} ${USER_SHELL} -lc '${CLAUDE_PATH} --print \"${MSG}\" >> ${LOG} 2>&1; ${NOTIF_CMD}'"
    fi
  fi

  {
    echo "# session-planner: session at ${SCHED_PRETTY} → greeting at ${TARGET_PRETTY} (offset: ${OFFSET_HOURS}h)"
    echo "$CRON_LINE"
  } >> "$tmp"

  # Seconds until session-open for /loop handoff
  LOOP_SECS=$(seconds_until "$SCHED_H" "$SCHED_M")

  if [[ $LOOP_SECS -lt $SOONEST_SECS ]]; then
    SOONEST_SECS=$LOOP_SECS
    SOONEST_TARGET="$TARGET_PRETTY"
    SOONEST_SESSION="$SCHED_PRETTY"
  fi

  # Success message for user with remaining time
  REMAINING=$(format_duration $LOOP_SECS)
  echo -e "${GREEN}✓${RESET} Scheduled Claude session to start at ${BOLD}${SCHED_PRETTY}${RESET} (target: ${TARGET_PRETTY}) - ${YELLOW}Time remaining: ${REMAINING}${RESET}"

  # Structured output for Claude to parse
  # echo "SCHEDULED: {\"target\":\"${TARGET_PRETTY}\",\"session_at\":\"${SCHED_PRETTY}\",\"cron\":\"${CRON_EXPR}\",\"loop_in_seconds\":${LOOP_SECS},\"offset_hours\":${OFFSET_HOURS}}"

  $FIRST || JOBS_JSON+=","
  JOBS_JSON+="{\"target\":\"${TARGET_PRETTY}\",\"session_at\":\"${SCHED_PRETTY}\",\"loop_in_seconds\":${LOOP_SECS}}"
  FIRST=false
done

JOBS_JSON+="]"

# Commit updated crontab
cat "$tmp" | crontab -
rm -f "$tmp"

# Summary for Claude's confirmation message
# echo "SUMMARY: {\"count\":${#TIMES[@]},\"offset_hours\":${OFFSET_HOURS},\"soonest_session_in_seconds\":${SOONEST_SECS},\"soonest_target\":\"${SOONEST_TARGET}\",\"soonest_session\":\"${SOONEST_SESSION}\",\"log\":\"${LOG}\",\"jobs\":${JOBS_JSON}}"
