---
id: "0055"
title: "What the live smoke found: a cwd-keyed job store, an archive-blind id allocator, a documented-but-unimplemented quarantine, and seven latent test and portability bugs"
status: planned
created: 2026-11-26
revision: 1
authors: [claude]
packages: ["commands/spec", "hooks", "tests/hooks", "specs/domains", "skills"]
related-specs: ["0025", "0051", "0052", "0054"]
domains: [external-tool-boundaries, spec-lifecycle, ci-and-e2e]
---

# Spec 0055 — What the live smoke found

## Why

Spec 0054 closed carrying ACs 26/26a, its manual credit-spending live smoke.
That smoke was run on a credentialed host on **2026-11-26**. It did what it was
written to do: it proved the `codex-plugin` dispatch path works live
(`task --background` → `status` → `result`, 12.4 s) and that a real cancel is
confirmed and the detached broker actually stops — the one thing no stub can
establish.

It, and the work it set in motion, surfaced **eleven defects that nothing else had
caught**: not 1,093 green bats, not a green Go suite, not nine spec-review
rounds, not four cross-model code-review rounds, and not five CI jobs across
Linux and macOS. That is the point worth recording. Each of these is invisible
to the checks this repo already runs, for a specific and different reason:

Each bullet names the defects it covers, because an unattributed taxonomy
invites exactly the miscount this spec already made once:

- **Defect 1** is only reachable by **talking to a real external service**,
  whose behaviour the stub `node` does not model — the companion's job store is
  keyed by a property no stub reproduces.
- **Defects 3, 4 and 8** are **in spec 0054's own close work** — written after
  the last review round and after the last CI run, so no reviewer and no job
  ever saw them.
- **Defect 5** is a **documentation claim** that is simply false, and prose is
  the one artifact no test asserts.
- **Defect 2** is **latent in a function's contract**: no current caller trips
  it, so every test passes while the parameter stays a trap.
- **Defect 6** was found by **running a hermetic validator this repo had never
  run** — `claude plugin validate`. Not an external service and not a reviewer:
  a check that existed, applied, and had simply never been invoked. It is the
  cheapest finding in the list and the one with the clearest lesson, which is
  why the owed `actionlint` spec is the right home for making it routine.
- **Defect 7** is a **live collision hazard in `/speccraft:spec:new` itself**,
  created when spec 0025 began archiving closed specs and never noticed since,
  because allocating an id is a thing the command tells a model to do by hand.
- **Defect 10** is a **documented guarantee with no implementation**: the skill states
  that an unconfirmed Codex cancel quarantines the round dir, and every layer
  below that sentence exists — the outcome token, the quarantine writer, the
  resolver, the operator runbook — except the call that joins them. No test
  catches it because **the tests supply the missing call themselves**:
  `review_round_quarantine … codex-plugin` has 22 test call sites and zero
  production ones, so the suite exercises a path production never takes. Found
  while implementing AC3a, by neither a reviewer nor a job.
- **Defect 11** is a **fatal zsh glob in `review_round_sweep`**, found the same
  way: `for entry in "$parent"/*` and `for entry in "$parent"/.building-*` each
  abort the whole function when their pattern matches nothing, because in zsh an
  unmatched glob is a FATAL error — and zsh is the default shell on macOS. The
  second pattern is unmatched in the **normal** case, so under zsh the sweep
  reported published rounds and then **died**, reclaiming no abandoned builder
  and returning non-zero to its caller. The repo had already written this exact
  rule down for itself (`review_subagent_active_list` uses `find`, with a comment
  naming the hazard) and the sweep violated it twice. **1112 green bats rows
  could not see it, because bats runs under bash.**
- **Defect 9** was found by **this spec's own review round**, and is the sharpest
  argument in the list: spec 0054 added per-verdict `mode`/`model`/`vendor`
  reporting (**AC23**; AC23a is the separate `single_vendor_approval` flag), the round report emits them correctly — and the
  `cross-reviewer` **silently omitted the entire `## Reviewers` table** from the
  `review.md` it synthesized, on the first real use of those fields. The round
  report is ephemeral; `review.md` is the durable artifact a reader has weeks
  later. Nothing asserts the table exists, so AC23 reaches a human reader
  only by the synthesizer's goodwill.

Their provenance is not uniform, and the split is worth stating precisely
because it says which check each one argues for. **Eight came from the live
smoke and the audit of spec 0054's close work that it prompted** — an audit
whose steps included running `claude plugin validate` for the first time in
this repo's history, which is how defect 6 arrived; it is counted here with
the audit, not with the smoke. **One was
found by this spec's own cross-model review** — the `## Reviewers` table
omission above — which is the process working as designed and is recorded here
because the alternative reading, that the spec was right first time, would be
false. **And TWO were found by neither — by doing the work.** The unimplemented
quarantine (defect 10) became visible only while implementing AC3a, when a
production writer was needed for a field this spec had just added and no
production writer existed. The fatal zsh glob (defect 11) became visible only
when AC3a's new diagnostic was run under zsh by hand, which nothing in the
suite does for that function. That route is the one with **no check behind it
at all** — both were found by doing the work, which is not a process anything
can be expected to run twice, and it is why AC10's shell-parity requirement is
written to cover the helpers this spec *touches* rather than only the ones it
adds.

Two consequences make this urgent rather than tidy. **The live smoke is red
right now**, so the next engineer to run it sees two failures that have nothing
to do with the product and will reasonably conclude the `codex-plugin` mode is
broken. And **`/speccraft:spec:new` would today allocate `0047`**, colliding
with the archived `0047-done-means-contract` — this spec had to compute its own
id by hand to avoid it.

## What

Fix eleven defects. Nine are small; two are not. The id allocator needs a
helper, because the current "allocator" is an instruction in markdown telling a
model to run `ls specs/`, and an instruction cannot be regression-tested. And
the unimplemented Codex quarantine needs a new production helper plus wiring
through the round lifecycle, because the missing call sits in a dispatch path
that is not given the round dir at all. The eleventh — the fatal zsh glob in
`review_round_sweep` — is a two-line change to a function this spec already
modifies, and it is in scope because AC10 requires every helper this spec
touches to run under **both** shells; shipping a sweep that dies on macOS from
a spec about macOS-class defects would be the joke telling itself.

1. **The live smoke's cwd.** `live_launch` in `tests/hooks/live-codex-smoke.bats`
   passes `$TEST_DIR` — a `mktemp` dir under `/tmp` — as the companion's
   `--cwd`. The Codex companion keys its job store by **git workspace root**
   (`state/<basename>-<hash>/jobs/`): every path inside a repo resolves to that
   repo's root, while a non-repo directory resolves to itself. So the job landed
   in `state/tmp.XXXX-*/` while `review_codex_job_status` and
   `review_codex_job_cancel` — which take no cwd and inherit bats' cwd, the
   repo — queried `state/speccraft-*/`. `status` never saw the job (300 s poll →
   124) and `cancel` could not confirm (`codex-cancel-unconfirmed`). The test
   was wrong on its own terms too: a reviewer running in an empty temp dir could
   never read the reference files it is required to attest.
2. **The dispatch-cwd trap.** `_review_codex_dispatch` accepts `<cwd>`, threads
   it into `review_codex_task_argv` only, and then calls
   `_review_codex_poll` / `review_codex_job_result` / `review_codex_job_cancel`
   without it and never `cd`s. Any caller passing a cwd whose workspace root
   differs from the process's gets a guaranteed timeout and an unconfirmed
   cancel — and, once defect 10 is fixed, a quarantined round; today not even
   that. No shipped caller trips it — all three dispatch
   sites pass three arguments, so the cwd defaults to `speccraft-state find-root`
   and both sides agree — but defect 1 is proof the trap can be stepped on.
3. **A comment contradicted eight lines later.**
   `tests/hooks/spec-review-payload.bats:1519` still claims "an unrelated
   spec:close cannot red this and neither can a new archive entry", directly
   above the spec-0054 amendment explaining that archiving 0054 did exactly
   that.
4. **The corpus arm's ambient-environment fragility.** Same test: the branch
   predicate compares `$tiered` against the compiled
   `REVIEW_MAX_ARGV_BYTES_DEFAULT`, then asserts on `review_budget_check`, which
   uses the **effective** limit. An exported `REVIEW_MAX_ARGV_BYTES` reds it
   spuriously. Spec 0051's T6 was this same class (an ambient `PATH`), and its
   lesson is already a convention.
5. **A false reproducibility claim.** `specs/domains/spec-lifecycle.md` states
   that `git diff HEAD` is "exactly reproducible from the recorded `HEAD`". It
   is not: that form reads the **working tree**, so two trees at one HEAD with
   different unstaged edits yield different diffs. Only the frozen artifact
   preserves the reviewed bytes. The claim is true for the
   `--base` / `<ref>...HEAD` form alone.
6. **Unquoted `${CLAUDE_PLUGIN_ROOT}` in every hook.** All five commands in
   `hooks/hooks.json` are bare `"${CLAUDE_PLUGIN_ROOT}/hooks/<name>.sh"`, which
   word-splits when the expanded path contains a space. The plugin installs
   under `$HOME`, so a macOS home directory such as `/Users/Daniel Stolf/`
   breaks **every hook in the plugin**. Found by `claude plugin validate`, which
   this repo has never run; it flags all five entries.
7. **Archive-blind spec id allocation.** `commands/spec/new.md` step 4 says to
   run `ls specs/` and take the highest prefix + 1. Closed specs are moved to
   `specs/.archive/` by consolidation (spec 0025), so that scan sees a maximum
   of `0046` while `0047`–`0054` sit archived. The next `/speccraft:spec:new`
   would allocate a **colliding** id. There is no allocation helper at all today.
8. **A test name that no longer describes its assertion.** The corpus arm at
   `spec-review-payload.bats:1504` is still named "composes under the argv
   limit" while its body now asserts the **payload** bound. At 0054's close this
   could not be fixed because T71's gate pinned all 120 names byte-identical;
   that gate was a one-time `done:` predicate in 0054's `tasks.md`, which is now
   archived and no longer runs, so the rename is finally free. The sibling
   static-corpus row at line 1488 still legitimately asserts the argv bound and
   must keep its name.
9. **`review.md` can lose the `## Reviewers` table silently.** The
   `cross-reviewer` template requires a per-reviewer table carrying
   `Mode | Model | Vendor` — spec 0054's **AC23** — and on this spec's own
   review round the agent omitted the whole section. The round report had the
   fields and was correct; the durable artifact simply did not carry them.
   Nothing in the suite asserts `review.md`'s structure, so this stays invisible
   until a reader opens a `review.md` and wonders which model answered.
10. **An unconfirmed Codex cancel never quarantines anything.**
    `skills/aux-agents/SKILL.md:82-84` states as fact that a cancel that cannot
    be confirmed "records `failed codex-cancel-unconfirmed <job-id>` and
    quarantines the round directory, because a job that may still be running
    needs its paths kept". Only the first half exists:
    `review_codex_job_cancel` (`review-codex.lib.sh:867`) prints the line and
    returns 1, and nothing quarantines. The subagent path has exactly the
    counterpart that is missing here — `review_subagent_stop_failed`
    (`review-round.lib.sh:1016`) records the outcome **and** calls
    `review_round_quarantine "$dir" "$id" subagent-stop-failed subagent` — and
    `grep -rn 'review_round_quarantine "' commands/` returns that one hit and no
    other. `review_round_quarantine … codex-plugin` is invoked from **22 test
    call sites** (7 in `spec-review-codex.bats`, 15 in
    `spec-review-round-dir.bats`) and **zero** production ones, while
    `REVIEW_QUARANTINE_OUTCOMES` (`review-round.lib.sh:448`) lists
    `codex-cancel-unconfirmed` and `skills/review-round/SKILL.md:471-477`
    documents how to resolve such a quarantine. The whole arm is built, tested
    and documented for resolution, and nothing ever creates one. The
    consequence: an unconfirmed-cancel round dir is not quarantined, so
    `review_round_sweep` sees an ordinary lease-expired dir and reclaims it —
    deleting the payload and the output path of a Codex turn that, by the
    token's own definition, may still be running and writing. It is the one case
    where the sweep's "a quarantine outranks the lease" rule can never engage.
    **And the sweep is only the slow half of the cost.** The round deletes the
    dir itself, sooner: `review_round_cleanup`'s liveness gate
    `review_round_all_terminal` loops exclusively over
    `review_subagent_active_list` — `find … -name '*.subagent'`
    (`review-round.lib.sh:1036-1048`) — and a Codex job leaves no such stamp,
    so the list is empty and the function returns 0 under its own rule that "a
    round with NO launch records is terminal". The runbook's end-of-round
    `review_round_cleanup "$ROUND_DIR"` (`skills/review-round/SKILL.md:449`)
    therefore `rm -rf`s the dir **in the same session**, not at lease expiry.
    So the missing quarantine does not merely forfeit a later protection; it
    forfeits the only thing standing between a live Codex turn and an immediate
    delete. (Found by review round 3 on revision 1, which is also why AC3b
    names a skipped cleanup as the failed-write consequent.)
    This is also why the fix belongs here rather than in a later spec: AC3a adds
    a `cwd ` field to a record that **production never writes**, so AC3a is
    test-only until the producer exists.

**Two scope notes on the job-store cwd, from the review round.** Item 2's fix
must cover the *whole* job lifecycle, not just dispatch:
`review_round_quarantine_resolve` probes the per-block companion `root` it
recorded, but records **no job-store cwd** and calls
`review_codex_job_status` without one — so quarantine recovery queries the
ambient cwd's store and can retain a block forever. Existing quarantine blocks
carry no such field, so the fix needs a defined behaviour for them rather than a
format change that strands them. Separately,
`review_codex_job_cancel` returns success on **any** terminal status
(`completed | failed | cancelled`), so "confirmed cancellation" is weaker than
its name: a job that finished on its own a moment earlier reports as a confirmed
cancel. For the round's actual question — "is this reviewer still running?" —
terminal is the correct predicate, so the **product behaviour stands**; what must
change is the live smoke's **pass condition**, which must require that the job
was observed active *before* the cancel and `cancelled` *after*.

## Acceptance criteria

1. **`live_launch` launches at the workspace root.** It derives its cwd from
   `speccraft-state find-root` (or the plugin dir), not from `$TEST_DIR`, and a
   row asserts the launch argv's `--cwd` value equals that root. This row runs
   in CI with a stub `node`, ungated, so the fix is pinned on a host with no
   Codex plugin. **Negative:** reverting the cwd to a `/tmp` path fails the row.
2. **The gated live smoke passes on a credentialed host, and its cancellation
   row proves a cancellation rather than a coincidence.** With
   `SPECCRAFT_LIVE_CODEX_SMOKE=1`, both `AC26` and `AC26a` rows pass. The
   cancellation row's **pass condition** requires two observations, not one: the
   job reported a non-terminal status (`queued` or `running`) **before** the
   cancel, and `cancelled` specifically — not merely "some terminal status" —
   **after** it. This is required because `review_codex_job_cancel` succeeds on
   any terminal status, so a job that completed on its own a moment earlier
   would otherwise be recorded as a confirmed cancel. Not a CI criterion: it is
   verified by one manual run and recorded, as spec 0054's AC26 was.
3. **One cwd owns a job for its whole lifecycle, including quarantine
   recovery.** A stub `node` records argv per subcommand; a row asserts `task`,
   `status`, `result` and `cancel` all carry the **same** `--cwd`, equal to the
   cwd the dispatcher was given. **Negative:** dropping `--cwd` from any one of
   the three post-launch helpers fails the row — checked per helper, so fixing
   two of three cannot pass. A second row asserts a dispatch given an explicit
   cwd *outside* the repo still resolves its own job, which is exactly the
   scenario defect 1 hit.
3a. **Quarantine blocks record their job-store cwd, and recovery uses it.**
    `review_round_quarantine` takes the cwd as a **sixth positional** and writes
    a `cwd ` line beside the existing `root ` line, and
    `review_round_quarantine_resolve` probes with that recorded cwd rather than
    the ambient one. A row proves recovery works when invoked from an
    **unrelated** cwd: the block is retained while its job is active and
    removed once that same job is terminal.
    **The cwd is recorded CANONICALIZED**, exactly as the root already is
    (`review-round.lib.sh:490`). The dispatcher accepts an explicit cwd, and a
    *relative* one recorded verbatim would be re-resolved against whatever
    directory the later sweep happens to run in — sending the probe to a
    different job store and, by AC3a's own rule, answering `No job found` for a
    live job. No shipped caller trips this today (all three pass three
    arguments, so the cwd defaults to the absolute `find-root`), which makes it
    the same latent-contract shape as defect 2 and the same reason to close it
    now. **Row:** record a quarantine with a relative cwd and resolve it from an
    unrelated directory.
    **The writer REFUSES a `codex-plugin` block with no cwd**, mirroring its
    existing refusal when the companion root is missing
    (`review-round.lib.sh:486-489`). This is the arm that makes the legacy rule
    below safe: without it, AC3b's production writer could emit cwd-less blocks
    that the resolver then retains **forever**, so every unconfirmed-cancel
    round dir would accumulate without bound — and because retention is the
    *safe* direction, nothing would ever report it. With the refusal, only
    genuinely pre-existing records can be legacy. **Negative:** a
    `codex-plugin` quarantine call with five arguments fails by name.
    **The record is validated BEFORE it is published.** Today the writer
    assembles into a same-dir temp and publishes with `mv -f` while checking
    nothing: the `{ … } > "$tmp"` group's exit status is only its **last**
    command's, there is no test between the group and the rename, and the
    function returns the rename's status. So a failed `cat` of the existing
    record, or a short write on a full filesystem, still reaches `mv -f`,
    publishes a **truncated** record, and returns **0** — telling the caller
    the paths are protected. The file's own comment at `:510-512` names this
    hazard exactly ("a half-written quarantine record would be read as 'not
    quarantined' and the dir reclaimed under a live reviewer"); only the guard
    was missing. Required: the group's status is checked, the temp is asserted
    to carry the `id ` line and to end with its expected final line, and only
    then is it renamed; on any failure the temp is removed and the existing
    `quarantine` file is left **byte-identical**.
    **And the CARRY-OVER is guarded EXPLICITLY, not by an ambient shell
    option.** The three checks above all interrogate the block being *added*
    and say nothing about the blocks being *preserved*. For a group whose
    carry-over `cat` fails while its `printf`s succeed, the group's exit status
    is **0** (it is the last command's), the temp carries exactly one `id `
    line, and the temp ends with the expected final line — three passes over a
    record whose earlier blocks are gone, which is the round-8 defect the
    append behaviour exists to prevent (`review-round.lib.sh:514-520`).
    **Corrected from revision 1's claim, by running it:** that loss does *not*
    happen in the shipped writer, because `review.lib.sh:29` sets
    `set -euo pipefail` and errexit aborts the function between the group and
    the rename — verified in **both** bash and zsh, record preserved, non-zero
    return. Revision 1 asserted the data loss was reachable on the strength of
    the construct alone, tested outside the lib; that was wrong and is recorded
    here rather than quietly dropped.
    **The requirement therefore changes shape, and does not go away.** The
    protection is **incidental**: nothing states it, nothing tests it, errexit
    is an ambient option any caller can disable, and bats' own `run` disables
    it outright. Measured with `set -e` removed and nothing else changed: the
    write returns **0**, the record holds **one** block, and the prior
    reviewer's handle is **gone** — so the guarantee is one `set +e` away from
    the round-8 defect, in a file whose sibling already carries a comment about
    deliberately working around `set -e` (`review-codex.lib.sh:102`). So the
    copy's **own** status is checked, separately from the group's, and
    correctness stops depending on how the caller's shell is configured. The
    arithmetic is pinned alongside it: the published record's block count
    equals the prior count + 1, read with `review_round_quarantine_count`.
    **And a failed write leaves no orphan temp** — today it leaves a stale
    `.quarantine.tmp.<pid>`, reproduced in both shells, which is precisely the
    "half-written record" shape the writer's own comment at `:510-512` warns an
    operator against misreading.
    **Rows:** a *run* premise establishing the loss is real with errexit off
    (without it the explicit check reads as belt-and-braces); the same
    injection with errexit off asserting the prior record is byte-identical
    (`cmp -s`) and the return non-zero — which is what makes AC3b's
    `codex-quarantine-failed` branch reachable at all; no surviving temp; and
    the count floor. The injection targets the **carry-over read specifically**,
    not "somewhere before the rename", because a generic pre-rename fault is
    what the original three checks already survive and so could not tell a
    fixed writer from a broken one.
    **Legacy blocks:** a block with no `cwd ` line is **retained with a named
    diagnostic**, never probed against a guessed cwd and never silently
    dropped — a wrong guess would delete a live reviewer's output path, which
    fails silently and then reports `subagent-no-output` as the reviewer's
    fault. A row covers the legacy shape explicitly, and because of the refusal
    above its fixture must be **hand-written**, not produced by the writer.
    **The diagnostic must reach the operator through the SWEEP, not only the
    resolver.** `review_round_sweep` discards resolver output and prints a
    generic retention message, so a direct resolver test can pass while an
    operator running the sweep cannot tell why a block survived or how to release
    it safely — which is precisely how spec 0054's round 9 defect hid, the
    sweep's `|| true` swallowing a refusal. So a row exercises the **sweep** over
    a **mixed** quarantine file holding one legacy Codex block (no `cwd `) and
    one new-format block, and asserts three things: the sweep surfaces the
    missing-cwd diagnostic naming the block, the legacy block is retained, and
    **only** the new-format block is cleared once its job is terminal.
    **Negative:** restoring the output suppression fails the row.
3b. **An unconfirmed Codex cancel quarantines the round dir in production, by
    one helper that cannot record the outcome without quarantining.** A new
    `review_codex_cancel_unconfirmed <round-dir> <job-id> <companion-root>
    <cwd>` in `commands/spec/review-codex.lib.sh` is the symmetric counterpart
    of `review_subagent_stop_failed`: it calls
    `review_round_quarantine "$dir" "$job_id" codex-cancel-unconfirmed
    codex-plugin "$root" "$cwd"` — **all six positionals**, the last being the
    launch cwd per AC3a, which is what makes that field production-written
    rather than test-only — and only then prints
    `failed codex-cancel-unconfirmed <job-id>` and returns non-zero.
    **A failed quarantine write is its own named outcome, not a degraded
    success.** Stating only the prohibition is what AC9a got wrong and AC9b had
    to fix, so the consequent is specified here: on a non-zero return from
    `review_round_quarantine` the helper emits a diagnostic naming the round
    dir and the job id on **stderr**, prints
    `failed codex-quarantine-failed <job-id>` on stdout — a NEW token added to
    `REVIEW_FAILURE_REASONS`, which the quorum layer already treats as
    non-counting — and returns non-zero. It must NOT fall through to the
    `codex-cancel-unconfirmed` line: the two are different operator
    situations, and only the second one means "the paths are being kept for
    you".
    **What a failed write does NOT buy, stated rather than papered over.** When
    the quarantine write fails the round dir is **not** protected, and this spec
    deliberately does not promise otherwise. Retention is decided solely by
    `review_round_quarantined`, which is exactly `[ -f "$dir/quarantine" ]`
    (`review-round.lib.sh:534-537`), and the sweep's retention branch (`:371`)
    calls it; no outcome token, return code or report is consulted by the sweep
    at all. A sentinel file written alongside the record is **not** a fix and
    was considered and rejected: whatever made the quarantine write fail — an
    unwritable dir, a full filesystem — will defeat the sentinel too, so it
    would buy a guarantee on paper and none in the cases that produce it. This
    is the same species of honest limit AC3a already states for a `subagent`
    quarantine, where no shell-reachable API can report whether the reviewer is
    alive: the operator is told, by name, what could not be guaranteed.
    **But the round must not delete the dir ITSELF — and today it does.** The
    weaker guarantee above is still weaker than it sounds, because the fast
    danger is not the sweep. `review_round_cleanup`'s only two liveness gates
    are `review_round_quarantined` (no file, so no refusal) and
    `review_round_all_terminal`, and the second loops **exclusively** over
    `review_subagent_active_list`, which is `find … -name '*.subagent'`
    (`:1036-1048`). A Codex job writes no such stamp, so that list is empty and
    the function returns 0 by its own documented rule that "a round with NO
    launch records is terminal". The runbook's end-of-round
    `review_round_cleanup "$ROUND_DIR"` (`skills/review-round/SKILL.md:449`)
    then `rm -rf`s the dir **in the same session**, under a job that by the
    token's own definition may still be running. So "not protected against a
    later lease-expired sweep" understates the exposure twice: it is true of
    defect 10 as it stands today, and of any failed quarantine write after this
    spec, that the dir goes at **round end** rather than at lease expiry.
    **So the consequent is named, and it is a step NOT taken.** Stating only
    the prohibition — "does not continue to finalize as though the cancel had
    been handled" — is the AC9a mistake a third time, and leaves a planner to
    invent the predicate. On `codex-quarantine-failed` the runbook **skips
    `review_round_cleanup` for that round dir**, leaving it to lease
    reclamation; verdict synthesis and the quorum computation still run, with
    that agent non-counting as `REVIEW_FAILURE_REASONS` already provides. This
    is guaranteeable where G1's survival assertion was not, and for a precise
    reason: it requires **no second write** to the location whose write just
    failed — only that an existing `rm -rf` not be reached.
    **Row (fault injection), driving the shipped round caller:** force
    `review_round_quarantine` to fail and assert the
    `failed codex-quarantine-failed <job-id>` token on stdout, the stderr
    diagnostic naming both the round dir and the job id, a non-zero return,
    and — exercising the runbook's own end-of-round sequence rather than the
    helper alone — that the payload and `$agent.out` are **still present after
    the round ends**. The last of those is the part the helper's exit status
    cannot establish on its own: `commands/spec/review.md:155` redirects
    dispatch stdout into `$ROUND_DIR/$agent.out` while `$OUTCOMES` is appended
    at `:88`, `:112`, `:118`, `:131`, `:137`, `:152` and `:193`, so nothing in
    the shipped driver handles this outcome at the dispatch site today. It must
    NOT assert the dir survives a later lease-expired sweep; that assertion was
    in this AC at revision 1 and was wrong, which is why its absence is called
    out here rather than left as an omission a later reader would try to fix.
    **It is the SOLE producer of the cancel-unconfirmed line.** The `printf` in
    `review_codex_job_cancel` (`review-codex.lib.sh:867`) is removed, leaving it
    a pure predicate, and a row asserts exactly **one** production emitter
    across `commands/`. The row counts **executable emitters** — `printf`/`echo`
    lines — and not occurrences of the string: the literal already appears
    **twice** today, at the `printf` (`:867`) and in a comment (`:843`), so an
    occurrence count can never equal one, and worse, a count of one would be
    **satisfied by the comment alone with no `printf` anywhere**. That is this
    spec's own inert-assertion class reappearing inside a row written to prevent
    it. **Negative:** a second `printf` of the token added anywhere under
    `commands/` fails the row, while rewording the comment does not.
    **The emitter count's known hole, and what covers it.** An emitter that
    builds the token from a variable — `printf 'failed %s %s' "$reason"` —
    escapes a count of `printf` lines carrying the literal. That is accepted
    rather than chased, because the end-to-end row below exercises the real
    dispatch path and would see a second outcome line however it was spelled;
    the static count is the cheap guard and the behavioural row is the real
    one. Said explicitly so a later reader does not mistake the hole for an
    oversight and "strengthen" the grep into something that matches comments.
    The existing rows that assert the line from `review_codex_job_cancel` move
    to the new helper; the 22 test call sites of
    `review_round_quarantine … codex-plugin` stay as unit coverage of the
    writer, and all of them gain the sixth argument.
    **The dispatch path calls it, and the round dir is DERIVED, not threaded.**
    `$cwd` already reaches `_review_codex_dispatch`, but the round dir does not
    reach it at all — and it must not arrive as a new positional.
    `review_dispatch_agent` is
    `<agents.toml> <agent> <artifact> [cwd] [timeout-s]`
    (`review.lib.sh:2130-2143`) with **two optional trailing positionals**, and
    all three shipped call sites pass **three** arguments. Inserting the round
    dir at position 4 silently changes what every existing call means;
    appending it at 6 forces those sites to spell out `cwd` and `timeout-s`
    just to reach it, and leaves a sixth optional positional a caller can omit
    with no error — which is **defect 2's shape exactly**, reintroduced by the
    fix for defect 10.
    So the round dir is derived as `dirname "$art"`, and the derivation is
    **validated, not assumed**: the dispatcher asserts the result is a live
    round dir and refuses **by name** otherwise. This is sound because the
    artifact path is
    already a round-dir contract at every shipped site —
    `commands/spec/review.md:155` passes `$ART`, built at `:122` as
    `$ROUND_DIR/$agent.payload` from the dir created at `:85`, and both runbook
    forms at `skills/review-round/SKILL.md:137` and `:149` pass
    `"$ROUND_DIR/$agent.payload"` literally. (`commands/arch` and `commands/pm`
    hold no direct `review_dispatch_agent` call.) No call site changes at all,
    so no call site can get it wrong, and the runbook cannot drift from the
    command body the way the two drifted apart in spec 0054 (`review-code`
    looped agents with no notion of mode at all).
    **"A live round dir" is a POSITIVE liveness predicate, and it is not "not
    quarantined".** Revision 1 said "inside `review_round_parent` and not
    itself quarantined"; review found that wrong in **both** directions, so
    both halves are stated here.
    *It was too loose.* "Inside" admits a **nested** directory, and
    `review_round_sweep` iterates `for entry in "$parent"/*` (`:360`) —
    **direct children only**. A quarantine written one level down protects
    nothing at all, because the sweep never visits it; the dispatch would pass
    validation and then buy the operator a guarantee that cannot engage. It
    also admitted a dir whose lease had already expired, which a concurrent
    sweep can reclaim before the cancel path writes anything.
    *The unquarantined clause was too tight, and contradicted this repo's own
    decision.* `review_round_quarantine` APPENDS blocks deliberately, because
    "one round can have two reviewers whose stop never confirmed" (`:514-520`,
    round 8). Refusing a dir that already holds a block would mean that once
    *any* reviewer quarantines it — including a `subagent-stop-failed` written
    for an unrelated agent — every later `codex-plugin` dispatch in that round
    fails by name. That loses a reviewer to another agent's failure, silently
    (at the round layer it reads as one more unavailable agent), and makes the
    two-block case the writer exists to serve **unreachable in production**,
    which would leave its 22 unit call sites exercising a state nothing can
    produce — defect 10's own shape, reintroduced.
    So the predicate is: a **direct child** of the canonical
    `review_round_parent`, **not a symlink**, and **holding an unexpired
    lease**. Whether it is quarantined is not consulted. **Row:** a round dir
    already carrying a `subagent-stop-failed` block still accepts a
    `codex-plugin` dispatch, and an unconfirmed cancel there **appends**, so
    `review_round_quarantine_count` reads **2**. **Negatives:** a nested
    directory under the round parent is refused by name, and so is a direct
    child whose lease has expired.
    **The check is SCOPED to the `codex-plugin` branch and runs BEFORE the
    launch.** Both halves are load-bearing. *Scope:* it sits inside the
    `codex-plugin` arm of `review_dispatch_agent`'s mode `case`, never ahead of
    it — a `cli` or `acp` dispatch legitimately carries a `mktemp` artifact
    that is in no round dir, and a check placed before the `case` would refuse
    most of the existing dispatch rows. That is this repo's recorded
    "scope a new mode's validation behind that mode" rule, which spec 0054
    already shipped wrong once. *Timing:* it runs before
    `review_codex_task_argv` launches `task`, because a refusal that fires on
    the cancel path arrives after a real Codex job is already running — leaving
    nothing to quarantine, which is the exact situation the check exists to
    prevent.
    **Negative:** a `codex-plugin` dispatch whose artifact is *not* inside a
    round dir fails by name, with no job launched, rather than silently skipping
    the quarantine. **Paired positive, so the negative cannot be vacuous:** the
    same shipped invocation with a valid round artifact dispatches normally — a
    dispatcher that refused *every* artifact would otherwise satisfy the
    negative. A `cli` row with a `mktemp` artifact is the third case, and it
    must still pass. As in AC8b(ii), all three pins **run the shipped
    invocation** rather than grepping for the helper's name.
    AC3's external-cwd dispatch row predates this precondition, so its fixture
    gains a valid round artifact.
    **Row proving the consequence, end to end:** a dispatch whose job outlives
    its budget and whose cancel cannot be confirmed leaves the round dir
    quarantined, and a subsequent `review_round_sweep` — with the lease expired
    — **reports and retains** that dir instead of reclaiming it; the payload and
    the agent output path are still present afterwards. **And exactly one
    outcome line is recorded for that agent**, which is also what covers the
    emitter count's variable-built hole described above: the retention
    assertions by themselves would pass with a second emitter present, so
    without the count this row would not in fact cover what that paragraph
    says it covers.
    **Negative, demonstrated by running it:** reverting the helper to a bare
    `printf` of the outcome lets the same sweep reclaim the dir and delete the
    payload.
    **The false sentence becomes true rather than being deleted.**
    `skills/aux-agents/SKILL.md:82-84` states the right guarantee; it was merely
    unimplemented, so the prose stands unchanged in substance. A doc-assertion
    row is warranted here on AC6's precedent, and it pins the claim to its
    producer: the row asserts the quarantine clause is still present **and**
    that a production call to `review_codex_cancel_unconfirmed` exists on the
    `codex-plugin` dispatch path, so removing the call reds the doc row too and
    the documentation cannot drift back into being aspirational.
    **That second half is a name grep, which AC8b(ii) rejects as a pin — and it
    is admitted as one here on purpose.** It is not load-bearing on its own: the
    end-to-end sweep row above is what establishes the behaviour by running it.
    The grep's only job is to couple the *prose* to the *call*, so that
    deleting the call cannot leave a true-looking sentence behind. Stated so
    the exception is visible rather than looking like the weak form this spec
    refuses elsewhere.
    **Negative:** deleting the production call fails that row.
4. **No comment in `spec-review-payload.bats` claims an archive entry cannot red
   the corpus arm.** A grep-level row asserts the superseded sentence is absent,
   and that the surviving comment states what actually bounds the arm.
   **Negative:** restoring the superseded sentence fails the row — an absence
   assertion that has never been seen to fail is indistinguishable from a typo
   in its own pattern.
5. **The corpus arm's disposition is pinned at both override values, named
   explicitly.** "Same verdict" was ambiguous and is now spelled out: with the
   effective argv limit set **below** the live tiered size the predicate must
   yield `refuse:argv-limit` on argv and `ok` on stdin; with it set **above**
   that size it must yield `ok` on both. The row asserts each disposition by
   name, and the branch reads `review_effective_limit argv` rather than the
   compiled default. The fixture also controls the effective **payload** limit,
   because payload refusal takes precedence and would otherwise mask the argv
   disposition being tested. **Negative:** the pre-fix form, which compares
   against the compiled default, fails under an exported override —
   demonstrated by running it, not asserted in prose.
6. **`specs/domains/spec-lifecycle.md` no longer claims `git diff HEAD` is
   reproducible from `HEAD`.** The corrected bullet says three things: the
   **frozen artifact** is the reproducible record; a ref-based claim holds only
   for `<ref>...HEAD` **with both endpoints pinned to commits**, since a movable
   ref can change the merge base; and the artifact's **lifetime** is the round,
   because round cleanup removes it. A row asserts the false phrasing is absent.
   **Negative:** restoring the old phrasing fails the row.
7. **Every hook command is space-safe.** All five entries in `hooks/hooks.json`
   either quote the placeholder or use the exec form, and
   `claude plugin validate` reports **no** unquoted-placeholder warning. A row
   asserts the absence of a bare unquoted `${CLAUDE_PLUGIN_ROOT}` in a shell
   `command` field. **Negative:** re-introducing one in any single entry fails
   the row — the check is per entry, not "the file mentions a quote somewhere".
   A second row proves the hooks still execute from a path **containing a
   space**, which is the actual failure being prevented and the only thing a
   quoting grep cannot establish.
8. **Spec id allocation is archive-aware, honours reservations, and is a
   helper.** A new `spec_new_next_id <repo-root>` in `commands/spec/new.lib.sh`
   scans `specs/` **and** `specs/.archive/`, and also every spec's
   `reserves-specs:` frontmatter, returning the lowest four-digit id that is
   greater than the highest existing id **and not reserved**. The reservation
   rule is not optional decoration: `.speccraft/conventions.md:1197` defines
   `reserves-specs` and `:1212` states ids are never reused, and the mechanism is
   live — `0005` reserves `0006` (still unused) and `0031` reserved `0032`.
   It returns `0056` for this repo's current tree, `0001` for an empty fixture,
   `max+1` for a fixture whose ids exist **only** under `.archive/`, and skips a
   reserved id in a fixture where the reservation sits at `max+1`.
   **Negatives, each demonstrated by running it:** an allocator that scans only
   `specs/` returns a colliding id on the archived fixture; one that ignores
   `reserves-specs` returns the reserved id.
8a. **No two specs share an id, and that keeps being true.** A standing row
    collects every `NNNN` prefix across `specs/` and `specs/.archive/` and fails
    if any id appears more than once, naming the duplicates. This is deliberately
    separate from AC8: the allocator fix prevents future collisions, while this
    row addresses the damage the archive-blind allocator could already have done
    and then keeps watching. The current tree is clean — 53 ids, no duplicates,
    gaps at `0006` (a live reservation) and `0053` — so this row starts green and
    must be proven to bite. **Negative:** a fixture containing the same id in
    both `specs/` and `specs/.archive/` fails the row, proving it detects the
    exact shape the old allocator would have produced rather than only a
    duplicate within one directory.
8b. **The shipped command actually calls the helper, and the call is reachable.**
    Two separate problems, because a grep for the helper's name fixes neither.
    **(i) Ordering.** `commands/spec/new.md` currently sources
    `commands/spec/new.lib.sh` in **step 5** while allocating in **step 4**, so a
    `spec_new_next_id` call written into step 4 as-is would invoke an
    **unsourced function**. The bootstrap therefore moves ahead of allocation —
    one `source` before both — rather than the helper call being dropped into the
    existing step 4.
    **(ii) The pin executes the real thing.** A row asserting step 4 "mentions"
    the helper passes for a call that uses the wrong root, runs before the
    source, or discards the returned id. So the row **extracts the shipped step-4
    invocation and runs it against the real helper** on a fixture that has both
    archived ids and a `reserves-specs` reservation, then asserts the scaffold
    was created at the **returned** id. **Negatives, each run:** a call given the
    wrong repo root, and one whose return value is discarded, both fail — and the
    bare `ls specs/` allocation instruction is asserted absent, with restoring it
    failing the row.
9. **The corpus test name matches its assertion.** The row at line 1504 is
   renamed to say it composes under the **payload** limit; the static-corpus row
   keeps its argv wording. A row asserts no `@test` name in that file claims an
   argv bound while its body asserts `REVIEW_MAX_PAYLOAD_BYTES_DEFAULT`.
   **Negative:** restoring the old name fails the row.
9a. **The PRODUCTION path guarantees `review.md`'s `## Reviewers` table — a test
    over a fixture is not enough.** The per-reviewer `Mode | Model | Vendor`
    table is **AC23** of spec 0054 (`single_vendor_approval` is AC23a, a
    different thing — the distinction matters because only the latter is gated on
    quorum). The `cross-reviewer` template **already required** the table when
    the agent omitted it on this spec's own round 1, and it omitted it again
    nowhere else but the one place that counts. So a row asserting the table over
    a sample file would pass while a complete live round still persists an
    incomplete artifact — testing the thing that was never broken.
    The fix is therefore in the **write path**: `review.md` is either rendered
    from the round report's own fields, or **validated against it before being
    persisted**, with a named failure when the table is missing or malformed.
    The existing complete-round write gate and the quorum rules are preserved
    exactly — an inert round must still leave an existing `review.md`
    byte-unchanged, so validation must not become a new way to write one.
    **Rows:** the production path is exercised with a synthesis that omits the
    section entirely, one that has the heading but no `Vendor` column, and one
    that is well-formed; the first two must not persist a `review.md` that
    claims to describe reviewers it does not name. **Negative:** removing the
    validation lets the omitted-section case through, demonstrated by running it.
9b. **A rejected synthesis must stop the whole publish sequence, not just the
    write.** This is the part AC9a alone gets wrong, and it is the same class of
    defect spec 0052 already fixed once: the runbook writes `review.md`
    **before** `review_finalize_round`, and finalize then promotes
    `review-snapshot.md`, stamps the fingerprint, and — on a met quorum —
    promotes `status` to `reviewed`. So a validation that merely refuses to write
    the candidate, without halting what follows, leaves a **complete,
    quorum-met** round able to advance the snapshot, stamp a fingerprint against
    the **prior** `review.md`, or mark the spec `reviewed` with no valid artifact
    for the round at all.
    Required behaviour: the synthesis is **staged**, then validated or rendered,
    and only then published. On failure the previous `review.md` **and**
    `review-snapshot.md` are left **byte-identical**, no fingerprint is stamped,
    and `status` is not promoted — while the **quorum calculation itself is
    unchanged**, because a malformed artifact is a publishing fault and must not
    retroactively turn an approving round into a non-approving one.
    **Row:** start from an existing `review.md` and `review-snapshot.md`, feed a
    complete round that **meets** approval quorum together with a malformed
    synthesis, and assert all four: both files byte-unchanged (`cmp -s`), no
    fingerprint stamped, `status` still unpromoted, and the recorded quorum
    result identical to the same round with a well-formed synthesis.
    **Negative:** restoring the publish-then-finalize order lets the snapshot
    advance, demonstrated by running it rather than asserted.
    **`review-code` is out of AC9a/AC9b's reach, and the spec says so rather
    than leaving it inferred.** Its runbook column records "Verdict written to:
    nothing durable", so it has no `review.md` to stage, no snapshot to promote
    and no status to advance — there is nothing for the staging gate to
    protect. Stating it matters because AC9a/AC9b otherwise read as applying to
    "all four review commands", which is how `review-code` came to be the one
    command 0054 had to retrofit.
10. **Regression floor, including shell parity.** The whole bats suite and the
    Go suite green on Linux and macOS with `go test -C tools -count=1 ./...`;
    `tasks-verify --run` clean; drift scan clean; `bin/` not committed. The 0052
    floor's assertions are intact — a row count plus the names, now **119
    identical plus one deliberately renamed** by AC9, stated that way so the
    rename cannot be confused with an accidental edit.
    **Parity covers every helper this spec TOUCHES, not only the ones it
    adds** — and `review_round_sweep` is the reason that distinction is
    normative rather than tidy. Both of its loops iterated an unquoted glob
    (`"$parent"/*` and `"$parent"/.building-*`), and in zsh an unmatched glob
    is a **fatal** error, so the function aborted whenever either pattern
    matched nothing. The second is unmatched in the **normal** case, so under
    zsh — the default shell on macOS — the sweep reported published rounds and
    then died, reclaiming no abandoned builder and returning non-zero. 1112
    green bats rows could not see it because **bats runs under bash**, and the
    repo had already written the rule down for itself in
    `review_subagent_active_list` (`find`, not a glob, with a comment naming
    this exact hazard). Required: `find` fed through a here-doc, so the loop
    body stays in the current shell, with `LC_ALL=C sort` preserving the glob's
    deterministic order. **Rows, each run in BOTH shells:** an empty rounds
    parent completes; a parent with a published round but no `.building-` dir
    reaches the builder loop and emits no `no matches found`; **and two
    positive controls**, because proving the loop no longer aborts is worthless
    if the fix reached that by never iterating — an expired `.building-` dir is
    still reclaimed, and an unexpired one is still left alone.
    **That floor moves once AC3a/AC3b land, and the movement is accounted for
    rather than absorbed.** Every existing row that calls
    `review_round_quarantine … codex-plugin` gains a sixth argument (22 call
    sites), the rows asserting the cancel-unconfirmed line move from
    `review_codex_job_cancel` to the new helper, the dispatch rows that invoke
    the `codex-plugin` path change once the derived-round-dir refusal lands, and
    **any row pinning `REVIEW_FAILURE_REASONS`** (`review.lib.sh:344`) moves
    when `codex-quarantine-failed` joins that list. The plan **re-derives the
    expected name count** after those edits and records the new figure, because
    an unexplained change in that number is indistinguishable from accidental
    drift — which is the whole reason the count is stated as "identical plus
    deliberately renamed" in the first place. **And every helper this
    spec adds or changes in `commands/**/*.lib.sh` has its body EXECUTED under
    both bash and zsh**, not merely sourced: `spec_new_next_id`,
    `review_codex_cancel_unconfirmed` and the changed quarantine helpers go
    through `tests/hooks/spec-review-shell-parity.bats`.
    Naming operating systems is not enough and this repo has the scar to prove
    it — zsh does not word-split an unquoted expansion, and these libs are
    sourced into the caller's shell, which on macOS is zsh. `spec_new_next_id`
    iterates a list of ids, which is precisely the shape that failed before.

## Out of scope

- **The `actionlint` + shell-portability CI lint.** Its trigger condition is met
  three times over and it is owed its own spec; AC7 adds `claude plugin validate`
  as a finding, not as a CI job. Adding a new CI lint job belongs with that spec
  so the two are designed together rather than racing.
- **The `speccraft-state test-command` marker parser**, which returns `pytest -q`
  parsed out of a documentation example in `conventions.md`. Latent here and
  already recorded; its own spec.
- **`tests-portability-sweep.bats`'s blindness to a GNU-only form inside a
  one-line function body.** Pre-existing, deferred, its own spec.
- **AC26's `subagent` half.** It needs `speccraft:reviewer` registered, which
  needs 1.19.0 live on the host; that is an environment task, not a code change,
  and it is tracked against spec 0054.
- **Merging PR #4 / releasing.** Unchanged and still the operator's call.
- **Migrating existing host registries** to add the `subagent` / `codex-plugin`
  entries. This repo's own `.speccraft/agents.toml` is still the pre-0054
  registry; whether to update it is a separate decision, not a defect fix.
- **Concurrency control for `spec:new`.** The review round raised that two
  concurrent invocations could allocate the same id. Scoped out deliberately:
  `/speccraft:spec:new` is an interactive slash command driven by one session,
  and there is no path that invokes it concurrently — adding per-repo
  serialisation would be machinery for a scenario the product cannot reach.
  AC8a's standing duplicate check is the backstop if that ever stops being true,
  and it also covers a manually created or merge-introduced duplicate, which is
  the realistic version of this risk.
- **Defining behaviour when id `9999` is occupied.** Noted by the review round
  and left out: the allocator would need a four-digit overflow policy, which is
  a format decision about spec ids rather than a defect, and at 55 specs it is
  not reachable. Recorded so the omission is deliberate rather than overlooked.

## Open questions

None open. Both were ruled on by the operator on 2026-11-26, before planning,
and are recorded here rather than deleted so the reasoning survives:

1. **Should `claude plugin validate` run in CI as part of this spec?** **No —
   deferred to the owed `actionlint` + shell-portability lint spec**, so the two
   hermetic linters are designed as one job instead of racing each other into
   `ci.yml`. `claude plugin validate` does flag **all five** entries correctly,
   so this is purely a sequencing decision and not a doubt about the tool. AC7
   still pins the fix with a per-entry bats row plus a real
   space-containing-path execution, because a validator warning says the
   placeholder is unquoted while only an execution proves the hooks still run
   from such a path.
2. **Does anything check for an existing id collision?** **Yes — added as
   AC8a**, a standing uniqueness row rather than a one-off audit. The allocator
   fix prevents future collisions; nothing would otherwise detect a collision the
   archive-blind allocator may already have created.
