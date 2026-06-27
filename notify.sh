#!/bin/bash
# Claude Code Notification + Stop hook.
#
# Uses `alerter` (not terminal-notifier): terminal-notifier 2.0.0 exits right
# after posting, so on modern macOS its click actions never fire. alerter stays
# alive and BLOCKS until the notification is clicked, then reports the result —
# which is the only reliable way to focus the right tab on click.
#
# Modes (1st arg):
#   notify (default)  Notification hook — Claude wants something. Categorizes the
#                     message and enriches it with the specific pending action
#                     (command / file / url) from the session transcript.
#   stop              Stop hook — Claude finished. Shows the topic of what just
#                     happened, but ONLY when this tab isn't already focused.
#   focus <tty>       Called on click: select the Terminal tab whose tty matches.
#
# The hook returns in a few ms; alerter runs detached and blocks in the
# background until you click (or it's replaced / times out).

ALERTER="$HOME/.claude/hooks/alerter"
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

# ---- focus mode (click handler) -----------------------------------------
if [ "$1" = "focus" ]; then
  tty_path="$2"
  /usr/bin/osascript <<APPLESCRIPT
tell application "Terminal"
  activate
  repeat with w in windows
    repeat with t in tabs of w
      if (tty of t) is "$tty_path" then
        set selected of t to true
        set frontmost of w to true
        return
      end if
    end repeat
  end repeat
end tell
APPLESCRIPT
  exit 0
fi

# True when this session's tab is the active, frontmost Terminal tab.
is_focused() {
  [ -n "$1" ] || return 1
  local front
  front=$(/usr/bin/osascript <<APPLESCRIPT 2>/dev/null
tell application "Terminal"
  if frontmost is false then return "no"
  try
    return (tty of selected tab of front window)
  end try
  return "no"
end tell
APPLESCRIPT
)
  [ "$front" = "$1" ]
}

# Short descriptor of the most recent (pending) tool call in the transcript.
describe_pending_tool() {
  local tpath="$1"
  [ -f "$tpath" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  local j
  j=$(tail -n 120 "$tpath" \
      | jq -rc 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use")' 2>/dev/null \
      | tail -1)
  [ -n "$j" ] || return 1
  local name detail=""
  name=$(printf '%s' "$j" | jq -r '.name')
  case "$name" in
    Bash)
      detail=$(printf '%s' "$j" | jq -r '.input.description // empty')
      [ -z "$detail" ] && detail=$(printf '%s' "$j" | jq -r '.input.command // empty' \
                                   | grep -vE '^[[:space:]]*(#|$)' | head -1)
      ;;
    Read|Edit|Write|NotebookEdit)
      local fp; fp=$(printf '%s' "$j" | jq -r '.input.file_path // .input.notebook_path // empty')
      detail="${fp##*/}" ;;
    WebFetch)    detail=$(printf '%s' "$j" | jq -r '.input.url // empty') ;;
    WebSearch)   detail=$(printf '%s' "$j" | jq -r '.input.query // empty') ;;
    Glob|Grep)   detail=$(printf '%s' "$j" | jq -r '.input.pattern // empty') ;;
    Task|Agent)  detail=$(printf '%s' "$j" | jq -r '.input.description // empty') ;;
    mcp__*)      name="${name##*__}" ;;
  esac
  detail=$(printf '%s' "$detail" | cut -c1-90)
  if [ -n "$detail" ]; then printf '%s — %s' "$name" "$detail"; else printf '%s' "$name"; fi
}

# First line / ~100 chars of the last assistant text block (the "topic").
last_topic() {
  local tpath="$1"
  [ -f "$tpath" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  tail -n 80 "$tpath" \
    | jq -rc 'select(.type=="assistant") | .message.content[]? | select(.type=="text") | .text' 2>/dev/null \
    | tail -1 | tr '\n' ' ' | sed 's/^[[:space:]]*//' | cut -c1-100
}

mode="${1:-notify}"

# ---- read hook payload ---------------------------------------------------
input=$(cat)
message=""; cwd=""; transcript=""
if command -v jq >/dev/null 2>&1; then
  message=$(printf '%s' "$input" | jq -r '.message // empty' 2>/dev/null)
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
  transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)
fi
folder=""
[ -n "$cwd" ] && folder="${cwd##*/}"

# ---- resolve the controlling tty (the Terminal tab for this session) -----
tty_path=""
pid=$PPID
for _ in 1 2 3 4 5 6 7 8; do
  case "$pid" in ""|0|1) break;; esac
  t=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
  if [ -n "$t" ] && [ "$t" != "??" ]; then tty_path="/dev/$t"; break; fi
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
done

# ---- slow work, detached so the hook returns immediately -----------------
(
  case "$mode" in
    stop)
      is_focused "$tty_path" && exit 0
      title="✅ Done"
      body=$(last_topic "$transcript"); [ -z "$body" ] && body="Finished responding"
      sound="Glass"
      ;;
    *)
      case "$message" in
        *permission*|*approval*)
          detail=$(describe_pending_tool "$transcript")
          if [ -n "$detail" ]; then title="🔐 Allow?"; body="$detail"
          else title="🔐 Permission needed"; body="$message"; fi
          ;;
        *"waiting for your input"*)
          title="💬 Waiting for you"
          body=$(last_topic "$transcript"); [ -z "$body" ] && body="$message"
          ;;
        *) title="🟠 Claude Code"; body="${message:-needs your attention}" ;;
      esac
      sound="Ping"
      ;;
  esac

  args=(--title "$title" --message "$body" --sound "$sound" --timeout 3600)
  [ -n "$folder" ] && args+=(--subtitle "$folder")
  [ -n "$tty_path" ] && args+=(--group "claude-$tty_path")

  # Blocks until the user clicks, the notification is replaced, or it times out.
  result=$("$ALERTER" "${args[@]}" --json 2>/dev/null)
  at=$(printf '%s' "$result" | jq -r '.activationType // empty' 2>/dev/null)
  case "$at" in
    contentsClicked|actionClicked)
      [ -n "$tty_path" ] && "$SELF" focus "$tty_path"
      ;;
  esac
) >/dev/null 2>&1 &

exit 0
