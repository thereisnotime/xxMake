#!/usr/bin/env bash
# Smoke test for terraform/Makefile against the provider-free fixture in
# tests/terraform. Runs in a throwaway copy, so no state lands in the repo.
#
#   TF_BIN=terraform tests/smoke-terraform.sh
#   TF_BIN=tofu      tests/smoke-terraform.sh
#
# The SOPS part needs sops and age-keygen. It is skipped when they are
# missing, unless SOPS_SMOKE=required (CI sets that).
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
: "${TF_BIN:?set TF_BIN to terraform or tofu}"
export TF_BIN NO_COLOR=1 CONFIRM=
unset SOPS_AGE_KEY_FILE SOPS_AGE_KEY SOPS_AGE_SSH_PRIVATE_KEY_FILE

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
out() { "$TF_BIN" output -raw "$1"; }

# --- core flow -------------------------------------------------------------
step init
step fmt-check
step validate
must_fail "plan-md without a saved plan" plan-md
step plan
[ -f tfplan ] || fail "plan did not write tfplan"
step plan-md > plan.md
grep -q '^\*\*'"$TF_BIN"' plan:\*\* 3 to create, 0 to update, 0 to replace, 0 to delete' plan.md || { cat plan.md; fail "plan-md summary"; }
# shellcheck disable=SC2016 # backticks are Markdown here
grep -q '^| create | `module.echo.terraform_data.echo` |$' plan.md || fail "plan-md table"
grep -q '<details><summary>Full plan</summary>' plan.md || fail "plan-md details block"
step plan-md PLAN_MD=plan2.md
grep -q 'module.echo.terraform_data.echo' plan2.md || fail "PLAN_MD=file"
rm -f plan.md plan2.md
step apply
[ ! -f tfplan ] || fail "apply did not remove tfplan"
step output
[ "$(out secret)" = "not-set" ] || fail "secret changed without any SOPS file"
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

# --- SOPS --------------------------------------------------------------------
if ! command -v sops >/dev/null 2>&1 || ! command -v age-keygen >/dev/null 2>&1; then
  [ "${SOPS_SMOKE:-}" = required ] && fail "sops/age-keygen not installed"
  echo "sops or age-keygen missing, skipping the SOPS checks"
else
  step sops-files > files.log
  grep -q "No SOPS files found" files.log || fail "sops-files found files in a clean fixture"
  must_fail "SOPS_DECRYPT=true without encrypted files" plan SOPS_DECRYPT=true

  # Throwaway keys, generated per run and deleted with $work.
  age-keygen -o "$work/key.txt" 2>/dev/null
  age-keygen -o "$work/wrong.txt" 2>/dev/null
  pub=$(age-keygen -y "$work/key.txt")
  cat > .sops.yaml <<EOF
creation_rules:
  - path_regex: (\.sops\.tfvars|\.env\.sops)$
    age: $pub
EOF
  # .env with a ~ path, read with HOME pointed at the work dir.
  printf 'SOPS_AGE_KEY_FILE=~/key.txt\n' > .env

  printf 'secret = "from-sops-tfvars"\n' > secrets.sops.tfvars
  HOME=$work step sops-encrypt secrets.sops.tfvars
  grep -q '"sops"' secrets.sops.tfvars || fail "secrets.sops.tfvars is not encrypted"
  grep -q 'from-sops-tfvars' secrets.sops.tfvars && fail "plain text left in the encrypted file"
  HOME=$work must_fail "sops-encrypt refuses an encrypted file" sops-encrypt secrets.sops.tfvars
  HOME=$work step sops-check

  # From here on use an absolute key path (HOME must stay real for the binaries).
  printf 'SOPS_AGE_KEY_FILE=%s\n' "$work/key.txt" > .env
  step sops-check
  step sops-files > files.log
  grep -q '^ok secrets.sops.tfvars' files.log || fail "sops-files does not list the file"
  must_fail "sops-decrypt asks for confirmation" sops-decrypt secrets.sops.tfvars
  step sops-decrypt secrets.sops.tfvars CONFIRM=yes > decrypt.log
  grep -q from-sops-tfvars decrypt.log || fail "sops-decrypt output"
  rm -f files.log decrypt.log

  tmpbase=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
  before=$(find "$tmpbase" -maxdepth 1 -name 'xxmake-sops.*' 2>/dev/null | wc -l)

  step plan 2>&1 | tee plan.log
  grep -q "decrypted secrets in plain text" plan.log || fail "no plan-file warning"
  # The secret is in the plan (the JSON even holds it), but never in plan-md.
  step plan-md PLAN_MD=plan.md
  grep -q 'terraform_data.secret' plan.md || fail "plan-md misses the secret resource"
  if grep -q from-sops-tfvars plan.md; then fail "plan-md leaked the SOPS secret"; fi
  rm -f plan.md
  step apply
  [ "$(out secret)" = "from-sops-tfvars" ] || fail "saved plan did not pick up the SOPS tfvars"

  # Interactive path (no saved plan) goes through the wrapper as well.
  step taint terraform_data.smoke
  step apply TF_AUTO_APPROVE=true
  [ "$(out secret)" = "from-sops-tfvars" ] || fail "apply without a plan lost the SOPS tfvars"

  after=$(find "$tmpbase" -maxdepth 1 -name 'xxmake-sops.*' 2>/dev/null | wc -l)
  [ "$before" = "$after" ] || fail "decrypted temp dir left behind in $tmpbase"

  # Wrong and missing keys.
  must_fail "wrong key with SOPS_DECRYPT=true" plan SOPS_DECRYPT=true SOPS_AGE_KEY_FILE="$work/wrong.txt"
  must_fail "missing key with SOPS_DECRYPT=true" plan SOPS_DECRYPT=true SOPS_AGE_KEY_FILE="$work/nope.txt"
  must_fail "sops-check with the wrong key" sops-check SOPS_AGE_KEY_FILE="$work/wrong.txt"
  step plan SOPS_AGE_KEY_FILE="$work/wrong.txt" 2>&1 | tee auto.log
  grep -q "Continuing without it" auto.log || fail "auto mode did not warn about the wrong key"
  rm -f tfplan

  # Encrypted dotenv (TF_VAR_* exported from memory), with the tfvars switched off.
  printf 'TF_VAR_secret=from-sops-dotenv\n' > .env.sops
  step sops-encrypt .env.sops
  grep -q '^sops_version=' .env.sops || fail ".env.sops is not encrypted"
  step apply TF_AUTO_APPROVE=true SOPS_VAR_FILES=
  [ "$(out secret)" = "from-sops-dotenv" ] || fail ".env.sops did not provide TF_VAR_secret"

  # SOPS_DECRYPT=false ignores everything.
  step apply TF_AUTO_APPROVE=true SOPS_DECRYPT=false
  [ "$(out secret)" = "not-set" ] || fail "SOPS_DECRYPT=false still decrypted"

  step destroy TF_AUTO_APPROVE=true
fi

step clean CONFIRM=yes
[ ! -d .terraform ] || fail "clean left .terraform"
printf '\nAll %s smoke checks passed.\n' "$TF_BIN"
