---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: changes-requested
generated: 2026-12-16T00:00:00Z
---

# Cross-model review — 0056 (round 4, scoped --diff)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | changes-requested | cli | inherit | anthropic |

## codex

**Verdict:** changes-requested

Concerns:
- AC6 retains the unanchored builder-name exclusion while requiring detection of GNU executions sharing a line with a builder name. The whole-line exclusion still suppresses those executions and similarly named non-builders (codex ran the detector plus the exclusion on `make_gnu_tool "$dir" tac; grep -P x`, `make_gnu_tool() { grep -P x; }` and `my_make_gnu_tool grep -P x`; all three were discarded by the builder clause alone).
- AC1b claims gopkg.in/yaml.v3 needs no third network fetch, but tools/go.mod does not declare it and tools/ has no vendor directory. This conflicts with AC2's two-fetch budget on a cold runner.
- AC3 changes review_hash_compare_outputs on an absent round directory from an explicit error (return 2) to "no outputs to compare". This weakens an existing review-integrity check (commands/spec/review.lib.sh:1885).
- AC3 does not require independent active-tree and archive scan failures to override a successful match in the other tree. AC4 still requires parity only for empty directories, so the new unreadable-parent contracts are not pinned across shells.

Suggestions:
- Scope AC6 exemptions to exact builder-invocation fragments, preserving detection of later commands and of GNU executions inside builder definitions. Reconcile the unchanged What bullet.
- Provide a cold-cache provisioning strategy for the YAML dependency, or revise the fetch budget.
- Preserve the missing-round-directory error; distinguish it from an existing empty round directory (separate controls).
- Require unreadable-parent parity in both shells, including an unreadable archive with an active match, and assert option restoration on success and error returns.
- Correct AC3's guard rationale: `-e` (consolidate_existing_domains) accepts directories, while the allocators' `-d` guards reject matching plain files.
- Align Why (1) with the prospective version-pin policy and define the exact position of an adjacent justification.

Violations: guardrail none; convention none.

## claude-p

**Verdict:** changes-requested

Concerns:
- AC6 contradicts itself on the case it calls discriminating. The builder clause is a whole-line `grep -vE` (tests-portability-sweep.bats:51), so `make_gnu_tool "$d" tac; grep -P x` is still dropped; narrowing only the `() {` clause cannot catch that row. Paragraph 2 also still says the row proves the narrowing "keyed on names rather than on the `() {` shape", the framing the table withdraws.
- Regression in an unchanged section: the What bullet reads "anchored on the definition form rather than the `() {` shape", which revised AC6 withdraws. Open question 3 is answered by AC6's table but left open.
- AC1b's Go justification is incomplete. tools/go.mod requires one module (BurntSushi/toml v1.3.2), not gopkg.in/yaml.v3, so "no third network fetch" and AC2's "exactly two fetches" are wrong unless module-proxy fetches are excluded and the go.sum pin is required.
- AC3's scan-error contract never says it holds identically under bash, which is the hard half. Under bash an unreadable parent already yields a literal unmatched glob, the guard skips it and `pm_next_id` returns `0001`, so `null_glob` alone fixes nothing. Without an explicit readability check, AC4's parity rows on a mode-000 fixture agree on the wrong answer and pass.
- AC3's `orch_find_member_spec` row does not separate the two operands; unreadable `specs/` and unreadable `specs/.archive/` are independent failures.
- Why (1) still says the separate check "encodes retirement as a repo decision", contradicting AC1a's prospective framing.

Suggestions:
- Choose one rule for AC6: anchor the builder clause so it exempts only the builder-call fragment, or drop the same-line row. Add the four round-3 fixtures verbatim; fix the What bullet; close Open question 3.
- State in AC1b that yaml.v3 is a new go.sum-pinned module and count it in AC2's budget or justify excluding it.
- Add to AC3: outcomes identical under bash and zsh, enforced by an explicit readability test before the loop, not by `null_glob`. Split the `orch_find_member_spec` row.
- Open round-3 nits: define "adjacent comment" exactly; "each converted function" to "each fixed function" in AC4; add `[ -d ]` plain-file filtering to the guard-retention rationale; extend `local_options` restore rows to the error-return path.
- AC6a has a garbled join ("`ci.yml` is untouched. The **The `paths-ignore` stance…").

Violations: guardrail none; convention none. Note: claude-p's `payload_sha256` is empty with a `reference_access_failures` entry (cli-mode inline delivery, no payload file to hash); the orchestrating session reports both reviewers attested OK.

## Synthesis

**Verdict: changes-requested. Quorum 1 is not met (no approvals). The spec stays `draft`. A revision 5 is required.**

**Improvement this round: zero violations.** Both reviewers reported empty `guardrail_violations` and empty `convention_violations`. Round 3's conventions.md:675 violation is resolved by the new numbered AC6b amendment; claude-p checked its wording against conventions.md (the `find` + here-doc + `LC_ALL=C sort` text and the `review_subagent_active_list` reference). Both reviewers also confirm as fixed: Why (2) now keys `ws_detect_members`, AC3's per-site table and setopt-before-loop placement, AC6a's explicit no-`paths-ignore` stance, and the named Go parser.

**Headline: a defect class the spec's own parity harness cannot see (finding 4).** The spec's central thesis is that bash/zsh divergence must be caught by a parity harness. An unreadable parent makes `pm_next_id` return `0001` with rc=0 under bash (measured, uid 1000, orchestrator-verified). `null_glob` yields the identical wrong answer under zsh. Both shells agree, so AC4's parity row passes while both are wrong. A parity oracle cannot detect a defect the two shells share. This is a correctness defect independent of the zsh work (it can collide ids), and claude-p flagged it as the hard half of AC3. It needs an explicit readability check before the loop, with expected outcomes pinned as absolute values, not as "bash equals zsh". Operator ruling: fix the two allocators only (`pm_next_id`, `arch_next_id`), where it causes real id collision, and document the other six sites as a known silent-empty limitation with a named follow-up.

**CONFIRMED (orchestrator-verified):**
1. AC6 still contradicts itself (both reviewers, independently). The builder clause at tests-portability-sweep.bats:51 is a whole-line `grep -vE`, so `make_gnu_tool "$d" tac; grep -P x` stays suppressed and narrowing only the `() {` clause cannot catch the case AC6 calls discriminating. Two formulations have failed: "definition form" (reds the real tree) and "unanchored by position" (cannot catch the case). Operator ruling: COMMAND-POSITION anchoring.
2. AC1b/AC2 fetch accounting is wrong. tools/go.mod requires exactly one module (github.com/BurntSushi/toml v1.3.2), declares no gopkg.in/yaml.v3, and tools/ has no vendor directory.
3. AC3's "treat as no outputs to compare" would weaken `review_hash_compare_outputs`, which returns 2 with an explicit error on an absent round dir. That guard prevents false quorum.
4. The unreadable-parent allocator defect above (bash `0001`, rc=0; zsh identical).
5. Regressions in UNCHANGED sections (claude-p; fully confirmed by the orchestrator, both halves):
   - The What bullet (spec.md lines 220-221) still prescribes "Narrow `mention_only_filter` to the fixture-builder names, anchored on the definition form rather than the `() {` shape". Revised AC6 withdraws exactly this wording, and it would red the real tree. Because the section is unchanged, a scoped `--diff` round did not surface it. Codex's "reconcile the unchanged What bullet" points at the same place.
   - Open question 3 is answered by AC6's table but left open.
   - Why (1) line 63 still says the policy check "encodes retirement as a repo decision", contradicting AC1a's prospective framing.
6. `orch_find_member_spec` (commands/arch/orchestrate.lib.sh:245, `for d in "$root"/specs/*/ "$root"/specs/.archive/*/`) has two independent parent directories in one loop. A single "error" cell lets an implementation check only one parent, so AC3 must require independent active and archive scan failures (codex and claude-p both raised it). AC4's empty-directory-only parity is also confirmed insufficient.

**Verification-method note.** The orchestrator's first check of finding 5 returned a false negative. The phrase "anchored on / the definition form" is wrapped across a line break, so a single-line grep could not match it. This is the recorded line-based-grep-over-wrapped-prose failure class, and it hit the check of a reviewer's claim. A reviewer's claim about wrapped prose should be re-checked with a wrap-aware match, not dismissed on a clean line grep. The same hazard applies to any revision 5 guard that greps the spec for withdrawn wording.

**Smaller items (reviewer-raised, not independently verified):**
- AC6 paragraph 2's "keyed on names rather than on the `() {` shape" wording, and AC6a's garbled "The **The" join (claude-p).
- AC3's guard-retention rationale is wrong. `-e` accepts directories; the allocators' `-d` guards reject matching plain files (both reviewers).
- Define "adjacent comment/justification" as an exact position; AC4 "each converted function" to "each fixed function"; extend `local_options` restore rows to error returns.

Single-vendor note: no approvals this round, and the round report supplied no `single_vendor_approval` line, so the field is omitted.

**Action:** Revise to revision 5, in this order.
1. Fix AC6 with command-position anchoring: exempt only the builder-call fragment (up to the first `;`, `&&` or `|`) and re-test the remainder. Add the four fixtures verbatim: bare invocation passes; invocation followed by `; grep -P x` fails; `make_gnu_tool() { grep -P x; }` fails; `f() { grep -P x; }` fails. Add `my_make_gnu_tool grep -P x` as a look-alike. Prove the real tree stays green (`no-gnu-userland.bats:176`, `spec-review-payload.bats:505`). Fix paragraph 2's framing, rewrite the What bullet (spec.md 220-221) to command-position anchoring, and close Open question 3.
2. Fix AC3/AC4 for the unreadable-parent class. Add an explicit readability check before the loop in `pm_next_id` and `arch_next_id` only. Pin the expected outcome as an absolute (error, not `0001`) in each shell, not as parity. Document the other six sites as a known silent-empty limitation with a named follow-up. Split `orch_find_member_spec` into active-unreadable and archive-unreadable, including an unreadable archive with an active match.
3. Restore the `review_hash_compare_outputs` absent-round-dir error (rc 2). Add separate missing-dir and empty-dir controls.
4. Correct AC1b and AC2. State that yaml.v3 is a new go.sum-pinned module fetched by `go mod download`, and either count it in the fetch budget or justify the exclusion. Include a cold-cache proof.
5. Align Why (1) (line 63) with AC1a's prospective framing, and define the adjacent justification's exact position.
6. Smaller edits: guard rationale (`-e` vs `-d` plain-file filtering), AC4 wording, `local_options` error-path restore rows, AC6a garbled join.

Run a scoped `--diff` round next, with this review.md passed via `--inline`.
reviewed_sha256: 1f5a0deac9002875b2c1fcf67f179c889551672eaa71e6e4958e1a48517bab37
