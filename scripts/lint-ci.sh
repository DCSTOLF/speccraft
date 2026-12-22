#!/usr/bin/env bash
# Spec 0056 T4 (AC1, AC2) — the portability lint's CI entrypoint.
#
# Runs the three hermetic checks `lint.yml` exists to run:
#   1. `actionlint` over the shipped workflows — any finding fails.
#   2. `actionlint` over two GENERATED label fixtures — the invalid one must
#      produce a runner-label diagnostic specifically, the valid control must
#      produce none. This is the check that proves actionlint is still doing the
#      job we rely on it for, rather than merely exiting 0.
#   3. `speccraft-state lint-workflows` — the prospective version-pin policy,
#      which actionlint CANNOT provide (its label table is compiled in).
#   4. `claude plugin validate` — gated on OUTPUT, never on exit status.
#
# EVERY FAILURE IS A NAMED GATE. `lint-ci: FAIL <gate>` is the contract the
# bats rows assert against, and it is not decoration: without it a row can only
# check "something went wrong", which a missing script satisfies with exit 127.
# The marker distinguishes "the gate under test fired" from "an earlier gate
# fired first", and tells an operator reading a red CI log which of four
# different problems they have.
#
# TOOLS ARE RESOLVED BY PINNED PATH, never by ambient PATH. The oracle here is
# output text, so a CLI upgrade that rewords a diagnostic silently changes what
# this gate tests — pinning the version is the whole defence, and a pin that the
# script then bypasses via PATH is not a pin.
set -uo pipefail

ROOT="${SPECCRAFT_LINT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
WORKFLOWS="${SPECCRAFT_LINT_WORKFLOWS:-$ROOT/.github/workflows}"
ACTIONLINT="${SPECCRAFT_LINT_ACTIONLINT:-$ROOT/.lint-tools/actionlint}"
CLAUDE_BIN="${SPECCRAFT_LINT_CLAUDE:-$ROOT/.lint-tools/claude}"
STATE_BIN="${SPECCRAFT_LINT_STATE:-speccraft-state}"

# The runner-label diagnostic, as actionlint words it. Matched as a FAMILY
# rather than a fixed string so a cosmetic rewording does not read as "the
# check disappeared" — but narrow enough that an unrelated finding (an empty
# `name:`, an undefined property) does not satisfy it.
RUNNER_DIAG_RE='label .* is unknown|unknown runner label|runner label .* is (unknown|not)'

# A hook-quoting warning is the defect spec 0055 fixed: all five
# `hooks/hooks.json` commands word-split on a home directory containing a space.
HOOK_WARN_RE='CLAUDE_PLUGIN_ROOT|hook command|word.?split'

VALIDATE_SENTINEL='Validation passed'

fail() {
  printf 'lint-ci: FAIL %s\n' "$1" >&2
  shift
  [ "$#" -gt 0 ] && printf '%s\n' "$@" >&2
  exit 1
}

tmp="$(mktemp -d)"
cleanup() { [ -n "${tmp:-}" ] && rm -rf "$tmp"; }
trap cleanup EXIT

# --------------------------------------------------------------- preflight

[ -x "$ACTIONLINT" ] || fail actionlint-missing \
  "the pinned actionlint is not executable at: $ACTIONLINT" \
  "a missing pinned tool fails the job; it is never skipped, because a skipped" \
  "lint reports the same green as a clean one."

[ -d "$WORKFLOWS" ] || fail workflows-missing "no workflow directory at: $WORKFLOWS"

# Collect the shipped workflow files. `nullglob` is the bash analogue of the
# very `null_glob` fix AC3 makes to the shell libs: without it an empty
# directory leaves the literal pattern as a single argument and actionlint is
# handed a path that does not exist.
shopt -s nullglob
shipped=("$WORKFLOWS"/*.yml "$WORKFLOWS"/*.yaml)
shopt -u nullglob
[ "${#shipped[@]}" -gt 0 ] || fail workflows-missing "no workflow files under: $WORKFLOWS"

# ------------------------------------------------- 1. the shipped workflows

shipped_out="$("$ACTIONLINT" "${shipped[@]}" 2>&1)"
shipped_rc=$?
if [ -n "$shipped_out" ] || [ "$shipped_rc" -ne 0 ]; then
  fail actionlint-shipped "actionlint reported findings against the shipped workflows:" "$shipped_out"
fi

# ----------------------------------------------------- 2. the label fixtures
#
# Two fixtures, differing ONLY in the runner label. The pair is the point: the
# invalid one shows the check fires, and the valid control shows it is not
# firing on everything — a checker that flagged every label would satisfy the
# first assertion while telling us nothing.

mk_fixture() {
  cat > "$tmp/$1.yml" <<EOS
name: fixture
on: push
jobs:
  probe:
    runs-on: $2
    steps:
      - run: true
EOS
}
mk_fixture fixture-invalid macos-99
mk_fixture fixture-valid ubuntu-latest

invalid_out="$("$ACTIONLINT" "$tmp/fixture-invalid.yml" 2>&1)"
valid_out="$("$ACTIONLINT" "$tmp/fixture-valid.yml" 2>&1)"

printf '%s\n' "$invalid_out" | grep -qE "$RUNNER_DIAG_RE" || \
  fail fixture-invalid-no-runner-diagnostic \
    "actionlint did not produce a RUNNER-LABEL diagnostic for an unknown label." \
    "Any other finding does not count: if runner-label checking went away, this" \
    "job must go red rather than stay green while testing nothing." \
    "actionlint said: ${invalid_out:-(nothing)}"

if printf '%s\n' "$valid_out" | grep -qE "$RUNNER_DIAG_RE"; then
  fail fixture-valid-flagged \
    "actionlint produced a runner-label diagnostic for a VALID label," \
    "so its verdict on the invalid fixture proves nothing." \
    "actionlint said: $valid_out"
fi

# ------------------------------------------------- 3. the version-pin policy

if ! policy_out="$("$STATE_BIN" lint-workflows "$WORKFLOWS" 2>&1)"; then
  fail runner-pin-policy "$policy_out"
fi

# --------------------------------------------------------- 4. plugin validate
#
# THE ORACLE IS THE OUTPUT, NEVER THE EXIT STATUS. `claude plugin validate`
# exits 0 whether or not it warns — spec 0055 measured 5 warnings before its fix
# and 0 after, at exit 0 both times. Two distinct questions, in order:
#
#   (a) did it RUN?        — a non-zero exit, or a missing binary, fails here
#                            on its own. This is the only place status is read.
#   (b) what did it SAY?   — decided purely from output.
#
# (a) cannot substitute for (b), and (b) cannot substitute for (a): absence of a
# warning is also what a crash, a missing binary and a wrong target produce.

[ -x "$CLAUDE_BIN" ] || fail validate-invocation \
  "the pinned claude CLI is not executable at: $CLAUDE_BIN"

validate_out="$("$CLAUDE_BIN" plugin validate "$ROOT" 2>&1)"
validate_rc=$?
if [ "$validate_rc" -ne 0 ]; then
  fail validate-invocation \
    "claude plugin validate exited $validate_rc — the tool did not complete," \
    "which is a different failure from 'it ran and warned'." \
    "$validate_out"
fi

# Positive evidence that validation EXECUTED: the recognized success output.
printf '%s\n' "$validate_out" | grep -qF "$VALIDATE_SENTINEL" || \
  fail validate-no-sentinel \
    "no recognized success output from claude plugin validate." \
    "A quiet exit 0 is indistinguishable from a validator that printed nothing," \
    "so silence is not accepted as a pass." \
    "output: ${validate_out:-(nothing)}"

# Positive evidence it executed against the INTENDED target. Echoing the
# requested path ourselves would prove nothing; the tool has to name it.
printf '%s\n' "$validate_out" | grep -qF "$ROOT" || \
  fail validate-wrong-target \
    "claude plugin validate did not name the requested root: $ROOT" \
    "A successful validation of some other directory is not a validation of this one." \
    "output: $validate_out"

if printf '%s\n' "$validate_out" | grep -qEi "$HOOK_WARN_RE"; then
  fail validate-hook-quoting \
    "claude plugin validate reported a hook-quoting warning." \
    "This is the spec 0055 defect: a hook command that word-splits on a home" \
    "directory containing a space." \
    "output: $validate_out"
fi

printf 'lint-ci: OK actionlint, label fixtures, runner-pin policy, plugin validate\n'
