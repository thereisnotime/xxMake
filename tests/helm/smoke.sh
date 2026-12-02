#!/usr/bin/env bash
# Smoke test for helm/Makefile against the chart in tests/helm/chart. Runs in
# a throwaway copy, so nothing lands in the repo.
#
#   tests/helm/smoke.sh                                   # offline targets only
#   KUBECONFIG=... KUBE_CONTEXT=kind-x tests/helm/smoke.sh  # plus the cluster flow
#
# Optional environment:
#   HELM_BIN              helm binary (default: helm)
#   KUBE_CONTEXT          run the cluster flow against this context
#   CHART_REGISTRY        push the package there (e.g. localhost:5000/charts)
#   HELM_REGISTRY_ARGS    extra flags for push/registry-login (e.g. --plain-http)
#   CONTAINER_ENGINE      podman or docker, for kubeconform
#   SMOKE_REQUIRE         space-separated parts that must not be skipped:
#                         sops cluster diff push (CI sets all of them)
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
export NO_COLOR=1 CONFIRM=
export HELM_BIN=${HELM_BIN:-helm}
unset SOPS_AGE_KEY_FILE SOPS_AGE_KEY SOPS_AGE_SSH_PRIVATE_KEY_FILE
ctx=${KUBE_CONTEXT:-}
unset KUBE_CONTEXT

work=$(mktemp -d -t xxmake-helm-smoke.XXXXXXXX)
# Keys live outside the chart dir, like they would in a real project.
keys=$(mktemp -d -t xxmake-helm-keys.XXXXXXXX)
cleanup() { rm -rf -- "$work" "$keys"; }
trap cleanup EXIT
cp -r "$repo/tests/helm/chart/." "$work/"
cp "$repo/tests/helm/values-upgrade.yaml" "$work/"
cp "$repo/helm/Makefile" "$work/Makefile"
cd "$work"

step() { printf '\n######## make %s\n' "$*"; make --no-print-directory "$@"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if make --no-print-directory "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}
required() { [[ " ${SMOKE_REQUIRE:-} " == *" $1 "* ]]; }
skip() { required "$1" && fail "$1 part is required but $2"; echo "SKIP $1: $2"; }

# --- offline -----------------------------------------------------------------
step version
step req || echo "(req reported missing tools, carrying on)"
step deps
step lint
step template > rendered.yaml
grep -q 'kind: Deployment' rendered.yaml || fail "template did not render the deployment"
grep -q 'name: xxmake-smoke' rendered.yaml || fail "release name not taken from Chart.yaml"
step template OUT=rendered
[ -f rendered/xxmake-smoke/templates/deployment.yaml ] || fail "template OUT=rendered wrote nothing"
step template VALUES_FILES=values-upgrade.yaml > upgraded.yaml
grep -q 'replicas: 2' upgraded.yaml || fail "VALUES_FILES was not applied"
step kubeconform
step package
ls dist/xxmake-smoke-0.1.0.tgz >/dev/null || fail "package did not write dist/xxmake-smoke-0.1.0.tgz"

must_fail "typo target errors" nosuchtarget
must_fail "sops-edit without a file errors" sops-edit
must_fail "rollback takes at most one revision" rollback 1 2 KUBE_CONTEXT=unused
must_fail "clean asks for confirmation" clean
must_fail "push without CHART_REGISTRY" push CHART_REGISTRY=
for t in diff dry-run install rollback uninstall status history values manifest test; do
  must_fail "$t refuses to run without KUBE_CONTEXT" "$t" KUBE_CONTEXT=
done
# A hung API server: HELM_CMD_TIMEOUT stops helm and says why.
printf '#!/bin/sh\nsleep 30\n' > "$keys/slowhelm"
chmod +x "$keys/slowhelm"
if make --no-print-directory status KUBE_CONTEXT=unused HELM_BIN="$keys/slowhelm" HELM_CMD_TIMEOUT=1s > slow.log 2>&1; then
  fail "status did not time out"
fi
grep -q 'did not finish within 1s' slow.log || fail "no timeout message: $(cat slow.log)"
rm -f slow.log

# --- update-self -------------------------------------------------------------
mkdir -p upd/release upd/project
cp Makefile upd/project/Makefile
sed 's/^MAKE_VERSION := .*/MAKE_VERSION := 9.9.9/' Makefile > upd/release/helm.Makefile
(cd upd/release && sha256sum helm.Makefile > SHA256SUMS)
rel="file://$work/upd/release"
cur=$(grep -m1 '^MAKE_VERSION := ' Makefile)
printf 'deadbeef  helm.Makefile\n' > upd/release/BADSUMS
mv upd/release/SHA256SUMS upd/release/GOODSUMS
must_fail "update-self fails closed without SHA256SUMS" -C upd/project update-self MAKE_RELEASE_URL="$rel"
cp upd/release/BADSUMS upd/release/SHA256SUMS
must_fail "update-self fails closed on a checksum mismatch" -C upd/project update-self MAKE_RELEASE_URL="$rel"
grep -q "^$cur\$" upd/project/Makefile || fail "update-self changed the file after a failed check"
printf '%s  other.Makefile\n' "$(cut -d' ' -f1 upd/release/GOODSUMS)" > upd/release/SHA256SUMS
must_fail "update-self fails closed without a line for the asset" -C upd/project update-self MAKE_RELEASE_URL="$rel"
cp upd/release/GOODSUMS upd/release/SHA256SUMS
step -C upd/project update-self MAKE_RELEASE_URL="$rel"
grep -q '^MAKE_VERSION := 9.9.9$' upd/project/Makefile || fail "update-self did not install the verified release"
step -C upd/project update-self MAKE_RELEASE_URL="$rel" > upd/again.log
grep -q "Already up to date" upd/again.log || fail "update-self reinstalled the same version"
cp Makefile upd/project/Makefile
step -C upd/project update-self UPDATE_CHANNEL=master MAKE_REPOSITORY="$rel/helm.Makefile" 2>&1 | tee upd/master.log
grep -q "without a checksum" upd/master.log || fail "master channel did not warn"
grep -q '^MAKE_VERSION := 9.9.9$' upd/project/Makefile || fail "master channel did not update"
must_fail "unknown UPDATE_CHANNEL" -C upd/project update-self UPDATE_CHANNEL=nightly
# Template mode: the stub stays, the included file is updated.
cp Makefile upd/lib.mk
printf '#!make\ninclude ../lib.mk\n' > upd/project/Makefile
step -C upd/project update-self MAKE_RELEASE_URL="$rel"
grep -q '^MAKE_VERSION := 9.9.9$' upd/lib.mk || fail "template mode did not update the included file"
grep -q '^include ../lib.mk$' upd/project/Makefile || fail "template mode overwrote the stub"
rm -rf upd

# --- hook-install --------------------------------------------------------------
git init -q hookrepo
mkdir -p hookrepo/deploy/app
cp -r Chart.yaml values.yaml .helmignore templates Makefile hookrepo/deploy/app/
step -C hookrepo/deploy/app hook-install
hook=hookrepo/.git/hooks/pre-commit
[ -x "$hook" ] || fail "hook-install did not write an executable hook"
grep -q 'make --no-print-directory -C deploy/app -f Makefile pre-commit' "$hook" || fail "unexpected hook: $(cat "$hook")"
must_fail "hook-install refuses to overwrite" -C hookrepo/deploy/app hook-install
step -C hookrepo/deploy/app hook-install CONFIRM=yes
(cd hookrepo && .git/hooks/pre-commit) || fail "the installed hook (make pre-commit) failed"
rm -rf hookrepo

# --- SOPS --------------------------------------------------------------------
if ! command -v sops >/dev/null 2>&1 || ! command -v age-keygen >/dev/null 2>&1; then
  skip sops "sops/age-keygen are not installed"
else
  step sops-files > files.log
  grep -q "No SOPS files found" files.log || fail "sops-files found files in a clean fixture"
  must_fail "SOPS_DECRYPT=true without encrypted files" template SOPS_DECRYPT=true

  # Throwaway keys, generated per run and deleted on exit.
  age-keygen -o "$keys/key.txt" 2>/dev/null
  age-keygen -o "$keys/wrong.txt" 2>/dev/null
  pub=$(age-keygen -y "$keys/key.txt")
  cat > .sops.yaml <<EOF
creation_rules:
  - path_regex: (\.sops\.yaml|\.enc\.yaml|secrets.*\.yaml)$
    age: $pub
EOF
  # .env with a ~ path, read with HOME pointed at the key dir.
  printf 'SOPS_AGE_KEY_FILE=~/key.txt\n' > .env
  printf 'secretMessage: from-sops-values\n' > secrets.sops.yaml
  HOME=$keys step sops-encrypt secrets.sops.yaml
  grep -q '^sops:' secrets.sops.yaml || fail "secrets.sops.yaml is not encrypted"
  grep -q 'from-sops-values' secrets.sops.yaml && fail "plain text left in the encrypted file"
  HOME=$keys must_fail "sops-encrypt refuses an encrypted file" sops-encrypt secrets.sops.yaml
  HOME=$keys step sops-check

  printf 'SOPS_AGE_KEY_FILE=%s\n' "$keys/key.txt" > .env
  step sops-files > files.log
  grep -q '^ok secrets.sops.yaml' files.log || fail "sops-files does not list the file"
  must_fail "sops-decrypt asks for confirmation" sops-decrypt secrets.sops.yaml
  step sops-decrypt secrets.sops.yaml CONFIRM=yes > decrypt.log
  grep -q from-sops-values decrypt.log || fail "sops-decrypt output"

  tmpbase=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
  before=$(find "$tmpbase" -maxdepth 1 -name 'xxmake-sops.*' 2>/dev/null | wc -l)
  step template > rendered.yaml 2> template.err
  grep -q 'SECRET_MESSAGE: "from-sops-values"' rendered.yaml || fail "template did not use the decrypted values"
  grep -q 'decrypted secrets in plain text' template.err || fail "template did not warn about decrypted output"
  # Order: an encrypted file listed in VALUES_FILES is decrypted in its place;
  # auto-detected ones that are not listed come last.
  printf 'secretMessage: plain-override\n' > override.yaml
  step template VALUES_FILES="secrets.sops.yaml override.yaml" > rendered.yaml 2>/dev/null
  grep -q 'SECRET_MESSAGE: "plain-override"' rendered.yaml || fail "listed SOPS file was not decrypted in its place"
  step template VALUES_FILES=override.yaml > rendered.yaml 2>/dev/null
  grep -q 'SECRET_MESSAGE: "from-sops-values"' rendered.yaml || fail "auto-detected SOPS file did not come last"
  rm -f override.yaml
  step lint
  step kubeconform
  after=$(find "$tmpbase" -maxdepth 1 -name 'xxmake-sops.*' 2>/dev/null | wc -l)
  [ "$before" = "$after" ] || fail "decrypted temp dir left behind in $tmpbase"

  # Encrypted files never end up in the package (.helmignore).
  step package
  if tar -tzf dist/xxmake-smoke-0.1.0.tgz | grep -E 'sops|key\.txt|\.env|Makefile'; then fail "package contains files it should not"; fi

  # Wrong and missing keys.
  must_fail "wrong key with SOPS_DECRYPT=true" template SOPS_DECRYPT=true SOPS_AGE_KEY_FILE="$keys/wrong.txt"
  must_fail "missing key with SOPS_DECRYPT=true" template SOPS_DECRYPT=true SOPS_AGE_KEY_FILE="$keys/nope.txt"
  must_fail "sops-check with the wrong key" sops-check SOPS_AGE_KEY_FILE="$keys/wrong.txt"
  step template SOPS_AGE_KEY_FILE="$keys/wrong.txt" > rendered.yaml 2> auto.log
  grep -q "Continuing without it" auto.log || fail "auto mode did not warn about the wrong key"
  grep -q 'SECRET_MESSAGE: "not-set"' rendered.yaml || fail "auto mode with the wrong key rendered something odd"
  step template SOPS_DECRYPT=false > rendered.yaml
  grep -q 'SECRET_MESSAGE: "not-set"' rendered.yaml || fail "SOPS_DECRYPT=false still decrypted"
  rm -f files.log decrypt.log template.err auto.log
fi

# --- cluster -----------------------------------------------------------------
if [ -z "$ctx" ]; then
  skip cluster "KUBE_CONTEXT is not set"
else
  export KUBE_CONTEXT=$ctx
  has_diff=$("$HELM_BIN" plugin list 2>/dev/null | awk 'NR > 1 && $1 == "diff" { print 1 }')
  sops_on=$([ -f secrets.sops.yaml ] && echo 1 || true)

  step dry-run > dryrun.log 2>&1 || { cat dryrun.log; fail "dry-run"; }
  grep -q 'context=' dryrun.log || fail "dry-run did not print the context banner"
  must_fail "install asks for confirmation" install
  step install CONFIRM=yes 2>&1 | tee install.log
  grep -q "context=$ctx namespace=default release=xxmake-smoke" install.log || fail "install did not print the context banner"
  step status
  if [ -n "$sops_on" ]; then
    step values > values.log
    grep -q 'from-sops-values' values.log || fail "the SOPS values did not reach the release"
  fi
  if [ -n "$has_diff" ]; then
    step diff VALUES_FILES=values-upgrade.yaml > diff.log
    grep -q 'upgraded' diff.log || fail "diff did not show the pending change"
  else
    skip diff "the helm-diff plugin is not installed"
    must_fail "diff without the plugin gives a hint" diff
  fi
  step install CONFIRM=yes VALUES_FILES=values-upgrade.yaml
  step manifest > manifest.log
  grep -q 'replicas: 2' manifest.log || fail "upgrade did not change replicas"
  step history | tee history.log
  [ "$(grep -cE '^[0-9]+' history.log)" = 2 ] || fail "expected 2 revisions after the upgrade"
  must_fail "rollback asks for confirmation" rollback 1
  step rollback 1 CONFIRM=yes
  step history | tee history.log
  [ "$(grep -cE '^[0-9]+' history.log)" = 3 ] || fail "expected 3 revisions after the rollback"
  step manifest > manifest.log
  grep -q 'replicas: 1' manifest.log || fail "rollback did not restore replicas"
  step test
  must_fail "uninstall asks for confirmation" uninstall
  step uninstall CONFIRM=yes
  must_fail "status after uninstall" status
  must_fail "a bad context fails" status KUBE_CONTEXT=xxmake-no-such-context
  rm -f dryrun.log install.log diff.log history.log values.log manifest.log
fi

# --- push ----------------------------------------------------------------------
if [ -z "${CHART_REGISTRY:-}" ]; then
  skip push "CHART_REGISTRY is not set"
else
  step package
  step push
  # shellcheck disable=SC2086 # HELM_REGISTRY_ARGS holds flags
  "$HELM_BIN" show chart "oci://${CHART_REGISTRY#oci://}/xxmake-smoke" --version 0.1.0 ${HELM_REGISTRY_ARGS:-} > pushed.log
  grep -q '^name: xxmake-smoke' pushed.log || fail "pushed chart not found in $CHART_REGISTRY"
  rm -f pushed.log
fi

step clean CONFIRM=yes OUT=rendered
[ ! -d dist ] && [ ! -d rendered ] || fail "clean left dist/ or rendered/"
printf '\nAll helm smoke checks passed (%s).\n' "$("$HELM_BIN" version --short)"
