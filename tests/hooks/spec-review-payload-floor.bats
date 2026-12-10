#!/usr/bin/env bats
# Spec 0055 ACs 4 / 5 / 9 — the 0052 corpus arm's three defects.
#
# WHY THIS IS A SEPARATE FILE. Every assertion here is ABOUT
# `tests/hooks/spec-review-payload.bats`, and the obvious place to put them is
# inside it. That would break spec 0055's own AC10 floor, which pins that file
# at exactly 120 `@test` names with exactly one differing from `19317e5` — the
# gate that makes the AC9 rename auditable. A row added there moves the count
# and the pin can no longer tell a deliberate rename from drift.
#
# PATTERN HYGIENE, and it is load-bearing twice over:
#
#   1. Every needle matched against the sibling is BRACKET-ESCAPED
#      (`archiv[e]`), so a repo-wide search for the real phrase does not hit
#      THIS file and report the defect as still present.
#      ⚠ A bracket class only means anything to a REGEX grep. The first draft
#      spelled these `grep -qF`, which takes `[e]` LITERALLY — so two rows
#      searched for text that exists nowhere and passed vacuously. Caught by
#      the mutation control below, which is the entire reason it is there.
#      Bracket-escaped needles use plain `grep -q`; only brackets-free needles
#      may use `-F`.
#   2. Prose needles are short and `grep -F` on ONE logical line. A multi-word
#      phrase spanning a wrap is invisible to a line-based grep, which is how
#      an absence assertion passes while the sentence is still there.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  ARM="$PLUGIN_DIR/tests/hooks/spec-review-payload.bats"
  # The AC9 name baseline, named ONCE. It is a historical object, which is why
  # the row that reads it has to check for its presence first — see there.
  BASE_COMMIT="19317e5"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_DIR"
}

# arm_copy — a writable copy of the sibling, for the mutation controls. Copied
# rather than edited in place: these rows must leave the checkout identical.
arm_copy() {
  cp "$ARM" "$TEST_DIR/arm.bats"
  printf '%s\n' "$TEST_DIR/arm.bats"
}

# live_arm_block [<file>] — the BODY of the live-corpus `@test` in the sibling.
#
# Every assertion about that arm is scoped to this block, never grepped over
# the whole file. That is not tidiness: the first draft asserted
# `review_effective_limit argv` file-wide and passed VACUOUSLY on line 958, an
# unrelated row that tests that helper directly. Fourth sighting of the
# whole-file-grep trap in this spec.
#
# Located by a MARKER INSIDE the block (`largest_archived_spec`), not by its
# title — AC9 renames that title, so a name anchor would break the instant T23
# lands, and a row that breaks on the fix it is checking is worthless.
live_arm_block() {
  awk '
    /^@test /    { inb = 1; buf = $0 "\n"; next }
    inb && /^}$/ { if (buf ~ /largest_archived_spec/) { printf "%s", buf; exit } inb = 0; buf = ""; next }
    inb          { buf = buf $0 "\n" }
  ' "${1:-$ARM}"
}

@test "the live-corpus block extractor finds exactly one non-empty block" {
  # Without this, all three scoped rows below pass vacuously the moment the
  # marker moves or the block's closing brace is indented.
  local block n
  block="$(live_arm_block)"
  [ -n "$block" ] || {
    echo "the extractor found no live-corpus block; every scoped row below" >&2
    echo "would pass on an empty haystack" >&2
    return 1
  }
  n="$(printf '%s\n' "$block" | grep -c '^@test ')"
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 @test header in the extracted block, got $n" >&2
    return 1
  }
  printf '%s\n' "$block" | grep -q 'largest_archived_spec' || {
    echo "the extracted block is not the live-corpus arm" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC4 — no comment claims an archive entry cannot red the arm.
#
# The sentence is contradicted EIGHT LINES BELOW by the spec-0054 amendment
# explaining that a new archive entry did exactly that: 0054's own spec.md is
# 85,338 B, more than double the previous largest, pushing the tiered
# composition over the argv limit. A comment that the code under it refutes is
# worse than no comment — a reader trusts it and stops looking.
# ---------------------------------------------------------------------------

@test "no comment in the 0052 corpus arm claims an archive entry cannot red it" {
  # Bracket-escaped so this row does not match its own source. One logical
  # line of the sibling carries the whole clause, so a line-based grep sees it.
  live_arm_block | grep -q 'neither can a new archiv[e]' && {
    echo "the superseded claim is still there:" >&2
    live_arm_block | grep -n 'neither can a new archiv[e]' >&2
    echo "it is refuted by the amendment eight lines below it." >&2
    return 1
  }
  return 0
}

@test "the superseded-claim row bites when the sentence is restored" {
  local arm
  arm="$(arm_copy)"
  # Put the sentence back INSIDE the live-corpus block, then run the SAME
  # predicate against the copy. If this does not fail, the row above proves
  # nothing.
  #
  # ⚠ The first draft APPENDED the sentence to the end of the file. That is
  # outside every `@test` block, so `live_arm_block` never saw it — and the row
  # passed anyway, because it was finding the REAL sentence still present in the
  # unfixed arm. A control that only works while the defect is unfixed is the
  # exact inverse of a control. It surfaced the moment T22 deleted the
  # sentence, which is the only reason it was caught at all.
  awk '
    !ins && /largest_archived_spec .\$archive./ {
      print
      print "  # unrelated spec:close cannot red this and neither can a new archive entry."
      ins = 1
      next
    }
    { print }
    END { if (!ins) exit 3 }
  ' "$arm" > "$arm.mut" || {
    echo "the insertion anchor was not found in the copy, so nothing was injected" >&2
    return 1
  }
  mv "$arm.mut" "$arm"
  # The injection is verified to have landed INSIDE the extracted block before
  # the predicate is trusted to have detected it.
  live_arm_block "$arm" | grep -qF 'neither can a new archive entry' || {
    echo "the sentence was injected but the extracted block does not contain it;" >&2
    echo "the anchor is outside the live-corpus block" >&2
    return 1
  }
  if ! live_arm_block "$arm" | grep -q 'neither can a new archiv[e]'; then
    echo "the restored sentence was not detected, so the AC4 row is inert" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# AC5 — the arm branches on the EFFECTIVE argv limit, not the compiled default.
#
# `review_budget_check` reads the effective limit, so a branch taken on the
# compiled default disagrees with the assertion inside it the moment
# `REVIEW_MAX_ARGV_BYTES` is exported. Same class as spec 0051's T6, which
# depended on ambient `PATH` and failed at close having passed all through
# implementation.
# ---------------------------------------------------------------------------

@test "the corpus arm branches on the effective argv limit, not the compiled default" {
  live_arm_block | grep -qF 'review_effective_limit argv' || {
    echo "the arm never consults the effective argv limit:" >&2
    live_arm_block | grep -nF 'REVIEW_MAX_ARGV_BYTES_DEFAULT' >&2
    echo "a branch on the compiled default disagrees with review_budget_check," >&2
    echo "which reads the effective one." >&2
    return 1
  }
}

@test "the pre-fix corpus-arm branch misclassifies under an exported REVIEW_MAX_ARGV_BYTES" {
  source "$LIB"
  # The defect REPRODUCED AND RUN, not merely asserted about. An override ABOVE
  # the live tiered size makes the two disagree: the compiled-default branch
  # says "over argv" while the budget check, reading the effective limit, says
  # "ok" — so the pre-fix body would assert `refuse:argv-limit` and get `ok`.
  local tiered=104000
  export REVIEW_MAX_ARGV_BYTES=200000

  # What the OLD branch condition decided...
  local old_taken=0
  [ "$tiered" -le "$REVIEW_MAX_ARGV_BYTES_DEFAULT" ] || old_taken=1
  [ "$old_taken" -eq 1 ] || {
    echo "the scenario does not exercise the old branch at all" >&2
    return 1
  }
  # ...versus what the assertion inside it would have found.
  local got
  got="$(review_budget_check "$tiered" argv)"
  [ "$got" = "ok" ] || {
    echo "expected the effective limit to pass this size, got '$got'" >&2
    return 1
  }
  # So the old body would have demanded refuse:argv-limit and been handed ok.
  [ "$got" != "refuse:argv-limit" ] || {
    echo "the two limits agreed, so this scenario cannot show the misclassification" >&2
    return 1
  }

  # And the FIXED condition declines to take the branch at all, which is the
  # whole correction: branch and assertion now read the same limit.
  local new_taken=0
  [ "$tiered" -le "$(review_effective_limit argv)" ] || new_taken=1
  [ "$new_taken" -eq 0 ] || {
    echo "the effective-limit condition still took the over-argv branch" >&2
    return 1
  }
  unset REVIEW_MAX_ARGV_BYTES
}

# ---------------------------------------------------------------------------
# AC9 — the test name matches what the body asserts.
#
# The body asserts the PAYLOAD bound (that is the spec-0054 amendment's whole
# point); the name still said "under the argv limit". The sibling static-corpus
# row legitimately asserts argv and keeps its wording, which is why this cannot
# be a blanket rename.
# ---------------------------------------------------------------------------

@test "the test-name row bites when the old argv name is restored" {
  local arm t_old base differing names
  # THE BASELINE IS A HISTORICAL OBJECT, and CI does not have it. Every job uses
  # `actions/checkout@v4` at its default `fetch-depth: 1`, so the commit is
  # simply absent on the runner: `git show` dies with "invalid object name", the
  # pipeline's status becomes grep's, and the row reds with a diagnostic that
  # says nothing whatever about the property under test. That is exactly how it
  # failed on run 48609309686 — Linux AND macOS — while passing locally.
  #
  # SKIP with a stated reason rather than fail, and the reasoning is the same as
  # the live-corpus arm's archive-absent skip. What this row provides is a
  # CONTROL over a spec-local gate, and the gate itself is T23's `done:`
  # predicate, which runs at close time in a full checkout. On a shallow clone
  # the control is unavailable; reporting that honestly costs the control there
  # and nothing else, whereas failing reds every CI run for a reason unrelated
  # to the code. Deepening the checkout for one row is the other option and is
  # deliberately not taken: a suite that needs git history to pass is a worse
  # dependency than a row that states when it cannot run.
  #
  # Checked with `cat-file -e` rather than by letting `git show` fail, so the
  # skip is a decision this row makes rather than a side effect of a broken
  # pipeline.
  git -C "$PLUGIN_DIR" cat-file -e "${BASE_COMMIT}^{commit}" 2>/dev/null || {
    skip "the $BASE_COMMIT name baseline is absent (shallow checkout: actions/checkout defaults to fetch-depth 1)"
  }
  arm="$(arm_copy)"
  t_old='@test "the live .speccraft plus the largest archived spec composes under the argv limit while a full paste exceeds it by more than 2x" {'

  # A genuine REVERT of the rename, not an append.
  #
  # ⚠ The first draft APPENDED `$t_old` to the copy. The old name is IN the
  # 19317e5 baseline, so appending it moves the differing count by exactly
  # zero — and the row passed only because the rename had not landed yet
  # (0 != 1 held for a reason that had nothing to do with the injection). The
  # instant T23 renamed the title the count became 1 and this row failed,
  # which is the only reason the flaw was found. Same shape as the AC4 control
  # one row up: an injection that does not change what it claims to change.
  #
  # The line is located by a fragment of the title rather than by either full
  # name, so this row does not have to be edited every time the title is
  # reworded, and a repo-wide search for the shipped name does not hit here.
  awk -v old="$t_old" '
    !ins && /^@test .*largest archived spec composes under the/ { print old; ins = 1; next }
    { print }
    END { if (!ins) exit 3 }
  ' "$arm" > "$arm.rev" || {
    echo "the live-corpus @test line was not found, so nothing was reverted" >&2
    return 1
  }
  mv "$arm.rev" "$arm"

  # A replacement, so the name COUNT must be untouched — proof the awk
  # substituted rather than dropped or duplicated the line.
  names="$(grep -c '^@test ' "$arm")"
  [ "$names" -eq 120 ] || {
    echo "the revert changed the @test count to $names; it must substitute in place" >&2
    return 1
  }

  base="$TEST_DIR/base-names.txt"
  git -C "$PLUGIN_DIR" show "$BASE_COMMIT:tests/hooks/spec-review-payload.bats" \
    | grep '^@test' > "$base"
  differing="$(grep '^@test' "$arm" | grep -Fxv -f "$base" | wc -l | tr -d ' ')"
  # A true revert restores the baseline EXACTLY. Asserting 0 rather than merely
  # "not 1" also proves the baseline comparison itself discriminates, which a
  # negated count cannot.
  [ "$differing" -eq 0 ] || {
    echo "reverting the rename left $differing name(s) differing from 19317e5," >&2
    echo "so the AC9 gate cannot tell the rename from its own reversal" >&2
    grep '^@test' "$arm" | grep -Fxv -f "$base" >&2
    return 1
  }
}

@test "the live corpus arm asserts the payload bound its name will claim" {
  # The positive half of AC9: the body really does assert the payload limit, so
  # the renamed title is accurate rather than merely different. Bracket-escaped
  # against self-match.
  live_arm_block | grep -q 'REVIEW_MAX_PAYLOAD_BYTES_DEFAUL[T]' || {
    echo "the arm does not assert the payload bound; a name claiming it would" >&2
    echo "be a second false comment rather than a fix" >&2
    return 1
  }
}
