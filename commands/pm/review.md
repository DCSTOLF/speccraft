---
description: "Review the active product brief: pm-critic self-check, then cross-model review."
argument-hint: ""
allowed-tools: ["Read", "Write", "Edit", "Bash", "Agent", "TaskStop", "Bash(shasum:*)", "Bash(sha256sum:*)"]
---

Review the active product **brief**. Two stages: a cheap single-model
self-check, then the cross-model review.

**IMPORTANT**: Execute ALL steps below using your tools before responding. Do
not describe steps — carry them out.

Steps:

1. **Resolve the active brief.**
   ```bash
   REPO_ROOT="$(speccraft-state find-root)"
   ACTIVE="$(speccraft-state get active_product)"
   ```
   If empty, error: "No active product brief. Run /speccraft:pm:new first."
   `BRIEF="$REPO_ROOT/product/$ACTIVE/brief.md"`.

2. **Self-check (runs FIRST).** Invoke the `pm-critic` subagent on `$BRIEF`.
   If it returns `needs-work`, surface the checklist failures and stop —
   fix the brief, then re-run. The pm-critic is a single-model self-check,
   not a review quorum.

3. **Cross-model review.** Only after pm-critic is satisfied, run the shared
   `review-round` procedure (`skills/review-round/SKILL.md`) over the enabled
   agents in `.speccraft/agents.toml`, with `KIND=brief`, `brief.md` as the
   document under review and `templates/prompts/pm-review.md` as the template,
   then synthesize via the `cross-reviewer` subagent.

   Pass `--label "Product brief under review (frozen for this round)"` to the composer. The default heading says "Spec
   under review", which would tell the reviewer to check this document
   against acceptance criteria a brief.md does not have.

   It is the same multi-model backend `/speccraft:spec:review` uses, and that
   backend now dispatches by the registry's `mode`: `cli` and `acp` through
   `aux-delegator`, `codex-plugin` through the Codex plugin's companion, and
   `subagent` from this orchestrating session via the Agent tool.

4. **Gate the write on a complete round.** A refusal is not a verdict, and a
   synthesis of refusals must never replace a real prior review:
   ```bash
   BRIEF_DIR="$REPO_ROOT/product/$ACTIVE"
   AUTHORS="$(review_doc_authors "$BRIEF_DIR/brief.md")"
   if ! review_responses_complete "$OUTCOMES"; then
     review_finalize_round "$BRIEF_DIR" "$QUORUM" "$OUTCOMES" brief \
       .speccraft/agents.toml "$AUTHORS"
     exit 0
   fi
   ```
   On that branch an existing `product/$ACTIVE/review.md` is left
   **byte-unchanged** and none is created where none existed; the report names
   every refusal and every verdict that WAS obtained. Only when the gate passes
   do you **stage** the synthesized verdict and hand it over:
   ```bash
   CANDIDATE="$ROUND_DIR/review.candidate.md"
   # …`cross-reviewer` writes the synthesized review into $CANDIDATE…
   review_finalize_round "$BRIEF_DIR" "$QUORUM" "$OUTCOMES" brief \
     .speccraft/agents.toml "$AUTHORS" "$CANDIDATE"
   ```
   Do **not** **Write** `product/$ACTIVE/review.md` yourself. Finalize validates the
   candidate's `## Reviewers` table BEFORE any durable write and is the only
   writer; on a refusal the report carries `synthesis: refused <reason>`, the
   prior `review.md` is byte-unchanged, nothing is promoted or stamped, and both
   round predicates are unchanged — a malformed artifact is a publishing fault
   and must not retroactively un-approve a round that approved.
   The `brief` kind is what keeps this lane out of the spec lane's durable
   writes: no `review-snapshot.md` is promoted and no `reviewed_sha256:` is
   stamped, because a brief has neither. The report's `status:` stays `draft`
   even at quorum — a brief is promoted by `/speccraft:pm:prioritize`, never by
   a review round.

5. Suggest next step: `/speccraft:pm:prioritize` or `/speccraft:pm:close`.
