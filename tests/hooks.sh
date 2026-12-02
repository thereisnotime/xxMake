#!/usr/bin/env bash
# hook-install, pre-commit and cache-clean in a scratch git repo, for the
# terraform and docker Makefiles. With PRE_COMMIT_FRAMEWORK=1 it also runs the
# hooks from .pre-commit-hooks.yaml through the pre-commit framework (needs
# `pre-commit` on PATH and .pre-commit-hooks.yaml committed at HOOKS_REV,
# default HEAD).
#
#   tests/hooks.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
export NO_COLOR=1 CONFIRM=
export TRIVY_CACHE_VOLUME=${TRIVY_CACHE_VOLUME:-xxmake-test-trivy-cache}
export TF_BIN=${TF_BIN:-$(command -v terraform >/dev/null 2>&1 && echo terraform || echo tofu)}
engine=${CONTAINER_ENGINE:-$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)}
export CONTAINER_ENGINE=$engine

work=$(mktemp -d -t xxmake-hooks.XXXXXXXX)
cleanup() { [ -n "$work" ] && [ -d "$work" ] && rm -rf -- "$work"; }
trap cleanup EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
step() { printf '\n######## make %s\n' "$*"; make --no-print-directory "$@"; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if make --no-print-directory "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}
commit() { git -c user.name=xxmake -c user.email=xxmake@example.invalid commit -q "$@"; }

git init -q "$work/repo"
cd "$work/repo"
mkdir -p infra image
cp -r "$repo/tests/terraform/." infra/
cp "$repo/terraform/Makefile" infra/Makefile
cp -r "$repo/tests/docker/." image/
cp "$repo/docker/Makefile" image/Makefile
printf '.terraform/\n.terraform.lock.hcl\n' > .gitignore

# --- terraform -----------------------------------------------------------------
cd "$work/repo/infra"
step pre-commit
"$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1 || fail "trivy did not use $TRIVY_CACHE_VOLUME"
step hook-install
hook=$(git rev-parse --git-path hooks)/pre-commit
[ -x "$hook" ] || fail "hook not installed"
grep -q "make --no-print-directory -C '$PWD'" "$hook" || fail "hook does not point at this directory"
must_fail "hook-install refuses to overwrite" hook-install
step hook-install CONFIRM=yes

cd "$work/repo"
git add -A
commit -m "clean commit" || fail "hook blocked a clean commit"
printf 'resource "terraform_data" "ugly" {\ninput="x"\n}\n' > infra/ugly.tf
git add -A
if commit -m "badly formatted" 2> hook.log; then fail "hook let a badly formatted file through"; fi
echo "ok: hook blocked the badly formatted commit"
git rm -q --cached infra/ugly.tf; rm -f infra/ugly.tf hook.log

cd "$work/repo/infra"
must_fail "cache-clean asks for confirmation" cache-clean
step cache-clean CONFIRM=yes
if "$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1; then fail "cache-clean left the volume"; fi
step clean CONFIRM=yes

# --- docker ----------------------------------------------------------------------
cd "$work/repo/image"
step pre-commit
step hook-install CONFIRM=yes
grep -q "make --no-print-directory -C '$PWD'" "$(git rev-parse --git-path hooks)/pre-commit" || fail "docker hook"
cd "$work/repo"
printf '\n# touched\n' >> image/Dockerfile
git add -A
commit -m "docker commit" || fail "docker hook blocked a clean commit"
printf 'FROM alpine\nRUN cd /tmp && echo hi\n' > image/Dockerfile
git add -A
if commit -m "bad Dockerfile" 2>/dev/null; then fail "docker hook let a hadolint error through"; fi
echo "ok: docker hook blocked the hadolint error"
git checkout -q HEAD -- image/Dockerfile
rm -f "$(git rev-parse --git-path hooks)/pre-commit"

# --- pre-commit framework ----------------------------------------------------------
if [ -n "${PRE_COMMIT_FRAMEWORK:-}" ]; then
  command -v pre-commit >/dev/null 2>&1 || fail "pre-commit is not on PATH"
  rev=${HOOKS_REV:-$(git -C "$repo" rev-parse HEAD)}
  cat > .pre-commit-config.yaml <<YAML
repos:
  - repo: $repo
    rev: $rev
    hooks:
      - id: xxmake-terraform
        args: [-C, infra, TRIVY_CACHE_VOLUME=]
      - id: xxmake-docker
        args: [-C, image]
YAML
  export PRE_COMMIT_HOME="$work/pre-commit-home"
  git add -A
  pre-commit run --all-files || fail "pre-commit framework run"
  echo "ok: pre-commit framework ran xxmake-terraform and xxmake-docker"
fi

printf '\nAll hook checks passed.\n'
