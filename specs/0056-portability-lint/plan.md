---
spec: "0056"
status: planned
strategy: tdd
---

# Plan — 0056 A portability lint: actionlint, a prospective runner-pin policy, the zsh unmatched-glob class, and a sweep blind to its own subject

Spec status at planning time: **`reviewed`**, revision 9. Round 8 was the first
of eight rounds with **both** reviewers approving (codex + claude-p, two
vendors, `single_vendor_approval: false`), and all four of its comments are
fixed in revision 9 — AC3's `0100` discriminating mode, AC6's `$(`
carve-out, AC6 row 12, and AC7's back-link to AC6's count. Nothing from the
round is carried into implementation as debt.

## 0. Measured baseline — re-derive from here, not from the spec's prose

| quantity | value | oracle |
|---|---|---|
| `@test` rows the suite runs | **1223** | `bats --count tests/hooks` |
| second oracle, agrees | **1223** | `cat tests/hooks/*.bats \| grep -c '^@test'` |
| suite result | 1223 `ok`, 0 `not ok`, 2 `# skip` | the 2 skips are 0055's credit-gated live smoke |
| `.github/workflows/` contents | `ci.yml`, `release.yml` **only** | AC6a's `lint.yml` is genuinely new |
| `ci.yml` jobs | `unit-linux`, `unit-macos`, `hooks`, `hooks-macos`, `auto-tag` | none to be touched |
| version-pinned `runs-on` values in the tree | **0** of 9 | AC1a is a regression floor, not a discovery |
| glob for-loops under `commands/`+`hooks/` | **8 code sites + 3 comment sites** (11 total) | `grep -rnE 'for [A-Za-z_]+ in [^;]*\*' commands/ hooks/` |
| comment sites the guard must NOT flag | `review-codex.lib.sh:1012`, `review-round.lib.sh:363`, `review-round.lib.sh:1167` | keyed by content, never by line |
| `gopkg.in/yaml.v3` in `tools/go.mod` | **absent**; no vendor dir | AC1b's honest fetch accounting |
| `yaml.v3@v3.0.1` reachable from this host | **yes, measured** (`proxy.golang.org`, 200 OK, now in the local module cache) | de-risks T2 |
| `claude --version` | **2.1.322 (Claude Code)** | the version AC2 pins |
| `claude plugin validate .` today | exit **0**, output ends `✔ Validation passed with warnings`, 2 warnings (marketplace description, missing icon), **0** hook-quoting warnings | AC2's success sentinel is `Validation passed` |
| `claude plugin validate <empty dir>` | exit **1**, `✘ Validation failed` | AC2's wrong-target control |
| `actionlint` on this host | **absent** | drives §1 decision 4 |
| uid here | non-root (`vscode`, uid 1000) | AC3's chmod rows are observable; under uid 0 they skip |

**⚠ Never count rows with `find`** — it picks up
`tests/hooks/fixtures/spec-review-payload/forbidden/fb07-skip-after-source.bats`
(2 rows), a deliberately excluded fixture, and yields 1225.

**⚠ `tests/hooks/spec-review-payload.bats` is row-count-pinned** by
`spec-review-payload-floor.bats` (exactly 120 names, zero differing from
`19317e5`). **No row in this spec goes there.** None of the chosen homes below
carries such a pin.

**⚠ `speccraft-state detect-stack` returns `{"language":"unknown","test_patterns":[]}`
in this repo** — a known deferred defect (its own owed spec). The test command
used throughout is therefore named literally:
`PATH="$PWD/bin:$PATH" bats tests/hooks` for shell, `go test -C tools ./...`
for Go. Test-file placement follows the shipped layout: `tests/hooks/*.bats`
siblings for shell, `_test.go` colocated in the cmd package for Go.

## 1. Structural decisions (things the spec leaves to planning)

1. **The YAML parser is a `speccraft-state` SUBCOMMAND, not a fourth binary.**
   AC1b names "Go, in this repo's existing `tools/` module, as a subcommand
   alongside `speccraft-state`/`-guard`/`-drift`". A fourth binary would touch
   `release.yml`, `install-binaries.sh` and the cross-binary `--version` parity
   rows — and *"any change to the release pipeline"* is **out of scope**. A new
   subcommand also rides the compile-stable `run()` seam, so every RED is a
   runtime `unknown subcommand` rather than a build failure
   (`conventions.md` §"Place fault-injectable logic in the cmd package"), which
   is what keeps the override budget at 0. **`speccraft-state lint-workflows`.**
2. **Its machine-readable surface is `--report`, line-oriented, not JSON.**
   `key<TAB>value` per fact (`push_branches`, `pr_branches`, `paths_ignore`,
   `runs_on_form`, `runs_on_label`, `job`), so AC6a's rows stay `grep`-able and
   no `jq` dependency enters the shell suite. Default (no `--report`) is the
   policy check: non-zero with named diagnostics.
3. **No retired-label list ships.** AC1a permits one as a secondary floor and
   requires it to confess that it detects no retirement. Declined: a list that
   only learns of a retirement after the outage is the mechanism AC1a withdrew,
   and keeping it would add a data literal whose only honest comment says it
   does nothing. Instead a row asserts the **prospective** check's header states
   its own limit, so the honesty obligation survives without the list.
4. **The real `actionlint` / `claude` invocations live in `lint.yml` via
   `scripts/lint-ci.sh`; the bats rows pin that script's ORACLES against PATH
   stubs.** `actionlint` is absent from this host and from both bats CI jobs;
   requiring it in a bats row would red the suite on every dev machine and on
   `hooks-macos`, and gating it behind a `skip` is the inert class. This mirrors
   `no-gnu-userland.bats:222` ("the live no-GNU assertion is a ci.yml step, not
   a bats test") and AC2's own ruling that *the environment is the assertion*.
   So: the script's "did I see the runner-label diagnostic / the success
   sentinel / the right target" logic is fully covered hermetically, and the
   pinned tools run for real only where they are provisioned.
   `scripts/*.sh` are not guard-gated (`conventions.md:574`), so this costs no
   overrides.
5. **The parity harness is EXTRACTED, not duplicated.** AC4 says reuse the
   self-tested harness. `require_zsh`/`in_shell`/`in_shell_with`/`parity`/
   `parity_lib` move to `tests/hooks/helpers/shell-parity.bash`;
   `spec-review-shell-parity.bats` (34 rows) `load`s it and must stay green at
   34, which is the extraction's whole oracle. The new rows live in
   `tests/hooks/lib-shell-parity-globs.bats`, which loads the same file and
   carries **its own two self-check rows** — without them the new file could
   pass vacuously, which is the defect the 0054 convention exists to prevent.
6. **AC6b's three conventions rows go in `tests/hooks/review-dispatch-docs.bats`.**
   It is the only file that already wires the **live** `.speccraft/conventions.md`
   (`CONV` at :24). Measured: its existing three conventions rows read only the
   `## External-tool boundaries` section via an awk range (`:259`, `:276`,
   `:287`), and the glob idiom sits in `## Bash` (`:675`) — so the amendment
   cannot red them. No other test reads the live file; the payload tests all
   build fixture copies under `$TEST_DIR`.
7. **AC7's "a row asserts the two agree" is pinned against the SUITE, not the
   spec file.** `tests-portability-sweep.bats` declares `SWEEP_FIXTURE_COUNT=12`
   once, with a comment naming AC6 as the source, and a row asserts the number
   of implemented `sweep fixture NN` rows equals it. Pinning against
   `specs/0056-portability-lint/spec.md` was rejected: that path moves to
   `specs/.archive/` at consolidation, so the row would break on a correct close.
8. **The index fix is `printf '%s\n' "${matches[@]}"` inside the existing `1)`
   arm.** `${matches[1]}` is explicitly not the fix (AC3a). The arm already
   guarantees exactly one element, so expanding the whole array is the form both
   shells agree on, needs no slice arithmetic, and keeps the `≥2` arm's
   ambiguity error untouched.
9. **AC6's twelve sweep fixtures are PLANTED FILES under
   `tests/hooks/fixtures/sweep/`, not heredocs inside the bats file.** AC6
   requires "a planted one-liner in a file carrying no exemptions of its own",
   which a heredoc in the scanning test file cannot satisfy. This also keeps
   T19's "the retired clause is gone" predicate satisfiable — see §5.

## 2. The scan-error contract, PER SITE (AC3 requires this table here)

What each of the eight functions does for an **absent**, an **empty** and an
**unreadable** parent after this spec. Every "measured" cell is reproduced from
the spec's own measurement, not inferred.

| function (file) | absent parent | empty parent | unreadable parent | changed here? |
|---|---|---|---|---|
| `pm_next_id` (`commands/pm/new.lib.sh`) | `0001`, rc 0 | `0001`, rc 0 | **refuse**: named scan error, rc≠0, allocates nothing | ✅ null_glob **+ `-r && -x`** |
| `arch_next_id` (`commands/arch/new.lib.sh`) | `0001`, rc 0 | `0001`, rc 0 | **refuse**, same shape | ✅ null_glob **+ `-r && -x`** |
| `orch_find_member_spec` — `specs/` operand | n/a (active tree absent ⇒ no match) | empty, rc 0 | **refuse**: named scan error, never the ambiguity message, never `0001-a` | ✅ null_glob **+ `-r && -x` per operand** |
| `orch_find_member_spec` — `specs/.archive/` operand | **normal**: empty + rc 0 when no active match; **the slug** + rc 0 when the active tree has one | empty, rc 0 | **refuse**, independently of the active operand | ✅ null_glob **+ `-r && -x` per operand** |
| `sync_resolve_design_dir` (`commands/sync.lib.sh`) | "no design dir" error | same error | errors but **misattributes the cause** | null_glob + index fix only — readability **deferred to 0057** |
| `ws_detect_members` (`commands/init.lib.sh`) | empty list | empty list | rc 0, silently empty | null_glob only — **0057** |
| `consolidate_existing_domains` (`commands/spec/consolidate.lib.sh`) | empty set | empty set | rc 0, silently empty | null_glob only — **0057** |
| `consolidate_backfill_candidates` (`commands/spec/consolidate.lib.sh`) | empty set | empty set | rc 0, silently empty | null_glob only — **0057** |
| `review_hash_compare_outputs` (`commands/spec/review.lib.sh`) | **`return 2` + named error — PRESERVED** | rc 0, clean stdout **and** clean stderr | rc 0 **vacuous guard pass — pinned as a KNOWN DEFECT**, xfail-style | null_glob only — **0057** |

Two consequences carried verbatim into the code:

- **Every existing `[ -e/-d/-f ]` guard STAYS.** Under `null_glob` it is dead on
  the unmatched path and still live against the TOCTOU window. Their filtering
  is **not uniform**: `-f` rejects a directory named `*.out`, `-d` rejects a file
  named `NNNN-x`, and **`-e` filters nothing beyond existence** — so
  `consolidate_existing_domains` still accepts a *directory* named `x.md`. That
  is stated, not fixed.
- **The permission check is `[ -r "$p" ] && [ -x "$p" ]`, never one bit.**
  Measured on the allocator's real pattern `"$tree"/[0-9][0-9][0-9][0-9]-*`
  with one child: at `0400`/`0600` the glob **expands one name** and `[ -d ]`
  fails on it; at `0100`/`0300` **no name expands at all** and a stat of a
  *known* path there succeeds. The visible `0` is the same and the mechanism is
  opposite — so an **enumeration-only** probe sees a name at `0400` and
  concludes the tree is fine. `0300` is measured and deliberately not a fixture.

## 3. Measurements AC6 requires recorded HERE, beside the change

- **The env-prefix and `run` exemptions are load-bearing for ZERO lines in
  today's tree.** Re-measured: **zero** `run make_{gnu_tool,bsd_path,versioned_tool,digest_tool}`
  lines and **zero** `VAR=x make_*` lines in `tests/hooks/*.bats`.
  `no-gnu-userland.bats:200` is a **command-substitution** instance inside an
  assignment, and its `run` wraps `bash`, not a builder. Both carve-outs are
  **forward-looking rules for forms the suite may adopt** — recorded so a later
  reader does not remove them as dead and be right by the evidence in front of
  them.
- **Where the builder exemption IS load-bearing:** exactly two command-position
  calls that really carry GNU tokens — `no-gnu-userland.bats:176`
  (`make_gnu_tool "$FIX/extra" tac`) and `spec-review-payload.bats:505`
  (`make_digest_tool "$TEST_DIR/gnu" sha256sum "$GNU_HEX"`). In **both** the GNU
  token is an **argument**, never the command word, which is why the exempt span
  is the whole simple command and not the builder word alone.
- **Deleting the `for t in ` alternative is safe BY MEASUREMENT, not argument.**
  Over the whole of `tests/hooks`, **no `for … in` line carries a form
  `gnu_form_pattern` matches** (`no-gnu-userland.bats:36` is
  `for t in sed stat date readlink base64 grep awk; do` — bare tool *names*; no
  bare `tac` appears in any for-list). The clause therefore exempts nothing the
  sweep would otherwise flag. This is a fact about **today's** tree that a
  future for-list could invalidate.
- **The exempt span has two terminators** — the next separator (`;`, `&&`,
  `||`, `|`, a **grouping** `(`, `do`/`then`/`else`) **or an opening `{`** or
  end of line, whichever comes first. A `(` immediately preceded by `$` opens a
  command substitution and is **not** a separator; nor is a backtick. A builder
  name immediately followed by `()` is a **definition**, not an invocation, and
  gets no exemption at all. Leading `NAME=value` words are skipped and `run` is
  transparent.

## 4. Test-first sequence

Each step names its file, its rows, and why the RED is red. Full per-task
`done:` predicates are in `tasks.md`.

### Step 1 — the runner-pin policy check, from the CLI down (RED) — AC1a, AC1b
- Add `tests/hooks/workflow-runner-policy.bats` — **11 rows**, covering: an
  unjustified pin flagged; a pin justified on the line immediately above
  accepted; a trailing-comment justification accepted; a justification two lines
  above rejected; the scalar, sequence and `group`/`labels` mapping forms each
  read and reported; a statically enumerated `matrix.os` resolved; **fail-closed**
  on an unrecognised `runs-on` form; the real `.github/workflows` tree passing
  with zero pins; and the check's header stating it detects **no** retirement.
- Tests fail: `speccraft-state lint-workflows` is an unknown subcommand, so
  every row gets the `run()` seam's usage error instead of a diagnostic. The
  real-tree row fails the same way — it is a floor, and a floor that cannot run
  is not green.

### Step 2 — `speccraft-state lint-workflows` (GREEN) — AC1a, AC1b
- Implement `tools/cmd/speccraft-state/lint_workflows_cmd.go` + one arm in
  `main.go`'s `run()` switch, and `lint_workflows_cmd_test.go` (table-driven,
  per `conventions.md` for >2 cases).
- `tools/go.mod` + `go.sum` declare `gopkg.in/yaml.v3 v3.0.1` (pinned; verified
  reachable and now in the local module cache).
- Minimal behaviour: parse each workflow with `yaml.Node`; discriminate
  scalar / sequence / mapping (`group`, `labels`); resolve `${{ matrix.<k> }}`
  against a statically enumerated `strategy.matrix`; **error** on anything else.
  A label is "version-pinned" when it is not `*-latest` and carries a version
  token; a pin is justified only by a `#` comment on the immediately preceding
  line or trailing the `runs-on:` line. `--report` emits the line-oriented facts.
- All step-1 tests pass; Go tests pass.

### Step 3 — the lint script's oracles, against stubs (RED) — AC1, AC2
- Add `tests/hooks/lint-ci-script.bats` — **13 rows**: 6 for AC1 (the
  runner-label diagnostic required **specifically** on the invalid fixture and
  **absent** on the valid control; an unrelated lint error does not satisfy it;
  a missing `actionlint` fails rather than skips; any finding against the
  shipped workflows fails; the tool resolved by pinned path, not ambient PATH)
  and 7 for AC2 (the success sentinel for the **requested root**; a **silent**
  validator exiting 0 with no sentinel fails; a validator naming a **different
  target** fails; an **absent** CLI and a **crashing** CLI each fail separately
  from warning classification; a hook-quoting warning fails; and the script
  never branches on `claude plugin validate`'s exit status alone).
- Tests fail: `scripts/lint-ci.sh` does not exist. Each row installs a stub
  `actionlint` / `claude` on a scoped PATH, so no network and no real tool is
  needed; the stubs make AC2's three controls — **silent success**, **wrong
  target**, **invocation failure** — each individually observable.

### Step 4 — `scripts/lint-ci.sh` (GREEN) — AC1, AC2
- Implement the script: the pinned `actionlint` over `.github/workflows/`; the
  two generated label fixtures with the runner-label diagnostic required on one
  and forbidden on the other; `speccraft-state lint-workflows`; and
  `claude plugin validate .` gated on the `Validation passed` sentinel **and**
  the requested root appearing in the output, with a non-zero *invocation*
  failing on its own and any hook-quoting warning failing.
- All step-3 tests pass.

### Step 5 — `lint.yml`'s trigger surface, from parsed YAML (RED) — AC6a, AC2
- Add `tests/hooks/lint-workflow-file.bats` — **8 rows**: pushes to **every**
  branch; PRs targeting `main`; **no `paths-ignore` at any level**; a bite row
  proving the `paths-ignore` assertion fires on a mutated copy; a bite row
  proving the feature-branch assertion fires on a copy pinned to
  `branches: [main]`; no macOS runner and no secrets; cold provisioning
  (`setup-go` with `cache: false` and a clean tool PATH); and `ci.yml`'s
  triggers and credential-gated job boundaries **unchanged**.
- **SEVEN of the eight rows fail** (corrected during implementation — this step
  originally said "all red", which was one row too many):
  `.github/workflows/lint.yml` does not exist, so those rows have no input. The
  eighth, `ci.yml` unchanged, is a **CONTROL, green before and after by design**:
  its job is to catch T6 touching a file it has no business touching, so
  requiring it to fail first would mean breaking `ci.yml` in order to prove a
  test about not breaking it — the same "a positive control that must first
  fail is not a control" ruling AC3 makes about mode `0700`.
- Every row is guarded by a `require_lint_yml` helper, because
  `test "$(grep -c macos lint.yml)" -eq 0` is **GREEN on a file that does not
  exist**: `grep -c` prints `0` to stdout and reports its error separately, so
  the row asserts the absence of a property of an absent file. That is the same
  shape that left nine of `lint-ci-script.bats`'s rows green with no script.
- The two bite rows run against mutated **copies** under `$TEST_DIR`, so they
  prove the assertions fire rather than asserting a constant. The
  cold-provisioning row asserts the **mechanism** (`cache: false`, pinned tool
  paths, explicit `go mod download`), because the environment itself is the
  assertion and bats cannot create it (AC2).

### Step 6 — `.github/workflows/lint.yml` (GREEN) — AC6a
- `on: push:` (all branches) and `on: pull_request: branches: [main]`, **no
  `paths-ignore`**, one `ubuntu-latest` job, no `secrets.*`, `actions/setup-go`
  with `cache: false`, pinned `actionlint` and pinned `claude` fetches, then
  `scripts/lint-ci.sh`. `ci.yml` is not touched.
- All step-5 tests pass.

### Step 7 — extract the parity harness (REFACTOR) — AC4
- Move `require_zsh`, `in_shell`, `in_shell_with`, `parity`, `parity_lib` to
  `tests/hooks/helpers/shell-parity.bash`; `spec-review-shell-parity.bats`
  gains `load helpers/shell-parity` and keeps its `setup`.
- All 34 existing rows still pass — that is the extraction's only oracle.

### Step 8 — bash/zsh parity and the positive controls (RED) — AC3, AC4, AC5
- Add `tests/hooks/lib-shell-parity-globs.bats` — **23 rows**: 2 harness
  self-checks; **9 AC4 rows** (one empty-parent parity row per converted
  function, plus a bite row proving a parity row naming a nonexistent function
  is refused rather than passed); **8 AC5 positive controls** at exactly one
  match; and **4 AC3 `local_options` rows** (caller off stays off, caller on
  stays on, restore on `sync_resolve_design_dir`'s ambiguity return, restore on
  `orch_find_member_spec`'s refusal return). Every parity row captures stdout
  and stderr **separately**, records the status **from within the calling
  shell**, asserts a literal **post-call survival marker**, and asserts the
  function was **found and run**.
- Tests fail: the 8 empty-parent rows die under zsh with `no matches found:`
  and **no survival marker** — the marker is the only observable that separates
  that from an honest non-zero return. The 8 positive controls and the 4
  restore rows are **CONTROLS, green before and after by design** (like AC3's
  `0700`); each names the mutation that reds it — a conversion that never
  iterates for the controls, a bare `setopt null_glob` without
  `local_options` for the restore rows — and the mutation is run, not reasoned.
- Non-review libs are reached with `in_shell_with` (`review.lib.sh` chains only
  round + codex); a row calling an unchained helper under the plain harness
  would compare two identical "command not found" messages and pass.

### Step 9 — the unguarded-glob static guard (RED) — AC3
- Add `tests/hooks/glob-guard.bats` — **9 rows** — plus
  `tests/hooks/fixtures/glob-guard/{forbidden,permitted}/`: **6 forbidden**
  fixtures, one per syntactic variant the eight sites exhibit (bare `/*`,
  suffix `/*.md`, trailing-slash `/*/`, infix `"$id"-*/`, bracket class, **two
  glob operands in one `for`**) and **9 permitted** (the same six guarded, a
  comment carrying the shape, prose describing the hazard, a `find`-fed
  here-doc). Rows cover: every forbidden variant flagged; every guarded
  counterpart passing; a comment carrying the shape not firing; the three live
  comment sites not firing, keyed **by content, never by line**; a `find`-fed
  here-doc passing; the `setopt` required in the **same function** as the loop;
  the live `commands/`+`hooks/` surfaces clean; a bite row over a copy with
  `pm_next_id`'s guard removed; and the scan-root scope boundary.
- Tests fail: the live row flags all eight sites, and the permitted fixtures
  fail because no function carries a guard yet. A guard mutation-tested on
  `for x in "$dir"/*` alone matches four of eight — the six-variant fixture set
  is what makes that impossible.

### Step 10 — make all eight globs null-safe (GREEN) — AC3
- Open each of the eight functions with
  `[ -n "${ZSH_VERSION:-}" ] && setopt local_options null_glob`, **before** the
  loop, in the **same** function. Every existing `[ -e/-d/-f ]` guard stays.
  Files: `commands/sync.lib.sh`, `commands/init.lib.sh`,
  `commands/pm/new.lib.sh`, `commands/arch/new.lib.sh`,
  `commands/arch/orchestrate.lib.sh`, `commands/spec/review.lib.sh`,
  `commands/spec/consolidate.lib.sh` (**two** functions).
- Step-8 and step-9 rows pass (32 of them, together).

### Step 11 — the `${matches[0]}` index, on the SUCCESS path (RED) — AC3a
- Add to `tests/hooks/lib-shell-parity-globs.bats` — **4 rows**, each run under
  **bash, zsh, and zsh with `set -u`**, asserting exact stdout, stderr
  separately, the status from within the calling shell, and a post-call marker:
  the single-match and the still-ambiguous two-match case for each of
  `orch_find_member_spec` and `sync_resolve_design_dir`.
- Tests fail: under `zsh -u` both single-match rows die with
  `matches[0]: parameter not set` and no marker; under plain zsh they print
  **empty** at rc 0 — which for `orch_find_member_spec` means "no member spec
  back-references this design" and makes the conductor double-allocate. The
  **empty** case is not retested here; every step-8 row already covers it.

### Step 12 — fix both index sites (GREEN) — AC3a
- `commands/arch/orchestrate.lib.sh` and `commands/sync.lib.sh`: the `1)` arm
  becomes `printf '%s\n' "${matches[@]}"`. `${matches[1]}` is **not** the fix.
  The `≥2` arm is untouched, so the ambiguity error cannot quietly become a
  first-match pick.
- All step-11 tests pass; the file is green at 27.

### Step 13 — the allocators fail closed (RED) — AC3
- `tests/hooks/pm-new-preflight.bats` **+8** (4 → 12) and
  `tests/hooks/arch-new-preflight.bats` **+8** (3 → 11), mirrored: fail-closed
  at modes `000`, `0400`, `0600` and `0100`; the diagnostic distinctly named and
  allocating nothing; and three controls — `0700`, absent tree, empty tree.
- Tests fail: today all four denial modes print `0001` at rc 0 — a **colliding
  allocated id** — and no named diagnostic exists. `0700`, absent and empty are
  **controls, green before and after**: "fail before the fix" applies to the
  denial rows only, because a positive control that must first fail is not a
  control.
- **Every chmod row skips under uid 0 with the named reason "chmod does not
  restrict root"**, and the mode is re-read after the chmod so a neutered
  fixture fails loudly rather than vacuously.

### Step 14 — `[ -r ] && [ -x ]` in both allocators (GREEN) — AC3
- `commands/pm/new.lib.sh` and `commands/arch/new.lib.sh`: when the tree exists
  but is not both readable and searchable, emit a distinctly named error to
  stderr and return non-zero — never `0001`, never silence. Absent and empty
  keep their documented `0001`.
- **Two mutation proofs, each reddening its OWN row:** the `0400` row against an
  **`-r`-only** implementation, and the `0100` row against an **`-x`-only** one.
  All four of `000`/`0400`/`0600`/`0700` agree with an `-x`-only check, so
  `0100` is the only row that sees it.
- All step-13 tests pass (23 rows across the two files).

### Step 15 — `orch_find_member_spec`, per operand (RED) — AC3
- `tests/hooks/arch-orchestrate.bats` **+11** (51 → 62): refusal when the
  archive is unreadable with a back-reference in **both** trees, when the
  **active** tree is unreadable, and when **both** are; the refusal being a
  distinctly named **scan** error, never the ambiguity message; an **absent**
  archive returning empty at exit 0 with no active match and **the slug** with
  one; a genuine two-tree ambiguity still refused; modes `0400`, `0100` and
  `0600` on `specs/`; and `0700` as the positive control.
- Tests fail: measured, with an `informed-by: [design/0003]` fixture in **both**
  trees, an unreadable archive returns `0001-a` at **rc 0** — the ≥2 ambiguity
  silently hidden and the conductor adopts the member spec the function exists
  to reject. The two absent-archive rows are **conditioned on the active tree**
  and must never become errors: an absent archive is a routine host layout.
  Same uid-0 skip rule.

### Step 16 — the per-operand readability check (GREEN) — AC3
- `commands/arch/orchestrate.lib.sh`: before the loop, for each of the two
  parents independently — absent is skipped (normal for the archive), present
  but not `[ -r ] && [ -x ]` is a named scan error and a non-zero return.
  Precedence is **not** introduced: `0`/`1`/`≥2` arms are untouched, because a
  precedence rule would silently convert a detected ambiguity into a pick.
- All step-15 tests pass (62 rows).

### Step 17 — `review_hash_compare_outputs`'s three controls (FLOOR, no production change) — AC3
- `tests/hooks/spec-review-round-runbook.bats` **+3** (88 → 91): absent dir
  ⇒ `return 2` + named error; empty dir ⇒ rc 0 with clean stdout **and** clean
  stderr; unreadable dir ⇒ rc 0, pinned as a **KNOWN DEFECT (0057)**.
- No production change: two rows are regression floors for behaviour this spec
  **preserves** (the `return 2` is the guard that makes a false quorum
  detectable, and revision 4 came within one table cell of disabling it), and
  the third asserts today's **wrong** behaviour on purpose, so that when 0057
  fixes it the row fails loudly and must be updated. It **skips under uid 0**
  with a named reason — under root a mode-`000` round dir is still enumerable,
  so the row would pass for the wrong reason *and* would fail to go red when
  0057 lands, defeating the one mechanism that makes the deferral
  self-correcting.

### Step 18 — the twelve sweep fixtures (RED) — AC6
- `tests/hooks/tests-portability-sweep.bats` **+16** (4 → 20): the AC6 table as
  **one row per fixture**, `sweep fixture 01` … `sweep fixture 12`, plus
  the count-agreement row, the real-tree stay-green row, the
  enumerated-commented-builder-set row, and the row recording that removing
  `for t in ` flags nothing in today's tree. `SWEEP_FIXTURE_COUNT=12` is
  declared once, with AC6 named as its source. The twelve fixtures are
  **planted files** under `tests/hooks/fixtures/sweep/` (§1 decision 9).
- Tests fail — **8 of the 12**: rows 2, 5, 6, 7, 10, 11 and 12 are swallowed by
  the whole-line builder alternation, the `() {` shape clause, or the `for t in `
  alternative; row 4 is swallowed because `make_gnu_tool` is an **unanchored
  substring**, so `make_gnu_toolx` inherits the exemption. Rows 1, 3, 8 and 9
  are **controls**, green before and after. Row 5 is the only fixture where the
  two clauses meet, and rows 1 and 11 carry the **same** builder and the **same**
  `tac` argument, differing only in whether the builder heads a simple command.

### Step 19 — narrow, re-anchor, and delete (GREEN) — AC6
- `mention_only_filter`: narrow the `\(\)[[:space:]]*\{` clause to lines where
  the **GNU token is the function being named**; re-anchor the builder names to
  **command position**, exempting the whole **simple command** headed by the
  builder (builder word + its argument words) and terminating at the next
  separator, an opening `{`, or end of line — with `$(`/backtick **not**
  separators, leading `NAME=value` words skipped, `run` transparent, and
  `builder()` treated as a definition; and **delete** the `for t in `
  alternative outright.
- All step-18 rows pass and the sweep stays green over the real tree.
- ⚠ Do **not** quote the retired whole-line clause verbatim in `tasks.md` —
  the history belongs in `changelog.md`, and a verbatim copy there would make
  T19's "the old clause is gone" predicate inert.

### Step 20 — the convention still prescribes `find` (RED) — AC6b
- `tests/hooks/review-dispatch-docs.bats` **+3** (29 → 32): `null_glob` is the
  prescribed **default** for the unmatched-glob hazard; the amendment states
  **why** the default changed; and it still describes the two `find`-converted
  sites correctly.
- Tests fail: `conventions.md:675`'s `## Bash` section still reads *"Enumerate
  with `find` fed through a here-doc … with `LC_ALL=C sort`"* and names
  `review_subagent_active_list` as the reference implementation, which AC3 now
  rejects. Shipping without the amendment leaves the written convention
  contradicting the shipped code.

### Step 21 — amend `.speccraft/conventions.md` (GREEN) — AC6b
- In the `## Bash` section's zsh-parity subsection: `null_glob` becomes the
  default for the unmatched-glob hazard, with the measured reason; the `find`
  idiom is kept as the documented alternative for enumeration that is not a
  glob or that needs an order the glob does not give; the **two sites spec 0055
  already converted are NOT re-converted** and the amended text still describes
  them correctly.
- ⚠ Do not touch `## External-tool boundaries` — `review-dispatch-docs.bats`
  reads it through an awk range at `:259`, `:276` and `:287`. Anchor the edit on
  surrounding prose, never on a heading line alone (this repo's recorded "edit
  anchors steal the doc comment" class).
- All step-20 tests pass.

### Step 22 — close gate (VERIFY) — AC7
- Suite green at **1341**, cross-checked with `bats --count tests/hooks` **and**
  `cat tests/hooks/*.bats | grep -c '^@test'`; `go test -C tools ./...` green;
  `speccraft-drift scan-all` clean with no tracked change under `bin/` or
  `tools/bin/`; the floor and its derivation recorded in `plan.md`;
  `tasks-verify` structural (never `--run` inside a predicate).

## 5. Two predicate defects found while reviewing this plan, and their fixes

The planning pass produced two `done:` predicates that **could never be
satisfied**. Both are recorded here because each is an instance of a class this
repo already tracks, and the corrected forms are what `tasks.md` carries.

1. **`grep -c 'for t in ' … -eq 0` was unsatisfiable.** AC6's fixture 6 is
   `for t in a b; do grep -P x "$t"; done`, so once that fixture exists the
   string is present by construction and T19 could never go green. Two fixes,
   both applied: the twelve fixtures are **planted files** under
   `tests/hooks/fixtures/sweep/` rather than heredocs in the scanning test file
   (which AC6 requires anyway — "a file carrying no exemptions of its own"), and
   the predicate is narrowed to the **alternation form** `|for t in `, which
   cannot occur in a planted fixture line. Measured: `|for t in ` occurs exactly
   **once** in the tree today, at `tests-portability-sweep.bats:51`.
2. **`grep -qF … changelog.md` was unsatisfiable at gate time.** T22 required
   the floor derivation to appear in `specs/0056-portability-lint/changelog.md`,
   but `/speccraft:spec:close` runs `tasks-verify --run` at **step 2** and
   `memory-keeper` proposes `changelog.md` at **step 4** — the file does not
   exist when the gate runs. The predicate now reads `plan.md` only; recording
   the derivation in `changelog.md` stays a **close-time obligation in prose**,
   where it belongs, since no predicate can check it.

Both are the recorded "a predicate that cannot fail, or cannot pass, proves
nothing" class — here in its second form, which is rarer and louder: the task
simply never closes.

## 6. Row-count floor (AC7)

**1223 + 12 + 106 = 1341.** The `12` is **AC6's stated fixture count, read from
AC6's table** — it is not re-derived here, and the suite re-asserts it through
`SWEEP_FIXTURE_COUNT` (§1 decision 7), so a thirteenth fixture added without
bumping AC6's number reds that row rather than silently passing. The `105` is
every other criterion's rows:

| file | AC | before | add | after |
|---|---|---|---|---|
| `tests/hooks/workflow-runner-policy.bats` (new) | 1a, 1b | 0 | 11 | 11 |
| `tests/hooks/lint-ci-script.bats` (new) | 1, 2 | 0 | 13 | 13 |
| `tests/hooks/lint-workflow-file.bats` (new) | 6a + the release.yml finding | 0 | 9 | 9 |
| `tests/hooks/glob-guard.bats` (new) | 3 | 0 | 9 | 9 |
| `tests/hooks/lib-shell-parity-globs.bats` (new) | 3, 3a, 4, 5 | 0 | 27 | 27 |
| `tests/hooks/pm-new-preflight.bats` | 3 | 4 | 8 | 12 |
| `tests/hooks/arch-new-preflight.bats` | 3 | 3 | 8 | 11 |
| `tests/hooks/arch-orchestrate.bats` | 3 | 51 | 11 | 62 |
| `tests/hooks/spec-review-round-runbook.bats` | 3 | 88 | 3 | 91 |
| `tests/hooks/review-dispatch-docs.bats` | 6b | 29 | 3 | 32 |
| `tests/hooks/tests-portability-sweep.bats` | 6 | 4 | **16** (= AC6's 12 + 4) | 20 |
| `tests/hooks/spec-review-shell-parity.bats` | 4 (harness) | 34 | 0 | 34 |

`106 = 11 + 13 + 9 + 9 + 27 + 8 + 8 + 11 + 3 + 3 + 4` (the `9` for
`lint-workflow-file.bats` was 8 at planning time; the ninth row is the
release.yml finding recorded in §9) — the sweep contributes
only its **4** non-fixture rows here, because its twelve fixture rows are the
AC6 term. Row counts are `-eq`; pattern-occurrence counts stay `-ge`. The 2
pre-existing `# skip` rows (0055's credit-gated live smoke) remain, and the
chmod rows add further skips **only under uid 0** — TAP counts a skip as `ok`,
so the 1341 figure is uid-independent.

**Override budget: 0 planned.** Shell is not guard-gated
(`conventions.md:574`). The Go work rides the `run()` seam, so each RED is a
runtime `unknown subcommand`. Expect **≤3 build-repair admissions** (the
`go.mod`/`go.sum` edit, the first `yaml.v3` import, and the callee-before-caller
sequencing) against the session cap of 10 — write the callee first, always.

## 7. Delegation

- **Step 19 (`mention_only_filter`)** → keep in-session. Three formulations have
  already failed on this clause and the oracle is *running the filter over the
  real tree*, not reading it; a delegate working from prose is how rev 3 and
  rev 4 were written.
- **After step 10 and again after step 19** → delegate a diff review (reason:
  this repo's recorded "code review catches what spec review cannot" — nine
  spec rounds and 752 green tests once missed a macOS-fatal class; review the
  diff early, not at the close).
- **Steps 1–2 (the Go parser)** → a second-model read of
  `lint_workflows_cmd.go` only (reason: YAML form discrimination and
  fail-closed defaults are exactly the surface where an "it passes while seeing
  nothing" bug hides). ⚠ Verify any finding against the real entry point before
  acting — one past codex finding was true of the construct and false of the
  call path.
- **At close** → `memory-keeper` (reason: three new measured classes worth
  persisting — the `0100`/`0400` mirror-image permission pair, `$(` as a
  non-separator, and the "parity is blind to a shared defect" limit).
- Nothing here is delegated to a planner or implementer agent: every step's
  oracle is a measurement on this tree.

## 8. Risk

- **A `-r`-only or `-x`-only mis-fix passes most of the matrix** → mitigation:
  the two named mutation proofs are **tasks** (T14.d, T14.e), each required to
  red **its own** row; "some row went red" is explicitly not accepted.
- **A chmod row passes for the wrong reason under root** → mitigation: every
  chmod row skips under uid 0 with the named reason, and re-reads the mode after
  the chmod so a neutered fixture fails loudly. This host is non-root (uid 1000),
  so the REDs are observable here; CI's `hooks` job also runs non-root.
- **The parity harness is structurally blind to a defect both shells share** →
  mitigation: every unreadable-parent row asserts an **absolute** outcome, in a
  non-parity file, because `null_glob` makes bash and zsh agree on the *wrong*
  answer, byte-identically with the legitimate empty-tree result.
- **An unmatched glob kills the interpreter, so "returned non-zero" and "died"
  look the same** → mitigation: a literal post-call survival marker on every
  parity row, plus a found-and-run assertion (the first probe written for this
  spec named a function that does not exist and `command not found` satisfied
  the negative perfectly).
- **A new `yaml.v3` dependency is a real module fetch on a cold runner** →
  mitigation: pinned in `go.sum`, a row asserts both `go.mod` and `go.sum`
  declare it, `cache: false` makes the fetch exercised on every lint run, and
  reachability is already measured from this host. ⚠ Probing that reachability
  pulled `yaml.v3@v3.0.1` into this host's shared module cache, so a local green
  build is **not** evidence the CI fetch works — `cache: false` is.
- **Adding a row to a floor-pinned file** → mitigation: no row goes in
  `spec-review-payload.bats`; every chosen home was checked for a pin.
- **`actionlint` is absent locally and on both bats runners** → mitigation: the
  oracles are stub-tested hermetically and the pinned tool runs only in
  `lint.yml`; no row claims an environment bats cannot create.
- **CI reports only `cancelled` for a config error** → mitigation: on any
  zero-step macOS cancellation, read the **check-run annotations**
  (`gh api repos/<o>/<r>/check-runs/<job-id>/annotations`). ~1s ⇒ suspect a dead
  label; ~15min with **0 steps** ⇒ runner starvation; the duration narrows,
  the annotation confirms. Check whether a child commit already got a real run
  before gambling on a re-run.
- **Push early, twice** → after step 10 and after step 19. A draft PR on this
  branch is the only route to the macOS/BSD legs; batching to the close is how
  1086 green bats turned into two CI-only failures.
- **Release state** → the 2026-12-10 operator ruling stands: publish nothing, no
  version bump, no tag, no merge. Verify release state from the repo, never
  from notes.

## 9. Authorised scope exception — `release.yml:86` (2026-12-22)

The spec's Out of scope excludes *"any change to the release pipeline itself"*.
One such change is in this spec's diff, by explicit operator ruling, and it is
recorded here rather than absorbed silently.

**What happened.** `lint.yml` fires on every branch, so the T6 push was the
first real `actionlint` run — the one gate no bats row can exercise, since
`actionlint` is absent from this host and from both of CI's bats jobs.
Provisioning passed, `ci.yml` and `lint.yml` came back clean (including
`lint.yml`'s `on: push:` null-value form, which was an open risk), and the
`actionlint-shipped` gate failed on exactly one finding:

```
.github/workflows/release.yml:86:9: shellcheck reported issue in this script:
  SC2035:info:1:22: Use ./*glob* or -- *glob* so names with dashes won't
  become options [shellcheck]
86 |         run: cd dist && sha256sum *.tar.gz > checksums.txt
```

**Why the obvious fix was wrong.** SC2035 offers two remedies and they are NOT
interchangeable here. `./*.tar.gz` makes `sha256sum` print
`./speccraft-….tar.gz` into `checksums.txt`, while `verify-release.sh:58`
resolves entries with `awk -v f="$tarball" '$2 == f { print $1 }'` against a
**bare** filename, and `install-binaries.sh:77` greps the same file. Taking the
first remedy would have broken **every release's self-verification** — failing
with "no checksum entry" — while the lint reported success. `--` ends option
parsing and leaves the printed names bare, satisfying both.

**The decision and its limits.** The operator ruled for the `--` form on
2026-12-22, over the alternatives of excluding `release.yml` from the gate,
suppressing SC2035 repo-wide, or shipping a permanently red lint. The change
alters no version, no tag and no published artifact, so it does not touch what
the publish hold protects; the hold itself is unchanged and still in force.

**What it cost in rows.** `tests/hooks/lint-workflow-file.bats` gains a ninth
row asserting **both** halves — option-safe AND bare — because either one alone
is a regression in the opposite direction. Both are mutation-proved: `./*`
reds it and a bare `*` reds it. The row also re-checks that
`verify-release.sh` still matches on a bare field 2, so it is guarding a
contract that is actually still in force rather than one it assumes. That moves
the floor from 1340 to **1341** and this file's term from 8 to 9 (§6).
