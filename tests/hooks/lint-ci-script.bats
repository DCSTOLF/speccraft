#!/usr/bin/env bats
# Spec 0056 T3/T4 (AC1, AC2) — `scripts/lint-ci.sh`'s ORACLES.
#
# WHY STUBS AND NOT THE REAL TOOLS. `actionlint` is absent from this host and
# from both of CI's bats jobs (`hooks`, `hooks-macos`). A row that invoked it
# for real would red the suite on every dev machine, and gating that row behind
# a `skip` is this repo's recorded inert-assertion class — a row that never runs
# asserts nothing while looking like coverage. So the pinned tools run for real
# only in `lint.yml`, where they are provisioned, and what is pinned HERE is the
# script's decision logic: given this tool output, does the script reach the
# right verdict. That split follows `no-gnu-userland.bats:222` ("the live no-GNU
# assertion is a ci.yml step, not a bats test") and AC2's own ruling that the
# environment is the assertion.
#
# WHY THE OUTPUT IS THE ORACLE, NEVER THE EXIT STATUS. `claude plugin validate`
# exits 0 whether or not it warns — spec 0055 measured exactly 5 warnings before
# its fix and 0 after, at exit 0 both times. So a script that branched on
# `$status` to decide "did it warn" would be inert. AC2 therefore splits the
# question in two, and so do these rows:
#
#   - WARNING CLASSIFICATION reads output only. Exit status is held at 0 across
#     the passing and failing rows, so the verdict provably cannot come from it.
#   - INVOCATION FAILURE (binary absent, crash, unreadable root) fails on its
#     own, and IS a non-zero exit. That is not a contradiction: "did the tool
#     run at all" and "what did it say" are different questions.
#
# And the reason the split matters: because the oracle is output, ABSENCE OF A
# WARNING IS NOT A PASS. A missing binary, a crash, and a run pointed at the
# wrong directory all produce a quiet result too. Hence the three named
# controls below — silent success, wrong target, invocation failure — each
# shown to fail on its own.
#
# TDD note: every row is RED until T4 lands, because `scripts/lint-ci.sh` does
# not exist.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SCRIPT="$PLUGIN_DIR/scripts/lint-ci.sh"
  if [ ! -x "$PLUGIN_DIR/bin/speccraft-state" ]; then
    ( cd "$PLUGIN_DIR/tools" && go build -o ../bin/speccraft-state ./cmd/speccraft-state )
  fi
  export PATH="$PLUGIN_DIR/bin:$PATH"
  # mktemp -d, not $BATS_TEST_TMPDIR: this repo pins Bats 1.2.1, where that
  # variable does not exist and expands to the empty string.
  TEST_DIR="$(mktemp -d)"
  STUBS="$TEST_DIR/stubs"
  mkdir -p "$STUBS"
  export PLUGIN_DIR SCRIPT TEST_DIR STUBS
}

teardown() {
  [ -n "${TEST_DIR:-}" ] && rm -rf "$TEST_DIR"
}

# One stub implementation serves every actionlint row; the rows differ only in
# what they tell it to say. It keys off the TARGET it was handed, so a row can
# make the invalid fixture, the valid control and the shipped tree each answer
# differently — which is what lets the three fixture-oracle rows discriminate.
make_actionlint() {
  cat > "$STUBS/actionlint" <<'EOS'
#!/usr/bin/env bash
out=""
for a in "$@"; do
  case "$a" in
    *fixture-invalid*) out="${STUB_INVALID_OUT-}" ;;
    *fixture-valid*)   out="${STUB_VALID_OUT-}" ;;
  esac
done
if [ -z "$out" ]; then
  case "$*" in
    *fixture*) : ;;
    *) out="${STUB_SHIPPED_OUT-}" ;;
  esac
fi
[ -n "$out" ] && printf '%s\n' "$out"
exit "${STUB_AL_RC:-0}"
EOS
  chmod +x "$STUBS/actionlint"
}

# The validate stub. Exit status is a separate knob from output precisely so a
# row can hold one constant while varying the other.
make_claude() {
  cat > "$STUBS/claude" <<'EOS'
#!/usr/bin/env bash
# Echo the requested root back the way the real CLI names its target, unless
# the row overrides it to simulate validating something else.
target="${STUB_TARGET_OVERRIDE-}"
if [ -z "$target" ]; then
  for a in "$@"; do case "$a" in /*) target="$a" ;; esac; done
fi
[ "${STUB_SILENT:-0}" = 1 ] || {
  printf 'Plugin directory checks for %s\n' "$target"
  [ -n "${STUB_WARNING-}" ] && printf '%s\n' "$STUB_WARNING"
  [ "${STUB_NO_SENTINEL:-0}" = 1 ] || printf 'Validation passed with warnings\n'
}
exit "${STUB_CLAUDE_RC:-0}"
EOS
  chmod +x "$STUBS/claude"
}

# Asserts WHICH gate failed, not merely that something did.
#
# This exists because the first draft of this file was green on 9 of 13 rows
# with `scripts/lint-ci.sh` absent: bash exits 127 for a missing script, which
# satisfies every bare `[ "$status" -ne 0 ]`. That is this repo's recorded
# "`command not found` satisfies a named-error row" class, and it makes a RED
# step look complete while asserting nothing. A named gate marker fixes both
# ends: it cannot be produced by a script that does not exist, and once the
# script does exist it distinguishes "the gate I am testing fired" from "some
# other gate fired first".
gate() {
  printf '%s\n' "$output" | grep -qF "lint-ci: FAIL $1" || {
    echo "expected the '$1' gate to be the reported failure; got:"
    printf '%s\n' "$output"
    false
  }
}

# Runs the script with both tools stubbed and the real repo as the target.
lint_ci() {
  run env \
    SPECCRAFT_LINT_ACTIONLINT="$STUBS/actionlint" \
    SPECCRAFT_LINT_CLAUDE="$STUBS/claude" \
    SPECCRAFT_LINT_ROOT="$PLUGIN_DIR" \
    "$@" \
    bash "$SCRIPT"
}

# ---------------------------------------------------------------- AC1 (6 rows)

@test "lint-ci PASSES when the unknown-label fixture produces a runner-label diagnostic" {
  make_actionlint; make_claude
  lint_ci STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are "ubuntu-latest", ...'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# The discriminating negative for the row above. Without it, "actionlint said
# SOMETHING about the invalid fixture" would satisfy the gate — and then an
# actionlint release that dropped runner-label checking entirely would keep this
# job green while testing nothing, which is the exact class AC1 exists to catch.
@test "lint-ci FAILS when the fixture produces only an UNRELATED lint error" {
  make_actionlint; make_claude
  lint_ci STUB_INVALID_OUT='w.yml:1:1: "name" section should not be empty'
  [ "$status" -ne 0 ] || { echo "the RUNNER-LABEL diagnostic specifically is required"; echo "$output"; false; }
  gate fixture-invalid-no-runner-diagnostic
}

# The paired positive-turned-negative: the control fixture carries a LEGAL
# label, so a diagnostic on it means the checker is flagging valid labels and
# its verdict on the invalid one proves nothing.
@test "lint-ci FAILS when the valid-label control still produces a runner-label diagnostic" {
  make_actionlint; make_claude
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    STUB_VALID_OUT='w.yml:3:14: label "ubuntu-latest" is unknown. available labels are ...'
  [ "$status" -ne 0 ] || { echo "a diagnostic on the valid control invalidates the whole check"; echo "$output"; false; }
  gate fixture-valid-flagged
}

@test "lint-ci FAILS when actionlint is absent from PATH, it never skips" {
  make_claude
  # Deliberately do NOT create the stub: the pinned path points at nothing.
  lint_ci SPECCRAFT_LINT_ACTIONLINT="$STUBS/actionlint-does-not-exist"
  [ "$status" -ne 0 ] || { echo "an absent pinned tool must fail the job, never skip it"; echo "$output"; false; }
  gate actionlint-missing
}

@test "lint-ci FAILS when actionlint reports any finding against the SHIPPED workflows" {
  make_actionlint; make_claude
  lint_ci \
    STUB_SHIPPED_OUT='ci.yml:7:5: property "run" is not defined' \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...'
  [ "$status" -ne 0 ] || { echo "the shipped workflows must be clean"; echo "$output"; false; }
  gate actionlint-shipped
}

# AC1/AC2 pin the TOOL VERSION because the oracle is output text; a CLI upgrade
# that rewords a diagnostic silently changes what the gate tests. Pinning is
# only real if the script actually uses the pinned path, so this row puts a
# DIFFERENTLY-BEHAVING actionlint earlier on PATH: a script resolving by ambient
# PATH would pick up the silent one and the fixture oracle would fail.
@test "lint-ci resolves actionlint by an explicit pinned path, not by ambient PATH alone" {
  make_actionlint; make_claude
  decoy="$TEST_DIR/decoy"
  mkdir -p "$decoy"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$decoy/actionlint"
  chmod +x "$decoy/actionlint"

  run env \
    PATH="$decoy:$PATH" \
    SPECCRAFT_LINT_ACTIONLINT="$STUBS/actionlint" \
    SPECCRAFT_LINT_CLAUDE="$STUBS/claude" \
    SPECCRAFT_LINT_ROOT="$PLUGIN_DIR" \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    bash "$SCRIPT"
  [ "$status" -eq 0 ] || { echo "the pinned path must win over a decoy on PATH"; echo "$output"; false; }
}

# ---------------------------------------------------------------- AC2 (7 rows)

@test "lint-ci ACCEPTS a validate run that prints the success sentinel for the requested root" {
  make_actionlint; make_claude
  lint_ci STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# CONTROL 1 of 3 — silent success. Exit 0 and no warning is ALSO what a
# validator that printed nothing produces, so quiet must not read as clean.
@test "lint-ci FAILS a SILENT validator that exits 0 and prints no sentinel" {
  make_actionlint; make_claude
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    STUB_SILENT=1
  [ "$status" -ne 0 ] || { echo "absence of a warning is not positive evidence of validation"; echo "$output"; false; }
  gate validate-no-sentinel
}

# CONTROL 2 of 3 — wrong target. Echoing the requested path and seeing exit 0
# still admits a validator that validated some other directory, so the output
# must name the root that was actually asked for.
@test "lint-ci FAILS when the validator names a target other than the requested root" {
  make_actionlint; make_claude
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    STUB_TARGET_OVERRIDE=/somewhere/else
  [ "$status" -ne 0 ] || { echo "validation of the WRONG directory is not validation"; echo "$output"; false; }
  gate validate-wrong-target
}

# CONTROL 3 of 3a — invocation failure, binary absent.
@test "lint-ci FAILS when the claude CLI is absent, separately from warning classification" {
  make_actionlint
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    SPECCRAFT_LINT_CLAUDE="$STUBS/claude-does-not-exist"
  [ "$status" -ne 0 ] || { echo "an absent validator must fail the job on its own"; echo "$output"; false; }
  gate validate-invocation
}

# CONTROL 3 of 3b — invocation failure, crash. Distinct from "absent": a tool
# that exists and dies mid-run also produces no warning.
@test "lint-ci FAILS when the claude CLI crashes, separately from warning classification" {
  make_actionlint; make_claude
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    STUB_CLAUDE_RC=137 STUB_SILENT=1
  [ "$status" -ne 0 ] || { echo "a crashed validator must fail the job on its own"; echo "$output"; false; }
  gate validate-invocation
}

@test "lint-ci FAILS when the validator prints a hook-quoting warning" {
  make_actionlint; make_claude
  lint_ci \
    STUB_INVALID_OUT='w.yml:3:14: label "macos-99" is unknown. available labels are ...' \
    STUB_WARNING='Warning: hook command contains an unquoted ${CLAUDE_PLUGIN_ROOT}; it will word-split on a path containing a space'
  [ "$status" -ne 0 ] || { echo "a hook-quoting warning is the defect spec 0055 fixed; it must fail"; echo "$output"; false; }
  gate validate-hook-quoting
}

# The relationship AC2 actually requires, asserted as a relationship rather than
# as either outcome alone. Both halves run with the validator's exit status held
# at 0 and ONLY the output varying; the verdicts differ. That is positive proof
# the warning verdict is computed from output — a script branching on $status
# could not produce two different answers from one status.
#
# Rows 7 and 12 each assert one half. Neither can establish this on its own:
# a passing row and a failing row only show the verdict changed, not that it
# changed because of the thing that changed.
@test "scripts/lint-ci.sh never branches on claude plugin validate's exit status" {
  make_actionlint; make_claude
  local diag='w.yml:3:14: label "macos-99" is unknown. available labels are ...'

  lint_ci STUB_INVALID_OUT="$diag" STUB_CLAUDE_RC=0
  local clean_status="$status"

  lint_ci STUB_INVALID_OUT="$diag" STUB_CLAUDE_RC=0 \
    STUB_WARNING='Warning: hook command contains an unquoted ${CLAUDE_PLUGIN_ROOT}'
  local warned_status="$status"

  [ "$clean_status" -eq 0 ] || { echo "the clean half must pass; got $clean_status"; false; }
  [ "$warned_status" -ne 0 ] || { echo "the warned half must fail; got $warned_status"; false; }
  gate validate-hook-quoting
  [ "$clean_status" -ne "$warned_status" ] || {
    echo "identical exit status (0) produced identical verdicts — the oracle is not the output"; false; }
}
