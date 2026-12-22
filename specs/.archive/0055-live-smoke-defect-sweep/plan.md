# Plan — spec 0055, revision 1

Spec status at planning time: **`draft`**, revision 1, planned with
`--skip-review`. That flag is normally a warning sign and here it is a
deliberate, narrow choice, recorded so it is not mistaken for a skipped step:
the spec has had **three** cross-model review rounds (`review-r0.md` plus
`review.md` rounds 2 and 3, the last at `fc4b62e`), and every finding from all
three is fixed. What it has never had is an **approving** round — rounds 1, 2
and 3 each ended `changes-requested` from both reviewers, and the fixes are my
own edits. Promoting to `reviewed` on that basis is precisely the false-quorum
flip this repo has recorded as a mistake, so the status stays `draft` and the
review debt is paid **on the diff** instead (see §7).

## 0. Measured baseline — re-derive from here, not from `tasks-r0.md`

| quantity | value | note |
|---|---|---|
| `@test` rows the suite actually runs | **1099** | `bats --count tests/hooks/` |
| suite result | 1099 `ok`, **0 `not ok`**, 2 `# skip` | |
| `review_round_quarantine … codex-plugin` test call sites | **22** = 7 `spec-review-codex.bats` + 15 `spec-review-round-dir.bats`, **0 production** | |
| `review_finalize_round` test call sites | **50**, of which **8** are in the frozen `spec-review-payload.bats` | load-bearing for §6 ruling 1 |
| next free spec id | **0056** (53 ids; reservations `0006`←0005, `0032`←0031) | |
| `claude plugin validate .` | exits **0**, emits **exactly 5** unquoted-`${CLAUDE_PLUGIN_ROOT}` warnings | all 5 hook entries are bare |
| `SPECCRAFT_TASKS_VERIFY_TIMEOUT` default | **30s** (`tools/cmd/speccraft-state/tasks_predicate.go:33`); the value is a **Go duration**, so a bare `300` is unusable and falls back to 30s SILENTLY — spell it `300s` | |
| PR | **#5 open, draft, on this branch** | a push runs both Linux and macOS legs |

**⚠ The row count must be derived with `bats --count tests/hooks/` or the
`tests/hooks/*.bats` glob — never with `find`.** `find` picks up
`tests/hooks/fixtures/spec-review-payload/forbidden/fb07-skip-after-source.bats`
(2 rows), a **deliberately excluded forbidden-pattern fixture**, yielding 1101
and an AC10 floor silently off by two. `bats -r tests/hooks/` would actually
*run* that fixture. This is recorded because the wrong figure was computed twice
during this spec's own work.

### 0a. Measured CLOSING count (T39.a) — the baseline above is the START

The table above is the **starting** baseline and is left as measured on day one;
this is the figure at the close gate, derived the same sanctioned way.

| quantity | value | note |
|---|---|---|
| `@test` rows the suite runs | **1221** | `bats --count tests/hooks/` |
| suite result | 1221 `ok`, **0 `not ok`**, 2 `# skip` | the 2 skips are T40.a's credit-gated live smoke |
| delta over the 1099 baseline | **+122** | |
| `spec-review-payload.bats` names | **120**, exactly **1** differing from `19317e5` | the 0052 floor (T39.b), unchanged |
| `go test -C tools -count=1 ./...` | all packages `ok` | T39.c |
| `speccraft-drift scan-all` | clean; `bin/` and `tools/bin/` carry no tracked change | T39.d |
| `tasks-verify` **without** `--run` | exit 0 | T39.e — with `--run` inside a predicate it is unbounded self-recursion |

Cross-checked two ways, because the figure is the one AC10's floor is pinned to:
`bats --count tests/hooks/` and `grep -c '^@test' tests/hooks/*.bats` **both**
give 1221. The `find` hazard in the warning below is still live and still off by
exactly 2 — re-confirmed rather than assumed.

Every `-ge` row-count floor in `tasks.md` is now **`-eq`** against its measured
value (suite 1221, `spec-review-round-dir` 66, `live-codex-smoke` 11), per T39's
own warning: a `-ge` floor does not bite when a whole test FILE is deleted, which
is the regression it exists to catch. Pattern-occurrence floors (`grep -c` over a
source file) are deliberately left as `-ge`: they assert "at least one call site
exists", and an exact count there would red on any honest refactor.

**Measured per-file runtimes** — load-bearing, because the predicate budget is
30s: `spec-review-codex.bats` **61s** (even `-f 'cwd'` over 3 polling rows is
24s), whole suite ~180s, `go test` ~16s; `spec-review-round-dir` 5s,
`round-runbook` 3s, `payload` 8s, `shell-parity` 2s, `review-code` 0s,
`live-codex-smoke` 1s. So every codex-file or close-gate predicate is either
`grep`-structural or explicitly labelled as needing
`SPECCRAFT_TASKS_VERIFY_TIMEOUT=300s` (**with the unit** — see the table above; a bare `300` silently keeps the 30s default). `tasks-r0.md`'s T4 predicate ran the
codex file and therefore only ever passed under an elevated timeout — not
repeated here.

**Override budget: 0 planned.** Nothing in this spec touches Go/Python/Rust/JS,
so `speccraft-guard` classifies none of it as production code
(`conventions.md:555`) and RED→GREEN is author-enforced. That is exactly why
every negative below must be **run** against a restored defect rather than
asserted.

## 1. Carried forward as DONE

Shipped at revision 0, CI-green on Linux **and** macOS. Not re-planned; their
ticked record is in `plan-r0.md` / `tasks-r0.md`.

- **T1** — RED: the live smoke's launch cwd and AC26a's pass condition (AC1, AC2). `b2aaa39`
- **T2** — GREEN: `live_launch` derives its cwd from `speccraft-state find-root`; AC26a requires non-terminal before and `cancelled` after (AC1, AC2). `b2aaa39`
- **T3** — RED: one cwd across `task`/`status`/`result`/`cancel` (AC3). `f9a4e5f`
- **T4** — GREEN: cwd threaded through every post-launch codex helper, doc headers in lockstep, 16 call sites updated (AC3). `f9a4e5f`

AC2's remaining residue is the credentialed run, **T40**.

## 2. Sequence

Full task detail, per-task red observation, and `done:` predicates live in
`tasks.md`. Shape:

| tasks | AC | what |
|---|---|---|
| T5–T10 | 3a | quarantine blocks record their job-store cwd; validate-before-publish including the **carry-over**; the diagnostic reaches the operator through the **sweep** |
| T11–T20 | 3b | `review_codex_cancel_unconfirmed`; `codex-quarantine-failed`; sole-emitter; derived + validated round dir; the end-to-end consequence; **skipping `review_round_cleanup`** |
| T21–T23 | 4, 5, 9 | the 0052 corpus arm — superseded comment, effective-limit branch, the name/body mismatch |
| T24–T25 | 6 | the false reproducibility claim in `specs/domains/spec-lifecycle.md` |
| T26–T27 | 7 | all five hook commands space-safe |
| T28–T33 | 8, 8a, 8b | `spec_new_next_id`, standing id-uniqueness, and the bootstrap-before-allocation fix |
| T34–T35 | 9a, 9b | `review.md`'s `## Reviewers` table enforced on the **write path** |
| T36–T38 | 10 | bash/zsh parity for changed bodies; shared cwd-keyed stub |
| T39 | 10 | floor re-derivation and close gate |
| T40 | 2, 7, 10 | **operator only**, credit-spending |

**Push after T10 and again after T20.** Do not batch CI to the close: PR #5 is
already a draft, so a plain push runs the macOS/BSD leg, and this repo's
recorded lesson is 1086 green bats followed by two CI-only failures.

## 3. Structural decisions

**ACs 4/5/9's assertion rows go in a NEW sibling,
`tests/hooks/spec-review-payload-floor.bats`** — following the existing
`spec-review-payload-boundary.bats` precedent. Adding a row to
`spec-review-payload.bats` itself would break AC10's 120-row / one-renamed-name
pin, which is both a bats row and a `done:` predicate, so the mistake would
surface at close. Only that file's arm **body** and its one **name** change.

**AC6's absence grep must be path-scoped to `specs/domains/spec-lifecycle.md`.**
The phrase lives in **7** files: that domain doc, `.speccraft/history.md` (where
it is quoted *as the defect*), this spec's own `spec.md` / `review-snapshot.md`
/ `tasks-r0.md` (likewise), and
**`specs/.archive/0054-review-dispatch-modes/spec.md` plus its
`review-snapshot.md` — a CLOSED spec**. A repo-wide absence grep would demand a
closed-spec edit to go green, i.e. a guardrail violation as the cost of a
passing test.

**T6.a and T6.c are one commit.** The writer's refusal of a cwd-less
`codex-plugin` block reds all 22 test call sites the instant it lands, so the
mechanical sixth-argument pass is a sub-checkbox of the same task, not a
separate one — and it is **one** task, not twenty-two.

## 4. Where a task touches both a lib and the runbook/skill prose

These are the 0054 drift class — `review-code` looped agents with no notion of
mode because the runbook and the command body moved apart. Each must land in
one commit:

- **T20** — `skills/review-round/SKILL.md` (cleanup gate) **and**
  `commands/spec/review.md` (dispatch-site outcome handling). A new `$VAR` in a
  runbook fence also reds `spec-review-round-runbook.bats:989`/`:1039` unless
  it is assigned or declared in the parameter table.
- **T35** — `review.lib.sh` **and** the runbook **and** the four command bodies.
- **T14** — the removed `printf` and that function's doc header.
- **T6.a / T6.b** — the writer/resolver and their `#` doc headers.

## 5. Parity scope — a correction to the archived plan

`tests/hooks/spec-review-shell-parity.bats` sources `review.lib.sh`, which
**chains** `review-codex.lib.sh` (`:2111`) and `review-round.lib.sh` (`:2386`).
So all three review libs' bodies are **already** in the harness's scope and need
no extension. `new.lib.sh` is sourced **nowhere** in that file (0 hits), so
`spec_new_next_id` is the single row that needs a `parity_lib` extension — and
that extension needs its own self-check row, or the new arm passes vacuously.
`tasks-r0.md` over-scoped this.

## 6. Rulings on points the spec leaves open

Recorded here rather than guessed silently, so a later reader can see the choice
and reverse it.

1. **AC9b's staged candidate is a 7th OPTIONAL positional.** Requiring it would
   red the bodies of the 8 `review_finalize_round` call sites inside the frozen
   `spec-review-payload.bats`, breaking AC10's own name pin. The cost of
   optional is a residual hole — a *future* caller that omits it stamps a
   fingerprint against the prior `review.md`. That hole is closed by the
   shipped-call-site row in T34 **and by nothing in the lib**, and `plan.md`
   says so rather than implying a guarantee the lib does not give. Claiming
   otherwise would be the AC9a mistake in a new costume.
2. **`kind = code` plus a staged candidate is a named exit 2**, never a silent
   ignore. `review-code` has no `review.md`, no snapshot and no status, so the
   combination is a caller error and must say so.
3. **The round-dir check sits in `_review_codex_dispatch`**, after preflight,
   immediately before `review_codex_task_argv` — **not** in
   `review_dispatch_agent`'s mode arm. In the arm, an *uninstalled* plugin would
   report the round-dir refusal instead of `codex-plugin-unavailable` (reding
   `spec-review-codex.bats:1947` and `:1969`), and the dir would be derived
   twice — once to validate, once to quarantine — which is a drift seam.
   **Outcome precedence: unavailability outranks the round-dir refusal.**
4. **The legacy diagnostic's token is `quarantine-missing-cwd`, and it must NOT
   go into `REVIEW_FAILURE_REASONS`.** The both-directions scan
   (`spec-review-round-lifecycle.bats:659`) would then require an emitter
   spelled `failed quarantine-missing-cwd`, which this is not. It is an
   **operator diagnostic**, not a round outcome.
5. **The sweep re-emits the resolver's diagnostic on STDOUT**, one grep-able
   line per retained block in the existing `<dir>: …` shape. The resolver writes
   via `review_error` (stderr) while the sweep's retention lines go to stdout; a
   row asserting `$output` would be satisfied by bats' stream merge, which is
   this repo's own recorded anti-pattern. Rows assert the extracted **line**.
6. **AC7's validator half is a `claude`-gated bats row**, skipping with a stated
   reason. CI installs bats, zsh and bash 5 — not `claude`. The validator also
   **exits 0 regardless**, so its *output* is the oracle, not its status. The
   load-bearing pins stay the per-entry grep and the **spaced-path execution**:
   a warning says the placeholder is unquoted, but only running the hooks from
   a path containing a space proves they still work.

## 7. Review and delegation

- **T5–T39 stay in session.** All shell/markdown/JSON, so the guard gates none
  of it and there is no override budget to protect; the work is a chain of
  per-file RED→GREEN pairs where handing off context costs more than the edit.
- **After T20 — `/speccraft:spec:review-code`**, scoped to the
  `review-codex.lib.sh` + `review-round.lib.sh` + `SKILL.md` + `review.md`
  diff. This is where the spec's review debt gets paid: AC3b changes a **delete
  ordering** under a possibly-live reviewer, and this repo's record is that diff
  review catches a class spec review cannot — nine spec rounds and 752 green
  tests missed a macOS-fatal one.
- **After T35 — a second scoped diff round** over the publish path. It is the
  one place this spec changes a **durable-write** ordering, and
  `conventions.md`'s "a remediation phase gets its own review round" applies:
  0054's round 9 found eleven further defects, six of them introduced by round
  8's fixes.
- **A `--diff` round must pass the prior `review.md` via `--inline`**, or the
  scoped compose omits it silently. Note also that scoped payloads **grow**
  every round (56,612 → 66,240 → 72,982 B on this spec), and have exceeded the
  argv limit since round 2.
- **T40 is operator-only.** No agent may spend credits on a credentialed host.

## 8. Risk

- **The 30s predicate budget** — see §0. Codex-file and close-gate predicates
  need `SPECCRAFT_TASKS_VERIFY_TIMEOUT=300s` — **with the unit**, since the
  value is parsed as a Go duration and a bare `300` falls back to the 30s
  default without saying so; prefer `grep`-structural predicates
  plus a cheap scoped file where that is faithful.
- **AC3a's refusal reds 22 rows the moment the writer changes** — hence the
  one-commit rule in §3.
- **A row added to `spec-review-payload.bats` breaks AC10** — hence the new
  sibling in §3.
- **`review_round_cleanup` is structurally blind to Codex jobs.** Do not
  "strengthen" AC3b's answer with a sentinel file: whatever defeated the
  quarantine write defeats the sentinel, and the spec records that as considered
  and rejected. The answer is a step **not taken**.
- **Domain-doc drift at close, which nothing will catch.**
  `specs/domains/spec-lifecycle.md:28` says "**twelve** `failed <reason>`
  tokens" and lists all twelve verbatim; `codex-quarantine-failed` makes it
  thirteen. The same section describes the quarantine record without the `cwd`
  field. **No bats row reads that file**, so this must be folded into
  consolidation deliberately.
- **`bin/` and `tools/bin/` must never be committed**; `templates/speccraft/**`
  stays stack-agnostic (nothing here writes to it). T39.d pins the first.
- **Never `git add -A` blindly** on this branch; shared debug evidence belongs
  in `.git/info/exclude`.
- **A cached guard/state may be stale** — put `./bin/` on PATH, and register
  REDs with Edit rather than a fresh Write when the cached guard is in play.
- **New bats files are scanned by `tests-portability-sweep.bats`**: no `sed -i`,
  `tac`, `readlink -f`, `grep -P`, `stat -c`, `date -d`, `base64 -w`, `0,/re/`;
  no awk range whose end pattern is an interval; and **no heredoc containing a
  column-0 `@test`**, which bats would count as a real row and move AC10's floor
  silently.

## 9. Tasks that need CI, not local green

- **T40.a / T40.c** — the credentialed live smoke and the macOS/BSD leg.
- **T6, T8, T10, T16, T29** — new `awk`/`grep`/`find`/`cmp` work in libs.
- **T26's spaced-path execution** — macOS `/bin/sh` is bash 3.2 and `$TMPDIR`
  is a symlinked path.
- **T36/T37** — zsh is 5.8.1 here, 5.9 and the default shell on macOS.
