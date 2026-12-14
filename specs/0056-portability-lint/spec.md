---
id: "0056"
title: "A portability lint: actionlint on the workflows, the zsh unmatched-glob class, and two sweeps blind to their own subject"
status: draft
created: 2026-12-14
authors: [claude]
packages: [".github/workflows", "commands", "hooks", "tests/hooks"]
related-specs: ["0029", "0030", "0050", "0054", "0055"]
domains: [cross-env-portability, ci-and-e2e]
---

# Spec 0056 — A portability lint: actionlint on the workflows, the zsh unmatched-glob class, and two sweeps blind to their own subject

## Why

Three portability hazards have each shipped past a fully green suite, and each is
invisible for a **structural** reason rather than a careless one. That is the
through-line, and it is the same one spec 0055 recorded: a check cannot catch a
hazard in a dimension it does not vary.

**(1) A retired runner label is a configuration error that presents as a human
cancellation.** `macos-14` was retired after 2026-09-30 and both macOS jobs then
cancelled in under a second with no runner assigned and **zero steps**, reporting
only `cancelled`. The actual reason — `The configuration
'macos-14-arm64-us-default' is not supported` — was visible **ONLY** in a
check-run annotation, reachable via
`gh api repos/<o>/<r>/check-runs/<job-id>/annotations`. This is the **third**
instance of a workflow-config error presenting as something else. `actionlint`
validates `runs-on` against the known runner set and would have caught it the day
the label died, on any branch, without waiting for a macOS job to be scheduled.

⚠ Note the collision with a *different* signature this repo also records: a
macOS job `cancelled` with 0 steps at **~15 minutes** is runner **starvation**,
not a config error. The discriminator is the duration, and both readings are
wrong without it. Spec 0055 hit starvation four times, twice on the same commit
across a `--failed` re-run.

**(2) Spec 0055 fixed ONE fatal zsh unmatched-glob loop and left EIGHT live.**
`review_round_sweep` was converted; these were not:

| site | realistic unmatched case |
|---|---|
| `commands/sync.lib.sh:179` | no design dir for that id — **the normal not-found path** |
| `commands/init.lib.sh:174` | an empty workspace root |
| `commands/pm/new.lib.sh:20` | the **first brief ever** (the `max=0` branch the code explicitly anticipates) |
| `commands/arch/new.lib.sh:20` | the **first design ever** (same) |
| `commands/arch/orchestrate.lib.sh:245` | `specs/.archive/` absent — true of most host repos |
| `commands/spec/review.lib.sh:1857` | a round with no `.out` files |
| `commands/spec/consolidate.lib.sh:156` | no domain files yet |
| `commands/spec/consolidate.lib.sh:380` | a repo with no specs yet |

Two **measured** facts make these worse than they look, and both change what the
fix has to be:

- **`|| true` does NOT rescue a zsh `nomatch`.** It kills the whole script, not
  just the function. A probe calling `f "$empty" || printf 'rc=%s\n' "$?"`
  printed the diagnostic and then **nothing at all** — neither the `rc=` nor a
  following `CALLER SURVIVED` marker. bash printed both. So every mitigation
  that works for an ordinary non-zero exit is irrelevant here.
- **All eight already carry `[ -e "$d" ] || continue` or `[ -d "$d" ] || continue`,
  and that guard is the MARKER OF THE BUG, not a fix.** It is the bash-only
  defence (bash leaves the unmatched glob as a single literal element); under zsh
  the loop aborts *before* the guard's first iteration. Its presence is precisely
  what makes these eight sites look safe on review. `consolidate.lib.sh:157` even
  comments *"literal glob (no matches) → skip"*, i.e. the author knowingly relied
  on the bash semantics.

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

## What

A hermetic lint job, plus the fixes it would have caught.

- Add `actionlint` over `.github/workflows/`, and make `claude plugin validate`
  routine **in the same job**. No macOS runner, no credentials, no network
  beyond fetching the linter.
- Convert all eight remaining glob loops to the `find`-fed-through-a-here-doc
  idiom with `LC_ALL=C sort`, matching `review_subagent_active_list` and the
  converted `review_round_sweep`. Add a static guard forbidding the shape so it
  cannot return.
- Narrow `mention_only_filter` to the fixture-**builder names** rather than the
  `() {` shape.
- Every fix gets a parity row that **EXECUTES** the body under bash and zsh,
  because bats runs under bash and cannot otherwise see any of this.

## Acceptance criteria

1. **`actionlint` runs in CI as a hermetic job and FAILS on an invalid
   `runs-on` label**, proven by a fixture workflow carrying a retired label
   (`macos-14`). The job requires no macOS runner and no credentials. The
   shipped workflows pass it. **Negative:** reverting the fixture's label to a
   valid one makes the row pass, so the row is not asserting a constant.
2. **`claude plugin validate` runs in that same job, and its OUTPUT is the
   oracle — never its exit status**, which is `0` whether or not it warns. A
   fixture with a bare `${CLAUDE_PLUGIN_ROOT}` placeholder makes it report, and
   a row branching on `$status` is explicitly forbidden as inert (spec 0055
   measured exactly 5 warnings before the fix and 0 after, at exit 0 both times).
3. **All eight glob loops enumerate with `find` fed through a here-doc**, with
   `LC_ALL=C sort` preserving the glob's deterministic order and the dotfile
   exclusion preserved where the glob provided it by construction. A static
   guard forbids `for x in "$dir"/*` across `commands/` and `hooks/`, and the
   guard is **mutation-tested to bite** on a re-introduced instance.
4. **Each converted function has a parity row executing it under bash AND zsh
   against an EMPTY directory** — the unmatched case — asserting identical
   stdout and identical rc. zsh is **required**, never silently skipped. Each
   row must be shown to fail against the pre-fix body, or it proves nothing.
5. **Each conversion carries a POSITIVE control beside the negative**: the loop
   must still do its work on a **non-empty** directory. A fix that reached green
   by never iterating would satisfy the negative just as well — this is spec
   0055's recorded "it no longer aborts" trap.
6. **`tests-portability-sweep.bats` detects a GNU-only form inside a one-line
   `f() { cmd; }`**, pinned by a planted one-liner in a file carrying no
   exemptions of its own. The fixture-builder exemptions **still work**, pinned
   by a row proving the narrowing introduced no false positive — the sweep must
   stay green over the real tree.
7. **The suite stays green at its exact measured row count**, and the new floor
   is recorded in `plan.md` and `changelog.md` **with its derivation**. Row
   counts are `-eq`, pattern-occurrence counts stay `-ge`, and the count is
   cross-checked with `bats --count` and `grep -c '^@test'` — never `find`,
   which over-counts by exactly 2 here.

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

1. **Does `actionlint` belong in `ci.yml` or its own workflow file?** `ci.yml`
   runs only on push/PR to `main`, which is where the retired-label failure was
   observed — but a lint that cannot run on a feature branch reproduces the
   original "waited for a macOS job to be scheduled" delay. Leaning toward
   `ci.yml` for one gate, to be settled in planning.
2. **Is the `runs-on` fixture checked in, or generated?** A checked-in workflow
   file carrying a deliberately invalid label may itself be linted by the real
   job and fail it. A generated fixture in `$TEST_DIR` avoids that but needs
   `actionlint` on `PATH` at test time.
3. **Does the narrowed `mention_only_filter` need the `() {` clause at all**, or
   do the builder names fully replace it? To be answered by running the narrowed
   filter over the real tree and counting false positives, per spec 0055's
   "the oracle is running it, not reading it".
