#!/usr/bin/env bash
# update-self against a fake release on disk (file:// URLs): a newer asset
# with a matching SHA256SUMS is installed, and every way the checksum can be
# wrong or missing leaves the file alone. Covers every <dir>/Makefile in the
# repo, template mode and UPDATE_CHANNEL=master.
#
#   tests/update-self.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
export NO_COLOR=1 CONFIRM=
unset UPDATE_CHANNEL MAKE_RELEASE_URL MAKE_REPOSITORY

work=$(mktemp -d -t xxmake-update.XXXXXXXX)
cleanup() { [ -n "$work" ] && [ -d "$work" ] && rm -rf -- "$work"; }
trap cleanup EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
version_of() { grep -m1 '^MAKE_VERSION := ' "$1" | awk '{print $3}'; }
run() { printf '\n######## make %s\n' "$*"; make --no-print-directory "$@"; }
must_fail() {
  local what=$1; shift
  printf '\n######## (expect failure) make %s\n' "$*"
  if make --no-print-directory "$@" </dev/null; then fail "$what"; fi
  echo "ok: $what"
}

for makefile in "$repo"/*/Makefile; do
  name=$(basename "$(dirname "$makefile")")
  asset="$name.Makefile"
  cur=$(version_of "$makefile")
  rel="$work/$name/release"
  mkdir -p "$rel" "$work/$name/app"
  # The "latest release": same file, newer version line.
  sed "s/^MAKE_VERSION := .*/MAKE_VERSION := 99.0.0/" "$makefile" > "$rel/$asset"
  (cd "$rel" && sha256sum "$asset" > SHA256SUMS && printf '%s  other.Makefile\n' "$(printf x | sha256sum | cut -d' ' -f1)" >> SHA256SUMS)
  url="file://$rel"
  cd "$work/$name/app"

  # Checksum mismatch: fail closed, file untouched.
  cp "$makefile" Makefile
  cp "$rel/SHA256SUMS" "$rel/SHA256SUMS.good"
  sed -i "s/^[0-9a-f]\{64\}  $asset$/$(printf '0%.0s' $(seq 64))  $asset/" "$rel/SHA256SUMS"
  must_fail "$name: checksum mismatch" update-self MAKE_RELEASE_URL="$url"
  [ "$(version_of Makefile)" = "$cur" ] || fail "$name: file changed after a checksum mismatch"

  # SHA256SUMS without an entry for the asset.
  grep -v " $asset\$" "$rel/SHA256SUMS.good" > "$rel/SHA256SUMS"
  must_fail "$name: no checksum line" update-self MAKE_RELEASE_URL="$url"

  # No SHA256SUMS at all.
  rm -f "$rel/SHA256SUMS"
  must_fail "$name: SHA256SUMS missing" update-self MAKE_RELEASE_URL="$url"
  [ "$(version_of Makefile)" = "$cur" ] || fail "$name: file changed without SHA256SUMS"

  # Asset missing.
  mv "$rel/SHA256SUMS.good" "$rel/SHA256SUMS"
  must_fail "$name: asset missing" update-self MAKE_RELEASE_URL="file://$work/nowhere"

  # Unknown channel.
  must_fail "$name: bad UPDATE_CHANNEL" update-self UPDATE_CHANNEL=nightly MAKE_RELEASE_URL="$url"

  # Good release: updated.
  run update-self MAKE_RELEASE_URL="$url" | tee out.log
  grep -q 'Checksum OK' out.log || fail "$name: no checksum message"
  [ "$(version_of Makefile)" = 99.0.0 ] || fail "$name: not updated"
  cmp -s Makefile "$rel/$asset" || fail "$name: content differs from the release asset"

  # Same version again: nothing to do.
  run update-self MAKE_RELEASE_URL="$url" | tee out.log
  grep -q 'Already up to date' out.log || fail "$name: re-update not detected"

  # Template mode: a stub includes the shared file; the shared file is updated.
  mkdir -p lib layer
  cp "$makefile" lib/shared.mk
  printf '#!make\ninclude ../lib/shared.mk\n' > layer/Makefile
  (cd layer && run update-self MAKE_RELEASE_URL="$url") | tee out.log
  grep -q 'Template mode' out.log || fail "$name: template mode not detected"
  [ "$(version_of lib/shared.mk)" = 99.0.0 ] || fail "$name: template mode did not update the included file"
  grep -q '^include ../lib/shared.mk$' layer/Makefile || fail "$name: stub was overwritten"

  # master channel: no checksum, with a warning.
  cp "$makefile" Makefile
  run update-self UPDATE_CHANNEL=master MAKE_REPOSITORY="file://$rel/$asset" 2>&1 | tee out.log
  grep -q 'without a checksum' out.log || fail "$name: no warning on the master channel"
  [ "$(version_of Makefile)" = 99.0.0 ] || fail "$name: master channel did not update"
  rm -f out.log
  echo "ok: $name update-self"
done

printf '\nAll update-self checks passed.\n'
