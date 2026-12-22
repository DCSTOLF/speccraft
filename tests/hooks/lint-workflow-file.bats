#!/usr/bin/env bats
# Spec 0056 T5/T6 (AC6a, AC2) — `.github/workflows/lint.yml`'s TRIGGER SURFACE.
#
# WHY A SEPARATE WORKFLOW FILE AT ALL. `ci.yml` fires only on push/PR to `main`
# AND carries `paths-ignore` lists that include `specs/**`. A lint whose whole
# value is catching a dead runner label the day it dies cannot live behind that
# trigger: the retired `macos-14` went unnoticed for ~8 weeks precisely because
# no push-to-main happened in the interval. So `lint.yml` must fire on EVERY
# branch and declare no `paths-ignore` at any level.
#
# WHY THE ASSERTIONS COME FROM PARSED YAML. AC6a requires it, and the reason is
# mechanical: a grep for `paths-ignore` cannot tell the key under `push` from
# the same word inside a step's shell script, and cannot tell "push with no
# branch filter" (every branch) from "no push trigger at all" (nothing). Those
# two are different facts and this file turns on the difference, which is why
# the reporter emits `(all)` and `(absent)` as distinct values rather than both
# as an empty list.
#
# WHY TWO BITE ROWS. An assertion that reads a fact and compares it to a
# constant passes whether or not it is actually looking at the thing it names.
# The two bite rows run the SAME assertions against deliberately mutated copies
# and require them to fail, which is the only evidence that the originals are
# load-bearing.
#
# TDD note: seven of the eight rows are RED until T6 lands, because
# `.github/workflows/lint.yml` does not exist. The eighth — `ci.yml` unchanged —
# is a CONTROL and is green before and after by design: its job is to catch T6
# touching a file it has no business touching, so requiring it to fail first
# would mean breaking `ci.yml` in order to prove a test about not breaking it.
# (`plan.md` step 5 said "all red"; that was one row too many.)

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  if [ ! -x "$PLUGIN_DIR/bin/speccraft-state" ]; then
    ( cd "$PLUGIN_DIR/tools" && go build -o ../bin/speccraft-state ./cmd/speccraft-state )
  fi
  export PATH="$PLUGIN_DIR/bin:$PATH"
  WORKFLOWS="$PLUGIN_DIR/.github/workflows"
  LINT_YML="$WORKFLOWS/lint.yml"
  TEST_DIR="$(mktemp -d)"
  export PLUGIN_DIR WORKFLOWS LINT_YML TEST_DIR
}

teardown() {
  [ -n "${TEST_DIR:-}" ] && rm -rf "$TEST_DIR"
}

# Guards every row against passing vacuously.
#
# Without this, `test "$(grep -c macos lint.yml)" -eq 0` is GREEN when the file
# does not exist: grep prints 0 to stdout and reports its error separately. The
# row would then assert the absence of a property of a file that is absent,
# which is true and worthless. This repo has the scar: nine rows in
# `lint-ci-script.bats` were green with no script, on exactly that shape.
require_lint_yml() {
  [ -f "$LINT_YML" ] || {
    echo "no .github/workflows/lint.yml — every assertion below would pass vacuously"
    false
  }
}

# Parsed facts for one workflow file, via the Go YAML reader.
facts() {
  run speccraft-state lint-workflows --report "$1"
  [ "$status" -eq 0 ] || { echo "lint-workflows --report failed:"; echo "$output"; false; }
}

# Copies lint.yml into an isolated dir so a mutation cannot touch the real tree.
copy_lint_to() {
  mkdir -p "$1"
  cp "$LINT_YML" "$1/lint.yml"
}

@test "lint.yml triggers on pushes to EVERY branch, not only main" {
  require_lint_yml
  facts "$WORKFLOWS"
  # `(all)` means the push trigger exists with no branch filter. `(absent)`
  # would mean no push trigger, and `main` would mean the ci.yml mistake this
  # whole file exists to avoid repeating.
  printf '%s\n' "$output" | grep -qF "$(printf 'push_branches\tlint.yml\t(all)')" || {
    echo "lint.yml must fire on every branch; report said:"
    printf '%s\n' "$output" | grep 'push_branches'
    false
  }
}

@test "lint.yml triggers on pull requests targeting main" {
  require_lint_yml
  facts "$WORKFLOWS"
  printf '%s\n' "$output" | grep -qF "$(printf 'pr_branches\tlint.yml\tmain')" || {
    echo "lint.yml must also run on PRs into main; report said:"
    printf '%s\n' "$output" | grep 'pr_branches'
    false
  }
}

@test "lint.yml declares NO paths-ignore key at any level" {
  require_lint_yml
  facts "$WORKFLOWS"
  printf '%s\n' "$output" | grep -qF "$(printf 'paths_ignore\tlint.yml\t(none)')" || {
    echo "a paths-ignore anywhere in lint.yml can skip the run; report said:"
    printf '%s\n' "$output" | grep 'paths_ignore'
    false
  }
}

# BITE 1. Proves the row above is reading lint.yml rather than reporting a
# constant: the same assertion must FAIL on a copy that adds a paths-ignore.
@test "the paths-ignore row BITES on a fixture copy that adds one under push" {
  require_lint_yml
  d="$TEST_DIR/mutated-pi"
  copy_lint_to "$d"
  python3 -I - "$d/lint.yml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
# Add a paths-ignore under the push trigger, matching ci.yml's own shape.
assert "  push:" in s, "no push trigger to mutate"
s = s.replace("  push:", "  push:\n    paths-ignore:\n      - 'specs/**'", 1)
open(p, "w").write(s)
PY
  facts "$d"
  printf '%s\n' "$output" | grep -qF "$(printf 'paths_ignore\tlint.yml\t(none)')" && {
    echo "the mutated copy still reported (none) — the assertion is not reading the file"
    printf '%s\n' "$output" | grep 'paths_ignore'
    false
  }
  # And positively: the reporter must COUNT it, so the row fails loudly rather
  # than by the absence of a string.
  printf '%s\n' "$output" | grep -qE '^paths_ignore[[:space:]]+lint\.yml[[:space:]]+[1-9]'
}

# BITE 2. Same argument for the feature-branch row: pinning the copy to
# `branches: [main]` must flip the fact away from `(all)`.
@test "the feature-branch row BITES on a fixture copy pinned to branches: [main]" {
  require_lint_yml
  d="$TEST_DIR/mutated-br"
  copy_lint_to "$d"
  python3 -I - "$d/lint.yml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
assert "  push:" in s, "no push trigger to mutate"
s = s.replace("  push:", "  push:\n    branches: [main]", 1)
open(p, "w").write(s)
PY
  facts "$d"
  printf '%s\n' "$output" | grep -qF "$(printf 'push_branches\tlint.yml\t(all)')" && {
    echo "the mutated copy still reported (all) — the assertion is not reading the file"
    printf '%s\n' "$output" | grep 'push_branches'
    false
  }
  printf '%s\n' "$output" | grep -qF "$(printf 'push_branches\tlint.yml\tmain')"
}

# The lint is CHEAP-HERMETIC on purpose. A macOS runner would put it behind the
# starvation this repo has measured twice (a ~15-minute cancellation with ZERO
# steps), and a secret would make it unrunnable from a fork — both of which
# defeat "fires on every branch".
@test "lint.yml requests no macOS runner and no secrets" {
  require_lint_yml

  # FROM PARSED YAML, not a grep — and this row is why AC6a insists on that.
  # The first draft grepped the file for `macos` and went red on the word
  # `macos-14` inside the comment explaining WHY the runner was retired: a check
  # reddening the tree on its own documentation, which is the exact class AC3
  # names for the glob guard ("a guard that reds the tree on its own
  # documentation gets weakened rather than obeyed"). Reading the resolved
  # runner labels cannot make that mistake.
  d="$TEST_DIR/solo"
  copy_lint_to "$d"
  facts "$d"
  printf '%s\n' "$output" | grep '^runs_on_label' | grep -qi 'macos' && {
    echo "lint.yml must not request a macOS runner; resolved labels were:"
    printf '%s\n' "$output" | grep '^runs_on_label'
    false
  }
  # Positive evidence the labels were actually read, so the negative above
  # cannot pass because the reporter found no labels at all.
  printf '%s\n' "$output" | grep -q '^runs_on_label'

  # Secrets: a grep, but over the file with COMMENTS STRIPPED, for the same
  # reason. `secrets.` named in a comment is documentation, not consumption.
  [ "$(sed 's/#.*//' "$LINT_YML" | grep -c 'secrets\.')" -eq 0 ] || {
    echo "lint.yml must not consume a secret; a secret makes it unrunnable from a fork"
    sed 's/#.*//' "$LINT_YML" | grep -n 'secrets\.'
    false
  }
}

# AC2's cold-provisioning requirement, asserted as the MECHANISM rather than the
# environment. Round 6 correctly called "a runner with no cache and no
# pre-installed CLI" unimplementable as a bats row — a warm dev host cannot
# conjure it, so the row would assert nothing. What IS checkable here: the job
# disables the setup-go cache, and resolves its tools by the pinned-path
# variables rather than trusting whatever is on PATH.
@test "lint.yml provisions cold: setup-go with cache false and a clean tool PATH" {
  require_lint_yml

  # COMMENTS STRIPPED before every grep, and this row is the reason the rule is
  # stated twice in this file. The first draft grepped the raw file for
  # `cache: false`, and a mutation that DELETED the setting left the row green —
  # satisfied by the comment above it explaining why `cache: false` is required.
  # An assertion a code comment can satisfy cannot detect the code's removal.
  # Measured, not reasoned: the mutation run is what caught it.
  local body
  body="$(sed 's/#.*//' "$LINT_YML")"

  printf '%s\n' "$body" | grep -qF 'cache: false' || { echo "setup-go must run with cache: false so the fetch is exercised every run"; false; }
  printf '%s\n' "$body" | grep -qF 'SPECCRAFT_LINT_ACTIONLINT' || { echo "actionlint must be handed to the script by pinned path"; false; }
  printf '%s\n' "$body" | grep -qF 'SPECCRAFT_LINT_CLAUDE' || { echo "the claude CLI must be handed to the script by pinned path"; false; }
  printf '%s\n' "$body" | grep -qF 'go mod download' || { echo "the Go parser's modules must be fetched explicitly"; false; }
}

# CONTROL — green before and after by design. `lint.yml` is additive; the moment
# it starts editing `ci.yml`'s triggers or relaxing the credential gate on
# auto-tag, this spec has silently become a release-pipeline change, which is
# explicitly out of scope and under a standing operator hold.
@test "ci.yml's triggers and credential-gated job boundaries are UNCHANGED" {
  ci="$WORKFLOWS/ci.yml"
  [ -f "$ci" ]
  facts "$WORKFLOWS"
  # ci.yml stays scoped to main, on both triggers.
  printf '%s\n' "$output" | grep -qF "$(printf 'push_branches\tci.yml\tmain')"
  printf '%s\n' "$output" | grep -qF "$(printf 'pr_branches\tci.yml\tmain')"
  # And auto-tag stays gated on a push to main, which is what keeps the PAT off
  # every other event.
  grep -qF "github.event_name == 'push' && github.ref == 'refs/heads/main'" "$ci"
}
