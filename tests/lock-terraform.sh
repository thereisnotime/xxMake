#!/usr/bin/env bash
# `make unlock` against a real stale lock. tests/terraform-lock/state_server.py
# is a tiny http state backend; an apply that waits at its approval prompt
# takes the lock and gets killed with SIGKILL, so the lock stays behind like
# after a crashed CI job. Then `make unlock` has to find and clear it.
#
#   TF_BIN=terraform tests/lock-terraform.sh
#   TF_BIN=tofu      tests/lock-terraform.sh
#
# Needs python3 and curl. Runs in a throwaway copy.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
: "${TF_BIN:?set TF_BIN to terraform or tofu}"
export TF_BIN NO_COLOR=1 CONFIRM='' TF_AUTO_APPROVE=''

work=$(mktemp -d -t xxmake-lock.XXXXXXXX)
server_pid='' holder_pid=''
cleanup() {
  [ -n "$holder_pid" ] && kill -9 "$holder_pid" 2>/dev/null || true
  [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null || true
  [ -n "$work" ] && [ -d "$work" ] && rm -rf -- "$work"
}
trap cleanup EXIT
cp -r "$repo/tests/terraform-lock/." "$work/"
cp "$repo/terraform/Makefile" "$work/Makefile"
cd "$work"

step() { printf '\n######## make %s\n' "$*"; make --no-print-directory "$@"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if make --no-print-directory "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}

port=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -I state_server.py "$port" 2> server.log &
server_pid=$!
base="http://127.0.0.1:$port"
export TF_HTTP_ADDRESS="$base/state" TF_HTTP_LOCK_ADDRESS="$base/lock" TF_HTTP_UNLOCK_ADDRESS="$base/lock"
lock_status() { curl -s -o /dev/null -w '%{http_code}' "$base/lock"; }
for _ in $(seq 50); do curl -s -o /dev/null "$base/state" && break; sleep 0.1; done

# An apply that waits for "yes" on a FIFO holds the lock; SIGKILL leaves it stale.
hold_stale_lock() {
  rm -f fifo; mkfifo fifo
  "$TF_BIN" apply -input=true < fifo > holder.log 2>&1 &
  holder_pid=$!
  exec 3> fifo
  for _ in $(seq 100); do [ "$(lock_status)" = 200 ] && break; sleep 0.2; done
  [ "$(lock_status)" = 200 ] || { cat holder.log; fail "apply did not take the lock"; }
  kill -9 "$holder_pid"; wait "$holder_pid" 2>/dev/null || true; holder_pid=
  exec 3>&-
  [ "$(lock_status)" = 200 ] || fail "lock vanished with the holder, so it is not stale"
}

step init
step unlock | tee unlock.log
grep -q 'No lock found' unlock.log || fail "unlock found a lock where there is none"

# Auto-detected ID.
hold_stale_lock
must_fail "unlock asks for confirmation" unlock
[ "$(lock_status)" = 200 ] || fail "unlock without CONFIRM removed the lock"
step unlock CONFIRM=yes | tee unlock.log
grep -q 'Lock ID: ' unlock.log || fail "unlock did not report the lock ID"
[ "$(lock_status)" = 204 ] || fail "lock still held after make unlock"
step plan
[ -f tfplan ] || fail "plan after unlock did not run"

# Explicit ID.
hold_stale_lock
id=$(curl -s "$base/lock" | python3 -I -c 'import json, sys; print(json.load(sys.stdin)["ID"])')
step unlock "$id" CONFIRM=yes
[ "$(lock_status)" = 204 ] || fail "lock still held after make unlock $id"

step apply
step destroy TF_AUTO_APPROVE=true
step clean CONFIRM=yes
printf '\nAll %s unlock checks passed.\n' "$TF_BIN"
