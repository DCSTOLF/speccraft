---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: changes-requested
generated: 2026-12-16T00:00:00Z
---

# Cross-model review — 0056 (round 5, scoped --diff re-review)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | changes-requested | cli | inherit | anthropic |

## codex

**Verdict:** changes-requested

Concerns:
- AC1b accounts for Go module downloads, but What and AC2 still say exactly two network fetches. The cold-cache provisioning contract is contradictory.
- AC3 requires `review_hash_compare_outputs` to return 2 on an unreadable directory and marks it "preserved". The code returns 0 there, and Out of scope excludes fixing this non-allocator site.
- AC3 and Out of scope describe the six deferred failures as "silent empty", contradicting the `sync_resolve_design_dir` error contract and the `review_hash_compare_outputs` table. The follow-up spec is still unnamed.
- AC6's four-way fixture set omits the builder-definition case `make_gnu_tool() { grep -P x; }` requested in round 4.

Suggestions:
- Align What and AC2 with AC1b (two pinned binaries plus pinned Go modules) and require a cold-cache provisioning control.
- Separate missing, empty and unreadable round-directory outcomes. Keep the missing-directory error. Either defer the unreadable case consistently or authorize and test the fix.
- Describe the deferred failures per function, name the follow-up, and document the partial-result case (active spec matches, archive unreadable).
- Add the builder-definition fixture and remove paragraph 2's names-versus-shape framing.
- Correct AC3's guard rationale (`-e` accepts directories; the allocators' `-d` guards reject plain files), define the adjacent-comment position in AC1a, and exercise option restoration on error returns.

Guardrail violations: none. Convention violations: none.

## claude-p

**Verdict:** changes-requested

Concerns:
- AC1b versus AC2 (spec.md ~335) and What (~210): the fetch accounting was fixed in one place and left contradicting in two. The round-4 cold-cache proof is still missing.
- `orch_find_member_spec`: the ruling's premise ("silent empty, wrong but not destructive") is false. Why (2a) says an empty result makes the conductor double-allocate. An unreadable archive with an active match also hides a 2-or-more ambiguity.
- AC6's fixture set drops `make_gnu_tool() { grep -P x; }`, the only case where the narrowed `() {` clause and the builder exemption meet. Real builder definitions sit on their own lines (`no-gnu-userland.bats:31,52,77`, `spec-review-payload.bats:480`).
- AC6 paragraph 2 (~spec.md:519) still says the discriminating row proves "the narrowing keyed on names rather than on the `() {` shape". That contradicts the rev-5 ruling, which does both.
- `for t in ` is in the same whole-line `grep -vE` (`tests-portability-sweep.bats:51`), so `for t in a b; do grep -P x "$t"; done` is still swallowed. It is the same blindness class AC6 exists to close.

Suggestions:
- Rewrite What:210 and AC2:335 to the AC1b accounting, and add a cold-cache row or justify its absence.
- Move `orch_find_member_spec` into the fixed set, or correct its table cells and the Out of scope rationale.
- Add the `make_gnu_tool` fixture and a `for t in` fixture (or scope the latter out with a reason).
- Define "command position" to cover `$(make_bsd_path)`, env-prefixed commands and `run` wrappers (`no-gnu-userland.bats:107,200`).
- Round-4 nits still open: adjacent-comment position, `local_options` restore on error returns, the garbled AC6a join, missing-dir and empty-dir control rows, and the guard-retention rationale.

Guardrail violations: none. Convention violations: none.

Note: claude-p's `payload_sha256` was empty because the payload was inline. It recorded this as a `reference_access_failures` entry. Both reviewers attested their reference reads otherwise.

## Synthesis

**Verdict: changes-requested. Quorum 1 is not met. The spec stays `draft`.**

Both reviewers again reported zero guardrail violations and zero convention violations, the second round running. Both attested OK and their outputs are distinct.

**Headline: this round invalidated the premise of a prior operator ruling.** The previous scope ruling fixed only the two id allocators. The other six sites had been described as degrading to "a silent empty result, wrong but not destructive". claude-p checked that description, and it is false for `orch_find_member_spec`. The orchestrating session measured it with an `informed-by: [design/0003]` fixture in both `specs/` and `specs/.archive/`:
- Archive readable: `orchestrate: ambiguous adoption: 2 member specs back-reference design/0003`. This is the correct refusal.
- Archive unreadable: returns `0001-a`, rc=0. The ambiguity is silently hidden, so the conductor adopts a member spec the function exists to reject.

The function's doc comment promises that a `get-frontmatter` read failure on any candidate is an error. It guards unreadable spec files but not an unreadable parent directory.

**New operator ruling:** `orch_find_member_spec` joins the two allocators as in-scope, with per-operand readability checks. The other five sites stay deferred.

**The recurring pattern across rounds 2-5.** In each round a reviewer checked a characterisation the author had asserted without measuring. This round it happened twice:
- The "silent empty, not destructive" claim, which claude-p checked.
- The AC3 cell saying `review_hash_compare_outputs` returns 2 on an unreadable directory. Only the absent case had been verified. The unreadable cell was asserted untested.

Every characterisation in rev 6 should come with the measurement that produced it.

### Measured facts (independent, by the orchestrating session)

1. **`orch_find_member_spec` is destructive-adjacent**, as above (wrong positive, hides ambiguity).
2. **`review_hash_compare_outputs`** returns rc=0 silently on an UNREADABLE directory, not 2 (codex confirmed). `[ -d ]` succeeds on an unreadable directory, so the function reports "outputs distinct". That is a vacuous pass of the false-quorum guard. Only the absent case gives rc=2 plus an error. The AC3 cell "return 2 ... preserved" was false and contradicted Out of scope.
3. **Fetch accounting** (both reviewers): AC1b is correct, but AC2 (~335) and What (~210) still say "two network fetches". The cold-cache provisioning proof requested in round 4 is still missing.
4. **AC6 fixtures** (both reviewers): the builder-definition case `make_gnu_tool() { grep -P x; }` is missing.
5. **`for t in `** (claude-p): it is in the same whole-line `grep -vE` alternation at `tests-portability-sweep.bats:51`, verified verbatim. The one-line loop form is still swallowed after rev 5.
6. **AC6 paragraph 2** (~519, claude-p): it still says the row proves "narrowing keyed on names rather than on the `() {` shape". The rev-5 ruling does both, so the paragraph contradicts the table below it.
7. **The deferred sites do not share one behaviour** (codex, measured). Calling all six "silent empty" was wrong in three ways:
   - `orch_find_member_spec`: wrong positive, hides ambiguity. Now in scope.
   - `sync_resolve_design_dir`: errors, but misattributes the cause ("sync: no design dir for 0003").
   - `review_hash_compare_outputs`: rc=0 silent, a vacuous guard pass.
   - `ws_detect_members`, `consolidate_existing_domains`, `consolidate_backfill_candidates`: genuinely rc=0 silent empty.
   
   The promised follow-up spec is still unnamed (no id).

### Round-4 corrections that held (regression sweep)
- Prospective pin prevention is distinguished from retirement detection (Why 1, What).
- AC3 preserves the missing-round-directory error (rc=2).
- AC3 separates the active and archive enumeration operands.
- AC4 requires absolute allocator failure outcomes.
- AC6 and Open question 3 agree on command-position exemptions.
- AC6b still covers the convention amendment.
- AC5, AC6a's trigger and `paths-ignore` stance, and AC7 are unchanged and consistent.

**Action — ordered list for revision 6:**
1. **Scope.** Add `orch_find_member_spec` to the in-scope set, alongside the two allocators.
   - Add per-operand readability checks for `specs/` and `specs/.archive/`.
   - Add AC3/AC4 rows with absolute expected outcomes: archive unreadable with a back-reference in both trees must refuse, not return `0001-a`. Add active-unreadable and both-unreadable rows.
   - Verify each by mutation.
2. **Correct the deferred-site table per function** with the measured outcomes in fact 7.
   - Rewrite Out of scope so it no longer says "wrong but not destructive" for all six.
   - Name the follow-up spec with an id.
   - Record the partial-result case.
3. **Fix the `review_hash_compare_outputs` AC3 cell.** Measured behaviour is rc=0 on an unreadable directory, rc=2 + error on an absent one, and rc=0 on an empty one.
   - Add separate missing, empty and unreadable control rows.
   - State plainly that the unreadable case is deferred and is a known vacuous pass of the false-quorum guard. Alternatively, the operator may rule it in scope, then test it. Do not leave the cell asserting "preserved".
4. **Fix the fetch accounting.** Rewrite What (~210) and AC2 (~335) to the AC1b wording: two pinned binaries plus Go modules via `go mod download`, with yaml.v3 pinned in go.sum.
   - Add a cold-cache provisioning row, or justify why the `setup-go` cache makes one unnecessary.
5. **AC6 fixtures.**
   - Add the builder-definition fixture `make_gnu_tool() { grep -P x; }` (caught).
   - Add a `for t in a b; do grep -P x "$t"; done` fixture (caught), or scope it out with a stated reason.
   - Define "command position" to cover `$(make_bsd_path)`, env-prefixed commands and `run` wrappers (`no-gnu-userland.bats:107,200`).
6. **AC6 paragraph 2.** Remove the "names rather than the `() {` shape" wording so it matches the table (narrow the `() {` clause AND anchor names to command position).
7. **Round-4 nits still open.**
   - Define "adjacent comment" as an exact position (AC1a ~248, 269).
   - Add `local_options` restore rows on the ERROR-return path.
   - Fix AC6a's garbled join.
   - Correct the guard-retention rationale: `-e` accepts directories, and it is the allocators' `-d` guards that reject plain files.
8. **Before asserting any behaviour in the spec,** run it and record the measurement next to the claim.

Neither reviewer reported a guardrail or convention violation. The remaining defects are localized contradictions and missing fixtures. The one substantive change is the scope ruling in step 1.
reviewed_sha256: 7ecd254fb770253dab5948284404abaa18496e145ac78db27192199abf9cf4b2
