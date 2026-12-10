---
spec: "0055"
contract: done-means-v1
---

# Tasks

Predicate rules used throughout: one `&&` chain (no `;`, no `|| true`); POSIX
`/bin/sh`; `bash -c '. ./commands/… && fn'` wherever a lib must be sourced
(every lib sets `-o pipefail`, which dash rejects); `PATH="$PWD/bin:$PATH"`
named literally, never ambient; every flag/token predicate proves the
**reader**, not just the declaration. Row counts are derived with `bats`, never
`find` — see `plan.md` §0.

Tasks marked **[300s]** need `SPECCRAFT_TASKS_VERIFY_TIMEOUT=300s` — **the unit is required**, because the value is parsed as a Go duration and a bare `300` is discarded in favour of the 30s default with no error (see T16); the default
is 30s and `spec-review-codex.bats` alone takes 61s.

## Carried forward — shipped at revision 0

- [x] T1 — RED: the live smoke's launch cwd and the AC26a pass condition (AC1, AC2) — shipped `b2aaa39`, CI-green Linux+macOS
  done: $ grep -qF '@test "live_launch derives its cwd from the workspace root, not a temp dir"' tests/hooks/live-codex-smoke.bats && grep -qF '@test "the launch-cwd row rejects a /tmp cwd, so it is not vacuous"' tests/hooks/live-codex-smoke.bats && grep -qF '@test "the AC26a body requires a non-terminal status before the cancel and cancelled after"' tests/hooks/live-codex-smoke.bats

- [x] T2 — GREEN: launch at the workspace root, and make the cancel row prove a cancel (AC1, AC2) — shipped `b2aaa39`
  - [x] T2.a — `live_launch` derives its cwd from `speccraft-state find-root`
  - [x] T2.b — the AC26a body requires non-terminal before and `cancelled` after
  done: $ grep -qF 'speccraft-state find-root' tests/hooks/live-codex-smoke.bats && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/live-codex-smoke.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -ge 11 && test "$(printf '%s\n' "$o" | grep -c '# skip')" -eq 2

- [x] T3 — RED: one cwd for task, status, result and cancel (AC3) — shipped `f9a4e5f`
  done: $ grep -qF '@test "task status result and cancel all carry the dispatcher'"'"'s cwd"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a dispatch given a cwd outside the repo still resolves its own job"' tests/hooks/spec-review-codex.bats && grep -qF '@test "dropping the cwd from any one post-launch codex helper fails the lifecycle row"' tests/hooks/spec-review-codex.bats

- [x] T4 — GREEN: thread the cwd through every post-launch codex helper (AC3) — shipped `f9a4e5f`. **[300s]** (runs the 61s codex file)
  - [x] T4.a — `review_codex_job_status` / `_result` / `_cancel` / `_review_codex_poll` take a required cwd and emit `--cwd`
  - [x] T4.b — each helper's `# <fn> <args…>` doc header updated in lockstep (the arity guard reads them)
  - [x] T4.c — `_review_codex_dispatch` passes its own cwd to poll, result and cancel
  - [x] T4.d — the existing two-argument call sites in the two bats files updated
  done: $ test "$(grep -c -- '--cwd' commands/spec/review-codex.lib.sh)" -ge 5 && grep -qF '# review_codex_job_status <root> <job-id> <cwd>' commands/spec/review-codex.lib.sh && grep -qF '# review_codex_job_result <root> <job-id> <out-file> <cwd>' commands/spec/review-codex.lib.sh && grep -qF '# review_codex_job_cancel <root> <job-id> <cwd>' commands/spec/review-codex.lib.sh

## AC3a — quarantine blocks record their job-store cwd

Home: `tests/hooks/spec-review-round-dir.bats`. It owns the writer, resolver and
sweep rows (32 `review_round_sweep` hits, 7 `review_round_quarantine_resolve`,
15 of the 22 `codex-plugin` call sites) and runs in 5s. `tasks-r0.md` put these
in `spec-review-round-lifecycle.bats`, which owns 4 and 1 respectively — the
wrong home.

- [x] T5 — RED: the writer records a canonical cwd, the resolver probes it, a legacy block is retained by name (AC3a)
  - **red OBSERVED 2026-12-10: 6 new rows, 6 `not ok`, the other 53 still `ok`.** Each for its own reason, not a shared setup fault: `cwd` field empty with the block dumped to prove `root` is present and `cwd` is not; the five-argument call exits **0** instead of naming `cwd`; the relative-cwd row reads `''`; the resolver's argv log shows **`--cwd /tmp/…/unrelated`** — its own `$PWD` instead of the recorded cwd, which is the defect reproduced verbatim; and no `quarantine-missing-cwd` diagnostic exists.
  - ⚠ the subagent row **started green** and was strengthened before ticking: asserting a field is *absent* cannot fail while no block has a cwd at all. It now also requires that a subagent call **given** a cwd is refused by name — accepting and silently stripping a positional the caller meant is the same class AC3b removes elsewhere.
  - the legacy fixture is **hand-written with `printf`**, because T6.a's refusal makes the writer unable to produce one.
  done: $ grep -qF '@test "a codex-plugin quarantine records the job-store cwd beside the root"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a codex-plugin quarantine call with five arguments is refused by name"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a relative cwd is recorded CANONICALIZED, exactly as the root is"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a subagent quarantine still takes no cwd and no root"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "quarantine recovery probes the recorded cwd when invoked from an unrelated directory"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a legacy block with no cwd line is retained with a named diagnostic"' tests/hooks/spec-review-round-dir.bats

- [x] T6 — GREEN: record it, probe with it, and move all 22 call sites (AC3a)
  - [x] T6.a — `review_round_quarantine <dir> <id> <outcome> <mode> [<root>] [<cwd>]` writes `cwd <canonical>` beside `root <canonical>`; **required** for `codex-plugin`, **refused** for `subagent`; doc header in lockstep
  - [x] T6.b — the resolver reads the block's `cwd` and probes `review_codex_job_status "$root" "$q_id" "$cwd"`; a block with a root but no `cwd` is retained with `quarantine-missing-cwd <id>`, never probed against a guessed cwd
  - [x] T6.c — **one mechanical pass:** of the 22 grep hits, **20 are real calls** and gained the sixth argument (14 in `spec-review-round-dir.bats`, 6 in `spec-review-codex.bats`). The other two are deliberately untouched: `spec-review-round-dir.bats:721` is the root-refusal row and stays at **four** args, and `spec-review-codex.bats:2203` is a comment the grep matches. T5's new five-argument-refusal row also stays at five. Landed in the same commit as T6.a, which red all 20 the instant it changed — as planned.
  - green: full suite **1105 ok / 0 not ok / 2 skip** (1099 + T5's 6). Verified under **zsh** directly as well — canonical cwd recorded, a second block appends to count 2, and `subagent` + cwd refused.
  - `quarantine-missing-cwd` is an **operator diagnostic, not a round outcome** — it must NOT enter `REVIEW_FAILURE_REASONS` (`plan.md` §6 ruling 4).
  done: $ grep -qF "printf 'cwd %s" commands/spec/review-round.lib.sh && grep -qF 'quarantine-missing-cwd' commands/spec/review-round.lib.sh && test "$(grep -c 'quarantine-missing-cwd' commands/spec/review.lib.sh)" -eq 0 && test "$(grep -c 'review_codex_job_status "$root" "$q_id" "$PWD"' commands/spec/review-round.lib.sh)" -eq 0 && test "$(grep -c 'review_codex_job_status "$root" "$q_id" "$cwd"' commands/spec/review-round.lib.sh)" -ge 1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-dir.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [x] T7 — RED: the carry-over is guarded EXPLICITLY, not by an ambient shell option (AC3a)
  - ⚠ **the premise this task was planned on was WRONG, and running it is what showed that.** Revision 1 (from review round 3) claimed a failed carry-over `cat` publishes a record that has lost every prior block and returns 0. True of the bare construct; **false of the shipped writer**, because `review.lib.sh:29` sets `set -euo pipefail` and errexit aborts between the group and the rename — verified in **both** bash and zsh, record preserved, non-zero return. I had verified the construct in isolation, not in situ.
  - **what is real, measured:** with `set -e` removed and nothing else changed, the pre-fix writer returned **0**, kept **one** block, and dropped the earlier reviewer's handle. So the protection was entirely **incidental** — unstated, untested, and one `set +e` from the round-8 defect, in a lib whose sibling already comments on deliberately working around `set -e` (`review-codex.lib.sh:102`). bats' own `run` disables errexit.
  - **also real:** a failed write left a stale `.quarantine.tmp.<pid>` — the exact "half-written record" shape the writer's own comment warns an operator against misreading.
  - red observed: 2 of 4 rows red (`…preserves the prior record even with errexit off`, `…leaves no orphan temp`); the count floor was already green.
  - the first-draft premise row had to be **retired** after T8: it asserted the pre-fix loss, so post-fix it was asserting the bug still existed. Replaced by two independent-sufficiency bite rows, both run with errexit **off** — each neutralizes one guard and requires the other to refuse on its own. Both mutations verified to apply fully, so neither row can pass with a partially-applied `sed`.
  done: $ grep -qF '@test "with errexit off, the carry-over status check alone refuses a failed copy"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "with errexit off, the block-count check alone refuses a lost carry-over"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a failed carry-over read preserves the prior record even with errexit off"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "a failed write leaves no orphan temp in the round dir"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "the published record'"'"'s block count is the prior count plus one"' tests/hooks/spec-review-round-dir.bats

- [x] T8 — GREEN: copy in its own guarded statement, check the arithmetic, then rename (AC3a)
  - the carry-over is copied in its **own statement with its own status checked**, not as the first command of the assembling group; the assembly appends; the block count must equal `prior + 1` before publishing; on **any** failure the temp is removed and `quarantine` is left byte-identical with a named diagnostic.
  - correctness no longer depends on how the caller's shell is configured — the two bite rows run with errexit off and still pass.
  - green: full suite **1110 ok / 0 not ok / 2 skip**. Verified under zsh: happy path appends to 2 blocks, zero orphan temps. Drift clean; `bin/` uncommitted.
  done: $ grep -qF 'refusing to publish a record that would drop' commands/spec/review-round.lib.sh && grep -qF 'refusing to publish and leaving' commands/spec/review-round.lib.sh && grep -qF 'could not publish the record to' commands/spec/review-round.lib.sh && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-dir.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -ge 64

- [x] T9 — RED: the diagnostic reaches the operator through the SWEEP (AC3a)
  - red observed: the sweep printed only `<dir>: quarantined codex-cancel-unconfirmed task-legacy lease-expired <ts>` — the generic line, naming the **first** block (`_review_quarantine_field` stops at the first match) with no reason and no release path.
  - rows assert the extracted **line** on captured **stdout**, never the whole of `$output` — bats merges stderr into it, and the resolver reports via stderr while the sweep's lines go to stdout, so an `$output` assertion would be satisfied by the wrong stream.
  done: $ grep -qF '@test "the sweep over a mixed quarantine file names the missing-cwd block and clears only the new-format one"' tests/hooks/spec-review-round-dir.bats && grep -qF '@test "the sweep'"'"'s missing-cwd report fails when the resolver output is suppressed"' tests/hooks/spec-review-round-dir.bats

- [x] T10 — GREEN: the sweep reports what it retained, and survives an unmatched glob (AC3a, AC10)
  - [x] T10.a — the sweep captures the resolver's diagnostics and prefixes each with the entry: stdout, one grep-able line per retained block, existing `<dir>: …` shape, `<<EOF` not a pipe so no subshell. Exit-status semantics unchanged. An operator now gets the token, the block id, the reason and the safe-release path.
  - [x] T10.b — **defect 11, NOT in the original plan — found by running T10.a's new diagnostic under zsh by hand.** Both of the sweep's loops iterated an unquoted glob (`"$parent"/*`, `"$parent"/.building-*`) and in zsh an unmatched glob is **fatal**, so the function aborted whenever either matched nothing. The second is unmatched in the **normal** case, so under zsh — macOS's default shell — the sweep reported published rounds and then **died**, reclaiming no abandoned builder and returning non-zero to its caller.
  - **T10.b is PRE-EXISTING, proven:** the same four rows fail identically against `a6f36f6`, the commit before T10, which only shifts the reported line number 65 → 87. Red was **zsh-only** — bash passed all four. Fixed with `find` through a here-doc plus `LC_ALL=C sort`, which is the rule the repo already wrote down in `review_subagent_active_list` and the sweep violated twice. Two **positive controls** included, because proving the loop no longer aborts is worthless if the fix reached that by never iterating.
  - ⚠ 1112 green bats rows could not see T10.b, because **bats runs under bash**. Six other glob loops remain in `commands/` (`init.lib.sh:174`, `review.lib.sh:1559`, `consolidate.lib.sh:156`/`:380`, `orchestrate.lib.sh:245`) — **the class is deliberately NOT swept here**; it belongs to the owed portability-lint spec.
  - green: round-dir 66 ok, parity 23 ok / 0 skip, full suite 1116 ok / 0 not ok.
  - ⚠ this predicate's first draft asserted the ABSENCE of `for entry in` and failed — the one remaining hit was inside the **comment** I had just written explaining the old code. That is this repo's recorded whole-file-phrase-grep trap, reproduced inside a `done:` predicate. Replaced with a **positive** count of the two `while IFS= read -r entry` loops, which no prose can satisfy. Same lesson as T8's draft: keep backslashes and nested double quotes out of `done:` lines entirely.
  done: $ grep -qF 'qdiag=' commands/spec/review-round.lib.sh && test "$(grep -c 'while IFS= read -r entry' commands/spec/review-round.lib.sh)" -eq 2 && grep -qF 'mindepth 1 -maxdepth 1 ! -name' commands/spec/review-round.lib.sh && grep -qF 'mindepth 1 -maxdepth 1 -name' commands/spec/review-round.lib.sh && grep -qF 'survives an EMPTY rounds parent under both shells' tests/hooks/spec-review-shell-parity.bats && grep -qF 'still reclaims an expired .building- dir under both shells' tests/hooks/spec-review-shell-parity.bats && grep -qF 'leaves an UNexpired .building- dir alone under both shells' tests/hooks/spec-review-shell-parity.bats && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-dir.bats tests/hooks/spec-review-shell-parity.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -c '# skip')" -eq 0

> **Push here.** PR #5 is a draft on this branch, so this runs the macOS/BSD leg. T6/T8/T10 are the first new `awk`/`grep`/`cmp` work in a lib.

## AC3b — an unconfirmed Codex cancel quarantines in production

- [x] T11 — RED: the helper, including the failed-write outcome (AC3b)
  - red observed: the function does not exist; `codex-quarantine-failed` is not in the table at `review.lib.sh:344`. All six new rows red; rows 110/112/113 red at **status 127**, `command not found` — exactly the shape row 109's explicit `command -v` guard exists to make legible rather than letting it pass for a named-error assertion.
  - the existence row comes **first** and uses `command -v`, because a `command not found` otherwise satisfies a named-error row.
  - the failed-write row asserts the cancel-unconfirmed token is **absent** from stdout — no fall-through.
  done: $ grep -qF '@test "review_codex_cancel_unconfirmed exists and takes four positionals"' tests/hooks/spec-review-codex.bats && grep -qF '@test "review_codex_cancel_unconfirmed quarantines before it records the outcome"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a failed quarantine write prints failed codex-quarantine-failed, not failed codex-cancel-unconfirmed"' tests/hooks/spec-review-codex.bats && grep -qF '@test "the failed-write diagnostic names both the round dir and the job id on stderr"' tests/hooks/spec-review-codex.bats && grep -qF '@test "codex-quarantine-failed is registered in REVIEW_FAILURE_REASONS"' tests/hooks/spec-review-codex.bats

- [x] T12 — GREEN: `review_codex_cancel_unconfirmed` + the new token, in ONE commit (AC3b)
  - the lifecycle scan runs in **both** directions (`spec-review-round-lifecycle.bats:577` and `:659`), so splitting the helper from the registration reds one row or the other.
  - signature `review_codex_cancel_unconfirmed <round-dir> <job-id> <companion-root> <cwd>`; it calls `review_round_quarantine` with **all six** positionals, then prints and returns non-zero.
  - green: codex 114 ok + lifecycle 46 ok = **160 ok / 0 not ok**; full suite **1122 ok / 0 not ok / 2 skip**.
  - the no-fall-through prohibition was **mutation-tested**, not assumed: dropping the `return 1` after the `failed codex-quarantine-failed` printf in a mutant copy makes the function emit **both** outcome lines, so row 112 is load-bearing rather than vacuously green.
  - verified under **zsh** as well as bash — rc 1, one outcome line, and a record carrying both `root` and `cwd`. The helper is the first production caller of AC3a's six-positional writer, so an argument-order slip here would have produced a permanently unresolvable block in the safe direction, i.e. silently.
  done: $ grep -q '^review_codex_cancel_unconfirmed()' commands/spec/review-codex.lib.sh && grep -qF 'failed codex-quarantine-failed' commands/spec/review-codex.lib.sh && grep -qF 'codex-quarantine-failed' commands/spec/review.lib.sh && test "$(grep -c 'codex-cancel-unconfirmed codex-plugin' commands/spec/review-codex.lib.sh)" -eq 1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-lifecycle.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [x] T13 — RED: it is the SOLE producer of the cancel-unconfirmed line (AC3b)
  - the row counts **executable emitters** (`printf`/`echo` lines), not string occurrences: the literal appears **twice** today — `review-codex.lib.sh:867` (printf) and `:843` (comment) — so an occurrence count can never equal one, and a count of one would be satisfied by the comment alone with no printf anywhere.
  - red observed: rows 115 and 118 red, 116 and 117 green. Row 115's diagnostic names both emitters by file and line (`review-codex.lib.sh:867` and `:924`); row 118 shows `job_cancel` emitting `failed codex-cancel-unconfirmed task-silent` when it should emit nothing. **Only the two rows that assert the current state are red** — 116 and 117 are controls that must be green both before and after, because a counting expression nobody proved sensitive is worth nothing: 116 adds a real `printf` to a mutant copy of a DIFFERENT lib and requires the count to rise, 117 appends prose (including a line containing the word `printf`) and requires it not to move.
  - the emitter count is derived with `grep -r … | wc -l`, not `grep -c`: `-c` is per-file and summing those needs arithmetic the CI image cannot supply (**`bc` is not installed**).
  - ⚠ the two existing rows at `:1544`/`:1559` are repointed at the new helper but their **names are kept byte-exact**: spec 0054's archived `specs/.archive/0054-review-dispatch-modes/tasks.md:55` pins both verbatim in a `done:` predicate, and the closed-spec-immutability guardrail means that spec cannot be edited to follow a rename. The row name is the contract; the subject under it is free to move.
  - the emitter count is scoped to `*.sh` — a fenced example in a runbook is not a production emitter. Checked that no `.md` under `commands/` or `skills/` holds an emitter-shaped line, so the scoping hides nothing today.
  done: $ grep -qF '@test "exactly one production printf under commands/ emits the cancel-unconfirmed token"' tests/hooks/spec-review-codex.bats && grep -qF '@test "the emitter count bites on a second printf added anywhere under commands/"' tests/hooks/spec-review-codex.bats && grep -qF '@test "rewording the comment does not change the emitter count"' tests/hooks/spec-review-codex.bats && grep -qF '@test "review_codex_job_cancel is a pure predicate and prints nothing on the unconfirmed path"' tests/hooks/spec-review-codex.bats

- [x] T14 — GREEN: remove the `printf` at `review-codex.lib.sh:867` (AC3b)
  - doc header updated in lockstep (it documents the printing behaviour today); `_review_codex_dispatch`'s cancel branch (`:951-955`) points at the new helper.
  - green: codex 118 ok / 0 not ok, full suite **1126 ok / 0 not ok / 2 skip**. One emitter remains, `review-codex.lib.sh:937`.
  - the branch derives `round_dir="$(dirname "$art")"` **locally**, because T16.b is what hoists a derivation ahead of the launch and adds the liveness check. Wiring the branch here rather than in T16 is what keeps the existing end-to-end mutant row (`spec-review-codex.bats`, the no-`--cwd` cancel scenario) green: it asserts the token reaches the dispatch's stdout, and removing the old `printf` without a new owner would have red-ed it.
  - the new call is guarded with `|| true` **explicitly**. The helper always returns non-zero — both its outcomes are failures, that is its contract — so an unguarded call under the `set -euo pipefail` at `review.lib.sh:29` would exit the orchestrator's shell instead of returning from the function. Same lesson as T7/T8: never let ambient errexit be the mechanism.
  - `cancel_out="$(…)"` capture dropped: with `job_cancel` silent there is nothing to capture, and the capture was the thing that made the old emitter look like it belonged there.
  - verified under **zsh**: helper rc 1, one outcome line, dir quarantined.
  done: $ test "$(grep -cE "^[[:space:]]*(printf|echo).*codex-cancel-unconfirmed" commands/spec/review-codex.lib.sh)" -eq 1 && grep -qF 'review_codex_cancel_unconfirmed' commands/spec/review-codex.lib.sh

- [x] T15 — RED: the round dir is DERIVED and VALIDATED, scoped to `codex-plugin`, pre-launch (AC3b)
  - red observed: no derivation exists. **Exactly the three negatives are red** — the loose artifact, the nested dir and the expired lease — and **both positives are green**, which is the point: a dispatcher that refused every artifact would satisfy all three negatives, so they are worthless without the paired positive passing alongside them. Full suite 1131 ok / **3 not ok** / 2 skip.
  - ⚠ **the plan's note here is now stale**: it said the doc row reds "because no production call exists yet". T14 had to wire `_review_codex_dispatch`'s cancel branch to the new helper to keep the existing end-to-end mutant row green, so the production call already exists and **both doc rows arrived green**. Recorded rather than quietly dropped — the coupling they establish is real, they simply are not this task's red.
  - the three negatives each pin **their own clause** by name (`is not a direct child of the review-rounds parent`, `lease has expired`), so one generic refusal branch cannot satisfy all three. The nested-dir row copies its parent's **valid lease** into the nested dir, or it would pass merely because the nested dir had no lease and the depth clause — the one that matters — would go untested.
  - the fixture uses the **plain** stub, not the cwd-keyed one: `STUB_CODEX_CANCEL_CONFIRMS=0` is the only knob that produces an UNCONFIRMED cancel, because the cwd-keyed stub's cancel always lands in the store it was aimed at and writes `cancelled` there.
  - the append row (`subagent-stop-failed` block + a `codex-plugin` dispatch → count 2) is green on arrival and is load-bearing as a **floor**: it proves the two-block case the writer exists to serve is reachable from production, which until T14 it was not.
  - the predicate is **positive liveness** — direct child of the canonical `review_round_parent`, not a symlink, unexpired lease. "Not quarantined" is explicitly **not** part of it: the writer appends deliberately (`:514-520`).
  - the `cli`-with-`mktemp` row in `spec-review-dispatch.bats` is the scoping regression floor; a check ahead of the mode `case` would refuse most existing dispatch rows.
  - all three dispatch pins **run the shipped invocation**, per AC8b(ii).
  done: $ grep -qF '@test "a codex-plugin dispatch whose artifact is not inside a round dir is refused by name, with NO job launched"' tests/hooks/spec-review-codex.bats && grep -qF '@test "the same shipped invocation with a valid round artifact dispatches normally"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a nested directory under the round parent is refused by name"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a direct child whose lease has expired is refused by name"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a round dir already carrying a subagent-stop-failed block still accepts a codex-plugin dispatch"' tests/hooks/spec-review-codex.bats && grep -qF '@test "a cli dispatch with a mktemp artifact is unaffected by the round-dir precondition"' tests/hooks/spec-review-dispatch.bats && grep -qF '@test "the cancellation doc row bites when the production call is deleted"' tests/hooks/review-dispatch-docs.bats

- [x] T16 — GREEN: derive, validate, call (AC3b). **[300s]**
  - [x] T16.a — `_review_codex_round_dir_live <dir>`: direct child of the canonical `review_round_parent`, not a symlink, unexpired lease. Quarantine state not consulted. **No enumeration at all** — the predicate is a `dirname` comparison, so there is no glob to be fatal on under zsh; the plan's "enumerate with `find`" instruction anticipated a listing implementation that turned out to be unnecessary. A fourth clause arrived by writing it: a **missing or unreadable** lease must also be refused, because the sweep's own rule is "no lease ⇒ reclaim", which makes such a dir not merely unverifiable but actively collectable.
  - [x] T16.b — derivation `dirname "$art"` + refusal by name, placed **inside `_review_codex_dispatch`**, after preflight, immediately before `review_codex_task_argv`. Unavailability outranks the round-dir refusal (`plan.md` §6 ruling 3) — **confirmed empirically**: exactly five fixtures needed a live round artifact, and the two preflight-refused rows (`not-installed`, `not-ready`) did NOT, because they never reach the check. They keep their `mktemp` artifact deliberately; giving them one would have hidden the precedence instead of testing it.
  - [x] T16.c — the cancel branch calls `review_codex_cancel_unconfirmed "$round_dir" "$job_id" "$root" "$cwd"` using the **same** variable validated before the launch. T14's local re-derivation is gone: two expressions that happen to agree today are a drift seam, and the dir that was checked must be the dir that gets quarantined by construction.
  - [x] T16.d — fixtures gain a live round artifact. The shared `codex_dispatch_registry` helper covers the three `_review_codex_dispatch` rows; the two launching `review_dispatch_agent … codex` rows build their own registry inline and were edited individually. **No shipped call site changes.**
  - green: codex 123 ok, full suite **1134 ok / 0 not ok / 2 skip**. All four clauses verified under **zsh**, each naming its own clause — including the symlink case, where the link's target IS a direct child and only the clause ordering refuses it.
  - ⚠ two traps hit while writing this, both already in this repo's record:
    - the first `live_round_art` **echoed** the artifact path while setting `CODEX_ROUND_DIR` on the side, and every caller used `x="$(live_round_art …)"` — a **subshell**, so the variable was discarded and five rows red with `CODEX_ROUND_DIR: unbound variable`. This is verbatim the trap `review_round_dir_create` documents for `REVIEW_ROUND_BUILD_NAME`. The helpers are now side-effect-only and called bare. `round_dispatch_env` had the same flaw and would additionally have discarded `REVIEW_CODEX_POLL_INTERVAL_S`, leaving the short-timeout rows polling on the 5 s default.
    - a bulk fixture edit matched **five** setup blocks when only two should change, which would have handed a live round artifact to the preflight-refused rows and quietly destroyed T16.b's own evidence. Reverted and redone surgically.
  - ⚠ **`SPECCRAFT_TASKS_VERIFY_TIMEOUT` takes a Go duration, so `300` is silently unusable and falls back to the 30 s default.** It must be spelled `300s`. T16 is the first task here whose predicate runs long enough to notice — the earlier ones passed with a bare `300` only because they finish in under 30 s, so the bad value never showed. Use `600s` for any predicate that shells out to `bats`.
  - ⚠ this predicate was rewritten from the plan's version, which asserted the **absence** of a `for … in "$round_parent"/*` loop. That grep now matches nothing only by luck: the phrase `for f in "$parent"/*` appears in the **comment** explaining why there is no such loop, and a reword to `$round_parent` would red it. Same trap as T10, so it is a **positive count** of the three load-bearing constructs instead. The patterns also use `.` where a `"` or `$` would sit, so the predicate carries no nested double quotes and nothing to mangle.
  done: $ grep -q '^_review_codex_round_dir_live()' commands/spec/review-codex.lib.sh && test "$(grep -c 'parent=..(review_round_parent)' commands/spec/review-codex.lib.sh)" -eq 1 && test "$(grep -c 'round_dir=..(dirname' commands/spec/review-codex.lib.sh)" -eq 1 && test "$(grep -c 'review_codex_cancel_unconfirmed ..round_dir' commands/spec/review-codex.lib.sh)" -eq 1 && grep -q 'is not a direct child of the review-rounds parent' commands/spec/review-codex.lib.sh && grep -q 'lease has expired' commands/spec/review-codex.lib.sh && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-codex.bats tests/hooks/spec-review-dispatch.bats tests/hooks/review-dispatch-docs.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [x] T17 — RED: the consequence, end to end (AC3b)
  - the "exactly one outcome line" row is what actually covers the emitter count's variable-built hole; without it the retention assertions pass with a second emitter present.
  - it must **not** assert the dir survives a lease-expired sweep *after a failed quarantine write* — that assertion was in AC3b at revision 1 and is wrong.
  - **observed: all three rows arrived GREEN.** T14 and T16 had already built the behaviour end to end, so this task surfaced no defect. Recorded as what happened rather than dressed up as a red — the rows are still worth having, and they are demonstrably not vacuous: the third row is a **mutation test** that neuters the quarantine call in a mutant lib and then proves the very same sweep reclaims the dir and deletes the payload. That is what establishes the first row's retention assertions can fail at all.
  - ⚠ **the first draft of the retention row passed for the wrong reason and failed honestly.** It let the stub default to `completed` during the sweep, so AC3a's resolver probed the recorded root/cwd, found the job **terminal**, and correctly **released** the dir. Retention is conditional on the reviewer possibly still running — that is the entire justification for keeping the paths — so the sweep now runs with the job reporting `running`. A fixture that let the job finish was testing the opposite scenario while reading like this one.
  - the third row publishes a **second** round dir for the mutant, so the first dir's surviving quarantine cannot make the mutant look protected.
  - the agent output path (`$d/codex.out`, which `review.md:155` redirects dispatch stdout into) is asserted alongside the payload: it is the other half of what an operator needs to finish the turn by hand.
  - verified under **zsh**: dir survives, payload kept, and the sweep reports the retained block.
  done: $ grep -qF '@test "a dispatch whose job outlives its budget and whose cancel cannot be confirmed leaves the round dir quarantined"' tests/hooks/spec-review-codex.bats && grep -qF '@test "exactly one outcome line is recorded for that agent"' tests/hooks/spec-review-codex.bats && grep -qF '@test "reverting the helper to a bare printf lets the same sweep reclaim the dir and delete the payload"' tests/hooks/spec-review-codex.bats

- [x] T18 — GREEN: whatever T17 surfaces (AC3b). **[300s]**
  - expected: the dispatch must leave `$agent.out` in place and emit exactly one outcome line.
  - **nothing to implement.** T17 surfaced no defect: both expectations already held. This is a legitimately empty GREEN rather than a skipped one, and the distinction is mechanical — T17's mutation row proves its assertions bite, so "already green" means the earlier tasks were right, not that the rows are inert. No production change belongs here, and inventing one to justify the task would be worse than recording the fact.
  - suite at this point: **1137 ok / 0 not ok / 2 skip**.
  done: $ o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-codex.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [x] T19 — RED: on `codex-quarantine-failed` the round SKIPS `review_round_cleanup` (AC3b)
  - red observed: all four rows red, 1137 ok / 4 not ok. Row 1's diagnostic is the defect itself — **the round dir was DELETED after a failed quarantine write** — and row 4's is the current fence printed verbatim, showing there is no guard condition to neuter.
  - the rows **EXECUTE the runbook's own fence** rather than grepping it: the block is extracted from the markdown, prefixed with the lib source line, and run under the libs' own `set -euo pipefail`. A grep would pass on a fence that names the token in a comment and deletes the dir anyway.
  - `cleanup_fence` **refuses** when the runbook holds more or fewer than one fenced block calling `review_round_cleanup` (today: exactly one, at `:447-453`). Returning the first of several would silently test the wrong block.
  - row 2 pins **non-counting, not fatal**: quorum 1 is met by the one real approval and quorum 2 is not, so the failed agent contributes nothing while the round still computes. It also asserts the retention branch appears **after** `review_finalize_round` in the runbook — the dir is still needed for the durable writes.
  - red observed: `review_round_all_terminal` loops exclusively over `review_subagent_active_list` (`find … -name '*.subagent'`, `:1036-1048`); a Codex job leaves no stamp, the list is empty, the function returns 0 by its own "no launch records ⇒ terminal" rule, and `review_round_cleanup "$ROUND_DIR"` `rm -rf`s the dir in the same session.
  - the survival row drives the runbook's **own end-of-round sequence** (`skills/review-round/SKILL.md:448-452`), not the helper alone — the part the helper's exit status cannot establish.
  done: $ grep -qF '@test "on codex-quarantine-failed the runbook skips review_round_cleanup for that round dir"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "verdict synthesis and the quorum computation still run, with that agent non-counting"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "the payload and the agent out file are still present after the round ENDS"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "restoring the unconditional review_round_cleanup deletes the payload"' tests/hooks/spec-review-round-runbook.bats

- [x] T20 — GREEN: the runbook and the command body, in lockstep (AC3b)
  - ⚠ touches **both** `skills/review-round/SKILL.md` (`:445-453`) and `commands/spec/review.md` (dispatch-site outcome handling) — the 0054 drift class. One commit.
  - a new `$VAR` in a runbook fence must be assigned there or declared in the parameter table, or `spec-review-round-runbook.bats:989`/`:1039` red. Both `$OUTCOMES` and `$ROUND_DIR` were already declared, so the new branch needed no table change.
  - green: runbook 65 ok, full suite **1141 ok / 0 not ok / 2 skip**. Drift clean; `claude plugin validate .` still passes with only the five known unquoted-placeholder warnings.
  - the token branch is **first** in the fence, and the runbook now states why it is the one gate `review_round_cleanup` cannot re-check for itself: the other two it can (it re-validates the path and refuses a quarantined dir), but this token means the quarantine write *failed*, so there is no file to refuse on.
  - ⚠ `review.md`'s dispatch line gained `|| true`. Without it a non-zero dispatch aborts the loop before the grep that routes the token into `$OUTCOMES` — and the surrounding prose already promises "refusal is **per agent**; one over-budget reviewer must not sink a round the other reviewers can still complete", so the guard makes the fence match the contract the text states two paragraphs later rather than changing it.
  - the dispatch's own stdout is the carrier: `review.md:155` redirects it into `$agent.out`, and the new grep lifts the token from there into `$OUTCOMES`, which is what the end-of-round gate actually reads.
  - **observation for the scoped review round, checked and deliberately NOT fixed here.** Step 4 validates `$agent.out` unconditionally, so an agent with my new `failed codex-quarantine-failed` record ALSO gets an `attestation-failed` record — two lines for one agent. Verified harmless to both consumers: `review_responses_complete` and `review_approval_quorum_met` iterate line-by-line and key on neither agent nor uniqueness, so the second line changes neither result (one non-verdict already makes the round incomplete, and neither line is an approval). It is also an **improvement on the status quo** rather than a regression — before this change the real reason stayed in `$agent.out` and `$OUTCOMES` recorded only the derived `attestation-failed`. The residue is a cosmetic double report of a true fact; de-duplicating would add a per-agent rule nothing tests, in a file AC3b was supposed to touch minimally. Left for the round to rule on.
  done: $ grep -qF 'codex-quarantine-failed' skills/review-round/SKILL.md && grep -qF 'codex-quarantine-failed' commands/spec/review.md && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-runbook.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

> **Push here.** Second CI checkpoint, then `/speccraft:spec:review-code` scoped to the `review-codex.lib.sh` + `review-round.lib.sh` + `SKILL.md` + `review.md` diff (`plan.md` §7).

## AC4 / AC5 / AC9 — the 0052 corpus arm

New sibling `tests/hooks/spec-review-payload-floor.bats` holds the assertions;
adding a row to `spec-review-payload.bats` itself would break AC10's pin.

- [x] T21 — RED: the three defects, pinned from the sibling (AC4, AC5, AC9)
  - red observed: 2 of 7 red — the superseded sentence (named at its line) and the compiled-default branch (diagnostic listing all three `REVIEW_MAX_ARGV_BYTES_DEFAULT` uses inside the arm). The extractor self-check, both mutation controls and the reproduction row are green, which is what makes the two reds mean something.
  - ⚠ **two of my own traps, both caught by the controls I wrote to catch them.** Worth recording because they are the same class this spec exists to remove:
    - **`grep -F` takes a bracket class LITERALLY.** The first draft spelled the self-match-avoiding needles `grep -qF 'archiv[e]'`, so two rows searched for text that exists nowhere and passed **vacuously**. The mutation control failed and said so. Bracket-escaped needles must use plain `grep -q`; only bracket-free needles may use `-F`.
    - **a whole-file grep for `review_effective_limit argv` passed on line 958**, an unrelated row that tests that helper directly. **Fourth sighting of the whole-file-grep trap in this spec** (T10, T16, T42's predicate, here). Every assertion about the arm is now scoped to the arm's own extracted `@test` block.
  - the block is located by a **marker inside it** (`largest_archived_spec`), never by its title: AC9 renames that title in T23, so a name anchor would break on the very fix it checks.
  - an extractor self-check row comes first — without it all three scoped rows pass on an empty haystack the moment the marker moves or the closing brace is indented.
  - red observed: `spec-review-payload.bats:1520` still says "neither can a new archive entry"; `:1542` compares `$tiered` against `REVIEW_MAX_ARGV_BYTES_DEFAULT` while `:1543` asserts on `review_budget_check`, which reads the **effective** limit; `:1504`'s name says "argv" while `:1540` asserts the payload bound.
  - patterns are bracket-escaped so this file does not match itself; prose greps use a short distinctive `grep -F` on the single logical line, never a multi-word phrase a wrap can split.
  - the pre-fix misclassification is **reproduced inline and run** with an override above the live tiered size.
  done: $ grep -qF '@test "no comment in the 0052 corpus arm claims an archive entry cannot red it"' tests/hooks/spec-review-payload-floor.bats && grep -qF '@test "the superseded-claim row bites when the sentence is restored"' tests/hooks/spec-review-payload-floor.bats && grep -qF '@test "the corpus arm branches on the effective argv limit, not the compiled default"' tests/hooks/spec-review-payload-floor.bats && grep -qF '@test "the pre-fix corpus-arm branch misclassifies under an exported REVIEW_MAX_ARGV_BYTES"' tests/hooks/spec-review-payload-floor.bats && grep -qF '@test "the test-name row bites when the old argv name is restored"' tests/hooks/spec-review-payload-floor.bats

- [x] T22 — GREEN (AC4 + AC5): the arm's comment and body only — NO name change in this task
  - delete the superseded sentence; state what actually bounds the arm. Branch on `review_effective_limit argv`; pin both dispositions by name; export a high `REVIEW_MAX_PAYLOAD_BYTES` in both sub-cases so payload refusal cannot mask the argv disposition.
  - [x] T22.a — AC4: the sentence is gone and replaced by what actually bounds the arm — the payload limit plus a named disposition for whichever side of the argv limit the corpus lands on. The comment now points AT the amendment it used to contradict instead of being refuted by it eight lines down.
  - [x] T22.b — AC5: one `argv_limit="$(review_effective_limit argv)"` consulted by the branch and by the diagnostic inside it, so the two can no longer disagree.
  - [x] T22.c — AC5: **both** dispositions pinned by name. The `else` arm previously asserted NOTHING, so the one disposition a shrinking archive can produce was the one disposition unguarded.
  - [x] T22.d — AC5: `REVIEW_MAX_PAYLOAD_BYTES` raised for the duration of the branch, derived from the measured size (`tiered * 4`) so it cannot drift below the corpus it must clear. Necessary because `review_budget_check` tests the payload limit **first for every mode, `argv` included** (`review.lib.sh`), so a low payload limit answers `refuse:payload-limit` to an argv query and masks the disposition the block exists to pin.
  - green: **1154 ok / 0 not ok / 2 skip**; T21's two reds are both green, and no other row moved. 120 `@test` names, **0** differing from `19317e5` — T23 still owns the rename.
  - verified across FOUR limit configurations, not just the ambient one: default; `REVIEW_MAX_ARGV_BYTES=200000` (above the corpus → takes the `else` arm, which red-ed pre-fix); `=70000` (stays on the over-argv arm); and `REVIEW_MAX_PAYLOAD_BYTES=70000` (the masking case). All four green.
  - the defect reproduced against the PRE-FIX shape, not merely asserted about: reverting the branch condition to `REVIEW_MAX_ARGV_BYTES_DEFAULT` in a copy and running it under `REVIEW_MAX_ARGV_BYTES=200000` fails with exactly the predicted misclassification — *"tiered is 104443 bytes, over the effective argv limit 200000, yet the budget answered 'ok'"*.
  - ⚠ **I overcorrected first, and the four-configuration check caught it.** The `full > limit * 2` demonstration assertion was switched to the effective limit too, for a single consistent notion of "the limit" — wrong. That line is a claim about THE PRODUCT (the bug is real against the limit speccraft ships); reading the effective limit there lets an env var falsify a statement about the default, and it red-ed at 298,250 B of full paste for no product reason. Reverted to `REVIEW_MAX_ARGV_BYTES_DEFAULT` with the distinction stated in place: a RUNTIME disposition reads the effective limit, a claim about the shipped default reads the default. Two notions of the limit in one block is correct here; what is not correct is using either one by accident.
  - ⚠ **the floor's own AC4 mutation control was inert, and only T22 could reveal it.** It appended the sentence to the END of the copy — outside every `@test` block, so `live_arm_block` never saw the injection — and passed anyway because it was finding the REAL sentence still present in the unfixed arm. A control that works only while the defect is unfixed is the exact inverse of a control. Now the sentence is inserted INSIDE the block by an anchored `awk` that exits 3 if the anchor is missing, and the row asserts the injection landed in the extracted block BEFORE trusting the predicate to have detected it. **Fifth sighting of this class in this spec** (T10, T16, T42's predicate, T21, here).
  done: $ test "$(grep -c 'neither can a new archive entry' tests/hooks/spec-review-payload.bats)" -eq 0 && grep -qF 'review_effective_limit argv' tests/hooks/spec-review-payload.bats && test "$(grep -c '^@test' tests/hooks/spec-review-payload.bats)" -eq 120 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-payload.bats tests/hooks/spec-review-payload-floor.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [ ] T23 — GREEN (AC9): the rename, exactly one name differing from `19317e5`
  - `:1504` → "…composes under the payload limit while a full paste exceeds the argv limit by more than 2x". The sibling static-corpus row at `:1488` keeps its argv wording.
  done: $ test "$(grep -c '^@test' tests/hooks/spec-review-payload.bats)" -eq 120 && T="$(mktemp)" && git show 19317e5:tests/hooks/spec-review-payload.bats | grep '^@test' > "$T" && test "$(grep '^@test' tests/hooks/spec-review-payload.bats | grep -Fxv -f "$T" | wc -l | tr -d ' ')" -eq 1 && rm -f "$T"

## AC6 — the false reproducibility claim

- [ ] T24 — RED: scoped to `specs/domains/spec-lifecycle.md` by path (AC6)
  - ⚠ **do NOT write a repo-wide absence grep.** The phrase lives in 7 files, including `specs/.archive/0054-review-dispatch-modes/spec.md` and its `review-snapshot.md` — a **closed** spec whose edit the immutability guardrail forbids — and `.speccraft/history.md`, where it is quoted *as the defect*. A repo-wide grep would require a guardrail violation to go green.
  - red observed: `specs/domains/spec-lifecycle.md:24` carries the claim verbatim and no bats row reads that file today.
  done: $ grep -qF '@test "spec-lifecycle.md no longer claims git diff HEAD is reproducible from HEAD"' tests/hooks/spec-review-code.bats && grep -qF '@test "the reproducibility-claim row bites when the old phrasing is restored"' tests/hooks/spec-review-code.bats && grep -qF 'specs/domains/spec-lifecycle.md' tests/hooks/spec-review-code.bats

- [ ] T25 — GREEN: the corrected bullet names three things (AC6)
  - the **frozen artifact** is the reproducible record; a ref-based claim holds only for `<ref>...HEAD` with **both endpoints pinned to commits**; the artifact's **lifetime is the round**, because cleanup removes it.
  done: $ test "$(grep -c 'exactly reproducible from the recorded' specs/domains/spec-lifecycle.md)" -eq 0 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-code.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

## AC7 — every hook command is space-safe

- [ ] T26 — RED: new `tests/hooks/hooks-json-quoting.bats` (AC7)
  - the quoting row asserts it **saw five** command entries, so it cannot pass vacuously; the bite row uses **five mutants, one per entry** — "the file mentions a quote somewhere" is not the check.
  - the spaced-path row is the load-bearing one: a marker stub per hook under `$TEST_DIR/plugin dir with space/hooks/`, each entry's `command` string run through `sh -c` with `CLAUDE_PLUGIN_ROOT` set to that path, every marker required. A quoting grep cannot establish this.
  - the validator row is `claude`-gated and skips with a stated reason; the validator **exits 0 regardless**, so its output is the oracle (`plan.md` §6 ruling 6).
  - red observed: all five entries in `hooks/hooks.json` are bare today; the validator emits exactly five such warnings.
  done: $ grep -qF '@test "no hook command field carries a bare unquoted CLAUDE_PLUGIN_ROOT"' tests/hooks/hooks-json-quoting.bats && grep -qF '@test "the quoting row bites on any single re-introduced bare placeholder"' tests/hooks/hooks-json-quoting.bats && grep -qF '@test "all five hooks execute from a plugin root containing a space"' tests/hooks/hooks-json-quoting.bats && grep -qF '@test "the spaced-path row fails on the pre-fix unquoted command"' tests/hooks/hooks-json-quoting.bats

- [ ] T27 — GREEN: quote the placeholder in all five entries (AC7)
  done: $ test "$(jq -r '[.hooks[][].hooks[].command] | length' hooks/hooks.json)" -eq 5 && test "$(jq -r '[.hooks[][].hooks[].command] | map(select(test("\"\\$\\{CLAUDE_PLUGIN_ROOT\\}"))) | length' hooks/hooks.json)" -eq 5 && jq -e . hooks/hooks.json >/dev/null && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/hooks-json-quoting.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

## AC8 / 8a / 8b — spec id allocation

- [ ] T28 — RED: new `tests/hooks/spec-new-id-allocation.bats` (AC8)
  - red observed: no `spec_new_next_id` exists; `commands/spec/new.md:37` is an instruction to a model, which is why nothing could regression-test it.
  - `reserves-specs` is read from **frontmatter only** — `0005`'s own spec names the field in backticked body prose, so a loose grep reads prose as a reservation.
  - two **run** mutants: a test-local `naive_next_id` reproducing the shipped `ls specs/` rule returns a colliding id; an allocator ignoring reservations returns the reserved id.
  done: $ grep -qF '@test "spec_new_next_id returns 0056 for this repo'"'"'s live tree"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "spec_new_next_id returns 0001 for an empty fixture"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "spec_new_next_id skips an id reserved by reserves-specs at max+1"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "reserves-specs is read from frontmatter only, never from prose"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "an allocator that scans only specs slash returns a colliding id on the archived fixture"' tests/hooks/spec-new-id-allocation.bats

- [ ] T29 — GREEN: `spec_new_next_id <repo-root>` in `commands/spec/new.lib.sh` (AC8)
  - scans `specs/*/` **and** `specs/.archive/*/`; collects column-0 `^reserves-specs:` from every `spec.md` in both trees; returns the lowest four-digit id above the highest existing and not reserved; `0001` for an empty tree.
  - iterate with `while IFS= read -r`, **never** `for x in $list` — that iterates once under zsh, the exact shape AC10 names.
  done: $ grep -q '^spec_new_next_id()' commands/spec/new.lib.sh && grep -qF '.archive' commands/spec/new.lib.sh && grep -qF 'reserves-specs' commands/spec/new.lib.sh && test "$(bash -c '. ./commands/spec/new.lib.sh && spec_new_next_id "$PWD"')" = "0056" && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-new-id-allocation.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [ ] T30 — RED: the standing id-uniqueness row (AC8a)
  - ⚠ this row starts **green** on the live tree (53 ids, 0 duplicates), so it must be proven to bite: the bite fixture holds one id in `specs/` and the **same id archived** — the exact shape the archive-blind allocator would have produced, not merely a duplicate within one directory.
  done: $ grep -qF '@test "no spec id appears twice across specs and specs archive"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "the duplicate-id row fails on a fixture holding one id in specs and the same id archived"' tests/hooks/spec-new-id-allocation.bats

- [ ] T31 — GREEN: the `spec_ids_for <root>` collector, naming the duplicates in its message (AC8a)
  done: $ grep -qF 'spec_ids_for' tests/hooks/spec-new-id-allocation.bats && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-new-id-allocation.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [ ] T32 — RED: the bootstrap ordering and the shipped step-4 invocation (AC8b)
  - red observed: `new.md` sources the lib in **step 5** while allocating in **step 4**, so a `spec_new_next_id` call dropped into step 4 as-is invokes an **unsourced function**.
  - the ordering row compares line numbers; the invocation row **extracts and RUNS** the shipped step-4 text against a fixture with archived ids and a reservation, and asserts the scaffold was created at the **returned** id.
  done: $ grep -qF '@test "new.md sources the lib before it allocates an id"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "the shipped step-4 invocation, extracted and RUN, allocates on a fixture with archived ids and a reservation"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "the extracted invocation fails when its return value is discarded"' tests/hooks/spec-new-id-allocation.bats && grep -qF '@test "the ls-specs absence row bites when the instruction is restored"' tests/hooks/spec-new-id-allocation.bats

- [ ] T33 — GREEN: move the bootstrap ahead of allocation (AC8b)
  - step 4 becomes `NEXT_ID="$(spec_new_next_id "$REPO_ROOT")"`; downstream steps use `$NEXT_ID`; the `ls specs/` instruction is gone.
  done: $ test "$(grep -c 'ls specs/' commands/spec/new.md)" -eq 0 && grep -qF 'spec_new_next_id' commands/spec/new.md && test "$(grep -n 'source .*new.lib.sh' commands/spec/new.md | head -1 | cut -d: -f1)" -lt "$(grep -n 'spec_new_next_id' commands/spec/new.md | head -1 | cut -d: -f1)" && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-new-id-allocation.bats tests/hooks/spec-new-from.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

## AC9a / AC9b — the `## Reviewers` table on the write path

- [ ] T34 — RED: validation before publication, in `spec-review-round-runbook.bats` (AC9a, AC9b)
  - red observed: the runbook writes `review.md` at `commands/spec/review.md:222` **before** `review_finalize_round` (`:227`), and finalize promotes the snapshot and stamps the fingerprint (`review.lib.sh:509-518`) with no knowledge of the candidate's shape.
  - a malformed artifact is a **publishing** fault: the refused round must report the **same quorum result** as a well-formed one, and must not retroactively un-approve.
  - the shipped-call-site row is the only thing standing between AC9b and the 0054 "shipped dead" failure (`plan.md` §6 ruling 1).
  done: $ grep -qF '@test "a staged synthesis with no Reviewers section is refused and nothing is published"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "a staged synthesis whose Reviewers table has no Vendor column is refused"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "a refused synthesis leaves review.md and review-snapshot.md byte-identical"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "a refused synthesis reports the same quorum result as a well-formed one"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "each of the four review commands passes a staged synthesis rather than writing review.md directly"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "removing the table validation lets the omitted-section case through"' tests/hooks/spec-review-round-runbook.bats

- [ ] T35 — GREEN: stage, validate, then publish (AC9a, AC9b)
  - [ ] T35.a — `review_reviewers_table_valid <candidate> <outcomes>` emits `ok` or one named reason as data (`reviewers-table-missing`, `reviewers-table-no-vendor-column`, `reviewers-table-missing-agent <agent>`). `ok` is a **proceed token** the caller branches on and **never records** — a recorded `ok` aborted every subagent round in 0054.
  - [ ] T35.b — `review_finalize_round` gains a **7th optional** positional `<staged-review>`: validate before any durable write, install via same-dir temp + rename, then promote/stamp for the `spec` lane; on failure emit `synthesis: refused <reason>` with both round predicates **unchanged**, no install, no promote, no stamp, no status promotion, non-zero return.
  - [ ] T35.c — `skills/review-round/SKILL.md` stages `$ROUND_DIR/review.candidate.md` and hands it over; the runbook no longer writes `review.md` itself. Declare `$CANDIDATE` in the parameter table or assign it in the fence, or `:989`/`:1039` red.
  - [ ] T35.d — the four command bodies pass the staged candidate, **except `review-code`**, out of reach by the AC's own words (no `review.md`, no snapshot, no status).
  - [ ] T35.e — `kind = code` **plus** a staged candidate is a named exit 2, never a silent ignore (`plan.md` §6 ruling 2).
  - ⚠ touches a lib **and** the runbook **and** four command bodies — the 0054 drift class. One commit.
  done: $ grep -q 'review_reviewers_table_valid()' commands/spec/review.lib.sh && grep -qF 'reviewers-table-missing' commands/spec/review.lib.sh && grep -qF 'review.candidate.md' skills/review-round/SKILL.md && test "$(grep -c 'review.candidate.md' commands/spec/review.md)" -ge 1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-runbook.bats tests/hooks/spec-review-vendor.bats tests/hooks/spec-review-subagent.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

> **Push here**, then the second scoped diff round over the publish path (`plan.md` §7).

## AC10 — parity, floor, close gate

- [ ] T36 — RED: the changed helper BODIES run under bash AND zsh (AC10)
  - only `spec_new_next_id` needs a `parity_lib` extension — `review.lib.sh` chains the other two libs (`:2111`, `:2386`), so their bodies are already in scope (`plan.md` §5). The extension needs its own self-check row or the new arm passes vacuously.
  - **`_review_codex_round_dir_live` and `review_record_dispatch_outcome` added to the list** after the scoped review round raised the gap. Both already pass a manual zsh exercise, which is explicitly NOT the same as a committed row — the round was right that a transcript in `tasks.md` does not meet AC10.
  done: $ grep -qF '@test "the parity harness detects a difference in an extra lib too"' tests/hooks/spec-review-shell-parity.bats && grep -qF '@test "spec_new_next_id agrees across shells"' tests/hooks/spec-review-shell-parity.bats && grep -qF '@test "review_round_quarantine agrees across shells"' tests/hooks/spec-review-shell-parity.bats && grep -qF '@test "review_codex_cancel_unconfirmed agrees across shells"' tests/hooks/spec-review-shell-parity.bats && grep -qF '@test "_review_codex_round_dir_live agrees across shells"' tests/hooks/spec-review-shell-parity.bats && grep -qF '@test "review_record_dispatch_outcome agrees across shells"' tests/hooks/spec-review-shell-parity.bats && grep -qF 'new.lib.sh' tests/hooks/spec-review-shell-parity.bats

- [ ] T37 — GREEN: fix whatever zsh exposes (AC10)
  - expect the two recorded classes: unquoted-expansion iteration, and `$RANDOM`/command-substitution reuse. zsh is **required**, never silently skipped.
  done: $ command -v zsh >/dev/null && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-shell-parity.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -c '# skip')" -eq 0

- [ ] T38 — REFACTOR: one shared cwd-recording stub `node` (AC10)
  - T5, T15 and T17 each need a cwd-keyed companion stub; fold `plant_cwd_keyed_node` (`spec-review-codex.bats:1636`) into `tests/hooks/stubs/` so it exists once.
  done: $ test -f tests/hooks/stubs/cwd-keyed-node.sh && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-codex.bats tests/hooks/spec-review-round-dir.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [ ] T39 — Close gate: suite, floor count, Go, drift, `bin/` (AC10). **[300s]**
  - [ ] T39.a — full `tests/hooks/` green, no `not ok`, and the **new total row count recorded** in `plan.md` and `changelog.md` (projection ~1187; the *measured* figure is what gets recorded — an unexplained change is indistinguishable from drift)
  - [ ] T39.b — the 0052 floor is 120 rows with exactly one name differing from `19317e5`
  - [ ] T39.c — `go test -C tools -count=1 ./...` green
  - [ ] T39.d — drift clean; `bin/` and `tools/bin/` uncommitted
  - [ ] T39.e — `tasks-verify` structural clean — **without `--run`**, which inside a predicate is unbounded self-recursion
  - ⚠ tighten every `-ge` floor to the exact measured count before close, or it will not bite on a deleted file.
  done: $ o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/ 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -ge 1180 && test "$(grep -c '^@test' tests/hooks/spec-review-payload.bats)" -eq 120 && T="$(mktemp)" && git show 19317e5:tests/hooks/spec-review-payload.bats | grep '^@test' > "$T" && test "$(grep '^@test' tests/hooks/spec-review-payload.bats | grep -Fxv -f "$T" | wc -l | tr -d ' ')" -eq 1 && rm -f "$T" && go test -C tools -count=1 ./... >/dev/null && PATH="$PWD/bin:$PATH" speccraft-drift scan-all >/dev/null && PATH="$PWD/bin:$PATH" speccraft-state tasks-verify specs/0055-live-smoke-defect-sweep/tasks.md && test -z "$(git status --porcelain bin/ tools/bin/)"

- [ ] T40 — MANUAL, credit-spending: the live smoke, the validator, the macOS leg (AC2, AC7, AC10)
  - [ ] T40.a — `SPECCRAFT_LIVE_CODEX_SMOKE=1 bats tests/hooks/live-codex-smoke.bats` on a credentialed host: AC26 and AC26a both pass, and AC26a observes a **non-terminal** status before the cancel and **`cancelled`** after. **Transcribe both observations.**
  - [ ] T40.b — `claude plugin validate .` reports **no** unquoted-placeholder warning (the command exits 0 either way, so the output is the oracle)
  - [ ] T40.c — the macOS CI leg green on PR #5
  - **Operator only — no agent may spend credits on a credentialed host.** The predicate proves the observations were *transcribed*, not that they occurred; that residue is irreducible and is the contract 0054's AC26 shipped under.
  done: $ grep -qF 'AC26a live observation' specs/0055-live-smoke-defect-sweep/changelog.md && grep -qF 'claude plugin validate' specs/0055-live-smoke-defect-sweep/changelog.md

## Review remediation — the scoped `review-code` round on the AC3b diff

Round run 2026-12-10 against `git diff ac90a6f...HEAD`, both reviewers `cli`
(this repo's own `agents.toml` is still the pre-0054 registry), payload
171,222 B on stdin, both `budget=ok`, both attestations `ok`. **Both returned
`changes-requested`, and the top two findings were reached independently by
both** — the strongest signal this repo gets.

`conventions.md`'s "a remediation phase gets its own review round" applies, so
these are their own RED→GREEN pair rather than edits folded back into T11-T20.

Verified and NOT acted on: codex.err at 221 KB is `codex exec` echoing the
prompt, not a failure (claude-p flagged it as suspicious — reasonable, wrong);
the identical `payload_sha256` across both reviewers is CORRECT, because the
two payloads are byte-identical, so it is not the 0054 false-quorum shape.
Already scheduled, not missing: zsh parity for the new helpers is **T36**,
whose predicate already names `review_codex_cancel_unconfirmed agrees across
shells` — `_review_codex_round_dir_live` is added to that list.

- [x] T41 — RED: seven findings from the round, six of them defects in AC3b's own diff
  - [x] T41.a — **the runbook's dispatch fence never records the token, so three of four commands keep the defect.** T20 put the consuming gate in `skills/review-round/SKILL.md:448` but the producer only in `commands/spec/review.md`. `arch:review`, `pm:review` and `review-code` all follow the runbook, where `$OUTCOMES` never receives the token — so the gate can never match, `review_round_all_terminal` returns 0, and `review_round_cleanup` deletes the dir exactly as before. **This is the spec-0054 drift class, which T20's own note named as the risk, committed anyway.**
  - [x] T41.b — **the grep matches anywhere in the reviewer's output, not just the outcome line.** On success that stdout is the reviewer's verdict text, so an approving review that merely *quotes* the token gets a spurious failure record — which makes `review_responses_complete` false, writes no `review.md`, and keeps the dir with a false "quarantine write FAILED" message. **Demonstrated rather than hypothesised: both verdicts from this very round contain the literal token.**
  - [x] T41.c — the record **drops the job id**, which is the only actionable part for an operator told to finish the turn by hand.
  - [x] T41.d — **an unconfirmed cancel can produce NO outcome line at all.** `review_codex_cancel_unconfirmed` returns 2 with no stdout when the round dir is gone, and the dispatch calls it `|| true; return 1`. The liveness check runs only pre-launch and a job may run as long as the lease (both default 600 s), so a sweep can legitimately reclaim the dir first. The "may still be running" fact is then lost and step 4 records a generic `attestation-failed`.
  - [x] T41.e — **no test executes `review.md`'s new routing.** T19's rows hand-write `outcomes.txt` and run only the cleanup fence; T20's predicate only greps. Deleting the whole block leaves every row green — the AC8b(ii) weakness this spec rejects elsewhere.
  - [x] T41.f — **`chmod 0500` fault injection violates a real, explicit convention.** `conventions.md:163-185`: "keep it uid-independent … **Never inject with permission bits**: a no-op under root", and it names the fix — pre-create the temp path as a **directory**, so the write fails `EISDIR` as any uid.
  - [x] T41.g — **the "synthesis and quorum still run" row is inert.** It asserts quorum behaviour this diff does not change, plus a first-mention line-number comparison that would pass if the runbook skipped synthesis entirely.
  done: $ grep -qF '@test "the dispatch-outcome recorder is the SOLE router of the token into the outcomes file"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "an approving verdict that merely quotes the token records no failure"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "the recorded outcome keeps the job id"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "a cancel whose round dir vanished still emits exactly one named outcome"' tests/hooks/spec-review-codex.bats && grep -qF '@test "the shipped dispatch, routing and cleanup chain runs end to end with no seeded outcomes"' tests/hooks/spec-review-round-runbook.bats && grep -qF '.quarantine.tmp' tests/hooks/spec-review-codex.bats

- [x] T42 — GREEN: one recorder both files call, so they cannot drift again
  - [x] T42.a — `review_record_dispatch_outcome <agent> <dispatch-out> <outcomes-file>` in `review.lib.sh`: an **anchored** `^failed codex-quarantine-failed <job-id>` match, job id preserved, nothing recorded otherwise. The routing becomes a **lib with executable rows** instead of prose duplicated in two markdown files — which is what makes T41.a structurally unrepeatable rather than fixed once.
  - [x] T42.b — both `skills/review-round/SKILL.md` dispatch fences and `commands/spec/review.md` call it; the cleanup gate's grep is anchored too.
  - [x] T42.c — `review_codex_cancel_unconfirmed` orders its checks so a known job id always yields exactly one named outcome; a vanished round dir emits `failed codex-quarantine-failed <job-id>` and returns 1, because nothing is protected.
  - [x] T42.d — fault injection switched to the convention's own technique; the inert quorum row replaced.
  - green: **1147 ok / 0 not ok / 2 skip**, and all three new behaviours re-verified under **zsh** (recorder records with rc 0; a quoting reviewer gets rc 1 and an empty outcomes file; a vanished round dir emits `failed codex-quarantine-failed job-z`).
  - ⚠ **T41's reds broke the suite-wide `done:` predicates of T16, T18 and T20**, which is inherent to a predicate that shells out to `bats` — a new red anywhere reds every earlier task that runs the same file. T41 and T42 are therefore committed as ONE pair rather than leaving the record in a state where three ticked tasks report `predicate-failed`. Same precedent as T11+T12 and T17+T18.
  - ⚠ the runbook's finalize assertion had to be anchored to `^[[:space:]]+review_finalize_round ` — the call is INSIDE a fenced block, so a column-0 anchor matched nothing while the prose mention at the end of the section would have satisfied a loose one. That is the same inert-assertion shape the row was rewritten to remove, hit again one layer down.
  - ⚠ this predicate's first draft counted `chmod 0500` across the whole file and so could never reach 0: the phrase survives in the **comment** explaining why the technique was abandoned. Anchored to an executable line (`^[[:space:]]*chmod 0500`), since a comment cannot start with it. **Third occurrence of this trap in this spec** (T10, T16, here) — the rule is that a `done:` predicate asserting an absence must be anchored to code, or inverted into a positive count.
  done: $ grep -q '^review_record_dispatch_outcome()' commands/spec/review.lib.sh && test "$(grep -c 'review_record_dispatch_outcome' skills/review-round/SKILL.md)" -ge 2 && grep -qF 'review_record_dispatch_outcome' commands/spec/review.md && test "$(grep -c '^[[:space:]]*chmod 0500' tests/hooks/spec-review-codex.bats)" -eq 0 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-codex.bats tests/hooks/spec-review-round-runbook.bats tests/hooks/spec-review-dispatch.bats tests/hooks/spec-review-round-lifecycle.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [x] T43 — the macOS leg of T42.d: the convention's own injection technique is not portable as written
  - [x] T43.a — **CI run 48601870091, macOS bats, 12 steps — a REAL failure, not starvation.** The two T41.f rows failed at their `rmdir "$d/.quarantine.tmp.$$"` CLEANUP line with ENOENT, which means the injected directory was already gone and **the rows' actual assertions were never reached**. Linux was green at 1147 ok. Recorded class: `feedback_local_green_is_one_platform`.
  - [x] T43.b — diagnosis, by elimination rather than by guess. `$$` is not the cause: the second row calls the function **directly**, with no `run` fork, so the test and the function are literally the same shell. A symlinked `TMPDIR` reproducing the macOS `/var/folders` path shape does **not** reproduce it either (checked; both rows pass). The only statement in the whole `review_codex_cancel_unconfirmed` → `review_round_quarantine` chain that can remove that path is the unguarded `rm -f "$tmp"` at `review-round.lib.sh:611`. **GNU `rm -f` refuses a directory; BSD `rm -f` rmdir's an EMPTY one.** So on macOS the injection was cleared before the write, the write then succeeded, and the row could never have proved what it claims.
  - [x] T43.c — fix, independent of which userland does what: `block_quarantine_write` creates the injected directory **NON-EMPTY**. No `rm -f` can remove a non-empty directory (ENOTEMPTY) on any userland, and `>>` still fails `EISDIR` on one. Both halves verified before being relied on.
  - [x] T43.d — the injection is now **self-verifying**. `unblock_quarantine_write` proves the block was still in force and names the cause if not, then cleans up with `rm -rf` rather than `rmdir` so the cleanup cannot itself fail on a platform difference. Mutation-tested: re-emptying the directory mid-call reds both rows with the injection diagnostic, not with a mystifying token mismatch.
  - ⚠ **separate finding, NOT fixed here and owed its own spec.** That `rm -f "$tmp"` is **unguarded** under `set -euo pipefail`, so a stale temp it cannot remove kills the caller's shell instead of returning 1 — exactly the class this spec sweeps elsewhere. It is masked today only because both shipped call sites are `… || true`, which disables errexit for the whole list. Fixing it would also require deciding whether the writer may `rm -rf` a stale temp DIRECTORY, which would destroy this very injection. Out of scope mid-fix; no override spent.
  - green: **1152 ok / 2 skip**, the only reds being T21's two deliberate ones.
  done: $ test "$(grep -c 'quarantine.tmp.\$\$/occupant' tests/hooks/spec-review-codex.bats)" -eq 1 && grep -q '^unblock_quarantine_write()' tests/hooks/spec-review-codex.bats && test "$(grep -c '^[[:space:]]*rmdir .\$d/.quarantine' tests/hooks/spec-review-codex.bats)" -eq 0 && test "$(grep -c 'block_quarantine_write .\$d.' tests/hooks/spec-review-codex.bats)" -eq 4
