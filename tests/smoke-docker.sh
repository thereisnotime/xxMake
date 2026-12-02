#!/usr/bin/env bash
# Smoke test for docker/Makefile against the fixture in tests/docker. Runs in
# place, so the image also gets its :GIT_SHA tag.
#
#   tests/smoke-docker.sh
#
# Optional parts, switched on by environment:
#   SMOKE_REGISTRY=localhost:5051/xx  tag, push, clean, pull, run against it
#   SMOKE_COMPOSE=1                   up, ps, logs, down with tests/docker/compose.yaml
#   SMOKE_TRIVY=1                     trivy with a cache volume, then cache-clean
# With podman, REGISTRY_TLS_VERIFY=false is set for the plain-HTTP registry.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo/tests/docker"
export NO_COLOR=1 CONFIRM=
export IMAGE_NAME=${IMAGE_NAME:-xxmake-test-smoke}
export TRIVY_CACHE_VOLUME=${TRIVY_CACHE_VOLUME:-xxmake-test-trivy-cache}
engine=${CONTAINER_ENGINE:-$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)}
export CONTAINER_ENGINE=$engine

mk() { make --no-print-directory -f ../../docker/Makefile "$@"; }
step() { printf '\n######## make %s\n' "$*"; mk "$@"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if mk "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}
compose_up=
cleanup() {
  [ -n "$compose_up" ] && { mk down >/dev/null 2>&1 || true; }
  mk clean CONFIRM=yes >/dev/null 2>&1 || true
  rm -f sbom.cdx.json run.log ps.log
}
trap cleanup EXIT

step pre-commit
step build
step test

# RUN_ARGS reach run, build-run and shell.
step run RUN_ARGS="--entrypoint env -e XX_SMOKE=from-run-args" | tee run.log
grep -q '^XX_SMOKE=from-run-args' run.log || fail "RUN_ARGS did not reach run"
step build-run RUN_ARGS="--entrypoint env -e XX_SMOKE=from-build-run" | tee run.log
grep -q '^XX_SMOKE=from-build-run' run.log || fail "RUN_ARGS did not reach build-run"
mk -n shell RUN_ARGS="-p 18080:80" | grep -q -- '-p 18080:80' || fail "RUN_ARGS did not reach shell"
rm -f run.log

if [ -n "${SMOKE_TRIVY:-}" ]; then
  step trivy
  "$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1 || fail "trivy did not create $TRIVY_CACHE_VOLUME"
  step sbom
  [ -s sbom.cdx.json ] || fail "sbom.cdx.json missing"
  must_fail "cache-clean asks for confirmation" cache-clean
  "$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1 || fail "cache-clean without CONFIRM removed the volume"
  step clean CONFIRM=yes
  "$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1 || fail "clean touched the trivy cache"
  step build
  step cache-clean CONFIRM=yes
  if "$engine" volume inspect "$TRIVY_CACHE_VOLUME" >/dev/null 2>&1; then fail "cache-clean left the volume"; fi
  step cache-clean | grep -q 'No volume named' || fail "cache-clean on a missing volume"
fi

if [ -n "${SMOKE_REGISTRY:-}" ]; then
  export REGISTRY=$SMOKE_REGISTRY
  [ "$engine" = podman ] && export REGISTRY_TLS_VERIFY=false
  sha=$(git rev-parse --short HEAD 2>/dev/null || true)
  step tag
  step push
  step clean CONFIRM=yes
  if "$engine" image inspect "$IMAGE_NAME:latest" >/dev/null 2>&1; then fail "clean left $IMAGE_NAME:latest"; fi
  step pull
  "$engine" image inspect "$IMAGE_NAME:latest" >/dev/null 2>&1 || fail "pull did not tag $IMAGE_NAME:latest"
  step run | tee run.log
  grep -q 'hello from xxmake' run.log || fail "run after pull"
  rm -f run.log
  if [ -n "$sha" ]; then
    "$engine" pull ${REGISTRY_TLS_VERIFY:+--tls-verify=false} "$REGISTRY/$IMAGE_NAME:$sha" >/dev/null || fail "push did not push :$sha"
    "$engine" rmi "$REGISTRY/$IMAGE_NAME:$sha" >/dev/null
  fi
fi

if [ -n "${SMOKE_COMPOSE:-}" ]; then
  mk build >/dev/null
  compose_up=1
  step up
  step ps | tee ps.log
  grep -q 'xxmake-test-compose-app-1' ps.log || fail "ps does not list the service"
  rm -f ps.log
  # docker runs the healthcheck itself; rootless podman needs systemd timers
  # for that, so run it once by hand there.
  if [ "$engine" = podman ]; then
    podman healthcheck run xxmake-test-compose-app-1 || fail "healthcheck failed"
  else
    for _ in $(seq 30); do
      [ "$(docker inspect -f '{{.State.Health.Status}}' xxmake-test-compose-app-1)" = healthy ] && break
      sleep 1
    done
    [ "$(docker inspect -f '{{.State.Health.Status}}' xxmake-test-compose-app-1)" = healthy ] || fail "service is not healthy"
  fi
  printf '\n######## make logs (5s)\n'
  timeout 5 make --no-print-directory -f ../../docker/Makefile logs || [ $? = 124 ] || fail "logs"
  step down
  compose_up=
fi

step history
step size
printf '\nAll docker smoke checks passed (%s).\n' "$engine"
