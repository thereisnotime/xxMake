#!/usr/bin/env bash
# Smoke test for terraform/Makefile against the provider-free fixture in
# tests/terraform. Runs in a throwaway copy, so no state lands in the repo.
#
#   TF_BIN=terraform tests/terraform-smoke.sh
#   TF_BIN=tofu      tests/terraform-smoke.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
: "${TF_BIN:?set TF_BIN to terraform or tofu}"
export TF_BIN NO_COLOR=1 CONFIRM=

work=$(mktemp -d -t xxmake-smoke.XXXXXXXX)
cleanup() { [ -n "$work" ] && [ -d "$work" ] && rm -rf -- "$work"; }
trap cleanup EXIT
cp -r "$repo/tests/terraform/." "$work/"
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

# --- core flow -------------------------------------------------------------
step init
step fmt-check
step validate
step plan
[ -f tfplan ] || fail "plan did not write tfplan"
step apply
[ ! -f tfplan ] || fail "apply did not remove tfplan"
step output
step ws-new smoke
step ws
step ws-select default
step state
step state-show terraform_data.smoke
step taint terraform_data.smoke
step untaint terraform_data.smoke
step taintm echo
step untaintm module.echo
step tplan terraform_data.smoke
step apply
step plan-destroy
step apply
[ -z "$("$TF_BIN" state list)" ] || fail "destroy plan left resources behind"

must_fail "typo target errors" nosuchtarget
must_fail "taint without an address errors" taint
must_fail "mvstate wants two arguments" mvstate only-one
must_fail "clean asks for confirmation" clean

step clean CONFIRM=yes
[ ! -d .terraform ] || fail "clean left .terraform"
printf '\nAll %s smoke checks passed.\n' "$TF_BIN"
