---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: changes-requested
generated: 2026-12-16T00:00:00Z
---

# Cross-model review — 0056 (round 3, scoped --diff)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | approve-with-comments | cli | inherit | anthropic |

## codex

**Verdict:** changes-requested

Concerns:
- AC6's definition-only builder exemption contradicts its own real-tree-green requirement. The existing GNU-form pattern matches legitimate builder invocations (`no-gnu-userland.bats:176`, `spec-review-payload.bats:505`), and neither is a function definition.
- AC3 still leaves the absent, empty and unreadable parent contracts to the implementation for the six non-allocator functions. For example, `orch_find_member_spec` must tell an absent optional archive from an unreadable archive that may hold adoption candidates.
- AC6a promises an explicit `paths-ignore` stance but never specifies one (whether specs-only feature pushes or PRs must run lint).
- Why (2) names the `init.lib.sh` site as `init_*`. The actual function is `ws_detect_members`, which undermines the function-name-keyed coverage requirement.

Suggestions:
- In AC6, distinguish builder invocations from definitions. Exempt only the harmless fragment and test that a later GNU-only execution on the same line is still caught. Fixtures: `make_gnu_tool "$dir" tac` passes; `make_gnu_tool "$dir" tac; grep -P x` fails; `make_gnu_tool() { grep -P x; }` fails; `f() { grep -P x; }` fails.
- Add a compact per-function scan-contract table (missing, empty, unreadable parent, including independent active and archive scan failures).
- State the lint workflow's `paths-ignore` decision for both events and assert it from parsed YAML.
- Replace `init_*` with `ws_detect_members` everywhere.
- Explicitly amend the existing unmatched-glob convention to permit function-scoped `null_glob`, and test caller-option restoration on success and error returns.
- Align Why (1) with AC1a (prevent unjustified pins, not encode retirement).

Convention violation (surfaced regardless of quorum):
- "A sourced lib must behave identically under bash and zsh": the existing unmatched-glob convention prescribes `find` fed through a here-doc. The What section's second bullet and AC3 reject that idiom with no corresponding amendment.

## claude-p

**Verdict:** approve-with-comments

Concerns:
- The site table keys the `init.lib.sh` row as `init_*`, a wildcard that matches no function. The loop at `commands/init.lib.sh:174` sits inside `ws_detect_members` (defined at :171). This breaks the rule revision 3 itself introduced (key by function name). The other seven names were checked and are correct.
- AC3's scan-error rule (unreadable directory must not read as "nothing found") already differs from today's bash behaviour, where `pm_next_id`/`arch_next_id` allocate 0001 on an unreadable parent. The rule must hold in both shells, or AC4's parity rows will disagree on an unreadable fixture. Reasoned from glob semantics; a live probe was blocked by the sandbox.
- AC3's reason for keeping the existing guards is incomplete. In `pm_next_id`/`arch_next_id`, `[ -d ]` also drops plain files matching `[0-9][0-9][0-9][0-9]-*`, which stays live under `null_glob`. The conclusion is right but the stated reason invites a later cleanup that would remove a filter still doing work.
- AC1b and AC6a require checks that "parse YAML" without naming the parser. Those fixtures run in the ordinary bats lane, which also runs on macOS, so an unpinned `yq` or python import is a new portability dependency.

Suggestions:
- Re-key row 2 as `ws_detect_members` and grep every row, task and guard for any other non-name key.
- State that each site's absent/empty/unreadable contract is identical in both shells, and add an unreadable-parent fixture to the AC4 parity rows for the two id allocators.
- Define "adjacent comment" in AC1a as an exact position.
- Name the YAML parser and how it is provisioned, or move the parsed-YAML checks into `lint.yml`.
- Require the `null_glob` setopt to come BEFORE the loop in the enclosing function, so a mutant with the setopt after the loop goes red.
- AC4 still says "each converted function", a leftover from the rejected find conversion. Say "each fixed function".

Checked and holding (per claude-p): the nine `runs-on` labels, the AC1a version-pin policy, both `${matches[0]}` sites, the comment-only prose-exclusion targets, the moved sites (`:1885`/`:1893`, `:156`), and the `ci.yml` triggers that force a separate `lint.yml`. No regression found in AC2, AC5, AC6 or AC7.

## Synthesis

**Verdict: changes-requested. The spec stays `draft` and is not promoted. A revision 4 is required.**

**Why quorum was met yet the spec is not promoted.** Quorum is 1, and claude-p returned approve-with-comments, so the arithmetic rule would give approve-with-comments. The operator has ruled not to promote, and this is a deliberate hold, not a stall. The orchestrating session independently verified two of codex's four concerns as real errors in the spec, plus codex's convention violation. A spec with confirmed errors in its acceptance criteria should not be promoted because a second reviewer did not find them. Neither reviewer reported a guardrail violation. Codex reported one convention violation, and it is confirmed. The frontmatter verdict records the operator's ruling and not the arithmetic.

**The disagreement is the signal.** claude-p approved in the same round in which codex found two confirmed spec errors. claude-p's own review did catch one of them (`init_*`), but it classed it as a precision comment and did not examine AC6's behaviour against the real tree. Codex executed the existing `gnu_form_pattern` against the real fixtures. Do not read claude-p's "nothing previously approved is contradicted" as clearance for AC6. The same pattern held in round 2, where claude-p's check of the eight glob sites did not reach the `${matches[0]}` defect.

**CONFIRMED by the orchestrating session (must be fixed):**
1. **Why (2) site table, `init_*`.** The enclosing function is `ws_detect_members` (declared `commands/init.lib.sh:171`, glob at :174). This is a wildcard placeholder in the table whose stated purpose is keying by function name. Raised by both reviewers.
2. **AC6 "anchored on the function-DEFINITION form" would break the sweep.** `tests/hooks/tests-portability-sweep.bats`'s `mention_only_filter` has two clauses, a `\(\)[[:space:]]*\{` shape clause and an unanchored builder-NAME clause. The builder exemptions cover invocations, not definitions: `no-gnu-userland.bats:176` is `make_gnu_tool "$FIX/extra" tac`, and `spec-review-payload.bats:505` is `make_digest_tool "$TEST_DIR/gnu" sha256sum "$GNU_HEX"`. Anchoring on the definition form drops their exemption and turns the real tree red, so AC6 contradicts its own stay-green clause. Raised by codex only, and confirmed by both codex's execution and the orchestrator.
3. **Convention violation.** `.speccraft/conventions.md:675` prescribes "Enumerate with `find` fed through a here-doc ... with LC_ALL=C sort" for this exact unmatched-glob hazard. AC3 now rejects that idiom with no amendment. The operator has ruled that the amendment must be a numbered AC.

**NOT yet verified (reviewer claims, treat as likely but unconfirmed):**
- codex: AC3 leaves absent, empty and unreadable parent contracts unspecified for the six non-allocator functions (including the `orch_find_member_spec` absent-versus-unreadable-archive case).
- codex: AC6a asserts a `paths-ignore` stance but never specifies it.
- claude-p (reasoned, probe blocked by the sandbox): the AC3 fail-closed rule changes bash behaviour too, so it must apply to both shells or the AC4 parity rows disagree on an unreadable fixture.
- claude-p: the guard-retention rationale is incomplete (`[ -d ]` also filters plain files).
- claude-p: the YAML parser is unnamed in AC1b/AC6a.
- claude-p: a `null_glob` setopt placed after the loop passes a "present in the function" guard.

**Previously raised findings now resolved (codex):** the prospective version-pin policy, the AC2 CLI pin and positive validation evidence, cross-tree adoption ambiguity, the AC3a single-match and multi-match coverage, the AC4 output-capture requirements, and the separate lint workflow. claude-p independently confirmed the nine labels, both `${matches[0]}` sites and the `ci.yml` triggers.

Single-vendor note: the round report supplied no `single_vendor_approval` line, so the field is omitted from the frontmatter. The only approval this round is from claude-p (anthropic).

**Action:** Revise the spec to revision 4, in this order.
1. Fix AC6. Distinguish builder invocations from definitions. Keep both `mention_only_filter` clauses working so `no-gnu-userland.bats:176` and `spec-review-payload.bats:505` stay exempt, and keep a GNU form later on the same line detectable. Add the four planted fixtures (invocation passes; invocation followed by `; grep -P x` fails; a definition with a GNU body fails; `f() { grep -P x; }` fails). Prove the real tree stays green.
2. Replace `init_*` with `ws_detect_members` in the Why (2) site table. Grep every row, task, parity row and guard for any other non-name or wildcard key.
3. Add a numbered AC that amends the `conventions.md:675` unmatched-glob convention to permit a function-scoped `null_glob`. Include a test for caller-option restoration on success and error returns.
4. Add a per-function scan-contract table to AC3 (missing, empty, unreadable parent, independent active and archive failures) covering all eight functions. State that the contract is identical in bash and zsh, and add an unreadable-parent fixture to the AC4 parity rows for `pm_next_id` and `arch_next_id`. Include the `orch_find_member_spec` absent-versus-unreadable-archive case.
5. Specify the `paths-ignore` decision for `lint.yml` for push and pull_request, and assert it from parsed YAML (AC6a).
6. Name the YAML parser and how it is provisioned in the bats lane (AC1b, AC6a), or move those checks into `lint.yml`.
7. Smaller edits: add a guard that `null_glob` precedes the loop; correct the guard-retention rationale to include the plain-file filter; define "adjacent comment" as an exact position in AC1a; change "each converted function" to "each fixed function" in AC4; align Why (1) with AC1a.

Before re-review, run a scoped `--diff` round with the prior review.md passed via `--inline`.
reviewed_sha256: 8d6405b640b6bfe703fc618582d2005a6845992ef9ea31e9256809ec11b37463
