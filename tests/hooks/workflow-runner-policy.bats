#!/usr/bin/env bats
# Spec 0056 T1/T2 (AC1a, AC1b) — `speccraft-state lint-workflows`.
#
# WHY THIS EXISTS AT ALL, and why it is NOT actionlint's job.
#
# A retired runner label is the defect that triggered this spec: `ci.yml` pinned
# `runs-on: macos-14`, GitHub retired that configuration, and both macOS jobs
# cancelled in under a second with zero steps — reading, to a human, like
# somebody had cancelled the run. `actionlint` cannot catch that class: its
# known-label list and its compat map are STATIC TABLES COMPILED INTO THE
# BINARY, so a pinned label stays "known" until someone cuts a new release. The
# spec measured this at `main` and withdrew the claim that actionlint would have
# caught it.
#
# So this check is deliberately PROSPECTIVE rather than retrospective: it does
# not know which labels are dead, it forbids the SHAPE that can die. A
# version-pinned label with no stated reason is the shape; `*-latest` cannot
# retire. That limit is not a footnote — AC1a requires the tool to confess it in
# its own output, which is what the last test here pins. A check that quietly
# implied it detected retirement would be worse than no check.
#
# TDD note: every row below is RED until T2 lands, and they are all red the SAME
# way — `lint-workflows` is not a subcommand yet, so `run()` answers with its
# usage error. That includes the real-tree row, which is a regression FLOOR:
# zero of this repo's 9 `runs-on` values are pinned today, and a floor that
# cannot run is not green.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  if [ ! -x "$PLUGIN_DIR/bin/speccraft-state" ]; then
    ( cd "$PLUGIN_DIR/tools" && go build -o ../bin/speccraft-state ./cmd/speccraft-state )
  fi
  export PATH="$PLUGIN_DIR/bin:$PATH"
  export PLUGIN_DIR
  # mktemp -d, not $BATS_TEST_TMPDIR: this repo pins Bats 1.2.1, where that
  # variable does not exist. Reading it yields an empty string, so the fixture
  # root becomes "/workflows" and every row fails in setup — red, but for a
  # reason that has nothing to do with the subcommand under test.
  TEST_DIR="$(mktemp -d)"
  WF="$TEST_DIR/workflows"
  mkdir -p "$WF"
  export TEST_DIR WF
}

teardown() {
  [ -n "${TEST_DIR:-}" ] && rm -rf "$TEST_DIR"
}

# Writes one workflow file. Keeps each test's fixture to the shape under test
# rather than a shared mega-fixture, so a failure names one form.
wf() {
  local name="$1"; shift
  printf '%s\n' "$@" > "$WF/$name.yml"
}

@test "lint-workflows FLAGS a version-pinned runs-on label with no justifying comment" {
  wf pinned \
    'name: p' \
    'on: push' \
    'jobs:' \
    '  build:' \
    '    runs-on: macos-14' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "an unjustified pin must fail the policy check"; echo "$output"; false; }
  # Naming BOTH the job and the label: a diagnostic that says only "a pin was
  # found" sends the reader hunting across every workflow in the tree.
  echo "$output" | grep -q 'build'
  echo "$output" | grep -q 'macos-14'
}

@test "lint-workflows ACCEPTS a pin justified on the line immediately above" {
  wf justified \
    'name: j' \
    'on: push' \
    'jobs:' \
    '  build:' \
    '    # pinned deliberately: the x86 toolchain is not on macos-latest yet' \
    '    runs-on: macos-14' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -eq 0 ] || { echo "a justified pin is allowed; the policy forbids SILENT pins"; echo "$output"; false; }
}

@test "lint-workflows ACCEPTS a pin justified in a trailing comment on the runs-on line" {
  wf trailing \
    'name: t' \
    'on: push' \
    'jobs:' \
    '  build:' \
    '    runs-on: macos-14  # pinned deliberately: see the toolchain note above' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -eq 0 ] || { echo "a trailing justification is as visible as one above"; echo "$output"; false; }
}

# The discriminating negative for the two rows above. Without it, "is there a
# comment ANYWHERE in this job" would satisfy them both, and an unrelated
# comment three lines up would launder a silent pin.
@test "lint-workflows REJECTS a justification two lines above the runs-on line" {
  wf distant \
    'name: d' \
    'on: push' \
    'jobs:' \
    '  build:' \
    '    # pinned deliberately: this comment is too far away to be the reason' \
    '    timeout-minutes: 10' \
    '    runs-on: macos-14' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "only the IMMEDIATELY preceding line or a trailing comment counts"; echo "$output"; false; }
  echo "$output" | grep -q 'macos-14'
}

@test "lint-workflows reads the SCALAR form and names the job and the label" {
  wf scalar \
    'name: s' \
    'on: push' \
    'jobs:' \
    '  unit:' \
    '    runs-on: ubuntu-latest' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows --report "$WF"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo "$output" | grep -qE '^runs_on_form[[:space:]]+scalar$'
  echo "$output" | grep -q 'ubuntu-latest'
  echo "$output" | grep -q 'unit'
}

@test "lint-workflows reads the SEQUENCE form and flags a pinned member label" {
  wf sequence \
    'name: q' \
    'on: push' \
    'jobs:' \
    '  big:' \
    '    runs-on: [self-hosted, macos-14]' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows --report "$WF"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo "$output" | grep -q 'sequence'

  # And the policy pass must actually flag the pinned MEMBER, not pass the whole
  # sequence because its first element is fine.
  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "a pinned label inside a sequence is still a pin"; echo "$output"; false; }
  echo "$output" | grep -q 'macos-14'
}

@test "lint-workflows reads the group/labels MAPPING form and flags a pinned label" {
  wf mapping \
    'name: m' \
    'on: push' \
    'jobs:' \
    '  grouped:' \
    '    runs-on:' \
    '      group: my-group' \
    '      labels: [macos-14]' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows --report "$WF"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo "$output" | grep -q 'mapping'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "labels: under a group: still carries the pin"; echo "$output"; false; }
  echo "$output" | grep -q 'macos-14'
}

@test "lint-workflows resolves a statically enumerated matrix.os and flags a pinned value" {
  wf matrix \
    'name: x' \
    'on: push' \
    'jobs:' \
    '  spread:' \
    '    strategy:' \
    '      matrix:' \
    '        os: [ubuntu-latest, macos-14]' \
    '    runs-on: ${{ matrix.os }}' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "an indirected pin is still a pin; resolve the matrix"; echo "$output"; false; }
  echo "$output" | grep -q 'macos-14'
}

# FAIL CLOSED. The whole value of this check is that an unreviewable form is
# reported rather than skipped: a tool that silently passes what it cannot parse
# reports "0 pins" on a workflow it never read, which is precisely the
# false-confidence failure the retired label already cost eight weeks.
@test "lint-workflows FAILS CLOSED on a runs-on form it does not understand" {
  wf dynamic \
    'name: dyn' \
    'on: push' \
    'jobs:' \
    '  weird:' \
    '    runs-on: ${{ fromJSON(needs.pick.outputs.runner) }}' \
    '    steps:' \
    '      - run: true'

  run speccraft-state lint-workflows "$WF"
  [ "$status" -ne 0 ] || { echo "an unparseable runs-on must be reported, never skipped"; echo "$output"; false; }
  echo "$output" | grep -qi 'weird'
  # Distinctly named: an operator must be able to tell "I could not read this"
  # from "I read it and found a pin", because the remedies differ.
  echo "$output" | grep -qiE 'unsupported|unrecognis|unrecogniz|cannot determine'
}

# Regression floor, not a discovery: zero of this repo's 9 `runs-on` values are
# version-pinned today. The row exists so the next pin cannot land quietly.
@test "lint-workflows passes the real .github/workflows tree with zero pins" {
  run speccraft-state lint-workflows "$PLUGIN_DIR/.github/workflows"
  [ "$status" -eq 0 ] || { echo "the shipped workflows must satisfy the policy"; echo "$output"; false; }
}

# AC1a's honesty obligation, pinned as a test rather than trusted as a comment.
# It is asserted against --report so it holds on a CLEAN tree too: pinning it to
# the diagnostic path would mean the confession only ever appears once there is
# already a violation to explain.
@test "the policy check's header states that it detects NO retirement" {
  run speccraft-state lint-workflows --report "$PLUGIN_DIR/.github/workflows"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo "$output" | grep -q '^policy_scope'
  echo "$output" | grep -qi 'retirement'
  # Must say it does NOT detect it. A line merely containing the word would be
  # satisfied by "detects retirement", i.e. by the opposite claim.
  echo "$output" | grep -qiE 'not detect|does not|no retirement'
}
