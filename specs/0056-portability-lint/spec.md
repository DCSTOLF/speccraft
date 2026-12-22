---
id: "0056"
title: "A portability lint: actionlint plus a retired-label policy check it cannot replace, the zsh unmatched-glob class, and a sweep blind to its own subject"
status: in-progress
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

⚠ **The pinned-label hazard is no longer live in this repo, and revision 2
failed to say so.** Spec 0050 already applied the convention *"do not pin a
runner label when the job's purpose is not tied to the label's version"*: all
nine `runs-on` values across `ci.yml` and `release.yml` are now
`ubuntu-latest` or `macos-latest`. So nothing here is currently broken, and any
check asserted against the real tree passes **trivially**. That is an argument
for a **prospective** policy (AC1a) and for **planted** fixtures, not for a
retrospective scan that would report green while seeing nothing.

So `actionlint` is still worth adding, but **for what it actually does**: a
genuinely unknown or mistyped `runs-on` label, malformed `if:` expressions,
bad `needs:`/matrix references, deprecated action versions, and shellcheck over
`run:` blocks. The incident that motivated this spec gets a **separate, local
policy check** — but a **PROSPECTIVE** one, which forbids pinning a runner
version at all rather than naming labels already dead (AC1a). **Neither check
detects a retirement**, and this paragraph previously claimed otherwise by
saying the policy check "encodes retirement as a repo decision"; round 4 caught
that as still contradicting AC1a after AC1a had already been rewritten.
Keeping the two apart is the point: a lint that claims a guarantee it cannot
deliver is worse than no lint, because it ends the search for the real check —
and this spec made that mistake twice about its own mechanisms before measuring
them.

**(2) Spec 0055 fixed ONE fatal zsh unmatched-glob loop and left EIGHT live.**
`review_round_sweep` was converted; these were not:

**Sites are keyed by FUNCTION NAME. The line numbers are hints only, and are
already stale** — review round 2 caught the `review.lib.sh` site listed at
`:1890` when it had moved to `:1893`, drifted by this spec's own Why (5) commit
*during the review*. No static guard, parity row or task may anchor on a line
number.

| function (file) | glob shape | how it defends (verified 2026-12-15) | realistic unmatched case |
|---|---|---|---|
| `sync_resolve_design_dir` (`commands/sync.lib.sh` ~179) | infix `"$id"-*/` | `[ -d "$m" ] && matches+=(…)` — **`&&` accumulate, no `continue`** | no design dir for that id — **the normal not-found path** |
| `ws_detect_members` (`commands/init.lib.sh` ~174) | bare `/*` | `[ -e "$child" ] \|\| continue` | an empty workspace root |
| `pm_next_id` (`commands/pm/new.lib.sh` ~20) | charclass `[0-9][0-9][0-9][0-9]-*` | `[ -d "$d" ] \|\| continue` | the **first brief ever** (the `max=0` branch the code explicitly anticipates) |
| `arch_next_id` (`commands/arch/new.lib.sh` ~20) | charclass (same) | `[ -d "$d" ] \|\| continue` | the **first design ever** (same) |
| `orch_find_member_spec` (`commands/arch/orchestrate.lib.sh` ~245) | **TWO operands** in one `for` | guards the **derived** `$spec`, never `$d` | `specs/.archive/` absent — true of most host repos |
| `review_hash_compare_outputs` (`commands/spec/review.lib.sh` ~1893) | suffix `/*.out` | `[ -f "$f" ] \|\| continue` | a round with no `.out` files |
| `consolidate_existing_domains` (`commands/spec/consolidate.lib.sh` ~156) | suffix `/*.md` | `[ -e "$d" ] \|\| continue` | no domain files yet |
| `consolidate_backfill_candidates` (`commands/spec/consolidate.lib.sh` ~380) | trailing-slash `/*/` | guards the **derived** `$d/spec.md`, never `$d` | a repo with no specs yet |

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

**(2a) A FOURTH zsh class, found by review round 2: `${array[0]}` — zsh arrays
are 1-indexed.** Two live sites, both **inside functions this spec already
converts** for the glob class:

- `sync_resolve_design_dir` (`commands/sync.lib.sh` ~183)
- `orch_find_member_spec` (`commands/arch/orchestrate.lib.sh` ~258)

Measured on `a=(hello)`:

| shell | `${a[0]}` |
|---|---|
| bash | `hello` |
| zsh with `set -u` | **FATAL** — `a[0]: parameter not set`, no survival marker |
| zsh without `set -u` | **silently empty** |

Both outcomes are wrong, and the silent one is worse. `orch_find_member_spec`
returning empty means *"no member spec back-references this design"*, so the
conductor **double-allocates** — the exact crash-safe adoption the function
exists to provide. Verified by execution: `sync_resolve_design_dir` with
exactly one matching design dir printed the path, `rc=0` and a survival marker
under bash, and under zsh died with `matches[0]: parameter not set`.

**This class is invisible to every test the glob fix will add**, and that is
why it belongs here rather than in a later spec. The glob rows exercise the
**empty** directory; this defect needs **exactly one match** — the SUCCESS
path. Converting the loop and leaving the index ships a function that enumerates
correctly and then dies, or silently returns nothing, on the one input it was
written to handle. `${BASH_SOURCE[0]:-$0}` is **not** an instance: `BASH_SOURCE`
is unset under zsh, so the `:-$0` default is what runs, which is precisely why
that idiom is the sanctioned one.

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

- **A new `lint.yml`** — not a job inside `ci.yml` — carrying pinned
  `actionlint` over `.github/workflows/`, a local **version-pin policy** check,
  and `claude plugin validate`. A separate file because the lint must run on
  **feature-branch pushes**, and widening `ci.yml`'s trigger would drag the
  macOS and devcontainer jobs onto every push (AC6a). No macOS runner, no
  credentials. Provisioning is **two pinned binary fetches** — `actionlint`
  and the `claude` CLI — **plus Go modules via `go mod download`** (AC1b). The
  module fetch is not new: `tools/` already requires `BurntSushi/toml`, and
  `actions/setup-go` caches it.
  The two label checks stay distinct on purpose: `actionlint` owns *"is this
  label known?"*, the policy check owns *"may this repo pin a version at
  all?"*. **Neither detects a retirement** — see Why (1) and AC1a; the policy
  check is prospective, preventing the next pin rather than catching the last.
- **Make the eight glob loops null-safe in place**, with a shell-guarded
  `setopt local_options null_glob` under `[ -n "${ZSH_VERSION:-}" ]`, rather
  than converting them to `find`. Revision 2 planned the conversion; round 2
  measured the option and it preserves symlink following, order and dotfile
  exclusion by construction, which the conversion put at risk (AC3). Add a
  static guard forbidding an **unguarded** glob loop.
- **Fix both `${matches[0]}` sites** — zsh arrays are 1-indexed, and the
  failure is either fatal under `set -u` or silently empty without it (Why
  (2a)). Both live inside functions this spec already touches.
- Narrow `mention_only_filter`'s **`() {` clause** (that clause is the
  blindness), and re-anchor the builder-name clause to **command position** —
  exempt a builder where it is the *invoked command*, so a second command on
  the same line is still scanned.
- Every fix gets a parity row that **EXECUTES** the body under bash and zsh,
  because bats runs under bash and cannot otherwise see any of this — with a
  **post-call survival marker**, since a zsh `nomatch` or a bad index takes the
  interpreter with it and is otherwise indistinguishable from a non-zero return.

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

1a. **A local `runs-on` POLICY check forbids a VERSION-PINNED runner label
   unless an adjacent comment justifies the pin.** **"Adjacent" is an EXACT
   position, not a vibe:** the justification is a `#` comment on the line
   **immediately preceding** the `runs-on:` line, or a trailing `#` comment on
   the `runs-on:` line itself. Nothing else counts — a justification elsewhere
   in the job, or in the workflow header, does not satisfy it, because a
   position-free rule degenerates into "some comment exists somewhere in the
   file". Fixtures pin both accepted positions and at least one rejected one
   (a comment two lines above). This replaces revision 2's
   retired-label list, which review round 2 showed defeats itself: a hand-kept
   list only learns of a retirement **after someone adds the entry**, and that
   happens after the outage — so on 2026-09-30 it would have been **exactly as
   blind as `actionlint`**, by the very argument Why (1) uses to reject
   `actionlint`. A spec cannot use an argument to kill one mechanism and then
   adopt a mechanism the same argument kills.

   The version-pin policy is **prospective** instead: it catches the *next*
   retirement before it happens, because a label that cannot be pinned cannot
   go stale. It also encodes a convention this repo **already holds** —
   spec 0050's *"do not pin a runner label when the job's purpose is not tied
   to the label's version"*.

   ⚠ **The real tree passes this trivially TODAY, and the spec says so rather
   than claiming coverage.** Round 2 verified that spec 0050 already replaced
   every pin: all nine `runs-on` values in `ci.yml` and `release.yml` are
   `ubuntu-latest` or `macos-latest`, so **zero version-pinned labels remain**.
   A real-tree run is therefore a **regression floor**, not a discovery, and on
   its own it is inert. The biting evidence must be **planted positives and
   negatives**: a pinned label with no justifying comment **fails**, the same
   label with an adjacent justification **passes**, and a job whose purpose
   genuinely is tied to a version keeps its pin and stays green.

   A retired-label list MAY be kept as a secondary floor — it does stop a
   known-dead label from coming back — but if kept it must state in its own
   comment that it **detects no retirement**.

1b. **The `runs-on` grammar the policy understands is enumerated, and anything
   outside it FAILS CLOSED.** Both reviewers raised this independently: a line
   grep for `runs-on:` cannot see a label arriving through `${{ matrix.os }}`,
   the array form `runs-on: [self-hosted, macos-14]`, or a `group:`/`labels:`
   mapping. A check blind to those **passes while seeing nothing**, which is
   this repo's recorded inert class. So the check parses YAML rather than
   grepping lines, handles the scalar / sequence / mapping forms explicitly,
   resolves `matrix` values where they are statically enumerable, and **errors
   on any form it does not understand** rather than skipping it. Each handled
   form gets a fixture; the unhandled-form path gets one proving it fails
   rather than passes.

   **The parser is NAMED: Go, in this repo's existing `tools/` module**, as a
   subcommand alongside `speccraft-state`/`-guard`/`-drift`. Both reviewers
   objected that revision 3 required YAML parsing without saying what does the
   parsing.

   ⚠ **Revision 4 justified this with "no third network fetch". That was FALSE
   and is corrected.** Verified in round 4: `tools/go.mod` requires exactly one
   module (`github.com/BurntSushi/toml v1.3.2`), does **not** declare
   `gopkg.in/yaml.v3`, and `tools/` has **no vendor directory**. Adding the
   dependency is a real module-proxy fetch on a cold runner.

   The honest accounting, which AC2's budget line must match: the job fetches
   the pinned `actionlint` binary, the pinned `claude` CLI, and **Go modules
   via `go mod download`** — a category that already exists for `toml`, so
   `yaml.v3` adds one module to an existing step rather than a new kind of
   fetch, and `actions/setup-go` caches it. The new dependency must be
   **pinned in `go.sum`**, and a row asserts `go.mod`/`go.sum` declare it, so
   the parser cannot silently become an undeclared import.

   Go is still the right choice: it is covered by the existing macOS Go runner,
   and `yaml.v3` gives the sequence/mapping/scalar discrimination AC1b depends
   on, which a line grep cannot do at all. `yq` is **rejected**: a genuinely
   new pinned binary fetch, absent on the macOS job, and itself a shell-out of
   the kind spec 0050's checksum ruling moved *away* from.
2. **`claude plugin validate` runs in the same `lint.yml` job, and its OUTPUT
   is the oracle — never its exit status**, which is `0` whether or not it warns. A
   fixture with a bare `${CLAUDE_PLUGIN_ROOT}` placeholder makes it report, and
   a row branching on `$status` is explicitly forbidden as inert (spec 0055
   measured exactly 5 warnings before the fix and 0 after, at exit 0 both times).

   **Because the oracle is output, ABSENCE OF A WARNING IS NOT A PASS** — it is
   also what a missing binary, an aborted run, or a run pointed at the wrong
   directory produces. So the gate requires **positive evidence that validation
   executed against the intended target**: a **recognized success output**, not
   merely a quiet exit and an echoed path (round 2's point — echoing the
   requested path and seeing exit 0 still admits a validator that printed
   nothing or validated something else). A non-zero *invocation* failure
   (binary absent, crash, unreadable root) **fails the job on its own**,
   separately from warning classification. Controls: **silent success**,
   **wrong target**, and **invocation failure** must each be shown to fail.
   Without that split, the most likely way this check dies is silently —
   exactly how it went un-run for the repo's entire history before spec 0055
   invoked it once.

   **The `claude` CLI is PINNED, for the same reason AC1 pins `actionlint`:**
   the oracle is output text, so a CLI upgrade that rewords or drops the
   warning silently changes what this gate tests.

   **Provisioning, stated once and consistently** (rounds 4 and 5 both caught
   revision 5 fixing this in AC1b and leaving What and AC2 contradicting it —
   the same fix-one-site-leave-another shape as the AC6 wording): **two pinned
   binary fetches** (`actionlint`, `claude`) **plus `go mod download`** for the
   Go parser. A **cold-cache** row proves the job provisions from scratch,
   because every other row here would pass on a warm runner while the job is
   unbuildable on a cold one.

   ⚠ **The cold-cache MECHANISM is named, not just the environment.** Revision
   6 asked for "a runner with no `setup-go` cache and no pre-installed CLI",
   which round 6 correctly called unimplementable as a bats row: a test on a
   warm dev host cannot conjure that environment, so the row would either not
   exist or quietly assert nothing — the inert shape this AC exists to prevent.
   The mechanism is a **dedicated `lint.yml` job** (or step) that sets
   `actions/setup-go` with **`cache: false`** and resolves its tools from a
   **clean PATH**, so provisioning is exercised on every run rather than
   simulated. A fresh-container run is an acceptable equivalent. What is **not**
   acceptable is a bats row claiming to test cold provisioning, since the
   environment is the assertion and bats cannot create it.
3. **All eight glob loops become zsh-safe by making the GLOB itself null-safe,
   not by replacing the glob.** Each affected function opens with a
   shell-guarded option change — `[ -n "${ZSH_VERSION:-}" ] && setopt
   local_options null_glob` — so an unmatched pattern expands to **nothing**
   under zsh instead of aborting the interpreter, and bash is untouched.

   **This supersedes revision 2's `find`-fed-through-a-here-doc conversion,
   which is now explicitly REJECTED for these sites.** Review round 2 measured
   the alternative: under zsh an empty directory yields zero iterations with
   the caller surviving, a populated one yields the correct entries, and bash
   is unchanged in both. The conversion bought **three new risks to remove
   one** — a newline-delimited listing splits legal filenames, `-type d`/`-type
   f` silently narrows the accepted set because today's `-d`/`-f`/`-e` tests
   **follow symlinks**, and the glob's dotfile exclusion and sort order have to
   be re-established by hand. `null_glob` preserves symlink following, order
   and dotfile exclusion **by construction**, because it is still the same
   glob. `local_options` scopes the change to the function, so no caller's
   options are mutated.

   Two consequences are explicit rather than implied:

   - **The existing `[ -e/-d/-f ]` guards STAY.** Under `null_glob` they become
     dead on the unmatched path, but they remain the defence against a path
     that matched and then vanished between glob expansion and loop body — a
     real TOCTOU window, since the round dirs and spec dirs these loops walk are
     mutated by concurrent commands.

     They also still do real filtering work — **but not uniformly, and
     revision 5 got this wrong.** Measured:

     | guard | on a mismatched node type | filters? |
     |---|---|---|
     | `-f` (`review_hash_compare_outputs`) | a **directory** named `*.out` | ✅ rejects |
     | `-d` (`pm_next_id`, `arch_next_id`, …) | a **plain file** named `NNNN-x` | ✅ rejects |
     | `-e` (`consolidate_existing_domains`) | a **directory** named `*.md` | ❌ **accepts it** |

     Revision 5 claimed the `-e` guard rejects a directory named `*.md`. It does
     not: `-e` is true for a directory. The honest statement is that `-f` and
     `-d` filter by node type and `-e` does not filter at all beyond existence —
     so `consolidate_existing_domains` would happily treat a directory named
     `x.md` as a domain file. Removing or strengthening the guards is a second
     change this spec is not making; stating their actual effect correctly is
     not optional, because "the guards still earn their keep" was the argument
     for retaining all eight.
   - **`local_options` must be proven to RESTORE the caller's options.** The
     whole safety argument for changing a shell option inside a library
     function is that the change does not escape, and nothing currently asserts
     it. A row sets `null_glob` **off** in the caller, runs the function, and
     asserts the option is off again afterwards — and a second row asserts the
     reverse, that a caller which already had it **on** still has it on. The
     guard also pins **placement**: the `setopt` must precede the loop in the
     same function, since a `local_options` in a *different* function restores
     before the loop ever runs and would look correct while doing nothing.

     ⚠ The restore rows must also cover the **error-return paths**, not just a
     clean fall-through. `sync_resolve_design_dir` and `orch_find_member_spec`
     both `return` non-zero from inside the function (ambiguity, read failure,
     and now the new readability check), and an option that restores only on the
     success path leaks `null_glob` into the caller on exactly the runs where
     something already went wrong — the hardest case to notice and the one most
     likely to change a caller's later behaviour.
   - **A SCAN ERROR must not read as "nothing found".** With `null_glob`, an
     unreadable parent directory and an empty one both produce zero iterations,
     so `pm_next_id`/`arch_next_id` would allocate `0001` on a permissions
     failure. **The contract is stated PER SITE, as a table in `plan.md`, not
     delegated to implementation** (round 3's standing objection: naming only
     the allocators leaves the other six functions' scan-error behaviour
     undefined). Each of the eight rows fixes the outcome for an **absent**
     parent, an **empty** parent, and an **unreadable** parent:

     **Every cell below is MEASURED, not inferred.** Revisions 4 and 5 each put
     an unmeasured cell in this table and each was wrong; the measurements are
     recorded beside the claims.

     | function | absent parent | empty parent | unreadable parent (**measured**) | fixed here? |
     |---|---|---|---|---|
     | `pm_next_id`, `arch_next_id` | `0001` (documented: "absent or empty") | `0001` | **`0001`, rc=0 — allocates a COLLIDING id** | ✅ **YES** — fail closed |
     | `orch_find_member_spec` — `specs/` operand | empty, exit 0 | empty, exit 0 | **hides a match → false zero / false single** | ✅ **YES** — per operand |
     | `orch_find_member_spec` — `specs/.archive/` operand | empty, exit 0 (**archive absent is NORMAL**) | empty, exit 0 | **returns `0001-a` rc=0, HIDING a ≥2 ambiguity** | ✅ **YES** — per operand |
     | `sync_resolve_design_dir` | "no design dir" error | same error | **errors, but MISATTRIBUTES the cause** (`sync: no design dir for 0003`) | deferred — **0057** |
     | `ws_detect_members` | empty member list | empty member list | rc=0, silently empty | deferred — **0057** |
     | `consolidate_existing_domains` | empty set | empty set | rc=0, silently empty | deferred — **0057** |
     | `consolidate_backfill_candidates` | empty set | empty set | rc=0, silently empty | deferred — **0057** |
     | `review_hash_compare_outputs` | **`return 2` + explicit error** | rc=0, no outputs to compare | **rc=0 SILENTLY — a vacuous guard pass** | deferred — **0057** |

     ⚠ **`orch_find_member_spec` is IN SCOPE, and revision 5's reason for
     deferring it was a premise that measurement destroyed.** Revision 5 said
     the non-allocator sites "degrade to a silent empty result, which is wrong
     but not destructive". Measured, with an `informed-by: [design/0003]`
     fixture present in **both** trees:

     - archive readable → `orchestrate: ambiguous adoption: 2 member specs
       back-reference design/0003` — correctly refuses.
     - archive **unreadable** → returns `0001-a`, **rc=0**. The ambiguity is
       silently hidden and the conductor **adopts a member spec the function
       exists to reject**.

     That is data corruption by the same standard used to justify fixing the
     allocators, and Why (2a) already said an empty result here makes the
     conductor double-allocate. The function's own doc comment promises *"a
     get-frontmatter READ failure on any candidate → error (never a false
     zero-match)"* — it guards an unreadable spec **file** and not an
     unreadable parent **directory**, so the stated invariant is already false
     for a mechanism its author anticipated one case away.

     Because the loop has **two operands**, the readability check is **per
     operand**. Required rows, each asserting an **absolute** outcome: archive
     unreadable with a back-reference in both trees → **refuse**, never
     `0001-a`; active tree unreadable → refuse; both unreadable → refuse.

     ⚠ **The archive-absent control must be CONDITIONED ON THE ACTIVE TREE.**
     Revision 6 stated it unconditionally — "archive absent → still empty/exit
     0" — which round 6 caught as contradicting AC3a and risking the very
     double-allocation this site is being fixed for: an absent archive with a
     live active match must return **the match**, not empty. Split into two
     rows:

     | archive | active tree | expected |
     |---|---|---|
     | absent | **no** match | empty, exit 0 |
     | absent | **one** match | **the slug**, exit 0 — never empty |

     An absent archive is a routine host-repo layout, so neither row may become
     an error; that is what separates *absent* from *unreadable* here.

     ⚠ **`review_hash_compare_outputs`: revision 5's cell was FALSE.** It
     claimed `return 2` on an unreadable dir and called it "preserved". Only the
     **absent** case was ever verified. Measured: `[ -d "$dir" ]` succeeds on an
     unreadable directory, so the function proceeds, the glob yields nothing,
     and it reports *"all outputs distinct"* at **rc=0** — a **vacuous pass of
     the false-quorum guard**, the wrong answer wearing the right answer's
     clothes. The absent-case `return 2` **is** preserved; the unreadable case
     is a **known defect, explicitly deferred to 0057**, and the spec says so
     rather than implying the guard is sound.

     **Three SEPARATE control rows are required** (round 5 asked, revision 6
     corrected the table but never required the rows — a table is documentation,
     a row is a test):

     | row | expected | status |
     |---|---|---|
     | round dir **absent** | `return 2` + the named error | **pinned here** — regression floor |
     | round dir **empty** | rc 0, **clean stdout AND clean stderr** | **pinned here** |
     | round dir **unreadable** | rc 0 today — a **vacuous guard pass** | **pinned as a KNOWN DEFECT**, xfail-style, deferred to 0057 |

     The unreadable row is written **now** even though the fix is deferred, and
     asserts today's wrong behaviour explicitly. That is deliberate: it makes
     the defect visible in the suite instead of resting in prose, and when 0057
     fixes it the row fails loudly and must be updated — which is the only
     mechanism that stops a deferred defect from being silently forgotten.

     ⚠ **`review_hash_compare_outputs` keeps its `return 2`.** Revision 4's
     table said "treat as no outputs to compare", which round 4 showed would
     **weaken an existing review-integrity check** — the guard that makes a
     false quorum detectable. A vanished round dir must stay a named error, not
     a quiet "nothing to compare". Verified: it returns 2 today on an absent
     dir. The spec came within one table cell of disabling the guard that
     caught this spec's own round-1 problem.

     ⚠ **`orch_find_member_spec`'s two operands are INDEPENDENT.** Its loop is
     `for d in "$root"/specs/*/ "$root"/specs/.archive/*/` — two separate
     parents, so an unreadable `specs/` and an unreadable `specs/.archive/`
     are distinct failures and a single row lets an implementation check one
     and claim both. Note the asymmetry: an **absent** archive is normal, an
     **unreadable** one is not.

     **THREE sites are fixed here** — `pm_next_id`, `arch_next_id` and
     `orch_find_member_spec` — because in each the wrong answer **corrupts
     data**: a colliding allocated id, or an adopted member spec that should
     have been refused. The remaining five are deferred to **spec 0057**, and
     they are NOT one behaviour: one misattributes its error, one is a vacuous
     guard pass, three are genuinely silent-empty (see the measured column).
     Saying "silent empty" of all of them was wrong in three distinct ways.

     ⚠⚠ **The check is READ *AND* SEARCH access — `[ -r ]` ALONE IS INERT, and
     so is an ENUMERATION-ONLY probe.** Measured on the allocator's REAL
     pattern, `"$tree"/[0-9][0-9][0-9][0-9]-*`, with one existing child:

     | mode | `-r` | `-x` | `-r && -x` | glob expands to | passes `[ -d ]` |
     |---|---|---|---|---|---|
     | `000` | no | no | FAIL | 0 names | 0 |
     | `0100` | no | **yes** | FAIL | **0 names** | 0 |
     | `0300` | no | **yes** | FAIL | **0 names** | 0 |
     | `0400` | **yes** | no | FAIL | **1 name** | **0** |
     | `0600` | **yes** | no | FAIL | **1 name** | **0** |
     | `0700` | yes | yes | PASS | 1 name | 1 |

     Required check: **`[ -r "$d" ] && [ -x "$d" ]`**. `-r` alone is wrong at
     `0400` **and** `0600`; **`-x` alone is wrong at `0100` and `0300`**, where
     the directory is searchable but not listable, so the glob yields **no
     names at all** and the allocator returns a colliding `0001` while an
     `-x`-only guard reports the tree is fine.

     ⚠ **Read the last column as a COUNT, not as a verdict on `stat`.** It is
     "how many expanded names passed `[ -d ]`", and `0` arises two different
     ways: at `0400`/`0600` one name expands and **its stat fails** (no search),
     while at `0100`/`0300` **no name expands at all**, so there is nothing to
     stat — and a stat of a *known* path there **succeeds**, measured. The
     visible `0` is identical and the mechanism is opposite. Stating it matters
     because an implementer reading `0` at `0100` as "search access is not
     enough to `stat`" would conclude an `-x` test is pointless and keep the
     `-r`-only guard — re-deriving the error this row exists to catch, from this
     row.

     ⚠ **The `0100` row exists because the other four cannot see an `-x`-only
     guard.** Measured across the mode set revision 8 specified — `000`, `0400`,
     `0600`, `0700` — an `-x`-only implementation denies at `000`/`0400`/`0600`
     and admits at `0700`, which is **exactly what `-r && -x` does**. All four
     rows would be green against a second wrong implementation. `0100` is the
     discriminating row for that mutation, and it is the mirror image of `0400`:
     one bit each, opposite bits, and the conjunction is the only check that
     fails both. `0300` is measured here and is deliberately **not** a required
     fixture — the `0400`/`0600` pair already pins "the write bit does not
     help", so a second pair of that shape would be redundant rather than
     discriminating.

     ⚠ **Revision 7 said "glob enumeration requires search access" and offered
     "testing enumeration directly" as an acceptable alternative. BOTH were
     wrong, and round 7 caught it.** Directory **read** permission is enough to
     *list names*, so the glob **does expand** at `0400`/`0600`; it is `[ -d ]`
     — a `stat`, which needs **search** — that fails for every entry. The
     visible symptom is the same wrong `0001`, but the mechanism is not, and the
     consequence is concrete: **an enumeration-only probe sees a name at `0400`
     and concludes the directory is fine**, re-admitting the id collision. The
     enumeration-only alternative is therefore **WITHDRAWN**. Any probe used
     instead of `-r && -x` must test *both* listing and `[ -d ]`.

     ⚠ Revision 7's five-mode table was measured with `"$1"/*/` — a
     **trailing-slash** pattern, which forces a directory check during expansion
     and so reports 0 entries at `0400`. That is **a different glob from the one
     the allocators use**. Measuring the wrong construct produced a table that
     was internally consistent and still false about the code; the numbers above
     are re-measured against the real pattern.

     **Required fixtures per in-scope site**, and the mode set is the point:

     - `000` — neither bit. Bites, but **cannot discriminate**: a wrongly
       written `-r`-only check passes this row, and so does an `-x`-only one.
     - **`0400`** — readable, not searchable. **Discriminates `-r`-only.**
     - **`0600`** — readable and writable, not searchable. A second
       discriminating mode neither reviewer named; included because `0400` alone
       invites a `-w`-flavoured mis-fix.
     - **`0100`** — searchable, not readable. **Discriminates `-x`-only**, which
       the four modes above agree with on every row.
     - `0700` — the positive control: the loop must still do its work.

     **"Fail before the fix" applies to the DENIAL rows only** — `000`, `0100`,
     `0400`, `0600`. Revision 7 required it of *every* permission fixture, which round 7
     showed is unsatisfiable for `0700`: the allocator already returns the
     correct next id there, so the positive control is green **before and after**
     the fix, by design. A positive control that must first fail is not a
     control; conflating the two would have forced an implementer either to
     break working behaviour or to quietly drop the row.

     **Two mutations must be proved, one per discriminating row**, because a
     single-bit guard can be wrong in either direction and `000` sees neither:

     - the `0400` row against an **`-r`-only** implementation, and
     - the `0100` row against an **`-x`-only** implementation.

     Each mutation must red **its own** row and no other reasoning is accepted
     for it: a mutation that reds some row somewhere proves only that the suite
     has a row, not that this row bites.

     The failure is an **absolute, distinctly named error** — never the
     ambiguity message, which would make an unreadable tree indistinguishable
     from a genuine double back-reference, and never a silent empty.

     ⚠ **`chmod` does not restrict root, so EVERY chmod-based row in this AC
     skips under uid 0 with a named reason** — the three in-scope sites' denial
     rows **and** the `review_hash_compare_outputs` known-defect row below.
     Round 7 caught that this clause sat inside the in-scope fixture list and so
     did not visibly reach that row; under root a mode-`000` round dir is still
     enumerable, so the row would pass for the wrong reason (an
     empty-but-readable dir) and — worse — **would fail to go red when 0057
     fixes the defect**, defeating the one mechanism that makes the deferral
     self-correcting.

   **Revision 2's claim that `orch_find_member_spec` needs active-before-archive
   PRECEDENCE was false and is withdrawn.** Verified in round 2: the function
   rejects **≥2 matches as ambiguous** (`0` → empty, `1` → that one, `≥2` →
   error) and selects no winner at all, so traversal order does not affect its
   result. Implementing a precedence rule would have **silently weakened**
   crash-safe adoption by converting a detected ambiguity into a silent pick.
   The ambiguity error is **preserved across both trees**, pinned by a fixture
   carrying the same id in `specs/` *and* `specs/.archive/`.

   A static guard forbids an **unguarded** glob loop across `commands/` and
   `hooks/` — the glob is no longer the violation, the missing `null_glob`
   guard in the enclosing function is — and is **mutation-tested against EVERY
   syntactic variant the eight sites exhibit**: bare `/*`, suffix `/*.md`,
   trailing-slash `/*/`, an infix `"$id"-*/`, a bracket class, and **two glob
   operands in one `for`**. A guard mutation-tested on `for x in "$dir"/*`
   alone matches four of the eight (see Why (2)) and passes the rest. The guard
   must also be shown **not** to fire on a comment or on prose describing the
   hazard: `review-round.lib.sh` (two sites) and `review-codex.lib.sh` all
   carry the shape inside comments explaining why it was removed, and a guard
   that reds the tree on its own documentation gets weakened rather than
   obeyed (spec 0049's recorded class).

3a. **Both `${matches[0]}` sites are fixed in the same pass** — `${matches[1]}`
   is not the fix, since bash and zsh disagree on what index 1 means. Use a
   form both shells agree on for "the only element", and pin it with controls
   under **bash, zsh, and zsh with `set -u`** (Why (2a) measured all three
   diverging). The required rows are **single-match** and **multi-match**, not
   the empty case: this defect lives on the SUCCESS path and every glob row in
   AC4/AC5 exercises the empty one. The multi-match row must show the
   **ambiguity error still fires**, so the index fix cannot quietly become a
   first-match pick. Each row asserts exact stdout, stderr separately, the
   status from **within** the calling shell, and a post-call survival marker.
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

   ⚠⚠ **PARITY IS NOT ENOUGH FOR THE UNREADABLE CASE, and this is the round-4
   finding that turns this spec's thesis on its own harness.** A parity row
   compares the two shells; it is structurally blind to a defect they
   **share**. Measured: an unreadable parent makes `pm_next_id` print `0001`
   with `rc=0` under **bash**, and `null_glob` yields the identical result
   under zsh — so the shells agree, the parity row passes, and the answer is
   wrong in both. `arch_next_id` behaves identically, and the output is
   **byte-identical to the legitimate empty-tree result**, so no comparison
   after the fact can separate them.

   Therefore the unreadable rows assert an **ABSOLUTE expected outcome** (fail
   closed, allocate nothing), not agreement between shells. Parity rows pin
   *portability*; only an absolute assertion pins *correctness*. Spec 0055's
   lesson was "a check cannot catch a hazard in a dimension it does not vary" —
   and a two-shell harness does not vary **correctness**, which is how this
   spec nearly shipped a lint whose own evidence harness could not see the
   defect it was measuring.
5. **Each fixed loop carries a POSITIVE control beside the negative**: it must
   still do its work on a **non-empty** directory. A fix that reached green by
   never iterating would satisfy the negative just as well — this is spec
   0055's recorded "it no longer aborts" trap, and `null_glob` makes it sharper
   rather than milder, since the option's whole effect is to turn a non-match
   into zero iterations. The control must also cover **exactly one** match, not
   only "more than zero" — that is the arity on which Why (2a)'s index defect
   lives.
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
   the row that proves **both** changes landed: the `() {` clause narrowed AND
   the builder names anchored to command position. (Revision 5 left this
   sentence saying the narrowing was "keyed on names rather than on the `() {`
   shape" — the rev-3 framing, which the table below withdraws. It is neither
   one nor the other: it is both.) The exempt set is an enumerated, commented
   list, and a row asserts that a name NOT on it is not exempted by resembling
   one.

   ⚠ **Revision 3 said the exclusion should be "anchored on the
   function-DEFINITION form". That was WRONG and is withdrawn** — round 3
   verified it would have broken the sweep against the real tree, i.e. it
   contradicted this AC's own stay-green clause. The filter already has **two
   independent clauses**, and revision 3 conflated them:

   | clause | purpose | fate |
   |---|---|---|
   | `\(\)[[:space:]]*\{` | exempt function **management** lines (`tac() {`, `unset -f tac`) | **this is the blindness** — narrow it to lines where the GNU token is the function being *named*, so `f() { grep -P "x"; }` is no longer swallowed |
   | `make_gnu_tool\|make_bsd_path\|make_versioned_tool\|make_digest_tool` | exempt fixture-builder **calls** | **re-anchor to COMMAND POSITION** (see below) |

   The builder exemptions cover **INVOCATIONS, not definitions** — verified:
   `no-gnu-userland.bats:176` is `make_gnu_tool "$FIX/extra" tac` and
   `spec-review-payload.bats:505` is
   `make_digest_tool "$TEST_DIR/gnu" sha256sum "$GNU_HEX"`. Anchoring on the
   definition form drops both exemptions and reds the real tree. So the
   narrowing that fixes Why (3) is to the **`() {` clause**, which the builder
   names never needed in the first place.

   **TWO formulations have now failed, and the third is the ruling.** Both
   reviewers independently showed revision 4's "unanchored by position" also
   cannot work: the builder clause is a **whole-line `grep -vE`**
   (`tests-portability-sweep.bats:51`), so `make_gnu_tool "$d" tac; grep -P x`
   stays suppressed, and no narrowing of the `() {` clause reaches it.

   | formulation | fails because |
   |---|---|
   | rev 3 — anchor on the **definition** form | the real exemptions are INVOCATIONS, so the real tree reds |
   | rev 4 — keep it **unanchored by position** | a whole-line match suppresses the very case AC6 calls discriminating |
   | **rev 5 — anchor to COMMAND POSITION** | ✅ satisfies both |

   The builder is exempt **only where it occupies the command position**;
   every other command on the line is scanned on its own. That keeps both
   verified real-tree invocations exempt (`make_gnu_tool "$FIX/extra" tac`,
   `make_digest_tool "$TEST_DIR/gnu" sha256sum "$GNU_HEX"`) while catching a
   GNU execution that merely *shares* their line.

   ⚠⚠ **What is exempt is the whole SIMPLE COMMAND headed by the builder — the
   builder word together with its argument words, up to the next separator —
   not the builder word alone.** The scope has to be spelled out because **in
   every exempt row the GNU token is an ARGUMENT, never the command word**:
   `tac` in `make_gnu_tool "$FIX/extra" tac`, `sha256sum` in
   `make_digest_tool … sha256sum …`. A filter that exempted only the builder
   word would still scan `tac` in its argument list and flag
   `no-gnu-userland.bats:176` — reddening the real tree, which is this AC's own
   stay-green clause, and contradicting fixture rows 1, 8 and 9. "Exempt the
   builder" was true of what the rule is *for* and false of what an
   implementation must actually do.

   This is also what makes the command-position anchor load-bearing rather than
   decorative: rows 1 and 11 carry the **same builder and the same `tac`
   argument**, and differ only in whether the builder heads a simple command.
   Row 1's `tac` is inside the exempt command's argument list; row 11's is
   inside a `$(…)`, which is not a separator, so its command is not exempt and
   `tac` is scanned.

   **The exempt span therefore has TWO terminators, and `{` is the second
   one.** It ends at the next separator, at an opening `{`, or at end of line —
   whichever comes first. And a builder name **immediately followed by `()` is
   a DEFINITION, not an invocation, so the builder exemption does not apply to
   it at all** — which is the same distinction this AC drew at the top ("the
   builder exemptions cover INVOCATIONS, not definitions"), now carried into the
   span rule instead of being left to the reader.

   ⚠ Both clauses exist because **fixture row 5 fails without them**. In
   `make_gnu_tool() { grep -P x; }` the builder sits at the start of the line,
   which the definition calls command position; with the span running "to the
   next separator" that span reaches past `{` and swallows the `grep -P x` in
   the body, making row 5 **exempt** where the table says **CAUGHT** — the
   definition-versus-table shape again, inside the paragraph written to fix the
   definition-versus-table shape. Row 5 is the fixture that pins both
   terminators, and that is precisely why both reviewers demanded it: it is the
   only row where the two clauses meet.

   **"Command position" is DEFINED, not left to intuition**, since an
   under-specified anchor is how both previous formulations failed. A builder
   name is in command position when it is the command word of a simple
   command — i.e. at the start of the line, or immediately after `;`, `&&`,
   `||`, `|`, a **grouping** `(` or `do`/`then`/`else` — **plus two explicit
   carve-outs**:

   - **leading `NAME=value` assignment words are SKIPPED** before identifying the
     command word, so `FOO=1 make_gnu_tool …` has `make_gnu_tool` in command
     position;
   - **`run` is TRANSPARENT**, so `run make_gnu_tool …` likewise has
     `make_gnu_tool` in command position.

   ⚠ Round 7 caught that revision 7's enumerated separator list **excluded**
   both forms while the table immediately below marked them as *in* command
   position — the definition contradicted its own table, and an implementer
   following the definition literally would have produced the opposite
   behaviour. The carve-outs are the definition, not commentary on it.

   ⚠⚠ **A `(` is a separator ONLY as a subshell's grouping `(`, NEVER as the
   `(` of a command substitution `$(`.** Round 8 caught the third instance of
   this same definition-versus-table shape: revision 8's separator list said
   plainly `(`, and `make_bsd_path` in `v="$(make_bsd_path tac)"` *does*
   immediately follow a `(` — so by the definition it was in command position
   and therefore **exempt**, while the awkward-forms table above and fixture row
   11 both say **NOT exempt / CAUGHT**. One `(` had to mean two things and
   silently meant the wrong one. The discriminator is the **preceding
   character**: a `(` immediately preceded by `$` opens a command substitution
   and is **not** a separator. For the avoidance of the same bug in the other
   spelling, a backtick is **not** a separator either; `` v=`make_bsd_path tac` ``
   is a command substitution and is treated exactly as the `$(…)` form.

   The rule is stated in terms of the characters an implementation actually
   inspects, because "command position" read as ordinary shell semantics gives
   the opposite answer here: inside a substitution the builder genuinely *is*
   that sub-command's command word. This filter deliberately departs from that,
   and the departure is justified by measurement two paragraphs below — it is a
   narrowing, so it can only ever catch more, never exempt more.

   **The outcome for all three awkward forms is STATED here, not deferred
   again.** Revision 6 required fixtures for them while leaving the oracle to
   "the definition must state…", which both reviewers flagged: the three
   treatments *are* the definition.

   | form | real-tree instances (**re-measured**) | in command position? | exempt? |
   |---|---|---|---|
   | **env-var prefix** — `FOO=1 make_gnu_tool …` | **NONE in tree today — fixture-only** | **YES** (assignment words skipped) | **exempt** |
   | **`run` wrapper** — `run make_gnu_tool …` | **NONE in tree today — fixture-only** | **YES** (`run` transparent) | **exempt** |
   | **command substitution** — `bsd="$(make_bsd_path)"` | `no-gnu-userland.bats:107,149,158,167,175,187,200` | **NO** — `$(` is not a separator (nor is a backtick) | **NOT exempt** |

   ⚠ **Revision 7's version of this column was WRONG in two of three rows, and
   it was presented as measured.** Round 7 re-measured:

   - There are **zero** `run make_{gnu_tool,bsd_path,versioned_tool,digest_tool}`
     lines in `tests/hooks/*.bats`.
   - There are **zero** `VAR=x make_*` lines.
   - `no-gnu-userland.bats:200` is
     `SPECCRAFT_PROBE_PATH="$(make_bsd_path)" SPECCRAFT_FAKE_BASH_MAJOR=3 run bash "$SCRIPT"`
     — the builder sits inside `$(…)` **within an assignment**, so it is a
     **command-substitution** instance, not an env-prefix one, and the `run`
     there wraps `bash`, not a builder.

   So the rulings stand, but **both exemptions are FORWARD-LOOKING: they protect
   no real-tree line today**, and must be justified as rules for forms the suite
   may adopt rather than as protections of existing code. `plan.md` records that
   they are load-bearing for **zero** lines — otherwise a later reader removes
   them as dead and is right by the evidence in front of them.

   The `$(…)` row deliberately departs from ordinary shell semantics — inside a
   substitution the builder *is* that sub-command's command word. The
   justification is measured: **none of those seven `$(…)` lines carries a GNU
   token**, so they are never sweep candidates and the exemption does no work
   for them; declining to exempt them is safe today and keeps the rule narrow.
   Where the exemption **is** load-bearing is the two command-position calls that
   really do carry tokens — `no-gnu-userland.bats:176`
   (`make_gnu_tool "$FIX/extra" tac`) and `spec-review-payload.bats:505`
   (`make_digest_tool "$TEST_DIR/gnu" sha256sum "$GNU_HEX"`). A row records that
   measurement, so if a future `$(…)` line gains a GNU token the rule is revisited
   rather than silently wrong.

   ⚠ This column is the clearest instance of the pattern every round has caught:
   it was **added to stop deferring oracles** and then asserted its own evidence
   without running anything. Revision 8 re-measured every citation in it.

   Pinned by a **TWELVE-row** fixture set. ⚠ The count is stated once, here,
   and **AC7's row-count derivation reads it from this table** — revision 7 said
   "six-way" above a table of seven rows, which AC7 would have inherited as a
   wrong floor. Any row added below must update this number in the same edit.

   | # | fixture | expected |
   |---|---|---|
   | 1 | builder call only — `make_gnu_tool "$d" tac` | exempt |
   | 2 | builder call **+ a GNU execution on the same line** — `make_gnu_tool "$d" tac; grep -P x` | **CAUGHT** |
   | 3 | GNU execution alone | caught |
   | 4 | non-builder whose name merely *resembles* a builder | caught |
   | 5 | **builder DEFINITION with a GNU body** — `make_gnu_tool() { grep -P x; }` | **CAUGHT** |
   | 6 | **`for t in a b; do grep -P x "$t"; done`** | **CAUGHT** |
   | 7 | **combined** — `V="$(make_bsd_path)" run bash x; grep -P y` | **CAUGHT** |
   | 8 | **standalone env-prefix** — `FOO=1 make_gnu_tool "$d" tac` | **exempt** |
   | 9 | **standalone `run` wrapper** — `run make_gnu_tool "$d" tac` | **exempt** |
   | 10 | **env-prefix + trailing GNU** — `FOO=1 make_gnu_tool "$d" tac; grep -P x` | **CAUGHT** |
   | 11 | **token-bearing command substitution** — `v="$(make_bsd_path tac)"` | **CAUGHT** |
   | 12 | **`run` wrapper + trailing GNU** — `run make_gnu_tool "$d" tac; grep -P x` | **CAUGHT** |

   Rows 8–12 close round 7's gap: revision 7 *defined* the env-prefix and `run`
   exemptions but gave them **no standalone fixtures**, so the combined row 7
   (which expects CAUGHT) could not establish either exemption — a rule with
   only a negative fixture is a rule nothing proves.

   **Each exemption needs its own paired negative, and the pairing is stated
   per row rather than as a range.** Revision 8 said "rows 10 and 11" were the
   paired negatives for rows 8/9, which does not survive reading the rows:

   | exemption | standalone positive | paired negative |
   |---|---|---|
   | env-var prefix | row 8 | **row 10** |
   | `run` transparency | row 9 | **row 12** (added in revision 9) |

   Row 11 pairs with neither — it is the command-substitution rule's own
   fixture, and the only row that pins the `$(` carve-out above. So before row
   12 existed, **nothing proved the `run` exemption stops at the command
   boundary**: an implementation that treated `run` as exempting the whole line
   passed rows 7 and 9 and was contradicted by no row at all. That is the same
   shape as the env-prefix gap round 7 found, surviving one revision past the
   fix that was supposed to close it.

   The rule each paired negative enforces: the exemption must survive a bare
   builder call and **not** survive a GNU execution appended after `;`.

   Rows 5 and 6 are the ones both reviewers demanded and revision 5 omitted:

   - **Row 5 is where the two clauses MEET** — a builder name at the start of a
     definition whose body is a real GNU execution. It is the only fixture that
     tests the narrowed `() {` clause and the command-position anchor together,
     and the real tree has builder definitions on their own lines
     (`no-gnu-userland.bats:31,52,77`, `spec-review-payload.bats:480`), so
     over-exempting it is easy and would look correct.
   - **Row 6 exists because `for t in ` is in the SAME whole-line alternation**
     — verified verbatim at `tests-portability-sweep.bats:51`:
     `grep -vE "make_gnu_tool|make_bsd_path|make_versioned_tool|make_digest_tool|for t in "`.
     So `for t in a b; do grep -P x "$t"; done` is **still swallowed after the
     command-position change**, because `for t in ` is not a builder name and
     the re-anchoring never touches it. It is the same blindness class AC6
     exists to close, found in the clause AC6 was already rewriting.

     **Resolution: the `for t in ` alternative is REMOVED outright**, not
     narrowed or re-anchored. Revision 6 required row 6 to be caught without
     saying what happens to the clause, leaving the implementer to guess.
     Removal is **safe by measurement, not by argument**: over the whole of
     `tests/hooks`, **no `for … in` line carries a form `gnu_form_pattern`
     matches** (reproduced independently by claude-p and by this session —
     `no-gnu-userland.bats:36` lists bare tool *names*, and no bare `tac`
     appears in any for-list). So the clause exempts nothing the sweep would
     otherwise flag, and deleting it cannot red the stay-green clause. That
     measurement is recorded in `plan.md` beside the change, because the safety
     of the deletion is a fact about today's tree that a future for-list could
     invalidate.

   The exempt builder set stays an enumerated, commented list, and a row
   asserts a name NOT on it is not exempted by resembling one.

   ⚠ **A guard that greps this spec for withdrawn wording must not be
   line-based.** Round 4's own verification hit it: a grep for "anchored on the
   definition form" returned nothing while the phrase was present, because it
   **wraps across a line break**. The reviewer was right and the grep was
   wrong — this repo's recorded "line-based greps over wrapped prose" class,
   striking during an attempt to check a reviewer's claim.
6a. **The lint job's TRIGGER SURFACE is asserted by a numbered criterion, from
   parsed YAML** — covering **feature-branch pushes** and **PRs targeting
   `main`**. Revision 2 resolved this only inside an Open Question, where
   nothing downstream carries it: `tasks-verify` does not read open questions,
   so the requirement would have been dropped at planning.

   **This forces a SEPARATE WORKFLOW FILE, and the What section's "in the same
   job" is corrected accordingly.** Round 2's reasoning, which holds: widening
   `ci.yml`'s `push` trigger to every branch would also run the **macOS and
   devcontainer** jobs on every feature push, which is precisely the
   credential- and runner-expensive surface this repo keeps gated. A new
   `lint.yml` carries the hermetic checks; `ci.yml` is untouched.

   **The `paths-ignore` stance, stated rather than merely promised** (round 3
   caught revision 3 claiming it was explicit while never giving it):
   `lint.yml` carries **no `paths-ignore` at all**, so a specs-only push and a
   specs-only PR both DO run the lint. The rationale is that the lint is
   hermetic and cheap — no macOS runner, no credentials — so the usual reason
   to skip it does not apply, and this repo has already recorded that
   `paths-ignore` does **not** spare a specs-only push on an open PR, which
   makes a partial exclusion misleading rather than cheap. Asserted from parsed
   YAML: a row proves `lint.yml` declares no `paths-ignore` key, so adding one
   later fails the row rather than silently narrowing coverage. The existing
   credential-gated job boundaries in `ci.yml` must be shown **unchanged**.

6b. **`.speccraft/conventions.md`'s prescribed glob idiom is AMENDED in this
   spec, not at close.** The convention at `conventions.md:675` currently reads
   *"Enumerate with `find` fed through a here-doc … with `LC_ALL=C sort`"* and
   names `review_subagent_active_list` as the reference implementation. AC3
   rejects that idiom, so **shipping without the amendment leaves the written
   convention contradicting the shipped code** — which is how the next spec
   inherits a rule nobody follows. Round 3 raised this as a convention
   violation and it is accepted.

   The amendment makes **`null_glob` the default** for the unmatched-glob
   hazard and keeps the `find` idiom as the documented alternative for the
   cases it is genuinely better at: enumeration that is not a glob, or a
   traversal needing an order the glob does not give. It must say **why** the
   default changed — that `null_glob` preserves symlink following, order and
   dotfile exclusion by construction, where the conversion re-establishes each
   by hand — so the next reader can tell this was a measured decision and not
   drift.

   **The two sites spec 0055 already converted are NOT re-converted** (see Out
   of scope): the amendment is to the rule, not a migration. A row asserts the
   amended convention still describes those two correctly, so the amendment
   cannot orphan the code it was written for.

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

   **The derivation reads AC6's fixture count from AC6, which states it once.**
   AC6 claims that this criterion does so; revision 8 recorded only the 1223
   baseline here, so the claim pointed at nothing and the two numbers could
   drift without either AC noticing. The derivation is therefore written as
   `1223 + <AC6's stated count> + <the other ACs' rows>`, **naming AC6 as the
   source of that term rather than repeating the number** — a second copy of the
   count is exactly the duplication AC6's "stated once, here" rule exists to
   prevent, and is how revision 7's "six-way" over a seven-row table would have
   become a wrong floor. A row asserts the two agree, so a row added to AC6's
   table without bumping its count reds the floor rather than silently passing.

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

  ⚠ **ONE AUTHORISED EXCEPTION, 2026-12-22.** The lint's first real run flagged
  `release.yml:86` (`sha256sum *.tar.gz`, SC2035) and the operator ruled to fix
  it as `sha256sum -- *.tar.gz`. Recorded so this boundary and the diff do not
  silently contradict each other. The `--` form, not SC2035's other suggestion
  `./*`, because `./` would prefix every `checksums.txt` entry and break
  `verify-release.sh`'s bare-filename lookup — the lint would have reported
  success while every release's self-verification failed. The change alters no
  version, tag or published artifact, so the publish hold is untouched and
  still in force. Full record: `plan.md` §9.
- **Backfilling specs 0042–0046** into `specs/domains/` (five closed specs cited
  in zero domain files). That is a `/speccraft:sync` backfill, not a lint.
- Fixing the **one-line-function blindness in any sweep other than**
  `tests-portability-sweep.bats`.
- **Readability checks for the FIVE remaining enumeration sites — owed to
  spec 0057.** Three sites are fixed here (`pm_next_id`, `arch_next_id`,
  `orch_find_member_spec`), because in those the wrong answer corrupts data.
  The five deferred ones do **not** share a single behaviour, and revision 5's
  blanket "silent empty, wrong but not destructive" was wrong in three ways
  (all measured, see AC3's table):

  | deferred site | measured unreadable-parent behaviour |
  |---|---|
  | `sync_resolve_design_dir` | errors, but **misattributes the cause** — reports `no design dir` for an unreadable parent |
  | `review_hash_compare_outputs` | **rc=0 silently** — a vacuous pass of the false-quorum guard |
  | `ws_detect_members` | rc=0, silently empty |
  | `consolidate_existing_domains` | rc=0, silently empty |
  | `consolidate_backfill_candidates` | rc=0, silently empty |

  ⚠ Spec 0057 must note that **`null_glob` does not help any of these, in
  either shell**: bash already yields a literal unmatched glob the existing
  guard skips, so this is a **correctness** gap, not a portability one — which
  is precisely why it cannot ride AC3's shell-portability rows.

  ⚠ It must also carry the **partial-result** case, which is the subtle half:
  an unreadable parent that hides *some* matches while others are found is not
  "empty" at all, and it is how `orch_find_member_spec` turned a ≥2 ambiguity
  into a confident single answer. The same shape can affect any site whose
  result is an aggregate.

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
   `actionlint`) and AC1a's version-pin fixtures (need only the local policy
   check, so they can run in the ordinary bats lane). AC1b's fail-closed
   grammar fixtures fall in the same lane as AC1a's.
3. ~~**Does the narrowed `mention_only_filter` need the `() {` clause at all**,
   or do the builder names fully replace it?~~ **RESOLVED by rounds 3–4 — YES,
   it is still needed, and the two clauses are NOT interchangeable.** Round 4
   left this open after AC6's table had already answered it, so it is closed
   explicitly here. The clauses do different jobs: `() {` exempts function
   **management** lines (`tac() {`, `unset -f tac`), while the builder names
   exempt fixture-builder **calls**. Neither covers the other's cases, which is
   why both earlier formulations failed — rev 3 tried to make the builder names
   do the shape clause's job, rev 4 tried to leave the builder clause matching
   whole lines. The `() {` clause is **narrowed, not removed**; the builder
   clause is **re-anchored to command position**. Still verified by *running*
   the filter over the real tree, per spec 0055's "the oracle is running it,
   not reading it" — which is exactly how both wrong formulations were caught.
