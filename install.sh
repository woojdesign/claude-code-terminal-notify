#!/usr/bin/env bash
# Installer for the Claude Code terminal notification hook.
#
#   - downloads the `alerter` binary from its GitHub release and verifies the
#     code-signing Team ID before trusting it,
#   - installs alerter + notify.sh into ~/.claude/hooks/,
#   - merges the Notification + Stop hooks into ~/.claude/settings.json (backed up first).
#
# Re-runnable: safe to run again to update.
set -euo pipefail

ALERTER_VERSION="${ALERTER_VERSION:-v26.5}"
ALERTER_TEAM_ID="${ALERTER_TEAM_ID:-NQLLJK2GK3}"   # fr.vjeantet/alerter signing team
HOOKS_DIR="$HOME/.claude/hooks"
SETTINGS="$HOME/.claude/settings.json"
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"

note() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "macOS only."
command -v jq >/dev/null 2>&1 || die "jq is required (brew install jq)."
command -v codesign >/dev/null 2>&1 || die "codesign not found (install Xcode command line tools)."

mkdir -p "$HOOKS_DIR"

# ---- alerter -------------------------------------------------------------
note "Downloading alerter $ALERTER_VERSION ..."
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
url="https://github.com/vjeantet/alerter/releases/download/${ALERTER_VERSION}/alerter-${ALERTER_VERSION#v}.zip"
curl -fsSL -o "$tmp/alerter.zip" "$url" || die "download failed: $url"
unzip -o -q "$tmp/alerter.zip" -d "$tmp"
bin="$(find "$tmp" -type f -name alerter | head -1)"
[ -n "$bin" ] || die "alerter binary not found in archive."

note "Verifying code signature ..."
got_team="$(codesign -dv "$bin" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[ "$got_team" = "$ALERTER_TEAM_ID" ] || die "Team ID mismatch: got '$got_team', expected '$ALERTER_TEAM_ID'. Refusing to install."
codesign --verify --strict "$bin" 2>/dev/null || die "signature failed strict verification."

install -m 0755 "$bin" "$HOOKS_DIR/alerter"
install -m 0755 "$SRC_DIR/notify.sh" "$HOOKS_DIR/notify.sh"
note "Installed alerter + notify.sh -> $HOOKS_DIR"

# ---- settings.json hooks -------------------------------------------------
cmd="$HOOKS_DIR/notify.sh"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
note "Backed up settings to $SETTINGS.bak.*"

jq --arg notify "$cmd notify" --arg stop "$cmd stop" '
  .hooks //= {}
  | .hooks.Notification = [ { matcher: "", hooks: [ { type: "command", command: $notify } ] } ]
  | .hooks.Stop         = [ { matcher: "", hooks: [ { type: "command", command: $stop   } ] } ]
' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"

note "Wired Notification + Stop hooks into $SETTINGS"
note "Done. Notifications take effect on your next Claude Code interaction."
note "First click may prompt 'allow notifications' and 'control Terminal' — approve both."
