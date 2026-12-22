package main

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"gopkg.in/yaml.v3"
)

// lintWorkflowsCmd implements `speccraft-state lint-workflows [--report] <dir>`
// — spec 0056 AC1a (the prospective runner-pin policy) and AC1b (the
// fail-closed `runs-on` grammar).
//
// WHY A PARSER AND NOT A GREP. AC6a requires assertions about a workflow's
// trigger surface to be made "from parsed YAML". A grep cannot tell
// `paths-ignore` under `push` from the same word inside a step's shell script,
// and cannot resolve `runs-on: ${{ matrix.os }}` to the values it stands for.
// Both distinctions are load-bearing: the first decides whether a specs-only
// push skips the lint, the second decides whether an indirected pin is visible.
//
// WHY THIS IS NOT actionlint's JOB. actionlint validates `runs-on` against a
// known-label list and a compat map that are STATIC TABLES COMPILED INTO THE
// BINARY. A label stays "known" until someone cuts a release, so actionlint
// cannot detect that a configuration has been retired — measured at `main`
// while writing this spec, which is what withdrew the original claim that it
// would have caught `macos-14`. This check is therefore PROSPECTIVE: it does
// not know which labels are dead, it forbids the shape that can die. AC1a
// requires that limit to be stated in the tool's own output; see policyScope.
const policyScope = "prospective-only: this check does not detect runner retirement, " +
	"it forbids version-pinned labels because only a pinned label can be retired"

// versionSegment matches a dash-delimited segment that is purely a version
// number: `macos-14`, `ubuntu-22.04`, `windows-2022`. Deliberately NOT a bare
// digit search — `ubuntu-latest` has none, but `x64` would trip a naive `[0-9]`
// scan, and a `self-hosted, linux, x64` pool must stay allowed because those
// name a pool rather than an image version.
var versionSegment = regexp.MustCompile(`(^|-)[0-9]+(\.[0-9]+)*($|-)`)

// expressionRe matches a GitHub `${{ … }}` expression.
var expressionRe = regexp.MustCompile(`\$\{\{([^}]*)\}\}`)

// matrixRefRe extracts the key from `${{ matrix.os }}`.
var matrixRefRe = regexp.MustCompile(`^\s*matrix\.([A-Za-z_][A-Za-z0-9_-]*)\s*$`)

type lintFinding struct {
	file   string
	job    string
	detail string
}

func lintWorkflowsCmd(args []string, stdout, stderr io.Writer) int {
	report := false
	var dir string
	for _, a := range args {
		switch {
		case a == "--report":
			report = true
		case strings.HasPrefix(a, "-"):
			fmt.Fprintf(stderr, "lint-workflows: unknown flag %q\n", a)
			return 2
		default:
			if dir != "" {
				fmt.Fprintln(stderr, "lint-workflows: expected exactly one directory")
				return 2
			}
			dir = a
		}
	}
	if dir == "" {
		fmt.Fprintln(stderr, "lint-workflows: usage: lint-workflows [--report] <workflow-dir>")
		return 2
	}

	files, err := workflowFiles(dir)
	if err != nil {
		fmt.Fprintln(stderr, err)
		return 2
	}

	// policy_scope is emitted FIRST and unconditionally, so the confession AC1a
	// requires is present on a clean tree too. Pinning it to the diagnostic path
	// would mean the tool only ever admits its limit once it already has a
	// violation to explain, which is the wrong way round.
	if report {
		fmt.Fprintf(stdout, "policy_scope\t%s\n", policyScope)
	}

	var findings []lintFinding
	for _, f := range files {
		raw, err := os.ReadFile(f)
		if err != nil {
			fmt.Fprintln(stderr, err)
			return 2
		}
		lines := strings.Split(string(raw), "\n")
		base := filepath.Base(f)

		var doc yaml.Node
		if err := yaml.Unmarshal(raw, &doc); err != nil {
			// Fail closed: an unparseable workflow is reported, never skipped.
			// Under --report it is a hard error rather than a finding, because
			// the caller asked for FACTS and there are none to give — emitting
			// a partial report and exiting 0 would be the silent-success shape
			// AC2 forbids elsewhere in this spec.
			if report {
				fmt.Fprintf(stderr, "lint-workflows: %s: cannot parse as YAML: %v\n", base, err)
				return 2
			}
			findings = append(findings, lintFinding{
				file:   base,
				detail: fmt.Sprintf("unsupported: cannot parse as YAML: %v", err),
			})
			continue
		}
		root := documentRoot(&doc)
		if root == nil {
			continue
		}
		if report {
			fmt.Fprintf(stdout, "file\t%s\n", base)
			reportTriggers(stdout, root, base)
		}
		findings = append(findings, lintJobs(stdout, root, lines, base, report)...)
	}

	// --report is a pure REPORTER: it answers "what does this tree declare",
	// not "does it comply". The two are separate questions and separate exit
	// codes on purpose — a shell doing `facts="$(lint-workflows --report d)"`
	// under `set -e` would otherwise abort on a tree it successfully read, and
	// AC6a's rows need the facts from workflows that may legitimately carry a
	// justified pin. The policy verdict is the default invocation.
	if report {
		return 0
	}
	if len(findings) == 0 {
		return 0
	}
	fmt.Fprintf(stderr, "lint-workflows: %s\n", policyScope)
	for _, fi := range findings {
		if fi.job != "" {
			fmt.Fprintf(stderr, "%s: job %q: %s\n", fi.file, fi.job, fi.detail)
		} else {
			fmt.Fprintf(stderr, "%s: %s\n", fi.file, fi.detail)
		}
	}
	return 1
}

func workflowFiles(dir string) ([]string, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, fmt.Errorf("lint-workflows: %w", err)
	}
	var out []string
	for _, e := range entries {
		if e.IsDir() {
			continue
		}
		n := e.Name()
		if strings.HasSuffix(n, ".yml") || strings.HasSuffix(n, ".yaml") {
			out = append(out, filepath.Join(dir, n))
		}
	}
	sort.Strings(out)
	return out, nil
}

func documentRoot(doc *yaml.Node) *yaml.Node {
	if doc.Kind == yaml.DocumentNode && len(doc.Content) > 0 {
		return doc.Content[0]
	}
	if doc.Kind == yaml.MappingNode {
		return doc
	}
	return nil
}

// mapGet returns the value node for a key in a mapping.
//
// It matches the key by its literal source text as well as by a boolean
// resolution, because of the `on:` trap: YAML 1.1 resolves a bare `on` to the
// boolean true, and a parser applying that schema turns a workflow's trigger
// block into a key nothing can look up by name. Comparing both covers either
// resolution without depending on which one this yaml release picks.
func mapGet(n *yaml.Node, key string) *yaml.Node {
	if n == nil || n.Kind != yaml.MappingNode {
		return nil
	}
	for i := 0; i+1 < len(n.Content); i += 2 {
		k := n.Content[i]
		if k.Value == key {
			return n.Content[i+1]
		}
		if key == "on" && (k.Value == "true" || k.Tag == "!!bool") {
			return n.Content[i+1]
		}
	}
	return nil
}

// scalarList flattens a scalar-or-sequence-of-scalars into a slice. `branches:
// main` and `branches: [main]` mean the same thing and must report the same.
func scalarList(n *yaml.Node) []string {
	if n == nil {
		return nil
	}
	switch n.Kind {
	case yaml.ScalarNode:
		return []string{n.Value}
	case yaml.SequenceNode:
		var out []string
		for _, c := range n.Content {
			if c.Kind == yaml.ScalarNode {
				out = append(out, c.Value)
			}
		}
		return out
	}
	return nil
}

// reportTriggers emits the trigger facts AC6a asserts against. `paths_ignore`
// is searched over the WHOLE document rather than only under `on:`, because the
// requirement is that the lint workflow declares none "at any level" — a
// per-job or per-trigger one skips the run just as effectively.
func reportTriggers(stdout io.Writer, root *yaml.Node, base string) {
	on := mapGet(root, "on")
	reportBranchFact(stdout, "push_branches", base, mapGet(on, "push"))
	reportBranchFact(stdout, "pr_branches", base, mapGet(on, "pull_request"))

	if n := countKey(root, "paths-ignore"); n > 0 {
		fmt.Fprintf(stdout, "paths_ignore\t%s\t%d\n", base, n)
	} else {
		fmt.Fprintf(stdout, "paths_ignore\t%s\t(none)\n", base)
	}
}

// reportBranchFact distinguishes three states that a single "list the branches"
// fact would collapse. `(all)` — the trigger is present with no branch filter,
// i.e. EVERY branch — is a different fact from `(absent)`, no such trigger at
// all, and AC6a's feature-branch row turns on exactly that difference.
func reportBranchFact(stdout io.Writer, key, base string, trigger *yaml.Node) {
	if trigger == nil {
		fmt.Fprintf(stdout, "%s\t%s\t(absent)\n", key, base)
		return
	}
	b := scalarList(mapGet(trigger, "branches"))
	if len(b) == 0 {
		fmt.Fprintf(stdout, "%s\t%s\t(all)\n", key, base)
		return
	}
	fmt.Fprintf(stdout, "%s\t%s\t%s\n", key, base, strings.Join(b, ","))
}

// countKey counts occurrences of a mapping key anywhere in the tree.
func countKey(n *yaml.Node, key string) int {
	if n == nil {
		return 0
	}
	total := 0
	if n.Kind == yaml.MappingNode {
		for i := 0; i+1 < len(n.Content); i += 2 {
			if n.Content[i].Value == key {
				total++
			}
			total += countKey(n.Content[i+1], key)
		}
		return total
	}
	for _, c := range n.Content {
		total += countKey(c, key)
	}
	return total
}

func lintJobs(stdout io.Writer, root *yaml.Node, lines []string, base string, report bool) []lintFinding {
	jobs := mapGet(root, "jobs")
	if jobs == nil || jobs.Kind != yaml.MappingNode {
		return nil
	}
	var findings []lintFinding
	for i := 0; i+1 < len(jobs.Content); i += 2 {
		name := jobs.Content[i].Value
		job := jobs.Content[i+1]
		runsOnKey, runsOn := mapEntry(job, "runs-on")
		if runsOn == nil {
			continue
		}
		form, labels, ok := runsOnLabels(runsOn)
		if report {
			fmt.Fprintf(stdout, "job\t%s %s\n", base, name)
			fmt.Fprintf(stdout, "runs_on_form\t%s\n", form)
		}
		if !ok {
			findings = append(findings, lintFinding{
				file: base, job: name,
				detail: fmt.Sprintf("unsupported runs-on form %q: cannot determine the runner label", form),
			})
			continue
		}

		// Resolve each label, expanding a statically enumerable matrix
		// reference. An indirected pin is still a pin; leaving
		// `${{ matrix.os }}` unresolved would report a clean tree while
		// shipping `macos-14`.
		resolved, bad := resolveLabels(job, labels)
		if bad != "" {
			findings = append(findings, lintFinding{
				file: base, job: name,
				detail: fmt.Sprintf("unsupported runs-on expression %q: cannot determine the runner label", bad),
			})
			continue
		}

		for _, l := range resolved {
			if report {
				fmt.Fprintf(stdout, "runs_on_label\t%s\n", l)
			}
			if !isPinned(l) || justified(lines, runsOnKey) {
				continue
			}
			findings = append(findings, lintFinding{
				file: base, job: name,
				detail: fmt.Sprintf("version-pinned runner label %q with no justifying comment; "+
					"use a *-latest label, or state the reason in a comment on the runs-on line "+
					"or the line immediately above it", l),
			})
		}
	}
	return findings
}

// resolveLabels expands every label, returning the first unresolvable one so
// the caller can fail closed on it. A non-empty second return means "do not
// trust the first": a partially resolved job is reported, not scanned.
func resolveLabels(job *yaml.Node, labels []string) ([]string, string) {
	var out []string
	for _, l := range labels {
		if !expressionRe.MatchString(l) {
			out = append(out, l)
			continue
		}
		vals, ok := resolveMatrix(job, l)
		if !ok {
			return nil, l
		}
		out = append(out, vals...)
	}
	return out, ""
}

// mapEntry returns both the key node (for its line number) and the value node.
func mapEntry(n *yaml.Node, key string) (*yaml.Node, *yaml.Node) {
	if n == nil || n.Kind != yaml.MappingNode {
		return nil, nil
	}
	for i := 0; i+1 < len(n.Content); i += 2 {
		if n.Content[i].Value == key {
			return n.Content[i], n.Content[i+1]
		}
	}
	return nil, nil
}

// runsOnLabels discriminates the three legal `runs-on` shapes. The final return
// is the fail-closed signal: false means "this form was not understood", which
// the caller turns into a finding rather than a skip.
func runsOnLabels(n *yaml.Node) (string, []string, bool) {
	switch n.Kind {
	case yaml.ScalarNode:
		return "scalar", []string{n.Value}, true
	case yaml.SequenceNode:
		var out []string
		for _, c := range n.Content {
			if c.Kind != yaml.ScalarNode {
				return "sequence", nil, false
			}
			out = append(out, c.Value)
		}
		return "sequence", out, true
	case yaml.MappingNode:
		// The group/labels form. `group` alone names a pool and carries no
		// image version; `labels` is where a pinned label can hide.
		labels := scalarList(mapGet(n, "labels"))
		if mapGet(n, "group") == nil && len(labels) == 0 {
			return "mapping", nil, false
		}
		return "mapping", labels, true
	}
	return "unknown", nil, false
}

// resolveMatrix expands `${{ matrix.<key> }}` against a statically enumerated
// `strategy.matrix.<key>`. Anything else — a fromJSON, a computed include, a
// reference to a key the matrix does not define — returns false so the caller
// fails closed.
func resolveMatrix(job *yaml.Node, label string) ([]string, bool) {
	m := expressionRe.FindStringSubmatch(label)
	if m == nil {
		return nil, false
	}
	// The expression must be the WHOLE label. `prefix-${{ matrix.os }}` would
	// need string concatenation to resolve, and guessing is how a wrong answer
	// gets reported confidently.
	if strings.TrimSpace(expressionRe.ReplaceAllString(label, "")) != "" {
		return nil, false
	}
	ref := matrixRefRe.FindStringSubmatch(m[1])
	if ref == nil {
		return nil, false
	}
	vals := mapGet(mapGet(mapGet(job, "strategy"), "matrix"), ref[1])
	if vals == nil || vals.Kind != yaml.SequenceNode {
		return nil, false
	}
	var out []string
	for _, c := range vals.Content {
		if c.Kind != yaml.ScalarNode {
			return nil, false
		}
		out = append(out, c.Value)
	}
	if len(out) == 0 {
		return nil, false
	}
	return out, true
}

// isPinned is the policy. A `*-latest` label cannot be retired out from under a
// workflow, so it is always allowed; anything carrying a version segment can.
func isPinned(label string) bool {
	l := strings.TrimSpace(label)
	if l == "" {
		return false
	}
	if l == "latest" || strings.HasSuffix(l, "-latest") {
		return false
	}
	return versionSegment.MatchString(l)
}

// justified reports whether a pin carries its reason where a reader will see it:
// trailing the `runs-on:` line, or on the line IMMEDIATELY above it.
//
// The adjacency is the whole point. "Is there a comment anywhere in this job"
// would be satisfied by an unrelated comment three lines up, which launders a
// silent pin — so a justification two lines above is rejected, and that
// rejection is pinned by its own test in both the Go and the bats suite.
func justified(lines []string, key *yaml.Node) bool {
	if key == nil || key.Line < 1 || key.Line > len(lines) {
		return false
	}
	cur := lines[key.Line-1]
	if i := strings.Index(cur, "#"); i >= 0 && strings.TrimSpace(cur[i+1:]) != "" {
		return true
	}
	if key.Line >= 2 {
		prev := strings.TrimSpace(lines[key.Line-2])
		if strings.HasPrefix(prev, "#") && strings.TrimSpace(strings.TrimPrefix(prev, "#")) != "" {
			return true
		}
	}
	return false
}
