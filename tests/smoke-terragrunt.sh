#!/usr/bin/env bash
# Smoke test for terraform/Makefile with TF_BIN=terragrunt, against the
# two-unit fixture in tests/terragrunt (network <- app). Runs in a throwaway
# copy, so no state or .terragrunt-cache lands in the repo.
#
#   TG_TF_PATH=terraform tests/smoke-terragrunt.sh
#   TG_TF_PATH=tofu      tests/smoke-terragrunt.sh
#
# Needs terragrunt (>= 0.80) on PATH; TG_TF_PATH picks the binary it wraps.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
command -v terragrunt >/dev/null 2>&1 || { echo "terragrunt is not on PATH" >&2; exit 1; }
export TF_BIN=terragrunt NO_COLOR=1 TG_NO_COLOR=true CONFIRM='' TF_AUTO_APPROVE=''
export TG_TF_PATH=${TG_TF_PATH:-tofu}

work=$(mktemp -d -t xxmake-tg.XXXXXXXX)
cleanup() { [ -n "$work" ] && [ -d "$work" ] && rm -rf -- "$work"; }
trap cleanup EXIT
cp -r "$repo/tests/terragrunt/." "$work/"
for dir in "$work" "$work/network" "$work/app"; do cp "$repo/terraform/Makefile" "$dir/Makefile"; done
cd "$work"

step() { printf '\n######## make %s\n' "$*"; make --no-print-directory "$@"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if make --no-print-directory "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}

step req

# --- single unit -------------------------------------------------------------
cd "$work/network"
step init
step validate
step plan
[ -f tfplan ] || fail "plan did not write tfplan in the unit"
step plan-md > plan.md
# shellcheck disable=SC2016 # backticks are Markdown here
grep -q '| create | `terraform_data.network` |' plan.md || fail "plan-md table"
step apply
[ ! -f tfplan ] || fail "apply did not remove tfplan"
[ "$(terragrunt run -- output -raw name 2>/dev/null)" = "xxmake-network" ] || fail "output after apply"
step output
step state
step plan-destroy
step apply
[ -z "$(terragrunt run -- state list 2>/dev/null)" ] || fail "destroy plan left resources behind"
step version

# --- run-all ------------------------------------------------------------------
cd "$work"
step run-all init
step run-all validate
step run-all plan 2>&1 | tee runall.log
grep -q 'app-on-mocked-network' runall.log || fail "run-all plan did not plan the app unit with mocked outputs"
must_fail "run-all apply without CONFIRM" run-all apply
must_fail "run-all destroy without CONFIRM" run-all destroy
must_fail "run-all without a command" run-all
must_fail "run-all without terragrunt" run-all plan TF_BIN=tofu

# No TF_AUTO_APPROVE: terragrunt must not add -auto-approve, so the binary asks
# per unit; answering "no" leaves everything untouched.
printf '\n######## make run-all apply CONFIRM=yes (answer no)\n'
printf 'y\nno\nno\n' | make --no-print-directory run-all apply CONFIRM=yes > noapprove.log 2>&1 || true
grep -qiE 'Apply cancelled|Do you want to perform these actions' noapprove.log || { cat noapprove.log; fail "apply was not interactive without TF_AUTO_APPROVE"; }
[ -z "$(cd network && terragrunt run -- state list 2>/dev/null)" ] || fail "apply ran without approval"

step run-all apply CONFIRM=yes TF_AUTO_APPROVE=true
[ "$(cd app && terragrunt run -- output -raw name 2>/dev/null)" = "app-on-xxmake-network" ] || fail "app did not get the real network output"
step run-all output
step run-all destroy CONFIRM=yes TF_AUTO_APPROVE=true
[ -z "$(cd app && terragrunt run -- state list 2>/dev/null)" ] || fail "run-all destroy left resources behind"

printf '\nAll terragrunt (%s) smoke checks passed.\n' "$TG_TF_PATH"
