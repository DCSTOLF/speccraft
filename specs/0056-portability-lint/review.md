---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: approve-with-comments
generated: 2026-12-16T00:00:00Z
---

# Cross-model review - 0056 (round 6, scoped --diff re-review)

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | approve-with-comments | cli | inherit | anthropic |

## codex

**Verdict:** changes-requested

Concerns:
- AC3's archive-absent control requires empty output and exit 0 unconditionally. An active match must still be returned when the archive is absent, so the row contradicts AC3a and risks double-allocation.
- AC3's readability checks do not cover a readable directory that lacks the search bit. A mode-0400 `specs/` passes `-r` while hiding an active match, which reproduces the false-zero adoption failure.
- AC6 requires env-prefixed and run-wrapped builder fixtures but delegates their expected exemption behaviour to a future definition, so the oracle is unspecified.
- AC3 corrects the `review_hash_compare_outputs` table but does not explicitly require the separate absent, empty and unreadable control rows that round 5 asked for.

Suggestions:
- Split the absent-archive control into zero active matches (empty output) and exactly one active match (the matching slug).
- Require effective read AND search access for enumeration parents at all three in-scope sites. Add mode-0400 controls beside the mode-000 ones, with absolute failure assertions and mutation verification.
- Specify caught or exempt for `FOO=1 make_gnu_tool` and `run make_gnu_tool`, including a later GNU execution on the same line.
- Require explicit missing, empty and unreadable round-directory characterization rows, with the unreadable outcome marked a known defect deferred to 0057.

## claude-p

**Verdict:** approve-with-comments

Concerns:
- AC6 "command position" is only partly defined. A builder inside `$(...)` is declared NOT in command position, which inverts ordinary shell semantics, and the spec never states the expected outcome for `$(...)`, env-prefix or `run` forms. Real instances are at `no-gnu-userland.bats:107,149,...` and `:200`.
- AC6 row 6 requires `for t in a b; do grep -P x "$t"; done` to be CAUGHT, but the `for t in ` alternative in the `grep -vE` at `tests-portability-sweep.bats:51` has no stated fate (removed, narrowed or re-anchored).
- AC2's cold-cache row names an environment (no setup-go cache, no pre-installed CLI) but no mechanism. A bats row on a warm dev host cannot produce it.

Suggestions:
- Add AC6 fixture rows with explicit outcomes: `x="$(make_bsd_path)"`, `FOO=1 make_gnu_tool "$d" tac`, `run make_gnu_tool "$d" tac`, plus a combined real-tree row `V="$(make_bsd_path)" run bash x; grep -P y` expected CAUGHT.
- Add a third line to the AC6 clause table for `for t in ` and cite the measurement that no real-tree `for` line depends on it.
- Merge the two split warning paragraphs on `review_hash_compare_outputs` in AC3, so a later revision cannot fix one and miss the other.
- Pin a distinct, named error and rc for the three fixed sites, so "refused because unreadable" cannot pass on the ambiguity message.

## Violations

Both reviewers reported zero guardrail violations and zero convention violations. This is the third round running with none.

## Synthesis

**Disposition (operator ruling, not arithmetic).** Quorum is 1 and is met arithmetically: claude-p approved with comments and codex requested changes. The operator has ruled NOT to promote on that count. Spec 0056 stays `draft` for a revision 7 and one more round. This is a deliberate decision to close a real hole and the open wording gaps first. It is not a stall. The frontmatter `verdict` is the mechanical quorum result (no reviewer rejected), and the ruling above takes precedence over it. The round report carries no `single_vendor_approval` line, so the field is omitted. The lone approval is claude-p (anthropic).

**The round's character changed.** Rounds 2-5 each falsified a premise the author had asserted without measuring. Round 6 found no false premise. It found one real behavioural hole and several under-specifications. Round 5's blockers are resolved: the contradictory fetch accounting, the false table cells and the wrong scope premise. This is the first round where convergence is visible.

**Facts independently measured by the orchestrating session this round**

1. **The hole (codex, confirmed).** A check written as `[ -r "$dir" ]` is inert for the failure it was added to prevent. On a mode-0400 `specs/` (readable, not searchable) holding a real back-reference, `[ -r "$T/specs" ]` PASSES. `orch_find_member_spec` still returns empty with rc=0, so the false-zero adoption persists. The control at mode 0700 returns `0001-a`. Directory enumeration needs the search bit, so the check must test `-x` as well as `-r`, or test enumeration directly. The existing mode-000 fixture would pass a wrongly written check because 000 clears both bits. The mode-0400 fixture is the discriminating one.
2. **AC3 archive-absent control (codex, confirmed).** The control demands empty output and exit 0 unconditionally. An active match must still be returned when the archive is absent. As written it contradicts AC3a and risks the double-allocation the spec exists to prevent.
3. **AC6 command position (claude-p, confirmed and settled by measurement).** The spec treats a builder inside `$(...)` as not in command position and leaves env-prefix and `run` outcomes unstated. Real instances: `make_bsd_path` inside `$(...)` at `no-gnu-userland.bats` lines 107, 149, 158, 167, 175 and 187. Line 200 (`SPECCRAFT_PROBE_PATH="$(make_bsd_path)" SPECCRAFT_FAKE_BASH_MAJOR=3 run bash "$SCRIPT"`) has an env prefix, `$(...)` and `run` on one line. None of those lines carries a GNU token, so treating `$(...)` builders as non-exempt is safe today. The two command-position calls that do carry tokens are `no-gnu-userland.bats:176` (`make_gnu_tool "$FIX/extra" tac`) and `spec-review-payload.bats:505` (`make_digest_tool ... sha256sum ...`). The exemption is load-bearing there.
4. **AC6 row 6 `for t in ` alternative (claude-p, independently reproduced).** No `for ... in` line in `tests/hooks` carries a form that `gnu_form_pattern` matches. Removing the alternative is therefore safe for the stay-green clause.
5. **AC2 cold-cache mechanism (claude-p, confirmed).** A bats row on a warm host cannot produce the environment. The row needs a stated mechanism (a `lint.yml` step or job with `cache: false` and a clean PATH, or a fresh-container run). Without one it is unimplementable, or it lands warm, which is the inert shape the AC exists to prevent.
6. **AC6 env-prefix and run-wrapped fixtures (codex, confirmed).** Their expected behaviour is delegated to a future definition. This is the same gap as item 3.
7. **AC3 control rows (codex, confirmed).** AC3 corrects the `review_hash_compare_outputs` table but does not explicitly require the separate ABSENT, EMPTY and UNREADABLE control rows that round 5 asked for.

**Behaviour change versus wording.** Only item 1 changes what the code must do. Every other item is specification wording: a missing oracle, an unconditional control, an unstated mechanism or an unrecorded measurement.

**Action:** Revision 7 of spec 0056, in this order.

1. (Behaviour) For all three in-scope enumeration sites, require effective read AND search access on each existing enumeration parent, or test enumeration directly. Add mode-0400 controls beside the mode-000 ones. Assert absolute failure with a distinct, named error and rc, not the ambiguity message. Include a mode-0700 positive control that returns `0001-a`. Prove with mutation that a `-r`-only implementation fails the mode-0400 row.
2. (Wording) Make the AC3 archive-absent control conditional on the active tree. Split it into zero active matches (empty, rc 0) and exactly one active match (the slug, rc 0).
3. (Wording) State the AC6 outcome for all three forms (`$(...)`, env-prefix and `run`), and add the combined row `V="$(make_bsd_path)" run bash x; grep -P y` expected CAUGHT. Record measurement 3, including the two load-bearing command-position lines. Reconcile the "command position" wording with ordinary shell semantics.
4. (Wording) State the fate of the `for t in ` alternative (remove it) and record measurement 4.
5. (Wording) Name the cold-cache mechanism for AC2 (`lint.yml` step or job with `cache: false` and a clean PATH, or a fresh container).
6. (Wording) Require the explicit ABSENT, EMPTY and UNREADABLE control rows for `review_hash_compare_outputs`, with the unreadable outcome marked as a known defect deferred to 0057.
7. (Wording, optional) Merge AC3's two split warning paragraphs on `review_hash_compare_outputs` into one.
reviewed_sha256: 6420c562db6ac7c225cc7492937fefc88e411fd28a705c51c52d89842f7cb4b3
