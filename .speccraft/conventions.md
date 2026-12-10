# Conventions

## Go (`tools/`)

- Module path: `github.com/dcstolf/speccraft/tools`. Go 1.22 in `go.mod` (CI runs 1.26.3).
- One binary per subdirectory of `tools/cmd/`. Each has its own `main.go`; no shared `main` package.
- Shared logic lives in `tools/internal/speccraft/` (general) or `tools/internal/delegate/` (aux-agent dispatch). `tools/internal/` packages must not import `tools/cmd/`.
- Errors: wrap with `fmt.Errorf("...: %w", err)`. Sentinel errors live in the package that returns them.
- **`omitempty` for cleared-string state fields (introduced by spec 0012).** When a string field on a JSON-serialised struct represents the disjoint shapes "unset" OR "set to a concrete value," the JSON tag must carry `,omitempty` so the cleared shape on disk is an absent key, not an empty string or a sentinel string like `"null"`. Combined with a clear-semantics special-case in the setter (treat argv `"null"` or `""` as "clear"), this produces a disk shape that satisfies `jq -r '.<field> // "null"' state.json` returning the literal string `null` — the assertion shape `tests/e2e/run.sh` uses for the lifecycle close gate. Sentinel-string fallbacks are forbidden; they break the jq-default convention silently. See `State.ActiveSpec` in `tools/internal/speccraft/state.go` as the canonical implementation.
- Logging from `tools/internal/`: return errors, do not print. CLI output (human-readable status, JSON results) belongs in `tools/cmd/*/main.go`. (Advisory — the drift tool can't distinguish real `fmt.Print*` calls from test fixtures that embed the string, so this is checked at code review rather than enforced via regex.)
- Tests: `_test.go` files colocated with the code under test; table-driven for >2 cases; function names start with `Test`. <!-- enforce: regex pattern="^func Test[A-Z]" scope="tools/**/*_test.go" -->
- Test-function naming (introduced by spec 0012): both `Test<UpperCamel>` (e.g. `TestStateRoundTrip`, `TestFarewell`) and `Test_<Subject>_<Scenario>` (e.g. `Test_SetField_ActiveSpec_NullArg_ClearsToJSONNull`) are acceptable. Prefer the underscore form for scenario-specific tests where the name encodes a concrete input → expected output, since it makes the failure line self-documenting. Prefer the camelCase form for broad round-trip / smoke tests where there is no single scenario to name. The `^func Test[A-Z]` enforce-regex above accepts both and stays as is — tightening it would force a rename of every existing camelCase test in the repo, which is out of scope.

### Assert asymmetrically when pinning a normalization the product performs

Introduced by spec 0033.

When a test pins a canonicalization/normalization that the PRODUCT applies —
`filepath.EvalSymlinks`, `filepath.Clean`, case-folding, a trailing-slash strip —
normalize only the EXPECTED value, and compare the product's actual `got` to it
directly. NEVER normalize `got` too. Normalizing both sides makes the test pass even
when the product STOPS normalizing, silently masking exactly the regression the test
exists to catch.

- **The concrete case.** `Test_ResolvePluginRoot_SymlinkedExe_ResolvesRealInstall`
  (`tools/internal/speccraft/pluginroot_test.go`) built its expected root via
  `filepath.Abs(t.TempDir())`. On macOS `t.TempDir()` sits under `/var` (a symlink to
  `/private/var`), and the resolver correctly `EvalSymlinks`-normalizes the exe path
  (spec 0030 AC4) → `got != want`, failing on macOS only. Fixed with
  `want, err := filepath.EvalSymlinks(root)` (fail the test on err) and `got == want`,
  leaving `got` untouched. On Linux `EvalSymlinks(root) == root`, so the assertion is
  unchanged there.
- **Preserve sensitivity.** Keep an independent path that would make a
  stopped-normalizing product FAIL rather than silently pass — here the exe is reached
  through a symlink in a separate tempdir, so a resolver that skipped `EvalSymlinks`
  would ascend from the wrong directory and error, not quietly match.
- **Not-locally-reproducible is acceptable when the fix is correct by construction.**
  The macOS failure is not reproducible on the Linux dev host; the oracle was Linux
  `go test` staying green plus the assertion being provably macOS-correct by
  construction, with the next macOS CI run as confirmation.

### Registering a RED under a stale cached guard: use Edit, not a fresh Write

Introduced by spec 0034.

When dogfooding an in-flight guard fix, the `speccraft-guard` copy first on `PATH`
may be a STALE cached build (spec 0030's stale-`1.1.0`-cache-on-PATH class). A
pre-0031 cached guard has the Write blind spot: its red-candidate capture reads the
Edit tool's `new_string` but the Write tool sends `content`, so a test file CREATED
via the **Write** tool registers ZERO red-candidates and the sibling production
edit is wrongly blocked with "no failing test observed."

- **Introduce each decisive failing test via an Edit that adds or renames a test,
  never a fresh Write-created test file.** The Edit tool's replace-path is what the
  old guard models correctly, so the just-added test IDs are captured and the RED
  is observed. (The SHIPPED 1.8.0 guard — post spec 0031 — models Write's `content`
  correctly and does not need this workaround; the rule is for sessions running
  against a stale cached guard on PATH.)
- This is the operational sibling of spec 0031's fix (discriminate on tool
  identity, not payload shape) and spec 0030's stale-cache lesson; it applies
  whenever `os.Executable()`-derived PATH resolution can pick up an older cached
  binary before the freshly built one.

#### Keep the decisive fresh RED as the LAST sibling test-file touch before a gated prod edit

Introduced by spec 0032 (extending the stale-cached-guard rule above).

**Superseded for the shipped guard by spec 0048** — the per-file `red_baseline` means
a no-new-test edit no longer disarms a standing RED. Keep this rule only when a stale
cached pre-0048 guard is first on `PATH`.

`SetRedCandidates` replaces the captured set PER FILE, so a NO-NEW-TEST edit to the
sibling test file that holds your standing RED (adding an import, tweaking a comment,
an assertion-only change) silently DISARMS it — the guard re-captures zero new test
IDs for that file and the subsequent gated production edit is blocked with "no failing
test observed" (spec 0031's brittleness note (a), recurred in 0032 when adding a
`strings` import cleared the standing RED just before a comment-only `main.go` scrub).

- **Order your edits so the LAST touch to the RED's sibling test file is the one that
  ADDS or RENAMES a test** (a genuine new test ID), immediately before the gated prod
  edit — not a subsequent no-new-test edit that overwrites the file's candidate set
  with empty. The remedy in 0032 was to register a genuine fresh companion RED via the
  Edit tool as the last test-file touch, which unblocked the prod edit override-free.
- **Scope a source-scanning meta-test to its TARGET function, not the first textual
  match.** A meta-test that greps `main.go` for a construct (e.g. the `default:`-branch
  comment) must first anchor on the target function's body
  (`strings.Index(src, "func applyEdit(")`) and search WITHIN it — a bare
  `strings.Index(src, "default:")` matched an earlier unrelated `default:` in 0032 and
  swept the new case labels into the scanned segment (false positive). Canonical
  reference: `Test_ApplyEditDefaultComment_OmitsModeledTools` in
  `tools/cmd/speccraft-guard/reserved_slot_test.go`.

### Avoid a NEW import to dodge the import-then-use guard deadlock

Introduced by spec 0036.

**Partly superseded by spec 0048, for Go only.** An `imported and not used` build
failure now reaches the build probe, which finds the overlay still broken and ADMITS
the edit after logging it — so the deadlock is gone, but each such edit spends one of
the session's 10 build-repair admissions. The dependency-free local construct is
still preferred (it costs nothing), and Python/JS/TS/Rust still block outright.

Adding a fresh `import` to a Go file that already carries a standing RED can deadlock
the TDD gate: the import line alone is a build-failing edit (`imported and not used`)
until the using code lands, but the guard can't observe a valid runtime RED across a
build failure — the spec-0018-AC13 trap in miniature. When the ONLY reason to reach
for a new import is a trivial helper, prefer a local, dependency-free construct:

- **A local string-error type instead of `fmt`/`errors`.** Spec 0036 introduced
  `type revErr string` + `func (e revErr) Error() string { return string(e) }` in
  `revision.go` so the writer/boundary ops could return typed errors without pulling
  in `fmt` (which would have forced an import-then-use edit under the guard). Use it
  as `return revErr("…")`.
- **Manual parsing instead of `strconv`.** Where the value space is small and
  well-defined (digit-only revision literals), a hand-rolled `isAllDigits` +
  accumulate-with-checked-overflow avoids a `strconv` import and gives exact control
  over the AC14 over-domain error boundary.
- This is a companion to the stale-cached-guard workarounds above: both are about
  keeping every edit either a clean runtime RED or a clean GREEN, never a transient
  build failure the guard misreads.

### Place fault-injectable logic in the cmd package to ride the `run()` seam (override budget = 1)

Introduced by spec 0036 (generalizing spec 0035's `run()`-seam subcommand pattern).

A brand-new EXPORTED symbol in `tools/internal/speccraft` costs one
`/speccraft:spec:override` — its first test cannot compile until the symbol exists
(build-failure ≠ runtime RED, spec-0018-AC13). When new logic needs its OWN
fault-injection seam and unit test, putting it in the `speccraft-state` (cmd) package
instead of `internal` lets it ride the compile-stable `run()` seam (every cmd RED is a
runtime "unknown subcommand", never a build error) at ZERO additional override.

- **Spec 0036's archive move** (`moveArtifactNoReplace` + `var linkNoReplace = os.Link`
  / `var unlinkFile = os.Remove` + `os.SameFile` inode recovery) lives in
  `tools/cmd/speccraft-state/archive.go`, NOT `internal`, precisely so its AC15
  link-ok/unlink-fail fault-injection test sits as a same-package sibling under the
  cmd `run()`-seam RED. Placing it in `internal` would have required a from-scratch
  internal RED that cannot compile → a second override.
- **Budget discipline.** Concentrate ALL from-scratch exported-symbol bootstrapping
  into ONE override edit (spec 0036's T1: `RevisionState` + `ComputeRevisionState` +
  `SetStatus` + `SetRevision` as stubs paired with their first REDs); every later
  symbol rides an existing runtime RED (unexported helpers added while editing an
  already-red exported function; new subcommands via the `run()` seam). A later spec
  MAY relocate cmd-package logic into `internal` once an internal RED anchor exists.
- **Count the budget in EDITS, not tasks (spec 0049).** `ConsumeOverride` is consumed per
  Edit/Write call, so one "atomic" task can spend several. Spec 0049 budgeted 3, estimated
  a spend of 1 for its single-task enum migration, and spent 3: two non-adjacent regions
  of `revision.go` (~110 lines apart — a single Edit spanning both would have cost 2, not
  1) plus the `main.go` call site. When an atomic change spans multiple files or distant
  regions of one file, budget one override per EDIT you will actually issue, and prefer
  one wide Edit over two narrow ones when both are unavoidable.
  **Spec 0048 spent 3 against a stated 1 in two named shapes.** (i) *One logical fix,
  two read sites in the same function* — `siblingRedCheck` indexes `red_candidates`
  twice, once to gather the just-added set and once to decide which ids to RUN; only
  the first was normalized, and the follow-up was a second EDIT. Grep for EVERY site
  before the first edit and make it one Edit. (ii) *A forward reference* — a caller
  written before its callee breaks the build, and the guard then refuses the edit
  that completes the repair. **Write the callee first, always**; stubs-before-callers
  deserves its own task in the plan (0048's T13 exists only for that, and the one
  step that skipped it cost the override). Since spec 0048 a Go forward reference
  costs build-repair budget rather than an override — cheaper, but not free.

### Fault injection: reuse the package's seam, keep it uid-independent, and place it where only the step under test can break

Introduced by spec 0048, extending spec 0035's `atomicRename` seam and spec 0049's
"never with file permissions" rule.

- **Reuse the existing seam; do not add a second one.** `tools/internal/speccraft`
  already had exactly one save-failure seam — the package-level `atomicRename` var
  (spec 0035, for `WriteReviewFile`). Spec 0048's plan called for a new
  `injectSaveFailure`; instead `saveStateLocked` now routes its final rename through
  `atomicRename`, so the package has ONE fault-injection point for every durable
  write. Two injection seams into the same operation is the "one shared entrypoint"
  problem wearing a test's clothes. An internal test file (`package speccraft`)
  alongside an external one (`package speccraft_test`) in the same directory is legal
  Go and is the right way to reach an unexported seam — never export a seam for a
  test's convenience (`buildrepair_inject_test.go`, `buildrepair_policy_test.go`).
- **Where the Go seam is out of reach, inject real I/O failure deterministically and
  uid-independently.** From a `cmd` package the internal seam is unreachable, so spec
  0048 pre-creates `<root>/.speccraft/state.json.tmp` as a **directory**:
  `os.WriteFile` then fails with `EISDIR` on every platform, as any uid — a directory
  cannot be opened for writing as root either. Never inject with permission bits:
  `AtomicWriteFile`'s same-directory temp + `os.Rename` succeeds into a writable
  parent regardless of the target's mode, and a read-only parent silently degrades to
  a no-op under root. The `.tmp`-suffix coupling is an implementation dependency — say
  so in a comment, and assert the save actually FAILED before asserting anything about
  the resulting state, so a neutered injection fails loudly instead of vacuously.
- **Place the injection so it can only break the step under test.** Spec 0048's first
  record-failure test made `.speccraft` itself a regular file. That breaks an EARLIER
  step: `prodGuardPrologue` can no longer resolve an active spec, so it **allows** the
  edit — and the test asserting a refusal passed for entirely the wrong reason. Before
  trusting a fault-injection test, name the step you meant to break and confirm the
  assertion still distinguishes it from every earlier step the same breakage disables.
  This is spec 0049's "prove every negative assertion bites" applied to injection.

- **Prefer the package's own FUNCTION seam over a filesystem fault — including in
  shell (spec 0055).** Two successive filesystem injections for the same shell
  test failed on macOS: `chmod 0500` violated this section's own
  uid-independence rule, and pre-creating the writer's private
  `.quarantine.tmp.$$` as a **non-empty** directory failed too, for a cause that
  is **still unidentified** (`$$` ruled out — one row calls the function
  directly with no `run` fork; a symlinked `TMPDIR` reproducing the macOS
  `/var/folders` shape does not reproduce it; there is no `rm -r` in the call
  chain). The real defect was that the row depended on a **private temp-file
  name inside the code under test**, and that coupling is what made it
  platform-sensitive at all. Overriding `review_round_quarantine` itself — a
  shell function, redefined in the `.bats` file — is uid-independent by
  construction and immune to any future change to that temp name. Two
  obligations come with it: the stub records its **arguments**, not merely the
  fact of the call, so a caller reaching the seam with the wrong positionals
  cannot look correct; and an `assert_<thing>_was_attempted` helper closes the
  silent-pass direction, because a renamed production function would leave the
  override defining a dead name while the REAL writer succeeded. Mutation-test
  both directions.
### One shared parser entrypoint, pinned by a source-scan assertion

Introduced by spec 0036.

When a reader and a writer must agree byte-for-byte on the same grammar (which field a
check READS must be the same line a write REWRITES), implement ONE unexported
entrypoint and route both paths through it — never a second parser that can drift.

- **Spec 0036's `parseFrontmatterBlock`** (BOM-tolerant, per-line CR, column-0
  `^key:`, first-wins) is the sole grammar for both `ComputeRevisionState` /
  `currentStatusClosed` (reader) and `setFrontmatterField` (writer). Guard against a
  second parser accreting with a source-scan test that asserts exactly one
  `func parseFrontmatterBlock(` exists AND that both paths call it —
  `frontmatter_writer_test.go` uses `strings.Count(src, "func parseFrontmatterBlock(") == 1`.
- This is the spec-0032 source-scanning-meta-test discipline applied to a
  single-entrypoint invariant: the assertion reads the LIVE source, so it fails the
  moment someone hand-rolls a parallel scan.
- **Caveat — the assertion's blast radius is `tools/internal/speccraft` only.**
  Spec 0047 added `hasFrontmatterFence` in the **cmd** package: a fence-only
  detector needed because the exported `ReadFrontmatterField` cannot distinguish
  "no frontmatter block at all" from "key absent", which `tasks-verify` must tell
  apart to return exit 2. The two agree today, but the source-scan cannot see the
  cmd-package one. A cmd-package reader of a grammar owned by `internal/` must stay
  **fence-or-presence only** and must never grow key parsing — the moment it does,
  promote the shared parser instead and pay the override.

### Fixture-first, per-tool meta-guard matching regime

Introduced by spec 0036 (spirit of the spec-0030 grep-oracle and spec-0032 recurrence grep).

A meta-guard that forbids a class of dangerous edits (spec 0036: raw in-place
`status:`/`revision:` frontmatter rewrites in `commands/**`) must be **fixture-first**
— curated FORBIDDEN and PERMITTED fixtures asserted before the live-repo scan is
trusted — and must match **per tool**, because the "target file" argument lives in a
different position for each tool:

- **`sed -i` / `perl -i` / `perl -pi -e`:** the target is the LAST positional (non-flag)
  argument. **`awk`:** the target is the OUTPUT-REDIRECTION target (`awk … > FILE`), NOT a
  positional. A single uniform "last arg" rule false-negatives on awk.
- **Scope conservatively IN, never silently skip.** A variable / command-substituted
  target (`sed -i "$SPEC_MD"`) whose value isn't a trivially-resolvable literal is
  treated AS a `specs/*/spec.md` target and flagged — a guard that skipped
  non-literal targets would be trivially evadable.
- **Curate BOTH polarities** so the guard neither false-positives nor no-ops:
  forbidden (anchored `^status:` and unanchored `status: draft` alike; the awk-redirect
  form; the scoped-in variable target) AND permitted (read-only `sed -n '/^status:/p'`,
  `grep -E '^status:'`, printing status to stderr, `awk`-to-tmp, unrelated `sed -i`).
  Assert flags-and-passes on the fixtures, THEN assert the live tree clean.
- **Canonical reference.** `tests/hooks/frontmatter-writer-guard.bats` (spec 0036).

#### A meta-guard covers every artifact kind, excludes `specs/`, and has no escape hatch

Introduced by spec 0049 — three amendments to the regime above, each paid for in a
production bug.

- **The path-shape filter must cover EVERY artifact kind.** Spec 0036's guard scoped its
  target filter to `spec\.md|SPEC_MD|spec_md`, so spec 0022's `design.md` and `brief.md`
  writers were never in scope and two hand-rolled in-place `status:` edits shipped under
  a convention that forbade them. **A guard scoped to one artifact kind is a guard that
  will miss the next two.** When adding a third instance of anything speccraft already
  guards, re-read the guard's filter before trusting it. The filter now covers all three
  literal shapes plus the non-literal holders (`$file`, `$FILE`, `$DESIGN`, `$BRIEF`,
  `design_md`, `brief_md`) per the scope-conservatively-IN rule.
- **A repo-scanning guard's scan root must exclude `specs/` — archive-safety, not an
  oversight.** `tests/hooks/frontmatter-writer-guard.bats` scans `commands/` ONLY. A spec
  that documents a forbidden form quotes it verbatim, and consolidation moves that spec
  to `specs/.archive/NNNN-slug/`, so a scan root widened to `specs/**` would flag the
  project's own historical evidence and wedge the guard on its own archive. State the
  boundary in the guard's header comment AND assert it: spec 0049 greps the live scan
  call for `commands/`, asserts no `specs/`-rooted call exists, and plants an offender
  under a `specs/`-shaped tree to prove a `commands/`-rooted scan does not reach it.
  Write such self-scanning assertions with bracket-escaped patterns (`command[s]`,
  `spec[s]`) or the test matches its own source line, making the positive assertion
  vacuous and the negative one permanently false.
- **Patterns are COMMAND-SHAPED and comment-blind, with no suppression marker.** A
  commented-out or markdown-fenced occurrence is FLAGGED, not skipped — a guard that
  parsed comments is evadable by moving code into a heredoc. A
  `# speccraft-guard: allow-gnu-form`-style annotation is rejected on principle: a guard
  silenceable by annotation is evadable by annotation, which is the property it exists to
  deny. Claim only what the guard does: a prose mention in backticks ("`tac` is
  GNU-only") is not in command position and does not match — that is the pattern being
  command-shaped, not an exemption for comments. **The cost is accepted explicitly:**
  documentation under a scanned surface that must name a forbidden form gets reworded, or
  moved to `.speccraft/` or `specs/`, both outside every scan root.
- **Prefix collisions are matching semantics, and both spellings ship as fixtures.**
  Where a forbidden form is a string prefix of a permitted one, the rule is two-stage:
  `sed -i` matches only when followed by whitespace and a non-suffix token, so it never
  matches `sed -i.bak` or `sed -i ''` — and both permitted spellings are PASSES fixtures,
  not a claim in the header comment.
- **Land the permitted fixture in the SAME commit as the fix it permits.** In the other
  order the guard rejects the very change that satisfies the other AC, wedging the work
  behind its own enforcement. Spec 0049's `tac` → POSIX `awk` reversal and the guard that
  permits that exact reversal form are one task, one commit, deliberately not split.
- **Scope the clause to the TOOL where the hazard lives, not to the FORM — and pin the
  permission with a fixture (spec 0052).** Spec 0052's AC5 as written forbade a regex
  interval in "any `awk` or `grep` invocation". Intervals are **required by POSIX ERE**
  and work in `grep -E` on BSD and GNU alike; two correct lines already ship them
  (`review.lib.sh`'s `reviewed_sha256` grammar, `revise.lib.sh`'s identifier token), so
  the clause as stated would have **red-ed the live tree against working code on day
  one**. The hazard is **`awk` only**, because mawk (this devcontainer's awk, and
  Debian's default) does not implement intervals and **matches nothing, silently, exit
  0** — the identical spelling yields a full index under GNU `grep -E`. Clause (f) is
  therefore awk-scoped, and the **permitted** `grep -E` spelling ships as a fixture
  (`permitted/q15.sh`) so the scoping cannot later be "tightened" into a false positive
  by someone who reads the clause and not the reason. A guard that fires on correct
  code trains readers to weaken guards, which is the spec-0050 lesson restated.
- **Key on the syntactic FORM, never on proximity to a command word (spec 0052).**
  Clause (f)'s first spelling required `awk` on the **same line** as the offending
  regex, which made it **inert for a multi-line `awk` program** — precisely the shape
  `review_heading_index` uses, so the guard would have missed the defect in the only
  form this codebase actually writes. Re-keyed on the slash-delimited regex literal,
  which is the awk/sed idiom and not `grep -E`'s quoted form, with the brace required
  to follow a slash-and-space-free run and to be followed by a digit so ordinary action
  blocks (`{print}`, `{a[NR]=$0}`) and paths cannot match. Fixture `g18` is the
  multi-line case; without it the guard passes on the spelling that matters.
- **Canonical reference.** `tests/hooks/portability-guard.bats` (spec 0049: the shipped
  surfaces `hooks/ commands/ tools/ templates/ agents/ skills/`, eight GNU-only forms;
  `tests/**` and `tools/**/*_test.go` excluded as test-side, never installed) plus the
  widened `tests/hooks/frontmatter-writer-guard.bats`.

## Revision & artifact numbering

Introduced by spec 0036.

The frontmatter `revision: N` counter is the CANONICAL revision and the sole authority
in steady state; on-disk archived `*-r<N>.md` artifacts are forward-only reconciliation
evidence, never a peer authority (they can only HEAL a lagged counter up, never demote
it). `Effective = hasArchived ? max(fmRev, maxArchived+1) : fmRev`.

- **Within-draft edits keep the same revision by design.** A revision corresponds to a
  completed review cycle (an archive), NOT to every keystroke, so the
  review→edit→re-review loop within one draft does not advance the counter. The counter
  advances ONLY through the archive path; `speccraft-state reconcile-revision` is
  heal-only (raises a counter that has fallen behind provable archives; a no-op when the
  counter already leads). Do NOT auto-bump on in-place edits.
- **`status:` / `revision:` are mutated ONLY through the sanctioned writer** —
  `speccraft-state set-status [--kind spec|design|brief] <artifact.md> <status>` /
  `set-revision <spec.md> <N>`, backed
  by the exported `SetStatus` / `SetRevision` (which enforce status-enum, `uint64`
  domain, monotonic-forward, and closed-spec immutability IN the exported op) over the
  unexported byte-safe `setFrontmatterField`. Command libs never hand-roll a `sed -i`
  frontmatter edit (enforced by the AC10 meta-guard above). This is the
  `state.json`-single-writer discipline extended to artifact frontmatter — spec.md since
  spec 0036, and design.md / brief.md since spec 0049 (see the next section).
- **Archiving is self-healing, not fail-closed.** `archive_rename` computes
  `A = effective-revision` (provably free) once, archives the disposable set
  (`review`, plus `plan`/`tasks` for `planned` source) via `archive-artifact` with
  no-clobber `link(2)`-then-unlink semantics, then heals the counter, then flips
  `status: draft` LAST (fixed order archive → counter → status, interruption-safe). A
  stray `review-r<N>.md` can no longer deadlock revise.

### The sanctioned writer covers all three artifact kinds

Introduced by spec 0049, extending the rule above from `spec.md` to `design.md` and
`brief.md`.

`status:` on a **design** or a **brief** is mutated only through
`speccraft-state set-status --kind design|brief <artifact.md> <status>`, exactly as
`spec.md` is. Spec 0022 added the PM and Architect artifact kinds OUTSIDE the spec-0036
guardrail, and both of their command libs then hand-rolled the same GNU-only in-place
`sed` edit, which silently no-opped on macOS while reporting success.

- **The status enum is per-kind, never flat.** `kindStatuses`
  (`tools/internal/speccraft/revision.go`) maps `ArtifactKind` → allowed statuses: spec
  `draft/reviewed/planned/in-progress/blocked/closed`, design `draft/decided/closed`,
  brief `draft/prioritized/closed`. Do NOT widen one flat map with
  `decided`/`prioritized`: that lets a `spec.md` be set to `decided` and dissolves three
  distinct state machines into one. Granting design/brief the spec-only values is the
  same error in the other direction. Closed-artifact immutability is kind-INdependent
  and applies to all three.
- **`ArtifactKind` has no meaningful zero value.** The kinds are explicit non-empty
  constants (`KindSpec`/`KindDesign`/`KindBrief`), and `SetStatus(path, kind, status)`
  validates the KIND FIRST — rejecting the empty or unknown kind before it looks at the
  status — so an uninitialised kind is a loud failure and never a silent
  reinterpretation as `spec`. When the signature changed, NO compatibility wrapper was
  kept: a wrapper that defaults the kind IS the silent-default surface this rule exists
  to remove.
- **A convenience default lives in the flag-parsing layer only.** The no-`--kind` CLI
  default maps to `KindSpec` in `tools/cmd/speccraft-state/set_status_cmd.go` (cmd
  package, riding the `run()` seam per the §"Place fault-injectable logic in the cmd
  package" rule) — visible, documented, one hop from the usage string — and nowhere
  inside the Go API. `--kind` validates only the status enum, never that the target path
  really is an artifact of that kind: the caller knows the kind, and path-sniffing would
  be a second, weaker authority over artifact identity. `--kind X` and `--kind=X` are
  both accepted, only BEFORE the positionals; a flag after them is a usage error, never
  a silent ignore.
- **A command lib that delegates resolves the binary explicitly.**
  `$SPECCRAFT_STATE_BIN` → `PATH` → plugin-local `bin/` (derived from the lib's own
  `${BASH_SOURCE[0]:-$0}` location), naming the resolved path in the failure diagnostic.
  Because PATH wins over the plugin-local copy, any CI job that builds the binaries must
  put them on PATH (`$GITHUB_PATH`) or a stale ambient copy is picked up and the suite
  fails for the wrong reason — which is live in this devcontainer, where
  `command -v speccraft-state` resolves to a cached older build.
- **Every non-zero path writes a diagnostic.** A silent `return 1` is a defect on this
  surface: the original bug's essence was the caller being unable to tell what happened,
  so non-zero-with-empty-stderr is only half a fix. Pin the underlying-write failure
  with a deterministic, uid-independent seam AT EACH LAYER — a `PATH`-shimmed
  `speccraft-state` stub for the shell helper, spec 0035's `atomicRename` for Go — and
  **never** with file permissions: `AtomicWriteFile`'s same-directory temp + `os.Rename`
  succeeds into a writable parent regardless of the target file's mode, and a read-only
  parent silently degrades to a no-op under root, passing for the wrong reason in any
  privileged environment.
- **Canonical reference.** `commands/arch/decide.lib.sh` + `commands/pm/prioritize.lib.sh`
  (the delegating helpers), `tools/cmd/speccraft-state/set_status_cmd.go` (the flag
  layer), `tests/hooks/{arch-decide,pm-prioritize}.bats` (per-layer non-zero-path
  coverage, including the stray-sibling assertion).

## Ledger write-lock invariant

Introduced by spec 0045.

Any NEW ledger writer (a Go op that mutates `<workspace-root>/.speccraft/ledger.md`
or `.speccraft/ledger.archive.md`) MUST acquire `withLedgerLock` around its
**whole transaction** — every read-modify-write sequence, both files of a
two-file transaction, every error path — **before its first authoritative
ledger read**, and MUST NOT release the lock until the transaction is fully
committed. This is the ledger analogue of the spec-0012 `state.json`
single-writer rule: without the lock, two writers reading the same bytes each
rename and the last silently clobbers the first.

- **Authoritative read only under the lock (AC1).** Any read taken *before* the
  lock is held is non-authoritative and MUST be re-read once the lock is
  acquired. A caller-supplied `--expect` fingerprint MUST be re-verified against
  bytes read under the lock and before any write; do not trust a pre-lock
  snapshot. The fingerprint check is an **in-process** computation over the
  just-read bytes — equal to what `reconcile <design> | sha256sum` would yield
  but NEVER a shell-out from inside the critical section (which wraps only
  in-process work).
- **`withLedgerLock(root, stderr, body)` in `tools/cmd/speccraft-state/ledger_lock.go`**
  is the sanctioned entrypoint; `root` MUST come from `FindWorkspaceRoot` so the
  lock always lands at the workspace root (never a member repo — otherwise two
  writers can serialize on different sidecars and clobber each other). The
  wrapper handles ensured-`.speccraft/`, 0644 file mode, `LOCK_NB`-polling
  within the `SPECCRAFT_LEDGER_LOCK_TIMEOUT`-bounded deadline, `ledger busy`
  stderr on timeout, deferred unlock + Close, and the `ledgerLockHold` test
  seam. Do not re-implement any of these.
- **Whole two-file transactions stay under one held lock.** A writer that
  touches both `ledger.md` and `ledger.archive.md` (like `ledger-archive`) MUST
  hold the SAME lock across the entire sequence — both-present crash recovery,
  archive append+rename, live remove+rename, every error path — never
  release-and-reacquire between the two files.
- **Contention tests use the seam, never wall-clock timing.** A new writer's
  contention test MUST install a `sync.Once`-gated `ledgerLockHold` hook so one
  writer *provably* parks inside the critical section while a second *provably*
  blocks on the kernel flock. Never assert acquisition by sleeping and hoping
  for order — the AC2 barrier seam exists so "both land" is a deterministic
  invariant.
- **Bounded acquisition, substring match.** Any test that asserts the timeout
  path uses `strings.Contains(stderr, "ledger busy")` — never exact-equality —
  and asserts only the outcome (non-zero exit + substring), never a wall-clock
  duration. Timeout parsing accepts unset/empty/invalid/zero/negative as the
  10s default fallback; only a strictly positive `time.ParseDuration` wins.

## Version bumps

Introduced by spec 0019.

When bumping a binary's `const version`, add or update a sibling test that asserts the new value
(either `--version` output via the `run()` seam, or the package const directly). This forces the
one-line const edit through a real RED→GREEN cycle (satisfying the TDD gate, which a bare const
edit otherwise cannot) and keeps `--version` parity across speccraft-state/guard/drift asserted.
JSON manifests, which aren't assertable from `package main`, are instead verified by a grep oracle
(positive new-version match plus a negative check for the stale version) — the spec 0011/0016 pattern.

### A version bump must mechanically produce a published, verified release

Introduced by spec 0021.

A version bump is not "done" when the manifests/consts are edited — it is done when a
`vX.Y.Z` GitHub Release exists carrying the four platform tarballs
(`speccraft-<version>-{linux-amd64,linux-arm64,macos-amd64,macos-arm64}.tar.gz`) plus
`checksums.txt`, with every asset's bytes installable. Before spec 0021 this step had
never once been performed manually, so every release-asset URL 404'd and
`install-binaries.sh` silently fell back to `go build`. Two load-bearing rules:

- **Auto-tag-on-bump pushes via a PAT/deploy key, NEVER `GITHUB_TOKEN`.** The `auto-tag`
  job in `ci.yml` (push to `main`) creates+pushes `vX.Y.Z` using
  `secrets.RELEASE_TAG_PAT`. GitHub intentionally suppresses `on: push: tags` re-triggers
  for events caused by the built-in `GITHUB_TOKEN` (its infinite-loop guard); a tag pushed
  with `GITHUB_TOKEN` leaves the tag-triggered `release.yml` silently never firing —
  reproducing the exact silent-failure class spec 0021 exists to eliminate. If a PAT is
  undesirable, hand off via `workflow_dispatch`/`repository_dispatch` instead; do not push
  the tag with the built-in token. The decision logic is a pure, unit-testable
  `scripts/auto-tag.sh should_tag` (inputs injected via `SPECCRAFT_PLUGIN_JSON` /
  `SPECCRAFT_TAGS`); the actual `git push` lives in the workflow step.
- **Release completeness is asserted strong-form by `scripts/verify-release.sh`.** The
  oracle downloads each tarball + `checksums.txt`, recomputes SHA-256, and fails
  loudly+named on any missing asset/entry or hash mismatch — the weak form (assert the
  file resolves and lists four names) is insufficient because only the strong form proves
  the published bytes are installable. It honors `SPECCRAFT_RELEASE_BASE` (with a
  `file://` fast-path) so the sibling shell test runs hermetically with no network, and is
  reused as `release.yml`'s final self-verify step keyed to `github.ref_name`. The guard
  must key off the **tag**, never the bare `plugin.json` value, so it can never observe the
  legitimate transient "bumped but not yet released" state (deadlock-free invariant:
  bump→main → auto-tag → release.yml builds+publishes+self-verifies). The producer and
  consumer must agree on the asset name (`checksums.txt`), and the release job must
  regenerate it `sha256sum *.tar.gz > checksums.txt` over all downloaded tarballs (the
  per-arch artifacts collide under `merge-multiple`).

## Stack detection & the authoring layer

Introduced by spec 0034.

The plugin EXECUTES against five stacks (go, rust, python, js, ts) via already
stack-aware runners, but its AUTHORING layer — planner prose, the four command
docs, and the `conventions.md` it seeds — must never hardcode one language's test
command or file layout. The single source of truth for "what is THIS repo's test
command / test-file shape" is the detection surface, not inlined language literals.

- **`speccraft-state detect-stack` is the machine surface.** It prints a versioned
  `{"schema":1,"language":…,"test_command":…,"test_patterns":[…],"inline_tests":…}`
  envelope from `DetectStack(root, cfg)` (`tools/internal/speccraft/detect.go`),
  probing ONLY exact repo-root manifests. Polyglot precedence is fixed data
  (`manifestOrder`) `go > rust > python > ts > js` and is a PUBLIC contract — a
  compiled-language manifest is rarely mere tooling, so `package.json` ranks last;
  `ts` refines `js` by `tsconfig.json`. Exit 0 for any resolvable root INCLUDING
  `unknown` (`language:"unknown"`, `test_command:""`); non-zero only when no
  `.speccraft/` root resolves. Go surfaces a SUITE command (`go test ./...`), not
  the guard's bare per-test `cfg.TDD.Go.Command`.
- **`speccraft-state test-command` is the effective command for docs to branch on.**
  It emits the command as raw DATA (never shell-evaluated) and exits non-zero +
  prints nothing when empty. Precedence: the `conventions.md` marker (below) wins
  over detection.
- **The `conventions.md` marker is the editable override.** One line, an HTML
  comment so it is inert in rendered Markdown:
  `<!-- speccraft:test-command = "pytest -q" -->`. Grammar (pinned by test): parsed
  PER LINE with body `((?:\\.|[^"\\\n])*)` (a proper quoted string — an UNescaped
  interior quote cannot match → malformed → detection fallback); `\"`/`\\`
  unescape on read; empty value → treated as not-recorded → fallback; duplicate
  markers → FIRST wins; a command with quotes or shell operators round-trips
  verbatim. `/speccraft:init` seeds it from the detected stack via
  `commands/init.lib.sh::seed_conventions`, which PRESERVES an existing
  conventions.md byte-for-byte (idempotent) and writes a TODO + empty marker on an
  unknown stack — never a wrong default. Migration is opt-in: an existing repo
  keeps its old conventions.md until the user edits/removes it (re-init does not
  migrate).
- **Authoring prose stays stack-neutral, mechanically enforced.** A concrete
  language test command (`go test`, `cargo test`/`cargo nextest`, `pytest`, `npm
  test`/`npm run`, `jest`, `find … -name '*_test.go'`) in `agents/tdd-planner.md`
  or `commands/spec/{plan,implement,delegate}.md` is a VIOLATION unless it either
  sits under a labeled-example line (`^\s*(#+|>|-|\*)?\s*example\b`, case-
  insensitive) OR invokes `speccraft-state test-command`. This rigid
  labeled-example-or-`test-command` rule replaces subjective "mandate vs example"
  detection. Pinned by `Test_AuthoringProse_*` in
  `tools/internal/speccraft/authoring_prose_test.go`.
- **The shipped template purity guardrail is now executable.**
  `templates/speccraft/conventions.md` must contain no language-specific idiom
  (`fmt.Errorf`, `slog`, `^func Test`, `*_test.go`, PascalCase naming rules) and no
  `enforce:` regex bound to a language file glob. Pinned by
  `tools/internal/speccraft/template_purity_test.go` — promoting the guardrails
  "templates stay stack-agnostic" rule from advisory to a CI-visible check (spirit
  of spec 0033's fixture-shape guard).

## Bash (`hooks/`, `tests/e2e/`, `scripts/`)

- Every script starts with `#!/usr/bin/env bash` and `set -euo pipefail`.
- Use absolute paths derived from `${BASH_SOURCE[0]}`; never assume CWD.
- All filesystem writes to `.speccraft/` go through the `speccraft-state` binary — hooks do not edit `state.json` directly.
- Hooks emit Claude Code hook-protocol JSON on stdout and exit non-zero on guardrail violations.
- **`scripts/*.sh` and their sibling shell tests are NOT gated by `speccraft-guard` (introduced by spec 0021).** The guard's TDD red→green invariant applies only to the four supported source languages (Go, Python, Rust, JS/TS — see §"Dispatch by language"); it does not classify `.sh` files as production code. Editing or creating a shell script — including the create-file edit that introduces a brand-new script — therefore never triggers a TDD-gate block and never needs a `/speccraft:spec:override`. (Spec 0021's plan wrongly assumed each new-script create-file edit would hit the build-failure-is-not-RED case like a new Go symbol; it does not.) Shell work is still expected to follow the spec's own RED→GREEN discipline via sibling shell tests wired into `run_helper_unit_tests()`, but that discipline is author-enforced, not guard-enforced.

### Prove every negative assertion bites

Introduced by spec 0049, which hit three near-identical false-pass bugs in one
implementation — all the same shape: **an assertion that cannot fail.**

- **`! grep -q …` on its own line in a bats `@test` is INERT.** POSIX `set -e` is
  specified to ignore a command whose failure is negated by `!`, so the line never aborts
  the test and the `@test` passes on whatever its LAST line returns. Spec 0049's "the lib
  has no hand-rolled in-place edit" test passed while the lib still contained the
  forbidden token. Correct form:

  ```bash
  run grep -nE '<pattern>' "$LIB"
  [ "$status" -ne 0 ] || { echo "still present:"; echo "$output"; false; }
  ```

- **A `;` or `|| true` mid-chain discards every earlier assertion.** In `a && b ; c && d`
  the result of `a && b` is thrown away and the predicate reduces to `c && d`; `|| true`
  does the same thing more quietly, and in spec 0049 it neutralised the single most
  important check in the spec (that the GNU-only `sed` was gone from both libs). A
  `done:` predicate must be ONE `&&` chain — no `;`, no `|| true`.
- **The rule: after writing any negative assertion, temporarily reintroduce the thing it
  forbids, watch the check go red, then revert.** Cheap, and it caught all three. When a
  `done:` predicate disagrees with a test that supposedly checks the same thing, do not
  "fix" either until you know which one is lying — that divergence is how the inert
  `! grep -q` was found.
- **Why this is not a nit.** speccraft's durable wins are all mechanical; a mechanism
  that structurally cannot fail is worse than no mechanism, because it reports success
  and earns trust it has not got. That is the exact bug class spec 0049 exists to fix,
  reproduced in the tests *for* that fix.

### A sourced helper must not clobber the caller's EXIT trap

Introduced by spec 0052, found while implementing it.

A `trap … EXIT` inside a function in a **sourced** `*.lib.sh` REPLACES whatever the
caller had installed. There is one trap table per shell and `trap` has no "append"
form, so the caller's handler is destroyed silently.

- **Why this is the inert-assertion bug again.** Under bats, the harness's own EXIT
  handler is what reports a test's result. A helper that clobbers it makes a
  **FAILING test report nothing at all** — in spec 0052 one test vanished from the
  run rather than failing — so every assertion in any test that touches the helper
  becomes **inert**. Same class as `! grep -q` above, arriving through the shell's
  trap table instead of through `set -e`. A driver with its own cleanup simply loses
  it, and a round's temp dir then survives the process.
- **The rule.** Save the prior handler with `trap -p EXIT` before installing yours,
  and **re-fire it** from your handler. `trap -p` emits a re-evalable single-quoted
  word, so the unwrap must be quoting-safe rather than hopeful, and the re-fire must
  clear its own saved value first so it cannot recurse:

  ```bash
  _PRIOR_EXIT="$(trap -p EXIT)"
  trap '_my_cleanup; _fire_prior_exit' EXIT
  ```
- **A helper that installs a trap is not safe to call in a command substitution.**
  `d="$(make_tmpdir)"` installs the trap inside the substitution's subshell, which
  exits immediately and deletes the directory before the caller can use it. Such a
  helper therefore **sets a variable instead of echoing a path**, and says so in its
  header comment — there is no spelling of it that is safe in a subshell, so it does
  not offer one.
- **State the boundary you cannot cover.** `EXIT HUP INT TERM` is the coverable set;
  `SIGKILL` is not catchable, so `kill -9` leaves the artifact behind. Say that in
  the comment rather than implying total coverage.
- **Canonical reference.** `review_round_tmpdir` / `_review_fire_prior_exit` /
  `_review_round_cleanup` in `commands/spec/review.lib.sh` (spec 0052), pinned on a
  clean round and an interrupted one.

### A sourced lib must behave identically under bash and zsh — pinned by EXECUTING its function bodies in both

Introduced by spec 0054, found by the first cross-model review of its diff, 24
commits in. **zsh does not word-split an unquoted parameter expansion**, and a
`commands/**/*.lib.sh` is `source`d into the caller's shell — which on macOS is
zsh.

- **Sourcing is not the test.** `tests/hooks/lib-zsh-safety.bats` proved every
  review lib *sources* under zsh and had done so for three specs. Nothing had
  ever *executed* a function body there, and the bodies are where the shells
  disagree. Four defects shipped behind that gap, all macOS-fatal:
  - `$digest "$p"` holding `shasum -a 256` execs a command name containing a
    space, so every digest — the whole attestation chain and the tree snapshot —
    fails. Wrap the resolved primitive (`_review_digest_exec`).
  - `for x in $LIST` iterates **once**, with the whole list as one element. The
    tier table, the outcome tokens, the mode enum, the effort/model enums and the
    volatile set all answered "no" to everything. Chop with POSIX parameter
    expansion (`_review_list_has`), no subprocess.
  - `$RANDOM` is **inherited by a command-substitution subshell** under zsh, so
    `$$-$RANDOM` names collide, `mv` nests one directory inside the other and
    returns 0, and one caller's cleanup deletes the other's data. Take uniqueness
    from `mktemp -d` and refuse an existing final path before `mv`.
  - An `exec 9<&0` / `exec 9<&-` pair inside a function runs in the **caller**
    and closes its fd 9, taking an `exec 9>lock; flock 9` advisory lock with it.
    Redirect on the subshell (`<&0`), never on the caller.
  - **An unmatched glob is a FATAL error in zsh**, so `for entry in "$parent"/*`
    aborts the whole function when the pattern matches nothing. Spec 0055 found
    both of `review_round_sweep`'s loops this way, and the second
    (`"$parent"/.building-*`) is unmatched in the **normal** case — so under zsh
    the sweep reported published rounds and then **died**, reclaiming no
    abandoned builder and returning non-zero to its caller. Enumerate with
    `find` fed through a **here-doc**, so the loop body stays in the current
    shell, with `LC_ALL=C sort` preserving the glob's deterministic order.
    `review_subagent_active_list` already did exactly this, with a comment
    naming the hazard; the sweep violated the repo's own written rule twice.
    ⚠ **`|| true` does NOT rescue this.** `nomatch` kills the whole script, not
    just the function: a probe calling `f "$empty" || printf 'rc=%s\n' "$?"`
    printed the diagnostic and then **nothing** — neither the `rc=` nor a
    following marker. A `[ -e "$d" ] || continue` guard inside the loop is the
    **bash-only** defence (bash leaves the unmatched glob as one literal
    element) and under zsh never runs at all, so its presence is the MARKER of
    this bug rather than a fix for it.
  - **A re-declared `local` inside a loop PRINTS to stdout under zsh** (spec
    0055, a class nobody predicted). `zsh`'s `typeset` echoes an
    already-declared parameter, so `review_reviewers_table_valid` emitted
    `row='| codex | … |'` as its return value from the second iteration onward
    and the caller read that as the verdict instead of `ok`. **Declare every
    `local` once, at the top of the function; never re-declare one inside a
    loop.** Mechanism, confirmed directly rather than inferred:
    `zsh -c 'f() { local a; a=1; local a; a=2; }; echo "[$(f)]"'` prints
    `[a=1]`, bash prints `[]`.
- **The pin:** a parity harness that runs the same script under both shells and
  compares the outputs, with **two self-check rows** — one proving the harness
  detects a genuine difference, one proving it agrees on a stable probe — without
  which the whole file passes vacuously. zsh is **required**, never
  silent-skipped (specs 0029/0030's rule).
- **Parity covers every helper a spec TOUCHES, not only the ones it adds (spec
  0055).** Both of `review_round_sweep`'s fatal globs were in a function the
  spec was already modifying for another reason, and **1,200 green bats rows
  could not see either defect, because bats runs under bash.** The parity rows
  are the only thing in the suite that would ever have caught them. A manual
  zsh exercise recorded in `tasks.md` is **not** the same as a committed row,
  and the review round was right to say so.
- **The oracle is RUNNING the function, not reading it (spec 0055).** A
  generalisation sweep for the re-declared-`local` class reported seven further
  hits and **all seven were artifacts**: `consolidate.lib.sh`'s `want` at
  `:250`/`:272` sits in **mutually exclusive `case` arms**, so no execution path
  declares it twice. Proved by driving `consolidate_apply_delta` through all
  four arms under both shells — stdout empty, rc identical, eight runs. An awk
  tokeniser that ignores `case` arms over-reports; do not act on a static sweep
  of a shell file without executing the paths it names.
- **A rejected fix, recorded so it is not re-proposed.** The padded
  `case " $list " in *" $item "*)` idiom is wrong here: the item lands on the
  **pattern** side, so a glob character matches more than itself, and it already
  accepted `model = "opus sonnet"` as one valid model because that is a
  contiguous substring of the enum list.
- **The honest limit.** A parity test **cannot** catch a defect both shells share.
  `review_tree_snapshot` returned `sort`'s exit status with git's errors
  discarded, so outside a work tree the snapshot was empty AND successful — and
  two empty snapshots compare equal, so the before/after check passed while
  detecting nothing. That needed its own row. Parity is additive coverage, not a
  substitute for checking the status of the command that produces the data.

### A helper's PROCEED token is never a recordable outcome

Introduced by spec 0054, round 8. `review_budget_check` and
`review_subagent_preflight` echo `ok` to mean "continue"; `review_subagent_collect`
adopted the same shape, and the runbook **recorded** `ok` into the outcomes file.
That file is read as `<agent> <outcome> <rest>` against a closed outcome
vocabulary, so a recorded `ok` hit the unknown-token arm and **aborted the whole
round with exit 2 at its first predicate**. Every successful subagent round died,
and no test saw it because both helpers were individually correct.

- **The rule.** A proceed signal and an outcome vocabulary are two namespaces. A
  caller **branches** on `ok`; it never stores it. If a helper's output can be
  either, the caller's first act is to discriminate.
- **The structural half.** Give the outcome vocabulary a registered table and
  scan it in **both** directions: every token the libs emit must be registered,
  and every registered token must be emitted somewhere
  (`REVIEW_FAILURE_REASONS` + `review_failure_reason_known`). Without the first
  half, nothing can tell a new reason from a **typo** of an existing one — and a
  typo'd reason is recorded, classified as a non-verdict, and reported to the
  operator as if it meant something. Without the second half, a registered token
  nothing emits is either dead vocabulary or a sign the emitting path was lost in
  a refactor, and either way the operator can never see it.

### A status-bearing helper read through a substitution has had its status discarded

Introduced by spec 0054, rounds 8 and 9, which hit four variants of one shape:
**a failure that is structurally invisible to its caller.**

- **`printf 'x: %s\n' "$(helper)"` throws away `helper`'s exit status.** The
  vendor flag was printed this way, so a helper exiting 2 produced
  `single_vendor_approval: ` with an empty value and rc 0 — a failure reported as
  success. Assign first (`v="$(helper)" || return $?`), then print.
- **`grep -c` prints `0` AND exits 1,** so a `grep -c … || printf '0'` fallback
  runs *as well*, printing `0` twice.
- **In POSIX awk, `exit` inside a main rule still runs `END`** — a parser that
  printed its value in both places printed it twice.
- **`[ "$x" -gt "$y" ]` on a non-integer exits 2, which `if` reads as FALSE.** A
  malformed completion stamp therefore admitted a late verdict as on time;
  validate the integer explicitly, as the sibling helper already did.
- **The ordering corollary: resolve every failable value BEFORE the first durable
  write.** `review_finalize_round` resolved the vendor flag *after* promoting the
  snapshot and stamping the fingerprint, so one unresolvable agent left both
  written and then returned 2 — a partially committed round that reads as a
  failed one. Durable writes go last, after everything that can refuse has
  refused.

### An `awk` range must not use an interval in its END pattern, and `awk` closes a range on its own start line

Introduced by spec 0054's first CI run, from a test this spec wrote —
`awk '/[Tt]imeout .*protocol/,/^#{2,3} /'` — two bugs that compose into a silent
one.

- **mawk does not implement interval expressions** (this devcontainer's awk, and
  Debian's default), so the end pattern matched **nothing**, the range ran to EOF,
  and the count happened to come out plausible. Spec 0050 already recorded the
  interval trap for `awk`; this is the same trap inside a range.
- **An awk that DOES implement intervals closed the range on its own START
  line**, because the section header matched `^#{2,3} ` too. `sed` ranges never
  close on the start line. So one expression meant "the whole file" on one
  platform and "one line" on the other, and neither was the section intended.
- **Use `sed -n '/start/,/^## [0-9]/p'`** — no interval needed, and no
  start-line closure — and check the extraction is non-empty, so an empty result
  is a named failure rather than an errexit abort inside an unrelated pipeline
  (`grep -c` printing 0 and exiting 1 made the error name the whole pipeline).
- **The guard is scoped to the COMBINATION** (an awk range whose end pattern is
  an interval) in `tests-portability-sweep.bats`, deliberately narrow: the
  guard's own forbidden fixtures and spec 0052's mawk-behaviour proof legitimately
  contain non-range intervals, and narrowing the pattern is what keeps the rule
  free of an exemption list. `portability-guard.bats` excludes `tests/` by design,
  so this class can only be caught by the sweep.

### bats authoring: derived paths in `setup()`, and assert on a field, not on `$output`

Introduced by spec 0052, which shipped both halves as defects before catching them.

- **A derived path at bats FILE SCOPE expands before `setup()` runs.** A top-level
  `RESP="$FIX/responses"` is evaluated when bats sources the file, when `$FIX` is
  still empty — yielding the literal `/responses`. In spec 0052 that left **11 tests**
  asserting against a path that could not exist. Every path derived from a variable
  `setup()` assigns must itself be assigned **in `setup()`**. File scope is for
  literals only.
- **Never compare a value to the whole of `$output`.** bats merges **stderr into
  `$output`**, so `[ "$output" = "refuse:argv-limit" ]` passes until the helper
  legitimately writes a diagnostic to stderr, and then fails for a reason that has
  nothing to do with the behavior under test. Extract the field you mean — a specific
  line, a `grep -o`, `${lines[0]}` — or capture the streams separately. A helper's
  contract is "this value on stdout", not "this and nothing else anywhere".
- **Why both are here rather than in the spec's changelog.** Each produces a test that
  passes or fails for a reason unrelated to the assertion, which is the property
  §"Prove every negative assertion bites" exists to deny — the same family, one layer
  down, in the harness rather than the predicate.

#### A shared test stub lives in `tests/hooks/stubs/<name>.sh`, never in a heredoc

Introduced by spec 0055, which extracted a 61-line stub `node` from a heredoc in
one `.bats` file after three rows needed it.

- **Why a file.** A heredoc in one `.bats` file is reachable from exactly one
  `.bats` file, so the second caller copies it and the two drift — the same
  drift class as a contract stated in two markdown files. Verify the extraction
  is byte-identical to the heredoc it replaces before trusting it.
- **`stubs/`, not `fixtures/`.** `tests-portability-sweep.bats` exempts
  `fixtures/` as inert data, and a stub is **executed**, so a GNU-only form
  inside one placed under `fixtures/` would be invisible. Keep it POSIX and
  check it parses under `sh -n`, `bash -n` **and** `zsh -n`.
- **Plant it with `rm -f` then `cp`, never a symlink.** A test harness may
  already have left a symlink at that path pointing into the **working tree**,
  so copying through it overwrites a tracked file; and a copy means a row that
  chmods or truncates its own stub cannot damage the shared one.
- **Guard the extraction with a PREMISE row, because the dangerous direction is
  silent.** If a later "two nearly identical stubs" cleanup repointed the
  constant at the simpler stub, every row would still pass while testing
  nothing. Assert existence, the `+x` bit, path distinctness — and then the
  property **behaviourally** (a job written under one `--cwd` is refused under
  another *and still answered under the first*), since a byte comparison would
  pass on two different stubs that are both wrong.

### A byte-exactness contract measures a FILE, never a command substitution

Introduced by spec 0052.

When a contract is "the bytes measured are the bytes sent" (or written, or hashed),
the bytes must live in a **file** for the whole transaction. `x="$(producer)"`
**strips every trailing newline**, so a count taken from the variable describes bytes
nobody ever sends, and the divergence is invisible — both numbers look plausible.

- **Redirect, never capture.** The producer emits to **stdout**; the driver redirects
  that stream **once** into a single artifact; the measurement and the dispatch both
  read **that artifact**. Then measured-equals-dispatched holds by construction rather
  than by convention.
- **The strip recurs one step later.** Reading the artifact back into a variable for
  an argv-style call re-introduces the identical defect at the file→argv boundary. Use
  a byte-preserving read — `IFS= read -r -d '' VAR < "$f" || true` (it returns non-zero
  at EOF while still assigning, which is why the failure is tolerated) — and pin it
  with a round-trip digest over fixtures ending in one newline, several newlines, and
  none.
- **Refuse a second materialization where it can be checked.** The writer errors if
  the artifact already exists, and creation is logged at **named seams** so "exactly
  one copy per round" is assertable. An unbounded "no copy anywhere on the filesystem"
  check would be the vacuous negative this repo keeps shipping.
- **State the representability domain.** POSIX argv cannot carry a NUL, so a
  byte-exact argv claim is unimplementable for NUL-bearing input: refuse it
  pre-dispatch with a diagnostic that names **which** of NUL / invalid-UTF-8 failed,
  and run counting and extraction under `LC_ALL=C` so two hosts with different locales
  cannot derive different bytes from the same input.
- **Canonical reference.** `review_materialize_payload`, `review_dispatch_bytes`,
  `review_payload_representable`, `review_seam_single_creation` in
  `commands/spec/review.lib.sh` (spec 0052).

### PreToolUse hook tool enumeration

Introduced by spec 0012.

When a hook in `hooks/` gates behavior on the Claude Code tool name (e.g. `tool_name` from the PreToolUse envelope), the gated set is declared in **one** shell variable inside the hook script (current canonical form: `GATED_TOOLS="Edit Write MultiEdit NotebookEdit"` in `hooks/pre-tool-use.sh`). Two paired-update rules:

- **`hooks/hooks.json` matcher must be extended in lockstep.** The matcher regex in `hooks.json` controls which tool names Claude Code routes to the hook in the first place. A tool name listed in `GATED_TOOLS` but missing from the matcher is unreachable — the hook never sees it and the guardrail silently doesn't fire. Verify by reading both files together when changing either. Pair the `PreToolUse` and `PostToolUse` matchers too if the tool name needs to surface in both phases.
- **One-line change.** Adding a future write-tool name (e.g. a hypothetical `BulkEdit`) is a one-line change in two places: append to `GATED_TOOLS` in the hook source, extend the pipe-separated matcher regex in `hooks.json`. Anything more is a smell — refactor before extending.

Coverage assertion: `tests/hooks/pre-tool-use-state-guard.bats` exercises one case per gated tool name so a missing matcher extension fails at test time, not silently at runtime.

**The enumeration is paired on the Go side too (spec 0048).** `var gatedWriteTools`
in `tools/cmd/speccraft-guard/main.go` is the single source for the gated tool set,
and it has FOUR consumers: `applyEdit`'s switch, the `hooks.json` **PreToolUse**
matcher, the `hooks.json` **PostToolUse** matcher, and `GATED_TOOLS` in
`hooks/pre-tool-use.sh`. Nothing but a test connects them, and adding a tool to some
but not all fails in the worst way — the hook never fires for the new tool, so every
guard rule quietly stops applying to edits made with it: no error, no output, just an
unguarded write path.

**Corollary — a write that does not go through a gated TOOL is not gated at all.**
The hook only ever sees `Edit`/`Write`/`MultiEdit`/`NotebookEdit`. A file written by
**shell** — `cat > file <<'EOF'`, `printf >`, `cp`, `git checkout` — never reaches
`speccraft-guard`, so a test file created that way registers **zero** red candidates,
and the paired production edit is then refused with "no failing test observed" for a
reason that has nothing to do with the test's content. Author every decisive RED with
the Edit tool; if a test file was created by shell, re-touch it with an Edit that ADDS
a test before the gated production edit. This is a property of the hook boundary, not
a sanctioned bypass: the gate exists to be satisfied, and `/speccraft:spec:override`
is the recorded path when it cannot be.

### E2E language-fixture pattern (`tests/e2e/<lang>_cycle.sh`)

Introduced by spec 0005 (Rust) and codified by spec 0007 (Python). Every supported language has a self-contained Bash fixture script in `tests/e2e/` that drives `speccraft-guard` against a representative project layout through the Claude Code PreToolUse hook flow.

- **File location and naming.** `tests/e2e/<lang>_cycle.sh` (e.g. `rust_inline_cycle.sh`, `rust_integration_cycle.sh`, `python_cycle.sh`). Marked executable. `#!/usr/bin/env bash` + `set -euo pipefail` per the general Bash convention above.
- **Hermetic work dir.** Create `WORK="$(mktemp -d -t <lang>-cycle.XXXXXX)"` and register `trap cleanup EXIT` with a `KEEP_E2E=1` escape hatch. Build any binaries the fixture needs (`speccraft-guard`, `speccraft-state`) into `$WORK`, not into the source tree.
- **Hook protocol.** Drive `speccraft-guard pre-tool-use` via JSON on stdin matching the Claude Code hook envelope (`tool_name`, `tool_input.file_path`, `cwd`). Factor a `hook_input(path)` helper to keep assertion blocks short.
- **Exit-code convention.** `fail()` exits 2 (assertion failure), distinct from setup failures (exit 1) and the script's own success (exit 0). Matches `tests/e2e/run.sh`'s expectations.
- **Progress output.** Use a `note()` helper for intra-scenario progress lines (indented two spaces) and a top-level `echo "==> ..."` for scenario headers, mirroring `rust_inline_cycle.sh` and `python_cycle.sh`.
- **Invocation from `run.sh`.** Each fixture is invoked from `tests/e2e/run.sh` in a hermetic subshell — `( bash "$RUST_E2E_DIR/<lang>_cycle.sh" ) || fail "<lang>_cycle.sh failed"` — so fixture-local `cd` and env mutations cannot leak into later steps. The step counter (`[N/M]`) is updated in the same edit that adds a new fixture.

### A Write payload in ANY e2e fixture uses `content`, never `new_string`

Introduced by spec 0033 (generalizing spec 0031's Go-only AC5 static guard to shell
fixtures).

A fixture that drives `speccraft-guard` with a `{"tool_name":"Write"}` envelope models
what the Write TOOL actually sends: the file's content in `content`, NEVER in
`new_string` (that is the Edit tool's field). A Write payload carrying `new_string`
mis-simulates the tool — post spec 0031 the guard reads `content` for a Write, so the
`new_string` content is dropped, the just-added test is empty, and the guard wrongly
does not reject. This invariant holds unconditionally (a Write's `tool_input` must never
contain `new_string`, even if `content` is also present) and applies to BOTH Go fixtures
and `tests/e2e/*.sh`.

- **Why the generalization.** Spec 0031 pinned this only over Go test files
  (`Test_NoWriteHelperSetsNewStringWithoutContent`), so `rust_integration_cycle.sh` — a
  shell fixture with the identical bug — slipped through and broke CI. Spec 0033 extended
  the guard to shell fixtures.
- **Pinned by** `Test_E2EFixtures_NoWritePayloadUsesNewString` in
  `tools/internal/speccraft/e2e_fixture_shape_test.go`: it scans every `tests/e2e/*.sh`,
  segments each file on the literal `"tool_name"`, and for any segment whose tool-name is
  `Write` asserts that one envelope contains no `new_string`. Association is per-envelope
  (up to the next `"tool_name"`), NOT a repo-wide proximity grep, so a Write block
  followed by an unrelated Edit block does not false-positive. It runs in the normal
  `go test ./...` job, so it is CI-visible at zero credit cost.
- **Pinning a credit-gated leg's imperative wording, credit-free.** The same test file
  also carries `Test_ConsolidateDeclineLeg_ImperativePrompt`, which reads the LIVE
  `[cons 1/3]` decline prompt out of `spec_consolidate.sh` (anchored on its log filename)
  and asserts it pins the three terminal actions (write the marker; do NOT move the
  directory; act WITHOUT asking). This makes the spec-0029 "APPLY, not propose-and-wait"
  wording requirement deterministic without a model run — the credit-gated
  marker-exists/dir-unmoved post-condition remains the behavioral backstop. It is the
  "assertion meta-test reads run.sh's live predicate" pattern applied to a credit-gated
  PROMPT rather than an assertion.

### Reset state between scenarios

Introduced by spec 0007.

- When a single fixture script exercises multiple acceptance criteria that share the same project directory, the script must reset session state between scenarios so earlier mutations to `state.json` (e.g. `EditedTestFiles`) do not silently mask later reject assertions. The canonical form is a `reset_state()` (or `reset_session()`) helper that rewrites `.speccraft/state.json` from a literal JSON template with empty `edited_test_files` / `edited_prod_files`. See `python_cycle.sh::reset_state` and the equivalent in the Rust fixtures for reference implementations.

### E2E assertion predicates: structural over content

Introduced by spec 0014.

When an e2e assertion verifies that a model-driven step happened — memory-keeper applied an ADR, spec-author wrote a plan, the planner emitted a `## Risk` section, the close hook updated the changelog, etc. — the predicate must target a STRUCTURAL signal the agent's contract guarantees, not a CONTENT signal the agent's free-text choice happens to produce.

- **Structural signal examples (good).** A dated ADR-header line shape (`^## 20[0-9]{2}-[0-9]{2}-[0-9]{2}`), a YAML frontmatter key being present, a status field having a specific enumerated value, a JSON field being absent vs `null`, a file existing. These are pinned by the agent's prompt/template, not by the model's word choice.
- **Content signal examples (bad).** A specific feature-named keyword (the spec title's main noun, a function name from the test fixture), a specific ADR title phrasing, the literal word the user happened to type in the spec's "Why" section. These are the model's free-text choice and will be wrong on the random-seed days the model picks a different phrasing.
- **Why this rule matters.** Three consecutive CI attempts on commit `ed3fe24` (spec 0014's pre-fix baseline) failed identically because the `tests/e2e/run.sh:278` assertion grepped `history.md` for the literal word `farewell` — which lives in the test-spec title and only ends up in `history.md` if memory-keeper happens to pick a feature-named ADR title. On the failing attempts, memory-keeper picked design-rationale titles like *"Defer stdout-capture testing for main()"* that never mention the feature. The previous "green" run on `9c1330d` was the same flake getting lucky.
- **Wrong layer to fix.** Tightening the agent's prompt to make titles feature-deterministic is much larger and indirect — it changes the agent's surface semantics for every spec. Tightening the assertion is bounded and correct: the e2e contract is verifying *that memory-keeper's output was applied*, and the deterministic signal for that is the dated ADR header memory-keeper's documented format guarantees, not the title content the model chose.
- **When in doubt.** If you cannot point to a literal in the agent's prompt, template, or output-format documentation that pins the string you want to grep for, the string is a content signal, not a structural one. Pick a different predicate.

### Shared assertion helpers via `tests/e2e/lib.sh` ("exact predicate" invariant)

Introduced by spec 0014.

When a sibling fixture under `tests/e2e/` needs to exercise the *same predicate* `tests/e2e/run.sh` uses (e.g. to pin the predicate's shape against synthetic inputs without running the full lifecycle), the assertion helpers MUST be extracted to `tests/e2e/lib.sh` and both `run.sh` and the fixture MUST `source` it. The two non-acceptable alternatives:

- **Naive `source tests/e2e/run.sh`.** `run.sh` executes at body level — sourcing it runs the entire harness, including the throwaway-repo creation and the `claude -p` invocations.
- **Duplicating helper definitions in the fixture.** Invites drift the moment one site's helper changes semantics; the fixture's "exact predicate" invariant collapses silently.

The `lib.sh` extraction is the only path that keeps the predicate provably identical without restructuring `run.sh`.

- **Shape.** `tests/e2e/lib.sh` carries `#!/usr/bin/env bash` + `set -euo pipefail` per the general Bash convention (defensive — the file is sourced, but the shebang documents intent and the strict-mode flags become active in the sourcing shell if not already set). Helpers are pure functions: `fail`, `pass`, `exists`, `contains` (fixed-string, `grep -qF`), `contains_regex` (extended regex, `grep -qE`), `status_is`. New helpers added there, not in `run.sh`.
- **`fail()` must be `set -u`-safe when called from fixture context.** `run.sh`'s `fail()` reads `$LAST_LOG` / `$LOG_DIR` to dump the most recent `claude -p` log; fixtures don't set those. The shared `fail()` guards its log-cat block with `${VAR:-}` default-empty expansion on every variable reference so calling it from a fixture context is safe under `set -u`.
- **Sibling, not flag.** When a new assertion shape is needed, add a sibling helper (e.g. `contains_regex` next to `contains`) rather than overloading an existing helper with a mode flag. Call sites declare predicate type explicitly at the call site; existing callers' semantics are not touched.
- **Sibling fixtures source `lib.sh` directly.** Compute `LIB_DIR` from `${BASH_SOURCE[0]}` per the existing Bash convention and `source "$LIB_DIR/lib.sh"`. Wire the fixture into a sibling `run_helper_unit_tests()` (not `run_language_fixtures()` — that name describes language-cycle fixtures specifically). Helper-first ordering in dispatch is preferred: a helper regression should fail before the language cycles or `claude -p` steps consume budget.
- **Canonical reference.** `tests/e2e/lib.sh` + `tests/e2e/contains_adr_assertion_test.sh` (spec 0014). Both files document the load-bearing constraints inline.

#### Assertion meta-test reads run.sh's LIVE predicate

Introduced by spec 0014, codified as a named pattern by spec 0020 (its second use).

When a `claude -p` step's assertion in `tests/e2e/run.sh` is itself worth pinning — because the predicate must tolerate the model's free-text phrasing while still matching the deterministic marker the command emits — write a sibling meta-test under `tests/e2e/` that **reads run.sh's live assertion at runtime**, never a hardcoded copy of it.

- **Anchor on the log filename, require exactly one match.** Locate the assertion by grepping run.sh for the step's log filename (e.g. `06-revise-noop.log`); fail the meta-test unless exactly one matching line is found, so a future run.sh edit that moves or duplicates the assertion is caught rather than silently passing against a stale copy.
- **Extract the pattern from that line; do not duplicate it.** Pull run.sh's actual regex out of the matched line and assert it against synthetic inputs — both positive (the deterministic command marker plus the model paraphrases it must tolerate) and negative (an unrelated real-change line it must reject). Because the meta-test reads the live pattern, the assertion-under-test and the meta-test cannot silently diverge — which is the spec-0014 "exact predicate" invariant applied to a regex predicate rather than a sourced helper.
- **Wire into `run_helper_unit_tests()`.** This runs in BOTH the credit-free `--language-only` path and the full lifecycle path, so the meta-test is a real close gate at zero API cost — the deterministic complement to the credit-gated, nondeterministic `claude -p` step it pins.
- **Canonical references.** `tests/e2e/contains_adr_assertion_test.sh` (spec 0014, pins the `history.md` ADR-header predicate) and `tests/e2e/revise_noop_assertion_test.sh` (spec 0020, pins the revise no-op `contains_regex` predicate). Both source `lib.sh` and read run.sh inline.

### Credit-gated e2e fixtures are SOURCED into run.sh, not subshelled

Introduced by spec 0022.

The language-fixture pattern above runs each fixture in a hermetic subshell — `( bash "$E2E_DIR/<lang>_cycle.sh" )` — because those fixtures only need `speccraft-guard` and build their own binaries; they never touch `claude`. A fixture that must actually drive `claude -p` (e.g. to exercise a command body end-to-end) CANNOT use that form: `run_claude`, `$LOG_DIR`, and `$CLAUDE_BIN` are defined at body scope in `run.sh` and a `bash <file>` subshell starts a fresh process that does not inherit them.

- **Define a function, source the file, call it in the lifecycle.** Such a fixture carries `#!/usr/bin/env bash` + `set -euo pipefail` and defines ONE entry function (plus any pure helpers) with NO top-level side effects — sourcing it only defines symbols. `run.sh` adds a `source "$E2E_DIR/<fixture>.sh"` near the top (right after `source lib.sh`, so the lib predicates the fixture uses are already defined) and invokes the entry function inside the credit-gated lifecycle path, AFTER `[10/13] spec:close`. It is therefore skipped under `--language-only` (which short-circuits before the lifecycle) — correct, because it needs credits.
- **Guard the coupling.** The entry function asserts its host contract up front: `command -v run_claude >/dev/null 2>&1 || fail "<fixture> must be sourced by run.sh (run_claude undefined)"`. This turns "ran the fixture standalone by mistake" into a clear message instead of an opaque unbound-variable error.
- **Reuse the initialized repo; structural predicates only.** The fixture runs in `$TEST_ROOT` (already `init`-ed by the lifecycle), so it doesn't re-pay for `/speccraft:init`. It asserts only STRUCTURAL signals (frontmatter key present/absent, a state lane's `jq` value, a dated-ADR header shape, a file byte-unchanged via `cmp -s`) per the structural-over-content rule — never grep model prose. Pure sub-helpers (e.g. `section_nonempty`, which checks a `## Header` is followed by a non-blank, non-`<placeholder>` line) are unit-checkable without credits.
- **Canonical references.** `tests/e2e/pm_to_spec_bridge.sh` (spec 0022, AC5 — the `spec:new --from`/`informed-by` bridge) and `tests/e2e/arch_close_memory.sh` (spec 0022, AC4/AC6 — `arch:close` memory-keeper routing + lane independence). Both are sourced at the top of `run.sh` and called as steps `[10b/13]`/`[10c/13]`. `tests/e2e/history_compact.sh` (spec 0024) follows the same pattern at `[10d/13]`.

### A credit-gated e2e leg must instruct the model to APPLY, not propose-and-wait

Introduced by spec 0029.

A SOURCED e2e leg drives `claude -p` NON-interactively — there is no human to reply. A `run_claude` prompt phrased as a proposal ("propose and, on confirm, do X … Confirm.") makes the model present a plan and STOP, waiting for a confirmation that never comes; the side effect the leg asserts on (a created file, a moved dir) never happens and the leg fails — even though the model's reasoning was correct. Phrase the leg's prompt as a single-shot IMPERATIVE that both decides and acts: "Approve and APPLY … now (do not wait for a separate confirmation) … `<explicit terminal writes>`." Mirror an existing passing confirm leg's wording verbatim where possible.

- This is the `run.sh`-imperative corollary of the "structural over content / model phrasing at the assertion layer" lineage (specs 0014/0017/0020): don't trust the model to volunteer the terminal action — instruct it.
- Confirm-GATING is a separate property pinned by a DECLINE leg (e.g. "DECLINE it — do not apply"); an APPLY leg and a DECLINE leg are different tests, not the same prompt reused.
- **Canonical reference.** `tests/e2e/spec_consolidate.sh` — the `[cons 2/3]` confirm leg ("Approve … fold … archive … move …") and the spec-0029 AC6 leg, which first failed in CI with proposal-style wording ("propose and, on confirm … Confirm.") and was fixed to the imperative "Approve and APPLY … now" form (commit `ddf38da`).

### Expose the deterministic SEED of a model heuristic at the cheap layer

Introduced by spec 0024.

When a feature is "model-driven but partly deterministic" — a heuristic that proposes something a human confirms (supersession detection, grouping, candidate matching) — split it so the **deterministic seed** lives in the bats/Go layer and only the genuinely fuzzy part (prose, semantic grouping) is left to the model + e2e tier. Don't punt the whole heuristic to "model behavior, structural-check-only."

- **Why.** A cross-model review (spec 0024, round 1) flagged that "supersession detection is a model step" gave the proposal *no deterministic test surface*. Extracting `history_supersession_seed` (explicit `supersedes:` markers + in-body `spec NNNN` cross-references, out-of-window only) moved the candidate-extraction logic to `tests/hooks/history-compact.bats` — pinned cheaply and exactly — while the model only does the thematic grouping/prose. The e2e then asserts the *seeded* outcome structurally (a `Supersedes:` line appears) rather than hoping the model invents one.
- **Test surface follows.** The seed is unit-tested at the deterministic tier (named RED→GREEN cases: from-explicit-marker, from-xref, window-entries-never-emitted, empty-without-signal); the model tier only has to honor a seed it's handed. This is the spec-0022 deterministic/model AC split applied *within* a single heuristic.
- **Canonical reference.** `history_supersession_seed` in `commands/history/compact.lib.sh` + its bats cases (spec 0024).

### Pin a credit-gated fixture's deterministic precondition at the credit-free layer

Introduced by spec 0028 (the distilled lesson of the 0025 → 0027 → 0028 lineage — three consecutive fixture bugs that surfaced only on real credit-gated runs).

When a credit-gated e2e fixture's correctness hinges on a DETERMINISTIC PRECONDITION — the arrangement of inputs the model is then asked to act on (e.g. the spec-consolidation fixture's per-leg backfill candidate set / corpus arrangement) — that precondition is pure, testable logic and MUST NOT be left to surface only on a credit-gated lifecycle run. Pin it twice:

- **A credit-free bats meta-test that RECONSTRUCTS the exact arrangement.** Build the same inputs the fixture builds (mirror the spec's corpus/state table exactly — the bats cases should literally BE the table) and assert the deterministic helper's output equals the intended result. This catches a fixture-SEEDING/arrangement regression — not just library-logic drift — on every CI bats job, at zero credits, where the original bug class would have been caught before any credit-gated run. Include the inverse/regression case (the exact failing arrangement, reproduced cheaply). This is the primary cycle-breaker.
- **A LOAD-BEARING in-fixture direct-invocation runtime guard.** Immediately before each model-driven step, invoke the same deterministic helper DIRECTLY on the LIVE corpus (`helper "$PWD"`) and assert it equals the intended value — never parse model logs/prose for this. This is the ONLY check that verifies the LIVE arrangement the fixture actually built matches the intended one (the bats meta-test verifies the helper on SYNTHETIC inputs; a synthetic test cannot prove the live fixture builds those inputs). It turns a seeding/ordering drift into a fast, NAMED failure at the top of the offending step rather than a confusing downstream failure. Mark it as NOT redundant-with-the-bats-test so a future cleanup does not delete it as "duplicate coverage."

Prefer LAZY arrangement (build each step's precondition immediately before that step, let each step self-remove its own input) over pre-arrange-and-undo: the fragile undo/reset step between cases is exactly where the next latent bug hides.

This is the spec-0014 "structural over content" and spec-0024 "deterministic seed at the cheap layer" discipline applied to a fixture's PRECONDITION rather than its assertion or a model heuristic. Canonical reference: `tests/hooks/spec-consolidate.bats`'s four spec-0028 arrangement cases (the executable per-leg corpus-state table + the skip-excludes-target regression) plus the per-leg `consolidate_backfill_candidates "$PWD"` guard in `tests/e2e/spec_consolidate.sh`.

### Sourceable command helpers: `commands/<group>/<name>.lib.sh` colocation

Introduced by spec 0015.

When a slash command under `commands/<group>/<name>.md` needs Bash logic complex enough to deserve unit tests — preflight gates, file-shape parsing, snapshot/diff, multi-step state transitions — extract the helpers into a sibling `commands/<group>/<name>.lib.sh` colocated with the `.md` body. The `.md` command sources the lib at runtime; the bats suite under `tests/hooks/<name>.bats` sources the same file at test time.

- **Shape.** `#!/usr/bin/env bash` + `set -euo pipefail` per the general Bash convention. Every helper is a pure function — no top-level side effects, no top-level `cd`, no global state mutations at source time. Sourcing the file from bats must be a no-op other than defining functions and any read-only constants. Functions emit human-readable errors on stderr (typically via a central `<name>_error()` envelope) and reserve stdout for structured output (drift items, diff signals, identifier tokens).
- **Runtime sourcing.** From the `.md` body, resolve the plugin root once via the binary, then source through it: `PLUGIN_ROOT="$(speccraft-state plugin-root)"` then `source "$PLUGIN_ROOT/commands/<group>/<name>.lib.sh"`. Do **not** use `$CLAUDE_PLUGIN_ROOT` here — it is only reliably exported to hook subprocesses, not to the bash a slash command runs, and in the field it has resolved to the plugins *parent* directory (spec 0030). `speccraft-state` is reachable bare because the plugin's `bin/` is on `PATH`; `speccraft-state plugin-root` derives the install dir from the binary's own location. The command body then becomes a thin driver that calls named functions in order, each independently testable from bats.
- **Test sourcing.** From the bats file: `source "$PLUGIN_DIR/commands/<group>/<name>.lib.sh"` in `setup()`. Because every helper is pure, the bats harness exercises each function in isolation with seeded fixtures — preflight error paths, identifier extraction, frontmatter integrity, snapshot diff, archive renames — at zero credit cost. Agent-dependent ACs stay in `tests/e2e/run.sh` (credit-gated); helper-mechanics ACs come back to the cheap bats layer.
- **Why this rule matters.** Before spec 0015, `commands/spec/*` was Markdown-only — every command's mechanism prose was un-unit-testable shell embedded inside an instructions document. Spec 0015's `revise` introduced 13 distinct preflight + parsing + diff + archive helpers; pushing AC1's three status sub-cases plus AC9/AC10 (preflight error paths) into the credit-gated lifecycle job would have cost a real budget for what is purely deterministic Bash. Extracting to `revise.lib.sh` made 53 bats tests possible at zero credit cost, and the pure-function discipline is what makes those tests trivial to author — `setup()` seeds a fixture, the `@test` body sources the lib and calls one helper, the assertion checks stdout/stderr/exit. No mocks, no harness.
- **Pairing with the e2e layer.** The bats layer covers helper mechanics; the e2e layer covers the agent-dependent integration. The split is the same as the spec-0014 "structural over content" rule generalised to layer: bats can verify "helper X returns Y for input Z" because that's deterministic; only the e2e layer can verify "the spec-reviser agent emitted `^Q-DRIFT:` on a real-change revise" because that's model-driven. Pick the cheap layer first; only escalate ACs that genuinely need `claude -p`.
- **Canonical reference.** `commands/spec/revise.lib.sh` (574 lines, 13 helpers + `revise_error()` envelope) + `tests/hooks/spec-revise-preflight.bats` (933 lines, 53 tests covering every helper in isolation). Both files document the pure-function constraint inline; the lib's header comment names the bats file as the test oracle.

Sibling to the existing E2E language-fixture pattern and the verify.sh grep oracle: language fixtures exercise `speccraft-guard` against representative project layouts, `verify.sh` exercises documentation specs, and `commands/<group>/<name>.lib.sh` + bats exercises command-mechanism shell.

#### A command lib MAY source another command's lib to reuse a parser

Introduced by spec 0025.

A `commands/<group>/<name>.lib.sh` helper sourced by more than one command (or by a
command plus its bats suite) MAY itself `source` ANOTHER command's `.lib.sh` to reuse
a pure parser/helper rather than duplicating it. This is an explicit, deliberate
cross-spec coupling — not accidental import — and carries two obligations:

- **The reused symbols must be pure** (the colocation pure-function discipline above),
  so sourcing the upstream lib is a no-op beyond defining functions. The downstream
  lib computes the upstream path relative to `${BASH_SOURCE[0]}` (e.g.
  `source "$_X_LIB_DIR/../<group>/<other>.lib.sh"`), never an absolute or CWD-relative
  path.
- **A bats test sources BOTH libs and asserts the shared parser's output**, so the
  coupling is pinned: if the upstream parser's contract changes, the downstream test
  fails rather than the reuse drifting silently.

Canonical reference: `commands/spec/consolidate.lib.sh` (spec 0025) sources
`commands/history/compact.lib.sh` (spec 0024) to reuse `history_parse_entries` /
`history_provenance_ids` for the backfill replay chronology — a single source of
`.speccraft/history.md` parsing rather than two. Pinned by `tests/hooks/spec-consolidate.bats`.
Prefer this reuse over copying a parser whenever the upstream helper is already pure
and the two libs share a genuine data contract (here: history.md entry shape).

#### Cross-shell self-location: `${BASH_SOURCE[0]:-$0}`, never a bare `${BASH_SOURCE[0]}`

Introduced by spec 0029.

A sourceable `*.lib.sh` that must resolve its OWN directory (e.g. to `source` a sibling lib) MUST use the canonical `"$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"`, never a bare `${BASH_SOURCE[0]}`. The `.md` command bodies `source` these libs in whatever shell the agent's Bash tool runs — which on many host machines is **zsh**, where `BASH_SOURCE` is unset; under the lib's `set -u` a bare reference aborts the `source` (`BASH_SOURCE[0]: parameter not set`) and takes the WHOLE helper down. The fallback is correct cross-shell: bash always populates `BASH_SOURCE` (so `:-$0` never fires there), and zsh sets `$0` to the sourced file path (so `$0` is exactly right where it fires).

- **Pin it two ways.** (1) A REAL-zsh source test — `zsh -uc 'source <lib>'` exits 0 — because a bash "simulated-unset" harness CANNOT reproduce the bug (bash re-populates `BASH_SOURCE` during `source`, yielding a false pass); the test fails loud if zsh is absent rather than silent-skipping, and CI installs `zsh`. (2) An exact-form guard test asserting no `commands/**/*.lib.sh` contains a `${BASH_SOURCE[0]}` token that is not exactly `${BASH_SOURCE[0]:-$0}` (count fixed-string `BASH_SOURCE[0]` vs the canonical idiom; total>canon = a bare use). Keep prose/comments free of a bare `${BASH_SOURCE[0]}` token or the guard flags them.
- **Canonical reference.** `commands/spec/consolidate.lib.sh` (the only lib that self-locates today) + `Test_consolidate_lib_sources_under_real_zsh` / `Test_no_lib_uses_bare_BASH_SOURCE_idiom` in `tests/hooks/spec-consolidate.bats` (spec 0029).

#### zsh-reserved parameter names are never assigned in `commands/**/*.lib.sh`

Introduced by spec 0030.

A `commands/**/*.lib.sh` is `source`d into the caller's shell by the `.md` command
body — which on macOS is **zsh**, where several parameters are RESERVED (read-only,
e.g. `status` aliases `$?`). Assigning one under `set -u` aborts the call with
`read-only variable: <name>` and takes the whole helper down (the concrete field
bug: `revise.lib.sh`'s bare `status` local killed `preflight_status_gate` on macOS).
So no `commands/**/*.lib.sh` may use any of the pinned zsh-reserved parameter names
— `status`, `pipestatus`, `path`, `cdpath`, `fignore`, `mailpath`, `manpath`,
`fpath`, `watch`, `psvar`, `signals`, `argv`, `histchars`, `ARGC`, `HISTCHARS`
(the zsh `RESERVED` class, `man zshparam`) — as an ASSIGNED shell variable (bare
`NAME=`, `local`/`declare`/`typeset NAME`, `read ... NAME`, `for NAME in`). Prefer a
prefixed name (`spec_status`, not `status`).

- **This extends spec 0029's cross-shell lib-sourcing convention** (the
  `${BASH_SOURCE[0]:-$0}` idiom above) to variable *naming*: both are "a lib sourced
  into zsh must not assume bash semantics."
- **Pin it two ways.** (1) A static grep guard in the spec's `verify.sh` pinning the
  assignment grammar over the reserved set (`specs/0030-.../verify.sh` AC9). The
  curated list is a high-risk subset, NOT a proof of exhaustiveness. (2) The
  AUTHORITATIVE backstop is a REAL-zsh source leg —
  `tests/hooks/lib-zsh-safety.bats` runs `zsh -uc "source <lib>"` over every lib and
  asserts exit 0 with empty stderr — so any reserved identifier the static grep
  misses still fails. Fail loud if zsh is absent, never silent-skip (`ci.yml`
  installs zsh, spec 0029).
- **Canonical reference.** `commands/spec/revise.lib.sh` (`spec_status`, renamed from
  a bare `status`) + `tests/hooks/lib-zsh-safety.bats` (spec 0030).

#### Command docs resolve the plugin root via `speccraft-state plugin-root`

Introduced by spec 0030.

A slash-command `.md` body runs bash on behalf of the **slash command**, not a
hook. `CLAUDE_PLUGIN_ROOT` is only contractually exported to **hook** subprocesses
(`hooks/hooks.json`); it is NOT reliably set for slash-command bash, and in the
field it has resolved to the plugins *parent* directory (spec 0030), breaking every
`bin/`/`commands/`/`templates/` path. Therefore:

- **Never dereference bare `$CLAUDE_PLUGIN_ROOT` (or `${CLAUDE_PLUGIN_ROOT}`) for a
  `bin/`, `commands/`, or `templates/` path in any `commands/**/*.md`.** Resolve the
  root once, before the first plugin-relative access, via
  `PLUGIN_ROOT="$(speccraft-state plugin-root)"`, and use `$PLUGIN_ROOT/...`
  thereafter. If that resolution errors, the install is broken — fail fast.
- **Binary calls go bare on `PATH`.** `speccraft-state`, `speccraft-guard`, and
  `speccraft-drift` are reachable unqualified because the plugin's `bin/` is on
  `PATH` before any command runs; write `speccraft-state find-root`, not
  `"$CLAUDE_PLUGIN_ROOT/bin/speccraft-state" find-root`. `speccraft-state
  plugin-root` derives the install dir from the binary's own location
  (`os.Executable()` → `EvalSymlinks` → ascend to the manifest-identity-valid
  ancestor), with precedence `SPECCRAFT_PLUGIN_ROOT` → validated
  `CLAUDE_PLUGIN_ROOT` → self-derivation.
- **Hooks are exempt from RESOLVING it, not from QUOTING it (spec 0055).**
  Scripts under `hooks/` DO reliably receive `CLAUDE_PLUGIN_ROOT` and may keep
  using it. But the **registration** in `hooks/hooks.json` must quote the
  placeholder or use the exec form: all five entries shipped as bare
  `"${CLAUDE_PLUGIN_ROOT}/hooks/<name>.sh"`, which word-splits when the
  expanded path contains a space — and the plugin installs under `$HOME`, so a
  macOS home directory containing a space breaks **every hook in the plugin**.
  Pin it **per entry**, not as "the file mentions a quote somewhere", and add a
  row that **executes** the hooks from a path containing a space, which is the
  actual failure and the only thing a quoting grep cannot establish.
- **Run `claude plugin validate` — it found this, and it had never been run
  here.** A hermetic check that exists, applies, and is never invoked is worth
  less than no check at all, because its absence reads as coverage. **Its exit
  status is not the oracle:** it exits 0 whether or not it warns, so a row
  branching on `$status` is inert. Grep its OUTPUT. Measured baseline was
  exactly 5 unquoted-placeholder warnings; after the fix, zero mentions of
  `unquoted`, `quote` or `CLAUDE_PLUGIN_ROOT`, with three unrelated
  pre-existing warnings untouched.
- **Pinned by** an exact-form grep guard in the owning spec's `verify.sh`
  (`specs/0030-.../verify.sh`: the forbidden
  `\$\{?CLAUDE_PLUGIN_ROOT\}?/(bin|commands|templates)` pattern must be absent from
  `commands/**/*.md`, and the positive `PLUGIN_ROOT="$(speccraft-state
  plugin-root)"` idiom present). The §Runtime sourcing entry above is the
  `.lib.sh`-sourcing instance of this rule; this convention generalizes it to
  `templates/` paths and bare-binary calls.

- **Anchor an insertion ABOVE a function's doc comment, never on its `(){` line
  (spec 0055, made this mistake twice, two review rounds apart).** A shell
  function's doc comment sits in the lines *above* its definition, so inserting
  new helpers at the `(){` anchor lands them **between the comment and the
  function it documents** — the comment now describes the wrong thing and the
  function has none. It compiles fine and reads plausibly, so nothing catches
  it but a reader. Anchor above the whole comment block, or on the preceding
  function's closing `}`.

### Grep-assertion oracle for doc-only specs

Introduced by spec 0011.

When a spec is documentation- or template-only — no Go code, no hook, no runner, no e2e fixture to write — the RED→GREEN cycle uses a committed `verify.sh` grep-assertion script in the spec directory, not a behavioral test.

- **Location.** `specs/<id>-<slug>/verify.sh`, marked executable, `#!/usr/bin/env bash` + `set -euo pipefail` per the general Bash convention. Resolves repo root from `${BASH_SOURCE[0]}` and `cd`s there so greps see consistent paths regardless of caller CWD.
- **Shape.** Each acceptance criterion becomes a labelled `grep` invocation that either passes or fails; the script accumulates a `fails` counter and exits non-zero on any failure. Pair every "absence" check (`grep ... must return zero`) with a "presence" check (`grep ... must return at least one`) so that satisfying the absence by deleting the whole section is rejected as well.
- **Lifecycle.** Failing against current `main` is the RED state; the edits required to make every check pass are the GREEN state; the script stays in the spec directory after close as the documented AC oracle. Doc-only specs do not wire `verify.sh` into CI — the changes are one-shot and the grep cost is low enough for reviewer inspection.
- **When to use this vs. a behavioral test.** If the package under change contains only Markdown / TOML / templates and an inventory of existing `*_test.go` / `*_test.sh` returns nothing, prefer `verify.sh`. As soon as Go code, a hook, or a runner is in scope, fall back to the normal `_test.go` / `tests/e2e/<lang>_cycle.sh` patterns; `verify.sh` is a complement to, not a replacement for, behavioral tests.

Sibling to the existing E2E language-fixture pattern: the language fixtures are the oracle for behavioral specs; `verify.sh` is the oracle for documentation specs.

## CI

Introduced by spec 0008.

### Job-split convention

`.github/workflows/ci.yml` carries two e2e jobs with different cost and credential profiles. Future e2e additions pick a job by cost:

- **`e2e-language-only` (cheap, hermetic).** Runs on every `push` and `pull_request`. Does NOT receive `ANTHROPIC_API_KEY` (must run on PR-from-fork). Executes `bash tests/e2e/run.sh --language-only` inside the devcontainer. New language fixtures (`tests/e2e/<lang>_cycle.sh`) get exercised here automatically by adding them to `run_language_fixtures()` in `tests/e2e/run.sh`.
- **`e2e-devcontainer` (expensive, credit-gated).** Gated to `push` on `main`. Receives `ANTHROPIC_API_KEY` from repo secrets. Runs the full lifecycle (`claude -p`-driven spec workflow + language fixtures).

Anything that invokes `claude -p` belongs in the lifecycle job. Anything that exercises `speccraft-guard` against a representative project layout (no API calls) belongs in the language-only job.

### Every job that runs the suite must build the binaries AND stamp `.binary-version`

Introduced by spec 0050, after this cost eight consecutive red runs on `main`.

`scripts/install-binaries.sh` compares `.binary-version` against `plugin.json`'s version and, on a mismatch, **downloads the last release and untars it over `bin/`**. The stamp is gitignored, so it is absent on every fresh checkout — which means any job or test that reaches the SessionStart hook silently replaces freshly built binaries with the last *released* ones. Build then stamp:

```yaml
- name: Stamp built binaries so the installer never downloads a release
  run: |
    jq -r '.version' .claude-plugin/plugin.json > .binary-version
    echo source > .binary-provenance
```

Read the version from `plugin.json`, never a literal — the installer compares against that exact value, so a hardcoded number stops matching at the next bump and the download quietly returns. `tests/e2e/run.sh` does the same before its lifecycle, and additionally **asserts** the built binary answers a subcommand added since the last release (exit ≠ 1, since an unknown subcommand exits 1 while `tasks-verify` with no path exits 2 by design).

**Why this bit three times.** It hit the Linux bats job, the macOS bats job, and the E2E job as three unrelated-looking symptoms — `unknown subcommand: tasks-verify`, then the same, then an agent reporting a subcommand "not present in the installed binary" and stopping at a gate. The clobber was as old as the tests and harmless only while no test needed a subcommand newer than the last release. **Nothing in this repo may test HEAD against a release**; a test that provisions its own plugin root must point `SPECCRAFT_RELEASE_BASE` somewhere unreachable rather than letting the download happen.

### A behavioural tool probe must match the IMPLEMENTATION name, not the string "GNU"

Introduced by spec 0050. macOS `/usr/bin/grep` accepts `--version` and answers `grep (BSD grep, GNU compatible) 2.6.0-FreeBSD` — BSD grep truthfully advertising GNU *compatibility*. A substring test for `GNU` read that as a GNU build and failed the `hooks-macos` job **before bats ran**, so the macOS suite never executed at all. Two rules follow:

- Match `(GNU ` **or** a line-leading `GNU `. The second alternative is not redundant: gawk prints `GNU Awk 5.1.0, API: 3.1` with no parenthesis, so a paren-anchored pattern alone admits the commonest GNU awk.
- Strip compatibility CLAIMS (`GNU compatible`, `GNU-compatible`) before deciding, and use the FIRST line only — GNU's later lines carry `GNU General Public License`, boilerplate a GPL-licensed BSD tool can print too.

And the fixture lesson that let this ship: **BSD tools do not uniformly reject `--version`.** `grep`, `awk` and `date` accept it on macOS. A synthetic "BSD userland" that models only rejecting stubs tests the wrong environment.

### A job that cannot START is worse than one that is green for the wrong reason

Introduced by spec 0050. Spec 0049 AC10 added a runtime assertion so a GNU-shimmed macOS runner could not pass vacuously. The assertion itself then failed on a legitimate runner, and because it runs *before* bats, the suite produced **no signal in either direction** for every run of its existence — while the job's red status was read as "the macOS work is still in progress". When a precondition assertion guards a suite, its false-positive cost is the entire suite, so it must be pinned against the real environment's actual output, not against an assumption about it.


- **Do not pin a runner label when the job's purpose is not tied to the label's
  version.** `runs-on: macos-14` was retired; both macOS jobs then **cancelled in
  under a second with no runner and zero steps**, twice. The jobs exist for BSD
  userland and darwin/arm64 Go, neither tied to a macOS version, so the pin
  bought reproducibility we do not need and cost a silent outage every retirement
  cycle. Now `macos-latest`, with the reason in a comment beside it.
- **A `cancelled` job with no steps means a dead label — read the check-run
  annotation.** The only visible diagnosis was
  `The configuration 'macos-14-arm64-us-default' is not supported`, on the
  check-run and **not** on the job, which said only `cancelled` — and that reads
  like a human cancelled the run.
- **CI firing only on push/PR to `main` is how this stayed invisible for ~8
  weeks** (last macOS green 2026-09-30), and how 41 commits of a spec branch ran
  no CI at all.

### Release automation jobs are cheap-hermetic (`auto-tag`, `release.yml` self-verify)

Introduced by spec 0021. The release/distribution CI surfaces are cheap-hermetic — they invoke no `claude -p` and require no `ANTHROPIC_API_KEY`:

- **`auto-tag` job (`ci.yml`).** Gated `if github.event_name == 'push' && github.ref == 'refs/heads/main'`. Runs `scripts/auto-tag.sh should_tag`; when `plugin.json`'s version is untagged it creates+pushes `vX.Y.Z`. Credentials: the implicit `GITHUB_TOKEN` plus `secrets.RELEASE_TAG_PAT` for the tag-push step specifically (the PAT is mandatory — see §Version bumps for why `GITHUB_TOKEN` cannot push the tag). The decision logic is unit-pinned by `tests/e2e/auto_tag_version_diff_test.sh`; the push itself is verified only in CI run history.
- **`release.yml` "Verify published release" step.** Runs `scripts/verify-release.sh "${TAG#v}"` keyed to `github.ref_name`, after the upload. `GITHUB_TOKEN`-only. This is the primary release-completeness guard; the optional secondary main/scheduled guard from the spec's What#4 was deliberately not shipped.

A `paths-ignore` denylist (not allowlist) on both `push` and `pull_request` skips CI for doc-only files (`README.md`, `KICKOFF.md`, `LICENSE`, `speccraft-technical-review.md`, `speccraft-v1-spec.md`, `images/**`, `specs/**`). Extend the denylist for new doc-only paths; never convert it to an allowlist (an allowlist fails dangerous by silently skipping real changes) and never add `.claude-plugin/plugin.json` to it (it must keep triggering CI or the `auto-tag` job never fires on a bump).

### `ENVIRONMENT_FAILURE:` annotation pattern

When `claude -p` fails in the lifecycle job, `classify_claude_failure()` in `tests/e2e/run.sh` greps the captured log and emits one of:

- `ENVIRONMENT_FAILURE: credit_exhausted` — Anthropic "Credit balance is too low" string.
- `ENVIRONMENT_FAILURE: auth` — HTTP 401/403, unset/empty `ANTHROPIC_API_KEY`, or one of `invalid x-api-key` / `authentication failed` / `unauthorized` (case-insensitive).
- `ENVIRONMENT_FAILURE: transient_api` — HTTP 5xx, HTTP 429, or one of `network` / `timeout` / `connection refused` (case-insensitive).

Rules:
- **Order matters.** Classification runs credit → auth → transient → none. Credit exhaustion must come first so auth matchers don't eat it.
- **Exit code stays non-zero.** This is observability, not error-swallowing.
- **Unmatched failures are not annotated.** Plain assertion mismatches stay unadorned; the absence of the tag is itself a signal ("this is a real defect").
- **Extend, don't fork.** New environmental failure modes (new categories or new matchers within existing categories) extend `classify_claude_failure`; do not introduce parallel detection mechanisms.

### Mock aux-agent stdin detach

`claude -p` does not EOF the stdin of subagent CLIs it launches. Mock aux-agent CLIs (the ones installed by `.devcontainer/install-mock-agents.sh` for hermetic e2e) must therefore detach stdin at startup:

```bash
#!/usr/bin/env bash
set -euo pipefail
exec </dev/null
# ... rest of mock ...
```

Without this, any mock that reads stdin (e.g. `INPUT="$(cat)"`) blocks forever when invoked through `claude -p`. The opencode mock additionally declares `input = "argv"` in `.speccraft/agents.toml`, so it should not be reading stdin at all — the detach is the load-bearing safety net.

## Markdown frontmatter

- **Slash commands (`commands/**.md`):** YAML frontmatter with `description:`, `argument-hint:`, and `allowed-tools:`. Fully qualified command names live in the filename path (e.g. `commands/spec/new.md` becomes `/speccraft:spec:new`). The `argument-hint:` field may be `""` for commands that take no positional arguments (e.g. `commands/spec/close.md`, `commands/spec/revise.md`); it MUST still be present as a key so the contract is uniform. `allowed-tools:` is a YAML list of the tools the command body uses. See "Markdown frontmatter contract tightening" below.
- **Subagents (`agents/*.md`):** YAML frontmatter with `name:`, `description:`, `tools:`, and `model:`. The `tools:` list is a YAML list of tool names the agent is permitted to call; `model:` is a non-empty model identifier (e.g. `opus`, `sonnet`). See "Markdown frontmatter contract tightening" below.
- **Skills (`skills/<name>/SKILL.md`):** YAML frontmatter with `name:` and `description:`.
- **Specs (`specs/NNNN-<slug>/spec.md`):** YAML frontmatter with `id`, `title`, `status`, `created`. `plan.md` and `tasks.md` mirror `id`. `changelog.md` is appended by `/speccraft:spec:close`. An optional `informed-by: [<ref>, …]` list records provenance — a PM brief or a `design/<id>` the spec was stamped from (written by `spec:new --from`). The conductor's crash-safe `new`-adoption resolves a member spec by matching `informed-by: [design/<id>]`; there is NO `design:` field.

### Markdown frontmatter contract tightening

Introduced by spec 0015.

The slash-command and subagent frontmatter contracts above are stricter than the pre-spec-0015 conventions, which mandated only `description:` for slash commands and only `name/description/tools` for subagents. The tightening reflects the de-facto convention already shipping in the repo: every file under `agents/*.md` (6/6) carries `model:` and every file under `commands/spec/*.md` (8/8) carries the `description/argument-hint/allowed-tools` triple. The previous understated rule meant new contributors could legitimately read the convention and ship a non-conforming file, then have it work by accident because the surrounding code happened to tolerate the gap.

- **Why this rule matters.** Slash command frontmatter is read by Claude Code's command registration logic; `allowed-tools:` materially constrains which tool calls the command body can make. Subagent frontmatter is read by the orchestrator dispatching the agent; `model:` materially constrains which model handles the invocation. Both fields are load-bearing at runtime, not optional documentation. Documenting them as required matches reality and prevents the next new-command author from skipping `allowed-tools:` and discovering at the wrong time that the runtime is silently permissive about the omission.
- **Asymmetric tooling enforcement.** This convention is currently advisory — there is no `enforce:` comment + drift scanner check against `agents/*.md` or `commands/**.md` frontmatter shape. The verify.sh oracle pattern (spec 0011) is the cheapest path to enforcement: any new agent or command spec can add `verify.sh` checks for its own frontmatter, as spec 0015's `specs/0015-spec-revise-command/verify.sh` does for `agents/spec-reviser.md` (AC11) and `commands/spec/revise.md` (AC12). A repo-wide enforcement pass is queued as a future spec.
- **Canonical references.** `agents/spec-reviser.md` (the file this convention tightening was authored alongside) and `commands/spec/revise.md` are the canonical reference files. Pre-existing agents and commands already conform — no migration is required.

### Optional: `reserves-specs`

Introduced by spec 0005. An optional spec-frontmatter field that lets a spec reserve one or more future spec IDs so that error messages and stderr assertions can name a stable id before the follow-up exists.

```yaml
reserves-specs: ["0006"]
```

- **Purpose.** Reserving spec IDs for follow-up work referenced by acceptance criteria in the reserving spec. Spec 0005 is the first concrete use — its workspace-detection error names spec `0006` (Cargo workspace support) by id, so the assertion stays meaningful even before `0006` exists on disk.
- **Shape.** A YAML list of zero-padded four-digit ID strings (e.g. `["0006"]`, `["0006", "0007"]`). Optional; absent on most specs.
- **Allocation rule — IMPLEMENTED since spec 0055, no longer advisory.**
  `spec_new_next_id <repo-root>` (`commands/spec/new.lib.sh`) is the sanctioned
  allocator: it scans `specs/` **and** `specs/.archive/` **and** every spec's
  `reserves-specs:` frontmatter, returning the lowest four-digit id above the
  highest existing id and not reserved. `commands/spec/new.md` step 4 calls it
  (the lib `source` moved ahead of allocation, since it used to sit in step 5
  while step 4 allocated). The pre-0055 `ls specs/` instruction is
  archive-blind and is asserted absent: because consolidation moves closed
  specs to `specs/.archive/` (spec 0025), that scan saw a maximum of `0046`
  while `0047`–`0054` sat archived, and the next `/speccraft:spec:new` would
  have allocated a **colliding** id. Negatives pinned by running them: an
  allocator that scans only `specs/` returns a colliding id on an archived
  fixture, and one that ignores `reserves-specs` returns the reserved id. A
  standing uniqueness row collects every `NNNN` prefix across both trees and
  fails on any duplicate, naming them — the backstop for a manually created or
  merge-introduced collision, and for damage the archive-blind allocator may
  already have done.
- **Lifecycle.** The reservation entry is removed from the reserving spec's frontmatter when the reserved spec is filed (its `spec.md` appears under `specs/`). Removal happens during `/speccraft:spec:close` of the reserving spec or as part of the follow-up's first commit, whichever is sooner.
- **Consistency.** A reserved ID has no `spec.md` on disk and must not be flagged by drift or consistency checks as missing.
- **Lower-bound rule.** A spec may not reserve an ID lower than its own.

## Spec lifecycle

- Spec IDs are zero-padded four-digit (`0001`, `0002`, …) and never reused.
- Closed specs (`status: closed`) are immutable. Corrections go in a follow-up spec.

### A feature behind an optional argument needs a test that the SHIPPED CALLERS pass it

Introduced by spec 0054, round 8, where **ACs 23/23a shipped dead**. The vendor
record (`mode`/`model`/`vendor` per verdict, `single_vendor_approval` per round)
switched on only when a 5th and 6th argument were passed to
`review_finalize_round`, and **not one of the nine call sites passed them**. The
helper was tested, correct, and never invoked in the mode that mattered. Both
cross-model reviewers found it independently; the local suite could not, because
every test called the helper directly.

- **Why this repo is especially exposed.** Defaulted parameters are the
  deliberate technique for extending a surface whose test suite is a **regression
  floor** that must stay byte-unedited — spec 0054's plan decisions 3 and 4
  (`review_compose_payload --label`, `review_finalize_round <kind>`) exist for
  exactly that reason. So the pattern that protects the floor is the same pattern
  that hides a dead feature.
- **The rule.** When a capability is reachable only by passing a new optional
  argument, add an assertion over the **call sites** — grep the shipped commands
  and runbook for the call shape — not only a unit test of the helper. Spec 0049's
  lesson in a different costume: a lib feature no command invokes is not shipped.
  Compare `review-code.md` step 5, which had to be given the `code` kind
  explicitly for the same reason.

### A remediation phase gets its own review round

Introduced by spec 0054, which has the cleanest evidence this repo has produced:
**round 9 reviewed round 8's fixes and found eleven more defects, six of them
newly introduced by those fixes.** The same shape appeared in the spec review —
three findings across rounds 5–6 were introduced by the immediately preceding
revision, not pre-existing.

- **The rule.** A remediation commit is a diff like any other and gets reviewed
  like one. Never close on the round that produced the fixes, and never treat a
  remediation phase as exempt because it is "just applying findings".
- **Why the regressions cluster there.** Remediation edits are made under the
  belief that the design is settled, so they are made at the seams, quickly, and
  often in several helpers at once — which is exactly where round 8's eleven
  SEAM defects and round 9's six regressions lived. The T65 cleanup gate placed
  inside `review_round_cleanup` (which the **sweep** also calls) broke
  lease-based reclamation entirely, silently, because the sweep's `|| true`
  swallowed the refusal.
- **Corollary already in use here:** record which findings are deliberately NOT
  changed, with the argument, in `plan.md` — two of round 9's were, and both were
  then overruled by the operator on better reasoning than mine.

### tasks.md decomposition contract (`contract: done-means-v1`)

Introduced by spec 0047.

New plans emit `contract: done-means-v1` in `tasks.md` frontmatter. Under it:

- **One deliverable per checkbox.** "Implement the seam *and* write the tests" is
  two sub-checkboxes, not one task. `speccraft-state tasks-verify` fails the close
  when a `[x]` parent has a `[ ]` sub-checkbox — and that check applies to **every**
  tasks.md, contract key or not.
- **Every task carries exactly one non-empty `done:` line**, indented exactly 2
  spaces, whatever its tick state, so an omission surfaces at plan time.
- **Prefer the `$` executable form** whenever completion is command-observable. For
  a knob or flag the predicate must prove the **reader**, not just the declaration:
  `done: $ grep -q KNOB <definer> && grep -q KNOB <reader>`. A bare `$` with no
  command is malformed, not prose.
- **A predicate must never invoke the verifier that runs it.** `tasks-verify --run`
  inside a `done:` line is unbounded self-recursion; use the structural form.
- **A predicate must be self-contained — never dependent on ambient `PATH` (spec 0051).**
  A `done:` line that runs `bats tests/hooks/` bare passes or fails according to which
  `speccraft-state` happens to be first on `PATH`. In this repo that is routinely the
  CACHED INSTALLED plugin, which is older than HEAD, so spec-0049's `--kind` tests fail
  for a reason that has nothing to do with the task. Set it in the predicate:
  `done: $ PATH="$PWD/bin:$PATH" bats tests/hooks/ && …`. Spec 0051's T6 failed at close
  time having passed during implementation, purely because the implementation runs had a
  hand-typed `PATH=` prefix; spec 0050's T7/T12/T15 carry the same latent flaw and passed
  by the same accident. An oracle whose verdict depends on the caller's shell is not an
  oracle. See [[dogfood-stale-cached-guard-on-path]].
- **A predicate asserts POLARITY, not absence, when a value is being replaced (spec
  0051).** A version bump's oracles legitimately still contain the OLD version — that is
  what their stale-version negative checks are for — so "no occurrence of `1.16.0`
  remains" is false by construction, and so is the same shape applied to comments that
  narrate history. Assert that the positive expectation names the NEW value and the
  negative check names the OLD one. Reaching instead for `grep -v` exclusions until the
  predicate goes green ends with a predicate that asserts nothing. Three predicates in one
  session failed this way.
- Only **indentation** makes a sub-checkbox — a column-0 id may be dotted
  (`T0.1`, `T0.5.1`), as specs 0001 and 0016 already are.
- **A predicate asserting an ABSENCE must be anchored to CODE, or inverted into
  a positive count (spec 0055, hit three times in one spec).** A whole-file
  phrase grep can never reach zero, because the phrase survives in the **comment
  explaining why the technique was abandoned** — a `for entry in` absence check
  matched the comment describing the old loop, and a `chmod 0500` count matched
  the note saying the injection no longer uses permission bits. Anchor to an
  executable line (`^[[:space:]]*chmod 0500`), since a comment cannot start with
  it; better still, count the **positive** constructs the fix introduced (`two
  \`while IFS= read -r entry\` loops`), which no prose can satisfy. Related
  authoring rules earned the same way: keep backslashes and nested double quotes
  out of a `done:` line entirely (spell a quote as `.` in the pattern — a
  predicate carrying them gets mangled), and remember a predicate runs under
  **`/bin/sh`**, so `10#$M` is a bash-ism that dash rejects with
  *"arithmetic expression: expecting EOF"* — do the arithmetic inside the
  `bash -c` that already sources the lib.
- **Never pin a LITERAL that the next ordinary use of the feature falsifies
  (spec 0055).** A predicate and a `@test` name pinning `spec_new_next_id`
  returning `0056` reds the moment spec 0056 is created — a test that breaks on
  the next correct use of the thing it tests, and it would report a complete task
  as `predicate-failed` forever, since the archive sweep keeps running closed
  specs' predicates. Derive the expectation (`live_max_id + 1`) and assert the
  **invariant** the arithmetic is a proxy for (strictly above every id the
  collector finds). The same rule covers a predicate quoting a `@test` title that
  was later reworded.
- **`SPECCRAFT_TASKS_VERIFY_TIMEOUT` is a Go DURATION (spec 0055).** A bare
  `300` is silently unusable and falls back to the 30 s default; spell it
  `300s`, and `600s`–`900s` for any predicate that shells out to `bats`. Earlier
  predicates passed with a bare number only because they finish under 30 s, so
  the bad value never showed — it surfaced as four ticked tasks all reporting
  `predicate-failed` on timeout alone, which reads exactly like four real
  regressions.
- **`[~]` is not a valid marker (spec 0049).** `parseTasksFile` accepts only `[ ]`,
  `[x]`, and `[X]`, so a `[~]` line parses as PROSE and its `done:` line attaches to the
  PREVIOUS task — making that task malformed, which is exit 2 and unbypassable. For a
  deliberately skipped task use `[x]` with "SKIPPED, deliberately" plus the reason in the
  title, and state what was weighed. (Spec 0022's `[~] T16` predates the contract and is
  held only to the unambiguous checks.)
- **A `done:` predicate is ONE `&&` chain (spec 0049).** A `;` or `|| true` mid-chain
  silently discards every assertion before it, so the predicate reports success for work
  it never checked. See §"Prove every negative assertion bites".

#### A `-ge` floor on a TEST ROW COUNT does not bite when a whole test file is deleted

Introduced by spec 0055, which tightened every such floor at close.

- **Row counts are pinned EXACTLY (`-eq`) against a measured value** — the suite
  at 1221, `spec-review-round-dir` at 66, `live-codex-smoke` at 11. A `-ge`
  floor is satisfied by a tree that has lost an entire `.bats` file, which is
  the precise regression the floor exists to catch.
- **Pattern-occurrence counts stay `-ge`.** A `grep -c` over a source file
  asserts "at least one call site exists"; an exact count there reds on any
  honest refactor and trains the next reader to weaken it.
- **Measure, then record — never assume.** Cross-check a row count two ways
  (`bats --count tests/hooks/` and `grep -c '^@test' tests/hooks/*.bats`); a
  `find`-based count in this repo is off by exactly 2, because it picks up a
  deliberately excluded forbidden-pattern fixture. State the figure and its
  derivation in `changelog.md`, because an unexplained change in that number is
  indistinguishable from accidental drift.

### A build-tag split ships both halves, always

Introduced by spec 0045's `ledger_flock_unix.go` / `ledger_flock_other.go` pair;
**violated and then fixed** by spec 0047, whose `tasks_predicate.go` shipped
`//go:build unix` with no counterpart and broke `GOOS=windows go build ./...` with
`undefined: runPredicates`.

A platform-gated file must ship its complementary-tag sibling. A loud stub is fine;
an absent file is a cross-compile break that no host-GOOS test catches. Keep the two
halves free of cross-references to each other's helpers, so neither can break the
other's build. Cheap oracle: assert `GOOS=windows go build ./...` succeeds.

### A behavioral contract added to a command runbook gets a bats pin

Introduced by spec 0047 (as a correction to its own first attempt).

When a spec adds a *decision rule* to a `commands/**/*.md` runbook — a bypass token,
an unbypassable exit code, a required artifact section, an ordering constraint — pin
it in `tests/hooks/*.bats`. Nine such files already assert over command markdown, and
markdown is ungated by `speccraft-guard`, so this costs **zero overrides**.

A `grep` inside the spec's own `tasks.md` `done:` predicate is **not** a substitute:
predicates execute only during that spec's close, and the archive sweep runs without
`--run`, so the guarantee evaporates the moment the spec closes. Spec 0047's AC9/AC10
shipped that way initially and had no durable coverage until `close-gate.bats` landed.


- **A runbook executed by a model IS the implementation.** Pin its fenced calls
  against the real functions: §2 passed a PATH to `review_budget_check`, which
  takes a byte count, so the shared round's first gate errored for every reviewer
  in all four commands; §2 composed one `payload.md` while §6 validated
  `<agent>.payload`, a path nothing wrote. Include a **premise row** proving the
  function really does reject the wrong argument shape, or the pin is vacuous.
- **An unset variable in such markdown is not an error — it expands to empty and
  the step quietly does the wrong thing.** `$OUTCOMES` was appended to for three
  phases without ever being assigned. Guard it generally: grep every `$VAR` out
  of the runbook's `bash` fences and require each to be assigned there or
  declared exempt in the parameter table. That guard reds for the next such
  variable without anyone thinking to look.
- **Derive a shared default FROM the other reader.** The runbook defaulted
  `subagent_type` to `reviewer` while the Go loader and the spec default to
  `speccraft:reviewer`; the row now derives the expected value from `toml.go`, so
  the two readers cannot drift again.

### An `agents/`/`skills/`/`commands/` markdown edit is a FULL-SUITE change

Introduced by spec 0055, which broke a spec-0054 doc guard with a two-paragraph
rewrite and was told so only by the whole suite.

- **The rule.** Editing prose under `agents/`, `skills/` or `commands/` is not a
  docs change. Run the full bats suite, not the files your spec owns. Another
  spec's rows may assert that file's prose — its wording, and its **line
  window**.
- **The instance.** `review-subagent-agent.bats:304` requires
  `cross-reviewer.md`'s first **six** prose lines to name the per-document
  `reviewer` as its own word, which is how spec 0054 keeps two agent definitions
  from collapsing into each other. Repointing the opening at the staged
  candidate pushed that contrast to line 22 — outside the window — and the
  surviving `multiple reviewers` does not match `reviewer\b`. The fix states the
  contrast first and the new mechanism second, so both contracts hold.
- **Corollary, and the shape of every such fix in spec 0055.** A contract stated
  in prose in **two** markdown files will drift and then disagree: the
  dispatch-outcome token lived in the runbook's consuming gate and only one of
  four command bodies, so three commands kept the defect; the synthesizer agent
  was still told to write `review.md` itself after the commands had moved to
  staging; a stub body lived in one `.bats` heredoc, reachable from exactly one
  file. **Make it one callable thing with executable rows** — a lib function both
  markdown files call (`review_record_dispatch_outcome`), or a file on disk — and
  the drift becomes structurally unrepeatable rather than fixed once.

### Mid-implementation amendment

Introduced by spec 0013.

When CI surfaces a defect between the implementation push and the close commit, and the defect is bounded and shares the active spec's theme, the issue MAY be folded into the active spec rather than filed as a follow-up. All three conditions must hold:

- **Strictly bounded edit.** Typically a single file, always a small additive change. Not a redesign.
- **CI stays red until it lands.** The issue blocks the spec's own close gate or a recently-closed predecessor's close gate. If main CI is green without the fix, file a follow-up spec instead.
- **Theme overlap.** The fix relates to the active spec's subject matter or to a predecessor spec the active spec is cleaning up after. Unrelated drive-by fixes go to their own spec.

When all three hold, fold the work in by:

1. Appending a dated `## Amendment (YYYY-MM-DD) — <one-line summary>` section to `spec.md` describing the trigger, the fix, and the rationale for folding-in rather than spinning off.
2. Adding the new task(s) to `tasks.md`. Out-of-order task numbering is acceptable when the amendment lands between already-checked tasks (e.g. T6 inserted after T4 but before the verification-gate T5 in spec 0013).
3. Adding any new acceptance criteria to `spec.md` numbered continuously with the existing ACs.
4. The `changelog.md` written at close calls out the amendment as an explicit deviation under "What shipped vs spec".

Spec 0013's T6 (the `.github/workflows/ci.yml` `hooks:` job fix) is the canonical example: the CI miss surfaced after the T1–T5 push, fix was one file, main CI was red until it landed, and the theme ("post-0012 cleanup") aligned. Filing a separate spec would have meant carrying a red main CI through a second spec-new / spec-plan cycle for a one-line workflow edit.

Counter-case: if a CI run surfaces a defect in a part of the codebase the active spec doesn't touch, file a follow-up spec even if the fix is bounded. The amendment path is for on-theme, on-author follow-ups, not arbitrary drive-bys.

### Close-commit invariant

Introduced by spec 0008 (codex R3 finding).

The `/speccraft:spec:close` commit must contain **both** the `changelog.md` write **and** the `status: → closed` flip on `spec.md`. The parent commit must still show the pre-close status. Rules:

- **One commit, both edits.** Splitting them across two commits creates a window in which `status:` is `closed` but the changelog is missing the close-gate evidence, or vice versa.
- **Parent commit shows pre-close status.** Verifiable post-hoc with `git show <close-commit>^:specs/<id>/spec.md | grep ^status:`.
- **No post-close edits.** Closed specs are immutable per the existing rule; this invariant extends that to the changelog. If something needs to be added after close, file a follow-up spec instead.
- **Pre-close gate evidence (when applicable).** When a spec's §Post-merge verification names a CI run as a close gate (e.g. spec 0008's first-green-run requirement), the run URL goes in `changelog.md` as part of this same commit — by definition, before the status flip is visible on `main`.

## Rust (`tools/internal/speccraft/`)

Introduced by spec 0005. Conventions for any future Rust-touching code in this repo (not for host-project Rust code — that lives behind the guard).

- **Canonical Rust test ID form.** `<file-stem>::<module-path>::<fn>` for inline tests (e.g. `foo::tests::it_works`) and `<file-stem>::<fn>` for integration tests (e.g. `bar::alpha`). The `<crate-name>::` prefix is stripped by both runner adapters and is never part of the canonical ID. Static discovery (`DiscoverRustTests`) and runner records (parsed by `runner/cargo_parse.go` and `runner/nextest_parse.go`) emit the same form so set-difference is well-defined. New code dealing with Rust test names must use this form end-to-end.
- **Single-writer rule for `Session` state fields.** All fields on `Session` in `.speccraft/state.json` (e.g. `active_spec`, `rust_test_baseline`, `rust_gate_fingerprint`, `override_pending`) are written **only** by `tools/cmd/speccraft-state/main.go` and the helpers in `tools/internal/speccraft/state.go`. A grep-based regression test (`tools/internal/speccraft/state_single_writer_test.go`) enforces this. Adding any new `Session` field requires extending the grep allow-list in that test — this is not Rust-specific.
- **Single-writer enforcement is layered (introduced by spec 0012).** The single-writer rule above is enforced at two layers, not one:
  - **Source-level:** the grep-based regression test `tools/internal/speccraft/state_single_writer_test.go` blocks any new compiled-in code path that writes `.speccraft/state.json` outside `speccraft-state` / `state.go`.
  - **Runtime:** the PreToolUse hook in `hooks/pre-tool-use.sh` rejects any `Edit`/`Write`/`MultiEdit`/`NotebookEdit` whose `file_path` canonicalises to `<root>/.speccraft/state.json`, catching the case a `claude -p` lifecycle session would otherwise use to bypass the source-level test by hand-editing at runtime.

  Both layers are load-bearing: source-level catches accidental code paths a code review missed; runtime catches in-session model workarounds the source tree never sees. Adding a future single-writer file under `.speccraft/` requires extending both — add the path to the grep allow-list **and** add the runtime branch in `pre-tool-use.sh`.
- **Consume-on-use pattern for single-shot flags.** Single-shot state flags (e.g. `override_pending`) must be consumed atomically: acquire `mu.Lock()` once, call `loadStateLocked`, read the value, clear it, call `saveStateLocked`, then unlock. See `ConsumeOverride` in `state.go` as the canonical implementation. Do not read with one lock acquisition and clear with another — that pattern is racy and leaves a window where a crash can preserve a flag that was logically consumed.
- **Rust static recognition split.** Tokenization (string/comment/raw-string awareness) lives in `tools/internal/speccraft/rusttok/`. Domain-specific recognition (canonical IDs, inline `#[cfg(test)] mod` blocks, stem-mapping, crate-walk discovery, baseline lifecycle) lives in `tools/internal/speccraft/rust_*.go`. Keep the boundary: any new tokenizer-level edge case (e.g. new string-literal form) goes in `rusttok/`; any new test-recognition rule goes in `rust_*.go`.
- **Documented limitations.** §L2 (macro `fn` phantom-ID extraction) is a known false-positive that the runner backstop catches. Do not "fix" it by adding ad-hoc macro detection in the tokenizer — that path leads to a half-parser. The proper fix is `syn`/`tree-sitter-rust`, deferred until incidence warrants it.

## Red-check capture for runtime-runner languages without a persisted baseline

Introduced by spec 0018.

Rust's red-check is backed by a persisted `rust_test_baseline` that attests a prior RED, so its "just-added" set is derived from a baseline and an empty just-added set safely *allows* a green/refactor edit. Go, Python, and JS/TS have **no such baseline**. For any future runtime-runner language in `speccraft-guard` that also lacks a persisted baseline, follow the capture-at-test-edit model rather than inventing a per-language baseline:

- **Capture at test-edit time, not at prod-edit time.** When the `IsTestFile` dispatch branch fires, compute the set of test identifiers this edit *introduced*: read the pre-edit on-disk content, model the post-edit content with the existing `applyEdit`, run a per-language identifier extractor over both, and take post − pre. Persist it keyed by the absolute test-file path into the single-writer `Session.RedCandidates map[string][]string` (`red_candidates,omitempty`). It is cleared on `SessionStart` like the rest of `Session`. Canonical: `captureRedCandidates` in `tools/cmd/speccraft-guard/main.go`, extractors in `tools/internal/speccraft/lang_testids.go`.
- **Empty just-added set must BLOCK, never allow.** This is the deliberate divergence from Rust's `if len(justAdded)==0 { return nil }`. Allowing-on-empty for a baseline-less language reopens the touch-check bypass (a blank-line edit introduces no identifier → empty set → must block). Do not copy Rust's allow-on-empty branch into a baseline-less language.
- **Fail closed on an unresolved runner.** Adapter resolution returns `(Runner, bool)`; `ok==false` must BLOCK with a "no test runner available — configure one or use `/speccraft:spec:override`" message, never fall back to a touch-check. Falling back re-opens the same bypass via an arranged-absent runner. Canonical: `runner.AdapterForLanguage`.
- **Bound the real invocation.** The runtime runner is invoked from an interactive PreToolUse hook; wrap it in `context.WithTimeout` (currently `const redCheckTimeout = 30 * time.Second`). A deadline overrun surfaces as a Go `error` from `adapter.Run` and BLOCKs — it is not a new `Outcome` enum value. The `Outcome` taxonomy (`OutcomeAllPassed`/`OutcomeAtLeastOneFailed`/`OutcomeBuildFailed`) does not grow for timeouts.
- **New-symbol introduction still needs an override; a broken build no longer does (spec 0048).** A just-added test for a brand-new symbol cannot compile until the production edit lands, so the pre-edit run is a build failure (`OutcomeBuildFailed`), which is correctly *not* treated as RED. The sanctioned path for that first symbol-introduction edit remains a one-shot `/speccraft:spec:override`, same as Rust.

  What HAS changed is the case where the build is already broken and the edit in hand would repair it. Spec 0048 implemented the apply-edit-in-memory red-check this note previously deferred, as **build-repair mode**: for **Go**, `OutcomeBuildFailed` now triggers a `go test -overlay` probe of the post-edit content. A probe that comes back clean allows the edit silently and ends repair mode; one that comes back still-broken allows it too, but records it first, bounded at `buildRepairMaxEdits` (10) per session. So do NOT reach for an override merely because the tree does not compile — that path is mechanical now. Reach for one when you are introducing a brand-new exported symbol, and concentrate that bootstrapping into a single edit, because `ConsumeOverride` is consumed per EDIT rather than per task.

  Two cautions carried from implementing it. The probe is Go-only: Python, JS/TS and Rust still block on a build failure exactly as before. And budget is counted in edits, not tasks — spec 0048 itself budgeted 1 and spent 3, twice because one logical change spanned two non-adjacent regions of a file and once because a forward reference to a not-yet-written helper broke the build and the guard then forbade its own repair. Write the callee before the caller.
- **A no-new-test edit to a test file used to CLEAR its just-added RED — FIXED by spec 0048, and the workaround survives only for a stale cached guard.** Before 0048, `Session.RedCandidates` was REPLACED per test-file path from `postIDs − preIDs` on each capture, so an edit introducing no new test identifier computed an empty just-added set, overwrote that file's candidates with empty, and re-blocked the paired production edit. It recurred continuously: spec 0031's two-step edit to `speccraft-state/version_test.go`, spec 0032's `strings` import, spec 0049's blocked GREEN, and **four times inside spec 0048's own implementation** — one of which cost an override. Spec 0048 replaced the difference with `postIDs − red_baseline[file]`, where the per-file baseline is captured **first-touch-only** per session (`CaptureRedCandidates`, one lock, one save), so a no-new-test edit now recomputes the SAME candidate set while a genuine deletion still shrinks it. The old recipe — keep the decisive RED as the last test-file touch, or re-register by RENAMING a test — is therefore needed in exactly one case: a **stale cached pre-0048 `speccraft-guard` first on `PATH`**. When dogfooding, rebuild and invoke `./bin/speccraft-guard` explicitly; do not reach for the workaround in fresh work.

### A state-key writer normalizes; a caller-normalizes contract is not a contract

Introduced by spec 0050, which found the previous rule already broken.

Spec 0048 declared `NormalizeStateKey` "the single canonical path normalizer for every state key this package writes" and `state.go` documents `red_candidates` as "keys produced by `NormalizeStateKey`". `SetRedCandidates` did not apply it — it stored the caller's spelling verbatim — while `siblingRedCheck` reads through `redCand[NormalizeStateKey(sib)]`. Any caller passing a merely-absolute path wrote an entry the reader could never find, and the guard reported **"No test was added this session"** for a session that had added one: the exact refusal spec 0048 existed to remove.

- **Normalize inside the writer, not at the call sites.** A documented expectation that every present and future caller pre-normalizes is unenforceable; the writer is the one place that cannot be forgotten.
- **Read with the same function you wrote with.** Tests that computed the key with a bare `filepath.Abs` matched only while no ancestor was a symlink — true of Linux CI, false of every macOS `t.TempDir()` under `/var/folders`.

**Run the Go suite under a symlinked `TMPDIR` when touching path-keyed state.** `TMPDIR=<dir containing a symlink> go test ./...` reproduced all **25** macOS-only failures on Linux, byte-for-byte the same set. This is the general technique for "passes on Linux, fails on macOS" path bugs, and it is cheap enough to run before pushing rather than after a red run.

Still outstanding, so the 0048 claim is not yet literally true: `TrackEdit` keys `edited_test_files`/`edited_prod_files` with a bare `filepath.Abs`. Nothing reads those through the normalizer today, so there is no defect — but either honour the claim or narrow it.

### JSON-envelope-boundary RED for a change to a gated package's own surface

Introduced by spec 0031.

When a failing test must justify a change to `speccraft-guard`'s OWN package — or ANY change where referencing the new symbol/signature would make the sibling test fail to COMPILE — author the RED at the JSON/decode boundary so it compiles against current code and fails on BEHAVIOR. This is the override-free path around the build-failure trap:

- **Why.** A `package main` test that references a not-yet-existing field or a new function signature does not COMPILE, so the runner reports `OutcomeBuildFailed`, which the guard correctly does NOT treat as a valid RED (see the new-symbol-bootstrap limitation above). The gated production edit is the one that would make it compile → the edit is blocked → an override is needed. That is the exact bootstrap trap spec 0031 exists to fix, so its own plan could not fall into it.
- **The technique.** Build a real Claude Code envelope STRING (`{"tool_name":"Write","tool_input":{"file_path":"…","content":"…"}}`), `json.Unmarshal` it into `HookInput`, and drive `processToolUse`. Against current code the not-yet-modeled key (`content`) is silently dropped, so the behavior is wrong and the assertion fails — but the test COMPILES (no reference to the new field/signature). That is a valid, observed, override-free RED. Add the finer-grained unit pins that DO reference the new symbol/signature in the same GREEN edit, AFTER the symbol exists, in the test file (test files are never TDD-gated).
- **Contrast.** Spec 0030 also needed no override, but only because its new symbols lived in a FRESH package whose sibling test compiled against a stub-free surface. When the change mutates an EXISTING gated package's in-package surface, the compile-stable RED must live at the JSON boundary — that is the specific, load-bearing move.
- **Canonical reference.** `Test_WriteEnvelope_CapturesRedCandidates_*` and `Test_WriteThenEditProd_NoOverride_Allows_{Go,Python}` in `tools/cmd/speccraft-guard/main_test.go` (spec 0031) — raw Write envelopes that fail on the dropped `content` key, made green by the `ToolInput.Content` + `ToolName`-switch fix.

#### The same technique pins new STRUCT FIELDS — and drops an internal bootstrap to zero overrides

Introduced by spec 0048.

A brand-new EXPORTED symbol in `tools/internal/speccraft` costs one override only
because its first test *names* the symbol and therefore cannot compile. Author that
first test as a **data round-trip** instead and the cost is zero.

- **The technique for new `Session` fields.** Write the new keys as **literal JSON**
  into a temp `state.json`, `LoadState` → `SaveState`, and assert the keys survive.
  Against current code the unknown keys are silently dropped, so the test fails on
  BEHAVIOUR while the package still compiles — a valid, observed, override-free RED.
  Canonical: `Test_Session_*_SurvivesLoadSaveRoundTrip` in
  `tools/internal/speccraft/state_buildrepair_test.go`. It is what let spec 0048's
  T2 — the task its single budgeted override existed FOR, a from-scratch
  `buildrepair.go` with six new exported symbols — land at **zero**.
- **Pair the stubs with that RED in ONE edit.** The round-trip RED authorises the
  GREEN that creates the file, so land every new exported symbol as a compile-clean
  stub in that single edit, then add the finer-grained tests that DO name the symbols
  afterwards, in test files, which are never TDD-gated.
- **What it does not buy.** A test that must name a changed *signature* on an
  existing exported symbol has no data boundary to hide behind. When the only
  obstacle is the override, prefer adding a NEW exported op over changing a
  signature.

### A structural or meta RED is PACKAGE-SCOPED

Introduced by spec 0048.

`siblingRedCheck` resolves sibling test files for the edited production file, so the
failing test that authorises an edit must live in the **same package** as that file.
A source-scanning meta-test is a RED like any other: a perfectly good failing
structural test sitting in `tools/internal/speccraft` cannot authorise an edit in
`tools/cmd/speccraft-guard`, and the guard's refusal ("no failing test observed")
gives no hint that the test it wants is in the wrong directory.

- **Split a repo-wide routing/enumeration scan per package.** Spec 0048's plan had
  ONE test in `internal/speccraft` reaching into `cmd/speccraft-guard` by file path;
  the guard then refused the very edit that test was written to authorise. The
  shipped form is two: `statekey_normalizer_test.go` asserts the repo-wide single
  DEFINITION, and `statekey_routing_test.go` asserts that package's own call sites
  route through it. Each package pins its own call sites, so a new guard call site
  fails the guard's own suite — better coverage AND an authorising RED.
- **Anchor per function, per spec 0032.** Both scans locate `func X(` and search
  WITHIN that body; a whole-file search passes as soon as any function mentions the
  token and would clear a function deriving its own key.
- **Cross-package reach by file path is brittle anyway** — it hardcodes a relative
  path between two test trees.

## Language extensibility in `speccraft-guard`

Introduced by spec 0005.

- **Dispatch by language.** `tools/cmd/speccraft-guard/main.go` routes through `dispatchByLanguage(input, deps)`. Adding a new language is a localized change: implement a `<lang>Dispatch` function (following the `rustDispatch` template), inject any new dependencies through the `deps` struct, and add a case to `dispatchByLanguage`. Do not introduce parallel codepaths inside `processToolUse`.
- **Production wiring goes through `productionDeps()`.** The testability seam in `processToolUse(input, deps)` accepts injected fakes for `exec` and `runnerFor`. The production caller must use `productionDeps()` to wire the real `exec.Command` and `runner.AdapterFor` — constructing `deps{}` inline silently disables the real runner and gate, a bug we hit and fixed during spec 0005 implementation.
- **Runner-primitive adapter contract.** Per-language test runners implement `runner.Runner` (`Run(ctx, Request) (Result, error)`). Argv construction, output parsing, and outcome classification live entirely inside the adapter. No language-specific code in `tools/cmd/speccraft-guard`.

### Production-guard prologue is a shared tri-state helper

Introduced by spec 0010. When adding a new language dispatcher to `speccraft-guard`, route the red-phase preamble through `prodGuardPrologue` rather than re-implementing the active-spec / override / state-load checks inline. The helper returns one of three `prologueDecision` values:

- `prologueAllow` — the write is permitted unconditionally (override consumed); the dispatcher must return immediately.
- `prologueBlock` — the write is denied; the dispatcher must return the prologue's blocking error.
- `prologueContinue` — all common gates passed; the dispatcher must run its language-specific sibling-test check.

**Rationale:** Before `jsTsDispatch` was added, the red-phase preamble lived inline inside `goPythonProdGuard`. Copying it would have created two independent paths through override consumption and state loading — guaranteed drift the next time override or active-spec semantics changed. See `prodGuardPrologue` in `tools/cmd/speccraft-guard/main.go` as the canonical implementation.

## Templates (`templates/speccraft/`)

- Must remain stack-agnostic. No language- or framework-specific examples in default templates.
- Mirror the schema of the live `.speccraft/` files at the repo root, but with placeholder content.

### A capability key added to host-owned config is OPT-OUT; absence means permissive

Introduced by spec 0052.

`.speccraft/agents.toml`, like every file `/speccraft:init` copies into a host repo,
is **owned by that repo** and is never rewritten by an upgrade. So a new key added to
its schema must be **opt-out**: absence means the permissive value, and only an
explicit negative changes behavior.

- **Why.** Spec 0052's `reference_read` was drafted as required-and-absent-means-false.
  **Every already-initialized repo lacks the key**, so on the first `git pull` every
  configured reviewer would have become ineligible — an operationally breaking upgrade
  delivered by a schema change nobody ran. Absent → `true`; only
  `reference_read = false` refuses, with a named message.
- **Ship the explicit value in the template anyway.** `templates/speccraft/agents.toml`
  writes `reference_read = true` on every enabled entry, so a **fresh** init produces a
  file that states its capability rather than depending on the default. The default is
  for the installed base; the explicit value is for the next reader.
- **Assert per entry, not per file.** Parse the template agent-by-agent, so an agent
  added later that omits the flag (or reverts `input` to `argv`) **fails**, rather than
  passing on a whole-file grep that some other entry satisfies.
- **The migration nudge belongs in the runtime diagnostic, and the durable one in
  `/speccraft:sync`.** Spec 0052's argv budget refusal prints the literal
  `input = "stdin"` and the path `.speccraft/agents.toml`; surfacing a still-`argv`
  registry in the drift report is filed as the durable follow-up. Rewriting the user's
  file is not on the list.


- **Opt-out is right for a capability flag and wrong for `enabled` on a reviewer
  whose dispatch can fail the round.** An absent `enabled` means true, which is
  exactly how three `cli` entries came to be enabled in the shipped template:
  nobody ever wrote one. On a host without those binaries each dispatch fails,
  `responses_complete` is false, and **no `review.md` is written at all — even if
  another reviewer approved.**
- **The rule:** the shipped template enables only entries that need nothing
  installed, and disables the rest **explicitly**, with the reason written beside
  them — without the reason the next reader re-enables them to be helpful and
  reintroduces an inert round on every bare host. Existing host registries are
  **not migrated**; they own their copy, and the named per-agent failure is the
  nudge.

### (Optional, lowest confidence) C8 — one word, two namespaces

`aux-delegator` took a `mode` parameter meaning the kind of task while the
registry's `mode` means how an agent is reached; passing one where the other
belonged was a live defect in `/speccraft:spec:review`. When a new key reuses an
existing parameter's name, **rename the older one at the boundary**
(`mode` → `task_mode`), state the distinction where both appear, and update the
golden that pins the doc. Proposed only because it cost a real defect; it may be
too situational to be worth a section.

---

## External-tool boundaries

Introduced by spec 0011.

When an external tool (MCP server, LSP, code-intel indexer, structural linter, etc.) writes routing rules into the user's environment — typically via global CLAUDE.md installed by the tool's own setup command, or via the MCP server's own instructions surfaced to the model — speccraft must defer to those rules rather than maintaining a parallel copy.

Concretely:

- **No tool-specific routing in skills, commands, agents, or templates.** Skill files (`skills/*/SKILL.md`), command bodies (`commands/**/*.md`), subagent definitions (`agents/*.md`), and templates (`templates/speccraft/**`) must not tell the model which external tool to call, in what order, or under what conditions. That authority belongs to the tool itself.
- **Examples are allowed; recommendations are not.** A single mention framed as "such as <Tool>", "for example, <Tool>", or "e.g., <Tool>" is fine — it helps the user discover the ecosystem. Phrasing that reads as a speccraft recommendation ("prefer X", "use X", "X is the recommended way to ...") is not.
- **Install-suggestion prose is the one acceptable touch-point.** `/speccraft:init` may conditionally suggest installing a category of external tool when the user mentions a matching need (e.g. call-graph or symbol-search capabilities). Conditional discovery prose is value added; unconditional routing prose is duplication.
- **Speccraft owns what speccraft writes.** Spec lifecycle, TDD gate, `state.json`, project memory under `.speccraft/`, and the templates copied into host repos are speccraft's authority. Anything else (code-intel routing, formatting rules, language-server invocation, test-runner selection beyond what `speccraft-guard` requires) is the host environment's authority.

Rationale: the alternative is silent drift. The external tool's own guidance evolves on its own release cadence; speccraft's stale copy then conflicts with the live rule, and the model wastes attention resolving the conflict. The 2026-06-09 cgc + global CLAUDE.md collision that triggered spec 0011 is the concrete instance.

### A user-configured review adapter is not routing (spec 0054)

Spec 0054 adds two reviewer dispatch modes that reach external installs: `codex-plugin` (the Codex plugin's companion) and `subagent` (the orchestrating session's own Agent tool). Documenting them is **not** a violation of the rule above, and the distinction is worth stating because the next reader will otherwise apply the rule and delete the documentation.

- **The entry is the user's.** A `mode` in `.speccraft/agents.toml` is a line the user wrote, or accepted from the shipped template and left in place. Honouring it is speccraft executing a configured choice, not speccraft deciding which tool the model should reach for. The rule above governs *unconditional routing prose*; a registry lookup is the opposite — it has no opinion until the user supplies one.
- **Mechanism, not preference.** `skills/aux-agents/SKILL.md` and `templates/speccraft/agents.toml` may document what each adapter invokes, what it guarantees, and what to run when it is unavailable (`/codex:setup`). They may not say which to pick. The phrase rule above applies unchanged and is enforced mechanically: `tests/hooks/review-dispatch-docs.bats` greps both files for recommending phrasing and fails on it, with a premise row proving the pattern bites.
- **Every reviewer is refusable.** Each adapter reports a named failure the round records — `failed codex-plugin-unavailable <reason>`, `failed subagent-launch <reason>` — and the round finalizes around it. So an adapter whose tool is absent costs a named non-verdict, never a wrong answer. That is what makes documenting the mechanism safe: the documentation cannot create a dependency the round does not already handle.

What is still forbidden: telling the model to use one reviewer over another, ordering them, or describing either adapter as the better choice. The shipped template enables one of each vendor and explains the vendor trade-off; it does not rank them.

### Review snapshot + diff-focused re-review (spec 0035)

`/speccraft:spec:review --diff` runs a read-before-overwrite transaction: a single
`speccraft-state review-diff <spec-dir> --promote` reads `spec.md` once, diffs it
against the prior `review-snapshot.md`, and freezes the new snapshot from the same
bytes. The command sources every reviewer payload from that frozen
`review-snapshot.md` (never re-reading `spec.md`), classifies the round via the
provenance gate (`commands/spec/review.lib.sh::review_classify`: full-review /
short-circuit / scoped, gated on the prior `review.md` `reviewed_sha256` matching
the envelope `base_fingerprint`), and records the reviewed fingerprint with a
single atomic commit (`speccraft-state review-commit`). `changed_sections` are
structured `{kind,heading,ordinal,side}` anchors (kind: section | frontmatter |
preamble). `review-snapshot.md` is an inert artifact that persists in the closed
spec dir.

<!-- speccraft:note — review-snapshot.md byte-copies spec.md prose (which may
contain enforce: directives), so `speccraft-drift` excludes the whole `specs/**`
tree from its scan (drift.CheckFile), the same entry point the drift hook uses. -->

Two reusable mechanics fell out of this and generalize beyond `--diff`:

- **`speccraft.AtomicWriteFile(path, data, perm)` is the shared durable-write
  seam.** Same-directory temp (`path+".tmp"`) + `os.Rename` — the temp MUST be on
  the same filesystem as the target (same dir is the obvious choice) so the rename
  is a true atomic swap, not a cross-device copy; on any pre-rename failure the
  target is left byte-unchanged and the temp is cleaned up. Both the snapshot write
  (AC1) and the review.md commit (AC2) go through it, and the package-level
  `atomicRename` var is the injection point that makes the rename-failure /
  no-fingerprint-free-artifact fault-injection REDs deterministic. Prefer this over
  a hand-rolled write when a `.speccraft`/spec artifact must never be observed
  half-written (`WriteReviewSnapshot`/`WriteReviewFile` are the reference callers).
  Note: spec 0035 did NOT retrofit `saveStateLocked` onto it (the optional refactor
  was skipped); `AtomicWriteFile` is nonetheless the go-to for new durable writes.
- **A wholly-new `speccraft-state` subcommand is driven test-first through the
  `run()` seam, not `main()`.** Add the `case` inside `func run(args, stdout,
  stderr) int` and write the RED as `run([]string{"<subcmd>", …}, …)` unmarshalling
  a LOCAL envelope struct from captured stdout (the `detect_cmd_test.go` technique).
  Because the subcommand name is a string, the RED fails at RUNTIME with "unknown
  subcommand" instead of a build error — so it needs NO bootstrap override, unlike a
  brand-new exported `internal/speccraft` symbol (which does; that is the single
  AC13-budgeted T1 override). `review-snapshot`/`review-diff`/`review-commit` are the
  reference wirings.

### An aux review round: distinct artifact paths, and hash-compare before counting

Introduced by spec 0052, paid for by its own round 1.

Every agent in an aux round MUST be given a **distinct** artifact path, and the
synthesis MUST **hash-compare the raw outputs before counting verdicts**.
**Identical hashes across two agents are a dispatch bug, not agreement.**

- **The incident.** Round 1 dispatched both reviewers through `aux-delegator` to the
  **same** paths. Both returned **byte-identical** YAML — every concern, every
  suggestion, down to the same `spec 0014 farewell` citation. Two different models do
  not produce identical output. Re-running both CLIs directly with isolated paths
  produced three distinct hashes: the surviving round-1 artifact matched **neither**
  genuine run, and codex's real verdict (5,176 B) differed completely from what had
  been reported as codex's. The round-1 "codex" report was claude-p's output
  relabelled. See `specs/.archive/0052-*/review.md` §"Round-1 incident".
- **Why it is not a nit.** Without the hash check a round reports a quorum of N having
  actually consulted **one** model — the same failure the whole cross-model review loop
  exists to prevent, arriving through the dispatch layer instead of through the prompt.
  It is indistinguishable from real agreement at the quorum layer, and it reads as the
  *strongest* possible signal (two independent models converging) while being the
  weakest.
- **The rule, concretely.** One artifact per agent, named after the agent, inside the
  round's temp dir (`$REVIEW_ROUND_TMPDIR/<agent>.payload`, `<agent>.digests`). Record
  the digest of each raw output; if any two match, treat the round as a dispatch
  failure and do **not** count either verdict. Record the distinct hashes in `review.md`
  so the check is visible after the fact — this repo has done that since spec 0048
  ("all six outputs distinct md5s — no false quorum") and spec 0052 made it mechanical
  rather than a habit.
- **Canonical reference.** `commands/spec/review.md` step 3 (distinct `$ART`/`$DIG` per
  agent) and step 4 (hash-compare before counting); the two round predicates in
  `commands/spec/review.lib.sh` are what a refused or unattested reviewer falls into,
  so a dispatch bug cannot be laundered into a verdict.
