#!/usr/bin/env bash
# Parity check between xxMake and xxJust. The same script lives in both repos.
#
#   tests/parity.sh <xxmake-dir> <xxjust-dir>
#
# For each component (terraform, docker, helm) it compares <xxmake-dir>/<c>/Makefile
# with <xxjust-dir>/<c>/justfile:
#   targets    Make: targets with a `## ` help comment. just: public recipes plus
#              aliases (`just --dump --dump-format json`), so `infracost: cost`
#              in Make matches `alias infracost := cost` in just.
#   variables  Make: `NAME ?=` and `ifeq ($(origin NAME),undefined)`. just:
#              `[export] NAME := env("NAME", ...)`. MAKE_* and JUST_* are both
#              read as XX_* (MAKE_REPOSITORY == JUST_REPOSITORY).
# A component missing on either side is skipped with a warning. Any other
# difference fails. Needs bash, awk, just and jq.
set -euo pipefail

usage() { echo "usage: $0 <xxmake-dir> <xxjust-dir>" >&2; exit 2; }
[ $# -eq 2 ] || usage
mk_root=$1
jf_root=$2
[ -d "$mk_root" ] && [ -d "$jf_root" ] || usage
for tool in just jq awk; do
  command -v "$tool" >/dev/null 2>&1 || { echo "parity: $tool is not installed" >&2; exit 2; }
done

warn() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::warning::$*"; else echo "WARN: $*" >&2; fi
}

make_targets() {
  awk '/^[a-zA-Z0-9_-]+:.*## / { sub(/:.*/, ""); print }' "$1" | sort -u
}
just_targets() {
  just --justfile "$1" --dump --dump-format json \
    | jq -r '(.recipes | to_entries[] | select(.value.private | not) | .key), (.aliases | keys[])' \
    | sort -u
}
make_vars() {
  {
    sed -nE 's/^([A-Z][A-Z0-9_]*)[[:space:]]*\?=.*/\1/p' "$1"
    sed -nE 's/^ifeq \(\$\(origin ([A-Z][A-Z0-9_]*)\),undefined\).*/\1/p' "$1"
  } | sed 's/^MAKE_/XX_/' | sort -u
}
just_vars() {
  sed -nE 's/^(export[[:space:]]+)?([A-Z][A-Z0-9_]*)[[:space:]]*:=[[:space:]]*env\("[A-Z0-9_]+".*/\2/p' "$1" \
    | sed 's/^JUST_/XX_/' | sort -u
}

# compare <what> <component> <make list> <just list>
compare() {
  local only_make only_just
  only_make=$(comm -23 <(printf '%s\n' "$3") <(printf '%s\n' "$4") | sed '/^$/d')
  only_just=$(comm -13 <(printf '%s\n' "$3") <(printf '%s\n' "$4") | sed '/^$/d')
  if [ -z "$only_make" ] && [ -z "$only_just" ]; then
    echo "ok   $2 $1 ($(printf '%s\n' "$3" | sed '/^$/d' | wc -l | tr -d ' '))"
    return 0
  fi
  echo "DIFF $2 $1"
  [ -z "$only_make" ] || printf '%s\n' "$only_make" | sed 's/^/  only in xxMake: /'
  [ -z "$only_just" ] || printf '%s\n' "$only_just" | sed 's/^/  only in xxJust: /'
  return 1
}

status=0
checked=0
for c in terraform docker helm; do
  mk="$mk_root/$c/Makefile"
  jf="$jf_root/$c/justfile"
  if [ ! -f "$mk" ] || [ ! -f "$jf" ]; then
    warn "parity: skipping $c ($( [ -f "$mk" ] || printf 'no %s ' "$mk")$( [ -f "$jf" ] || printf 'no %s' "$jf"))"
    continue
  fi
  checked=$((checked + 1))
  compare targets "$c" "$(make_targets "$mk")" "$(just_targets "$jf")" || status=1
  compare variables "$c" "$(make_vars "$mk")" "$(just_vars "$jf")" || status=1
done

[ "$checked" -gt 0 ] || { echo "parity: nothing to compare" >&2; exit 2; }
[ "$status" -eq 0 ] && echo "xxMake and xxJust are in parity." || echo "xxMake and xxJust have drifted." >&2
exit "$status"
