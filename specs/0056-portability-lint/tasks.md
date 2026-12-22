---
spec: "0056"
contract: done-means-v1
---

# Tasks

Predicate rules used throughout: one `&&` chain (no `;`, no `|| true`); POSIX
`/bin/sh` from the repo root; `PATH="$PWD/bin:$PATH"` named literally, never
ambient; `go build -C tools -o ../bin/speccraft-state ./cmd/speccraft-state`
before any predicate that invokes the binary, so a stale cached copy on PATH
cannot answer for HEAD; every flag/token predicate proves the **reader**, not
just the declaration. Row counts are `bats`/`grep '^@test'`, **never `find`**
(over-counts by 2 — see `plan.md` §0). No predicate invokes
`tasks-verify --run` — that is unbounded self-recursion.

Tasks marked **[300s]** / **[600s]** need
`SPECCRAFT_TASKS_VERIFY_TIMEOUT=300s` / `=600s` — **the unit is required**: the
value is a Go duration and a bare `300` silently falls back to the 30s default
with no error.

Three predicates below are deliberately narrower than the obvious form, because
the obvious form **can never pass**. T10's is the third and was found during
implementation, not planning: see its own bullet. See `plan.md` §5 for the
other two: T19 greps the
**alternation** `|for t in `, never the bare `for t in ` that fixture 6 plants
by construction; and T22 reads the floor derivation from `plan.md` only, because
`/speccraft:spec:close` runs the task gate at step 2 and writes `changelog.md`
at step 4.

- [x] T1 — RED: the runner-pin policy check's CLI rows (AC1a, AC1b)
  - 11 rows in a new `tests/hooks/workflow-runner-policy.bats`; all red with the `run()` seam's unknown-subcommand usage error, including the real-tree floor row — a floor that cannot run is not green.
  done: $ test "$(grep -c '^@test' tests/hooks/workflow-runner-policy.bats)" -eq 11 && grep -qF '@test "lint-workflows FLAGS a version-pinned runs-on label with no justifying comment"' tests/hooks/workflow-runner-policy.bats && grep -qF '@test "lint-workflows REJECTS a justification two lines above the runs-on line"' tests/hooks/workflow-runner-policy.bats && grep -qF '@test "lint-workflows FAILS CLOSED on a runs-on form it does not understand"' tests/hooks/workflow-runner-policy.bats && grep -qF '@test "the policy check'"'"'s header states that it detects NO retirement"' tests/hooks/workflow-runner-policy.bats

- [x] T2 — GREEN: `speccraft-state lint-workflows` (AC1a, AC1b)
  - [x] T2.a — `tools/go.mod` + `tools/go.sum` declare `gopkg.in/yaml.v3 v3.0.1` (pinned; measured reachable)
  - [x] T2.b — `lint_workflows_cmd.go` parses with `yaml.Node` and discriminates scalar / sequence / `group`+`labels` mapping / statically enumerable `matrix`, and **errors** on any other form
  - [x] T2.c — the pin policy: justified only by a `#` comment on the immediately preceding line or trailing the `runs-on:` line; nothing else counts
  - [x] T2.d — `--report` emits line-oriented `key<TAB>value` facts (no JSON, no `jq` dependency)
  - [x] T2.e — one arm in `main.go`'s `run()` switch
  - [x] T2.f — table-driven `lint_workflows_cmd_test.go` covering every handled form plus the unhandled-form fail-closed path
  - write the callee before the caller; a forward reference spends build-repair budget
  done: $ go build -C tools -o ../bin/speccraft-state ./cmd/speccraft-state && grep -q 'gopkg.in/yaml.v3' tools/go.mod && grep -q 'gopkg.in/yaml.v3' tools/go.sum && grep -q 'gopkg.in/yaml.v3' tools/cmd/speccraft-state/lint_workflows_cmd.go && grep -q 'lint-workflows' tools/cmd/speccraft-state/main.go && go test -C tools -count=1 ./cmd/speccraft-state/ >/dev/null 2>&1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/workflow-runner-policy.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 11

- [x] T3 — RED: the lint script's oracles, against PATH stubs (AC1, AC2)
  - 13 rows in a new `tests/hooks/lint-ci-script.bats`; all red because `scripts/lint-ci.sh` does not exist. The three AC2 controls — **silent success**, **wrong target**, **invocation failure** — are each a separate row, because absence of a warning is also what a missing binary, an aborted run and a wrong directory produce.
  done: $ test "$(grep -c '^@test' tests/hooks/lint-ci-script.bats)" -eq 13 && grep -qF '@test "lint-ci FAILS when the fixture produces only an UNRELATED lint error"' tests/hooks/lint-ci-script.bats && grep -qF '@test "lint-ci FAILS a SILENT validator that exits 0 and prints no sentinel"' tests/hooks/lint-ci-script.bats && grep -qF '@test "lint-ci FAILS when the validator names a target other than the requested root"' tests/hooks/lint-ci-script.bats && grep -qF '@test "scripts/lint-ci.sh never branches on claude plugin validate'"'"'s exit status"' tests/hooks/lint-ci-script.bats

- [x] T4 — GREEN: `scripts/lint-ci.sh` (AC1, AC2)
  - [x] T4.a — the pinned `actionlint` over `.github/workflows/`, failing on any finding against the shipped workflows
  - [x] T4.b — the two generated label fixtures: the invalid one must produce the **runner-label diagnostic specifically**, the valid control must not
  - [x] T4.c — `speccraft-state lint-workflows` invoked over the workflow dir
  - [x] T4.d — `claude plugin validate .` gated on the `Validation passed` sentinel **and** the requested root named in the output; a non-zero invocation fails on its own; any hook-quoting warning fails
  done: $ test -x scripts/lint-ci.sh && grep -qF 'Validation passed' scripts/lint-ci.sh && grep -qF 'claude plugin validate' scripts/lint-ci.sh && grep -qF 'lint-workflows' scripts/lint-ci.sh && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/lint-ci-script.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 13

- [x] T5 — RED: `lint.yml`'s trigger surface, from parsed YAML (AC6a, AC2)
  - 8 rows in a new `tests/hooks/lint-workflow-file.bats`; all red because `.github/workflows/lint.yml` does not exist. Two of them are **bite** rows run against mutated copies under `$TEST_DIR`, so the trigger and `paths-ignore` assertions cannot be asserting a constant.
  done: $ test "$(grep -c '^@test' tests/hooks/lint-workflow-file.bats)" -eq 9 && grep -qF '@test "lint.yml triggers on pushes to EVERY branch, not only main"' tests/hooks/lint-workflow-file.bats && grep -qF '@test "lint.yml declares NO paths-ignore key at any level"' tests/hooks/lint-workflow-file.bats && grep -qF '@test "the paths-ignore row BITES on a fixture copy that adds one under push"' tests/hooks/lint-workflow-file.bats && grep -qF '@test "ci.yml'"'"'s triggers and credential-gated job boundaries are UNCHANGED"' tests/hooks/lint-workflow-file.bats

- [x] T6 — GREEN: `.github/workflows/lint.yml` (AC6a)
  - [x] T6.a — `on: push` with no branch filter, `on: pull_request: branches: [main]`, and **no `paths-ignore` at any level**
  - [x] T6.b — one `ubuntu-latest` job, no macOS runner, no `secrets.*`
  - [x] T6.c — `actions/setup-go` with `cache: false` and tools resolved from a clean PATH, so cold provisioning is exercised on every run rather than simulated
  - [x] T6.d — pinned `actionlint` and pinned `claude` fetches, then `scripts/lint-ci.sh`
  - [x] T6.e — `ci.yml` byte-unchanged
  - ⚠ every grep below runs over the file with **comments stripped**. The raw-file form was unsatisfiable: `lint.yml` documents *why* it avoids `paths-ignore`, a retired `macos-14` label and secrets, so the raw counts are 2/1/1 while the real properties are 0/0/0. An assertion a code comment can satisfy cannot detect the code's removal — measured, after a mutation that deleted `cache: false` left the matching bats row green (`plan.md` §5).
  done: $ test -f .github/workflows/lint.yml && b=$(sed 's/#.*//' .github/workflows/lint.yml) && test "$(printf '%s\n' "$b" | grep -c 'paths-ignore')" -eq 0 && test "$(printf '%s\n' "$b" | grep -c 'macos')" -eq 0 && test "$(printf '%s\n' "$b" | grep -c 'secrets\.')" -eq 0 && printf '%s\n' "$b" | grep -qF 'cache: false' && printf '%s\n' "$b" | grep -qF 'scripts/lint-ci.sh' && go build -C tools -o ../bin/speccraft-state ./cmd/speccraft-state && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/lint-workflow-file.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 9

- [x] T7 — REFACTOR: extract the self-tested parity harness (AC4)
  - `require_zsh`/`in_shell`/`in_shell_with`/`parity`/`parity_lib` move to `tests/hooks/helpers/shell-parity.bash`; `spec-review-shell-parity.bats` loads it. One harness, two consumers — never a second harness. Its 34 existing rows staying green is the whole oracle.
  done: $ test -f tests/hooks/helpers/shell-parity.bash && grep -qF 'load helpers/shell-parity' tests/hooks/spec-review-shell-parity.bats && grep -qF 'in_shell_with()' tests/hooks/helpers/shell-parity.bash && test "$(grep -c '^in_shell()' tests/hooks/spec-review-shell-parity.bats)" -eq 0 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-shell-parity.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 34

- [x] T8 — RED: bash/zsh parity, the positive controls, and `local_options` (AC3, AC4, AC5) **[300s]**
  - [x] T8.a — 2 self-check rows, without which the whole new file could pass vacuously
  - [x] T8.b — 8 empty-parent parity rows, one per converted function, each capturing stdout and stderr **separately**, recording the status **from within the calling shell**, asserting a **post-call survival marker**, and asserting the function was **found and run**
  - [x] T8.c — 1 bite row: a parity row naming a function that does not exist is REFUSED, not passed (`command not found` satisfied the first probe written for this spec perfectly)
  - [x] T8.d — 8 AC5 positive controls at **exactly one** match — green before and after by design; the named mutation that reds each is a conversion that never iterates, and it is **run**, not reasoned
  - [x] T8.e — 4 `local_options` rows: caller off → off, caller on → on, restore on `sync_resolve_design_dir`'s ambiguity return, restore on `orch_find_member_spec`'s refusal return; the named mutation is a bare `setopt null_glob` without `local_options`
  - non-review libs are reached with `in_shell_with`; under the plain harness they would compare two identical "command not found" messages and pass
  done: $ test "$(grep -c '^@test' tests/hooks/lib-shell-parity-globs.bats)" -eq 23 && grep -qF 'load helpers/shell-parity' tests/hooks/lib-shell-parity-globs.bats && test "$(grep -c 'SURVIVED' tests/hooks/lib-shell-parity-globs.bats)" -ge 8 && grep -qF '@test "a parity row naming a function that does not exist is REFUSED, not passed"' tests/hooks/lib-shell-parity-globs.bats && grep -qF '@test "the harness detects a genuine bash/zsh difference"' tests/hooks/lib-shell-parity-globs.bats && grep -qF 'local_options' tests/hooks/lib-shell-parity-globs.bats

- [x] T9 — RED: the unguarded-glob static guard, fixture-first (AC3)
  - [x] T9.a — 6 **forbidden** fixtures, one per syntactic variant the eight sites exhibit: bare `/*`, suffix `/*.md`, trailing-slash `/*/`, infix `"$id"-*/`, bracket class, and **two glob operands in one `for`**. A guard mutation-tested on `for x in "$dir"/*` alone matches four of eight and passes the rest.
  - [x] T9.b — 9 **permitted** fixtures: the same six guarded, a comment carrying the shape, prose describing the hazard, a `find`-fed here-doc
  - [x] T9.c — 9 rows, including the live `commands/`+`hooks/` scan (red on all eight sites), a bite row over a copy with `pm_next_id`'s guard removed, the three live comment sites keyed **by content, never by line number**, and the same-function placement requirement
  done: $ test "$(grep -c '^@test' tests/hooks/glob-guard.bats)" -eq 9 && test "$(ls tests/hooks/fixtures/glob-guard/forbidden | wc -l)" -eq 6 && test "$(ls tests/hooks/fixtures/glob-guard/permitted | wc -l)" -eq 9 && grep -qF '@test "the glob guard FLAGS every unguarded glob-loop variant"' tests/hooks/glob-guard.bats && grep -qF '@test "the glob guard does not fire on the three live comment sites, keyed by content not line"' tests/hooks/glob-guard.bats && grep -qF '@test "the guard requires the setopt in the SAME function as the loop"' tests/hooks/glob-guard.bats

- [x] T10 — GREEN: make all eight glob loops null-safe in place (AC3) **[300s]**
  - [x] T10.a — `sync_resolve_design_dir` (`commands/sync.lib.sh`)
  - [x] T10.b — `ws_detect_members` (`commands/init.lib.sh`)
  - [x] T10.c — `pm_next_id` (`commands/pm/new.lib.sh`)
  - [x] T10.d — `arch_next_id` (`commands/arch/new.lib.sh`)
  - [x] T10.e — `orch_find_member_spec` (`commands/arch/orchestrate.lib.sh`)
  - [x] T10.f — `review_hash_compare_outputs` (`commands/spec/review.lib.sh`)
  - [x] T10.g — `consolidate_existing_domains` **and** `consolidate_backfill_candidates` (`commands/spec/consolidate.lib.sh`) — two functions, one file
  - ⚠ **predicate NARROWED, third case — see `plan.md` §5 and the note above.** The written form asked for 32 of 32 green, which **can never pass at T10**: T8 measured that `orch_find_member_spec` and `sync_resolve_design_dir` both read `${matches[0]}` on the exactly-one-match path and zsh arrays are 1-INDEXED, so their two AC5 controls stay red until **T12** regardless of anything T10 does. The predicate now pins 30 ok and exactly 2 not ok **and names them**, so it still bites on any other row going red. The capture also pipes through `grep -E '^(ok|not ok)'` rather than taking `bats`' own status: a RED step's `bats` exits non-zero, and a bare `o=$(bats …)` carries that status into the `&&` chain and fails the predicate before a single count is read. The pipe makes the status `grep`'s — zero when there is TAP output to count, non-zero when `bats` produced none at all, which is the bite a `|| true` would have thrown away.
  - the `setopt` precedes the loop in the **same** function; every existing `[ -e/-d/-f ]` guard STAYS (dead on the unmatched path, live against the TOCTOU window); `find` conversion is explicitly rejected for these sites
  done: $ test "$(grep -c 'setopt local_options null_glob' commands/sync.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/init.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/pm/new.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/arch/new.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/arch/orchestrate.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/spec/review.lib.sh)" -ge 1 && test "$(grep -c 'setopt local_options null_glob' commands/spec/consolidate.lib.sh)" -eq 2 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/glob-guard.bats tests/hooks/lib-shell-parity-globs.bats 2>&1 | grep -E '^(ok|not ok)') && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 30 && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 2 && test "$(printf '%s\n' "$o" | grep -cE '^not ok [0-9]+ AC5 control: (orch_find_member_spec|sync_resolve_design_dir) at exactly one match$')" -eq 2

- [ ] T11 — RED: the `${matches[0]}` defect lives on the SUCCESS path (AC3a) **[300s]**
  - 4 rows appended to `tests/hooks/lib-shell-parity-globs.bats`, each run under **bash, zsh, and zsh with `set -u`**, asserting exact stdout, stderr separately, the status from within the calling shell, and a post-call marker. Red: `matches[0]: parameter not set` with no marker under `zsh -u`, silently **empty at rc 0** under plain zsh — which for `orch_find_member_spec` reads as "no member spec back-references this design" and makes the conductor double-allocate.
  - the **multi-match** rows exist so the index fix cannot quietly become a first-match pick; the empty case is not retested here, T8 already owns it
  done: $ test "$(grep -c '^@test' tests/hooks/lib-shell-parity-globs.bats)" -eq 27 && grep -qF '@test "orch_find_member_spec prints the slug for a SINGLE match in all three shells"' tests/hooks/lib-shell-parity-globs.bats && grep -qF '@test "orch_find_member_spec still raises the ambiguity error for TWO matches in all three shells"' tests/hooks/lib-shell-parity-globs.bats && grep -qF '@test "sync_resolve_design_dir prints the dir for a SINGLE match in all three shells"' tests/hooks/lib-shell-parity-globs.bats && test "$(grep -c 'zsh -u\|set -u' tests/hooks/lib-shell-parity-globs.bats)" -ge 4

- [ ] T12 — GREEN: fix both index sites in the same pass (AC3a) **[300s]**
  - [ ] T12.a — `commands/arch/orchestrate.lib.sh`'s `1)` arm becomes `printf '%s\n' "${matches[@]}"`
  - [ ] T12.b — `commands/sync.lib.sh`'s single-match arm, the same form
  - `${matches[1]}` is NOT the fix — bash and zsh disagree on what index 1 means. The `≥2` ambiguity arm is untouched.
  done: $ test "$(grep -c 'matches\[0\]' commands/sync.lib.sh)" -eq 0 && test "$(grep -c 'matches\[0\]' commands/arch/orchestrate.lib.sh)" -eq 0 && test "$(grep -c 'matches\[1\]' commands/sync.lib.sh)" -eq 0 && test "$(grep -c 'matches\[1\]' commands/arch/orchestrate.lib.sh)" -eq 0 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/lib-shell-parity-globs.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 27

- [ ] T13 — RED: the allocators allocate a COLLIDING id on an unreadable tree (AC3)
  - [ ] T13.a — `tests/hooks/pm-new-preflight.bats` 4 → 12: modes `000`, `0400`, `0600`, `0100` + the named-diagnostic row are RED (`0001` at rc 0 today, no diagnostic); `0700`, absent and empty are **controls**, green before and after — "fail before the fix" applies to the denial rows only
  - [ ] T13.b — `tests/hooks/arch-new-preflight.bats` 3 → 11, mirrored
  - [ ] T13.c — every chmod row **skips under uid 0** with the reason "chmod does not restrict root", and re-reads the mode after the chmod so a neutered fixture fails loudly rather than vacuously
  done: $ test "$(grep -c '^@test' tests/hooks/pm-new-preflight.bats)" -eq 12 && test "$(grep -c '^@test' tests/hooks/arch-new-preflight.bats)" -eq 11 && grep -qF 'chmod does not restrict root' tests/hooks/pm-new-preflight.bats && grep -qF 'chmod does not restrict root' tests/hooks/arch-new-preflight.bats && test "$(grep -c '0400' tests/hooks/pm-new-preflight.bats)" -ge 1 && test "$(grep -c '0100' tests/hooks/pm-new-preflight.bats)" -ge 1 && test "$(grep -c '0600' tests/hooks/pm-new-preflight.bats)" -ge 1 && test "$(grep -c '0100' tests/hooks/arch-new-preflight.bats)" -ge 1

- [ ] T14 — GREEN: `[ -r ] && [ -x ]`, fail closed, named error (AC3)
  - [ ] T14.a — `pm_next_id`: present-but-unscannable tree ⇒ distinctly named stderr error + non-zero return, never `0001`, never silence
  - [ ] T14.b — `arch_next_id`: the same
  - [ ] T14.c — absent and empty keep their documented `0001`
  - [ ] T14.d — **mutation proof 1:** the `0400` row reds against an `-r`-only implementation, and no other row is accepted as evidence for it
  - [ ] T14.e — **mutation proof 2:** the `0100` row reds against an `-x`-only implementation — the only row that sees it, since `000`/`0400`/`0600`/`0700` all agree with an `-x`-only check
  done: $ grep -q 'cannot scan' commands/pm/new.lib.sh && grep -q 'cannot scan' commands/arch/new.lib.sh && test "$(grep -cE '\-r "\$tree" \] && \[ -x "\$tree"' commands/pm/new.lib.sh)" -ge 1 && test "$(grep -cE '\-r "\$tree" \] && \[ -x "\$tree"' commands/arch/new.lib.sh)" -ge 1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/pm-new-preflight.bats tests/hooks/arch-new-preflight.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 23

- [ ] T15 — RED: an unreadable archive HIDES a ≥2 ambiguity (AC3)
  - 11 rows in `tests/hooks/arch-orchestrate.bats` (51 → 62). Measured red: with an `informed-by: [design/0003]` fixture in **both** trees and the archive unreadable, the function returns `0001-a` at **rc 0** and the conductor adopts the member spec it exists to reject.
  - the two operands are **independent** — a single row lets an implementation check one and claim both
  - the absent-archive rows are **conditioned on the active tree**: no match ⇒ empty at exit 0; one match ⇒ **the slug**, never empty. An absent archive is a routine host-repo layout and neither row may become an error.
  - same uid-0 skip rule
  done: $ test "$(grep -c '^@test' tests/hooks/arch-orchestrate.bats)" -eq 62 && grep -qF '@test "orch_find_member_spec REFUSES when specs/.archive is unreadable and a back-reference exists in BOTH trees"' tests/hooks/arch-orchestrate.bats && grep -qF '@test "orch_find_member_spec REFUSES when the ACTIVE specs tree is unreadable"' tests/hooks/arch-orchestrate.bats && grep -qF '@test "an ABSENT archive with ONE active match returns the SLUG, never empty"' tests/hooks/arch-orchestrate.bats && grep -qF '@test "the refusal is a distinctly named SCAN error, never the ambiguity message"' tests/hooks/arch-orchestrate.bats && grep -qF 'chmod does not restrict root' tests/hooks/arch-orchestrate.bats

- [ ] T16 — GREEN: per-operand readability in `orch_find_member_spec` (AC3)
  - [ ] T16.a — each of the two parents checked independently before the loop: absent ⇒ skip (normal for the archive), present-but-unscannable ⇒ named scan error + non-zero
  - [ ] T16.b — the `0`/`1`/`≥2` arms untouched: no precedence rule is introduced, because precedence would silently convert a detected ambiguity into a pick
  done: $ grep -q 'cannot scan spec tree' commands/arch/orchestrate.lib.sh && test "$(grep -cE '\-r "\$p" \] && \[ -x "\$p"' commands/arch/orchestrate.lib.sh)" -ge 1 && test "$(grep -ci 'ambiguous' commands/arch/orchestrate.lib.sh)" -ge 1 && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/arch-orchestrate.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 62

- [ ] T17 — FLOOR: `review_hash_compare_outputs`'s three controls, no production change (AC3)
  - [ ] T17.a — round dir **absent** ⇒ `return 2` + the named error: a regression floor for the guard that makes a false quorum detectable, which revision 4 came within one table cell of disabling
  - [ ] T17.b — round dir **empty** ⇒ rc 0 with clean stdout **and** clean stderr, measured not assumed
  - [ ] T17.c — round dir **unreadable** ⇒ rc 0, pinned as a **KNOWN DEFECT (0057)**, asserting today's wrong behaviour so that the fix reds the row loudly; **skips under uid 0** with a named reason, since under root a mode-`000` dir is still enumerable and the row would pass for the wrong reason and fail to go red when 0057 lands
  done: $ test "$(grep -c '^@test' tests/hooks/spec-review-round-runbook.bats)" -eq 91 && grep -qF '@test "review_hash_compare_outputs returns 2 with its named error for an ABSENT round dir"' tests/hooks/spec-review-round-runbook.bats && grep -qF '@test "review_hash_compare_outputs over an EMPTY round dir exits 0 with clean stdout AND clean stderr"' tests/hooks/spec-review-round-runbook.bats && grep -qF 'KNOWN DEFECT' tests/hooks/spec-review-round-runbook.bats && grep -qF 'chmod does not restrict root' tests/hooks/spec-review-round-runbook.bats && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/spec-review-round-runbook.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0

- [ ] T18 — RED: the sweep's twelve fixtures (AC6)
  - [ ] T18.a — one row per AC6 fixture, `sweep fixture 01` … `sweep fixture 12`; **8 red** (2, 4, 5, 6, 7, 10, 11, 12), 4 controls (1, 3, 8, 9). Row 4 is red because `make_gnu_tool` is an **unanchored substring**, so `make_gnu_toolx` inherits the exemption; row 5 is the only fixture where the two clauses meet; rows 1 and 11 carry the same builder and the same `tac` argument and differ only in whether the builder heads a simple command.
  - [ ] T18.b — the twelve fixtures are **planted files** under `tests/hooks/fixtures/sweep/`, not heredocs in the scanning test file — AC6 requires "a file carrying no exemptions of its own", and a heredoc would also make T19's predicate unsatisfiable (`plan.md` §5)
  - [ ] T18.c — `SWEEP_FIXTURE_COUNT=12` declared once, with AC6 named as its source, plus the row asserting the implemented fixture rows equal it
  - [ ] T18.d — the real-tree stay-green row, the enumerated-commented-builder-set row, and the row recording that removing `for t in ` flags nothing in today's tree
  done: $ test "$(grep -c '^@test' tests/hooks/tests-portability-sweep.bats)" -eq 20 && grep -qF 'SWEEP_FIXTURE_COUNT=12' tests/hooks/tests-portability-sweep.bats && test "$(ls tests/hooks/fixtures/sweep | wc -l)" -eq 12 && grep -qF '@test "sweep fixture 05 — a builder DEFINITION with a GNU body is CAUGHT"' tests/hooks/tests-portability-sweep.bats && grep -qF '@test "sweep fixture 11 — a token-bearing command substitution is CAUGHT"' tests/hooks/tests-portability-sweep.bats && grep -qF '@test "sweep fixture 12 — a run-wrapped builder followed by a GNU execution is CAUGHT"' tests/hooks/tests-portability-sweep.bats && grep -qF '@test "the implemented sweep fixtures match AC6'"'"'s stated count"' tests/hooks/tests-portability-sweep.bats

- [ ] T19 — GREEN: narrow the `() {` clause, anchor the builders, delete `for t in ` (AC6)
  - [ ] T19.a — the `\(\)[[:space:]]*\{` clause narrowed to lines where the **GNU token is the function being named**, so `f() { grep -P "x"; }` is no longer swallowed
  - [ ] T19.b — the builder names re-anchored to **command position**, exempting the whole **simple command** headed by the builder (builder word + its argument words) — in every real exempt line the GNU token is an **argument**, never the command word
  - [ ] T19.c — the exempt span terminates at the next separator, an opening `{`, or end of line; `$(` and a backtick are **NOT** separators; leading `NAME=value` words are skipped; `run` is transparent; `builder()` is a definition and gets no exemption
  - [ ] T19.d — the `for t in ` alternative **removed outright** (safe by measurement, recorded in `plan.md` §3)
  - ⚠ the predicate greps the **alternation form** `|for t in `, never the bare string: fixture 6 plants `for t in a b; do grep -P x "$t"; done` by construction, so a bare-string predicate could never pass (`plan.md` §5). Measured: `|for t in ` occurs exactly once in the tree today.
  done: $ test "$(grep -c '|for t in ' tests/hooks/tests-portability-sweep.bats)" -eq 0 && grep -q 'command position' tests/hooks/tests-portability-sweep.bats && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/tests-portability-sweep.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 20

- [ ] T20 — RED: the written convention still prescribes the rejected idiom (AC6b)
  - 3 rows in `tests/hooks/review-dispatch-docs.bats` (29 → 32), the only file that already wires the live `.speccraft/conventions.md`. Red because its `## Bash` section at `:675` still reads *"Enumerate with `find` fed through a here-doc … with `LC_ALL=C sort`"*.
  done: $ test "$(grep -c '^@test' tests/hooks/review-dispatch-docs.bats)" -eq 32 && grep -qF '@test "conventions.md prescribes null_glob as the DEFAULT for the unmatched-glob hazard"' tests/hooks/review-dispatch-docs.bats && grep -qF '@test "conventions.md states WHY the default changed"' tests/hooks/review-dispatch-docs.bats && grep -qF '@test "conventions.md still describes the two find-converted sites correctly"' tests/hooks/review-dispatch-docs.bats

- [ ] T21 — GREEN: amend `.speccraft/conventions.md` inside this spec (AC6b)
  - [ ] T21.a — `null_glob` becomes the default for the unmatched-glob hazard, with the measured reason: it preserves symlink following, order and dotfile exclusion **by construction**, where the `find` conversion re-establishes each by hand
  - [ ] T21.b — the `find` idiom kept as the documented alternative for enumeration that is not a glob, or a traversal needing an order the glob does not give
  - [ ] T21.c — the two sites spec 0055 already converted are **not** re-converted, and the amended text still describes them correctly, so the amendment cannot orphan the code it was written for
  - ⚠ do not touch `## External-tool boundaries` — three existing rows read it through an awk range at `:259`, `:276`, `:287`; anchor the edit on surrounding prose, never on a heading line alone
  done: $ grep -q 'setopt local_options null_glob' .speccraft/conventions.md && grep -q 'review_subagent_active_list' .speccraft/conventions.md && grep -q 'External-tool boundaries' .speccraft/conventions.md && o=$(PATH="$PWD/bin:$PATH" bats tests/hooks/review-dispatch-docs.bats 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 32

- [ ] T22 — Close gate: the floor, both oracles, Go, drift (AC7) **[600s]**
  - [ ] T22.a — the suite is green at exactly **1341**, cross-checked two ways, never with `find`
  - [ ] T22.b — `go test -C tools -count=1 ./...` green on every package
  - [ ] T22.c — `speccraft-drift scan-all` clean, and no tracked change under `bin/` or `tools/bin/`
  - [ ] T22.d — the floor and its derivation `1223 + 12 + 106 = 1341` recorded in `plan.md`, with AC6 named as the source of the `12`
  - [ ] T22.e — `tasks-verify` structural (no `--run` inside any predicate)
  - ⚠ the predicate does **not** read `changelog.md`: `/speccraft:spec:close` runs this gate at step 2 and writes the changelog at step 4, so the file does not exist yet (`plan.md` §5). Recording the derivation there is a close-time obligation no predicate can check.
  done: $ o=$(PATH="$PWD/bin:$PATH" bats tests/hooks 2>&1) && test "$(printf '%s\n' "$o" | grep -cE '^not ok')" -eq 0 && test "$(printf '%s\n' "$o" | grep -cE '^ok ')" -eq 1341 && test "$(cat tests/hooks/*.bats | grep -c '^@test')" -eq 1341 && go test -C tools -count=1 ./... >/dev/null 2>&1 && grep -qF '1223 + 12 + 106 = 1341' specs/0056-portability-lint/plan.md && test -z "$(git status --porcelain bin tools/bin)"
