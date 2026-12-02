# Review — spec 0055, revision 1 (scoped `--diff` round)

Round date: 2026-12-02. Classification: **scoped** (section-level delta over the
r0 reviewed image). Changed sections: frontmatter, `## Why`, `## What`,
`## Acceptance criteria`. Payload 56,612 B per reviewer, `ok` on stdin for both.

Subject of the round: **AC3b**, added at revision 1 for defect 10 (an
unconfirmed Codex cancel never quarantines anything), plus the count and
provenance edits in `## Why` / `## What`.

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|-------|---------|------|-------|--------|
| codex | changes-requested | cli | inherit | openai |
| claude-p | approve-with-comments | cli | inherit | anthropic |

Both reference attestations validated `ok` (exact digests for
`.speccraft/architecture.md` and `.speccraft/conventions.md`). The two response
artifacts hash differently (`998308ee…`, `b1bd486c…`), so this is two models
and not one counted twice.

**One attestation caveat, recorded rather than smoothed over.** `claude-p`'s
`payload_sha256` is `3387756e…`, which is the digest of `spec.md` on disk, not
of its 56,612 B payload (`6fb10005…`). Its own discussion says so. This does
**not** invalidate the verdict — the payload-digest arm is scoped to `subagent`
mode, and a `cli` reviewer receives bytes on stdin with no path to hash — but it
is the second round in which a reviewer substituted a different digest under
that key, and it means `claude-p` read `spec.md` from disk rather than only the
frozen image handed to it. `codex`'s `payload_sha256` matched its payload
exactly.

## Outcome

**Not promoted to `reviewed`.** `approval_quorum_met` is `true` on the default
quorum of 1, satisfied by `claude-p`'s `approve-with-comments` alone — but the
two reviewers **independently** identified the same blocking contradiction in
AC3b, and I verified it against source. Promoting on the count would plan
6–8 tasks against an AC that cannot be implemented as written.

## Findings

All five were checked against the source before being recorded here. None was
taken on the reviewer's word.

### F1 — AC3b's normative call cannot record the cwd it claims to record (BLOCKING, both reviewers)

AC3b specifies
`review_round_quarantine "$dir" "$job_id" codex-cancel-unconfirmed codex-plugin "$root"`
and the same paragraph says it records "the launch `cwd` per AC3a". The writer
takes **five** positionals (`review-round.lib.sh:471`) and has no cwd slot.

The consequence is worse than a doc slip, and `claude-p` traced it correctly:
AC3a classifies a block with no `cwd ` line as **legacy**, which is *retained
with a diagnostic, forever*. So AC3b implemented literally would make every
quarantine production creates permanently unresolvable, and unconfirmed-cancel
round dirs would accumulate without bound. The "safe" direction of AC3a's
legacy rule is what makes this silent.

**Resolution:** the writer grows a sixth positional, AC3b's call passes `"$cwd"`,
and — `claude-p`'s addition — AC3a states that the writer **refuses** a
`codex-plugin` block with no cwd, mirroring its existing refusal when the root
is missing (`review-round.lib.sh:486-489`). Then production cannot create a
block that resolves as legacy; only genuinely pre-existing records can.

### F2 — The quarantine-failure branch is unspecified (BLOCKING, both reviewers)

AC3b says "a failed quarantine must not degrade to printing the outcome alone"
and stops there — no outcome token, no return code, no statement of what the
round records. If the helper prints nothing and returns non-zero, the round may
record no outcome for that agent at all, losing the "may still be running"
signal in precisely the case where it matters most. The end-to-end row covers
only a successful write.

This is the **same shape as AC9a → AC9b in this spec**: a prohibition stated
without its consequent sequence. That precedent is the argument for fixing it
now rather than discovering it in implementation.

**Resolution:** name the diagnostic, the non-counting outcome and the non-zero
return, and add a fault-injection row that forces the writer to fail and asserts
the round dir survives a later lease-expired sweep.

### F3 — The sole-emitter row counts a literal that already appears twice (`claude-p`)

AC3b asserts "exactly **one** production emitter of the literal
`failed codex-cancel-unconfirmed` across `commands/`". Verified: it appears
**twice** — a comment at `review-codex.lib.sh:843` and the printf at `:867`. So
the row is unsatisfiable without rewording a comment, and — the sharper half — a
count of one would be **satisfied by the comment alone with no printf anywhere**.
That is this spec's own inert-assertion class reappearing inside a row meant to
prevent it.

**Resolution:** count executable emitters (`printf`/`echo` lines), not string
occurrences.

### F4 — `review_dispatch_agent`'s positional hazard is unaddressed (`claude-p`)

AC3b threads the round dir "through `review_dispatch_agent`" without saying
where. The signature is
`<agents.toml> <agent> <artifact> [cwd] [timeout-s]` (`review.lib.sh:2130-2143`),
and all three shipped call sites pass **three** arguments. Inserting at 4
silently changes what every existing call means; appending at 6 forces those
sites to pass `cwd` and `timeout-s` explicitly to reach it — reintroducing
defect 2's shape, an optional positional callers can get wrong with no error.

**Resolution:** derive the round dir from `dirname "$art"` and assert it is a
live round dir. All three sites already build the payload as
`$ROUND_DIR/$agent.payload`, so the derivation is sound and removes the
positional hazard entirely. I reached the same conclusion independently while
reading the call sites before this round.

### F5 — The revision's own provenance prose is now self-contradictory (`claude-p`)

Three sentences disagree after the mechanical count bump:

- `:24` — the live smoke "surfaced **ten defects** that nothing else had caught";
- `:48` — defect 10 was found "while implementing AC3a, by neither a reviewer nor
  a job";
- `:58` — "Two of the ten were found by reviewers rather than by running
  anything, and both were found by cross-model review of this spec."

Defect 10 was found by neither the smoke nor a reviewer, so `:24` overcounts what
the smoke surfaced and `:58`'s second reviewer-found item is unidentified. This
is my error, not the reviser's: I accepted a denominator bump without re-reading
the sentences it changed.

**Resolution:** state the provenance split explicitly — nine from the smoke and
its follow-on work, one found while implementing AC3a — and name which items the
review rounds found.

## Regressions in previously-settled criteria

Both reviewers swept the unchanged ACs and found none. Recorded specifically:

- **AC9b resolves round 3's publication concern.** Both reviewers confirmed the
  staged-then-validated-then-published sequence preserves `review.md` and
  `review-snapshot.md` byte-identically, stamps no fingerprint, promotes no
  status, and leaves the quorum calculation unchanged.
- **Defect 10 is real and belongs here.** `claude-p` independently verified the
  bare `printf … ; return 1` at `review-codex.lib.sh:867` and the absence of any
  production `codex-plugin` quarantine call, and endorsed both the reasoning for
  fixing it in this spec (AC3a's `cwd ` field is meaningless until something in
  production writes it) and the decision to make the SKILL.md sentence true
  rather than delete it.
- AC1/AC2/AC3 remain consistent with the round-dir threading; AC4–AC8b are
  untouched by the delta; AC10's parity list correctly gained
  `review_codex_cancel_unconfirmed`.

## Two carried notes for the plan

- **`review-code` is unaffected by AC9a/AC9b** and should say so: its runbook
  column records "Verdict written to: nothing durable", so it has no `review.md`
  to stage or validate.
- **The 119 + 1 name floor will move.** Existing dispatch rows that call the
  `codex-plugin` path with three arguments must change once the missing-round-dir
  refusal lands. Those edits need counting against AC10's floor so they do not
  surface later as accidental drift.

## Recommendation

Fix F1–F5 in `spec.md`, then re-review scoped. F1 and F2 are blocking: each
would ship a defect of the same class this spec exists to remove. F3–F5 are
corrections to rows and prose that are cheap now and expensive after planning.
reviewed_sha256: 3387756e6bcecc09a369852f4a092b0bf7896c929088d1c8acabf4a7db47ed42
