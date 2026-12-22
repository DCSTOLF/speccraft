package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Spec 0056 T2.f (AC1a, AC1b) — `speccraft-state lint-workflows`.
//
// Every case drives run() rather than lintWorkflowsCmd directly. That is the
// compile-stable seam: before the subcommand exists these cases fail at RUNTIME
// with "unknown subcommand", so the RED is observable without a build failure,
// and the override budget stays at 0. Calling the implementation function by
// name would make the RED a compile error, which reds the whole package and
// tells you nothing about behaviour.

func writeWorkflow(t *testing.T, dir, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o644); err != nil {
		t.Fatalf("write %s: %v", name, err)
	}
}

func runLint(t *testing.T, args ...string) (int, string, string) {
	t.Helper()
	var out, errb bytes.Buffer
	code := run(args, &out, &errb)
	return code, out.String(), errb.String()
}

func TestLintWorkflowsRunsOnForms(t *testing.T) {
	cases := []struct {
		name string
		body string
		// wantViolation: the policy pass must exit non-zero.
		wantViolation bool
		// wantForm: the --report value for runs_on_form.
		wantForm string
		// wantUnsupported: the finding must name itself as unreadable rather
		// than as a pin, because the two have different remedies.
		wantUnsupported bool
	}{
		{
			name: "scalar unpinned",
			body: "name: a\non: push\njobs:\n  unit:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n",
			wantForm: "scalar",
		},
		{
			name:          "scalar pinned without justification",
			body:          "name: a\non: push\njobs:\n  build:\n    runs-on: macos-14\n    steps:\n      - run: true\n",
			wantViolation: true,
			wantForm:      "scalar",
		},
		{
			name:     "scalar pinned with justification immediately above",
			body:     "name: a\non: push\njobs:\n  build:\n    # pinned deliberately: toolchain gap\n    runs-on: macos-14\n    steps:\n      - run: true\n",
			wantForm: "scalar",
		},
		{
			name:     "scalar pinned with trailing justification",
			body:     "name: a\non: push\njobs:\n  build:\n    runs-on: macos-14  # pinned deliberately: toolchain gap\n    steps:\n      - run: true\n",
			wantForm: "scalar",
		},
		{
			// The discriminating negative: adjacency is the rule, so a comment
			// one line further away must NOT launder the pin.
			name:          "scalar pinned with justification two lines above",
			body:          "name: a\non: push\njobs:\n  build:\n    # pinned deliberately: too far to be the reason\n    timeout-minutes: 10\n    runs-on: macos-14\n    steps:\n      - run: true\n",
			wantViolation: true,
			wantForm:      "scalar",
		},
		{
			name:          "sequence with a pinned member",
			body:          "name: a\non: push\njobs:\n  big:\n    runs-on: [self-hosted, macos-14]\n    steps:\n      - run: true\n",
			wantViolation: true,
			wantForm:      "sequence",
		},
		{
			// self-hosted names a pool, not an image version, and must not be
			// read as pinned just because a naive digit scan finds "64".
			name:     "sequence of pool labels only",
			body:     "name: a\non: push\njobs:\n  big:\n    runs-on: [self-hosted, linux, x64]\n    steps:\n      - run: true\n",
			wantForm: "sequence",
		},
		{
			name:          "group and labels mapping with a pinned label",
			body:          "name: a\non: push\njobs:\n  grouped:\n    runs-on:\n      group: g\n      labels: [macos-14]\n    steps:\n      - run: true\n",
			wantViolation: true,
			wantForm:      "mapping",
		},
		{
			name:     "group mapping with no labels",
			body:     "name: a\non: push\njobs:\n  grouped:\n    runs-on:\n      group: g\n    steps:\n      - run: true\n",
			wantForm: "mapping",
		},
		{
			name:          "statically enumerated matrix with a pinned value",
			body:          "name: a\non: push\njobs:\n  spread:\n    strategy:\n      matrix:\n        os: [ubuntu-latest, macos-14]\n    runs-on: ${{ matrix.os }}\n    steps:\n      - run: true\n",
			wantViolation: true,
			wantForm:      "scalar",
		},
		{
			name:     "statically enumerated matrix with only latest values",
			body:     "name: a\non: push\njobs:\n  spread:\n    strategy:\n      matrix:\n        os: [ubuntu-latest, windows-latest]\n    runs-on: ${{ matrix.os }}\n    steps:\n      - run: true\n",
			wantForm: "scalar",
		},
		{
			// FAIL CLOSED. A dynamic runner cannot be resolved, and reporting
			// "0 pins" for a workflow nobody read is the false confidence this
			// whole check exists to remove.
			name:            "dynamic expression cannot be resolved",
			body:            "name: a\non: push\njobs:\n  weird:\n    runs-on: ${{ fromJSON(needs.pick.outputs.runner) }}\n    steps:\n      - run: true\n",
			wantViolation:   true,
			wantForm:        "scalar",
			wantUnsupported: true,
		},
		{
			// A matrix reference whose key the matrix does not define is just
			// as unreadable as a fromJSON, and must not silently pass.
			name:            "matrix reference to an undefined key",
			body:            "name: a\non: push\njobs:\n  spread:\n    strategy:\n      matrix:\n        platform: [ubuntu-latest]\n    runs-on: ${{ matrix.os }}\n    steps:\n      - run: true\n",
			wantViolation:   true,
			wantForm:        "scalar",
			wantUnsupported: true,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			writeWorkflow(t, dir, "w.yml", tc.body)

			code, _, errOut := runLint(t, "lint-workflows", dir)
			if tc.wantViolation && code == 0 {
				t.Fatalf("expected a violation, got exit 0\nstderr: %s", errOut)
			}
			if !tc.wantViolation && code != 0 {
				t.Fatalf("expected clean, got exit %d\nstderr: %s", code, errOut)
			}
			if tc.wantUnsupported && !strings.Contains(errOut, "unsupported") {
				t.Fatalf("an unreadable form must name itself unsupported, got:\n%s", errOut)
			}
			if tc.wantViolation && !tc.wantUnsupported && strings.Contains(errOut, "unsupported") {
				t.Fatalf("a readable pin must not be reported as unsupported, got:\n%s", errOut)
			}

			rcode, rout, rerr := runLint(t, "lint-workflows", "--report", dir)
			if rcode != 0 {
				t.Fatalf("--report must not fail on a readable tree: exit %d\n%s", rcode, rerr)
			}
			if tc.wantForm != "" && !strings.Contains(rout, "runs_on_form\t"+tc.wantForm+"\n") {
				t.Fatalf("expected runs_on_form %q in report:\n%s", tc.wantForm, rout)
			}
		})
	}
}

// AC1a's honesty obligation. Asserted against --report so it holds on a clean
// tree: a confession that only appears alongside a violation is not a stated
// limit, it is an error message.
func TestLintWorkflowsReportStatesItsScope(t *testing.T) {
	dir := t.TempDir()
	writeWorkflow(t, dir, "w.yml",
		"name: a\non: push\njobs:\n  unit:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n")

	code, out, errOut := runLint(t, "lint-workflows", "--report", dir)
	if code != 0 {
		t.Fatalf("exit %d\n%s", code, errOut)
	}
	if !strings.HasPrefix(out, "policy_scope\t") {
		t.Fatalf("policy_scope must be the first line of the report, got:\n%s", out)
	}
	low := strings.ToLower(out)
	if !strings.Contains(low, "retirement") || !strings.Contains(low, "does not") {
		t.Fatalf("the report must state that it does NOT detect retirement, got:\n%s", out)
	}
}

// AC6a's trigger facts come from the same parser. `paths-ignore` is counted
// anywhere in the document, because a per-job or per-trigger one skips the run
// just as effectively as one under `push`.
func TestLintWorkflowsReportsTriggerSurface(t *testing.T) {
	cases := []struct {
		name string
		body string
		want []string
	}{
		{
			name: "push to all branches and pr to main",
			body: "name: a\non:\n  push:\n  pull_request:\n    branches: [main]\njobs:\n  u:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n",
			want: []string{"push_branches\tw.yml\t(all)", "pr_branches\tw.yml\tmain", "paths_ignore\tw.yml\t(none)"},
		},
		{
			name: "push restricted to main",
			body: "name: a\non:\n  push:\n    branches: [main]\njobs:\n  u:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n",
			want: []string{"push_branches\tw.yml\tmain", "pr_branches\tw.yml\t(absent)"},
		},
		{
			name: "paths-ignore is counted",
			body: "name: a\non:\n  push:\n    paths-ignore: ['specs/**']\njobs:\n  u:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n",
			want: []string{"paths_ignore\tw.yml\t1"},
		},
	}
	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			writeWorkflow(t, dir, "w.yml", tc.body)
			code, out, errOut := runLint(t, "lint-workflows", "--report", dir)
			if code != 0 {
				t.Fatalf("exit %d\n%s", code, errOut)
			}
			for _, w := range tc.want {
				if !strings.Contains(out, w) {
					t.Fatalf("expected %q in report:\n%s", w, out)
				}
			}
		})
	}
}

// The shipped workflows are a regression floor, not a discovery: zero of this
// repo's runs-on values are pinned today.
func TestLintWorkflowsAcceptsTheShippedWorkflows(t *testing.T) {
	code, _, errOut := runLint(t, "lint-workflows", filepath.Join("..", "..", "..", ".github", "workflows"))
	if code != 0 {
		t.Fatalf("the shipped workflows must satisfy the policy: exit %d\n%s", code, errOut)
	}
}

func TestLintWorkflowsUsageErrors(t *testing.T) {
	if code, _, _ := runLint(t, "lint-workflows"); code == 0 {
		t.Fatal("a missing directory argument must not succeed")
	}
	if code, _, _ := runLint(t, "lint-workflows", "--nope", "x"); code == 0 {
		t.Fatal("an unknown flag must not succeed")
	}
	if code, _, _ := runLint(t, "lint-workflows", filepath.Join(t.TempDir(), "absent")); code == 0 {
		t.Fatal("an unreadable directory must not succeed")
	}
}
