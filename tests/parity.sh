#!/usr/bin/env bash
# Parity check between xxMake and xxJust. The same script lives in both repos.
#
#   tests/parity.sh XXMAKE_DIR XXJUST_DIR
#
# For every component (terraform, docker, helm) it compares <XXMAKE_DIR>/<c>/Makefile with
# <XXJUST_DIR>/<c>/justfile:
#   1. targets: every `target: ## description` line of the Makefile (with the `##@ Section` it is
#      in) against every public recipe and alias of the justfile (with its [group]). An alias counts
#      as a target in its recipe's group, the same as a one-line Make alias target.
#   2. variables: the public, overridable ones. Make: `NAME ?=` and
#      `ifeq ($(origin NAME),undefined)` blocks. just: `NAME := env("NAME", ...)`.
#      A MAKE_ or JUST_ prefix (MAKE_REPOSITORY / JUST_REPOSITORY, ...) is treated as the same name.
# A component that is missing on either side is skipped with a warning. Any difference fails.
#
# Needs bash, awk, sort, diff, jq and just (JUST=/path/to/just to pick one). Exit codes:
# 0 = in parity, 1 = drift, 2 = usage error or a tool is missing.
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "usage: $0 XXMAKE_DIR XXJUST_DIR" >&2
    exit 2
fi
make_dir=$1
just_dir=$2
JUST=${JUST:-just}
for tool in "$JUST" jq awk diff; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "parity: $tool is not installed" >&2
        exit 2
    }
done

warn() {
    if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::warning::$*"; else echo "warning: $*" >&2; fi
}
error() {
    if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::error::$*"; else echo "error: $*" >&2; fi
}

make_targets() {
    awk '
        /^##@ / { group = substr($0, 5); next }
        /^[a-zA-Z0-9_.-]+:.*## / { name = $0; sub(/:.*/, "", name); print group "\t" name }
    ' "$1" | sort -u
}

just_targets() {
    "$JUST" --justfile "$1" --dump --dump-format json | jq -r '
        def group: [.attributes[] | objects | .group // empty] | first // "";
        .recipes as $r
        | ([$r[] | select(.private | not) | "\(group)\t\(.name)"]
           + [.aliases[] | select(.private // false | not) | "\($r[.target] | group)\t\(.name)"])[]
    ' | sort -u
}

normalize_vars() { sed -E 's/^(MAKE|JUST)_/XX_/' | sort -u; }

make_vars() {
    {
        sed -nE 's/^(export[[:space:]]+|override[[:space:]]+)?([A-Z][A-Z0-9_]*)[[:space:]]*\?=.*/\2/p' "$1"
        sed -nE 's/^ifeq[[:space:]]*\(\$\(origin[[:space:]]+([A-Z][A-Z0-9_]*)\),[[:space:]]*undefined\).*/\1/p' "$1"
    } | normalize_vars
}

just_vars() {
    sed -nE 's/^(export[[:space:]]+)?([A-Z][A-Z0-9_]*)[[:space:]]*:=[[:space:]]*env\(.*/\2/p' "$1" | normalize_vars
}

compare() {
    # compare LABEL MAKE_LIST JUST_LIST
    local out
    if out=$(diff --label "xxMake $1" --label "xxJust $1" -u <(printf '%s\n' "$2") <(printf '%s\n' "$3")); then
        echo "ok: $1 ($(printf '%s\n' "$2" | grep -c .) entries)"
        return 0
    fi
    error "$1 differs (- only in xxMake, + only in xxJust)"
    printf '%s\n' "$out" | tail -n +3 | awk -F '\t' '
        /^[-+]/ { if (NF > 1) printf "%s %s  [%s]\n", substr($1, 1, 1), $2, substr($1, 2); else print }'
    return 1
}

status=0
checked=0
for c in terraform docker helm; do
    mk="$make_dir/$c/Makefile"
    jf="$just_dir/$c/justfile"
    if [ ! -f "$mk" ] || [ ! -f "$jf" ]; then
        warn "skipping $c: $([ -f "$mk" ] || echo "$mk") $([ -f "$jf" ] || echo "$jf") not found"
        continue
    fi
    checked=$((checked + 1))
    echo "== $c"
    if ! jt=$(just_targets "$jf"); then
        error "$JUST could not read $jf"
        exit 2
    fi
    compare "$c targets" "$(make_targets "$mk")" "$jt" || status=1
    compare "$c variables" "$(make_vars "$mk")" "$(just_vars "$jf")" || status=1
done

if [ "$checked" -eq 0 ]; then
    error "no component found in both $make_dir and $just_dir"
    exit 2
fi
if [ "$status" -eq 0 ]; then echo "parity: OK"; else echo "parity: DRIFT" >&2; fi
exit "$status"
