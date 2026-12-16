---
spec: "0056"
reviewers: [codex, claude-p]
quorum: 1
verdict: changes-requested
generated: 2026-12-15T00:00:00Z
---

# Cross-model review — 0056

## Reviewers

| Agent | Verdict | Mode | Model | Vendor |
|---|---|---|---|---|
| codex | changes-requested | cli | inherit | openai |
| claude-p | changes-requested | cli | inherit | anthropic |

Mode and model come from `.speccraft/agents.toml`; vendor is derived from each agent's `cmd` by `review_finalize_round`, which refuses a staged synthesis whose table disagrees with the registry.

## codex

**Verdict:** changes-requested

Concerns:
- AC3 describes active-before-archive traversal as a winner-selection rule. `orch_find_member_spec` rejects multiple matching back-references, including matches across both trees. Implementing the stated precedence would weaken crash-safe adoption.
- AC3 requires per-site scan contracts but does not state the outcomes for missing parents, empty parents, scan failures or symlinks at each site.
- AC5 needs explicit successful single-match parity assertions. `sync_resolve_design_dir` and `orch_find_member_spec` both use `${matches[0]}`, which fails under zsh with nounset even when enumeration succeeds.
- AC2 has no sufficient positive evidence of successful validation. Echoing the path and exit zero admits a silent or wrong-target validator.
- AC1a does not define handling of arrays, matrix expressions, dynamic expressions or unsupported YAML forms in `runs-on`.
- The hermetic job allows network only for the pinned linter, but the spec does not say how the Claude CLI is provisioned or kept reproducible.

Suggestions:
- Keep adoption ambiguity errors and add a regression fixture with matching active and archived back-references, including the same spec ID.
- Add a per-site acceptance matrix (eligible entries, symlinks, absent and empty parents, scan errors, ordering, return values).
- Require non-empty successful controls under both shells with exact expected output, separate stderr, in-shell status and the survival marker, for single-match and multi-match cases.
- Pin the Claude CLI and require a recognized success result from the intended target. Add silent-success, wrong-target and invocation-failure controls.
- Define the supported `runs-on` grammar and require explicit failure for forms the checker cannot resolve.
- Move the resolved feature-branch trigger requirement into numbered ACs and preserve the credential-gated job boundaries.

## claude-p

**Verdict:** changes-requested

Concerns:
- AC1a overstates the retired-label list. A hand-kept list learns of a retirement only after someone adds it, which is after the outage. The spec rejects actionlint with this same argument (Why (1)), and it applies equally to AC1a.
- The AC1a run over the real `.github/workflows/` tree passes trivially, because every `runs-on` is already `ubuntu-latest` or `macos-latest` (spec 0050). The spec does not say so. The recorded convention ("do not pin a runner label when the job's purpose is not tied to the label's version") points to forbidding unjustified version pins.
- AC1a does not say how `runs-on` values are found. A line grep misses `${{ matrix.os }}`, array forms and `group:`/`labels:` mappings.
- The feature-branch trigger requirement exists only in resolved Open Question 1. No numbered AC asserts it. It conflicts with "all in the same job", because widening `ci.yml`'s `push` trigger would also run the macOS and devcontainer jobs on every feature push. In effect it requires a separate workflow file.
- AC2 does not pin `claude plugin validate`, although its oracle is output text. The "no network beyond the pinned linter" statement omits the `claude` CLI fetch.
- AC3 mandates the `find`-through-a-here-doc idiom and then spends a paragraph on the hazards it introduces (symlink narrowing, newline splitting, dotfile exclusion, order). A function-scoped `setopt local_options null_glob` under a zsh guard keeps the original glob semantics. The spec should adopt it or say why it was rejected.
- Site line numbers have drifted: the `review.lib.sh` loop is at 1893, not 1890.

Suggestions:
- Split AC1a into (a) a version-pinned-label policy that fails unless an adjacent comment justifies the pin, mutation-tested both ways, and (b) the retired list kept as a regression floor only. Reword Why (1).
- Add a numbered AC for the lint workflow triggers (push to any branch, PR to main), asserted from parsed YAML. State whether `paths-ignore` exempts specs-only pushes.
- Key each converted site by function name in the parity rows and guard tests, with the line as a hint only.
- At `sync.lib.sh:179`, add a positive control that `matches+=()` accumulation still runs under zsh.
- AC6: anchor the `mention_only_filter` builder-name exclusion on the definition form, and assert that a GNU form later on a builder's `() {` line is still caught.

Convention violations (reported by claude-p, surfaced regardless of quorum):
- CI, "A job that cannot START is worse than one that is green for the wrong reason": Why (1) and AC1a present the incident as an open hazard and remedy it with a retired-label list, when the convention (already applied) forbids unjustified pins.
- Bash, "Prove every negative assertion bites": the AC1a real-tree run is green whether or not the check works, so it needs a planted positive.

## Synthesis

Both reviewers returned changes-requested, and both attested cleanly. Quorum was not met, so status stays `draft`. Neither reviewer reported a guardrail violation. claude-p reported the two convention violations above.

**Findings grouped by spec section**

| Section | Finding | Status |
|---|---|---|
| AC3 | The active-before-archive "precedence" claim is false. `orch_find_member_spec` (`commands/arch/orchestrate.lib.sh:242-261`) rejects 2 or more matches as ambiguous. Implementing the claim would weaken crash-safe adoption. | Confirmed against primary source (raised by codex). |
| AC3 and AC5 | `${matches[0]}` is a fourth zsh class, distinct from the unmatched-glob class. Bash yields the element. zsh with `-u` dies ("parameter not set"). zsh without `-u` yields empty silently. Live sites: `commands/sync.lib.sh:183` and `commands/arch/orchestrate.lib.sh:258`. `sync_resolve_design_dir` died under zsh on the success path with exactly one match. | Confirmed by measurement (raised by codex, which understated it). The empty-directory controls cannot see it. |
| AC1a | The real-tree run is inert by construction. All nine `runs-on` values are `ubuntu-latest` or `macos-latest`. | Confirmed (raised by claude-p). |
| AC1a | A retired-label list cannot detect a retirement, so it defeats itself by the Why (1) argument. The better mechanism is a policy that forbids unjustified version pins. | claude-p reasoning, not independently verified. It is consistent with the recorded convention. |
| AC1a | `runs-on` discovery grammar is undefined (matrix, array, `group:`/`labels:`, dynamic expressions). | Raised by both reviewers (agreement). |
| AC3 | The `setopt local_options null_glob` alternative. | Confirmed by measurement (raised by claude-p). Under zsh an empty directory gives zero iterations and the caller survives. A populated directory gives the correct entries. bash is unchanged. It preserves symlink following, order and dotfile exclusion, which the find/here-doc conversion puts at risk. |
| Site table | Line numbers drift. The `review.lib.sh` site is at 1893, not 1890. | Confirmed (raised by claude-p). Key sites by function name. |
| AC2 | The validation oracle lacks a positive success signal (codex), and the CLI is unpinned with the second network fetch unstated (both). | Raised by both reviewers (agreement). Not independently verified. |
| Triggers | The feature-branch trigger requirement belongs in a numbered AC. | Raised by both reviewers (agreement). claude-p adds that it forces a separate workflow file, contradicting "same job". |
| AC6 | The `mention_only_filter` builder-name exclusion is unanchored. | claude-p only, unverified. |

**Where the reviewers differ or pull in different directions**
1. **Fix idiom for AC3.** codex accepts the find/here-doc idiom and asks for a per-site scan-contract matrix. claude-p wants the idiom replaced with `null_glob`, because most of that matrix exists only to manage the semantic changes the idiom causes. The measurement favors claude-p. Adopting `null_glob` also removes much of codex's scan-contract burden, though scan-error handling still needs a decision (a failed scan must not look like an empty tree and allocate `0001`).
2. **AC1a.** codex asks the author to define coverage for the existing mechanism (grammar, unresolvable forms). claude-p asks to change the mechanism to a pinned-label policy with a justification comment, keeping the retired list as a floor only. The two are compatible. The grammar definition is needed either way.
3. **Single-match zsh defect.** Only codex found it. claude-p's review has no counterpart, and claude-p's checks of the eight glob sites did not reach it. The author should not read claude-p's "the eight sites are real" as clearance.

**Action:** Revise the spec to revision 3, in this order.
1. Rewrite AC3 so that the multi-match ambiguity error in `orch_find_member_spec` is preserved across both trees. Drop the precedence claim. Add a regression fixture with matching active and archived back-references, including the same spec ID.
2. Add the `${matches[0]}` class as a fourth zsh class. Authorize fixing `commands/sync.lib.sh:183` and `commands/arch/orchestrate.lib.sh:258`. Require successful single-match and multi-match controls under bash, zsh and zsh with `-u`, with exact output, separate stderr, in-shell status and the survival marker.
3. Decide the AC3 idiom. Adopt a zsh-guarded `setopt local_options null_glob`, or state why it was rejected. Specify scan-error behavior so a failed scan never looks like an empty tree. Include a `matches+=()` accumulation control at `sync.lib.sh:179`.
4. Rework AC1a. Add a version-pinned-label policy that fails unless an adjacent comment justifies the pin. Keep the retired list as a floor only. State that the real-tree run is trivially green today. Add planted positives and negatives (mutation-tested). Define the supported `runs-on` grammar and fail closed on forms that cannot be resolved. Reword Why (1).
5. Add a numbered AC for the lint workflow triggers (push to any branch, PR to main), asserted from parsed YAML. Decide whether it is a separate workflow file, update the "same job" wording, state the `paths-ignore` stance, and preserve the credential-gated job boundaries.
6. Tighten AC2. Pin the Claude CLI, state the second network fetch, and require a recognized success output from the intended target. Add silent-success, wrong-target and invocation-failure controls.
7. Key the site table and the parity and guard rows by function name, with line numbers as hints only. Correct 1890 to 1893.
8. Anchor the AC6 `mention_only_filter` builder-name exclusion on the definition form, and add a same-line GNU-form control.
reviewed_sha256: 602b35df42f80eb33b60212c9ee17813d49db1c987b80510aee053ed082bb905
