#!/usr/bin/env bash
#
# am-i-offline.sh — keep a campus captive-portal session alive.
#
# Each run (triggered once a minute by launchd on macOS, systemd/cron on Linux):
#   1. Probe real internet reachability via captive-portal detection endpoints.
#   2. If the session expired (no internet), fetch the portal login page,
#      parse its <form>, and re-submit it with the stored credentials.
#
# Credentials come from the macOS Keychain when available, otherwise from a
# ./credentials file next to this script (chmod 600). Run setup-credentials.sh
# once to store them.
#
# Works with bash 3.2 (stock macOS shell) and has no dependencies beyond curl.

set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HOME/.config/am-i-offline" 2>/dev/null || true   # pin cwd to the install dir when installed there

# ---- configuration: environment first, then ./config, then ./credentials ----
PORTAL_URL="${PORTAL_URL:-}"
KEYCHAIN_SERVICE="${KEYCHAIN_SERVICE:-campus-portal}"
LOGIN_ACTION="${LOGIN_ACTION:-}"   # override form action if auto-detect fails
METHOD="${METHOD:-POST}"           # POST or GET
USER_FIELD="${USER_FIELD:-}"       # override username field name
PASS_FIELD="${PASS_FIELD:-}"       # override password field name
EXTRA_DATA="${EXTRA_DATA:-}"       # extra form fields, e.g. "domain=campus token=abc"
DRY_RUN="${DRY_RUN:-0}"            # 1 = show what would be submitted, send nothing
CHECK_SPECS="${CHECK_SPECS:-http://captive.apple.com/hotspot-detect.txt|Success http://detectportal.firefox.com/success.txt|success http://www.gstatic.com/generate_204|HTTP204 http://www.msftconnecttest.com/connecttest.txt|Microsoft Connect Test}"
[ -f "$DIR/config" ] && . "$DIR/config"
[ -f "$DIR/credentials" ] && . "$DIR/credentials"

# ---- logging with size-based rotation (launchd does not rotate for us) ----
LOG_FILE="$DIR/keepalive.log"
LOG_MAX_BYTES="${LOG_MAX_BYTES:-1048576}"  # rotate at 1 MB
LOG_KEEP="${LOG_KEEP:-3}"                  # keep keepalive.log.1 .. .3

log() {
  local line
  line="$(date '+%Y-%m-%d %H:%M:%S') $*"
  printf '%s\n' "$line"          # terminal / launchd stdout
  printf '%s\n' "$line" >> "$LOG_FILE"
}

rotate_log() {
  [ -f "$LOG_FILE" ] || return 0
  local size i
  size="$(stat -f%z "$LOG_FILE" 2>/dev/null || stat -c%s "$LOG_FILE" 2>/dev/null || echo 0)"
  [ "$size" -lt "$LOG_MAX_BYTES" ] && return 0
  rm -f "$LOG_FILE.$((LOG_KEEP + 1))"
  for ((i = LOG_KEEP; i >= 1; i--)); do
    [ -f "$LOG_FILE.$i" ] && mv -f "$LOG_FILE.$i" "$LOG_FILE.$((i + 1))"
  done
  mv -f "$LOG_FILE" "$LOG_FILE.1"
  log "log rotated (was ${size} bytes)"
}

# ---- allow only one instance (mkdir is atomic; no flock on macOS) ----
LOCK="$DIR/.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  find "$LOCK" -maxdepth 0 -mmin +5 -exec rm -rf {} + 2>/dev/null  # stale lock
  exit 0
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# ---- credentials ----
resolve_credentials() {
  PORTAL_USER="${PORTAL_USER:-}"
  PORTAL_PASS="${PORTAL_PASS:-}"
  if [ -z "$PORTAL_PASS" ] && command -v security >/dev/null 2>&1; then
    PORTAL_USER="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -a username -w 2>/dev/null || true)"
    PORTAL_PASS="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -a password -w 2>/dev/null || true)"
  fi
}

# ---- connectivity probe: online only if a probe endpoint answers with its expected body ----
is_online() {
  local pair url expect code body
  for pair in $CHECK_SPECS; do
    url="${pair%%|*}"
    expect="${pair#*|}"
    if [ "$expect" = "HTTP204" ]; then
      code="$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null)" || continue
      [ "$code" = "204" ] && return 0
    else
      body="$(curl -s -m 5 "$url" 2>/dev/null)" || continue
      case "$body" in *"$expect"*) return 0 ;; esac
    fi
  done
  return 1
}

# ---- tiny HTML helpers (no external parser needed) ----
attr_of() { # $1 = tag string, $2 = attribute name -> prints value (" or ' quoted)
  printf '%s' "$1" \
    | grep -oiE "[[:space:]]$2=[\"'][^\"']*[\"']" \
    | head -1 \
    | sed -E -e "s/^[[:space:]][^=]+=//" -e "s/^.//" -e "s/.\$//"
}

parse_form() { # $1 = html file; sets FORM_ACTION and FORM_ARGS[]
  local file="$1" formtag tag name type value val used_user=0 used_submit=0
  FORM_ACTION=""
  FORM_ARGS=()
  FORM_HAS_PASSWORD=0
  formtag="$(grep -oiE '<form[^>]*>' "$file" | head -1)"
  [ -n "$formtag" ] && FORM_ACTION="$(attr_of "$formtag" action)"
  while IFS= read -r tag; do
    [ -n "$tag" ] || continue
    name="$(attr_of "$tag" name)"
    type="$(attr_of "$tag" type)"
    value="$(attr_of "$tag" value)"
    [ -n "$name" ] || continue
    type="${type:-text}"
    case "$type" in
      password)
        val="$PORTAL_PASS"; FORM_HAS_PASSWORD=1 ;;
      hidden)
        val="$value" ;;  # keep even if empty — portals may require the field
      submit|image)
        # browsers send only the clicked submit; send the first one
        if [ "$used_submit" -eq 0 ]; then val="$value"; used_submit=1; else continue; fi ;;
      button|reset|file)
        continue ;;
      *)
        if [ -n "$PASS_FIELD" ] && [ "$name" = "$PASS_FIELD" ]; then
          val="$PORTAL_PASS"; FORM_HAS_PASSWORD=1
        elif [ -n "$USER_FIELD" ] && [ "$name" = "$USER_FIELD" ]; then
          val="$PORTAL_USER"
        elif [ -z "$value" ] && [ "$used_user" -eq 0 ] && [ -z "$USER_FIELD" ]; then
          val="$PORTAL_USER"; used_user=1
        else
          val="$value"
        fi ;;
    esac
    FORM_ARGS+=(--data-urlencode "$name=$val")
  done < <(tr '\n' ' ' < "$file" | grep -oiE '<input[^>]*>')
}

resolve_url() { # $1 = action (maybe relative), $2 = origin like https://host
  case "$1" in
    http://*|https://*) printf '%s' "$1" ;;
    //*)  printf '%s:%s' "${2%%://*}" "$1" ;;
    /*)   printf '%s%s' "$2" "$1" ;;
    *)    printf '%s/%s' "$2" "$1" ;;
  esac
}

do_login() {
  local tmp ck origin action kv j a rc
  local -a args=() extra=()
  tmp="$(mktemp)"; ck="$(mktemp)"
  if ! curl -s -m 10 -c "$ck" "$PORTAL_URL" -o "$tmp"; then
    rm -f "$tmp" "$ck"; return 1
  fi
  parse_form "$tmp"
  # Never submit a form that has no password field (e.g. pfSense serves a
  # "Disconnect" form while the session is alive) — avoids logging ourselves out.
  if [ "${FORM_HAS_PASSWORD:-0}" -eq 0 ] && [ -z "$LOGIN_ACTION" ]; then
    log "portal page has no login form (session still active or unexpected page) — skipping submit."
    rm -f "$tmp" "$ck"
    return 1
  fi
  origin="$(printf '%s' "$PORTAL_URL" | sed -E 's#^(https?://[^/]+).*$#\1#')"
  action="${LOGIN_ACTION:-$FORM_ACTION}"
  [ -n "$action" ] || action="$PORTAL_URL"
  action="$(resolve_url "$action" "$origin")"
  args+=(${FORM_ARGS[@]+"${FORM_ARGS[@]}"})
  for kv in $EXTRA_DATA; do args+=(--data-urlencode "$kv"); done

  if [ "$DRY_RUN" = "1" ]; then
    log "DRY RUN — would submit ($METHOD) to: $action"
    for ((j = 1; j < ${#args[@]}; j += 2)); do
      a="${args[$j]#--data-urlencode }"
      case "${a%%=*}" in
        *[Pp]ass*|*[Tt]oken*|*secret*|*csrf*) a="${a%%=*}=****" ;;
      esac
      log "  field: $a"
    done
    rm -f "$tmp" "$ck"
    return 0
  fi

  local resp err
  resp="$DIR/last-login-response.html"   # kept for debugging
  [ "$METHOD" = "GET" ] && extra=(-G)
  curl -s -m 15 -b "$ck" -c "$ck" -o "$resp" \
    ${extra[@]+"${extra[@]}"} ${args[@]+"${args[@]}"} "$action"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    err="$(tr '\n' ' ' < "$resp" | grep -oiE '<div[^>]*id="error-message"[^>]*>[^<]*' | sed -E 's/^[^>]*>//' | tr -s ' ')"
    if grep -qiE '<input[^>]*type=["'\'']password' "$resp"; then
      log "portal answered with the login form again — login NOT accepted.${err:+ error: $err}"
    elif [ -n "$err" ]; then
      log "portal response error: $err"
    fi
  fi
  rm -f "$tmp" "$ck"
  return $rc
}

# ---- first-run interactive setup: asks 4 questions, installs the scheduler ----
setup_interactive() {
  local u p mins
  read -r -p "Portal login page URL: " PORTAL_URL
  read -r -p "Portal username: " u
  read -r -s -p "Portal password: " p; echo
  read -r -p "Check every how many minutes? [1] " mins
  mins="${mins:-1}"
  SETUP_MINUTES="$mins"
  printf 'PORTAL_URL=%q\n' "$PORTAL_URL" > "$DIR/config"
  printf 'PORTAL_USER=%q\nPORTAL_PASS=%q\n' "$u" "$p" > "$DIR/credentials"
  chmod 600 "$DIR/config" "$DIR/credentials"
  log "config and credentials saved (chmod 600) in $DIR"
  if [ "${AMIGO_SKIP_INSTALL:-0}" != "1" ]; then
    install_scheduler "$mins"
  fi
}

install_scheduler() {
  local mins="$1"
  local secs=$(( mins * 60 ))
  if command -v launchctl >/dev/null 2>&1; then
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$HOME/Library/LaunchAgents/com.am-i-offline.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.am-i-offline</string>
  <key>ProgramArguments</key><array><string>$DIR/am-i-offline.sh</string></array>
  <key>StartInterval</key><integer>$secs</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>$DIR/launchd.err.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/com.am-i-offline" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.am-i-offline.plist"
    log "launchd agent 'com.am-i-offline' installed — runs every ${mins} min."
  elif command -v systemctl >/dev/null 2>&1; then
    mkdir -p "$HOME/.config/systemd/user"
    cat > "$HOME/.config/systemd/user/am-i-offline.service" <<EOF
[Unit]
Description=am-i-offline captive portal keepalive
After=network-online.target

[Service]
Type=oneshot
ExecStart=$DIR/am-i-offline.sh
EOF
    cat > "$HOME/.config/systemd/user/am-i-offline.timer" <<EOF
[Unit]
Description=Run am-i-offline every ${mins} min

[Timer]
OnBootSec=1min
OnUnitActiveSec=${mins}min
AccuracySec=5s

[Install]
WantedBy=timers.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now am-i-offline.timer
    log "systemd user timer 'am-i-offline.timer' installed — runs every ${mins} min."
  else
    log "no launchd/systemd found — add to crontab: */${mins} * * * * $DIR/am-i-offline.sh >> $DIR/keepalive.log 2>&1"
  fi
}

main() {
  rotate_log
  if [ -z "$PORTAL_URL" ]; then
    if [ -t 0 ]; then
      setup_interactive
      log "setup complete — checking every ${SETUP_MINUTES:-1} min. Log: $LOG_FILE"
      return 0
    fi
    log "PORTAL_URL not configured yet — idling (run this script once in a terminal to set up)."
    return 0
  fi
  if is_online; then
    log "online — nothing to do."
    return 0
  fi
  log "no internet detected (captive portal) — logging in at $PORTAL_URL ..."
  resolve_credentials
  # First interactive run with no credentials: offer the one-time setup inline
  # (under launchd/systemd stdin is not a tty, so we just log the error there).
  if { [ -z "$PORTAL_USER" ] || [ -z "$PORTAL_PASS" ]; } && [ -t 0 ] && [ -f "$DIR/setup-credentials.sh" ]; then
    log "no credentials yet — running one-time setup (setup-credentials.sh) ..."
    "$DIR/setup-credentials.sh"
    [ -f "$DIR/credentials" ] && . "$DIR/credentials"
    resolve_credentials
  fi
  if [ -z "$PORTAL_USER" ] || [ -z "$PORTAL_PASS" ]; then
    log "ERROR: no credentials found (checked $DIR/credentials and Keychain '$KEYCHAIN_SERVICE') — run setup-credentials.sh once."
    return 1
  fi
  if [ "$DRY_RUN" = "1" ]; then
    do_login
    return 0
  fi
  if do_login; then
    sleep 2
    if is_online; then
      log "login successful — back online."
    else
      log "still offline 2s after submit — retrying once."
      if do_login; then
        sleep 3
        if is_online; then
          log "login successful — back online."
        else
          log "still offline after retry — check credentials and portal response above."
        fi
      else
        log "retry request failed."
      fi
    fi
  else
    log "login request failed."
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main
fi
