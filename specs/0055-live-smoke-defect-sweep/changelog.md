# Changelog — spec 0055, live-smoke defect sweep

Status at time of writing: **implementation complete, close gate green, one
operator-only task outstanding (T40.a).**

## What shipped

Eleven defects found by the 2026-11-26 live smoke of spec 0054's review
dispatch, plus the three further defects that the sweep's own review rounds
found in the sweep's own diff.

The through-line: **every one of these was invisible to the suite that was
green when it shipped.** Not because the rows were weak in general, but
because each defect lived in a dimension no row varied — the shell the libs
actually run under, the path a plugin is actually installed to, the directory
a companion is actually addressed from, the archive the id allocator never
looked in. That is what makes this a sweep rather than eleven fixes.

## Measured close-gate figures (T39)

| quantity | value | how |
|---|---|---|
| `@test` rows the suite runs | **1221** | `bats --count tests/hooks/` |
| suite result | 1221 `ok`, **0 `not ok`**, 2 `# skip` | the 2 skips are T40.a's credit-gated live smoke |
| delta over the spec's 1099 baseline | **+122** | |
| `spec-review-payload.bats` names | **120**, exactly **1** differing from `19317e5` | the spec-0052 frozen floor, intact |
| `go test -C tools -count=1 ./...` | every package `ok` | |
| `speccraft-drift scan-all` | clean | |
| `bin/`, `tools/bin/` | no tracked change | the guardrail |
| `tasks-verify` (no `--run`) | exit 0 | structural |
| `tasks-verify --run` | exit 0 at `SPECCRAFT_TASKS_VERIFY_TIMEOUT=900s` | |

The row count was cross-checked two ways — `bats --count tests/hooks/` and
`grep -c '^@test' tests/hooks/*.bats` both give 1221 — because it is the figure
AC10's floor is pinned to. The `find` hazard recorded in `plan.md` §0 is still
live and still off by exactly **2**: it picks up a deliberately excluded
forbidden-pattern fixture. Re-confirmed, not assumed.

Every `-ge` **row-count** floor in `tasks.md` was tightened to `-eq` against its
measured value (suite 1221, `spec-review-round-dir` 66, `live-codex-smoke` 11),
because a `-ge` floor does not bite when a whole test file is deleted — the
exact regression it exists to catch. Pattern-occurrence floors (`grep -c` over a
source file) are deliberately left `-ge`: they assert "at least one call site
exists", and an exact count there would red on any honest refactor.

## claude plugin validate (T40.b)

Run in-repo at `7d198fd`:

```
$ claude plugin validate .
✔ Validation passed with warnings
```

**Zero** mentions of `unquoted`, `quote`, or `CLAUDE_PLUGIN_ROOT` anywhere in
the output, against a measured baseline of **exactly 5** unquoted-placeholder
warnings — one per hook entry, all five bare. The three warnings that remain are
unrelated and pre-existing: no marketplace description, and no plugin icon.

⚠ **The exit status is not the oracle here and never was.** The validator exits
`0` whether or not it warns, so a row branching on `$status` would be inert.
Its output is the oracle, which is why the assertion greps the text.

## macOS CI (T40.c)

Run **48636717831** at `8c48acd` — **success on all five real jobs**, Linux and
macOS both: `Hook tests (bats)`, `Hook tests (bats, macOS)`, `Go unit tests
(Linux)`, `Go unit tests (macOS)`, `E2E language-only`.

That leg is what verified three fixes no local run could reach: T43/T47's
quarantine fault injection, T46's depth-1-checkout guard, and the spec id
allocator.

The immediately preceding run (48629612462, `149426b`) shows `failure`, and it
is **not** one: `Go unit tests (macOS)` came back `cancelled` with **0 steps**,
which is this repo's recorded signature for runner **starvation**, not a test
failure. The four real jobs were green and the next commit was green on all
five. Recorded here because the distinction is not visible from the run's
conclusion alone — only from the step count.

## Outstanding — operator only

**T40.a, the live Codex smoke, has NOT been run.** It needs a credentialed host
with the Codex plugin installed and authenticated, and it spends real Codex
credits, so no agent may run it. The two `# skip` rows in the suite are exactly
this, skipping with a stated reason rather than passing vacuously.

⚠ Deliberately **not** transcribing a placeholder for it. T40's `done:`
predicate greps this file for the literal phrase naming the AC26a observation,
and the task's own note already concedes the predicate "proves the observations
were *transcribed*, not that they occurred". Writing the phrase before the run
would convert a knowingly weak predicate into a false one — which is the same
false-attestation failure this whole spec exists to sweep. T40 therefore stays
unticked and its predicate stays red until an operator runs
`SPECCRAFT_LIVE_CODEX_SMOKE=1 bats tests/hooks/live-codex-smoke.bats` and pastes
what it observed: a **non-terminal** status before the cancel, and
**`cancelled`** after.

## Divergences and lessons worth the next spec's time

- **A re-declared `local` inside a loop PRINTS to stdout under zsh.** Neither
  class AC10 predicted. `zsh`'s `typeset` echoes an already-declared parameter,
  so `review_reviewers_table_valid` emitted `row='| codex | … |'` as its return
  value from the second iteration on. 1200 green rows could not see it **because
  bats runs under bash** — the same blind spot as defect 11's zsh glob. The
  generalisation sweep then came back empty, and the lesson there is its own:
  an awk tokeniser blind to `case` arms over-reports, and the oracle is running
  the function, not reading it.
- **An agent definition is load-bearing for another spec's test rows.** Fixing
  `cross-reviewer.md` to stop writing `review.md` itself pushed a
  reviewer-vs-synthesizer contrast out of a six-line window that spec 0054
  guards. Editing an agent definition is a full-suite change, not a docs change.
- **Three instances of the spec-0054 drift class in one spec** — a contract
  stated in prose in two markdown files, which then disagree: the dispatch
  token (T41.a), the cross-reviewer definition (T48.a), and the cwd-keyed stub
  heredoc (T38). Each fix was the same shape: make it one callable thing with
  executable rows.
- **A `done:` predicate asserting an absence must be anchored to code**, or
  inverted into a positive count. Hit three times (T10, T16, T42) — the phrase
  survives in the comment explaining why the technique was abandoned.
- **The macOS remover at T47 is an unresolved observation, not a diagnosis.**
  Something on macOS removes a non-empty directory inside a live round dir
  during `review_round_quarantine`; `$$`, a symlinked `TMPDIR`, and `rm -r`
  anywhere in the call chain are all ruled out by evidence. T43's BSD-`rm -f`
  hypothesis was **wrong**. Writing up a third guess as a cause would be worse
  than recording the gap. Evidence: runs 48601870091 and 48613342883.

## Owed separate specs

Recorded rather than smuggled in:

- the **unguarded `rm -f "$tmp"`** at `review-round.lib.sh:611` kills the
  caller's shell under `set -euo pipefail`; masked today only because both
  shipped call sites are `… || true`. Fixing it requires deciding whether the
  writer may `rm -rf` a stale temp **directory**, which would destroy T47's
  injection — so it is not a mid-fix change.
- the **portability / `actionlint` lint**: six sibling glob loops left unswept
  after defect 11, and `tests-portability-sweep.bats` is blind to a GNU form
  inside a one-line `f() { cmd; }`.
- **review-tooling defects 11 and 12**: `revise` archives `review.md` and so
  silently downgrades the next `--diff` round, and the scoped compose omits the
  prior review both the runbook and the template promise.
- **`test-command` parses its own docs** (returns `pytest -q` from a doc
  example) and `detect-stack` returns `unknown` even from `tools/`, where
  `go.mod` lives.
