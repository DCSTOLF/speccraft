---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: approve-with-comments
generated: 2026-12-16T00:00:00Z
---

# Cross-model review — 0056 (round 7, scoped --diff re-review)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | approve-with-comments | cli | inherit | anthropic |

## codex

**Verdict:** changes-requested

Concerns:
- AC3 requires every permission fixture to fail before the fix, including the 0700 positive control. The allocator already returns the correct next id at 0700, so the requirement cannot be satisfied.
- AC3 offers direct enumeration as an alternative to read-and-search checks, and claims glob enumeration requires search access. That is false for the allocator's glob. At 0400 and 0600 the pathname expands, but the later `-d` test fails. An enumeration-only probe can therefore admit the original collision.
- AC6 defines outcomes for assignment-prefixed and run-wrapped builders, but its fixture table has no standalone row for either. The combined row cannot establish either exemption.

Suggestions:
- Require pre-fix failures for the permission-denial rows only. The 0700 positive control must stay green before and after the fix.
- Require effective read and search access explicitly, or an equivalent probe that checks both listing and child lookup. Correct the measurement table to separate pathname expansion from successful child inspection.
- Add exempt fixtures for `FOO=1 make_gnu_tool` and `run make_gnu_tool`, plus a token-bearing command-substitution fixture expected to be caught. Update the fixture count.
- State that the empty `review_hash_compare_outputs` control expects clean stdout and stderr with rc 0. The helper emits no literal "no outputs to compare" message.

Guardrail violations: none. Convention violations: none.

## claude-p

**Verdict:** approve-with-comments

Concerns:
- The AC6 awkward-forms "real-tree instances" column is wrong for two of its three rows. `no-gnu-userland.bats:200` is `SPECCRAFT_PROBE_PATH="$(make_bsd_path)" SPECCRAFT_FAKE_BASH_MAJOR=3 run bash "$SCRIPT"`. That is a command-substitution instance, not an env-prefix instance. There are zero `run make_*` lines and zero `VAR=x make_*` lines in tests/hooks/*.bats. Both exemptions protect no real-tree line today. This is the same unmeasured-premise shape that rounds 2-5 kept catching.
- AC6 says "six-way", but the table has seven rows. AC7's row-count derivation would inherit the wrong number.
- The "command position" definition lists separators only (start of line, `;`, `&&`, `||`, `|`, `(`, `do`/`then`/`else`). The table then marks `FOO=1 make_gnu_tool` and `run make_gnu_tool` as in command position, which the definition excludes.
- The uid-0 skip clause sits inside the in-scope-sites fixture list, so it is unclear whether it covers the `review_hash_compare_outputs` unreadable row. Under root, a chmod-000 round dir is still enumerable. The row would pass for the wrong reason and would not go red when 0057 fixes the defect.

Suggestions:
- Rewrite the instances column from measurement. Env-prefix and `run` rows become "none in tree today (fixture-only)". The command-substitution row cites `no-gnu-userland.bats:107,149,158,167,175,187,200`. Record in plan.md that exempting these forms is load-bearing for zero real-tree lines.
- Extend the command-position definition to skip leading `NAME=value` words and treat a leading `run` as transparent. Add one fixture per carve-out with a trailing GNU execution (`FOO=1 make_gnu_tool "$d" tac; grep -P x` and `run make_gnu_tool "$d" tac; grep -P x`, both CAUGHT). That shows the carve-outs do not reopen the whole-line suppression that rev 4 was killed for.
- State that every chmod-based AC3 row skips under uid 0 with a named reason, including the `review_hash_compare_outputs` known-defect row.

Guardrail violations: none. Convention violations: none.

## Synthesis

**Measured facts (independently confirmed by the orchestrating session this round).**

1. **Confirmed (codex). This changes required behaviour.** Revision 7 claimed that "glob enumeration requires search access" and offered "testing enumeration directly" as an acceptable alternative to `-r && -x`. That is false for the allocator's pattern. Measured on `"$T"/[0-9][0-9][0-9][0-9]-*` with one existing child:
   - mode 0400: the glob expands to 1 name, and 0 pass `[ -d ]`
   - mode 0600: the glob expands to 1 name, and 0 pass `[ -d ]`
   - mode 0700: the glob expands to 1 name, and 1 passes

   Directory read permission is enough to list names. `[ -d ]` is a stat and needs search permission. The result is still a wrong `0001`, but through a different mechanism. An enumeration-only probe would see a name at 0400 and conclude the directory is fine, which admits the original collision. The author's earlier five-mode measurement used `"$1"/*/` (trailing slash). That pattern forces a directory check during expansion, so it measured a different glob from the allocator's. The `-r && -x` requirement stands, and the enumeration-only alternative must be withdrawn.

2. **Confirmed (claude-p). Wording, but a second false claim.** The AC6 "real-tree instances" column is wrong for two of its three rows, and it was presented as measured. Measured:
   - Zero `run make_{gnu_tool,bsd_path,versioned_tool,digest_tool}` lines in tests/hooks/*.bats.
   - Zero `VAR=x make_*` lines.
   - `no-gnu-userland.bats:200` has the builder inside `$(…)` within an assignment, so it is a command-substitution instance, and the `run` there wraps `bash`, not a builder.

   The rulings (exempt / exempt / not exempt) remain coherent. Both exemptions protect no real-tree line today, so they are forward-looking rules and must be justified that way. claude-p identifies this as the same unmeasured-premise shape that rounds 2-5 kept catching. It appears here in the table added to stop deferring oracles. This is the most useful observation of the round.

3. **Confirmed (codex).** AC3 requires every permission fixture to "fail before the fix". That cannot hold for the 0700 positive control, because the allocator already returns the correct next id at 0700.
4. **Confirmed (codex).** The AC6 fixture table has no standalone env-prefixed row and no standalone run-wrapped row. The combined row 7 cannot establish either exemption.
5. **Confirmed (claude-p).** AC6 says "six-way" but the table has SEVEN rows. AC7's row-count derivation would inherit the wrong number.
6. **Confirmed (claude-p).** The enumerated "command position" definition excludes `FOO=1 make_gnu_tool` and `run make_gnu_tool`, yet the table marks both as in command position. The definition must state both carve-outs: skip leading `NAME=value` assignment words, and treat `run` as transparent.
7. **Confirmed (claude-p).** The uid-0 skip clause sits inside the in-scope-sites fixture list, so it may not cover the `review_hash_compare_outputs` unreadable row. Under root that row passes for the wrong reason (an empty but readable dir) and would fail to go red when 0057 fixes the defect.

**Agreement and disagreement.** Both reviewers agree that all seven round-6 action items are addressed and that there are no regressions in AC3a, AC4, AC5, AC6a, AC6b or AC7. They disagree on the verdict only. codex weights the AC3 permission contract as blocking. claude-p weights the remaining items as wording. Item 1 above settles that disagreement in codex's favour on substance. It is the only item that changes what the implementation may do.

**Trend.** Severity is falling round over round. Round 7 has no structural findings, and the open items are confined to AC3 and AC6. Round 7 still found two false claims, and revision 7 itself introduced both: the enumeration-alternative claim and the real-tree instances column. The recurring failure is a stated premise that was not measured against the exact pattern or tree in question.

**Violations.** Both reviewers reported zero guardrail violations and zero convention violations. This is the fourth round running.

**Verdict mechanics.** No reviewer said `reject`. Quorum of 1 is met arithmetically by claude-p's approve-with-comments, so the aggregate verdict is `approve-with-comments`. That arithmetic is not an endorsement. codex's changes-requested rests on a confirmed, measured defect in required behaviour, and the spec is still `draft`. The round report supplied no `single_vendor_approval` value, so the field is omitted from the frontmatter. The only approving reviewer is claude-p (anthropic).

**Promotion status.** The operator's standing ruling covered revision 7 plus this one round. No promotion ruling has been made for this round. This is neither a stall nor an approval. The next step, which is either revision 8 or promotion on the current text with these items tracked, is the operator's to decide.

**Ordered action list for revision 8.**

1. **Changes required behaviour.** Withdraw the "testing enumeration directly" alternative in AC3. Require effective read and search (`-r && -x`), or an equivalent probe that checks both listing and child lookup (the `[ -d ]` stat). Replace the five-mode measurement with one taken on the allocator's real glob `"$T"/[0-9][0-9][0-9][0-9]-*`, with a table that separates pathname expansion from successful `[ -d ]`.

   The rest is specification wording only:

2. Narrow the AC3 "fail before the fix" requirement to the denial rows (0400, 0600). Require the 0700 positive control to stay green before and after the fix.
3. Rewrite the AC6 instances column from measurement. The env-prefix and `run` rows become "none in tree today (fixture-only)". The command-substitution row cites `no-gnu-userland.bats:107,149,158,167,175,187,200`. Justify both exemptions as forward-looking, and record in plan.md that they are load-bearing for zero real-tree lines.
4. Extend the command-position definition with both carve-outs: skip leading `NAME=value` words, and treat a leading `run` as transparent.
5. Add standalone fixture rows for `FOO=1 make_gnu_tool` (exempt) and `run make_gnu_tool` (exempt). Add trailing-GNU variants of each (`...; grep -P x`, CAUGHT). Add a token-bearing command-substitution fixture (CAUGHT).
6. Correct "six-way" to the real row count after step 5. Derive the AC7 row count from the final table.
7. State that every chmod-based AC3 row skips under uid 0 with a named reason, explicitly including the `review_hash_compare_outputs` unreadable known-defect row.
8. Clarify that the empty `review_hash_compare_outputs` control expects clean stdout and stderr with rc 0, since the helper emits no "no outputs to compare" message.

Before finalising revision 8, re-measure every number and citation it states against the real tree and the exact pattern used.

**Action:** Revision 8 should apply the ordered list above. Item 1 is the only change to required behaviour. The operator decides whether to run another round or promote.
reviewed_sha256: faec280adbddf9fe0d81d1c4aea9bc1e8384caa35f95200b6619353f7da1cedf
