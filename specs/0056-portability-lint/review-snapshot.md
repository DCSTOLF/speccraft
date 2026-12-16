---
id: "0056"
title: "A portability lint: actionlint plus a retired-label policy check it cannot replace, the zsh unmatched-glob class, and a sweep blind to its own subject"
status: draft
created: 2026-12-14
authors: [claude]
packages: [".github/workflows", "commands", "hooks", "tests/hooks"]
related-specs: ["0029", "0030", "0050", "0054", "0055"]
domains: [cross-env-portability, ci-and-e2e]
---

# Spec 0056 — A portability lint: actionlint plus a retired-label policy check it cannot replace, the zsh unmatched-glob class, and a sweep blind to its own subject

## Why

Three portability hazards have each shipped past a fully green suite, and each is
invisible for a **structural** reason rather than a careless one. That is the
through-line, and it is the same one spec 0055 recorded: a check cannot catch a
hazard in a dimension it does not vary.

**(1) A retired runner label is a configuration error that presents as a human
cancellation — and `actionlint` would NOT have caught it.** `macos-14` was
retired after 2026-09-30 and both macOS jobs then cancelled in under a second
with no runner assigned and **zero steps**, reporting only `cancelled`. The
actual reason — `The configuration 'macos-14-arm64-us-default' is not
supported` — was visible **ONLY** in a check-run annotation, reachable via
`gh api repos/<o>/<r>/check-runs/<job-id>/annotations`. Diagnosing a zero-step
cancellation means **reading that annotation**; the job's own conclusion never
carries the reason.

⚠ Note the collision with a *different* signature this repo also records: a
macOS job `cancelled` with 0 steps at **~15 minutes** is runner **starvation**,
not a config error. The duration **narrows** which of the two hypotheses to
test first — it does not establish either, and the annotation is what confirms
it. Spec 0055 hit starvation four times, twice on the same commit across a
`--failed` re-run.

**This spec's first draft claimed `actionlint` would have caught the retirement
the day the label died. That claim is false, and it was verified false against
upstream source** (`rhysd/actionlint`, `rule_runner_label.go` at `main`,
checked 2026-12-14): `macos-14` is present both in the known-label list and in
the compatibility map, so a workflow carrying it lints **clean**. The list is a
**static table of label NAMES compiled into the release binary**; actionlint has
no view of GitHub's live runner fleet, so it cannot represent "this label still
parses but no longer schedules". Retirement is a change in *availability*, not
in *syntactic validity*, and no bundled-table linter can see it — not even a
future release that drops the label, since detection would then arrive on our
upgrade date rather than on the retirement date.

So `actionlint` is still worth adding, but **for what it actually does**: a
genuinely unknown or mistyped `runs-on` label, malformed `if:` expressions,
bad `needs:`/matrix references, deprecated action versions, and shellcheck over
`run:` blocks. The incident that motivated this spec needs a **separate, local
policy check** that encodes retirement as a repo decision — which is the one
place a retired-but-still-known label can be represented at all. Keeping the
two apart is the point: a lint that claims a guarantee it cannot deliver is
worse than no lint, because it ends the search for the real check.

**(2) Spec 0055 fixed ONE fatal zsh unmatched-glob loop and left EIGHT live.**
`review_round_sweep` was converted; these were not:

| site | glob shape | how it defends (verified 2026-12-15) | realistic unmatched case |
|---|---|---|---|
| `commands/sync.lib.sh:179` | infix `"$id"-*/` | `[ -d "$m" ] && matches+=(…)` — **`&&` accumulate, no `continue`** | no design dir for that id — **the normal not-found path** |
| `commands/init.lib.sh:174` | bare `/*` | `[ -e "$child" ] \|\| continue` | an empty workspace root |
| `commands/pm/new.lib.sh:20` (`pm_next_id`) | charclass `[0-9][0-9][0-9][0-9]-*` | `[ -d "$d" ] \|\| continue` | the **first brief ever** (the `max=0` branch the code explicitly anticipates) |
| `commands/arch/new.lib.sh:20` | charclass (same) | `[ -d "$d" ] \|\| continue` | the **first design ever** (same) |
| `commands/arch/orchestrate.lib.sh:245` | **TWO operands** in one `for` | guards the **derived** `$spec`, never `$d` | `specs/.archive/` absent — true of most host repos |
| `commands/spec/review.lib.sh:1890` | suffix `/*.out` | `[ -f "$f" ] \|\| continue` | a round with no `.out` files |
| `commands/spec/consolidate.lib.sh:156` | suffix `/*.md` | `[ -e "$d" ] \|\| continue` | no domain files yet |
| `commands/spec/consolidate.lib.sh:380` (`consolidate_backfill_candidates`) | trailing-slash `/*/` | guards the **derived** `$d/spec.md`, never `$d` | a repo with no specs yet |

Two **measured** facts make these worse than they look, and both change what the
fix has to be:

- **`|| true` does NOT rescue a zsh `nomatch`.** It kills the whole script, not
  just the function. Re-measured on this spec's own review round against
  `pm_next_id` with an empty `product/` tree: bash printed `0001`, then `rc=0`,
  then `BASH-CALLER-SURVIVED`. zsh printed `pm_next_id:4: no matches found: …`
  and then **nothing at all** — no `rc=`, no survival marker, with the `||`
  branch never taken. So every mitigation that works for an ordinary non-zero
  exit is irrelevant here, and **`/speccraft:pm:new` creating the first brief
  ever is fatal on macOS today.**
- **Each site carries a bash-only defence, and that defence is the MARKER OF THE
  BUG rather than a fix — but they are NOT all the same shape, and the first
  draft of this spec wrongly said they were.** Verified per-site in the table
  above: **four** guard the loop variable with `[ -e/-d "$x" ] || continue`,
  **one** uses an `&&` accumulate with no `continue` at all, **one** uses `-f`,
  and **two guard a DERIVED path (`$d/spec.md`, `${d}spec.md`) and never test
  the glob variable itself.** All eight are nonetheless bash-safe (bash leaves
  an unmatched glob as a single literal element, and a literal path never
  satisfies `-e`/`-d`/`-f` and never resolves as a derived file), and **none is
  zsh-safe**: under zsh the loop aborts before the first iteration, so no guard
  of any shape ever runs. `consolidate.lib.sh:157` even comments *"literal glob
  (no matches) → skip"*, i.e. the author knowingly relied on the bash semantics.

  **That shape spread is load-bearing for the fix, not a detail.** A static
  guard or a mutation test built around `[ -e "$d" ] || continue` alone would
  match four of eight and quietly pass the rest — including the two whose only
  defence is a derived-path test, which is the form hardest to recognise on
  review. The two derived-path sites also need a decision the other six do not:
  what the loop should do when the parent directory is absent versus merely
  empty, since today both collapse into the same silent skip.

Nothing covers them: `tests/hooks/lib-zsh-safety.bats` asserts only that each lib
**sources** under zsh, plus two rows for one unrelated function. A function whose
body is zsh-fatal sources perfectly — which is the gap spec 0055 wrote into
`specs/domains/cross-env-portability.md` and this spec has to close in code.

**(3) The portability sweep cannot see a GNU-only form inside a one-line
function.** `tests-portability-sweep.bats`'s `mention_only_filter` drops any line
matching `\(\)[[:space:]]*\{` — a clause meant to exempt fixture **builders**
(`make_gnu_tool() {`) — so `f() { grep -P "x"; }` is filtered out as
mention-only. Keyed on the function-definition *shape* rather than on the
builders' *names*, it swallows a genuine execution sharing a line with its
`() {`. Re-verified live with a three-file repro: the sweep's own
`gnu_form_pattern` detects all three raw, and after the filter the one-liner is
the only one dropped.

**(4) `claude plugin validate` was deliberately deferred here by spec 0055**, so
the two hermetic linters are designed as **one** job rather than racing each
other into `ci.yml`. It is a check that exists, applies, and had never been
invoked in this repo's history; the first run flagged all five hook entries.

**(5) A precondition that had to be fixed before this spec could be reviewed at
all.** Review round 1 of *this* spec came back with one substantive
`changes-requested` and one `approve-with-comments` — and the round was
nonetheless **INERT**, because the second verdict's attestation was rejected on
a failure that was not one. `review_validate_reference_access`'s read-failure
arm fired on the *presence* of any `reference_access_failures` entry without
asking **which** path failed, and a `cli`-mode reviewer had honestly reported
that it was handed no payload **file** — correct, and the validator's own
contract, since the payload-digest arm is scoped to `subagent` precisely
because a cli/acp reviewer receives the bytes on the transport. Its two
reference digests were byte-exact. So a reviewer was discarded for answering
honestly, `responses_complete` went false, no `review.md` was written, and the
defect would have recurred on **every** round — the review→revise loop could
not terminate while it stood.

Fixed ahead of this spec's own ACs, by operator ruling, scoped so that only a
failure naming an **expected reference path** invalidates a verdict. It opens
no hole: a reference genuinely unread is also absent from `reference_access`
and is still caught as `invalid:missing-path`. Pinned by a **matched pair** —
a failure for a non-reference path is accepted, a failure for an expected
reference is still rejected — and both directions were mutation-proved, since a
fix that merely stopped reading the failures list would green the first row and
silently drop the gate. Counted in this spec's row-count floor (AC7), not
treated as free.

## What

A hermetic lint job, plus the fixes it would have caught.

- Add `actionlint` (pinned) over `.github/workflows/`, add a **separate local
  retired-label policy check**, and make `claude plugin validate` routine — all
  **in the same job**. No macOS runner, no credentials, no network beyond
  fetching the pinned linter. The two label checks stay distinct on purpose:
  `actionlint` owns "is this label known?", the policy check owns "has this
  repo retired it?", and only the second could have caught the incident.
- Convert all eight remaining glob loops to the `find`-fed-through-a-here-doc
  idiom with `LC_ALL=C sort`, matching `review_subagent_active_list` and the
  converted `review_round_sweep`. Add a static guard forbidding the shape so it
  cannot return.
- Narrow `mention_only_filter` to the fixture-**builder names** rather than the
  `() {` shape.
- Every fix gets a parity row that **EXECUTES** the body under bash and zsh,
  because bats runs under bash and cannot otherwise see any of this.

## Acceptance criteria

1. **`actionlint`, at a PINNED version, runs in CI as a hermetic job and FAILS
   on a genuinely UNKNOWN `runs-on` label** — not on a retired-but-known one,
   which it accepts (see Why (1)). The fixture carries a label actionlint's
   bundled table cannot contain, and the row asserts the **runner-label
   diagnostic specifically**, not merely a non-zero exit, so an unrelated lint
   error cannot green it. The job needs no macOS runner and no credentials, and
   the shipped workflows pass it. **Negative:** changing ONLY the label to a
   valid one clears that diagnostic, so the row is not asserting a constant.
   The version is pinned because the bundled label table is part of the
   binary: an unpinned upgrade silently changes what this AC tests.

1a. **A separate, local `runs-on` POLICY check fails on a retired-but-known
   label**, which is the only mechanism that addresses the actual incident.
   Retired labels are an explicit, commented repo list (`macos-14` its first
   entry, with its retirement date and the annotation text observed), checked
   against every `runs-on` in `.github/workflows/`. It is deliberately
   **separate from `actionlint`** and deliberately **local policy, not a claim
   about upstream**. **Mutation-tested both ways:** a workflow using a retired
   label fails, and removing that label from the policy list makes the same
   workflow pass — so the row is pinned to the list's contents rather than to
   the fixture's existence. The check must also be shown to run against the
   **real** `.github/workflows/` tree, not only a fixture, or it can pass while
   inert on the thing it exists to protect.
2. **`claude plugin validate` runs in that same job, and its OUTPUT is the
   oracle — never its exit status**, which is `0` whether or not it warns. A
   fixture with a bare `${CLAUDE_PLUGIN_ROOT}` placeholder makes it report, and
   a row branching on `$status` is explicitly forbidden as inert (spec 0055
   measured exactly 5 warnings before the fix and 0 after, at exit 0 both times).

   **Because the oracle is output, ABSENCE OF A WARNING IS NOT A PASS** — it is
   also what a missing binary, an aborted run, or a run pointed at the wrong
   directory produces. So the gate additionally requires **positive evidence
   that validation executed against the intended target**: the same wrapper
   runs the real plugin root and the warning fixture, the resolved target path
   is echoed into the job log, and a non-zero *invocation* failure (binary
   absent, crash, unreadable root) **fails the job on its own**, separately
   from warning classification. Without that split, the most likely way this
   check dies is silently — exactly how it went un-run for the repo's entire
   history before spec 0055 invoked it once.
3. **All eight glob loops enumerate with `find` fed through a here-doc**, with
   `LC_ALL=C sort` preserving the glob's deterministic order and the dotfile
   exclusion preserved where the glob provided it by construction.

   **The per-site scan contract is stated, not left to the idiom.** For each
   site: whether it enumerates directories or files, whether a **symlink** to
   one is accepted (today's `-d`/`-f`/`-e` tests follow symlinks, so a bare
   `find -type d`/`-type f` would silently narrow the accepted set), and what
   distinguishes a **missing** parent directory from an **empty** one from a
   **scan failure** — today all three collapse into the same silent skip, and
   the two derived-path sites cannot tell them apart at all.
   `arch/orchestrate.lib.sh:245` additionally must preserve its
   **active-before-archive traversal order**, which is semantic (a live spec
   must win over an archived one of the same id), not incidental.

   Filenames are preserved **losslessly**, or the line-oriented form is
   justified against a stated, enforced restriction — a newline-delimited
   `find` listing splits a legal filename, which is a new defect introduced by
   the fix for an old one.

   A static guard forbids the shape across `commands/` and `hooks/`, and is
   **mutation-tested against EVERY syntactic variant the eight sites actually
   exhibit** — bare `/*`, suffix `/*.md`, trailing-slash `/*/`, an infix
   `"$id"-*/`, a bracket class, and **two glob operands in one `for`** — not
   only the simplest form. A guard mutation-tested on `for x in "$dir"/*`
   alone matches four of the eight (see Why (2)) and passes the rest. The guard
   must also be shown **not** to fire on a comment or on prose describing the
   hazard: `review-round.lib.sh:363`, `review-round.lib.sh:1167` and
   `review-codex.lib.sh:1012` all contain the forbidden shape inside comments
   explaining why it was removed, and a guard that reds the tree on its own
   documentation gets weakened rather than obeyed (spec 0049's recorded class).
4. **Each converted function has a parity row executing it under bash AND zsh
   against an EMPTY directory** — the unmatched case — asserting identical
   stdout, identical stderr-vs-clean, and identical rc. zsh is **required**,
   never silently skipped. Each row must be shown to fail against the pre-fix
   body, or it proves nothing.

   **Comparing results alone cannot see this bug, and that is why the row needs
   a post-call marker.** A zsh `nomatch` kills the whole script, so for a
   function whose expected result is already empty-and-nonzero the two shells
   agree on every observable the row would otherwise check. Measured on this
   spec's own review round, against `consolidate_backfill_candidates` with an
   empty `specs/`: zsh printed the `no matches found:` diagnostic and then
   **neither the `|| echo rc=$?` branch nor a following survival marker ran at
   all**. Against `pm_next_id` with an empty `product/`, bash printed `0001`,
   `rc=0`, `BASH-CALLER-SURVIVED`; zsh printed the diagnostic and nothing else.

   So each row must: capture stdout and stderr **separately**, record the
   function's status **from within the calling shell** (not from the shell
   process's own exit), and **assert a literal marker printed AFTER the call**
   — the marker is the only thing that distinguishes "returned non-zero" from
   "took the interpreter with it". Reuse the existing self-tested parity
   harness rather than adding a second one.

   ⚠ The probes written for this spec's own Why section hit the recorded
   inert-assertion class immediately: the first zsh probe named a function that
   **does not exist** (`pm_new_next_id`; the real name is `pm_next_id`), and
   `command not found` satisfied the negative perfectly — rc non-zero, no
   output, marker printed. Every parity row must therefore also assert the
   function was actually **found and run**.
5. **Each conversion carries a POSITIVE control beside the negative**: the loop
   must still do its work on a **non-empty** directory. A fix that reached green
   by never iterating would satisfy the negative just as well — this is spec
   0055's recorded "it no longer aborts" trap.
6. **`tests-portability-sweep.bats` detects a GNU-only form inside a one-line
   `f() { cmd; }`**, pinned by a planted one-liner in a file carrying no
   exemptions of its own. The fixture-builder exemptions **still work**, pinned
   by a row proving the narrowing introduced no false positive — the sweep must
   stay green over the real tree.

   **The exemption boundary is named explicitly, because the current filter's
   builder-name exclusions are unanchored** and `spec-consolidate.bats` defines
   a separate `tac` shadow of its own. The discriminating case is therefore
   neither a harmless builder fixture nor an unrelated one-liner, but **a real
   GNU-only execution sharing a line with an exempt builder name** — that is
   the row that proves the narrowing keyed on names rather than on the `() {`
   shape. The exempt set is an enumerated, commented list, and a row asserts
   that a name NOT on it is not exempted by resembling one.
7. **The suite stays green at its exact measured row count**, and the new floor
   is recorded in `plan.md` and `changelog.md` **with its derivation**. Row
   counts are `-eq`, pattern-occurrence counts stay `-ge`, and the count is
   cross-checked with `bats --count` and `grep -c '^@test'` — never `find`,
   which over-counts by exactly 2 here.

   **Baseline entering implementation: 1223** (spec 0055 closed at 1221; the
   Why (5) precondition fix added exactly 2). Both oracles agree at 1223.

   ⚠ **`tests/hooks/spec-review-payload.bats` is row-count-pinned by
   `spec-review-payload-floor.bats`**, which hardcodes `120` *and* diffs the
   `@test` names against a base-commit baseline asserting `differing -eq 0`. So
   **adding any row to that file reds the floor**, as the precondition fix's
   first draft did. A new attestation row belongs in
   `spec-review-attestation.bats`, which carries no such pin. Any AC here that
   adds rows must check which files are floor-pinned before choosing a home.

## Out of scope

- The **unguarded `rm -f "$tmp"`** at `review-round.lib.sh:611`. It is its own
  owed spec and needs a ruling on whether the writer may `rm -rf` a stale temp
  **directory** — which would destroy spec 0055's quarantine fault injection.
- Making `consolidate_assert_domain_invariants` accept the
  `(spec NNNN, amended by spec NNNN)` and `(backfilled from spec NNNN)` suffix
  forms. It currently fails on **6 of 13** domain files and is effectively dead
  as a guard, but that is a separate cleanup.
- Any change to the **release pipeline** itself, and any version bump, tag or
  merge. The 2026-12-10 operator ruling to publish nothing still stands.
- **Backfilling specs 0042–0046** into `specs/domains/` (five closed specs cited
  in zero domain files). That is a `/speccraft:sync` backfill, not a lint.
- Fixing the **one-line-function blindness in any sweep other than**
  `tests-portability-sweep.bats`.

## Open questions

1. ~~**Does `actionlint` belong in `ci.yml` or its own workflow file?**~~
   **RESOLVED by review round 1 — feature-branch coverage is NOT optional, it
   is an acceptance case.** The whole rationale for a hermetic lint is that it
   reports without waiting for a macOS job to be scheduled, and today `ci.yml`
   triggers only on push to `main` and PRs targeting `main`, so a push to a
   feature branch with no open PR triggers **nothing at all**. Leaving the
   trigger surface to planning would have let the spec ship a lint that is
   green and unreachable on exactly the branch a developer is working on. The
   lint job's triggers must therefore cover **feature-branch pushes as well as
   PRs targeting `main`**, asserted explicitly, with fixture runs kept in a
   lane that actually provisions the pinned tools.
2. **Is the `runs-on` fixture checked in, or generated?** A checked-in workflow
   file carrying a deliberately invalid label may itself be linted by the real
   job and fail it. A generated fixture in `$TEST_DIR` avoids that but needs
   `actionlint` on `PATH` at test time. Note this now applies to **two**
   fixtures with different needs: AC1's unknown-label fixture (needs
   `actionlint`) and AC1a's retired-label fixture (needs only the local policy
   check, so it can run in the ordinary bats lane).
3. **Does the narrowed `mention_only_filter` need the `() {` clause at all**, or
   do the builder names fully replace it? To be answered by running the narrowed
   filter over the real tree and counting false positives, per spec 0055's
   "the oracle is running it, not reading it".
