# Pure shell, zero Nix dependency: all configuration comes through
# NASCHECK_* environment variables (injected by the facade at build time).
# Standalone test: bash nas-check.sh pool
# Usage:
#   nas-check [-n] [group]   group: all (default) | netdata | pool | services | snapraid
#   nas-check help            usage
#   nas-check list            available groups
# The -n flag overrides the send policy for THIS invocation only
# (default: NASCHECK_NOTIFY, i.e. the services.nasCheck.notify option).
# Exit codes: 0 clear, 1 problems, 2 unknown group/usage.

set -uo pipefail
problems=()
NETDATA_URL="${NASCHECK_NETDATA_URL:-http://127.0.0.1:19999}"
POOL_MOUNT="${NASCHECK_POOL_MOUNT:-/mnt/mergerfs}"
POOL_WARN="${NASCHECK_POOL_WARN:-85}"
POOL_CRIT="${NASCHECK_POOL_CRIT:-95}"
SNAPRAID_UNIT="${NASCHECK_SNAPRAID_UNIT:-snapraidd}"
TOPIC="${NASCHECK_TOPIC:-nas-monitoring}"
SEND="${NASCHECK_SEND:-}"        # path to the ntfy-send wrapper (always exported)
NOTIFY="${NASCHECK_NOTIFY:-0}"   # send policy (facade `notify` option)
CHECKS="${NASCHECK_CHECKS:-netdata pool services snapraid}"  # groups run by `all`
HOURS="${NASCHECK_JOURNAL_HOURS:-24}"  # journal inspection window
BACKUPS="${NASCHECK_BACKUPS:-/mnt/mergerfs/server/backups}"
SMART_DISKS="${NASCHECK_SMART_DISKS:-}"
SMART_STATE="${NASCHECK_SMART_STATE:-/var/lib/nas-check}"
host=$(hostname -s)

usage() {
  cat >&2 <<'EOF'
usage: nas-check [-n] [group]

group    all (default) | netdata | pool | services | snapraid
         all           full digest — runs only the groups configured
                       on this host (`checks` option)
         netdata       netdata alive + active WARNING/CRITICAL alarms
         pool          mergerfs mount fill level (poolMount)
         services      systemd units in failed state
         snapraid      snapraidd errors in the journal
                       (window: journalHours, default 24h)
		 backups       state backup grid present and fresh (per job)

-n       send the ntfy notification for this invocation
         (default: this host's services.nasCheck.notify option)

help     this help
list     groups available on this host (per `checks`)

Exit codes: 0 = all clear, 1 = problems, 2 = invalid usage
EOF
}

# ─── Parse arguments (flag and group are combinable: `nas-check -n pool`) ───
group="all"
while [ $# -gt 0 ]; do
  case "$1" in
    -n|--notify) NOTIFY=1 ;;
	all|netdata|pool|services|snapraid|backups|smart) group="$1" ;;
    help|-h|--help) usage; exit 0 ;;
    list) echo "available groups: all $CHECKS"; exit 0 ;;
    *) usage; exit 2 ;;
  esac
  shift
done

# ─── Single notification gateway ───
# No-op unless BOTH the wrapper exists AND notify is on (option or -n):
# sending is an explicit decision, never a side effect of running a command.
notify() { # $1 priority
  { [ -n "$SEND" ] && [ "$NOTIFY" = 1 ]; } || return 0
  NTFY_TITLE="$notify_title" "$SEND" "$TOPIC" "$1" <<<"$notify_body"
}

# ─── check: netdata (alive + active WARNING/CRITICAL alarms) ───
check_netdata() {
  local alarms_json active
  if ! alarms_json=$(curl -fs --max-time 10 "$NETDATA_URL/api/v1/alarms" 2>/dev/null); then
    problems+=("netdata does not respond on $NETDATA_URL")
    return
  fi
  command -v jq >/dev/null || { problems+=("netdata: jq not found in PATH — alarm check degraded"); return; }
  active=$(jq -r \
    '.alarms | to_entries
     | map(select(.value.status == "WARNING" or .value.status == "CRITICAL"))
     | .[] | "\(.value.status): \(.value.name) @ \(.value.chart)"' \
    <<<"$alarms_json")
  if [ -n "$active" ]; then
    local n_alarms
    n_alarms=$(printf '%s\n' "$active" | wc -l)
    # The detail must live INSIDE the problem entry: only `problems`
    # reaches the digest body (check stdout is journal-only). The
    # 2026-12-04 digest said "1 active netdata alarms" with no name and
    # the diagnosis had to be done by hand from the daemon log.
    problems+=("netdata: $n_alarms active alarm(s): $(printf '%s; ' $active | sed 's/; $//')")
    printf '%s\n' "$active"
  else
    echo "netdata: OK — no active alarms"
  fi
}

# ─── check: SATA link quality — daily UDMA_CRC delta per disk ───
# Absolute counters are meaningless for alerting (disk2 keeps its 32
# forever — incident 2026-11-18/20). The SIGNAL is a delta since the
# previous digest: (re)mounting a degraded cable/contact shows up here
# within 24h. Bonus side effect: a disk that cannot be read (absent,
# dead) is reported too — with nofail mounts, the digest becomes the
# daily presence check of the whole array.
check_smart() {
  if [ -z "$SMART_DISKS" ]; then
    echo "smart: OK — no disks configured, check skipped"
    return
  fi
  local dev label crc prev new_state=""
  mkdir -p "$SMART_STATE"
  local state_file="$SMART_STATE/crc.state"
  for dev in $SMART_DISKS; do
    label=$(basename "$dev")
    crc=$(smartctl -A "$dev" 2>/dev/null | awk '$1 == 199 {print $10 + 0}')
    if [ -z "$crc" ]; then
      problems+=("smart: cannot read CRC counter of $label (absent disk?)")
      continue
    fi
    prev=$(awk -v l="$label" '$1 == l {print $2}' "$state_file" 2>/dev/null)
    if [ -n "$prev" ] && [ "$crc" -gt "$prev" ]; then
      problems+=("smart: +$((crc - prev)) UDMA_CRC on $label — SATA link/cable degrading")
    fi
    new_state="$new_state$label $crc
"
  done
  # New baseline for tomorrow's delta (nv: atomic as we can get in sh)
  if [ -n "$new_state" ]; then
    printf '%s' "$new_state" > "$state_file.new" && mv "$state_file.new" "$state_file"
  fi
  [ ${#problems[@]} -eq 0 ] && echo "smart: OK — no CRC growth on $(printf '%s ' $SMART_DISKS | wc -w) disk(s)"
 }

# ─── check: pool fill level (the data invariant) ───
check_pool() {
  local pool_pct
  pool_pct=$(df --output=pcent "$POOL_MOUNT" 2>/dev/null | tail -n1 | tr -dc '0-9')
  if [ -z "$pool_pct" ]; then
    problems+=("cannot read mount $POOL_MOUNT")
    return
  fi
  if [ "$pool_pct" -ge "$POOL_CRIT" ]; then
    problems+=("pool $POOL_MOUNT at $pool_pct% (critical)")
  elif [ "$pool_pct" -ge "$POOL_WARN" ]; then
    problems+=("pool $POOL_MOUNT at $pool_pct%")
  else
    echo "pool: OK — $POOL_MOUNT at $pool_pct%"
  fi
}

# ─── check: failed systemd units (complements OnFailure) ───
check_services() {
  local failed_units
  failed_units=$(systemctl list-units --state=failed --plain --no-legend | awk '{print $1}')
  if [ -n "$failed_units" ]; then
    problems+=("failed units: $(printf '%s, ' $failed_units | sed 's/, $//')")
  else
    echo "services: OK — no failed units"
  fi
}

# ─── check: snapraidd errors over the journal window ───
check_snapraid() {
  local snap_errors
  # 'failed to save config' = the daemon cannot persist its state into the
  # NixOS-generated config (immutable store symlink). Benign: the maintenance
  # schedule is recomputed from config at each start. Excluded to avoid a
  # daily false positive; every new benign line must earn its place here.
  snap_errors=$(journalctl -u "$SNAPRAID_UNIT" --since "$HOURS hours ago" 2>/dev/null \
    | grep -viE 'failed to save config' \
    | grep -ciE 'error|fail|exception' || true)
  if [ "${snap_errors:-0}" -gt 0 ]; then
    problems+=("$snap_errors snapraidd errors (${HOURS}h)")
  else
    echo "snapraid: OK — no errors in the last ${HOURS}h"
  fi
}

# ─── check: state backups fresh (the silent-killer check) ───
# A backup job that quietly stops producing is worse than no backup:
# the grid LOOKS healthy. Digest turns absence into a signal.
check_backups() {
  local job newest age_h
  if [ ! -d "$BACKUPS" ]; then
    problems+=("backup root $BACKUPS not found")
    return
  fi
  for job in "$BACKUPS"/*; do
    [ -d "$job" ] || continue
    newest=$(ls -1 "$job/daily"/*.dump 2>/dev/null | sort | tail -1)
    if [ -z "$newest" ]; then
      problems+=("backup: no dump for $(basename "$job")")
    else
      age_h=$(( ($(date +%s) - $(stat -c %Y "$newest")) / 3600 ))
      # 26h = one full cycle + 2h tolerance (Persistent timer may run late)
      [ "$age_h" -gt 26 ] && problems+=("backup: $(basename "$job") last dump ${age_h}h old")
    fi
  done
  echo "backups: OK — grid present and fresh"
 }

# ─── Run ───
case "$group" in
  netdata|pool|services|snapraid|backups|smart)
    # Capture the check output for the -n notification. The check runs in
    # the current shell (no subshell) so the `problems` array keeps its
    # findings; output goes to a temp file, then is displayed locally.
    out=$(mktemp)
    "check_$group" >"$out" 2>&1
    cat "$out"
    if [ ${#problems[@]} -gt 0 ]; then
      printf '⚠ %s\n' "${problems[@]}"
      notify_title="$host: $group — ${#problems[@]} problem(s)"
      notify_body="$(cat "$out")
$(printf '%s\n' "${problems[@]}")"
      notify high
      rm -f "$out"
      exit 1
    fi
    notify_title="$host: $group OK"
    notify_body="$(cat "$out")"
    notify min
    rm -f "$out"
    exit 0
    ;;
  all)
    # Only the groups configured on this host (facade `checks` option);
    # the digest adapts to what this host actually runs.
    for check in $CHECKS; do
      "check_$check"
    done
    ;;
  *)
    usage; exit 2
    ;;
esac

# ─── Full digest ───

if [ ${#problems[@]} -eq 0 ]; then
  pool_pct=$(df --output=pcent "$POOL_MOUNT" 2>/dev/null | tail -n1 | tr -dc '0-9')
  summary="✅ $host OK — sync ✓ SMART: OK · pool ${pool_pct:-?}% · services ✓"
  echo "$summary"
  notify_title="$host: all is OK"
  notify_body="$summary"
  notify min
  exit 0
else
  summary="⚠ $host: ${#problems[@]} problem(s)"
  body=$(printf '%s\n' "${problems[@]}")
  echo "$summary"
  echo "$body"
  notify_title="$summary"
  notify_body="$body"
  if printf '%s\n' "${problems[@]}" | grep -q "does not respond"; then
    notify_title="$host: monitoring is DOWN"
    notify urgent
  else
    notify high
  fi
  exit 1
fi
