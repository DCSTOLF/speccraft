# Review — spec 0055, revision 1, round 3 (scoped `--diff`)

Round date: 2026-12-09. Classification: **scoped**, natively. Delta: the G1–G7
fixes, almost all of them inside AC3a and AC3b. Payload 72,982 B per reviewer
(up again from 66,240 — see the note below), `ok` on stdin for both, and at
`argv` this would refuse for the second round running.

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|-------|---------|------|-------|--------|
| codex | changes-requested | cli | inherit | openai |
| claude-p | changes-requested | cli | inherit | anthropic |

Both reference attestations validated `ok`. Response artifacts hash
differently (`31389fe0…`, `362d3fc3…`), so this is two models.
`responses_complete: true`, **`approval_quorum_met: false`** — two
`changes-requested` verdicts, so there is no promotion question this round.

**Attestation note — and a correction to what the last two rounds concluded.**
`codex` returned `payload_sha256: "159963d64cc33fdd…"` and it is an **exact
match** for `codex.payload` on disk. So the field is *not* universally
unanswerable for a `cli` reviewer, as round 2's note had it: the codex
companion's transport gives its reviewer something hashable, and round 2's
empty value was a one-round lapse rather than a structural limit. `claude-p`'s
case is genuinely structural — the bytes arrive on stdin with no path — and it
again declined to substitute, citing `spec.md`'s `13f12815…`, which matches the
live file exactly. The right fix is therefore to **validate the field for `cli`
when it is non-empty**, not to stop asking for it. Tracked outside this spec.

## Outcome: G1–G7 settled, four new findings, all verified

`claude-p` re-checked every G fix against source rather than prose and
confirmed each, including that all nine line citations added in the delta match
the tree. Specifically settled: G1 (the survival assertion is gone and the
limit is stated with correct citations), G2 (validate-before-publish names the
real hazard), G3/G4 (the check is inside the `codex-plugin)` arm at
`review.lib.sh:2185`, ahead of `review_codex_task_argv`), G5 (paired positive,
`cli`/`mktemp` third case, AC3 fixture change), G6 (each bullet names its
defects), G7 (all three).

The four new findings pair up: the two reviewers approached the **same two
defects** from opposite ends, which is the strongest signal this round
produced.

## Findings

### H1 — The G2 fix validates the new block and not the carried ones (`codex`, BLOCKING)

Reproduced directly. For a group whose carry-over `cat` fails but whose
`printf`s succeed:

```
group exit status: 0
temp has id line : 1
temp last line   : at now
```

All **three** of the checks G2's fix specified — the group's status, an `id `
line, the expected final line — pass, while the pre-existing blocks are gone.
Publishing that record loses a live reviewer's quarantine block, which is
exactly the round-8 defect the append behaviour exists to prevent
(`review-round.lib.sh:514-520`).

My G2 fix checked the integrity of the block being *added* and said nothing
about the blocks being *preserved*.

**Resolution:** require the carry-over's own status, and pin the arithmetic —
the published record's block count must equal the prior count + 1. Fault-inject
the carry-over read specifically, not merely "before the rename".

### H2 + I2 — The round-dir predicate is wrong in both directions (both reviewers)

`codex` says it is too **loose**; `claude-p` says one clause of it is too
**tight**. Both are right, and one predicate fixes both.

*Too loose* (`codex`): "inside `review_round_parent`" admits a **nested**
directory, and `review_round_sweep` iterates `for entry in "$parent"/*`
(`:360`) — **direct children only**. A quarantine written in a nested dir
protects nothing, because the sweep never visits it. It also admits a dir whose
lease has already expired, which can be reclaimed before the cancel path writes
its quarantine at all.

*Too tight* (`claude-p`): "and not itself quarantined" **contradicts the
writer's own design**. `review_round_quarantine` APPENDS blocks precisely
because "one round can have two reviewers whose stop never confirmed"
(`:514-520`, the round-8 rationale). With that clause, once *any* block exists —
including a `subagent-stop-failed` written by the orchestrator for an unrelated
agent — every later `codex-plugin` dispatch in the round is refused by name. A
reviewer is lost to another agent's failure, quietly (it reads as one more
unavailable agent), and the second-quarantine case the append design exists to
serve becomes **unreachable in production**.

**Resolution:** a positive liveness predicate — a **direct child** of the
canonical round parent, not a symlink, holding an **unexpired lease** — and
drop the unquarantined clause entirely. Add a row: a dir already holding a
`subagent-stop-failed` block still accepts a `codex-plugin` dispatch, and an
unconfirmed cancel there appends a **second** block (count 2).

### H3 + I1 — The failed-write branch has no consequent, and the real danger is the round's own cleanup (both reviewers, BLOCKING)

`codex`: the fault-injection row "does not explicitly drive a shipped round
caller", and the helper's non-zero status alone does not establish that the
caller aborts. `commands/spec/review.md:155` redirects dispatch stdout into
`$ROUND_DIR/$agent.out`, while `$OUTCOMES` is appended at `:88/112/118/131/
137/152/193` — so nothing in the shipped driver handles `codex-quarantine-failed`
at the dispatch site.

`claude-p` found what the consequent should be, and in doing so found something
worse. **`review_round_cleanup` is blind to Codex jobs.** Its two liveness
gates are `review_round_quarantined` (no file → no refusal) and
`review_round_all_terminal`, and the latter loops **only** over
`review_subagent_active_list`, which is `find … -name '*.subagent'`
(`:1036-1048`). A Codex job leaves no such stamp, so the list is empty, and by
that function's own documented rule — "a round with NO launch records is
terminal" — it returns 0. The runbook's end-of-round
`review_round_cleanup "$ROUND_DIR"` (`skills/review-round/SKILL.md:449`) then
`rm -rf`s the dir **immediately, in the same session**, under a job that by the
token's own definition may still be running.

So the spec's stated limit — "not protected against a later lease-expired
sweep" — **understates it twice over**: today (defect 10, pre-fix) and after
this spec (whenever the quarantine write fails), the dir is deleted at *round
end*, not at lease expiry. That is a fact about defect 10 the Why does not
currently carry.

**Resolution:** name the consequent — on `codex-quarantine-failed` the runbook
**skips `review_round_cleanup`** for that round dir, leaving it to lease
reclamation; synthesis and quorum still run with that agent non-counting. This
is guaranteeable without a second write, so unlike the G1 survival assertion it
does not run into G1's limit: it requires only that a step **not** be taken.
The row then asserts the payload and `$agent.out` are still present after the
round ends. And the Why records that cleanup, not the sweep, is defect 10's
fast path.

### H4 — Smaller corrections (one from each reviewer)

1. **The end-to-end row should assert exactly one outcome line** (`codex`). The
   retention assertions alone can pass with a second emitter present.
2. **The taxonomy's last two bullets break the labelling** (`claude-p`). Six
   name their defect numbers; the last two say "One is…" / "One was found…" in
   a section that opens by warning that an unattributed taxonomy invites a
   miscount. Label them Defect 10 and Defect 9.
3. **The provenance sentence and defect 6's bullet disagree** (`claude-p`).
   "Eight came from the live smoke and the audit it prompted" includes defect 6,
   which its own bullet attributes to `claude plugin validate` — a validator
   this repo had never run, not the smoke. Say the audit included running the
   validator.

## Regressions in previously-settled criteria

None, per both reviewers. Re-confirmed explicitly: AC1–AC3, AC3a's non-delta
parts, AC4–AC9b and AC10 are unaffected; AC2's tightened pass condition still
does not conflict with `review_codex_job_cancel` remaining a pure
terminal-status predicate; and `claude-p` additionally endorsed the
`review-code` exclusion paragraph under AC9b as a correct clarification.

## Recommendation

Fix H1, H2+I2 and H3+I1, then implement. H1 and H3+I1 are the load-bearing
ones. Both reviewers characterised the remaining work as "a sentence or two of
spec text" each, and the round's own shape supports that reading: rounds 1→3
moved from prose and argument counts, to mechanism, to the specific branch
inside the mechanism. The findings are converging on one criterion — AC3b, the
only criterion added at revision 1 — rather than spreading.

One substantive consequence beyond AC3b: H3+I1 expands what defect 10 costs,
and the Why must say so.
reviewed_sha256: 13f12815224ba315749126fae629e98531391a263262ff0f797f877e265c4631
