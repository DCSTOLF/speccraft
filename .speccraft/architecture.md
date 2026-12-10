# Architecture

## Layering

speccraft is not a service; it is a Claude Code plugin. Its "layers" are execution surfaces, not request paths.

1. `.claude-plugin/plugin.json` + root `marketplace.json` — packaging entry exposed via the `dcstolf-tools` marketplace. Helper binaries are delivered as GitHub Release assets (never committed). Since spec 0021 this is automated and self-verifying: a `main`-push `auto-tag` job (`ci.yml`) creates+pushes `vX.Y.Z` when `plugin.json`'s version is untagged, which triggers `release.yml` to build, publish, and `verify-release.sh`-self-verify the four platform tarballs + `checksums.txt`. See the §"Release / distribution pipeline" boundary below.
2. `hooks/` — Bash hook scripts (`session-start.sh`, `prompt-submit.sh`, `pre-tool-use.sh`, `post-tool-use.sh`, `stop.sh`) registered through `hooks/hooks.json`. Hooks are the only layer that runs without explicit user invocation.
3. `commands/` — Markdown slash commands. Top-level: `init.md`, `sync.md`. Spec lifecycle: `commands/spec/{new,plan,implement,review,review-code,delegate,close,override,revise}.md`. Architect conductor: `commands/arch/{decide,close,orchestrate}.md`; `orchestrate` colocates a sourceable `orchestrate.lib.sh` (the deterministic `orch_*` state-machine helpers, bats-tested — the shell/markdown analogue of the spec-0015 `.lib.sh` pattern below). A command may colocate a sourceable Bash helper alongside its `.md` body using the `commands/<group>/<name>.lib.sh` pattern (introduced by spec 0015; first instance: `commands/spec/revise.lib.sh`). The `.md` body sources the lib at runtime; the bats suite under `tests/hooks/<name>.bats` sources the same file at test time. Helpers MUST be pure functions (no top-level side effects). This pattern is sibling to the `tools/cmd/speccraft-*` Go binary layer (item 6) but distinct: `.lib.sh` runs in-process inside the command's shell, not as a separately invoked binary. A command lib may itself `source` another command's lib to reuse a pure parser (spec 0025: `commands/spec/consolidate.lib.sh` sources `commands/history/compact.lib.sh` for the history-parser reuse) — an explicit cross-spec coupling pinned by a bats test that sources both. A command lib may be **split into concern-scoped siblings sourced by one entrypoint** (spec 0054, first instance): `commands/spec/review.lib.sh` sources `review-codex.lib.sh` (the Codex companion adapter) and `review-round.lib.sh` (the persistent round directory, lease, quarantine and tree snapshot), each self-locating through `${BASH_SOURCE[0]:-$0}`. **Consequence for guards:** every static grep over such a lib must address the set by **glob** (`commands/spec/review*.lib.sh`), never by file name — spec 0054's two extractions left seven guards silently vacuous, demonstrated by planting the forbidden forms in the extracted lib and watching the suite stay green.
4. `agents/` — Markdown subagent definitions: `spec-author`, `tdd-planner`, `spec-critic`, `cross-reviewer`, **`reviewer`** (spec 0054: the in-session review subagent — `Read, Grep, Glob, Bash(shasum:*), Bash(sha256sum:*), Write`, `model: inherit`, no `Edit` and no bare `Bash`), `aux-delegator`, `memory-keeper`.
5. `skills/<name>/SKILL.md` — model-loaded skills: `speccraft-context`, `spec-format`, `aux-agents`, **`review-round`** (spec 0054: the shared review-round runbook for all four review commands — it lives in `skills/` and not `commands/` because every `.md` under `commands/` registers as a slash command, and a runbook there would create a stray `/speccraft:spec:review-round`).
6. `tools/cmd/speccraft-{state,guard,drift}` — Go entrypoints, one binary each, that hooks and commands shell out to.
7. `tools/internal/speccraft/` — shared Go logic (state, config, files, root discovery, plugin-root resolution, drift scan, Rust static recognition, **stack detection** — `DetectStack` in `detect.go`, spec 0034, **revision/frontmatter-writer core** — `ComputeRevisionState`, `setFrontmatterField`, `SetRevision`, and the kind-scoped `SetStatus(path, ArtifactKind, status)` over `kindStatuses` in `revision.go`, specs 0036 + 0049, **build-repair + red-candidate-baseline state** — `NormalizeStateKey`, `CaptureRedCandidates`, `RecordBuildRepair` and the unexported `buildRepairMaxEdits` in `buildrepair.go`, spec 0048).
8. `tools/internal/speccraft/runner/` — language-neutral test-runner invocation primitive (Outcome enum, TestRecord, Runner interface, AdapterFor + AdapterForLanguage factories, crate fingerprint, pre-edit gate). Per-language adapters live here; Rust was the first concrete implementation (cargo + nextest). Spec 0018 extended the primitive to Go (`go test`), Python (`pytest`), and JS/TS (one shared `JSTSAdapter` driven by a configured command), so the red→green invariant is a real observed-failure check for all four languages — superseding spec 0005's original Rust-only validation boundary.
9. `tools/internal/speccraft/rusttok/` — Rust string/comment-aware tokenizer + `fn`-name extractor. Used by the Rust static-classification code in `tools/internal/speccraft/rust_*.go`.
10. `tools/internal/delegate/` — auxiliary-agent delegation config parsing (`agents.toml`).
11. `templates/speccraft/` — stack-agnostic Markdown templates copied into host repos by `/speccraft:init`.
12. `tests/e2e/run.sh` + `tests/hooks/` — devcontainer-based end-to-end and hook unit tests. `run.sh` supports two execution modes: the default lifecycle path (Go module setup, five `claude -p` invocations, then language fixtures) and `--language-only` mode (no `claude -p`, no API key), which exercises 10 per-language cycle fixtures (Go, Python, Rust×2, JS/TS — plus lifecycle). CI runs both as separate jobs (`e2e-devcontainer` and `e2e-language-only`) — see `.github/workflows/ci.yml`.

## Dependency direction

- Hooks and slash commands depend on Go binaries (`tools/bin/`), never the reverse.
- Go binaries under `tools/cmd/` depend on `tools/internal/`; `tools/internal/` packages never import `tools/cmd/`.
- `templates/speccraft/` must not depend on anything in this repo — it is copied verbatim into other projects.

## Key boundaries

- **Dogfooding boundary:** the `.speccraft/` directory at the repo root is *real* project memory describing this codebase. The user-facing templates live separately under `templates/speccraft/` and must stay stack-agnostic. Do not edit one when you mean the other.
- **Hook output contract:** hooks emit JSON on stdout per Claude Code's hook protocol. Any failure must exit non-zero with a clear stderr message.
- **State file boundary:** `.speccraft/state.json` is the single source of truth for active-spec and TDD session state, written only by `speccraft-state` (including the new `speccraft-state init` creation path). The single-writer rule is enforced at two layers since spec 0012: a source-level grep test (`tools/internal/speccraft/state_single_writer_test.go`) and a runtime PreToolUse hook check (`hooks/pre-tool-use.sh`) that rejects `Edit`/`Write`/`MultiEdit`/`NotebookEdit` calls targeting that path. Gitignored.
- **Plugin install path:** Claude Code resolves this plugin via `.claude-plugin/plugin.json`; do not introduce another entrypoint.
- **Plugin-root resolution (spec 0030):** `speccraft-state plugin-root` is the single source of truth for a slash command's own install directory, resolving `SPECCRAFT_PLUGIN_ROOT` → validated `CLAUDE_PLUGIN_ROOT` → self-derivation (`os.Executable()` → `EvalSymlinks` → ascend to the manifest-identity-valid ancestor) in `tools/internal/speccraft/pluginroot.go`. Command `.md` bodies call it (bare, via `bin/`-on-`PATH`) instead of dereferencing `$CLAUDE_PLUGIN_ROOT`, which is only reliably exported to hooks — see conventions.md §"Command docs resolve the plugin root".
- **Spec-id allocation boundary (spec 0055):** `spec_new_next_id <repo-root>`
  in `commands/spec/new.lib.sh` is the single sanctioned allocator for a new
  spec id, with `spec_ids_for` and `spec_reserved_ids` as its two readers. It
  scans `specs/` **and** `specs/.archive/` **and** every spec's
  `reserves-specs:` frontmatter, returning the lowest four-digit id above the
  highest existing id and not reserved. Before 0055 the "allocator" was an
  instruction in `commands/spec/new.md` telling a model to run `ls specs/` —
  which cannot be regression-tested and, since consolidation began moving closed
  specs to `specs/.archive/` (spec 0025), was **archive-blind**: it saw a maximum
  of `0046` while `0047`–`0054` sat archived, so the next `/speccraft:spec:new`
  would have allocated a colliding id. The lib `source` runs **before**
  allocation in the command body, and the pin extracts the shipped step-4
  invocation and RUNS it rather than greping for the helper's name. A standing
  row keeps id uniqueness true across both trees. Concurrency control is
  deliberately absent: `/speccraft:spec:new` is an interactive slash command
  driven by one session and nothing invokes it concurrently, so the uniqueness
  row is the backstop — which also covers the realistic version of the risk, a
  manually created or merge-introduced duplicate. Four-digit overflow at `9999`
  is undefined on purpose (a format decision about spec ids, not a defect).
- **Stack-detection / authoring-surface boundary (spec 0034):** `DetectStack(root,
  cfg)` (`tools/internal/speccraft/detect.go`) is the single source of truth for
  the host repo's primary language, effective SUITE test command, and test-file
  globs, probing ONLY exact repo-root manifests with fixed precedence `go > rust >
  python > ts > js`. It READS the same config-backed commands the runners already
  use (`cfg.TDD.<Lang>.Command`; rust via `cfg.TDD.Rust.Runner`) — it does not
  change execution. Two `speccraft-state` subcommands surface it: `detect-stack`
  (versioned `{"schema":1,…}` JSON) and `test-command` (the effective command as
  data). The editable override is a single-line `<!-- speccraft:test-command =
  "…" -->` marker in the host repo's `.speccraft/conventions.md`, which WINS over
  detection; `/speccraft:init` seeds it (`commands/init.lib.sh::seed_conventions`,
  preserve-existing/idempotent). The marker parser lives in `package main`
  (`tools/cmd/speccraft-state/testcommand.go`) — reached only via the CLI, not a
  new internal symbol. Two meta-tests (`authoring_prose_test.go`,
  `template_purity_test.go`) make the "authoring layer + shipped template stay
  stack-neutral" guardrail executable. No new package; the detection code is a peer
  of the runner primitive (which owns EXECUTION), this one owns AUTHORING-layer
  reporting.
- **Release / distribution pipeline (spec 0021):** helper binaries ship only as GitHub Release assets, fetched on first use by `scripts/install-binaries.sh` (which writes a gitignored `.binary-provenance` = `download`|`source` that `scripts/doctor.sh` surfaces). The pipeline is closed-loop and deadlock-free: a `main` version bump → `auto-tag` job (`ci.yml`) pushes `vX.Y.Z` via `RELEASE_TAG_PAT` (never `GITHUB_TOKEN`) → `release.yml` builds + publishes the four platform tarballs + `checksums.txt` → its final step runs `scripts/verify-release.sh` (strong-form SHA-256 oracle) keyed to the pushed tag. The completeness guard keys off the **tag**, never the bare `plugin.json` value, so it can never fail on the legitimate transient "bumped but not yet released" state. `scripts/verify-release.sh` and `scripts/auto-tag.sh` are pure/hermetic via `SPECCRAFT_RELEASE_BASE` (`file://`) and `SPECCRAFT_PLUGIN_JSON`/`SPECCRAFT_TAGS` injection, pinned by sibling shell tests in `tests/e2e/`. Note: `speccraft-guard` does NOT gate `.sh` files (only the four source languages), so this whole surface is shell + workflow, outside the TDD-gate boundary.
- **Dispatch-by-language pattern in `speccraft-guard`:** `tools/cmd/speccraft-guard/main.go` routes tool-use events through `dispatchByLanguage`, which delegates to per-language handlers. Currently supported: Go, Python, Rust, JavaScript, and TypeScript. Adding a new language is a localized change: implement `<lang>Dispatch` (reusing the shared `prodGuardPrologue` tri-state helper for the red-phase preamble), add a case to `dispatchByLanguage`, and extend `IsTestFile` in `tools/internal/speccraft/files.go`. The prologue helper was extracted in spec 0010 alongside the JS/TS dispatcher to keep gate semantics symmetric across languages. The open-coded language switch present before spec 0005 is gone. Since spec 0031, `applyEdit` models a write-tool call's post-edit content by the ORIGINATING TOOL NAME (`ToolInput.ToolName`, injected once at dispatch), not by payload shape (`old_string == ""`). Spec 0032 modeled the two remaining write-tools, so the switch now covers FOUR tools plus a fallback: `Write` → `content`; `Edit` → in-place first-occurrence replace (even when `old_string` is empty); `MultiEdit` → `applyMultiEdit`, folding a NEW named `MultiEditEntry{OldString,NewString}` slice as first-occurrence replacements over the RUNNING content (later entry sees earlier output; empty `OldString` skipped; absent target no-op — `.ipynb` JSON not parsed); `NotebookEdit` → `new_source` as the whole post-edit content (empty string included); any OTHER tool → `default:` returns pre-edit content unchanged (the generic unmodeled-tool fallback, re-established for the next new write-tool). A recurrence grep (`reserved_slot_test.go`) forbids "reserved"/"unmodeled" language from re-accreting on the default branch.
- **Task-completion boundary (spec 0047):** `tasks.md` is read by **two deliberately separate parsers**. `speccraft.TasksDonePct` (`tools/internal/speccraft/state.go`) counts only column-0 `- [` lines and therefore reports **parent-level** progress, ignoring sub-checkboxes — pinned by `Test_StateCmd_TasksDonePct_IgnoresSubCheckboxes` so it stays correct by intent rather than by accident. `parseTasksFile` (`tools/cmd/speccraft-state/tasks_verify.go`, cmd package, unexported) implements the full done-means grammar. The duplication is intentional: unifying them would require an exported `internal/` symbol and a fresh override, and the two answer different questions. `speccraft-state tasks-verify` is the **close-time completion gate** — `/speccraft:spec:close` step 2 runs it with `--run` before the diff and before `memory-keeper`, so a doomed close does no downstream work. Its structural checks are read-only, but a `done: $` predicate is arbitrary POSIX shell run at the developer's own trust level from the repo root with the full ambient environment (the same trust already extended to the detected test command), bounded by `SPECCRAFT_TASKS_VERIFY_TIMEOUT` (a **Go duration**, default `30s` — a bare `300` is silently unusable and falls back to the default; spell it `300s`) with a whole-**process-group** kill so a forked grandchild cannot hold the captured pipe open. Predicate execution is unix-only (`tasks_predicate.go` / `tasks_predicate_other.go` build-tag pair; the non-unix half reports `predicate-unsupported` rather than silently reporting clean).
- **Runner-invocation primitive boundary:** `tools/internal/speccraft/runner/` is the source of truth for "did a real test fail?" — the static file-classification step answers "did this edit add a test?" only. No language-specific code lives in `tools/cmd/speccraft-guard`; all runner detail (argv shape, output parsing, outcome classification) is owned by the per-language adapter in the runner package. The interface accepts a `Request{WorkDir, FullyQualifiedTestName}` and returns a normalized `Result{Outcome, Records, Stderr}`.

## Key decisions

See `history.md` for full ADR-style entries. Headlines:

- Plugin packaged via the `dcstolf-tools` marketplace, single plugin entry `speccraft`.
- Python TDD support added without forking the Go helper layout (specs 0002, 0003).
- Slash-command names fully qualified as `/speccraft:spec:*` to avoid collisions with host-repo commands.
- Rust language support introduces a shared **test-runner invocation primitive** (`tools/internal/speccraft/runner/`) and a **dispatch-by-language pattern** in `speccraft-guard` (spec 0005). Spec 0018 retired that spec's Rust-only scope: the primitive now backs a real red→green check for Go, Python, and JS/TS too (each production edit runs the session's just-added sibling test and requires an observed failure; an unresolved runner fails closed rather than falling back to a touch-check).
- CI is split into two jobs with different cost and credential profiles: `e2e-language-only` (cheap, hermetic, every push/PR, no API key) and `e2e-devcontainer` (expensive, gated to `push` on `main`, full `claude -p` lifecycle). Lifecycle-job failures classified by `classify_claude_failure` emit `ENVIRONMENT_FAILURE: <category>` lines so log triage distinguishes environmental issues from real defects. (spec 0008)
- Release-asset delivery is automated and self-verifying (spec 0021): a `main`-push `auto-tag` job pushes `vX.Y.Z` via a PAT (never `GITHUB_TOKEN`, whose built-in loop guard would suppress the tag-trigger), `release.yml` publishes the four platform tarballs + `checksums.txt` and self-verifies them strong-form via `verify-release.sh`, and `install-binaries.sh`'s source-build fallback is now loud + provenance-marked instead of silent.
- `.speccraft/history.md` is **bounded, not unbounded append-only** (spec 0024): the explicit, confirm-gated `/speccraft:history:compact` keeps the newest N entries verbatim, folds older ones into a merged `## Compacted` section, and moves originals verbatim into the append-only `.speccraft/history-archive/` folder (double provenance: archive file + git). New entries are still appended newest-first by `memory-keeper` at close; compaction is a separate opt-in op nudged (non-blocking) at `spec:close`. The `speccraft-context` skill deliberately loads only `history.md` (never the archive) so compaction shrinks context rather than re-bloating it.
- `/speccraft:spec:review` gains a **diff-focused `--diff` re-review** (spec 0035, v1.10.0): a review-time `review-snapshot.md` anchors change detection so a re-review scopes reviewers to the deltas (+ a regression sweep) instead of re-litigating settled sections. Detection is three new `speccraft-state` subcommands (`review-snapshot`/`review-diff`/`review-commit`) built on a shared `AtomicWriteFile` durable-write seam; the provenance gate (prior `reviewed_sha256` must equal the envelope `base_fingerprint`) lives in `commands/spec/review.lib.sh`. Drift now excludes `specs/**`.
- Closed specs **consolidate into current `specs/domains/<area>.md` domain specs** at close (spec 0025), instead of accumulating as N permanent per-feature directories. Inline + confirm-gated at `/speccraft:spec:close` (never blocks close), retroactively at `/speccraft:sync`. Two clock-free archives keep originals recoverable: the closed spec dir is moved to `specs/.archive/NNNN-slug/` (status stays `closed`; location signals "consolidated") and superseded requirement text goes to `specs/domains/.archive/<area>.md` under full-entry byte-dedup. The deterministic `commands/spec/consolidate.lib.sh` reuses spec 0024's history.md parser for backfill chronology; `memory-keeper` gains a `# Mode: consolidate`.
- `/speccraft:spec:review`'s reviewer payload is **bounded before dispatch** (spec 0052, v1.18.0) rather than left to grow with `.speccraft/`. Memory files split into an inline tier (pasted) and a **reference tier** sent as path + byte size + heading index, with reads attested by a digest the reviewer computes and the expected value withheld from the payload; `commands/spec/review.lib.sh` becomes the sole byte-producing owner and `aux-delegator` a pure dispatcher; an over-budget agent is refused **before** dispatch with a remedy specific to the limit, replacing a 600 s timeout that was indistinguishable from an agent with nothing to say. Nothing was added to what a reviewer sees — `history.md` is an explicit error. Measured 4.03x compression on this repo's live memory. `templates/speccraft/agents.toml` ships `input = "stdin"` for every agent; already-initialized repos own their copy and are nudged by the refusal, never rewritten.

## Boundaries

- Inbound: user-invoked slash commands and Claude-Code-fired hooks.
- Outbound: Go helper binaries invoked via shell; aux-agent CLIs (`codex`, `opencode`, `claude -p`) per `.speccraft/agents.toml`.

## Key boundaries (cont.)

- **Spec-consolidation / domain-spec layer (spec 0025):** closing a spec folds its final requirements into current `specs/domains/<area>.md` files (open-set: a domain exists iff its file exists), via an inline, confirm-gated ADD/MODIFY/REMOVE merge at `/speccraft:spec:close` (and a retroactive backfill at `/speccraft:sync`). Two clock-free archives back recoverability: the closed spec DIRECTORY is moved wholesale to `specs/.archive/NNNN-slug/` as the last step at zero conflicts (frontmatter `status` stays `closed` — location, not a status value, signals "consolidated"; relocation is not content-modification, so closed-spec immutability holds), and superseded requirement TEXT is appended to `specs/domains/.archive/<area>.md` under full-entry byte-dedup. The deterministic tier is the pure-shell `commands/spec/consolidate.lib.sh` (sourced by both `close.md` and `sync.md`, and by `tests/hooks/spec-consolidate.bats`); `memory-keeper` is reused with a `# Mode: consolidate`. The `speccraft-context` skill loads `specs/domains/<area>.md` lazily by area and NEVER the two `.archive` trees — mirroring spec 0024's history-archive invariant so archiving cannot silently re-bloat context. No Go binary, so the surface is outside the TDD-gate boundary. **Hardened by spec 0029** (released 1.6.1): `consolidate.lib.sh` self-locates via the cross-shell `${BASH_SOURCE[0]:-$0}` (a bare reference aborted the whole helper under zsh+`set -u`); routing is grounded by a new `consolidate_existing_domains` (prefer an existing domain, else propose a new one); and `close.md`/`memory-keeper` now state — un-confusably — that consolidation routes ONLY to `specs/domains/`, never to the `.speccraft/` `Mode: close` memory files (which are NOT a substitute for it).
- **Review-snapshot / diff-focused re-review layer (spec 0035, v1.10.0):**
  `/speccraft:spec:review --diff` scopes reviewers to what changed since the last
  review instead of re-litigating settled sections. DETECTION lives in
  `speccraft-state`; the UX/provenance gate lives in the command. Three new
  subcommands (wired through the compile-stable `run()` seam):
  `review-snapshot write <spec-dir>` (freeze spec.md → `specs/<id>/review-snapshot.md`,
  print the sha256 of the RAW bytes), `review-diff <spec-dir> [--promote]` (emit the
  versioned `ReviewEnvelope{schema:1, snapshot, changed, changed_sections, diff,
  fingerprint, base_fingerprint}`; read-only exits 0 whenever spec.md resolves incl.
  no-snapshot and closed specs, `--promote` refused on a closed spec), and
  `review-commit <review-file> <fingerprint>` (AC2 single atomic commit of review.md's
  one `reviewed_sha256:` line). The Go core is in `tools/internal/speccraft/review.go`
  + `review_sections.go` (`ReviewDiff`, `WriteReviewSnapshot`, `WriteReviewFile`,
  `diffSections`), all built on the new shared `AtomicWriteFile` same-dir-temp+rename
  durable-write seam (injectable `atomicRename` for fault-injection). The anchor is a
  review-TIME snapshot, not git history (review precedes the first commit). Command
  helpers are `commands/spec/review.lib.sh` (`review_reviewed_sha256`,
  `review_classify` provenance gate); the scoped brief is
  `templates/prompts/re-review.md`. **Superseded in part by spec 0052:**
  `review_build_payload` was retired in favour of the single
  `review_compose_payload`, `--promote` moved out of the round's start into
  `review_finalize_round`, and the single-read transaction now sources the round's
  frozen spec image in the temp dir rather than `review-snapshot.md` (see the
  review-payload boundary below).
  `review-snapshot.md` persists as an inert artifact in the closed spec dir (like
  review.md).
- **Review-payload / byte boundary (spec 0052, v1.18.0):**
  `commands/spec/review.lib.sh` is the **sole byte-producing owner for review
  dispatch** — nothing else may compose reviewer bytes, since a second composer means a
  second answer to "what was sent" and the budget can only measure one. It owns, in
  dispatch order: the **tier table** (`REVIEW_INLINE_SET` = spec content +
  `guardrails.md` + `index.md`, pasted; `REVIEW_REFERENCE_SET` = `architecture.md` +
  `conventions.md`, sent as repo-relative path + byte size + `^##`/`^###` heading index;
  membership fixed by identity, resolved against `speccraft-state find-root` on the full
  repo-relative path, anything else — `history.md` included — an ERROR); **one composer**
  (`review_compose_payload`, serving the full round and the spec-0035 scoped `--diff`
  round, emitting to stdout, with composition-time digests going to the separate
  `--digest-out` channel so they never enter the payload); the **byte budget**
  (`review_budget_check` / `review_effective_limit` / `review_refusal_message`; `argv`
  and `acp` under both limits — `acp` is argv transport — `stdin`/`file`/absent under the
  payload limit only; a refusal is data, exits 0, and is per agent);
  **materialize-once** (`review_round_tmpdir` 0700 + trap, `review_materialize_payload`
  0600 refusing a second creation, `review_payload_representable`,
  `review_seam_single_creation`); **dispatch** (`review_dispatch_bytes` byte-preserving,
  `review_dispatch_payload` passing the round's own artifact for `file` mode); the
  **attestation validator** (`review_validate_reference_access` over the reviewer's
  `reference_access` / `reference_access_failures`, plus `review_agent_reference_read`
  for the opt-out registry flag); and the **two round predicates**. The digest primitive
  resolves once, preferring `shasum -a 256` (`sha256sum` is GNU-only — spec 0050's
  class). No Go binary is added, so this surface sits outside the TDD-gate boundary; the
  oracle is `tests/hooks/spec-review-payload.bats`.
- **Review dispatch modes + the shared round (spec 0054, v1.19.0):**
  `.speccraft/agents.toml`'s `mode` is the **dispatch** mode — how a reviewer is
  reached — and now has four values: `cli` and `acp` (shell-outs to a binary),
  plus `codex-plugin` (the Codex plugin's `scripts/codex-companion.mjs`, which
  carries the user's Codex auth, config, job tracking and thread persistence)
  and `subagent` (the orchestrating Claude Code session's own Agent tool, which
  needs no binary, no auth and no argv/stdin transport). The last two are
  **review-only**: `spec:delegate` and `aux-delegator` refuse them by name with
  `unsupported-mode: <mode> is a review-only dispatch mode`, before composing a
  prompt, because there is no command to shell out to. Strict keys apply to the
  new modes only; `cli`/`acp` keep permissive decoding so no host registry stops
  loading. **The Go loader (`tools/internal/delegate`) and the shell reader
  (`review.lib.sh`) are held to one fixture corpus** under
  `tests/hooks/fixtures/review-dispatch/registries/` — a directory, not one
  file, because `LoadConfig` fails the whole file on the first bad entry while
  `review_agent_mode` is per-agent.
  **All four review commands** (`spec:review`, `spec:review-code`,
  `arch:review`, `pm:review`) now run **one** round through
  `skills/review-round/SKILL.md`; `arch`/`pm` previously had no runbook at all
  and the model improvised dispatch. `review_compose_payload` gained `--label`
  and `review_finalize_round` an optional `<kind>` (`spec` writes the snapshot
  promote + fingerprint; `design`/`brief` write only `review.md` and report
  `draft`, since a design is promoted by `/speccraft:arch:decide` and a brief by
  `/speccraft:pm:prioritize`, never by a review round; `code` writes nothing
  durable; an unknown kind is exit 2, never a fall-through to `spec`). Both
  extensions are **defaulted**, which is what kept spec 0052's suites from
  needing edits.
  **A new on-disk surface: `.speccraft/.review-rounds/` — persistent, 0700,
  self-ignoring.** Spec 0052's round lived in a `mktemp -d` with an `EXIT` trap;
  a subagent is dispatched in a **later tool call**, so that lifetime made
  running one structurally impossible. A round dir is published **atomically**
  from `.building-<expiry-unix-ts>-<rand>`, carries a `lease`
  (`review_timeout_s + 300 s`, written **once** — there is deliberately no
  renewal helper, and the load-bearing test is that the expiry is byte-identical
  before and after a full round), and is reclaimed by `review_round_sweep`
  **on lease expiry, never on age**; a half-built dir is reclaimed only once the
  expiry encoded in **its own name** has passed, which the sweep reads rather
  than recomputes, so two concurrent rounds with different timeouts are each
  judged by their own threshold. A `quarantine` record — one appended block per
  reviewer — **beats cleanup**: a reviewer that could not be proven stopped
  retains the dir, `review_round_cleanup` refuses it, and the sweep reports
  instead of deleting. Resolution is per mode and per block, probed against the
  companion root **recorded in that block**, never a re-resolved one; a
  `subagent` block is released only by an operator removing the file.
  `review_round_reclaim` is the sweep's entry point and deliberately skips the
  proven-terminal gate that the round's own cleanup applies — the expired lease
  IS the proof for an abandoned round, and conflating the two broke lease
  reclamation entirely until review round 9 caught it. The `*` `.gitignore`
  beside the round dir is written atomically and makes the surface invisible to
  **pre-0054 repos with no re-init**, pinned against a checked-in copy of the
  old template `.gitignore`.
  **Integrity:** `review_tree_snapshot` is a **content digest** of every tracked
  and every untracked regular file outside the round dir (plus path+type for
  non-regular entries), enumerated with `git ls-files --others -z` and **no
  `--exclude-standard`** — so a write to `bin/` is caught, which is the point —
  and per file, never `--directory`-collapsed. The excluded volatile set is a
  **closed four-entry contract list**: `.speccraft/.review-rounds/`, `.claude/`
  (the whole tree: the orchestrating session writes permission allowlists there
  mid-round), `.speccraft/state.json`, `tests/e2e/.logs/`. Attestation extends
  spec 0052's reference digests with a `payload_sha256` the reviewer computes,
  and every dispatchable template documents the `reference_access:` block it
  will be parsed by, round-tripped through the real parser by test.
  **Vendor record:** `review_agent_vendor` resolves `anthropic|openai|unknown`
  by exact basename match on argv[0] (no substring, no prefix), with `subagent`
  ⇒ `anthropic` and `codex-plugin` ⇒ `openai` by construction; `review.md`
  carries `mode`/`model`/`vendor` per verdict unconditionally and
  `single_vendor_approval` **only on a met quorum** (operator ruling: the line
  describes an approval the round acted on).
  **Shipped default changed for new repos:** `templates/speccraft/agents.toml`
  now enables exactly ONE reviewer — the `subagent`, the only one needing
  nothing installed — with the three `cli` entries `enabled = false`
  explicitly, because `enabled` is opt-out and an enabled reviewer whose binary
  is absent makes the entire round inert (no `review.md` at all, even if another
  reviewer approved). Existing repos own their copy and are **not** migrated.
  **Hardened by spec 0055 (rides the unreleased 1.19.0):** the quarantine arm
  now has a **production producer**. `review_codex_cancel_unconfirmed`
  (`review-codex.lib.sh`) is the symmetric counterpart of
  `review_subagent_stop_failed` — it cannot record the outcome without
  quarantining, and it is the SOLE emitter of the cancel-unconfirmed line
  (`review_codex_job_cancel` is now a pure predicate). Before 0055 the writer
  had 22 test call sites and **zero** production ones, so the suite exercised a
  state nothing could produce, and `review_round_cleanup`'s liveness gate —
  which loops only over `review_subagent_active_list` (`*.subagent` stamps, which
  a Codex job never writes) — deleted the dir at **round end**, not at lease
  expiry. `review_round_quarantine` takes the job-store **cwd** as a sixth
  positional and records it CANONICALIZED beside `root`; it REFUSES a
  `codex-plugin` block with no cwd (which is what makes retaining a genuinely
  legacy block safe rather than unbounded), validates the assembled record and
  its carry-over copy's own status BEFORE the rename — independently of the
  caller's `set -e`, which bats' `run` disables — leaves the prior record
  byte-identical and no orphan temp on failure, and the legacy diagnostic is
  surfaced through the **sweep**, not only the resolver. A failed quarantine
  write is the named outcome `failed codex-quarantine-failed <job-id>` (a new
  `REVIEW_FAILURE_REASONS` token), on which the runbook **skips**
  `review_round_cleanup` — guaranteeable precisely because it needs no second
  write to the location whose write just failed. The round dir reaches dispatch
  by DERIVATION (`dirname "$art"`), never as a new positional, validated against
  a **positive liveness** predicate — a direct child of the canonical round
  parent, not a symlink, unexpired lease; quarantined-ness deliberately not
  consulted — scoped to the `codex-plugin` arm of the mode `case` and run before
  the launch. **And the durable write is now STAGED:** `review_finalize_round`
  gains a seventh positional `<staged>`, the `cross-reviewer` agent writes a
  candidate instead of `review.md`, and the publish order is **snapshot promote
  → install → fingerprint stamp** after `review_reviewers_table_valid` checks
  the candidate's `## Reviewers` table against the round's outcomes and
  `agents.toml` (cells resolved by header name, three GFM renderings accepted,
  agent names matched literally). On a refusal `review.md` and
  `review-snapshot.md` are byte-identical, no fingerprint is stamped, `status`
  is not promoted, and **the quorum calculation is unchanged** — a malformed
  artifact is a publishing fault, so the report is emitted either way and the
  publish outcome is carried rather than returned early. `kind=code` plus a
  staged candidate is a named exit 2, since `review-code` writes nothing
  durable.
- **`aux-delegator` is a pure dispatcher for review rounds (spec 0052).** In `review`
  mode it receives `payload_file` + `input_mode` + `cwd` and sends those bytes
  unmodified; it must not re-prefix the review template, re-inline context files, or
  write another copy for `input = "file"`. `implement` and `analyze` are unchanged,
  asserted byte-identical rather than merely described as such. `cwd` is the root
  `speccraft-state find-root` reports for the active spec — in a workspace, the member
  repo — the same contract recorded under §"Workspace mode"; reference-tier paths are
  only resolvable there.
- **The review round has two predicates, gating different things (spec 0052).**
  `review_responses_complete` (every required reviewer returned a verdict; refusals,
  timeouts, failures and attestation failures are not verdicts) gates synthesis, the
  `review.md` write and the `reviewed_sha256` commit — for ANY verdict including
  `changes-requested`, preserving spec 0035 AC2. `review_approval_quorum_met` (agreeing
  verdicts >= `review_quorum`) **alone** gates `status: reviewed`. When completeness is
  false the round is **inert**: no `cross-reviewer`, no `review.md` write or replace, no
  fingerprint, no snapshot rewrite, status stays `draft`. `review_finalize_round` is the
  single place that promotes `review-snapshot.md` and stamps the fingerprint, and it
  re-checks the gate itself so a durable write cannot happen behind the runbook's back —
  which is why the promote moved from the START of the round to finalize.
- **Drift scan scope (extended by spec 0035):** `speccraft-drift`'s `CheckFile`
  (`tools/internal/speccraft/drift/rules.go`) now excludes the whole `specs/**` tree
  in addition to `.speccraft/` — a `review-snapshot.md` byte-copies spec prose that
  may contain `enforce:` directives, which would otherwise trip drift. Pinned by a
  test calling the same `CheckFile` the drift hook invokes.
- **Revision / frontmatter-writer layer (spec 0036, v1.11.0):** one
  revision-and-artifact-numbering contract plus the SOLE sanctioned byte-safe
  frontmatter-field writer — the spec.md analogue of `speccraft-state` being the sole
  writer of `state.json`. The frontmatter `revision: N` counter is canonical; archived
  `*-r<N>.md` artifacts are forward-only reconciliation evidence
  (`Effective = hasArchived ? max(fmRev, maxArchived+1) : fmRev`). Go core in
  `tools/internal/speccraft/revision.go`: `ComputeRevisionState(specDir)` →
  `RevisionState{FrontmatterRevision, MaxArchived, Effective, HasArchived}` (ordinal
  scan via `listArchivedOrdinals`); the SINGLE unexported `parseFrontmatterBlock`
  grammar both the reader (`ComputeRevisionState`, `currentStatusClosed`) and the writer
  route through; the unexported byte-safe `setFrontmatterField` (first-match-only,
  BOM/per-line-terminator/EOF-newline preserving, no `.bak`) on the spec-0035
  `AtomicWriteFile` seam; and the ONLY exported ops `SetStatus` (enum-validated) /
  `SetRevision` (monotonic-forward, refuses demotion), both enforcing closed-spec
  immutability IN the exported op (no `--force`). Five new `speccraft-state`
  subcommands over the `run()` seam: `effective-revision`, `set-status`, `set-revision`,
  `reconcile-revision` (heal-only), `archive-artifact`. The archive MOVE lives
  deliberately in the cmd package (`tools/cmd/speccraft-state/archive.go`, NOT
  `internal`) — `moveArtifactNoReplace` with injectable `linkNoReplace`/`unlinkFile`
  seams, genuine no-replace via `link(2)`-EEXIST (never stat-then-rename), and
  `os.SameFile` inode-identity recovery on an interrupted link-ok/unlink-fail move
  (NOT byte-equality) — so its fault-injection test rides the cmd RED and keeps the
  override budget at 1. `commands/spec/revise.lib.sh` now DELEGATES archiving/status/
  counter to `speccraft-state`: `preflight_archive_collisions` deleted;
  `archive_rename` self-heals to the free `A = effective-revision` slot; `bump_revision`
  is a thin `reconcile-revision` → `set-status draft` helper (fixed order archive →
  counter → status-LAST); `close.md` uses `set-status … closed`. NEW SEMANTICS:
  within-draft edits keep the same revision by design — the counter advances only via
  the archive path. The AC10 meta-guard `tests/hooks/frontmatter-writer-guard.bats`
  forbids raw in-place `status:`/`revision:` rewrites in `commands/**`.

  **Extended by spec 0049 to all three artifact kinds.** `SetStatus` is now
  `SetStatus(path string, kind ArtifactKind, status string)` over a per-kind
  `kindStatuses` map (spec `draft/reviewed/planned/in-progress/blocked/closed`, design
  `draft/decided/closed`, brief `draft/prioritized/closed`), replacing spec 0036's flat
  `validStatuses` — with NO compatibility wrapper and no meaningful zero value for
  `ArtifactKind` (the empty or unknown kind errors BEFORE status validation, so an
  uninitialised kind can never be silently reinterpreted as `spec`). Argument parsing and
  the sole `--kind` default (`KindSpec`) moved out of `main.go`'s `case "set-status":`
  into `tools/cmd/speccraft-state/set_status_cmd.go` — cmd package, riding the `run()`
  seam — so the convenience default is visible at the CLI boundary and nowhere inside the
  library; `--kind` validates the status enum only, never the target's actual kind.
  `commands/arch/decide.lib.sh` and `commands/pm/prioritize.lib.sh` now DELEGATE their
  `status:` writes to `set-status --kind design|brief` (each resolving the binary
  `$SPECCRAFT_STATE_BIN` → PATH → plugin-local `bin/`), replacing two byte-identical
  GNU-only in-place `sed` edits that no-opped silently on macOS while returning 0. The
  AC10 meta-guard's path-shape filter is widened to all three kinds and to non-literal
  targets; its scan root stays `commands/` and must NEVER widen to `specs/` — a test
  asserts this, because the archived spec quotes the forbidden line verbatim.
- **Ledger write-lock layer (spec 0045):** every ledger writer
  (`ledger-set`, `ledger-archive`) serializes its ENTIRE read-modify-write
  transaction — including `ledger-archive`'s two-file archive-append+live-remove
  sequence and every error path — behind an exclusive advisory
  `syscall.Flock(LOCK_EX)` on a sidecar `<workspace-root>/.speccraft/ledger.lock`
  (path always at the workspace root via `FindWorkspaceRoot`, never a member
  repo). The primitive is `withLedgerLock(root, stderr, body)` in
  `tools/cmd/speccraft-state/ledger_lock.go` (portable), backed by
  `ledger_flock_unix.go` (`//go:build unix`, shipped linux + macOS) and a
  `ledger_flock_other.go` (`//go:build !unix`) stub that fails loud. Bounded
  acquisition via `SPECCRAFT_LEDGER_LOCK_TIMEOUT` (Go duration, default `10s`;
  unset/empty/invalid/zero/negative → 10s fallback); implemented as a
  `LOCK_NB` poll loop (10ms interval) — NOT a cancellation goroutine — so a
  timed-out acquisition cannot leak and grab the lock after `ledger busy` was
  already returned. On timeout the writer exits non-zero and stderr
  **contains** `ledger busy` (substring, never exact-equality). Crash-safe by
  construction: advisory, kernel-released on exit, so on-success / on-error
  (deferred unlock + Close) / on-crash are the same exit clause — no stale lock
  ever wedges the next writer. The lock file is 0644 under an ensured
  `.speccraft/`, never parsed as ledger content, and git-ignored the same way
  `state.json` is. A `ledgerLockHold` package var is the SOLE production seam
  (nil in production; a `sync.Once`-gated hook in contention tests parks writer
  A inside the critical section while writer B genuinely blocks on the kernel
  flock — real serialization proof, no wall-clock timing). Semantic-CAS-
  under-lock guarantee: `ledger-archive --expect <fp>`'s fingerprint check is
  now computed IN-PROCESS from the ledger bytes read *after* the lock is held
  and *before* any write, closing the op's own read→rename window; the check
  is equal to what `reconcile <design> | sha256sum` would yield but never
  shells out from inside the critical section (which wraps only in-process
  work). Platform scope: POSIX-only (linux + macOS binaries); Windows and
  cross-host / network-filesystem locking are out of scope. Adversarial
  mutation of the lock path (e.g. symlinking it) is outside the cooperating-
  writer threat model. This closes the concurrent-writer race that specs 0043
  and 0044 both shipped as `bounded + deferred`.
- **Workspace topology & architect-as-conductor (design 0001, SHIPPED — specs
  0037–0041, v1.12.0; foundation in `tools/internal/speccraft/{config,root,ledger}.go`,
  conductor in `commands/arch/orchestrate.{md,lib.sh}`):** the architect graduates from an
  advisory design-writer into a **conductor** that sequences the existing per-spec
  lifecycle (`new → answer-questions → (review → revise)* → plan → implement →
  validate`) across N repos — never bypassing the per-spec commands or the TDD
  red→green guard, only sequencing them one member repo at a time. **Topology:**
  `.speccraft/` frontmatter gains `kind: repo | workspace` (absent ⇒ `repo` ⇒ full
  backward compatibility; a monorepo is a single `repo`-kind member with one
  repo-wide spec stream, NOT per-package roots). A `kind: workspace` root is a
  parent dir over ≥2 repos holding the `design/` tree and the ledger but **no specs
  of its own**; its `workspace.yml` `members:` list is the **authoritative
  membership** — filesystem ancestry resolves only WHICH workspace root you are
  under, never membership (a repo physically present but unlisted is ignored; a
  listed-but-missing `path:` is a `blocked` overlay, not a hard error). A new
  resolver **`find-workspace-root`** (nearest `kind: workspace` ancestor, else
  fall back to repo-root — a lone repo is "a workspace of one") is a **peer of
  `FindRoot`, layered ABOVE it and consumed ONLY by the `arch:*` commands and the
  conductor**; hooks and `speccraft-guard` keep calling `FindRoot` exclusively, so
  the "no change to the Edit/Write hot path" invariant holds by construction.
  **Lifecycle orchestration:** a new `/speccraft:arch:orchestrate` command (peer of
  `arch:decide`/`arch:close`) drives the state machine, with two mandatory
  human-in-the-loop checkpoints (max review↔revise iterations exhausted; and after
  `plan`, before `implement`) and a `--straight-through` flag. Each phase spawns the
  existing subagent with **cwd scoped to the member repo** (the `aux-delegator`
  precedent) so each member's own `FindRoot` lands artifacts in its own
  `.speccraft/` — nothing threads an explicit `--root`. **Ledger:** `ledger.md` is
  a markdown **history.md-class memory file** at the workspace `.speccraft/`,
  DELIBERATELY OUTSIDE the `state.json` single-writer rule (written directly by the
  conductor, like `history.md`), holding only conductor-owned fields per member
  (`last_completed_phase` single pointer + `in_flight` + a `blocked` overlay); it
  does NOT cache spec `status`. **Reconcile:** `arch:close`/`sync` are the sole
  authority for the design ROLLUP status (read-only) — they read each child spec's
  real status from its **`spec.md` frontmatter**, never from `state.json` (which
  holds only the active-spec pointer + TDD session state) and never from the ledger
  pointer, with **dual live/archive location resolution** (`specs/NNNN-slug/spec.md`
  OR `specs/.archive/NNNN-slug/spec.md`, per spec 0025's consolidation move); a
  design is done when every child is `closed` (or `archived`). This requires a new
  read-only **`speccraft-state get-status <spec.md>`** reader (the counterpart to
  the existing `set-status` writer). **Two-stage delivery:** Spec A ships the
  topology foundation (`kind:` field, `workspace.yml` parsing, `find-workspace-root`,
  `get-status`, the `informed-by: [design/<id>]` back-reference `spec:new` writes
  (NOT a `design:` field — the conductor's crash-safe `new`-adoption keys on it) — all Go/table-testable,
  fully backward-compatible) and validates BEFORE any orchestration exists; Spec B
  builds the conductor (state machine, `ledger.md`, decomposition/dispatch,
  reconcile, `/speccraft:arch:orchestrate`) on that foundation. Advisory throughout:
  the conductor never gates a member's spec flow or the TDD guard; one `blocked`
  member never stalls siblings.

- **Shell-portability boundary (spec 0049):** the shipped shell surfaces (`hooks/`,
  `commands/`, `tools/`, `templates/`, `agents/`, `skills/`) target BSD/macOS userland as
  well as GNU, enforced by two independent mechanisms with different jobs. (1)
  `tests/hooks/portability-guard.bats` — a fixture-first bounded lexical guard over those
  surfaces forbidding eight GNU-only forms (`sed -i` with no backup suffix, the `0,/re/`
  address, `tac`, `readlink -f`, `grep -P`, `stat -c`, `date -d`, `base64 -w`), prefix-safe,
  comment- and fence-blind, with no escape hatch; it answers "did we ship a GNU-ism to a
  user?" and deliberately excludes `tests/**` and `tools/**/*_test.go` as test-side, never
  installed. (2) A `hooks-macos` CI job runs the FULL `tests/hooks/` bats suite on
  `macos-14` through Homebrew Bash 5 (macOS ships 3.2; a runtime `BASH_VERSINFO[0] >= 5`
  assertion keeps a silently-3.2 job from passing for the wrong reason). It answers "does
  our own suite run on BSD?" — the only mechanism that catches SEMANTIC GNU-isms an
  enumerated-form guard can never reach (it would have flagged the `sed -i`, never the
  `0,/re/` address). Its value depends entirely on NOT installing GNU userland, so
  `scripts/assert-no-gnu-userland.sh` runs as a workflow step BEFORE bats — path-shape
  rejection of `*/gnubin/*` and `*/coreutils/libexec/*` shadowing plus a behavioural
  `--version` probe for a GNU binary reached through an unusual symlink — and fails the job
  loudly if a shim is present. It is deliberately NOT a bats test: on Linux `tac` resolves
  legitimately, so a live assertion would invert and fail the Linux `hooks` job;
  `tests/hooks/no-gnu-userland.bats` exercises the same logic against synthetic
  `$SPECCRAFT_PROBE_PATH` values, platform-independently. The Linux `hooks` job prepends
  the freshly built `bin/` to `$GITHUB_PATH` because the command libs' resolver prefers
  PATH over the plugin-local copy. Platform scope is BSD/macOS + GNU only — Windows /
  MSYS / busybox are out of scope, and `tests/e2e/` stays Linux-only (devcontainer), the
  single remaining test-side exclusion. Coverage topology is checked by the non-CI-gating
  `scripts/verify-linux-pins.sh`, which reverts each production fix in a detached worktree
  (never a temp clone) and requires a Linux bats failure for each, so no fix is pinned only
  by the macOS runner and gating that job cannot silently un-pin a bug.

- **Build-repair mode & the red-candidate baseline (spec 0048):** the spec-0018
  red-check gains its one sanctioned carve-out and loses its clobber. **The layer
  split is the boundary:** STATE lives in `tools/internal/speccraft/buildrepair.go`
  under the `state.json` single-writer rule and does only state arithmetic; the
  DECISION — the build probe — lives in the guard's cmd package, where it can be
  fault-injected. Three new `,omitempty` `Session` fields: `red_baseline`
  (normalized test-file path → the ids that file held on its FIRST touch this
  session, written once and never rewritten), `build_repair` (the append-only log of
  edits admitted while the build was broken, and the SOLE source of the repair
  budget), `build_repair_attestation` (repair mode is open; audit metadata that gates
  nothing and deliberately carries NO counter, because one there could diverge from
  `len(build_repair)`). `ResetSession` clears all three together with
  `red_candidates`. Exported ops: `NormalizeStateKey` — the ONE state-key normalizer
  (abs → `EvalSymlinks` of the deepest existing ancestor → rejoin the non-existent
  tail → `Clean`), pinned by a single-DEFINITION assertion plus **per-package**
  anchored routing scans, because the red-check is package-scoped and a structural
  RED cannot authorise an edit in another package; `CaptureRedCandidates`
  (baseline-iff-absent then recompute `postIDs − baseline`, one lock and one save, so
  a no-new-test edit cannot clobber a standing RED while a deletion still shrinks it
  — and its error is RETURNED, so a failed capture BLOCKS the test-file edit, leaving
  disk byte-unchanged for a genuine retry); `RecordBuildRepair` (append + open
  attestation + **enforce the 10-edit cap inside the same atomic op**, the only
  placement where "recorded before allowed" is race-free);
  `ClearBuildRepairAttestation` (clears the attestation, NEVER the log, so a clean
  probe cannot refund spent budget); plus the `GetRedBaseline`/`GetBuildRepair`
  readers. `saveStateLocked` now routes its rename through the package's single
  spec-0035 `atomicRename` seam — the retrofit spec 0035 explicitly skipped — so
  every durable write has ONE fault-injection point. **Probe surface:**
  `tools/cmd/speccraft-guard/buildprobe.go` holds the `BuildProber` interface, the
  Go-only `goBuildProber`, `buildRepairBranch` (the four-way decision replacing the
  flat `OutcomeBuildFailed` refusal — no prober → today's byte-identical refusal via
  the one `buildFailedBlockError`; probe cannot complete → BLOCK naming both errors;
  clean → allow silently and close repair mode; still broken → record then allow,
  bounded), `runBuildProbe`, and `buildProbeTimeout`
  (`SPECCRAFT_BUILD_PROBE_TIMEOUT`, default 30s, its own budget and never
  `redCheckTimeout`'s). Resolution is `deps.proberForLang`, shaped exactly like
  `deps.runnerForLang`; only `lang == "go"` resolves `ok == true`, so
  Python/JS/TS/Rust keep today's behaviour — Go-only by MECHANISM, not scope.
  `OutcomeBuildFailed` is the SINGLE entry point, asserted by a one-call-site
  source-scan, and the in-flight edit reaches it via `deps.toolInput` rather than
  through `siblingRedCheck`'s six-call-site signature (threading it would make an
  intermediate state uncompilable — the wedge, hit while removing it).
  **Isolation guarantees:** the post-edit content (derived by `applyEdit`, so all
  four gated write tools are modelled) goes to a temp file referenced by an
  `-overlay` JSON, `GOCACHE` is a temp dir, `GOFLAGS=-mod=readonly` forbids a
  `go.mod`/`go.sum` rewrite, and the command is ONE
  `go test -overlay … -run '^$' -count=1 ./...` — `go test` compiles test files too
  (a `go build`-only probe calls an overlay clean while a sibling `_test.go` is
  unbuildable) and links into the cache, whereas `go build -o <dir> ./...`
  additionally FAILS with "no main packages to build" on a library-only module.
  Nothing under the repository root is created, written or removed, asserted by a
  recursive pre/post snapshot across all three outcomes. No build-tag split:
  `-overlay` is portable and the process-group hang is handled by
  `exec.CommandContext` + `cmd.WaitDelay`. **The gated tool set is now a single
  source:** `var gatedWriteTools` in `main.go`, pinned against `applyEdit`'s switch,
  both `hooks.json` matchers, and `hooks/pre-tool-use.sh`'s `GATED_TOOLS`. **The log
  has a reader:** `speccraft-state build-repair-log` (on the `run()` seam) is
  reported by `/speccraft:spec:close` step 2 and is informational **by contract** —
  always exit 0, even on a read error — because a report that could fail the close
  would make honest multi-step repair look like failure and the rational response
  would be to avoid repair mode, putting the wedge back. **Policy:** this is the
  SECOND bypass class alongside `/speccraft:spec:override`, so
  `.speccraft/guardrails.md` names it with its bound, and that number is pinned to
  the compiled `buildRepairMaxEdits` bidirectionally by a test anchored on the
  carve-out SENTENCE rather than on a bare numeral.
