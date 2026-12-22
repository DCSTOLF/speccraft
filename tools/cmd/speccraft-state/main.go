package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/dcstolf/speccraft/tools/internal/speccraft"
)

const version = "1.19.0"

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

// run is the testable entrypoint. Returns the exit code.
func run(args []string, stdout, stderr io.Writer) int {
	if len(args) < 1 {
		usage(stderr)
		return 1
	}

	switch args[0] {
	case "--version", "-v":
		fmt.Fprintln(stdout, version)
		return 0

	case "find-root":
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintln(stdout, root)
		return 0

	case "plugin-root":
		// Resolve the plugin's own install directory (spec 0030). Command docs
		// call this instead of dereferencing $CLAUDE_PLUGIN_ROOT, which is not
		// reliably exported to slash-command bash. speccraft-state is reachable
		// via the plugin's bin/ on PATH.
		pluginRoot, err := speccraft.ResolvePluginRoot()
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintln(stdout, pluginRoot)
		return 0

	case "init":
		// Sanctioned creation path for .speccraft/state.json (spec 0012).
		// Idempotent: if state.json already exists, succeed silently.
		// Resolves repo root by walking up from CWD to a directory
		// containing .speccraft/.
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		if err := speccraft.InitState(root); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "get":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state get <field>")
			return 1
		}
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return doGet(root, args[1], stdout, stderr)

	case "set":
		if len(args) < 3 {
			fmt.Fprintln(stderr, "usage: speccraft-state set <field> <value>")
			return 1
		}
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return doSet(root, args[1], args[2], stderr)

	case "rust-baseline":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state rust-baseline append <json-array>")
			return 1
		}
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return doRustBaseline(root, args[1:], stdout, stderr)

	case "track-edit":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state track-edit <file>")
			return 1
		}
		root, err := speccraft.FindRoot("")
		if err != nil {
			return 0
		}
		if err := speccraft.TrackEdit(root, args[1]); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "reset-session":
		root, err := speccraft.FindRoot("")
		if err != nil {
			return 0
		}
		if err := speccraft.ResetSession(root); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "tasks-done-pct":
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stdout, "0")
			return 0
		}
		pct, err := speccraft.TasksDonePct(root)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintln(stdout, pct)
		return 0

	case "tasks-verify":
		// Spec 0047: structural + predicate oracle over a tasks.md. Read-only.
		var tvPath string
		tvRun := false
		for _, a := range args[1:] {
			switch {
			case a == "--run":
				tvRun = true
			case a == "--help" || a == "-h":
				tasksVerifyUsage(stdout)
				return 0
			case tvPath == "":
				tvPath = a
			default:
				// A silently ignored second path meant a typo'd invocation
				// reported clean. Refuse it.
				fmt.Fprintf(stderr, "tasks-verify: unexpected argument %q\n", a)
				tasksVerifyUsage(stderr)
				return 2
			}
		}
		if tvPath == "" {
			tasksVerifyUsage(stderr)
			return 2
		}
		return tasksVerify(tvPath, tvRun, stdout, stderr)

	case "lint-workflows":
		// Spec 0056 AC1a/AC1b: the prospective runner-pin policy and the
		// fail-closed runs-on grammar, over a workflow directory. Read-only.
		// Argument parsing lives in the command so this arm stays a dispatch.
		return lintWorkflowsCmd(args[1:], stdout, stderr)

	case "detect-stack":
		// Spec 0034: surface the host repo's primary language + effective suite
		// test command + test-file globs as a versioned JSON envelope. Exit 0 for
		// any resolvable root INCLUDING "unknown"; non-zero only when no
		// .speccraft/ root resolves (run outside a repo).
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		cfg := speccraft.ReadConfig(root)
		st := speccraft.DetectStack(root, cfg)
		patterns := st.TestPatterns
		if patterns == nil {
			patterns = []string{}
		}
		env := struct {
			Schema       int      `json:"schema"`
			Language     string   `json:"language"`
			TestCommand  string   `json:"test_command"`
			TestPatterns []string `json:"test_patterns"`
			InlineTests  bool     `json:"inline_tests"`
		}{1, st.Language, st.TestCommand, patterns, st.InlineTests}
		out, _ := json.Marshal(env)
		fmt.Fprintln(stdout, string(out))
		return 0

	case "test-command":
		// Spec 0034: the effective host-repo test command (conventions.md marker
		// wins over detection). Emit verbatim (data, not shell); exit non-zero and
		// print nothing when no command resolves, so callers can branch.
		root, err := speccraft.FindRoot("")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		cfg := speccraft.ReadConfig(root)
		cmd, ok := effectiveTestCommand(root, cfg)
		if !ok {
			fmt.Fprintln(stderr, "no test command resolved (unknown stack and no conventions.md marker)")
			return 1
		}
		fmt.Fprintln(stdout, cmd)
		return 0

	case "review-snapshot":
		// Spec 0035 AC1: `review-snapshot write <spec-dir>` copies spec.md to
		// review-snapshot.md and prints the sha256 of the raw spec.md bytes.
		if len(args) < 3 || args[1] != "write" {
			fmt.Fprintln(stderr, "usage: speccraft-state review-snapshot write <spec-dir>")
			return 1
		}
		fp, err := speccraft.WriteReviewSnapshot(args[2])
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintln(stdout, fp)
		return 0

	case "review-diff":
		// Spec 0035 AC3: emit the versioned review envelope. Read-only exits 0
		// whenever spec.md resolves (incl. no-snapshot and closed specs); non-zero
		// only when spec.md or a present snapshot is unreadable. --promote is the
		// one exception: refused (non-zero, writes nothing) on a closed spec.
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state review-diff <spec-dir> [--promote]")
			return 1
		}
		specDir := args[1]
		promote := false
		for _, a := range args[2:] {
			if a == "--promote" {
				promote = true
			}
		}
		if promote && specStatusIsClosed(specDir) {
			fmt.Fprintln(stderr, "review-diff: refusing --promote on a closed spec")
			return 1
		}
		env, err := speccraft.ReviewDiff(specDir, promote)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		out, _ := json.Marshal(env)
		fmt.Fprintln(stdout, string(out))
		return 0

	case "review-commit":
		// Spec 0035 AC2: atomically rewrite <review-file> carrying exactly one
		// reviewed_sha256 line, called by the command after the review workflow
		// completes. Single atomic commit (temp + rename) via WriteReviewFile.
		if len(args) < 3 {
			fmt.Fprintln(stderr, "usage: speccraft-state review-commit <review-file> <fingerprint>")
			return 1
		}
		reviewFile := args[1]
		body, err := os.ReadFile(reviewFile)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		if err := speccraft.WriteReviewFile(reviewFile, body, args[2]); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "effective-revision":
		// Spec 0036 AC2: print the reconciled Effective revision of <spec-dir>.
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state effective-revision <spec-dir>")
			return 1
		}
		st, err := speccraft.ComputeRevisionState(args[1])
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintln(stdout, st.Effective)
		return 0

	case "build-repair-log":
		// Spec 0048 AC17: report the session's build-repair log. Read-only and
		// always exit 0 — informational, never a gate (see buildrepair_log.go).
		root, err := speccraft.FindRoot(".")
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return buildRepairLogCmd(root, stdout, stderr)

	case "set-status":
		// Spec 0036 AC8/AC9: the sanctioned status writer (enum-validated,
		// refuses an already-closed artifact, byte-safe). Spec 0049 moved the
		// argument parsing — and the no-`--kind` default — into setStatusCmd.
		return setStatusCmd(args[1:], stderr)

	case "set-revision":
		// Spec 0036 AC9/AC14/§C: the sanctioned, monotonic-forward revision writer.
		if len(args) < 3 {
			fmt.Fprintln(stderr, "usage: speccraft-state set-revision <spec.md> <N>")
			return 1
		}
		n, ok := parseUintArg(args[2])
		if !ok {
			fmt.Fprintln(stderr, "set-revision: invalid revision "+args[2]+" (want a uint64)")
			return 1
		}
		if err := speccraft.SetRevision(args[1], n); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "reconcile-revision":
		// Spec 0036 AC5: heal the live counter forward to Effective (no-op when it
		// already leads; SetRevision's monotonic skip-write makes this idempotent).
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state reconcile-revision <spec-dir>")
			return 1
		}
		st, err := speccraft.ComputeRevisionState(args[1])
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		if err := speccraft.SetRevision(args[1]+"/spec.md", st.Effective); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "archive-artifact":
		// Spec 0036 AC3/AC4: no-clobber archive of a disposable artifact to the
		// caller-computed (self-healed) ordinal. spec.md is never archived.
		if len(args) < 4 {
			fmt.Fprintln(stderr, "usage: speccraft-state archive-artifact <spec-dir> <kind> <ordinal>")
			return 1
		}
		ord, ok := parseUintArg(args[3])
		if !ok {
			fmt.Fprintln(stderr, "archive-artifact: invalid ordinal "+args[3])
			return 1
		}
		if err := moveArtifactNoReplace(args[1], args[2], ord); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0

	case "list-members":
		return listMembers(stdout, stderr)

	case "config-kind":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state config-kind <dir>")
			return 1
		}
		return configKind(args[1], stdout, stderr)

	case "find-workspace-root":
		return findWorkspaceRoot(stdout, stderr)

	case "get-status":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state get-status <spec-ref>")
			return 1
		}
		return getStatus(args[1], stdout, stderr)

	case "get-frontmatter":
		if len(args) < 3 {
			fmt.Fprintln(stderr, "usage: speccraft-state get-frontmatter <spec.md> <key>")
			return 1
		}
		return getFrontmatter(args[1], args[2], stdout, stderr)

	case "ledger-set":
		if len(args) < 5 {
			fmt.Fprintln(stderr, "usage: speccraft-state ledger-set <design-id> <member-path> <field> <value>")
			return 1
		}
		return ledgerSetCmd(args[1], args[2], args[3], args[4], stdout, stderr)

	case "reconcile":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state reconcile <design-id>")
			return 1
		}
		return reconcileCmd(args[1], stdout, stderr)

	case "design-fingerprint":
		// Spec 0050 AC11: the sha256 that commands/sync.lib.sh used to compute with
		// GNU-only `sha256sum`. Exposing the value Go already computes for
		// `ledger-archive --expect` keeps one implementation, not two.
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state design-fingerprint <design>")
			return 1
		}
		return designFingerprintCmd(args[1], stdout, stderr)

	case "ledger-get":
		// Spec 0043 AC2: raw-dump oracle for the stored ledger pointer fields.
		filter := ""
		if len(args) >= 2 {
			filter = args[1]
		}
		return ledgerGetCmd(filter, stdout, stderr)

	case "ledger-archive":
		// Spec 0044: archive a done design's rows out of the live ledger.
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state ledger-archive <design> [--expect <fingerprint>]")
			return 1
		}
		expect, hasExpect := "", false
		for i := 2; i < len(args); i++ {
			if args[i] == "--expect" && i+1 < len(args) {
				expect, hasExpect = args[i+1], true
				i++
			}
		}
		return ledgerArchiveCmd(args[1], expect, hasExpect, stdout, stderr)

	default:
		fmt.Fprintf(stderr, "unknown subcommand: %s\n", args[0])
		usage(stderr)
		return 1
	}
}

func doGet(root, field string, stdout, stderr io.Writer) int {
	switch field {
	case "rust_test_baseline":
		ids, err := speccraft.GetRustBaseline(root)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		out, _ := json.Marshal(ids)
		fmt.Fprintln(stdout, string(out))
		return 0
	case "rust_gate_fingerprint":
		fp, err := speccraft.GetRustFingerprint(root)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		if fp == "" {
			fmt.Fprintln(stdout, "null")
		} else {
			fmt.Fprintln(stdout, fp)
		}
		return 0
	default:
		val, err := speccraft.GetField(root, field)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		if val == "" {
			fmt.Fprintln(stdout, "null")
		} else {
			fmt.Fprintln(stdout, val)
		}
		return 0
	}
}

func doSet(root, field, value string, stderr io.Writer) int {
	switch field {
	case "rust_test_baseline":
		var ids []string
		if err := json.Unmarshal([]byte(value), &ids); err != nil {
			fmt.Fprintf(stderr, "set rust_test_baseline: invalid json array: %v\n", err)
			return 1
		}
		if err := speccraft.SetRustBaseline(root, ids); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0
	case "rust_gate_fingerprint":
		if err := speccraft.SetRustFingerprint(root, strings.TrimSpace(value)); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0
	default:
		if err := speccraft.SetField(root, field, value); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0
	}
}

func doRustBaseline(root string, args []string, stdout, stderr io.Writer) int {
	switch args[0] {
	case "append":
		if len(args) < 2 {
			fmt.Fprintln(stderr, "usage: speccraft-state rust-baseline append <json-array>")
			return 1
		}
		var ids []string
		if err := json.Unmarshal([]byte(args[1]), &ids); err != nil {
			fmt.Fprintf(stderr, "rust-baseline append: invalid json array: %v\n", err)
			return 1
		}
		if err := speccraft.AppendRustBaseline(root, ids); err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		return 0
	case "recapture":
		count, err := speccraft.RecaptureRustBaseline(root)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 1
		}
		fmt.Fprintf(stdout, "recaptured: %d tests\n", count)
		return 0
	default:
		fmt.Fprintf(stderr, "rust-baseline: unknown action %q\n", args[0])
		return 1
	}
}

// specStatusIsClosed reports whether <specDir>/spec.md declares status: closed in
// its YAML frontmatter. Used to refuse `review-diff --promote` on a closed spec
// (spec 0035 AC3), honoring closed-spec immutability. Unreadable spec.md → not
// closed (ReviewDiff surfaces the read error).
func specStatusIsClosed(specDir string) bool {
	b, err := os.ReadFile(specDir + "/spec.md")
	if err != nil {
		return false
	}
	inFrontmatter := false
	for _, ln := range strings.Split(string(b), "\n") {
		t := strings.TrimSpace(ln)
		if t == "---" {
			if !inFrontmatter {
				inFrontmatter = true
				continue
			}
			break // end of frontmatter block
		}
		if inFrontmatter && strings.HasPrefix(t, "status:") {
			v := strings.Trim(strings.TrimSpace(strings.TrimPrefix(t, "status:")), `"'`)
			return v == "closed"
		}
	}
	return false
}

// parseUintArg parses a base-10 uint64 CLI argument with an explicit overflow
// guard. Non-digit (incl. a leading '-'), empty, or over-domain input ⇒ ok=false,
// so set-revision rejects negative / non-integer / over-uint64 values (AC14)
// without needing a strconv import in this file.
func parseUintArg(s string) (uint64, bool) {
	if s == "" {
		return 0, false
	}
	var n uint64
	const maxU64 = ^uint64(0)
	for _, c := range s {
		if c < '0' || c > '9' {
			return 0, false
		}
		d := uint64(c - '0')
		if n > (maxU64-d)/10 {
			return 0, false // would overflow uint64
		}
		n = n*10 + d
	}
	return n, true
}

func usage(w io.Writer) {
	fmt.Fprintln(w, `speccraft-state — speccraft runtime state helper

Usage:
  speccraft-state find-root              Find repo root (dir with .speccraft/)
  speccraft-state plugin-root            Resolve the plugin's own install dir
  speccraft-state init                   Create empty state.json if absent (idempotent)
  speccraft-state get <field>            Read a field from state.json
  speccraft-state set <field> <value>    Write a field to state.json
  speccraft-state rust-baseline append <json-array>
                                          Merge IDs into rust_test_baseline (deduped, sorted)
  speccraft-state track-edit <file>      Record a file edit in the session
  speccraft-state reset-session          Clear session.* fields (SessionStart)
  speccraft-state tasks-done-pct         % of [x] tasks in active spec's tasks.md
  speccraft-state detect-stack           Detect repo language + test command (JSON)
  speccraft-state test-command           Print the effective host-repo test command
  speccraft-state review-snapshot write <spec-dir>
                                          Snapshot spec.md → review-snapshot.md; print its sha256 (spec 0035)
  speccraft-state review-diff <spec-dir> [--promote]
                                          Emit the review diff envelope; --promote freezes the new snapshot (spec 0035)
  speccraft-state effective-revision <spec-dir>
                                          Print the reconciled Effective revision (spec 0036)
  speccraft-state set-status <spec.md> <status>
                                          Sanctioned byte-safe status writer; refuses a closed spec (spec 0036)
  speccraft-state set-revision <spec.md> <N>
                                          Sanctioned monotonic-forward revision writer (spec 0036)
  speccraft-state reconcile-revision <spec-dir>
                                          Heal the revision counter forward to Effective (spec 0036)
  speccraft-state archive-artifact <spec-dir> <kind> <ordinal>
                                          No-clobber archive of review/plan/tasks to <kind>-r<ordinal>.md (spec 0036)
  speccraft-state list-members           List workspace members from workspace.yml as <present|missing>\t<path> (spec 0037)
  speccraft-state get-status <spec-ref>  Print a spec's status; resolves specs/ then specs/.archive/ (spec 0037)
  speccraft-state get-frontmatter <spec.md> <key>
                                          Print a spec.md frontmatter field value (spec 0037)
  speccraft-state ledger-set <design-id> <member-path> <field> <value>
                                          Upsert a member field in the workspace ledger.md (spec 0038)
  speccraft-state reconcile <design-id>  Roll up a design's member spec statuses (spec 0038)
  speccraft-state ledger-get [<design>]  Dump raw stored ledger rows as <design>\t<member>\t<spec>\t<last_completed_phase>\t<in_flight>\t<blocked> (spec 0043)
  speccraft-state ledger-archive <design> [--expect <fp>]
                                          Archive a done design's rows to ledger.archive.md (spec 0044)
  speccraft-state design-fingerprint <design>
                                          sha256 of a design's reconcile output — the --expect value (spec 0050)
  speccraft-state config-kind <dir>      Print the strict config kind of <dir> (repo|workspace) (spec 0042)
  speccraft-state find-workspace-root    Print the nearest workspace-root ancestor of cwd (spec 0042)
  speccraft-state tasks-verify <tasks.md> [--run]
                                          Mechanical task-completion oracle; 0 clean / 1 violations / 2 malformed (spec 0047)
  speccraft-state review-commit <spec-dir> <fingerprint>
                                          Record the reviewed fingerprint in spec.md (spec 0035)
  speccraft-state build-repair-log       Report edits admitted while the build was broken (spec 0048)
  speccraft-state lint-workflows [--report] <dir>
                                          Prospective runner-pin policy + fail-closed runs-on grammar (spec 0056)
  speccraft-state --version              Print version`)
}
