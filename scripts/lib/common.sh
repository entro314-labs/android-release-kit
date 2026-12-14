#!/usr/bin/env bash
# Shared helpers for every script in scripts/. Source it; never execute it.
# Bash 3.2 compatible (macOS /bin/bash): no associative arrays, no ${var,,}, guard empty arrays.

[[ -n "${_COMMON_SH:-}" ]] && return 0
_COMMON_SH=1

if [[ -t 2 ]]; then _B=$'\033[1m'; _R=$'\033[31m'; _G=$'\033[32m'; _Y=$'\033[33m'; _N=$'\033[0m'
else _B=""; _R=""; _G=""; _Y=""; _N=""; fi

# All output goes to stderr so functions used in $(…) return only their value on stdout.
log()  { printf '%s==>%s %s\n' "$_B" "$_N" "$*" >&2; }
ok()   { printf '%s ok %s %s\n' "$_G" "$_N" "$*" >&2; }
warn() { printf '%swarn%s %s\n' "$_Y" "$_N" "$*" >&2; }
die()  { printf '%sFAIL%s %s\n' "$_R" "$_N" "$*" >&2; exit 1; }

need_cmd() { local c; for c in "$@"; do command -v "$c" >/dev/null 2>&1 || die "required command not found: $c"; done; }

# contains HAYSTACK NEEDLE — capture-then-match; never `cmd | grep -q` under pipefail (SIGPIPE race).
contains() { [[ "$1" == *"$2"* ]]; }

# load_env FILE — KEY=VALUE lines; exported variables already set by the caller win.
# Strips CR (${v%$'\r'}, not ${v%\r}, which strips a literal "r") and one level of quotes.
load_env() {
  local file="$1" line key val
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    [[ "$line" == *=* ]] || die "$file: not KEY=VALUE: $line"
    key="${line%%=*}"; key="${key#export }"; key="${key//[[:space:]]/}"
    val="${line#*=}"
    [[ "$val" == \"*\" || "$val" == \'*\' ]] && val="${val:1:${#val}-2}"
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "$file: bad key: $key"
    if [[ -z "${!key:-}" ]]; then export "$key=$val"; fi
  done < "$file"
}

# require_vars NAME... — die listing every unset/empty variable at once.
require_vars() {
  local v missing=()
  for v in "$@"; do [[ -n "${!v:-}" ]] || missing+=("$v"); done
  (( ${#missing[@]} == 0 )) || die "missing configuration: ${missing[*]}"
}

# json_get FILE KEY — top-level string/number field of a JSON file, empty when absent.
json_get() { python3 -c 'import json,sys; v=json.load(open(sys.argv[1])).get(sys.argv[2], ""); print(v if isinstance(v, (str, int)) else "")' "$1" "$2"; }

# norm_fp FINGERPRINT — upper-case hex without colons or spaces, for comparing certificate digests.
norm_fp() { printf '%s' "$1" | tr -d ': ' | tr '[:lower:]' '[:upper:]'; }

# Validate before building in CI and again before opening a Play edit.
play_status() {
  local status="$1" rollout="$2"
  if [[ -n "$rollout" ]]; then
    python3 -c 'import sys; f=float(sys.argv[1]); sys.exit(0 if 0 < f < 1 else 1)' "$rollout" 2>/dev/null \
      || die "--rollout must be a fraction between 0 and 1 (exclusive): $rollout"
    status="${status:-inProgress}"
  fi
  status="${status:-completed}"
  case "$status" in
    completed|draft) [[ -z "$rollout" ]] || die "--rollout needs --status inProgress or halted" ;;
    inProgress|halted) [[ -n "$rollout" ]] || die "--status $status needs --rollout" ;;
    *) die "bad --status: $status (completed|draft|inProgress|halted)" ;;
  esac
  printf '%s' "$status"
}
