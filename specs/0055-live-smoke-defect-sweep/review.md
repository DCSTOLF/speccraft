# Review — spec 0055, revision 1, round 2 (scoped `--diff`)

Round date: 2026-12-07. Classification: **scoped**, natively this time —
`review.md` was present, so `review_classify` found its prior fingerprint
without help. Delta: `## Why` and `## Acceptance criteria`. Payload 66,240 B
per reviewer (up from 56,612 purely because the prior review is longer — at
`argv` this would now refuse), `ok` on stdin for both.

Subject: the F1–F5 fixes made against round 1, concentrated in AC3a and AC3b.

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|-------|---------|------|-------|--------|
| codex | changes-requested | cli | inherit | openai |
| claude-p | changes-requested | cli | inherit | anthropic |

Both reference attestations validated `ok`. Response artifacts hash
differently (`66c46bcc…`, `d02b870b…`), so this is two models.
`responses_complete: true`, **`approval_quorum_met: false`** — two
`changes-requested` verdicts, so there is no promotion question this round.

**Attestation note, and an improvement worth recording.** Neither `cli`
reviewer can hash its payload: the bytes arrive on stdin with no path. `codex`
returned `payload_sha256: ""`; `claude-p` returned an explicit
`"not-computable: …"` string and said it was *deliberately not* substituting
`spec.md`'s on-disk digest — the substitution flagged in round 1. Its cited
digest `77ec3f17…` matches the current `spec.md` exactly, so it demonstrably
read the live file. Both are honest answers to an unanswerable question; the
field should either be validated for `cli` or not asked of it. Tracked outside
this spec.

## Outcome: F1–F5 settled, two new blockers

Confirmed fixed by both reviewers, independently, against source:

- **F1** — the sixth positional, the writer's refusal of a cwd-less
  `codex-plugin` block, and canonicalizing the cwd as the root already is.
  `claude-p`: "production can't write a block the resolver would treat as
  legacy, and the legacy fixture has to be written by hand. That holds
  together."
- **F3** — the row now counts `printf`/`echo` emitters, not occurrences.
- **F4** — `dirname "$art"` is sound; `claude-p` re-verified all three call
  sites and additionally confirmed `commands/arch` and `commands/pm` have no
  direct `review_dispatch_agent` call.
- **F5** — the arithmetic (8 + 1 + 1) is correct.
- **AC3a's sweep diagnostic** — `claude-p` confirmed the mixed-file row asserts
  a real change rather than something already true: the sweep prints only a
  generic `quarantined <outcome> <id>` line, and because
  `_review_quarantine_field` stops at the first match, that line names only the
  **first** block. The negative will bite.

**F2 is only partly fixed, and the remaining half is blocking.**

## Findings

### G1 — The fault-injection row cannot pass as written (BLOCKING, both reviewers)

My F2 fix specified a failed quarantine write's *reporting* — a token, a stderr
diagnostic, a non-zero return — and then asserted the round dir is "still
present after a subsequent lease-expired sweep". Verified: it cannot be.

`review_round_quarantined` is exactly `[ -f "$dir/quarantine" ]`, and the
sweep's retention branch (`review-round.lib.sh:371`) calls it. Every other
lease-expired dir goes to `review_round_reclaim` (`:403`). **Retention is
decided solely by the quarantine file existing**, and nothing in the sweep
reads an outcome token. If the write failed, there is no file, and the dir is
reclaimed.

`claude-p` named this precisely: "This is the same thing F2 fixed one level up:
the spec says what must happen but not what makes it happen." The fix for F2
reproduced F2's own defect one layer down.

**And the obvious mechanism does not work.** I was going to specify a
`quarantine.pending` sentinel written before the real record. `claude-p` ruled
it out first: "whatever made the quarantine write fail (an unwritable dir, a
full disk) will likely make that write fail too." Any durable protection is
another write to the same location that just failed.

**Resolution — state the limit instead of inventing a mechanism.** If the
quarantine write fails, the dir *cannot* be durably protected, and the spec
should say so in the same voice it already uses for "no shell-reachable API can
ask whether a subagent is alive". Drop the survival assertion; pin what is
guaranteeable: the token, the diagnostic naming the dir and job id, the
non-zero return, and that the round does **not** proceed to finalize as though
nothing happened.

### G2 — The writer can publish a partial record and report success (`codex`)

`review_round_quarantine` assembles into a same-dir temp and publishes with
`mv -f`:

```
{ … } > "$tmp"
mv -f "$tmp" "$dir/quarantine"
```

The group's exit status is only its **last** command's, there is no check
before the rename, and the function returns `mv`'s status. So a failed `cat` of
an existing record, or a short write, still reaches the rename, publishes a
truncated record, and returns **0** — the dispatcher then reports the paths are
protected.

The hazard is already named in the file: the comment at `:510` worries that "a
half-written quarantine record would be read as 'not quarantined' and the dir
reclaimed under a live reviewer." The guard for it was never written.

**Resolution:** validate the assembled record before publishing — the group's
status checked, and the temp asserted to contain the id and end with its
expected final line — then rename. Negative: inject a failure before the rename
and assert existing blocks stay byte-identical and the helper emits
`codex-quarantine-failed`.

### G3 — The round-dir refusal is not scoped to its owning mode (`claude-p`, recorded as a convention violation)

AC3b says "a `codex-plugin` dispatch whose artifact is not inside a round dir
fails by name" but never states that the check is **gated on that mode**. Put
before `case "$mode"`, it would break every `cli`/`acp` dispatch row that
passes a `mktemp` artifact — which is most of them.

This is the repo's own recorded lesson: a new mode's validation arm must sit
behind that mode, or unrelated callers stop working. Spec 0054 shipped exactly
this mistake once already.

**Resolution:** scope the check explicitly to the `codex-plugin` branch, and
name the predicate that defines a "live round dir" — `claude-p` asks the right
question: inside `review_round_parent`, and holding a lease?

### G4 — The check's timing is unspecified (`claude-p`)

If the round-dir validation runs only on the cancel path, a dispatch with an
out-of-round artifact has **already launched a Codex job** before the refusal
fires — and then there is nothing to quarantine, which is the precise situation
the check exists to prevent.

**Resolution:** the check runs **before `task` is launched**, and the spec says
so.

### G5 — The refusal needs a positive control (`codex`)

AC3b's negative asserts that an artifact outside a round dir fails by name.
Nothing stops that passing for a dispatcher that refuses **every** artifact.

**Resolution:** pair it with a positive case driving the shipped invocation
with a valid round artifact — `codex` also notes AC3's external-cwd dispatch
row now needs a valid round artifact in its fixture, since the precondition did
not exist when that row was written.

### G6 — The Why taxonomy's categories still do not map onto the ten items (`claude-p`)

F5 fixed the arithmetic but not the classification. Defect 6 (`hooks.json`
quoting) was found by `claude plugin validate`, a tool this repo had never run;
it was not found by "talking to a real external service", and no other bullet
fits it. Only defect 1 clearly fits that bullet.

**Resolution:** either name which defects each bullet covers, or reword the
external-service bullet to include the validator.

### G7 — Three smaller corrections (`claude-p`)

1. **The emitter count has a hole.** An emitter building the token from a
   variable — `printf 'failed %s %s'` — escapes a `printf`-line count.
   Acceptable only if the end-to-end row covers it; say so rather than leaving
   it implied.
2. **The doc-assertion row is a name grep**, the shape AC8b(ii) rejects. Tie it
   explicitly to the end-to-end row that covers the behaviour, or it is the
   weak form this spec elsewhere refuses.
3. **AC10's floor re-derivation must include `REVIEW_FAILURE_REASONS`.** Adding
   `codex-quarantine-failed` to that list (`review.lib.sh:344`) may move any row
   pinning it.

## Regressions in previously-settled criteria

None, per both reviewers. Specifically re-confirmed: AC1–AC3 remain consistent
with one cwd owning the lifecycle and AC3a extending it through recovery;
AC4–AC9b are untouched by the delta; and AC2's tightened pass condition does
not conflict with AC3b, because `review_codex_job_cancel` stays a pure
predicate treating any terminal status as success.

## Recommendation

Fix G1–G7 and re-review. G1 and G3 are the load-bearing ones: G1 because the
spec currently promises a guarantee the design cannot deliver, and G3 because
implementing it as written would break unrelated dispatch modes. G1's
resolution is to *narrow the claim*, not to add a mechanism — the honest answer
is that a failed quarantine write cannot be compensated for.
reviewed_sha256: 77ec3f17a85adfa7eb7f4a3427b34d2fac6cae39571e689e6750129c2a185f55
