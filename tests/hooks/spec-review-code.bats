#!/usr/bin/env bats
# Spec 0054 ACs 22 / 22a — review-code freezes ONE diff, and says what it left out.
#
# Today `spec:review-code` tells each agent to collect "the diff" itself. Two
# reviewers dispatched a second apart can therefore review DIFFERENT bytes: the
# working tree is live while a round runs. A verdict about bytes nobody can
# reproduce is not reviewable, and the payload digest a `subagent` attests
# (AC16) would be meaningless if the thing hashed were recomputed per agent.
#
# So the diff is computed exactly once, into the round dir, and every payload
# composes from that one artifact.
#
# AC22a is the other half, and it is not cosmetic. `git diff HEAD` excludes
# untracked files. A reviewer handed a diff with no mention of that assumes it
# saw everything that changed and approves a branch whose brand-new file it
# never read. This spec criticizes `/codex:adversarial-review` for sweeping
# untracked files in, so the opposite choice has to be STATED where the
# reviewer and the operator each see it — in the payload prose and on stdout.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  CMD="$PLUGIN_DIR/commands/spec/review-code.md"
  TPL="$PLUGIN_DIR/templates/prompts/review-code.md"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
  REPO="$TEST_DIR/repo"
  mkdir -p "$REPO/.speccraft"
  cd "$REPO"
}

teardown() {
  cd /
  rm -rf "$TEST_DIR"
}

assert_named_failure() {
  local pattern="$1"
  [ "$status" -ne 0 ] || {
    echo "expected non-zero exit, got 0; output: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF -- "$pattern" || {
    echo "expected output to name '$pattern'; got: $output" >&2
    return 1
  }
}

# mkrepo — a repo with one commit, one STAGED edit that the working tree
# reverses, and one untracked file.
#
# The staged-then-reversed edit is the shape that separates the three plausible
# implementations. `git diff` alone reports nothing (worktree == index after the
# revert is staged? no — worktree == HEAD), `git diff --cached` reports the
# staged edit, and `git diff HEAD` reports the net change against the commit.
# The spec names `git diff HEAD`, so only that answer is correct.
mkrepo() {
  git init -q .
  git config user.email t@example.com
  git config user.name  Test
  printf 'original\n' > tracked.txt
  printf 'second\n'   > other.txt
  git add tracked.txt other.txt
  git commit -q -m init
  # staged edit, then the working tree puts the original bytes back
  printf 'staged-change\n' > tracked.txt
  git add tracked.txt
  printf 'original\n' > tracked.txt
  # a real net change against HEAD, so the frozen diff is never empty
  printf 'second\nappended\n' > other.txt
  printf 'brand new and untracked\n' > untracked.txt
}

round_dir() {
  local d="$REPO/.speccraft/.review-rounds/round"
  mkdir -p "$d"
  printf '%s\n' "$d"
}

# ---------------------------------------------------------------------------
# AC22 — one diff, computed once
# ---------------------------------------------------------------------------

@test "review_freeze_diff writes exactly one artifact into the round dir" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"

  run review_freeze_diff "$d"
  [ "$status" -eq 0 ] || { echo "freeze failed: $output" >&2; return 1; }

  # It echoes the artifact path, and that path is inside the round dir.
  local art="$output"
  [ -f "$art" ] || { echo "no artifact at '$art'" >&2; return 1; }
  case "$art" in
    "$d"/*) : ;;
    *) echo "artifact '$art' is not inside the round dir '$d'" >&2; return 1 ;;
  esac

  # Exactly one diff artifact, not one per agent.
  local n
  n="$(find "$d" -maxdepth 1 -type f -name '*.diff' | wc -l | tr -d ' ')"
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 .diff artifact in the round dir, found $n:" >&2
    find "$d" -maxdepth 1 -type f -name '*.diff' >&2
    return 1
  }
}

@test "review_freeze_diff refuses a second materialization" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"

  run review_freeze_diff "$d"
  [ "$status" -eq 0 ]

  # The 0052 single-creation seam. A second freeze in the same round means two
  # reviewers can be handed two different diffs, which is the whole defect.
  run review_freeze_diff "$d"
  assert_named_failure 'already'
}

@test "the frozen diff is git diff HEAD, so a staged edit reversed in the tree is absent" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"
  local art; art="$(review_freeze_diff "$d")"

  # The reversed edit nets to nothing against HEAD. An implementation that used
  # `git diff --cached` would show it, and the two reviewers would disagree
  # about a change that does not exist.
  grep -qF 'staged-change' "$art" && {
    echo "a staged edit reversed in the working tree must not appear:" >&2
    cat "$art" >&2
    return 1
  }
  # ...while the genuine net change does appear.
  grep -qF 'appended' "$art" || {
    echo "the real net change against HEAD is missing:" >&2
    cat "$art" >&2
    return 1
  }
  return 0
}

@test "the frozen diff is byte-identical to git diff HEAD" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"
  local art; art="$(review_freeze_diff "$d")"

  git diff HEAD > "$TEST_DIR/expected.diff"
  cmp -s "$art" "$TEST_DIR/expected.diff" || {
    echo "frozen diff differs from 'git diff HEAD':" >&2
    diff "$TEST_DIR/expected.diff" "$art" >&2 || true
    return 1
  }
}

@test "with --base the frozen diff is git diff <ref>...HEAD" {
  source "$LIB"
  mkrepo
  # a second commit so <ref>...HEAD has something to say that `git diff HEAD`
  # does not: committed changes are invisible to the default form.
  printf 'committed-only\n' > committed.txt
  git add committed.txt
  git commit -q -m second
  local base; base="$(git rev-parse HEAD~1)"

  local d; d="$(round_dir)"
  local art; art="$(review_freeze_diff "$d" "$base")"

  git diff "$base"...HEAD > "$TEST_DIR/expected.diff"
  cmp -s "$art" "$TEST_DIR/expected.diff" || {
    echo "frozen --base diff differs from 'git diff <ref>...HEAD':" >&2
    diff "$TEST_DIR/expected.diff" "$art" >&2 || true
    return 1
  }
  grep -qF 'committed-only' "$art" || {
    echo "the committed change must be in a <ref>...HEAD diff:" >&2
    cat "$art" >&2
    return 1
  }
}

@test "an untracked file is absent from the frozen diff" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"
  local art; art="$(review_freeze_diff "$d")"

  grep -qF 'brand new and untracked' "$art" && {
    echo "untracked content must not be in the frozen diff:" >&2
    cat "$art" >&2
    return 1
  }
  grep -qF 'untracked.txt' "$art" && {
    echo "an untracked path must not be in the frozen diff:" >&2
    cat "$art" >&2
    return 1
  }
  return 0
}

@test "review_freeze_diff refuses a round dir that does not exist" {
  source "$LIB"
  mkrepo
  # A typo'd round dir must be a named error, not a diff written to a path
  # nobody composes from — which would dispatch an EMPTY diff to every agent.
  run review_freeze_diff "$REPO/.speccraft/.review-rounds/nope"
  assert_named_failure 'round'
}

@test "review_freeze_diff names an unknown base ref rather than freezing nothing" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"
  run review_freeze_diff "$d" no-such-ref
  assert_named_failure 'no-such-ref'
}

@test "review_freeze_diff on a clean tree still writes the artifact" {
  source "$LIB"
  git init -q .
  git config user.email t@example.com
  git config user.name  Test
  printf 'x\n' > a.txt
  git add a.txt
  git commit -q -m init

  local d; d="$(round_dir)"
  run review_freeze_diff "$d"
  [ "$status" -eq 0 ] || { echo "a clean tree must not be an error: $output" >&2; return 1; }
  # An empty-but-present artifact is what lets the composer and the budget
  # treat "nothing changed" as a round with a verdict rather than a crash.
  [ -f "$output" ] || { echo "no artifact for a clean tree" >&2; return 1; }
}

# ---------------------------------------------------------------------------
# AC22a — the exclusion is stated, in the payload and on stdout
# ---------------------------------------------------------------------------

@test "the code-review template names the untracked-file exclusion in prose" {
  # Not a comment and not a flag: prose the reviewer reads. A reviewer that is
  # not told assumes the diff is everything and approves a branch carrying a
  # file it never saw.
  grep -qiF 'untracked' "$TPL" || {
    echo "templates/prompts/review-code.md does not mention untracked files" >&2
    return 1
  }
  grep -qiE 'untracked files (are|were)? ?(deliberately )?(not|NOT)' "$TPL" || {
    echo "the mention must state the EXCLUSION, not merely use the word:" >&2
    grep -niF untracked "$TPL" >&2
    return 1
  }
}

@test "the composed payload carries the untracked-file exclusion" {
  source "$LIB"
  mkrepo
  # AC22a on the composed bytes, not on the template alone: a template line
  # dropped by the composer's substitution loop would leave the reviewer
  # uninformed while the template test above still passed.
  mkdir -p "$REPO/.speccraft"
  printf 'guardrails\n' > .speccraft/guardrails.md
  printf 'index\n'      > .speccraft/index.md
  printf '# arch\n'     > .speccraft/architecture.md
  printf '# conv\n'     > .speccraft/conventions.md
  printf '# spec\n'     > "$TEST_DIR/spec.md"

  local d; d="$(round_dir)"
  review_freeze_diff "$d" > /dev/null
  local art="$d/payload"
  review_materialize_payload "$art" \
    review_compose_payload "$TPL" "$TEST_DIR/spec.md" \
      --inline .speccraft/guardrails.md .speccraft/index.md \
      --reference .speccraft/architecture.md .speccraft/conventions.md \
      --digest-out "$d/digests" > /dev/null

  grep -qiF 'untracked' "$art" || {
    echo "the composed payload never names the untracked exclusion" >&2
    return 1
  }
}

@test "the review-code command repeats the untracked exclusion on stdout" {
  # The operator reading the round's output must see it too. The payload tells
  # the reviewer; stdout tells the human who has to decide whether the round
  # covered what they care about.
  grep -qiF 'untracked' "$CMD" || {
    echo "commands/spec/review-code.md does not mention untracked files" >&2
    return 1
  }
  grep -qiE 'stdout|report|surface|print' "$CMD" || {
    echo "the command body does not say the exclusion is reported" >&2
    return 1
  }
}

@test "the code-review template keeps a challenge framing" {
  # Spec: 'The code-review template keeps a challenge framing.' A template that
  # drifts to 'summarize the changes' yields agreeable nothing from every model.
  grep -qiE 'challenge|assume the diff is wrong|hunt for' "$TPL" || {
    echo "review-code.md lost its challenge framing:" >&2
    head -20 "$TPL" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC22 — no active spec
# ---------------------------------------------------------------------------

@test "the review-code command states the round runs with no active spec" {
  # 'With no active spec, review-code still runs and the payload says so; a
  # spec is not required.' review-code reviews a DIFF; refusing without a spec
  # would make it unusable on exactly the ad-hoc change it exists for.
  grep -qiE 'no active spec|without an active spec|if any' "$CMD" || {
    echo "review-code.md does not cover the no-active-spec case" >&2
    return 1
  }
  grep -qiE 'still run|does not require|not required|proceed' "$CMD" || {
    echo "review-code.md does not say the round still runs:" >&2
    grep -niE 'active spec' "$CMD" >&2
    return 1
  }
}

@test "the no-spec substitute names itself rather than being an empty section" {
  source "$LIB"
  mkrepo
  printf 'guardrails\n' > .speccraft/guardrails.md
  printf 'index\n'      > .speccraft/index.md
  printf '# arch\n'     > .speccraft/architecture.md
  printf '# conv\n'     > .speccraft/conventions.md

  # The command hands the composer a stand-in when no spec is active. An EMPTY
  # file would compose a 'Spec under review' heading with nothing under it,
  # which reads as a truncated payload rather than as a deliberate absence.
  local d; d="$(round_dir)"
  review_no_active_spec_notice > "$TEST_DIR/nospec.md"
  [ -s "$TEST_DIR/nospec.md" ] || {
    echo "the no-spec stand-in must not be empty" >&2
    return 1
  }
  grep -qiE 'no active spec|no spec is active' "$TEST_DIR/nospec.md" || {
    echo "the stand-in must say no spec is active; got:" >&2
    cat "$TEST_DIR/nospec.md" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Out of scope — the negative that keeps it out
# ---------------------------------------------------------------------------

@test "no --include-untracked option exists anywhere in the shipped surface" {
  # Explicitly out of scope. Pinned because it is the obvious next feature
  # request, and adding it would silently break AC22's reproducibility claim:
  # an untracked sweep is not reconstructable from a recorded HEAD.
  local hits
  hits="$(grep -rlF -- '--include-untracked' \
    "$PLUGIN_DIR/commands" "$PLUGIN_DIR/skills" "$PLUGIN_DIR/templates" \
    "$PLUGIN_DIR/agents" "$PLUGIN_DIR/hooks" 2>/dev/null || true)"
  [ -z "$hits" ] || {
    echo "--include-untracked is out of scope but appears in:" >&2
    printf '%s\n' "$hits" >&2
    return 1
  }
  # Premise check: the grep above must be capable of finding the string, or the
  # assertion is vacuous for the usual reason.
  printf -- 'x --include-untracked y\n' > "$TEST_DIR/canary.md"
  grep -rlF -- '--include-untracked' "$TEST_DIR" >/dev/null || {
    echo "the grep cannot find the string it is asserting absent" >&2
    return 1
  }
}

@test "review_freeze_diff rejects an unknown option" {
  source "$LIB"
  mkrepo
  local d; d="$(round_dir)"
  # So a future --include-untracked cannot arrive as a silently ignored word.
  run review_freeze_diff "$d" --include-untracked
  assert_named_failure 'include-untracked'
}

# ---------------------------------------------------------------------------
# Spec 0055 AC6 — the domain file's reproducibility claim is false.
#
# `specs/domains/spec-lifecycle.md` says one frozen hashable diff is what makes
# attestation meaningful "and `git diff HEAD` is exactly reproducible from the
# recorded `HEAD`". The second clause is wrong, and wrong in the direction that
# matters: `git diff HEAD` reads the WORKING TREE, so two checkouts at the same
# HEAD with different unstaged edits produce different diffs. Nothing about the
# recorded HEAD recovers the reviewed bytes. Only the frozen artifact does.
#
# The claim holds for the `--base` form alone, and only with BOTH endpoints
# pinned to commits — `<ref>...HEAD` where `<ref>` is a branch name moves too.
#
# ⚠ SCOPED TO ONE FILE BY PATH, deliberately, and a repo-wide absence grep is
# forbidden here. The phrase lives in seven files, among them
# `specs/.archive/0054-review-dispatch-modes/spec.md` and its
# `review-snapshot.md` — a CLOSED spec the immutability guardrail forbids
# editing — and `.speccraft/history.md`, which quotes it AS the defect. A
# repo-wide grep could only go green by violating a guardrail, so the only
# correct check is one addressed at the live domain file.
#
# This is also the first bats row that reads a `specs/domains/` file at all,
# which is why the drift could accumulate unnoticed.
# ---------------------------------------------------------------------------

DOMAIN_REL="specs/domains/spec-lifecycle.md"

domain_file() {
  printf '%s\n' "$PLUGIN_DIR/$DOMAIN_REL"
}

@test "the spec-lifecycle domain file exists and is read by name" {
  # Guards every row below: a renamed or moved domain file would otherwise make
  # the absence assertions pass on a haystack that is not there.
  local f; f="$(domain_file)"
  [ -f "$f" ] || {
    echo "$DOMAIN_REL is absent; every AC6 row below would pass vacuously" >&2
    return 1
  }
  [ -s "$f" ]
}

@test "spec-lifecycle.md no longer claims git diff HEAD is reproducible from HEAD" {
  local f; f="$(domain_file)"
  # Bracket-escaped so this row does not match its own source, and short enough
  # to sit on ONE logical line of the domain file — a multi-word phrase that
  # spans a wrap is invisible to a line-based grep, which is how an absence
  # assertion passes while the sentence is still there.
  grep -q 'exactly reproducible from the recorde[d]' "$f" && {
    echo "the false claim is still in $DOMAIN_REL:" >&2
    grep -n 'exactly reproducible from the recorde[d]' "$f" >&2
    echo "git diff HEAD reads the WORKING TREE: two checkouts at one HEAD with" >&2
    echo "different unstaged edits yield different diffs." >&2
    return 1
  }
  return 0
}

@test "the reproducibility-claim row bites when the old phrasing is restored" {
  local f copy; f="$(domain_file)"
  copy="$TEST_DIR/domain.md"
  cp "$f" "$copy"
  # Restored INSIDE the file the row actually reads, then the SAME predicate is
  # run against the copy. Appending is sound here only because the predicate is
  # a whole-file grep rather than a block extraction — stated, because the two
  # sibling controls in spec-review-payload-floor.bats were inert for exactly
  # the opposite reason.
  printf '%s\n' '- and `git diff HEAD` is exactly reproducible from the recorded `HEAD`' >> "$copy"
  grep -q 'exactly reproducible from the recorde[d]' "$copy" || {
    echo "the restored phrasing was not detected, so the AC6 row is inert" >&2
    return 1
  }
}

@test "spec-lifecycle.md names the frozen artifact as the reproducible record" {
  local f; f="$(domain_file)"
  grep -qF 'the frozen artifact is the reproducible record' "$f" || {
    echo "$DOMAIN_REL does not say WHICH thing is reproducible; deleting a false" >&2
    echo "claim without replacing it leaves the reader with no answer." >&2
    return 1
  }
}

@test "spec-lifecycle.md pins the ref-based claim to two commit endpoints" {
  local f; f="$(domain_file)"
  # The correction has to be specific: `<ref>...HEAD` is reproducible only when
  # `<ref>` is a commit. A branch name moves, and then the recorded form no
  # longer identifies the bytes either.
  grep -qF 'both endpoints pinned to commits' "$f" || {
    echo "$DOMAIN_REL does not state the condition under which the ref form IS" >&2
    echo "reproducible, which is the only part of the old claim worth keeping." >&2
    return 1
  }
}

@test "spec-lifecycle.md states the frozen artifact's lifetime is the round" {
  local f; f="$(domain_file)"
  # Without this the correction over-promises in the other direction: the
  # artifact is the reproducible record, but `review_round_cleanup` removes it,
  # so it is NOT an archive and nobody should plan to re-read it later.
  grep -qF 'for the lifetime of the round' "$f" || {
    echo "$DOMAIN_REL does not bound the frozen artifact's lifetime; cleanup" >&2
    echo "deletes it, so calling it the reproducible record without saying for" >&2
    echo "how long replaces one false impression with another." >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055 T44 — drift THIS SPEC introduced into the same domain file.
#
# AC3b registered a thirteenth failure reason, `codex-quarantine-failed`. The
# domain file still says "twelve", and its parenthesised list still holds the
# twelve. A count and a list that disagree with `REVIEW_FAILURE_REASONS` are
# worse than no list: the registry exists precisely so a reader can tell a new
# reason from a typo of an existing one, and the domain file is where a reader
# looks first.
#
# The same paragraph also omits the `cwd` field from the quarantine record,
# which AC3a made REQUIRED for `codex-plugin` — a record naming root but not
# cwd is permanently unresolvable, because the companion keys its job store by
# git workspace root.
#
# These rows read the registry from the LIB rather than hard-coding a number,
# so registering a fourteenth reason reds the domain file instead of silently
# making it stale again. That is the whole point: the count in prose cannot be
# maintained by hand, so it is maintained by a test that derives it.
# ---------------------------------------------------------------------------

reason_count() {
  source "$LIB"
  printf '%s\n' $REVIEW_FAILURE_REASONS | grep -c .
}

# spelled_number <n> — the English numeral the domain file would use. Bounded
# on purpose: past twenty the prose should be rewritten, not pluralised.
spelled_number() {
  case "$1" in
    12) printf 'twelve\n' ;; 13) printf 'thirteen\n' ;; 14) printf 'fourteen\n' ;;
    15) printf 'fifteen\n' ;; 16) printf 'sixteen\n' ;; 17) printf 'seventeen\n' ;;
    18) printf 'eighteen\n' ;; 19) printf 'nineteen\n' ;; 20) printf 'twenty\n' ;;
    *) return 1 ;;
  esac
}

@test "the registry-count helper agrees with the lib and is not hard-coded" {
  # Premise row. Without it the two rows below could pass against a miscount,
  # and a derived assertion is only as good as its derivation.
  local n; n="$(reason_count)"
  [ "$n" -ge 12 ] || {
    echo "the registry reports only $n reasons, which cannot be right" >&2
    return 1
  }
  source "$LIB"
  # Cross-checked a second way, so a word-splitting bug in the helper cannot
  # agree with itself.
  local via_grep
  via_grep="$(printf '%s\n' $REVIEW_FAILURE_REASONS | sort -u | grep -c .)"
  [ "$via_grep" -eq "$n" ] || {
    echo "the registry holds a duplicate: $n entries, $via_grep distinct" >&2
    return 1
  }
  spelled_number "$n" >/dev/null || {
    echo "no English numeral is mapped for $n reasons; extend spelled_number" >&2
    return 1
  }
}

@test "spec-lifecycle.md states the CURRENT number of failure reasons" {
  local f n want; f="$(domain_file)"
  n="$(reason_count)"
  want="$(spelled_number "$n")"
  grep -qF "$want \`failed <reason>\` tokens" "$f" || {
    echo "$DOMAIN_REL does not say \"$want\" failure-reason tokens, but" >&2
    echo "REVIEW_FAILURE_REASONS now holds $n. What it says instead:" >&2
    grep -nE '[a-z]+ `failed <reason>` tokens' "$f" >&2
    return 1
  }
}

@test "spec-lifecycle.md lists every registered failure reason" {
  local f r missing=0; f="$(domain_file)"
  source "$LIB"
  # Per reason, not a count — a list can have the right length and the wrong
  # members, which is exactly the state a hand-edited count leaves behind.
  for r in $REVIEW_FAILURE_REASONS; do
    grep -qF "\`$r\`" "$f" || { echo "unlisted in $DOMAIN_REL: $r" >&2; missing=1; }
  done
  [ "$missing" -eq 0 ] || {
    echo "the domain file's reason list is not the registry's" >&2
    return 1
  }
}

@test "spec-lifecycle.md names cwd as a required field of a codex-plugin quarantine" {
  local f; f="$(domain_file)"
  # AC3a made it required, and omitting it from the record makes the block
  # permanently unresolvable: the companion keys its job store by git workspace
  # root, so the probe cannot find the job without it.
  grep -qF 'job-store `cwd`' "$f" || {
    echo "$DOMAIN_REL describes the quarantine record without its cwd field;" >&2
    echo "a codex-plugin block naming root but not cwd can never be resolved." >&2
    return 1
  }
}
