---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: approve-with-comments
single_vendor_approval: false
generated: 2026-12-16T00:00:00Z
---

# Cross-model review — 0056 (round 8, scoped --diff re-review)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | approve-with-comments | cli | inherit | openai |
| claude-p | approve-with-comments | cli | inherit | anthropic |

## codex

**Verdict:** approve-with-comments

Concerns:
- AC6 omits the requested run-wrapped builder followed by a GNU execution. Row 9 proves the standalone exemption, but neither row 10 nor row 11 proves the run exemption stops at the command boundary.
- AC3's permission matrix distinguishes read-only from read-and-search checks, but cannot distinguish a search-only implementation from the required `-r && -x` conjunction.

Suggestions:
- Add AC6 row 12 with `run make_gnu_tool "$d" tac; grep -P x`, expected CAUGHT. Update the stated fixture count and the AC7 derivation.
- Add a non-root 0100 denial fixture to AC3 and mutation-prove it against an `-x`-only implementation.

Guardrail violations: none. Convention violations: none.

## claude-p

**Verdict:** approve-with-comments

Concerns:
- AC6's command-position definition still contradicts its own table, in a new place. The separator list includes `(`, so in `v="$(make_bsd_path tac)"` the builder is in command position by the definition and therefore exempt. The table says NOT exempt and row 11 expects CAUGHT.
- AC6 has no trailing-GNU pair for the `run` carve-out. Row 10 pairs with row 8; row 11 is a command-substitution row. The prose "Rows 10 and 11 are the paired positives-turned-negatives" overstates the table.
- AC6 says AC7's row-count derivation reads from the AC6 table, but AC7's text has no link back. It records only the 1223 baseline.

Suggestions:
- Amend the definition so `(` is a separator only for a subshell or group, not the `$(` of a command substitution (or state that a builder inside `$(...)` is never in command position).
- Add row 12 (`run make_gnu_tool "$d" tac; grep -P x` -> CAUGHT), update ELEVEN to TWELVE, and correct the "paired" sentence.
- In AC7, add a clause that the new-row floor includes AC6's fixture-table count.

Guardrail violations: none. Convention violations: none.

## Synthesis

**Headline.** This is the first round in eight where both reviewers approve. codex requested changes in rounds 1 through 7 and now approves with comments. The two approvals come from two different vendors (openai and anthropic), so `single_vendor_approval` is false. That is also a first. Both reviewers attested OK, their outputs are distinct, and both reported zero guardrail and zero convention violations. This is the fifth consecutive round with none.

**Status.** The spec stays `draft`. Quorum is met, but the operator has not ruled on promotion for this round. This is neither a stall nor a settled promotion. The decision is the operator's.

**Trend.** Over eight rounds the severity has strictly decreased. There have been no structural findings since round 5. Neither reviewer found a regression in the previously settled criteria (AC1, AC1a, AC1b, AC2, AC3a, AC4, AC5, AC6a, AC6b, and the AC7 baseline of 1223). Two of this round's four comments are real inconsistencies, not polish. They are items 1 and 2 below.

**Four remaining comments, by what they change.**

Items that change required behaviour:

1. **AC3 matrix cannot discriminate an `-x`-only implementation (codex). CONFIRMED by measurement.** The orchestrating session measured this on the allocator's real glob with one child:

   | mode | -r | -x | -r&&-x | -x-only | glob expands / passes -d |
   |---|---|---|---|---|---|
   | 000 | n | n | FAIL | FAIL | 0/0 |
   | 0100 | n | y | FAIL | **PASS** | 0/0 |
   | 0300 | n | y | FAIL | **PASS** | 0/0 |
   | 0400 | y | n | FAIL | FAIL | 1/0 |
   | 0600 | y | n | FAIL | FAIL | 1/0 |
   | 0700 | y | y | PASS | PASS | 1/1 |

   On all four currently specified modes (000/0400/0600/0700), an `-x`-only check agrees with the correct conjunction. The matrix would therefore validate a second wrong implementation. Mode 0100 is the discriminating row for that mutation, just as 0400 is for the `-r`-only one. This strengthens the required fixture set.

2. **AC6 command-position definition contradicts its table for `$(` (claude-p). CONFIRMED by inspection.** The enumerated separator list includes `(`. In `v="$(make_bsd_path tac)"` the builder sits immediately after `(`, so by the definition it is in command position and exempt. The awkward-forms table says NOT exempt, and fixture row 11 expects CAUGHT. An implementer following the definition literally turns row 11 red or weakens the row. This is the third time the definition and its table have disagreed. Round 7 caught the env-prefix and `run` forms, and revision 8 fixed those two and left `$(`. The fix must distinguish the grouping `(` of a subshell from the `$(` of a command substitution. This changes what the rule means for `$(`.

Items that are prose or linkage:

3. **Fixture prose overstates coverage (both reviewers).** Row 10 pairs with row 8 (env-prefix). Row 11 is a command-substitution row and does not pair with row 9 (`run`). Nothing proves that `run make_gnu_tool "$d" tac; grep -P x` is CAUGHT, so nothing proves the `run` exemption stops at the command boundary. Fix: add row 12 and correct the "paired positives-turned-negatives" sentence. Adding row 12 also adds one fixture to the table, so the count moves from eleven to twelve. That is a small fixture-set change, but the rule is already as intended.

4. **AC7 lacks the back-link to AC6's row count (claude-p).** The "stated once" guarantee lives in only one of the two places that must agree. Add one clause to AC7.

**Action:** Revision 9, in this order:

1. AC3: add a mode-0100 non-root denial fixture. Mutation-prove it against an `-x`-only implementation, so the 0100 row goes red there and green under `-r && -x`. Optionally add 0300 as a second witness.
2. AC6: amend the command-position definition so `(` separates only for a subshell or group, never for the `$(` of a command substitution. State that a builder inside `$(...)` is never in command position. Check that the definition, the awkward-forms table and row 11 all agree.
3. AC6: add row 12 (`run make_gnu_tool "$d" tac; grep -P x` -> CAUGHT). Change ELEVEN to TWELVE in the same edit. Correct the "Rows 10 and 11 are the paired..." sentence to pair 10 with 8 and 12 with 9, and describe 11 as the command-substitution row.
4. AC7: add a clause saying the new-row floor includes AC6's fixture-table count, so the cross-reference works in both directions. Keep the 1223 baseline.

Then resubmit for a scoped `--diff` round, passing the prior review.md via `--inline`. Items 1 and 2 are the ones that matter, and 3 and 4 are bookkeeping. The operator decides whether to promote now with these as tracked comments, or after revision 9.
reviewed_sha256: eef5f6312dbb73090ef90587d62fbf5608304e699af3b9a5da439022b3bb0c53
