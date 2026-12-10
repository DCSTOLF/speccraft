#!/usr/bin/env bats
# Spec 0054 Phase C — the codex-plugin adapter.
#
# Shape follows tests/hooks/spec-review-dispatch.bats (same lib under test):
# PLUGIN_DIR from BATS_TEST_FILENAME, ./bin FIRST on PATH, every derived path
# assigned in setup().
#
# This file starts with review_with_deadline (AC10), which bounds every single
# companion invocation. The JOB deadline is a different thing — AC6a's cancel
# path — because killing the local caller does not stop a Codex turn.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  # The adapter moved to a sibling lib at step 28. Every static guard below
  # scans BOTH files: pointed at review.lib.sh alone they passed VACUOUSLY
  # after the extraction, because the code they forbid had moved out from
  # under them. A guard that cannot see its subject is worse than no guard.
  CODEX_LIB="$PLUGIN_DIR/commands/spec/review-codex.lib.sh"
  STUB_NODE="$PLUGIN_DIR/tests/hooks/stubs/stub-node.sh"
  # The cwd-KEYED sibling (T38). Two stubs, deliberately: STUB_NODE answers
  # `status` from any directory, so it cannot reproduce the cwd-keyed failure
  # at all, and a test that needs the failure must use this one.
  CWD_KEYED_NODE="$PLUGIN_DIR/tests/hooks/stubs/cwd-keyed-node.sh"
  CODEX_FIX="$PLUGIN_DIR/tests/hooks/fixtures/review-dispatch/codex"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_DIR"
}

# Assert a helper failed for ITS OWN reason, not on a bare "command not found"
# that a typo would also satisfy.
assert_named_failure() {
  local pattern="$1"
  [ "$status" -ne 0 ] || {
    echo "expected non-zero exit, got 0; output: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF -- "$pattern" || {
    echo "expected output to name '$pattern'; got: $output" >&2
    return 1
  }
}

# assert_line / refute_line — LINE-EXACT assertions over $output.
#
# Both spelled with grep -qxF plus an explicit branch, never `grep -qvx`: -v
# inverts PER LINE, so `grep -qvx needle` succeeds whenever ANY line differs
# from the needle, which is true of essentially every multi-line output and
# makes the assertion inert. A bare `! grep -q ...` is no better as a
# non-final statement under `set -e`.
assert_line() {
  printf '%s\n' "$output" | grep -qxF -- "$1" || {
    echo "expected a line exactly '$1'; got:" >&2
    printf '%s\n' "$output" >&2
    return 1
  }
}

refute_line() {
  if printf '%s\n' "$output" | grep -qxF -- "$1"; then
    echo "did not expect a line exactly '$1'; got:" >&2
    printf '%s\n' "$output" >&2
    return 1
  fi
  return 0
}

# count_procs — how many processes currently run EXACTLY this command line.
# Matched whole-line against `ps -eo args=` rather than with `pkill -f`, which
# would also match this very test's own argv and so could never be trusted.
count_procs() {
  ps -eo args= | awk -v want="$1" '$0 == want' | wc -l | awk '{print $1}'
}

# ---------------------------------------------------------------------------
# AC10 — review_with_deadline
# ---------------------------------------------------------------------------

@test "review_with_deadline returns 124 when the deadline expires" {
  source "$LIB"
  run review_with_deadline 1 sleep 30
  [ "$status" -eq 124 ]
}

@test "review_with_deadline returns 124 within 5 s on a 30 s sleeper" {
  source "$LIB"
  local t0 t1
  t0=$(date +%s)
  run review_with_deadline 1 sleep 30
  t1=$(date +%s)
  [ "$status" -eq 124 ]
  # Wall-clock bound on the HARNESS only. It must not outlive the deadline by
  # anything like the command's own 30 s, which is what a missing kill looks
  # like from outside.
  [ "$((t1 - t0))" -lt 5 ]
}

@test "review_with_deadline leaves no process from the killed tree alive" {
  source "$LIB"
  # A marker argv unique to this test, so the count cannot collide with any
  # other sleeper on a busy CI box.
  # The `exec` wrapper is not decoration, and a bare `sleep 2531` will not do.
  # bats captures output through a pipe and holds fd 3 for its TAP stream; a
  # surviving orphan inherits both and bats then blocks forever, so a
  # regression in the kill path HANGS the suite instead of failing it. A bare
  # sleep cannot redirect its own descriptors, hence the shell that closes them
  # and then `exec`s — which keeps this a single direct child of the subshell,
  # exactly what this row means to test. Verified: with the kill recursion
  # removed, this row now reports a clean failure instead of wedging.
  local marker="sleep 2531"
  [ "$(count_procs "$marker")" -eq 0 ]
  run review_with_deadline 1 sh -c 'exec 3>&- >/dev/null 2>&1; exec sleep 2531' 3>&-
  [ "$status" -eq 124 ]
  sleep 1
  [ "$(count_procs "$marker")" -eq 0 ]
}

@test "review_with_deadline kills the whole descendant tree, not just the job it launched" {
  source "$LIB"
  # The command is a shell that spawns GRANDCHILDREN. Killing only the direct
  # child leaves these behind, which is the defect this row exists for.
  #
  # `3>&-` plus the inner `exec` is what makes a regression FAIL rather than
  # HANG. bats holds fd 3 for its TAP stream and blocks until every inheritor
  # closes it, so an orphan that outlives the subshell wedges the whole suite.
  # Closing stdout/stderr alone is NOT enough — that was the first attempt, and
  # it still hung, because fd 3 was the handle being held.
  local marker="sleep 2532"
  [ "$(count_procs "$marker")" -eq 0 ]
  run review_with_deadline 1 sh -c 'exec 3>&- >/dev/null 2>&1; sleep 2532 & sleep 2532 & sleep 2532' 3>&-
  [ "$status" -eq 124 ]
  sleep 1
  [ "$(count_procs "$marker")" -eq 0 ]
}

@test "review_with_deadline returns the command's own status when it finishes first" {
  source "$LIB"
  run review_with_deadline 5 true
  [ "$status" -eq 0 ]
}

@test "review_with_deadline preserves a non-zero command status" {
  source "$LIB"
  # 7, not 1: a function that collapsed every failure to 1 would pass a
  # 1-valued assertion while losing the companion's real exit code, and this
  # spec classifies on that exact code.
  run review_with_deadline 5 sh -c 'exit 7'
  [ "$status" -eq 7 ]
}

@test "review_with_deadline preserves a non-zero status with errexit ACTIVE" {
  # bats's `run` turns errexit OFF, so the plain status rows above cannot see
  # this defect at all: they passed with the subshell's `set +e` deleted. But
  # the .md command bodies source this lib and inherit its `set -euo pipefail`,
  # and under errexit the subshell aborts the instant the command exits
  # non-zero — before the status can be recorded — so every failing reviewer
  # would be reported as a timeout. This row runs the function the way
  # production does.
  # No `|| ...` guard here, deliberately. Appending one suspends errexit for
  # the whole left-hand side — nested functions and subshells included — so a
  # `|| printf` version of this row ALSO passed with the guard deleted. With no
  # guard, errexit is genuinely live and the function's return becomes the
  # shell's exit status, which is precisely what the command body sees.
  #
  # Correct lib: the status file is written, so 7 propagates.
  # Guard deleted: the subshell dies before writing it, the poll waits out the
  # full deadline, and 7 silently becomes 124 — a failure reported as a timeout.
  run bash -c "source '$LIB'; review_with_deadline 5 sh -c 'exit 7'"
  [ "$status" -eq 7 ]

  command -v zsh >/dev/null 2>&1 || { echo "zsh required — never silent-skip (see ci.yml)"; false; }
  run zsh -c "source '$LIB'; review_with_deadline 5 sh -c 'exit 7'"
  [ "$status" -eq 7 ]
}

@test "review_with_deadline names an error for a non-positive deadline" {
  source "$LIB"
  # The pattern must be the helper's OWN diagnostic, not just its name: the
  # shell's "command not found: review_with_deadline" contains the name too, so
  # a bare-name needle passes while the function does not exist at all. That is
  # exactly how this row false-passed when first written.
  run review_with_deadline 0 true
  assert_named_failure 'deadline must be a positive integer'
  [ "$status" -ne 124 ]

  run review_with_deadline -3 true
  assert_named_failure 'deadline must be a positive integer'

  run review_with_deadline abc true
  assert_named_failure 'deadline must be a positive integer'
}

@test "review_with_deadline emits nothing on stdout for a silent command" {
  source "$LIB"
  # The caller parses the companion's stdout, so a job-control notice or a
  # stray diagnostic leaking into it would be read as reviewer output.
  run review_with_deadline 1 sleep 30
  [ "$status" -eq 124 ]
  [ -z "$output" ]
}

@test "review_with_deadline passes the command's own stdout through unaltered" {
  source "$LIB"
  run review_with_deadline 5 printf 'hello\n'
  [ "$status" -eq 0 ]
  [ "$output" = "hello" ]
}

@test "review_with_deadline passes the caller's stdin through to the command" {
  source "$LIB"
  printf 'payload bytes\n' > "$TEST_DIR/in.txt"

  # Backgrounding a job redirects its stdin to /dev/null when job control is
  # off, which is always here. So the wrapper must restore stdin explicitly or
  # the command silently reads NOTHING — and this lib's stdin transport
  # (`$cmd < artifact`) would hand a reviewer an empty payload while it still
  # answered. Found when the codex launch, piped through xargs, received no
  # argv and ran `env` bare.
  run review_with_deadline 5 cat < "$TEST_DIR/in.txt"
  [ "$status" -eq 0 ]
  assert_line 'payload bytes'
}

@test "review_with_deadline passes stdin through under real zsh too" {
  source "$LIB"
  printf 'zsh bytes\n' > "$TEST_DIR/zin.txt"
  command -v zsh >/dev/null 2>&1 || { echo "zsh required — never silent-skip (see ci.yml)"; false; }

  run zsh -c "source '$LIB'; set +e; review_with_deadline 5 cat < '$TEST_DIR/zin.txt'"
  [ "$status" -eq 0 ]
  assert_line 'zsh bytes'
}

@test "review_with_deadline uses no timeout(1)" {
  # macOS has no timeout(1), so reaching for it would work in CI and fail on
  # the platform this convention exists to protect.
  run sh -c "cat '$LIB' '$CODEX_LIB' | grep -nE '(^|[^[:alnum:]_-])timeout[[:space:]]+[0-9]'"
  [ "$status" -ne 0 ]
}

@test "review_with_deadline uses no wait -n, which zsh does not support" {
  # The regression floor for a real defect: the plan prescribed that form, and
  # zsh answers it with "job not found: -n" (rc 127). The libs are sourced into
  # the caller's shell, which on macOS is zsh, so this is not hypothetical.
  #
  # Comment lines are excluded, the same scope boundary tests-portability-sweep
  # draws: the lib must be free to DOCUMENT the form it refuses to use, and the
  # first version of this guard flagged its own explanatory comment. The
  # mutation test below proves the filter did not make the guard inert.
  run sh -c "cat '$LIB' '$CODEX_LIB' | grep -vE '^[[:space:]]*#' | grep -nE 'wait[[:space:]]+-n'"
  [ "$status" -ne 0 ]
}

@test "the wait -n guard bites on an executable line" {
  # Proves the comment filter above did not render the guard inert.
  local probe="$TEST_DIR/probe.lib.sh"
  {
    echo '# a comment mentioning wait -n must NOT trip the guard'
    echo 'f() { wait -n; }'
  } > "$probe"

  run sh -c "grep -vE '^[[:space:]]*#' '$probe' | grep -nE 'wait[[:space:]]+-n'"
  [ "$status" -eq 0 ]

  # ...and with the executable line removed, the surviving comment does not.
  echo '# a comment mentioning wait -n' > "$probe"
  run sh -c "grep -vE '^[[:space:]]*#' '$probe' | grep -nE 'wait[[:space:]]+-n'"
  [ "$status" -ne 0 ]
}

@test "review_with_deadline uses no job-control option, which zsh refuses in a script" {
  # `set -m` is the other obvious route to a killable process group. zsh rejects
  # it outright in a non-interactive script ("can't change option: -m"), and a
  # lib must not change the CALLER's shell options anyway.
  run sh -c "cat '$LIB' '$CODEX_LIB' | grep -nE '^[[:space:]]*set[[:space:]]+[-+]m([[:space:]]|\$)'"
  [ "$status" -ne 0 ]
}

@test "review_with_deadline works when EXECUTED under real zsh, not merely sourced" {
  # lib-zsh-safety.bats proves every lib SOURCES under zsh. That cannot catch a
  # function whose BODY is bash-only — `wait -n` sources fine and fails at call
  # time. This leg actually runs the function under zsh.
  command -v zsh >/dev/null 2>&1 || { echo "zsh required — never silent-skip (see ci.yml)"; false; }

  # `set +e` after sourcing is required, not a convenience: the lib turns on
  # `set -e` at source time, so a 124 return would abort the zsh shell before
  # the echo could report it — which is how this row first failed, with the
  # function working correctly.
  run zsh -c "source '$LIB'; set +e; review_with_deadline 1 sleep 2533; echo \"rc=\$?\""
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'rc=124' || {
    echo "expected rc=124 under zsh; got: $output" >&2
    return 1
  }

  run zsh -c "source '$LIB'; set +e; review_with_deadline 5 sh -c 'exit 7'; echo \"rc=\$?\""
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'rc=7' || {
    echo "expected the command's own status under zsh; got: $output" >&2
    return 1
  }

  # And the tree really is reaped under zsh too, not merely reported as 124.
  sleep 1
  [ "$(count_procs "sleep 2533")" -eq 0 ]
}

# ---------------------------------------------------------------------------
# AC5 / AC5a / AC5d — review_codex_plugin_root
#
# Every row runs under a FAKE HOME and a stub `node`, never the real plugin:
# the suite must pass on a machine with no Codex plugin and no auth. The repo
# root is controlled by cd-ing into a directory outside any speccraft repo, so
# `speccraft-state find-root` fails and the lib falls back to `pwd`.
# ---------------------------------------------------------------------------

# make_companion_root <dir> [manifest-version] — a plausible plugin root.
# Always writes scripts/codex-companion.mjs. A version argument also writes the
# companion-OWNED manifest at .claude-plugin/plugin.json, which is the only
# version source for a root that installed_plugins.json has never heard of.
make_companion_root() {
  local dir="$1" version="${2:-}"
  mkdir -p "$dir/scripts"
  printf '// stub companion\n' > "$dir/scripts/codex-companion.mjs"
  if [ -n "$version" ]; then
    mkdir -p "$dir/.claude-plugin"
    printf '{ "name": "codex", "version": "%s" }\n' "$version" \
      > "$dir/.claude-plugin/plugin.json"
  fi
}

# make_bare_root <dir> — a directory that LOOKS like a root but has no
# companion. This is the companion-missing case, not not-installed.
make_bare_root() {
  mkdir -p "$1"
}

# write_installed <json-array-for-the-codex-key>
write_installed() {
  mkdir -p "$FAKE_HOME/.claude/plugins"
  printf '{ "version": 2, "plugins": { "codex@openai-codex": %s } }\n' "$1" \
    > "$FAKE_HOME/.claude/plugins/installed_plugins.json"
}

# write_registry <toml-body>
write_registry() {
  printf '%s\n' "$1" > "$TEST_DIR/agents.toml"
}

# codex_env — fake HOME, a stub `node` first on PATH, an argv log, and a cwd
# that stands in for the repo root.
codex_env() {
  FAKE_HOME="$TEST_DIR/home"
  FAKE_REPO="$TEST_DIR/repo"
  ARGV_LOG="$TEST_DIR/argv.log"
  mkdir -p "$FAKE_HOME" "$FAKE_REPO" "$TEST_DIR/bin"
  ln -sf "$STUB_NODE" "$TEST_DIR/bin/node"
  : > "$ARGV_LOG"
  export HOME="$FAKE_HOME"
  export STUB_CODEX_ARGV_LOG="$ARGV_LOG"
  export STUB_CODEX_STATE_DIR="$TEST_DIR"
  export STUB_CODEX_FIXTURE_DIR="$CODEX_FIX"
  export PATH="$TEST_DIR/bin:$PATH"
  cd "$FAKE_REPO"
}

# assert_single_reason <expected-substring> — the diagnostic must carry EXACTLY
# one of the four reason tokens. AC5 requires the two version failures to stay
# siblings: a fixture satisfying several failure conditions must still name one
# token, never a concatenation like "companion-missing unknown-version".
assert_single_reason() {
  local want="$1" n
  n="$(printf '%s\n' "$output" \
    | grep -oE 'not-installed|companion-missing|unsupported-companion|unknown-version' \
    | grep -c .)" || n=0
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 reason token, found $n in: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF -- "$want" || {
    echo "expected the diagnostic to name '$want'; got: $output" >&2
    return 1
  }
}

@test "review_codex_plugin_root: an explicit plugin_root wins over installed_plugins.json" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/explicit" 1.0.6
  make_companion_root "$TEST_DIR/installed"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/installed\", \"version\": \"1.0.6\" }]"
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/explicit\""

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/explicit" ]
}

@test "review_codex_plugin_root: the local-scope entry whose projectPath is the repo root wins" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/local-root"
  make_companion_root "$TEST_DIR/user-root"
  write_installed "[
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",  \"version\": \"1.0.6\" },
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/local-root\", \"version\": \"1.0.6\", \"projectPath\": \"$FAKE_REPO\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/local-root" ]
}

@test "review_codex_plugin_root: a local entry for a DIFFERENT project does not win" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/local-root"
  make_companion_root "$TEST_DIR/user-root"
  write_installed "[
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",  \"version\": \"1.0.6\" },
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/local-root\", \"version\": \"1.0.6\", \"projectPath\": \"$TEST_DIR/some-other-repo\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/user-root" ]
}

@test "review_codex_plugin_root: otherwise the user-scope entry's installPath is used" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/user-root"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/user-root\", \"version\": \"1.0.6\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/user-root" ]
}

@test "review_codex_plugin_root: a root without scripts/codex-companion.mjs is companion-missing" {
  source "$LIB"
  codex_env
  make_bare_root "$TEST_DIR/empty-root"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/empty-root\", \"version\": \"1.0.6\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'companion-missing'
}

@test "review_codex_plugin_root: no codex@openai-codex entry at all is not-installed" {
  source "$LIB"
  codex_env
  write_installed '[]'
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'not-installed'
}

@test "review_codex_plugin_root: a wholly absent installed_plugins.json is not-installed" {
  source "$LIB"
  codex_env
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'not-installed'
}

@test "review_codex_plugin_root: a version below the range is unsupported-companion <version>" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/old-root"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/old-root\", \"version\": \"1.0.5\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  # The version must appear, so an operator can see WHICH version was rejected.
  assert_single_reason 'unsupported-companion 1.0.5'
}

@test "review_codex_plugin_root: an absent version is unknown-version" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/nover-root"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/nover-root\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'unknown-version'
}

@test "review_codex_plugin_root: an unparseable version is unknown-version" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/badver-root"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/badver-root\", \"version\": \"not-a-version\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'unknown-version'
}

@test "review_codex_plugin_root: the reason token is exactly one of the four, never concatenated" {
  source "$LIB"
  codex_env
  # Two failure conditions at once: no companion AND an unparseable version.
  make_bare_root "$TEST_DIR/doubly-bad"
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/doubly-bad\", \"version\": \"nope\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  # assert_single_reason counts the tokens, so a concatenated
  # "companion-missing unknown-version" fails here even though it contains the
  # expected substring.
  assert_single_reason 'companion-missing'
}

@test "review_codex_plugin_root: an explicit root absent from installed_plugins.json reads its own manifest" {
  source "$LIB"
  codex_env
  # AC5d's load-bearing row. Sourcing the version only from
  # installed_plugins.json would leave this valid root permanently
  # unknown-version, with no configuration that could ever satisfy it.
  make_companion_root "$TEST_DIR/byo-root" 1.0.6
  write_installed '[]'
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/byo-root\""

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/byo-root" ]
}

@test "review_codex_plugin_root: a root present in BOTH sources reads installed_plugins.json" {
  source "$LIB"
  codex_env
  # The manifest says 1.0.6; installed_plugins.json says 1.0.5. One resolution
  # path yields one version, and for a root it knows about that path is
  # installed_plugins.json — so this must be REJECTED as unsupported, not
  # accepted off the manifest.
  make_companion_root "$TEST_DIR/both-root" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/both-root\", \"version\": \"1.0.5\" }]"
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/both-root\""

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'unsupported-companion 1.0.5'
}

@test "review_codex_plugin_root: a root in NEITHER source is unknown-version" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/orphan-root"
  write_installed '[]'
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/orphan-root\""

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'unknown-version'
}

@test "review_codex_plugin_root: a manifest present but unparseable is unknown-version" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/badmanifest-root"
  mkdir -p "$TEST_DIR/badmanifest-root/.claude-plugin"
  printf '{ this is not json\n' > "$TEST_DIR/badmanifest-root/.claude-plugin/plugin.json"
  write_installed '[]'
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/badmanifest-root\""

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  assert_single_reason 'unknown-version'
}

@test "review_codex_plugin_root: 1.0.6 and above resolve, forward-compatibly" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/newer-root"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  # Each of these must be accepted; the range is open-ended above 1.0.6.
  local v
  for v in 1.0.6 1.0.7 1.0.10 1.7.0 2.0.0 10.0.0; do
    write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/newer-root\", \"version\": \"$v\" }]"
    run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
    [ "$status" -eq 0 ] || {
      echo "version $v must resolve, got: $output" >&2
      return 1
    }
  done

  # And 1.0.10 must not be read as "below 1.0.6" by a string comparison, which
  # is the classic dotted-version bug.
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/newer-root\", \"version\": \"1.0.10\" }]"
  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
}

@test "review_codex_plugin_root: versions below the range are rejected across components" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/low-root"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  local v
  for v in 0.9.9 1.0.0 1.0.5; do
    write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/low-root\", \"version\": \"$v\" }]"
    run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
    [ "$status" -ne 0 ] || {
      echo "version $v must be rejected, got exit 0" >&2
      return 1
    }
    printf '%s\n' "$output" | grep -qF "unsupported-companion $v" || {
      echo "expected 'unsupported-companion $v'; got: $output" >&2
      return 1
    }
  done
}

@test "review_codex_plugin_root: a companion whose help omits the flags still resolves" {
  source "$LIB"
  codex_env
  # AC5a. The stub's `help` prints the VERBATIM 1.0.6 usage text, which omits
  # --prompt-file, --cwd and --json even though handleTask accepts all three.
  # A help-text capability probe would therefore fail closed against the one
  # install this spec targets. This row is the regression guard.
  make_companion_root "$TEST_DIR/real-ish" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/real-ish\", \"version\": \"1.0.6\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  # Sanity: the fixture really does omit the flags, or this row proves nothing.
  run grep -c -- '--prompt-file' "$CODEX_FIX/printusage-1.0.6.txt"
  [ "$output" = "0" ]

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/real-ish" ]
}

@test "review_codex_plugin_root: resolution invokes no help or --help subcommand" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/quiet-root" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/quiet-root\", \"version\": \"1.0.6\" }]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]

  # The stub logs every argv it is handed. Resolution reads JSON and the
  # filesystem only, so it must not have run the companion at all.
  run grep -cE 'help' "$ARGV_LOG"
  [ "$output" = "0" ]
}

@test "review_codex_plugin_root: an unknown agent and a missing registry are named distinctly" {
  source "$LIB"
  codex_env
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" nosuchagent
  assert_named_failure 'nosuchagent'

  run review_codex_plugin_root "$TEST_DIR/nosuch.toml" codex
  assert_named_failure "$TEST_DIR/nosuch.toml"
}

# ---------------------------------------------------------------------------
# AC5b / AC5c — review_codex_preflight and its per-root memoization
# ---------------------------------------------------------------------------

# count_setup_calls — how many times the stub companion was asked to `setup`.
# The stub logs one space-joined argv per invocation, so this counts calls
# rather than inferring them.
count_setup_calls() {
  grep -c 'codex-companion.mjs setup' "$ARGV_LOG" 2>/dev/null || true
}

@test "review_codex_preflight: ready true returns zero" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/ok-root" 1.0.6

  run review_codex_preflight "$TEST_DIR/ok-root"
  [ "$status" -eq 0 ]
}

@test "review_codex_preflight: ready false is non-zero and names not-ready with the reason" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/unready-root" 1.0.6
  export STUB_CODEX_READY=0
  export STUB_CODEX_NOT_READY_WHY='Run `!codex login`.'

  run review_codex_preflight "$TEST_DIR/unready-root"
  [ "$status" -ne 0 ]
  assert_named_failure 'not-ready'
  # The reason must come FROM setup, not be invented here: it is the only
  # structured signal distinguishing "no node" from "not logged in".
  assert_named_failure 'codex login'
}

@test "review_codex_preflight: an unready companion is codex-plugin-unavailable, never codex-output-unparseable" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/unready2" 1.0.6
  export STUB_CODEX_READY=0

  run review_codex_preflight "$TEST_DIR/unready2"
  [ "$status" -ne 0 ]
  assert_named_failure 'codex-plugin-unavailable'
  # AC5b pins this explicitly. An availability problem reported as an
  # output-parse problem sends an operator looking at the reviewer's response
  # when the reviewer never ran.
  printf '%s\n' "$output" | grep -qF 'codex-output-unparseable' && {
    echo "preflight must never report codex-output-unparseable; got: $output" >&2
    return 1
  }
  return 0
}

@test "review_codex_preflight: unparseable setup output is still codex-plugin-unavailable" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/raw-root" 1.0.6
  export STUB_CODEX_SETUP_RAW='Codex is not installed. Run npm install -g @openai/codex'

  run review_codex_preflight "$TEST_DIR/raw-root"
  [ "$status" -ne 0 ]
  assert_named_failure 'codex-plugin-unavailable'
  printf '%s\n' "$output" | grep -qF 'codex-output-unparseable' && {
    echo "preflight must never report codex-output-unparseable; got: $output" >&2
    return 1
  }
  return 0
}

@test "review_codex_preflight: two calls on the same root run setup ONCE" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/memo-root" 1.0.6

  # Called DIRECTLY, not through `run`. The memo is process state, and `run`
  # evaluates its command in a subshell whose variable assignments are
  # discarded — so a `run`-based version of this row sees a fresh memo on every
  # call and reports two setup calls no matter how correct the memoization is.
  # That is how this row first failed, against a working implementation.
  local rc1=0 rc2=0
  review_codex_preflight "$TEST_DIR/memo-root" || rc1=$?
  review_codex_preflight "$TEST_DIR/memo-root" || rc2=$?
  [ "$rc1" -eq 0 ]
  [ "$rc2" -eq 0 ]

  [ "$(count_setup_calls)" -eq 1 ] || {
    echo "expected 1 setup call, got $(count_setup_calls):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "review_codex_preflight: two DIFFERENT roots run setup once each" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root-a" 1.0.6
  make_companion_root "$TEST_DIR/root-b" 1.0.6

  # Direct calls, so the memo is actually live across the two. Through `run`
  # this row is VACUOUS — each fork starts with an empty memo, so two setup
  # calls appear whether or not any memoization exists, and a memo that
  # collapsed all roots to one entry would still pass.
  local rc1=0 rc2=0
  review_codex_preflight "$TEST_DIR/root-a" || rc1=$?
  review_codex_preflight "$TEST_DIR/root-b" || rc2=$?
  [ "$rc1" -eq 0 ]
  [ "$rc2" -eq 0 ]

  # Per-ROUND memoization would establish readiness for one root and assume it
  # for the other. plugin_root is a per-agent field, so two agents in one round
  # can resolve to different installs, versions and auth states.
  [ "$(count_setup_calls)" -eq 2 ] || {
    echo "expected 2 setup calls (one per root), got $(count_setup_calls):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "review_codex_preflight: two spellings of one root via a symlink run setup ONCE" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/real-root" 1.0.6
  ln -s "$TEST_DIR/real-root" "$TEST_DIR/link-root"

  # Direct calls: see the note on the same-root row — `run` forks, so the memo
  # cannot be observed through it.
  local rc1=0 rc2=0
  review_codex_preflight "$TEST_DIR/real-root" || rc1=$?
  review_codex_preflight "$TEST_DIR/link-root" || rc2=$?
  [ "$rc1" -eq 0 ]
  [ "$rc2" -eq 0 ]

  # The memo key is formed AFTER canonicalization, so the same installation
  # reached by two names preflights once. A key on the raw string would
  # preflight twice and call it two installs.
  [ "$(count_setup_calls)" -eq 1 ] || {
    echo "expected 1 setup call across the symlinked spellings, got $(count_setup_calls):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "review_codex_preflight: readiness is never assumed across roots" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/ready-one" 1.0.6
  make_companion_root "$TEST_DIR/unready-one" 1.0.6
  # One root ready, the other not, in the SAME round.
  export STUB_CODEX_NOT_READY_ROOTS="$TEST_DIR/unready-one"

  # Direct calls so one memo spans both roots — this is the row that catches a
  # memo keyed loosely enough to answer for the wrong root. Through `run` the
  # memo never spans the two and the row degenerates into a test of the stub.
  local rc_ready=0 rc_unready=0 err_unready
  review_codex_preflight "$TEST_DIR/ready-one" || rc_ready=$?
  err_unready="$(review_codex_preflight "$TEST_DIR/unready-one" 2>&1 >/dev/null)" || rc_unready=$?

  [ "$rc_ready" -eq 0 ]
  [ "$rc_unready" -ne 0 ] || {
    echo "the unready root must NOT inherit the ready root's result" >&2
    return 1
  }
  printf '%s\n' "$err_unready" | grep -qF 'not-ready' || {
    echo "expected not-ready for the unready root; got: $err_unready" >&2
    return 1
  }

  # One setup per root: neither result may poison the other's memo entry.
  [ "$(count_setup_calls)" -eq 2 ] || {
    echo "expected 2 setup calls, got $(count_setup_calls):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "review_codex_preflight: a failed preflight is memoized too, not retried" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/sticky-bad" 1.0.6
  export STUB_CODEX_READY=0

  # Direct calls again, for the memo. Both must fail, and the second must do so
  # from the memo rather than by re-running setup.
  local rc1=0 rc2=0 err2
  review_codex_preflight "$TEST_DIR/sticky-bad" 2>/dev/null || rc1=$?
  err2="$(review_codex_preflight "$TEST_DIR/sticky-bad" 2>&1 >/dev/null)" || rc2=$?
  [ "$rc1" -ne 0 ]
  [ "$rc2" -ne 0 ]
  printf '%s\n' "$err2" | grep -qF 'not-ready' || {
    echo "the memoized failure must still name not-ready; got: $err2" >&2
    return 1
  }

  # Caching only the successes would re-run setup for every agent on a broken
  # install — the case where the companion is slowest to answer.
  [ "$(count_setup_calls)" -eq 1 ]
}

@test "review_codex_preflight: setup is invoked with --json, not the rendered form" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/json-root" 1.0.6

  run review_codex_preflight "$TEST_DIR/json-root"
  [ "$status" -eq 0 ]

  # Without --json the companion prints human text, and `ready` would have to
  # be scraped out of prose.
  run grep -qF -- 'codex-companion.mjs setup --json' "$ARGV_LOG"
  [ "$status" -eq 0 ]
}

@test "review_codex_preflight: the companion is addressed by its path under the given root" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/pathy-root" 1.0.6

  run review_codex_preflight "$TEST_DIR/pathy-root"
  [ "$status" -eq 0 ]
  run grep -qF -- "$TEST_DIR/pathy-root/scripts/codex-companion.mjs setup" "$ARGV_LOG"
  [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# AC6 / AC7 — review_codex_task_argv
# ---------------------------------------------------------------------------

# argv_lines <toml> <agent> <root> <payload> <cwd> — run the builder and render
# its NUL-separated argv one word per line.
#
# Written through a FILE, not captured in `$(...)`: command substitution
# discards NUL bytes, so capturing the argv that way would silently merge
# adjacent words and an empty argument would vanish entirely.
argv_lines() {
  review_codex_task_argv "$1" "$2" "$3" "$4" "$5" > "$TEST_DIR/argv.nul" || return $?
  tr '\0' '\n' < "$TEST_DIR/argv.nul"
}

codex_argv_fixture() {
  make_companion_root "$TEST_DIR/root" 1.0.6
  printf 'payload bytes\n' > "$TEST_DIR/payload.md"
  write_registry "$1"
}

@test "review_codex_task_argv emits exactly the background launch argv" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  [ "$status" -eq 0 ]

  local expected
  expected="$(printf '%s\n' \
    node \
    "$TEST_DIR/root/scripts/codex-companion.mjs" \
    task --background --fresh --json \
    --prompt-file "$TEST_DIR/payload.md" \
    --cwd "$FAKE_REPO")"

  [ "$output" = "$expected" ] || {
    echo "argv mismatch." >&2
    echo "--- want ---" >&2; printf '%s\n' "$expected" >&2
    echo "--- got ----" >&2; printf '%s\n' "$output" >&2
    return 1
  }
}

@test "review_codex_task_argv: --model appears only when the registry sets it" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  refute_line '--model'

  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"
model = "gpt-5.3-codex"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  assert_line '--model'
  assert_line 'gpt-5.3-codex'
}

@test "review_codex_task_argv: --effort appears only when the registry sets it" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  refute_line '--effort'

  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"
effort = "high"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  assert_line '--effort'
  assert_line 'high'
}

@test "review_codex_task_argv: --write never appears in the argv" {
  source "$LIB"
  codex_env
  # Asserted against an entry that sets every optional field, so the flag
  # cannot be absent merely because the argv is short.
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"
model = "gpt-5.3-codex"
effort = "high"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  [ "$status" -eq 0 ]
  refute_line '--write'
}

@test "review_codex_task_argv: --resume never appears in the argv" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"
model = "gpt-5.3-codex"
effort = "high"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  [ "$status" -eq 0 ]
  refute_line '--resume'
}

@test "review_codex_task_argv: --resume-last never appears in the argv" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"
model = "gpt-5.3-codex"
effort = "high"'
  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  [ "$status" -eq 0 ]
  refute_line '--resume-last'
  # --fresh is the positive counterpart: a reviewer must never inherit the
  # prior thread's context, so its ABSENCE would be the same defect.
  assert_line '--fresh'
}

@test "review_codex_task_argv: the argv is NUL-separated, so a path with spaces survives" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  mkdir -p "$TEST_DIR/a dir"
  printf 'payload\n' > "$TEST_DIR/a dir/pay load.md"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run argv_lines "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/a dir/pay load.md" "$FAKE_REPO"
  [ "$status" -eq 0 ]
  # One line, intact — not split into "pay" and "load.md", which is exactly
  # what a space-separated argv would do to the round artifact's path.
  assert_line "$TEST_DIR/a dir/pay load.md"
}

@test "review_codex_task_argv: the dispatched --prompt-file is the round artifact itself, not a copy" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"'

  # The stub compares with `test -ef` (device+inode), never by shelling out to
  # stat with its GNU-only format flag, which the portability sweep flags.
  # A byte-identical copy therefore fails this check.
  export STUB_CODEX_EXPECT_PROMPT_FILE="$TEST_DIR/payload.md"

  review_codex_task_argv "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" \
    "$TEST_DIR/payload.md" "$FAKE_REPO" > "$TEST_DIR/argv.nul"
  # `xargs -0 env`, not a bare `xargs -0`: with no utility given, xargs
  # defaults to `echo`, so the argv would merely be printed and BOTH halves of
  # this row would pass without the companion ever running. `env` executes the
  # argv's own first word, which is what a real dispatch does.
  run xargs -0 env < "$TEST_DIR/argv.nul"
  [ "$status" -eq 0 ] || {
    echo "dispatching the built argv must hand over the artifact itself; got: $output" >&2
    return 1
  }

  # And the proof bites: pointing the builder at a COPY must be rejected.
  cp "$TEST_DIR/payload.md" "$TEST_DIR/payload-copy.md"
  review_codex_task_argv "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" \
    "$TEST_DIR/payload-copy.md" "$FAKE_REPO" > "$TEST_DIR/argv2.nul"
  run xargs -0 env < "$TEST_DIR/argv2.nul"
  [ "$status" -ne 0 ] || {
    echo "a byte-identical copy must NOT satisfy the inode proof" >&2
    return 1
  }
}

@test "review_codex_task_argv: a missing payload or an unknown agent is a named error" {
  source "$LIB"
  codex_env
  codex_argv_fixture '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_task_argv "$TEST_DIR/agents.toml" nosuchagent "$TEST_DIR/root" "$TEST_DIR/payload.md" "$FAKE_REPO"
  assert_named_failure 'nosuchagent'

  run review_codex_task_argv "$TEST_DIR/agents.toml" codex "$TEST_DIR/root" "$TEST_DIR/nope.md" "$FAKE_REPO"
  assert_named_failure "$TEST_DIR/nope.md"
}

# ---------------------------------------------------------------------------
# AC9 / AC9a — review_parse_codex_task_output
#
# Every fixture carries the NESTED background shape, .storedJob.result.*, which
# is what `result <job-id> --json` actually emits (handleResult, 1.0.6
# codex-companion.mjs:910-925; tracked-jobs.mjs:166 stores the payload one
# level down). The flat shape is the FOREGROUND payload and is rejected.
# ---------------------------------------------------------------------------

# nested_result <json-for-.storedJob.result> [outer-job-status] — a faithful
# `result --json` envelope wrapped around the given result object.
nested_result() {
  local inner="$1" outer_status="${2:-completed}"
  printf '{ "job": { "id": "task-x", "status": "%s" },\n' "$outer_status"
  printf '  "storedJob": { "id": "task-x", "status": "%s", "result": %s } }\n' \
    "$outer_status" "$inner"
}

@test "review_parse_codex_task_output: the pinned 1.0.6 success fixture yields the response" {
  source "$LIB"
  codex_env

  run review_parse_codex_task_output "$CODEX_FIX/task-success-1.0.6.json" 0
  [ "$status" -eq 0 ]
  # The response is the reviewer's own text, taken from
  # .storedJob.result.rawOutput and nothing else.
  printf '%s\n' "$output" | grep -qxF 'verdict: changes-requested' || {
    echo "expected the reviewer's verdict line; got: $output" >&2
    return 1
  }
}

@test "review_parse_codex_task_output: the response is emitted byte-for-byte, multi-line intact" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 0, "rawOutput": "line one\nline two\nline three\n", "touchedFiles": [] }' \
    > "$TEST_DIR/multi.json"

  run review_parse_codex_task_output "$TEST_DIR/multi.json" 0
  [ "$status" -eq 0 ]
  assert_line 'line one'
  assert_line 'line two'
  assert_line 'line three'
}

@test "review_parse_codex_task_output: a non-zero result.status is codex-output-unparseable" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 1, "rawOutput": "some text", "touchedFiles": [] }' \
    > "$TEST_DIR/rc1.json"

  run review_parse_codex_task_output "$TEST_DIR/rc1.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
}

@test "review_parse_codex_task_output: an empty rawOutput is codex-output-unparseable" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 0, "rawOutput": "", "touchedFiles": [] }' \
    > "$TEST_DIR/empty.json"

  run review_parse_codex_task_output "$TEST_DIR/empty.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
}

@test "review_parse_codex_task_output: an absent rawOutput is codex-output-unparseable" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 0, "touchedFiles": [] }' > "$TEST_DIR/norawout.json"

  run review_parse_codex_task_output "$TEST_DIR/norawout.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
}

@test "review_parse_codex_task_output: invalid JSON with a zero exit is codex-output-unparseable" {
  source "$LIB"
  codex_env
  printf 'this is not json\n' > "$TEST_DIR/notjson.json"

  run review_parse_codex_task_output "$TEST_DIR/notjson.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
}

@test "review_parse_codex_task_output: a non-zero exit with non-JSON stdout is codex-task-error" {
  source "$LIB"
  codex_env
  printf 'Error: codex is not authenticated\n' > "$TEST_DIR/err.txt"

  run review_parse_codex_task_output "$TEST_DIR/err.txt" 1
  [ "$status" -ne 0 ]
  assert_line 'failed codex-task-error'
}

@test "review_parse_codex_task_output: a non-zero exit with success-shaped JSON is codex-task-error" {
  source "$LIB"
  codex_env
  # THE quadrant, and the one easiest to get wrong. A companion that printed a
  # well-formed result and THEN exited non-zero had a transport failure, and a
  # transport failure never becomes a verdict. Accepting the response because
  # it "looks fine" is wrong, and so is filing it as codex-output-unparseable
  # when the output parsed perfectly well.
  nested_result '{ "status": 0, "rawOutput": "verdict: approve", "touchedFiles": [] }' \
    > "$TEST_DIR/goodjson-badexit.json"

  run review_parse_codex_task_output "$TEST_DIR/goodjson-badexit.json" 1
  [ "$status" -ne 0 ]
  assert_line 'failed codex-task-error'
  refute_line 'failed codex-output-unparseable'
  refute_line 'verdict: approve'
}

@test "review_parse_codex_task_output: non-empty touchedFiles is codex-wrote-files even with a valid verdict" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 0, "rawOutput": "verdict: approve", "touchedFiles": ["src/main.go"] }' \
    > "$TEST_DIR/wrote.json"

  run review_parse_codex_task_output "$TEST_DIR/wrote.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-wrote-files'
  # A read-only reviewer that wrote is a defect, never a verdict — so the
  # verdict must not be emitted alongside it.
  refute_line 'verdict: approve'
}

@test "review_parse_codex_task_output: touchedFiles wins over a non-zero exit too" {
  source "$LIB"
  codex_env
  # The spec is explicit that touchedFiles wins over EVERY other row, so this
  # must not be reported as the transport error.
  nested_result '{ "status": 1, "rawOutput": "x", "touchedFiles": ["a.txt"] }' \
    > "$TEST_DIR/wrote2.json"

  run review_parse_codex_task_output "$TEST_DIR/wrote2.json" 1
  [ "$status" -ne 0 ]
  assert_line 'failed codex-wrote-files'
}

@test "review_parse_codex_task_output: the FLAT foreground shape is codex-output-unparseable" {
  source "$LIB"
  codex_env
  # This is the shape an earlier draft of the spec documented. It is what
  # foreground `task --json` emits, and accepting it would mean a caller that
  # forgot --background silently produced a verdict. There is no fallback, so
  # this row fails the moment one is added.
  printf '{ "status": 0, "threadId": "t", "rawOutput": "verdict: approve", "touchedFiles": [] }\n' \
    > "$TEST_DIR/flat.json"

  run review_parse_codex_task_output "$TEST_DIR/flat.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
  refute_line 'verdict: approve'
}

@test "review_parse_codex_task_output: a string result.status is never success" {
  source "$LIB"
  codex_env
  # AC9a. 1.0.6's buildResultStatus is numeric (codex.mjs:754), so this value
  # is never emitted there; the row exists so that reintroducing string-status
  # matching fails loudly instead of misrecording every review.
  nested_result '{ "status": "completed", "rawOutput": "verdict: approve", "touchedFiles": [] }' \
    > "$TEST_DIR/strstatus.json"

  run review_parse_codex_task_output "$TEST_DIR/strstatus.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
}

@test "review_parse_codex_task_output: a string-typed zero result.status is never success" {
  source "$LIB"
  codex_env
  # The sibling of the "completed" row, and the one that actually pins the TYPE
  # check. A type-blind comparison that merely stringifies .status still
  # rejects "completed" — so the "completed" row alone passes even against a
  # parser with no type check at all. Only a string that stringifies to "0"
  # separates the two, which a mutation run exposed.
  nested_result '{ "status": "0", "rawOutput": "verdict: approve", "touchedFiles": [] }' \
    > "$TEST_DIR/strzero.json"

  run review_parse_codex_task_output "$TEST_DIR/strzero.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
  refute_line 'verdict: approve'
}

@test "review_parse_codex_task_output: the right value at the wrong DEPTH is never success" {
  source "$LIB"
  codex_env
  # The depth trap. The OUTER job status is the string "completed" and that is
  # genuinely its success value, while the inner numeric status says 1. A
  # parser reading the right value at the wrong depth passes every other row
  # in this file and fails only this one.
  nested_result '{ "status": 1, "rawOutput": "verdict: approve", "touchedFiles": [] }' completed \
    > "$TEST_DIR/depth.json"

  run review_parse_codex_task_output "$TEST_DIR/depth.json" 0
  [ "$status" -ne 0 ]
  assert_line 'failed codex-output-unparseable'
  refute_line 'verdict: approve'
}

@test "review_parse_codex_task_output: a one-argument call is a named error" {
  source "$LIB"
  codex_env
  nested_result '{ "status": 0, "rawOutput": "ok", "touchedFiles": [] }' > "$TEST_DIR/one.json"

  # The classification is total over (exit status x JSON validity x fields), so
  # it cannot be computed without the status. Defaulting the second argument
  # would silently turn every transport failure into a verdict.
  run review_parse_codex_task_output "$TEST_DIR/one.json"
  assert_named_failure 'exit status'
}

@test "review_parse_codex_task_output: a missing stdout file is a named error, not a verdict" {
  source "$LIB"
  codex_env
  run review_parse_codex_task_output "$TEST_DIR/nosuch-output.json" 0
  [ "$status" -ne 0 ]
  assert_named_failure "$TEST_DIR/nosuch-output.json"
}

# ---------------------------------------------------------------------------
# AC6a / AC6b — the job lifecycle: launch, poll, result, cancel-and-confirm
#
# The job deadline is NOT review_with_deadline. The broker is spawned detached
# and unref'd, so killing the local caller proves only that the caller stopped;
# only `companion cancel <job-id>` reaches the running turn. review_with_deadline
# bounds each individual companion invocation, which is a different job.
# ---------------------------------------------------------------------------

# fn_body <file> <name> — the text of one shell function, used by the negative
# rows that must assert something about a SPECIFIC function rather than about
# the whole lib (which legitimately contains a kill, in review_with_deadline).
fn_body() {
  awk -v want="$2() {" '
    $0 == want { inside = 1; next }
    inside && /^}$/ { exit }
    inside { print }
  ' "$1"
}

# status_calls_after_cancel — how many `status` invocations the log records
# AFTER the first `cancel`. Ordering matters here, not totals: the polling
# statuses come before the cancel and the confirming one comes after.
status_calls_after_cancel() {
  awk '
    /codex-companion.mjs cancel/ { seen_cancel = 1; next }
    seen_cancel && /codex-companion.mjs status/ { n++ }
    END { print n + 0 }
  ' "$ARGV_LOG"
}

count_calls() {
  grep -c "codex-companion.mjs $1" "$ARGV_LOG" 2>/dev/null || true
}

@test "review_codex_job_id extracts the job id from the launch output" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_JOB_ID='task-abc123-xyz'

  node "$TEST_DIR/root/scripts/codex-companion.mjs" task --background --json \
    > "$TEST_DIR/launch.json"

  run review_codex_job_id "$TEST_DIR/launch.json"
  [ "$status" -eq 0 ]
  [ "$output" = "task-abc123-xyz" ]
}

@test "review_codex_job_id rejects a launch payload carrying no job id" {
  source "$LIB"
  codex_env
  # The launch payload's own `status` is the STRING "queued", which is neither
  # terminal nor a job id; a parser that reached for it would find something
  # plausible and wrong.
  printf '{ "status": "queued", "title": "x" }\n' > "$TEST_DIR/nojob.json"

  run review_codex_job_id "$TEST_DIR/nojob.json"
  [ "$status" -ne 0 ]
  assert_named_failure 'job id'
}

@test "review_codex_job_status reports the job status string" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running'

  run review_codex_job_status "$TEST_DIR/root" task-1 "$FAKE_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "running" ]
}

@test "review_codex_job_result writes the companion result for the parser" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6

  run review_codex_job_result "$TEST_DIR/root" task-1 "$TEST_DIR/result.json" "$FAKE_REPO"
  [ "$status" -eq 0 ]

  # The file must be exactly what the parser expects to be handed, nested shape
  # and all — the two helpers meet here.
  run review_parse_codex_task_output "$TEST_DIR/result.json" 0
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'verdict: changes-requested'
}

@test "the poll returns as soon as the job reports terminal" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running running completed'
  REVIEW_CODEX_POLL_INTERVAL_S=1

  run _review_codex_poll "$TEST_DIR/root" task-1 20 "$FAKE_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "completed" ]
}

@test "the poll interval defaults to 5 seconds" {
  # Pinned statically so the tests above may shorten it without the default
  # silently drifting. AC6a fixes the interval at 5 s.
  run grep -qxF 'REVIEW_CODEX_POLL_INTERVAL_S="${REVIEW_CODEX_POLL_INTERVAL_S:-5}"' "$CODEX_LIB"
  [ "$status" -eq 0 ]
}

@test "a never-terminating job returns the deadline signal from the poll" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running'
  REVIEW_CODEX_POLL_INTERVAL_S=1

  run _review_codex_poll "$TEST_DIR/root" task-1 2 "$FAKE_REPO"
  [ "$status" -eq 124 ]
}

@test "the poll does not overshoot a short budget with the DEFAULT 5 s interval" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running'

  # AC6a's literal scenario: review_timeout_s = 2 against the real 5 s
  # interval. The last sleep must be CLAMPED to the remaining budget, or a 2 s
  # deadline takes 5 s to notice — and every reviewer's timeout is late by the
  # better part of an interval. The rows above all shorten the interval, so
  # none of them exercises the clamp; a mutation removing it passed them all.
  local t0 t1
  t0=$(date +%s)
  run _review_codex_poll "$TEST_DIR/root" task-1 2 "$FAKE_REPO"
  t1=$(date +%s)

  [ "$status" -eq 124 ]
  [ "$((t1 - t0))" -lt 4 ] || {
    echo "the poll took $((t1 - t0))s for a 2s budget; the interval was not clamped" >&2
    return 1
  }
}

@test "a never-terminating job at review_timeout_s=2 calls cancel exactly once" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running'
  REVIEW_CODEX_POLL_INTERVAL_S=1

  _review_codex_poll "$TEST_DIR/root" task-1 2 "$FAKE_REPO" || true
  review_codex_job_cancel "$TEST_DIR/root" task-1 "$FAKE_REPO" || true

  [ "$(count_calls cancel)" -eq 1 ] || {
    echo "expected exactly 1 cancel, got $(count_calls cancel):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "the deadline path makes exactly one confirming status call after cancel" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_STATUS_SEQUENCE='running'
  REVIEW_CODEX_POLL_INTERVAL_S=1

  _review_codex_poll "$TEST_DIR/root" task-1 2 "$FAKE_REPO" || true
  review_codex_job_cancel "$TEST_DIR/root" task-1 "$FAKE_REPO" || true

  # Exactly one: cancellation must be CONFIRMED, and confirming it twice would
  # mean the first answer was not trusted.
  [ "$(status_calls_after_cancel)" -eq 1 ] || {
    echo "expected 1 confirming status after cancel, got $(status_calls_after_cancel):" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "a confirmed cancellation succeeds, so the caller can record a plain timeout" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  # The stub's default cancel is honest: the confirming status reports terminal.
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'

  run review_codex_job_cancel "$TEST_DIR/root" task-1 "$FAKE_REPO"
  [ "$status" -eq 0 ]
}

#
# AC3b moved the OUTCOME LINE out of `review_codex_job_cancel` and into
# `review_codex_cancel_unconfirmed`, which cannot emit it without quarantining
# first. The two rows below therefore now drive the new owner.
#
# Their NAMES are kept byte-exact deliberately: spec 0054's archived
# `specs/.archive/0054-review-dispatch-modes/tasks.md:55` pins both verbatim in
# a `done:` predicate, and a CLOSED spec cannot be edited to follow a rename.
# The names are the contract; the subject under them is free to move.
@test "a cancel whose following status still reports the job active is codex-cancel-unconfirmed" {
  source "$LIB"
  codex_env
  local d
  d="$(cancel_unconfirmed_fixture)"
  # AC6b, and round 2's confirmed broker defect: cancel reports success while
  # the turn keeps running. A reviewer that may still be running is never
  # reported as merely timed out.
  export STUB_CODEX_CANCEL_CONFIRMS=0
  export STUB_CODEX_STATUS_SEQUENCE='running'

  # The DETECTOR still detects — this half stays with `job_cancel`.
  run review_codex_job_cancel "$TEST_DIR/root" task-99 "$FAKE_REPO"
  [ "$status" -ne 0 ]

  # ...and the RECORD, with the quarantine it now promises, is the helper's.
  run review_codex_cancel_unconfirmed "$d" task-99 "$TEST_DIR/root" "$FAKE_REPO"
  [ "$status" -ne 0 ]
  assert_line 'failed codex-cancel-unconfirmed task-99'
  [ -f "$d/quarantine" ]
}

@test "the job id appears in the codex-cancel-unconfirmed message" {
  source "$LIB"
  codex_env
  local d
  d="$(cancel_unconfirmed_fixture)"
  export STUB_CODEX_CANCEL_CONFIRMS=0
  export STUB_CODEX_STATUS_SEQUENCE='running'

  run review_codex_cancel_unconfirmed "$d" task-needle-4242 "$TEST_DIR/root" "$FAKE_REPO"
  [ "$status" -ne 0 ]
  # Named so an operator can finish the job off by hand. A bare
  # "cancel unconfirmed" would leave them nothing to act on.
  printf '%s\n' "$output" | grep -qF 'task-needle-4242' || {
    echo "the message must name the job id; got: $output" >&2
    return 1
  }
}

@test "the codex-plugin job timeout path never kills a process group" {
  source "$LIB"
  # AC10's second half. The broker is detached and unref'd, so a process-group
  # kill would stop the local caller and leave the reviewer running — the exact
  # false "timeout" AC6b exists to prevent. Scoped to these two functions
  # because the lib legitimately contains a kill in review_with_deadline, which
  # bounds a single invocation rather than the job.
  local body
  body="$(fn_body "$CODEX_LIB" _review_codex_poll)$(fn_body "$CODEX_LIB" review_codex_job_cancel)"
  [ -n "$body" ] || { echo "could not extract the function bodies" >&2; return 1; }

  if printf '%s\n' "$body" | grep -qE '(^|[^[:alnum:]_])kill([[:space:]]|$)'; then
    echo "the job lifecycle must cancel, never kill:" >&2
    printf '%s\n' "$body" | grep -nE '(^|[^[:alnum:]_])kill([[:space:]]|$)' >&2
    return 1
  fi
  # And it must positively reach for cancel.
  printf '%s\n' "$body" | grep -qF 'cancel' || {
    echo "the cancel path must invoke the companion's cancel" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055 AC3 — ONE cwd owns a job for its whole lifecycle.
#
# `review_codex_task_argv` emits `--cwd`; `review_codex_job_status`,
# `review_codex_job_result` and `review_codex_job_cancel` emitted none. The
# companion keys its job store by GIT WORKSPACE ROOT, resolved per invocation
# from `--cwd` when present and from its OWN process cwd otherwise
# (codex-companion.mjs 1.0.6, `resolveCommandCwd`: `options.cwd ?
# path.resolve(process.cwd(), options.cwd) : process.cwd()`; `status`, `result`
# and `cancel` each declare `cwd` in their valueOptions). So the launch side and
# the query side agreed only by the accident of the dispatcher being run from
# inside the repo — `_review_codex_dispatch` never cd's, and the shipped caller
# defaults its cwd to `speccraft-state find-root`, which is the repo root.
#
# Hand the dispatcher an explicit cwd anywhere else and the job becomes
# invisible to its own lifecycle: `No job found` is indistinguishable from "not
# terminal yet" to a polling adapter, so the round reports a 300 s timeout.
# ---------------------------------------------------------------------------

# live_round_art [basename] — publish a live round dir with an artifact inside
# it, SETTING `CODEX_ROUND_DIR` and `CODEX_ART`.
#
# AC3b: a codex-plugin dispatch's artifact must live in the round dir that
# would have to be quarantined if a cancel could not be confirmed, so every
# fixture that reaches the LAUNCH needs one. A `mktemp` artifact stays correct
# for `cli`/`acp` and for the rows refused at PREFLIGHT — unavailability
# outranks this check — which is why those fixtures are deliberately left
# alone rather than uniformly "fixed".
#
# It SETS VARIABLES and prints nothing, and every caller invokes it WITHOUT
# command substitution. That is deliberate: `x="$(helper)"` runs the helper in
# a SUBSHELL, so anything it assigns is discarded before the caller can read
# it. This is the very trap `review_round_dir_create` documents for
# `REVIEW_ROUND_BUILD_NAME` — and the first draft of this helper walked into
# it, echoing the artifact path while setting `CODEX_ROUND_DIR` on the side,
# which red-ed five rows with `CODEX_ROUND_DIR: unbound variable`.
#
# One round dir per test, reused across calls, so two artifacts in one row
# belong to the same round the way they do in production. Nothing leaks
# between tests: bats gives each row a fresh shell and setup() a fresh
# TEST_DIR, which is what the rounds parent hangs off.
live_round_art() {
  local name="${1:-codex.payload}"
  mkdir -p "$FAKE_REPO/.speccraft"
  [ -n "${CODEX_ROUND_DIR:-}" ] && [ -d "${CODEX_ROUND_DIR:-}" ] \
    || CODEX_ROUND_DIR="$(review_round_dir_create spec 0055 600)"
  CODEX_ART="$CODEX_ROUND_DIR/$name"
  printf 'Reply with a verdict.\n' > "$CODEX_ART"
  export CODEX_ROUND_DIR CODEX_ART
}

# codex_dispatch_registry — a one-agent codex-plugin registry plus a payload.
codex_dispatch_registry() {
  write_registry "[[agents]]
name = \"codex\"
mode = \"codex-plugin\"
plugin_root = \"$TEST_DIR/root\""
  # The payload lives in a live round dir (AC3b). Exported alongside
  # REVIEW_CODEX_LAST_ERR below because the mutation rows dispatch in a child
  # shell and must reach the same artifact.
  live_round_art codex.payload
  # `_review_codex_dispatch` redirects a helper's stderr to this path and then
  # lifts the reason token out of it; the production caller
  # (`review_dispatch_agent`) mktemps it before dispatching, so a test driving
  # the dispatcher directly has to do the same or every round fails as
  # `codex-plugin-unavailable unknown` on a redirect to the empty string.
  # Exported because the mutation rows dispatch in a child shell.
  REVIEW_CODEX_LAST_ERR="$TEST_DIR/codex-last-err"
  : > "$REVIEW_CODEX_LAST_ERR"
  export REVIEW_CODEX_LAST_ERR
}

# plant_cwd_keyed_node — install the shared cwd-keyed `node` stub on PATH.
#
# The stub BODY lives in `tests/hooks/stubs/cwd-keyed-node.sh`, next to the
# cwd-blind `stub-node.sh`, and that file documents why both exist and what its
# four knobs are. T38 moved it out of a heredoc here because three tasks (T5,
# T15, T17) need the same stub, and a heredoc in one .bats file is reachable
# from exactly one .bats file — so the second caller copies it and the two
# drift, which is the spec-0054 drift class this spec keeps meeting.
#
# `rm -f` FIRST and then `cp`: codex_env leaves a SYMLINK at this path pointing
# at stub-node.sh in the working tree, and copying through that symlink would
# overwrite a TRACKED file. `cp` rather than a symlink to the stub, so a test
# that chmods or truncates its `node` cannot damage the shared copy either.
plant_cwd_keyed_node() {
  rm -f "$TEST_DIR/bin/node"
  cp "$CWD_KEYED_NODE" "$TEST_DIR/bin/node"
  chmod +x "$TEST_DIR/bin/node"
}

@test "the extracted cwd-keyed stub exists, is executable, and is NOT the cwd-blind one" {
  # The premise for every cwd_keyed_env row. After T38 the body is a file
  # rather than a heredoc, so it can go missing, lose its +x bit, or — the
  # failure that would be invisible — be pointed back at stub-node.sh by
  # someone deduplicating "two nearly identical stubs". The last one is the
  # dangerous direction: every row below would still pass, while testing
  # nothing about cwd keying at all.
  [ -f "$CWD_KEYED_NODE" ] || {
    echo "the shared stub is missing: $CWD_KEYED_NODE" >&2
    return 1
  }
  [ -x "$CWD_KEYED_NODE" ] || {
    echo "$CWD_KEYED_NODE is not executable; it is dropped on PATH as \`node\`" >&2
    return 1
  }
  [ "$CWD_KEYED_NODE" != "$STUB_NODE" ] || {
    echo "the cwd-keyed and cwd-blind stubs resolve to the same path" >&2
    return 1
  }
  # Asserted BEHAVIOURALLY, not by comparing bytes: the same job id is written
  # under one cwd and queried under another, and the cwd-keyed stub must refuse
  # while the cwd-blind one answers. A byte comparison would pass on two
  # different cwd-blind files.
  local store="$TEST_DIR/premise-store"
  STUB_CWD_STORE="$store" "$CWD_KEYED_NODE" /x/codex-companion.mjs task --cwd /repo/a >/dev/null
  run env STUB_CWD_STORE="$store" "$CWD_KEYED_NODE" /x/codex-companion.mjs status --cwd /repo/b
  [ "$status" -ne 0 ] || {
    echo "the stub answered status for a job in ANOTHER cwd's store, so it is cwd-BLIND:" >&2
    echo "$output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'No job found' || {
    echo "a foreign-cwd status must fail with the companion's own message; got:" >&2
    echo "$output" >&2
    return 1
  }
  # and the SAME cwd still works, so the refusal above is about the cwd and not
  # about the stub being broken outright.
  run env STUB_CWD_STORE="$store" "$CWD_KEYED_NODE" /x/codex-companion.mjs status --cwd /repo/a
  [ "$status" -eq 0 ] || {
    echo "the stub refused its OWN cwd's job, so the row above proves nothing:" >&2
    echo "$output" >&2
    return 1
  }
}

# cwd_keyed_env <status> — the cwd-keyed stub wired up, with the job store and
# the result fixture in place.
cwd_keyed_env() {
  export STUB_CWD_STORE="$TEST_DIR/stores"
  export STUB_CWD_STATUS="${1:-completed}"
  export STUB_CWD_RESULT_FILE="$CODEX_FIX/task-success-1.0.6.json"
  export STUB_CWD_ARGV_LOG="$ARGV_LOG"
  plant_cwd_keyed_node
}

# argv_cwd_values <subcommand> — the `--cwd` value from every logged invocation
# of that subcommand, one per line.
argv_cwd_values() {
  grep -E "codex-companion\.mjs $1( |\$)" "$ARGV_LOG" 2>/dev/null \
    | awk '{ for (i = 1; i < NF; i++) if ($i == "--cwd") print $(i + 1) }'
}

@test "task status result and cancel all carry the dispatcher's cwd" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  codex_dispatch_registry
  cwd_keyed_env completed

  local cwd="$TEST_DIR/job-store-root"
  mkdir -p "$cwd"
  REVIEW_CODEX_POLL_INTERVAL_S=1

  # TWO dispatches, because `result` and `cancel` are mutually exclusive
  # branches of one lifecycle: a job that terminates is collected, a job that
  # outlives its budget is cancelled. Both append to the same argv log.
  _review_codex_dispatch "$TEST_DIR/agents.toml" codex "$CODEX_ART" "$cwd" 10 \
    >/dev/null 2>&1 || true
  STUB_CWD_STATUS=running \
    _review_codex_dispatch "$TEST_DIR/agents.toml" codex "$CODEX_ART" "$cwd" 2 \
    >/dev/null 2>&1 || true

  # `setup` is excluded deliberately: it is a readiness probe with no job store
  # behind it, so a cwd there would be noise rather than a requirement.
  local sub matched total with
  for sub in task status result cancel; do
    matched="$(grep -E "codex-companion\.mjs $sub( |\$)" "$ARGV_LOG" || true)"
    [ -n "$matched" ] || {
      echo "the two dispatches never invoked '$sub'; argv log:" >&2
      cat "$ARGV_LOG" >&2
      return 1
    }
    # Counted rather than written as a negated grep: `grep -qv` inverts PER
    # LINE and so succeeds whenever ANY line differs, which would pass here
    # for free.
    total="$(printf '%s\n' "$matched" | grep -c . || true)"
    with="$(printf '%s\n' "$matched" | grep -cF -- "--cwd $cwd" || true)"
    [ "$total" = "$with" ] || {
      echo "'$sub' ran $total times but only $with carried --cwd $cwd:" >&2
      printf '%s\n' "$matched" >&2
      return 1
    }
  done

  # …and it is the SAME cwd across all four, not merely present in each.
  local distinct
  distinct="$({ argv_cwd_values task; argv_cwd_values status
                argv_cwd_values result; argv_cwd_values cancel; } | sort -u)"
  [ "$(printf '%s\n' "$distinct" | grep -c . || true)" = "1" ] || {
    echo "the lifecycle spanned more than one cwd:" >&2
    printf '%s\n' "$distinct" >&2
    return 1
  }
  [ "$distinct" = "$cwd" ] || {
    echo "the lifecycle cwd is '$distinct', not the dispatcher's '$cwd'" >&2
    return 1
  }
}

@test "a dispatch given a cwd outside the repo still resolves its own job" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  codex_dispatch_registry
  cwd_keyed_env completed

  # A cwd outside the directory the dispatcher is running in. This is defect
  # 1's scenario, and the only configuration in which a missing `--cwd` on the
  # query side is distinguishable from a present one.
  local outside="$TEST_DIR/outside-the-repo"
  mkdir -p "$outside"
  REVIEW_CODEX_POLL_INTERVAL_S=1

  # The premise, asserted rather than assumed: if the test's own cwd were the
  # dispatch cwd, an ambient-cwd query would reach the right store by accident
  # and this row could not discriminate.
  [ "$PWD" != "$outside" ] || {
    echo "the test's cwd equals the dispatch cwd — the row is vacuous" >&2
    return 1
  }

  run _review_codex_dispatch "$TEST_DIR/agents.toml" codex "$CODEX_ART" "$outside" 10
  [ "$status" -eq 0 ] || {
    echo "the dispatch could not resolve its own job from an outside cwd:" >&2
    printf '%s\n' "$output" >&2
    echo "--- argv log ---" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qxF 'verdict: changes-requested' || {
    echo "the round returned no verdict; got: $output" >&2
    return 1
  }
}

# codex_dispatch_in <lib-dir> <cwd> <timeout-s> — one dispatch in a CHILD shell
# sourcing the lib from <lib-dir>. Echoes the combined output, never fails.
#
# A child `bash -c` rather than a second `source` in this shell: re-sourcing a
# mutated lib over the real one leaves whichever definition ran last in place,
# so the result would depend on ordering rather than on the mutation. Each run
# starts from an empty job store, or a job left by the previous run would be
# found by the next one for the wrong reason.
codex_dispatch_in() {
  rm -rf "$TEST_DIR/stores"
  bash -c '
    . "$1/review.lib.sh"
    REVIEW_CODEX_POLL_INTERVAL_S=1
    _review_codex_dispatch "$2" codex "$3" "$4" "$5"
  ' _ "$1" "$TEST_DIR/agents.toml" "$CODEX_ART" "$2" "$3" 2>&1 || true
}

# mutant_lib_dir <sed-expr> — a COPY of commands/spec/ whose
# review-codex.lib.sh has been mutated. Echoes the directory; returns 1 when
# the mutation changed nothing, which would otherwise make every negative below
# pass against the unmodified lib.
mutant_lib_dir() {
  local src="$PLUGIN_DIR/commands/spec" dir="$TEST_DIR/mutant/spec"
  rm -rf "$TEST_DIR/mutant"
  mkdir -p "$dir"
  cp "$src"/*.sh "$dir/"
  sed "$1" "$src/review-codex.lib.sh" > "$dir/review-codex.lib.sh"
  if cmp -s "$src/review-codex.lib.sh" "$dir/review-codex.lib.sh"; then
    return 1
  fi
  printf '%s\n' "$dir"
}

@test "dropping the cwd from any one post-launch codex helper fails the lifecycle row" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  codex_dispatch_registry
  cwd_keyed_env completed

  local outside="$TEST_DIR/outside-the-repo"
  mkdir -p "$outside"
  local real="$PLUGIN_DIR/commands/spec"

  # POSITIVE CONTROLS first. Three negatives that all pass because the scenario
  # itself is broken are indistinguishable from three that bite.
  local fixed_ok fixed_timeout
  fixed_ok="$(codex_dispatch_in "$real" "$outside" 10)"
  if ! printf '%s\n' "$fixed_ok" | grep -qF 'verdict:'; then
    echo "the unmutated lib produced no verdict, so the negatives prove nothing:" >&2
    printf '%s\n' "$fixed_ok" >&2
    return 1
  fi
  fixed_timeout="$(STUB_CWD_STATUS=running codex_dispatch_in "$real" "$outside" 2)"
  if ! printf '%s\n' "$fixed_timeout" | grep -qxF 'timeout'; then
    echo "the unmutated lib did not report a clean timeout plus confirmed cancel:" >&2
    printf '%s\n' "$fixed_timeout" >&2
    return 1
  fi

  # PER HELPER, so fixing two of three cannot pass.
  local dir out
  for helper in status result; do
    dir="$(mutant_lib_dir "/mjs\" $helper /s/ --cwd \"\$cwd\"//")" || {
      echo "the $helper mutation changed nothing — it emits no --cwd to remove" >&2
      return 1
    }
    out="$(codex_dispatch_in "$dir" "$outside" 10)"
    if printf '%s\n' "$out" | grep -qF 'verdict:'; then
      echo "a $helper helper with no --cwd still produced a verdict:" >&2
      printf '%s\n' "$out" >&2
      return 1
    fi
  done

  # The cancel helper only runs on a timeout, so its mutant needs the running
  # scenario. Its symptom is specific rather than merely non-zero: the cancel
  # lands in another store, so the confirming status still reports the job
  # active and the round is codex-cancel-unconfirmed rather than a timeout.
  dir="$(mutant_lib_dir '/mjs" cancel /s/ --cwd "$cwd"//')" || {
    echo "the cancel mutation changed nothing — it emits no --cwd to remove" >&2
    return 1
  }
  out="$(STUB_CWD_STATUS=running codex_dispatch_in "$dir" "$outside" 2)"
  if ! printf '%s\n' "$out" | grep -qF 'codex-cancel-unconfirmed'; then
    echo "a cancel helper with no --cwd was still recorded as a confirmed cancel:" >&2
    printf '%s\n' "$out" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# AC11 — the unavailable round
# ---------------------------------------------------------------------------

# plant_codex_binary — a stub `codex` first on PATH that records being run.
# The adapter talks to the companion through `node` and must never reach for
# the codex CLI itself, so this marker must stay absent.
plant_codex_binary() {
  CODEX_MARKER="$TEST_DIR/codex-was-run"
  cat > "$TEST_DIR/bin/codex" <<SH
#!/usr/bin/env sh
printf 'ran\n' >> "$CODEX_MARKER"
exit 0
SH
  chmod +x "$TEST_DIR/bin/codex"
}

@test "an unavailable codex-plugin agent records failed codex-plugin-unavailable not-installed" {
  source "$LIB"
  codex_env
  plant_codex_binary
  write_installed '[]'
  printf 'payload\n' > "$TEST_DIR/art.md"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$TEST_DIR/art.md"
  [ "$status" -ne 0 ]
  assert_line 'failed codex-plugin-unavailable not-installed'
}

@test "the other agent in an unavailable round still dispatches" {
  source "$LIB"
  codex_env
  plant_codex_binary
  write_installed '[]'
  printf 'payload bytes\n' > "$TEST_DIR/art.md"
  # Both agents in ONE registry, as a real round would have them.
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"

[[agents]]
name = "stubcli"
mode = "cli"
cmd = "cat"
input = "stdin"'

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$TEST_DIR/art.md"
  [ "$status" -ne 0 ]

  # One unavailable reviewer must not take the round down: quorum is computed
  # from the responses that DID arrive.
  run review_dispatch_agent "$TEST_DIR/agents.toml" stubcli "$TEST_DIR/art.md"
  [ "$status" -eq 0 ]
  assert_line 'payload bytes'
}

@test "the unavailable message names /codex:setup" {
  source "$LIB"
  codex_env
  write_installed '[]'
  printf 'payload\n' > "$TEST_DIR/art.md"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_unavailable_message not-installed
  [ "$status" -eq 0 ]
  # The actionable next step, not just a diagnosis.
  printf '%s\n' "$output" | grep -qF '/codex:setup' || {
    echo "the message must name /codex:setup; got: $output" >&2
    return 1
  }
}

@test "no codex binary is executed anywhere in the codex-plugin path" {
  source "$LIB"
  codex_env
  plant_codex_binary
  make_companion_root "$TEST_DIR/root" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/root\", \"version\": \"1.0.6\" }]"
  # A LIVE round artifact (AC3b): this row reaches the LAUNCH, so the
  # round-dir precondition applies. The rows refused at PREFLIGHT keep their
  # mktemp artifact deliberately — unavailability outranks this check, and
  # giving them one would hide that precedence rather than test it.
  live_round_art codex.payload
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  # Without this, the row passes while review_dispatch_agent does not exist:
  # nothing ran, so of course no codex binary ran.
  command -v review_dispatch_agent >/dev/null 2>&1 || {
    echo "review_dispatch_agent is not defined; this row would pass vacuously" >&2
    return 1
  }

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$CODEX_ART"
  # The dispatch must actually have succeeded, or "no codex binary ran" is
  # again vacuous — a failure before launch runs nothing either.
  [ "$status" -eq 0 ] || {
    echo "the agent should dispatch successfully here; got ($status): $output" >&2
    return 1
  }

  # The adapter drives the COMPANION via node. Reaching for the codex CLI
  # directly would bypass the plugin's own auth and job bookkeeping.
  [ ! -f "$CODEX_MARKER" ] || {
    echo "a codex binary was executed:" >&2
    cat "$CODEX_MARKER" >&2
    return 1
  }
}

@test "the planted codex stub really would be caught if it ran" {
  source "$LIB"
  codex_env
  plant_codex_binary
  # Proves the row above is not passing because the stub is unreachable or
  # non-executable: invoked directly, it must leave the marker.
  codex --version >/dev/null 2>&1 || true
  [ -f "$CODEX_MARKER" ] || {
    echo "the planted stub did not record being run; the negative row is inert" >&2
    return 1
  }
}

@test "no codex exec fallback appears in the adapter" {
  # A `codex exec` fallback would review with a DIFFERENT tool under the same
  # agent name, so a round could report a codex-plugin verdict that no
  # companion ever produced. Comment lines are excluded so the lib may explain
  # the prohibition, and the row below proves the filter still bites.
  run sh -c "cat '$LIB' '$CODEX_LIB' | grep -vE '^[[:space:]]*#' | grep -nE 'codex[[:space:]]+exec'"
  [ "$status" -ne 0 ]
}

@test "the codex exec guard bites on an executable line" {
  local probe="$TEST_DIR/probe.lib.sh"
  printf '%s\n' '# a comment mentioning codex exec must not trip it' > "$probe"
  run sh -c "grep -vE '^[[:space:]]*#' '$probe' | grep -nE 'codex[[:space:]]+exec'"
  [ "$status" -ne 0 ]

  printf '%s\n' 'f() { codex exec "$1"; }' >> "$probe"
  run sh -c "grep -vE '^[[:space:]]*#' '$probe' | grep -nE 'codex[[:space:]]+exec'"
  [ "$status" -eq 0 ]
}

@test "a ready codex-plugin agent dispatches end to end and yields the response" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/root\", \"version\": \"1.0.6\" }]"
  # A LIVE round artifact (AC3b): this row reaches the LAUNCH. See the note on
  # the no-codex-binary row above for why the preflight-refused rows keep a
  # mktemp artifact.
  live_round_art codex.payload
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'
  REVIEW_CODEX_POLL_INTERVAL_S=1

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$CODEX_ART"
  [ "$status" -eq 0 ] || {
    echo "a ready agent must dispatch; got ($status): $output" >&2
    return 1
  }
  # The response comes from .storedJob.result.rawOutput, through the whole
  # launch -> poll -> result -> parse chain.
  printf '%s\n' "$output" | grep -qxF 'verdict: changes-requested' || {
    echo "expected the reviewer's verdict; got: $output" >&2
    return 1
  }
}

@test "an unready codex-plugin agent records not-ready, not a verdict" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  write_installed "[{ \"scope\": \"user\", \"installPath\": \"$TEST_DIR/root\", \"version\": \"1.0.6\" }]"
  printf 'payload\n' > "$TEST_DIR/art.md"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'
  export STUB_CODEX_READY=0

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$TEST_DIR/art.md"
  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qF 'codex-plugin-unavailable' || {
    echo "expected codex-plugin-unavailable; got: $output" >&2
    return 1
  }
  refute_line 'verdict: changes-requested'
}

# ---------------------------------------------------------------------------
# Phase H.5 — remediation from cross-model code-review round 9.
#
# The quarantine record holds one blank-line-separated block per unresolved
# reviewer (spec 0054 T65). The resolver read only the FIRST block and then
# removed the WHOLE file on success, so a round with one finished job and one
# still running was reclaimed under the live one — exactly the failure the
# multi-block record was added to prevent, reintroduced by the function that
# consumes it. Both round-9 reviewers found it independently.
# ---------------------------------------------------------------------------

@test "the resolver removes only the blocks it resolved" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  local r="$TEST_DIR/round"
  mkdir -p "$r"
  review_round_quarantine "$r" job_first  codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  review_round_quarantine "$r" job_second codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  [ "$(grep -c '^id ' "$r/quarantine")" -eq 2 ]

  # Probed in block order, so the sequence gives block 1 a terminal status and
  # block 2 a live one.
  export STUB_CODEX_STATUS_SEQUENCE='completed running'
  run review_round_quarantine_resolve "$r"
  # Still quarantined, because one reviewer is still running.
  [ "$status" -eq 1 ]
  [ -f "$r/quarantine" ] || {
    echo "the whole record was deleted while a reviewer was still running" >&2
    return 1
  }
  grep -qF 'job_second' "$r/quarantine" || {
    echo "the LIVE job's block was lost:" >&2
    cat "$r/quarantine" >&2
    return 1
  }
  grep -qF 'job_first' "$r/quarantine" && {
    echo "the resolved job's block was retained:" >&2
    cat "$r/quarantine" >&2
    return 1
  }
  [ "$(grep -c '^id ' "$r/quarantine")" -eq 1 ]
}

@test "the resolver clears the record only when every block resolves" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  local r="$TEST_DIR/round"
  mkdir -p "$r"
  review_round_quarantine "$r" job_a codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  review_round_quarantine "$r" job_b codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  export STUB_CODEX_STATUS_SEQUENCE='completed completed'
  run review_round_quarantine_resolve "$r"
  [ "$status" -eq 0 ]
  [ ! -f "$r/quarantine" ] || {
    echo "the record survived with every block resolved:" >&2
    cat "$r/quarantine" >&2
    return 1
  }
}

@test "a subagent block is never resolved by a probe, even beside a codex one" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  local r="$TEST_DIR/round"
  mkdir -p "$r"
  review_round_quarantine "$r" job_a codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  review_round_quarantine "$r" agent_x subagent-stop-failed subagent
  # Even with the companion reporting terminal for the codex job, the subagent
  # block must survive: no shell-reachable API can say whether a subagent is
  # still running, so only an operator resolves it. Before the per-block
  # rewrite, resolving the codex block deleted this one too.
  export STUB_CODEX_STATUS_SEQUENCE='completed'
  run review_round_quarantine_resolve "$r"
  [ "$status" -eq 1 ]
  grep -qF 'agent_x' "$r/quarantine" || {
    echo "the subagent block was wiped by the codex probe:" >&2
    cat "$r/quarantine" >&2
    return 1
  }
  grep -qF 'job_a' "$r/quarantine" && {
    echo "the resolved codex block was retained" >&2
    return 1
  }
  return 0
}

@test "a block whose own root is missing is retained, not resolved" {
  source "$LIB"
  codex_env
  local r="$TEST_DIR/round"
  mkdir -p "$r"
  # Hand-written: review_round_quarantine refuses a codex-plugin block with no
  # root, so this is the shape a corrupted or older record would have. Probing
  # an arbitrary install is worse than refusing, so it must be kept.
  {
    printf 'id job_rootless\n'
    printf 'outcome codex-cancel-unconfirmed\n'
    printf 'mode codex-plugin\n'
    printf 'at 2026-01-01T00:00:00Z\n'
  } > "$r/quarantine"
  run review_round_quarantine_resolve "$r"
  [ "$status" -eq 1 ]
  grep -qF 'job_rootless' "$r/quarantine" || {
    echo "a block with no probe root was dropped" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'no companion root'
}

@test "the root is read PER BLOCK, not once for the whole record" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  # Block 1 carries a root; block 2 carries none. If the resolver read `root`
  # once — the way it read `id` and `mode` once before the per-block rewrite —
  # block 2 would be probed with block 1's root, get the companion's terminal
  # status, and resolve. Per block, it is retained with a named reason instead.
  #
  # This is the decisive shape here because the companion stub is deliberately
  # root-AGNOSTIC: it answers whatever path it is handed, so two different
  # valid roots cannot be told apart by behaviour. A MISSING field can.
  local r="$TEST_DIR/round"
  mkdir -p "$r"
  review_round_quarantine "$r" job_a codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root" "$TEST_DIR"
  {
    printf '\n'
    printf 'id job_rootless\n'
    printf 'outcome codex-cancel-unconfirmed\n'
    printf 'mode codex-plugin\n'
    printf 'at 2026-01-01T00:00:00Z\n'
  } >> "$r/quarantine"
  export STUB_CODEX_STATUS_SEQUENCE='completed completed'
  run review_round_quarantine_resolve "$r"
  [ "$status" -eq 1 ] || {
    echo "the rootless block resolved, so it inherited block 1's root" >&2
    printf '%s\n' "$output" >&2
    return 1
  }
  grep -qF 'job_rootless' "$r/quarantine" || {
    echo "the rootless block was dropped:" >&2
    cat "$r/quarantine" >&2
    return 1
  }
  grep -qF 'job_a' "$r/quarantine" && {
    echo "block 1 was not resolved although its own root reports terminal" >&2
    cat "$r/quarantine" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'no companion root'
}

# ---------------------------------------------------------------------------
# The symlinked-repo-path class, reproduced on Linux.
#
# This branch's first macOS CI run failed exactly one test:
# "the local-scope entry whose projectPath is the repo root wins". On macOS
# `$TMPDIR` lives under `/var/folders/…` and `/var` is a symlink to
# `/private/var`, so the canonicalized repo root never string-equals the
# `projectPath` Claude Code recorded — and `_review_codex_root_from_registry`
# compared a CANONICALIZED repo against a RAW projectPath inside jq, which
# cannot resolve a symlink.
#
# The consequence was not a cosmetic mismatch: a local-scope entry could never
# be selected on macOS, so resolution fell through to the USER-scope install
# and the job went to a different companion than the operator configured for
# this project — silently, which is the hazard the spec's own quarantine prose
# warns about.
#
# Reproduced here by reaching the fixture repo through a symlink, which is the
# recorded technique for this class in this repo. It bites on Linux, so the fix
# is pinned on every platform rather than only on the one CI runner that has a
# symlinked temp dir.
# ---------------------------------------------------------------------------

@test "review_codex_plugin_root: a local entry wins when the repo is reached through a symlink" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/local-root"
  make_companion_root "$TEST_DIR/user-root"

  # A second spelling of the SAME repo directory, via a symlink.
  local linked="$TEST_DIR/linked-repo"
  ln -s "$FAKE_REPO" "$linked"
  [ "$(cd "$linked" && pwd -P)" = "$(cd "$FAKE_REPO" && pwd -P)" ] || {
    echo "the symlink does not reach the same directory; row would be vacuous" >&2
    return 1
  }
  [ "$linked" != "$FAKE_REPO" ] || {
    echo "the two spellings are identical; row would be vacuous" >&2
    return 1
  }

  # projectPath recorded as the SYMLINKED spelling, which is what a user who
  # cd'd through the link would have had.
  write_installed "[
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",  \"version\": \"1.0.6\" },
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/local-root\", \"version\": \"1.0.6\", \"projectPath\": \"$linked\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'

  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/local-root" ] || {
    echo "the local entry lost to the user entry because the two spellings of" >&2
    echo "the repo path were compared without canonicalizing both:" >&2
    echo "  projectPath: $linked" >&2
    echo "  got:         $output" >&2
    echo "  want:        $TEST_DIR/local-root" >&2
    return 1
  }
}

@test "review_codex_plugin_root: a symlinked local entry for a DIFFERENT project still loses" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/local-root"
  make_companion_root "$TEST_DIR/user-root"
  # The converse, so canonicalizing both sides cannot have turned the match
  # into "any local entry wins".
  local other="$TEST_DIR/other-project"
  mkdir -p "$other"
  local linked="$TEST_DIR/linked-other"
  ln -s "$other" "$linked"
  write_installed "[
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",  \"version\": \"1.0.6\" },
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/local-root\", \"version\": \"1.0.6\", \"projectPath\": \"$linked\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'
  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/user-root" ] || {
    echo "a local entry for another project was selected: $output" >&2
    return 1
  }
}

@test "review_codex_plugin_root: the FIRST matching local entry wins, in array order" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/first-root"
  make_companion_root "$TEST_DIR/second-root"
  make_companion_root "$TEST_DIR/user-root"
  # The rewrite replaced jq's `[...][0]` with a shell loop, so array order has
  # to be preserved explicitly rather than by jq's indexing.
  write_installed "[
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/first-root\",  \"version\": \"1.0.6\", \"projectPath\": \"$FAKE_REPO\" },
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/second-root\", \"version\": \"1.0.6\", \"projectPath\": \"$FAKE_REPO\" },
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",   \"version\": \"1.0.6\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'
  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/first-root" ] || {
    echo "array order was not preserved by the shell loop: got $output" >&2
    return 1
  }
}

@test "review_codex_plugin_root: a local entry with no projectPath is skipped, not matched" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/local-root"
  make_companion_root "$TEST_DIR/user-root"
  # `_review_canonical_dir ""` must not resolve to the cwd and accidentally
  # match the repo root.
  write_installed "[
    { \"scope\": \"local\", \"installPath\": \"$TEST_DIR/local-root\", \"version\": \"1.0.6\" },
    { \"scope\": \"user\",  \"installPath\": \"$TEST_DIR/user-root\",  \"version\": \"1.0.6\" }
  ]"
  write_registry '[[agents]]
name = "codex"
mode = "codex-plugin"'
  run review_codex_plugin_root "$TEST_DIR/agents.toml" codex
  [ "$status" -eq 0 ]
  [ "$output" = "$TEST_DIR/user-root" ] || {
    echo "a local entry with no projectPath was selected: $output" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055 AC3b — an unconfirmed Codex cancel quarantines in PRODUCTION
#
# `skills/aux-agents/SKILL.md` states that an unconfirmed cancel "records
# `failed codex-cancel-unconfirmed <job-id>` and quarantines the round
# directory". Only the first half existed: `review_codex_job_cancel` printed
# the line and returned 1, and `review_round_quarantine … codex-plugin` had 22
# TEST call sites and zero production ones — the suite exercised a path
# production never took. So `review_round_sweep` saw an ordinary lease-expired
# dir and reclaimed it, deleting the payload and output path of a turn that by
# the token's own definition may still be running.
#
# This helper is the symmetric counterpart of `review_subagent_stop_failed`:
# one function that cannot record the outcome WITHOUT quarantining.
# ---------------------------------------------------------------------------

# cancel_unconfirmed_fixture — a round dir and a companion root, echoing the
# round dir. The round dir is a real one under the rounds parent, because
# AC3b's dispatch-side precondition requires that and a `mktemp` dir would not
# survive it later.
cancel_unconfirmed_fixture() {
  make_companion_root "$TEST_DIR/root" 1.0.6
  mkdir -p "$FAKE_REPO/.speccraft"
  review_round_dir_create spec 0055 600
}

# block_quarantine_write — make `review_round_quarantine` fail, through the
# PACKAGE'S OWN SEAM: the function is overridden for the duration of the row.
# `assert_quarantine_was_attempted` then proves the override was really reached.
#
# `conventions.md:163-185` says to reuse the package's seam and keep the
# injection uid-independent, and forbids permission bits (a no-op under root).
# A shell function override is that seam here: it is uid-independent by
# construction, needs no filesystem trick, and — the part that matters — tests
# the contract these two rows are actually about, which is the CALLER's
# behaviour when the quarantine write fails. `review_round_quarantine`'s own
# failure paths belong to, and are exercised by, the round-dir suite.
#
# ⚠ TWO EARLIER ATTEMPTS AT A FILESYSTEM INJECTION BOTH FAILED ON macOS ONLY,
# and the second failure is why this is a seam. The convention also names a
# filesystem technique — pre-create the write target as a DIRECTORY so the
# append fails `EISDIR` as any uid — and that requires knowing the writer's
# private temp name, `$dir/.quarantine.tmp.$$` (review-round.lib.sh:610):
#
#   1. an EMPTY directory there was gone by the row's cleanup line on macOS
#      (run 48601870091). The hypothesis was the writer's unguarded
#      `rm -f "$tmp"` at review-round.lib.sh:611 — GNU `rm -f` refuses a
#      directory, so perhaps BSD `rm -f` rmdir's an empty one.
#   2. a NON-EMPTY directory, which NO `rm -f` can remove (ENOTEMPTY) on any
#      userland, was ALSO removed on macOS (run 48613342883) — so that
#      hypothesis was wrong and the remover is STILL UNIDENTIFIED. What ruled
#      out the obvious suspects: `$$` cannot differ, because one of the two
#      rows calls the function directly with no `run` fork; a symlinked
#      `TMPDIR` reproducing the macOS `/var/folders` shape does not reproduce
#      it; and there is no `rm -r` anywhere in the call chain.
#
# The honest conclusion is not a third guess at the platform. It is that a test
# depending on a private temp-file name inside the code under test was the
# defect — the coupling is what made the row platform-sensitive at all. The
# seam removes the dependency entirely, so neither the unexplained macOS
# behaviour nor any future change to that temp name can red this row. The
# unexplained removal is recorded as a deferred observation rather than written
# up as a cause that has not been established.
block_quarantine_write() {
  QUARANTINE_STUB_MARKER="$TEST_DIR/quarantine-stub-args"
  rm -f "$QUARANTINE_STUB_MARKER"
  review_round_quarantine() {
    # The arguments are recorded, not just the fact of the call: a caller that
    # reached the seam with the wrong positionals would otherwise look correct.
    printf '%s\n' "$*" > "$QUARANTINE_STUB_MARKER"
    return 1
  }
}

# assert_quarantine_was_attempted — the override was reached, with the six
# positionals the production call site must pass.
#
# Without this the row has a silent-pass direction: if the function were
# renamed, the override would define a dead name, the REAL quarantine would
# succeed, and the row would fail on its outcome-token assertion with a
# diagnostic pointing at the wrong thing. This names the real cause instead.
assert_quarantine_was_attempted() {
  [ -f "$QUARANTINE_STUB_MARKER" ] || {
    echo "review_round_quarantine was never called, so the failure path under" >&2
    echo "test was never entered and this row proved nothing. Either the caller" >&2
    echo "no longer quarantines, or the function was renamed and the override" >&2
    echo "in block_quarantine_write now defines a dead name." >&2
    return 1
  }
  local args; args="$(cat "$QUARANTINE_STUB_MARKER")"
  case "$args" in
    *" codex-cancel-unconfirmed codex-plugin "*) : ;;
    *)
      echo "the quarantine was attempted with unexpected arguments: $args" >&2
      echo "expected the outcome and mode positionals to be" >&2
      echo "'codex-cancel-unconfirmed codex-plugin'" >&2
      return 1
      ;;
  esac
}

@test "review_codex_cancel_unconfirmed exists and takes four positionals" {
  source "$LIB"
  codex_env
  # EXISTENCE FIRST, explicitly. Without this the named-error rows below would
  # be satisfied by `command not found` — a non-zero status and a message that
  # happens to contain the function's name.
  command -v review_codex_cancel_unconfirmed >/dev/null 2>&1 || {
    echo "review_codex_cancel_unconfirmed is not defined; every row below would pass vacuously" >&2
    return 1
  }
  local d
  d="$(cancel_unconfirmed_fixture)"
  run review_codex_cancel_unconfirmed "$d" job-1 "$TEST_DIR/root"
  [ "$status" -ne 0 ] || {
    echo "a call missing the cwd must be refused" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'cwd' || {
    echo "the refusal must name what is missing; got: $output" >&2
    return 1
  }
}

@test "review_codex_cancel_unconfirmed quarantines before it records the outcome" {
  source "$LIB"
  codex_env
  local d
  d="$(cancel_unconfirmed_fixture)"

  run review_codex_cancel_unconfirmed "$d" job-live "$TEST_DIR/root" "$FAKE_REPO"
  # Non-zero: an unconfirmed cancel is a failure outcome, not a success.
  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qF 'failed codex-cancel-unconfirmed job-live' || {
    echo "the outcome line is missing; got: $output" >&2
    return 1
  }
  # The half that never existed.
  [ -f "$d/quarantine" ] || {
    echo "the round dir was NOT quarantined — this is defect 10" >&2
    return 1
  }
  [ "$(_review_quarantine_field "$d" outcome)" = "codex-cancel-unconfirmed" ]
  [ "$(_review_quarantine_field "$d" mode)" = "codex-plugin" ]
}

@test "review_codex_cancel_unconfirmed passes all six positionals, the last being the launch cwd" {
  source "$LIB"
  codex_env
  local d
  d="$(cancel_unconfirmed_fixture)"
  mkdir -p "$TEST_DIR/launch-cwd"

  review_codex_cancel_unconfirmed "$d" job-cwd "$TEST_DIR/root" "$TEST_DIR/launch-cwd" >/dev/null 2>&1 || true
  # AC3a records a cwd and retains a cwd-less block FOREVER, so a production
  # writer that omitted it would make every real quarantine permanently
  # unresolvable — silently, because retention is the safe direction.
  [ "$(_review_quarantine_field "$d" cwd)" = "$(cd "$TEST_DIR/launch-cwd" && pwd -P)" ] || {
    echo "the launch cwd was not recorded; got: '$(_review_quarantine_field "$d" cwd)'" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  [ -n "$(_review_quarantine_field "$d" root)" ]
}

@test "a failed quarantine write prints failed codex-quarantine-failed, not failed codex-cancel-unconfirmed" {
  source "$LIB"
  codex_env
  local d
  d="$(cancel_unconfirmed_fixture)"
  # The quarantine write cannot succeed, injected UID-INDEPENDENTLY — see
  # block_quarantine_write for the technique and why it is not `chmod 0500`.
  block_quarantine_write
  run review_codex_cancel_unconfirmed "$d" job-fail "$TEST_DIR/root" "$FAKE_REPO"
  assert_quarantine_was_attempted

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qF 'failed codex-quarantine-failed job-fail' || {
    echo "the failed-write outcome token is missing; got: $output" >&2
    return 1
  }
  # It must NOT fall through: the two are different operator situations, and
  # only the second means "the paths are being kept for you".
  if printf '%s\n' "$output" | grep -qF 'failed codex-cancel-unconfirmed'; then
    echo "a failed write must not also claim the paths were quarantined:" >&2
    printf '%s\n' "$output" >&2
    return 1
  fi
}

@test "the failed-write diagnostic names both the round dir and the job id on stderr" {
  source "$LIB"
  codex_env
  local d err
  d="$(cancel_unconfirmed_fixture)"
  err="$TEST_DIR/cu.err"
  # Same uid-independent injection as the row above — see its note.
  block_quarantine_write
  review_codex_cancel_unconfirmed "$d" job-diag "$TEST_DIR/root" "$FAKE_REPO" >/dev/null 2>"$err" || true
  assert_quarantine_was_attempted

  # Captured SEPARATELY, not via $output: bats merges stderr into $output, so
  # an $output assertion cannot tell which stream carried it — and the outcome
  # token belongs on stdout while the diagnostic belongs on stderr.
  grep -qF -- "$d" "$err" || {
    echo "the stderr diagnostic does not name the round dir:" >&2
    cat "$err" >&2
    return 1
  }
  grep -qF 'job-diag' "$err" || {
    echo "the stderr diagnostic does not name the job id:" >&2
    cat "$err" >&2
    return 1
  }
}

@test "codex-quarantine-failed is registered in REVIEW_FAILURE_REASONS" {
  source "$LIB"
  # The scan runs in BOTH directions: every reason the libs emit must be
  # registered, and every registered reason must be emitted somewhere. A
  # reason that is emitted but unregistered cannot be told from a typo.
  review_failure_reason_known codex-quarantine-failed || {
    echo "codex-quarantine-failed is not in REVIEW_FAILURE_REASONS:" >&2
    printf '%s\n' "$REVIEW_FAILURE_REASONS" >&2
    return 1
  }
  # ...and the quorum layer must treat it as non-counting, like its siblings.
  [ "$(review_attestation_outcome "failed codex-quarantine-failed job-x" 2>/dev/null || true)" != "approve" ]
}

# ---------------------------------------------------------------------------
# AC3b — ONE emitter of the cancel-unconfirmed line.
#
# The point is not tidiness. The line now PROMISES the operator that the
# payload and output path are being kept. A second emitter that does not
# quarantine makes that promise false in exactly the situation the operator
# is relying on it, and no end-to-end row can distinguish the two emitters
# from each other after the fact.
# ---------------------------------------------------------------------------

# cancel_emitter_count <dir> — how many EXECUTABLE lines under <dir> emit the
# cancel-unconfirmed token.
#
# Counts `printf`/`echo` statements, NOT occurrences of the string. The literal
# also lives in two table assignments (`REVIEW_FAILURE_REASONS` and
# `REVIEW_QUARANTINE_OUTCOMES`) and in several doc comments, so an occurrence
# count could never equal one — and worse, a target of one would be SATISFIED
# BY A COMMENT ALONE with no `printf` anywhere in the tree.
#
# `grep -r` prints one `file:line:` record per match, so `wc -l` over the whole
# recursive run is the total; `grep -c` would give a per-file count and summing
# those needs arithmetic this repo cannot assume (`bc` is absent on the CI
# image).
#
# Scoped to `*.sh`: a fenced example in a runbook is not a production emitter.
# Verified at authoring time that no `.md` under `commands/` or `skills/` holds
# an emitter-shaped line, so the scoping hides nothing today.
cancel_emitter_count() {
  grep -rE "^[[:space:]]*(printf|echo).*codex-cancel-unconfirmed" \
    --include='*.sh' "$1" 2>/dev/null | wc -l | awk '{print $1}'
}

# mutant_commands_dir — a writable copy of every shell lib under commands/spec,
# for the two control rows below. Copies rather than edits in place, because
# these rows mutate the tree and must leave the checkout byte-identical.
mutant_commands_dir() {
  local mdir="$TEST_DIR/commands-mutant"
  rm -rf "$mdir"
  mkdir -p "$mdir/spec"
  cp "$PLUGIN_DIR"/commands/spec/*.sh "$mdir/spec/"
  printf '%s\n' "$mdir"
}

@test "exactly one production printf under commands/ emits the cancel-unconfirmed token" {
  local n
  n="$(cancel_emitter_count "$PLUGIN_DIR/commands")"
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 executable emitter of the cancel-unconfirmed token, found $n:" >&2
    grep -rnE "^[[:space:]]*(printf|echo).*codex-cancel-unconfirmed" \
      --include='*.sh' "$PLUGIN_DIR/commands" >&2
    echo "the line promises the operator their paths are being kept; only the" >&2
    echo "quarantining helper may make that promise." >&2
    return 1
  }
}

@test "the emitter count bites on a second printf added anywhere under commands/" {
  local mdir base after
  mdir="$(mutant_commands_dir)"
  base="$(cancel_emitter_count "$mdir")"

  # Added to a DIFFERENT file from the one under test, so the row above cannot
  # pass by only ever looking at review-codex.lib.sh.
  cat >> "$mdir/spec/review-round.lib.sh" <<'EOS'
  printf 'failed codex-cancel-unconfirmed %s\n' "$job_id"
EOS

  after="$(cancel_emitter_count "$mdir")"
  [ "$after" -eq $((base + 1)) ] || {
    echo "a second emitter did not move the count: base=$base after=$after" >&2
    echo "the counting expression is inert and the row above proves nothing." >&2
    return 1
  }
}

@test "rewording the comment does not change the emitter count" {
  local mdir base after
  mdir="$(mutant_commands_dir)"
  base="$(cancel_emitter_count "$mdir")"

  # The complement of the row above, and this repo's own recorded trap: a
  # whole-file phrase grep is satisfied by the prose that EXPLAINS the code.
  # The second line even contains the word `printf`, so a looser pattern that
  # merely looked for `printf.*token` anywhere on the line would miscount it.
  cat >> "$mdir/spec/review-round.lib.sh" <<'EOS'
# A reworded note about the codex-cancel-unconfirmed outcome.
# Historically this path did: printf 'failed codex-cancel-unconfirmed %s\n'
EOS

  after="$(cancel_emitter_count "$mdir")"
  [ "$after" -eq "$base" ] || {
    echo "prose changed the emitter count: base=$base after=$after" >&2
    echo "the count must track executable emitters, not documentation." >&2
    return 1
  }
}

@test "review_codex_job_cancel is a pure predicate and prints nothing on the unconfirmed path" {
  source "$LIB"
  codex_env
  make_companion_root "$TEST_DIR/root" 1.0.6
  export STUB_CODEX_CANCEL_CONFIRMS=0
  export STUB_CODEX_STATUS_SEQUENCE='running'

  run review_codex_job_cancel "$TEST_DIR/root" task-silent "$FAKE_REPO"
  # It still DETECTS the unconfirmed cancel...
  [ "$status" -ne 0 ]
  # ...but it does not RECORD it. Its own stderr is already suppressed on this
  # path, so an empty `$output` under bats' merged streams is the whole claim:
  # nothing on either stream. A detector that also records is a second emitter,
  # and the quarantine the line promises is not in its reach.
  [ -z "$output" ] || {
    echo "review_codex_job_cancel must emit nothing on the unconfirmed path; got:" >&2
    printf '%s\n' "$output" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC3b — the round dir is DERIVED from the artifact, and VALIDATED.
#
# The round dir must not arrive as a new positional: `review_dispatch_agent`
# is `<toml> <agent> <artifact> [cwd] [timeout-s]` with two OPTIONAL trailing
# positionals and all three shipped sites pass three arguments, so inserting
# at 4 changes what every existing call means and appending at 6 leaves an
# optional positional a caller can omit with no error — defect 2's shape,
# reintroduced by the fix for defect 10.
#
# So it is `dirname "$art"`, validated rather than assumed. Every row below
# runs the SHIPPED invocation (`review_dispatch_agent`), per AC8b(ii): a grep
# for the helper's name would pass against a dispatcher that never calls it.
# ---------------------------------------------------------------------------

# round_dispatch_env — the shipped codex-plugin dispatch wired up, plus a LIVE
# round dir under the canonical parent.
#
# SETS `CODEX_ROUND_DIR` and `CODEX_ART`; prints nothing, and is called without
# command substitution, for the reason `live_round_art` spells out. It also
# sets `REVIEW_CODEX_POLL_INTERVAL_S`, which a subshell would have silently
# discarded — leaving the short-timeout rows polling on the 5 s default.
#
# Uses the PLAIN stub, which `codex_env` already symlinks in, rather than the
# cwd-keyed one: it is the only stub with a knob for an UNCONFIRMED cancel
# (`STUB_CODEX_CANCEL_CONFIRMS=0`). The cwd-keyed stub's cancel always lands in
# the store it was aimed at and writes `cancelled` there, so it can only ever
# produce a CONFIRMED cancel — useless for the append row below.
round_dispatch_env() {
  make_companion_root "$TEST_DIR/root" 1.0.6
  # `codex_dispatch_registry` already creates the live round dir and exports
  # it, so this reuses that ONE dir rather than publishing a second alongside
  # it — two live rounds in the parent would make the refusal diagnostics
  # below ambiguous about which dir they are talking about.
  codex_dispatch_registry
  mkdir -p "$TEST_DIR/job-store"
  REVIEW_CODEX_POLL_INTERVAL_S=1
  : > "$ARGV_LOG"
}

# round_art <dir> — a payload artifact inside <dir>, echoing its path.
round_art() {
  printf 'Reply with a verdict.\n' > "$1/codex.payload"
  printf '%s\n' "$1/codex.payload"
}

# a_job_was_launched — did the dispatcher actually reach `task`? A refusal that
# fires after the launch leaves a real Codex turn running with nothing to
# quarantine, which is the exact situation the precondition exists to prevent.
a_job_was_launched() {
  grep -qE 'codex-companion\.mjs task( |$)' "$ARGV_LOG"
}

@test "a codex-plugin dispatch whose artifact is not inside a round dir is refused by name, with NO job launched" {
  source "$LIB"
  codex_env
  round_dispatch_env
  local art="$TEST_DIR/loose.payload"
  printf 'Reply with a verdict.\n' > "$art"
  : > "$ARGV_LOG"

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$art" "$TEST_DIR/job-store" 10
  [ "$status" -ne 0 ] || {
    echo "an artifact in no round dir was dispatched anyway; output: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'is not a direct child of the review-rounds parent' || {
    echo "the refusal does not name the clause it failed; got: $output" >&2
    return 1
  }
  if a_job_was_launched; then
    echo "a job was LAUNCHED before the refusal, so there is a live Codex turn" >&2
    echo "and no round dir to quarantine it with:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}

@test "the same shipped invocation with a valid round artifact dispatches normally" {
  source "$LIB"
  codex_env
  round_dispatch_env
  local art="$CODEX_ART"
  : > "$ARGV_LOG"

  # The PAIRED POSITIVE. Without it a dispatcher that refused every artifact
  # would satisfy the negative above.
  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$art" "$TEST_DIR/job-store" 10
  [ "$status" -eq 0 ] || {
    echo "a valid round artifact was refused; status=$status output: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'verdict:' || {
    echo "no verdict came back; got: $output" >&2
    return 1
  }
  a_job_was_launched || {
    echo "no job was launched, so the negative above is about a dispatcher that" >&2
    echo "refuses everything rather than about the round dir:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "a nested directory under the round parent is refused by name" {
  source "$LIB"
  codex_env
  local d nested art
  round_dispatch_env
  d="$CODEX_ROUND_DIR"
  nested="$d/nested"
  mkdir -p "$nested"
  # The nested dir is given a VALID LEASE, copied from its parent. Without
  # that, this row would pass merely because the nested dir has no lease and
  # the DEPTH clause — the one that matters — would go untested.
  cp "$d/lease" "$nested/lease"
  art="$(round_art "$nested")"
  : > "$ARGV_LOG"

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$art" "$TEST_DIR/job-store" 10
  [ "$status" -ne 0 ] || {
    echo "a nested dir was accepted; output: $output" >&2
    return 1
  }
  # `review_round_sweep` iterates DIRECT CHILDREN only, so a quarantine written
  # one level down protects nothing at all — the sweep never visits it.
  printf '%s\n' "$output" | grep -qF 'is not a direct child of the review-rounds parent' || {
    echo "the refusal does not name the depth clause; got: $output" >&2
    return 1
  }
  if a_job_was_launched; then
    echo "a job was launched before the refusal:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}

@test "a direct child whose lease has expired is refused by name" {
  source "$LIB"
  codex_env
  local d art
  round_dispatch_env
  d="$CODEX_ROUND_DIR"
  art="$CODEX_ART"
  # Expired in the past: a concurrent sweep can reclaim this dir before the
  # cancel path writes anything into it.
  review_round_lease_write "$d" "$(( $(date +%s) - 10 ))"
  review_round_lease_expired "$d" || {
    echo "the fixture did not actually expire the lease; the row proves nothing" >&2
    cat "$d/lease" >&2
    return 1
  }
  : > "$ARGV_LOG"

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$art" "$TEST_DIR/job-store" 10
  [ "$status" -ne 0 ] || {
    echo "an expired round dir was accepted; output: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'lease has expired' || {
    echo "the refusal does not name the lease clause; got: $output" >&2
    return 1
  }
  if a_job_was_launched; then
    echo "a job was launched before the refusal:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}

@test "a round dir already carrying a subagent-stop-failed block still accepts a codex-plugin dispatch" {
  source "$LIB"
  codex_env
  local d art
  round_dispatch_env
  d="$CODEX_ROUND_DIR"
  art="$CODEX_ART"

  # An UNRELATED agent's quarantine. Refusing a dir that already holds a block
  # would lose this reviewer to another agent's failure — silently, since at
  # the round layer it reads as one more unavailable agent — and would make the
  # two-block case the writer exists to serve unreachable in production.
  review_round_quarantine "$d" sub-reviewer-1 subagent-stop-failed subagent
  [ "$(review_round_quarantine_count "$d")" -eq 1 ]

  # An unconfirmed cancel: the job never reaches a terminal status, and the
  # cancel reports success while the confirming status still shows it running.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  export STUB_CODEX_CANCEL_CONFIRMS=0
  : > "$ARGV_LOG"

  run review_dispatch_agent "$TEST_DIR/agents.toml" codex "$art" "$TEST_DIR/job-store" 2
  [ "$status" -ne 0 ]
  # Accepted, not refused: a job really was launched.
  a_job_was_launched || {
    echo "the dispatch never launched, so this row is not about the quarantine" >&2
    echo "state at all; output: $output" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'failed codex-cancel-unconfirmed' || {
    echo "the unconfirmed cancel was not recorded; got: $output" >&2
    return 1
  }
  # ...and it APPENDS. Round 8's defect was a fresh single record overwriting
  # the first reviewer's handle.
  [ "$(review_round_quarantine_count "$d")" -eq 2 ] || {
    echo "expected 2 quarantine blocks, got $(review_round_quarantine_count "$d"):" >&2
    cat "$d/quarantine" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC3b — the CONSEQUENCE, end to end.
#
# Everything above is about the parts. This is the only thing the operator
# actually cares about: a job that may still be running does not have its
# payload deleted out from under it.
# ---------------------------------------------------------------------------

# unconfirmed_dispatch — run the shipped dispatch with a job that never
# terminates and a cancel that reports success while the job keeps running.
# Echoes the dispatch's stdout.
unconfirmed_dispatch() {
  STUB_CODEX_STATUS_SEQUENCE='running' \
    STUB_CODEX_CANCEL_CONFIRMS=0 \
    review_dispatch_agent "$TEST_DIR/agents.toml" codex "$CODEX_ART" \
      "$TEST_DIR/job-store" 2 2>/dev/null || true
}

# expire_lease <dir> — put the lease in the past so the next sweep considers it.
expire_lease() {
  review_round_lease_write "$1" "$(( $(date +%s) - 60 ))"
}

@test "a dispatch whose job outlives its budget and whose cancel cannot be confirmed leaves the round dir quarantined" {
  source "$LIB"
  codex_env
  round_dispatch_env
  local d out
  d="$CODEX_ROUND_DIR"
  # The round's own output path, which review.md:155 redirects dispatch stdout
  # into. It is half of what the operator needs, so it must survive too.
  printf 'partial reviewer output\n' > "$d/codex.out"

  out="$(unconfirmed_dispatch)"
  printf '%s\n' "$out" | grep -qF 'failed codex-cancel-unconfirmed' || {
    echo "the scenario did not produce an unconfirmed cancel; got: $out" >&2
    return 1
  }
  [ -f "$d/quarantine" ] || {
    echo "the round dir was not quarantined by the shipped dispatch path" >&2
    return 1
  }

  # Now let the lease expire and run the sweep the operator's next round runs.
  #
  # The job must still report NON-TERMINAL during the sweep, and that is the
  # premise rather than a fixture detail: AC3a's resolver probes the recorded
  # root and cwd, and a block whose job has finished is CORRECTLY released. The
  # first draft of this row let the stub default to `completed`, so the sweep
  # resolved the block and reclaimed the dir — the right behaviour for the
  # wrong scenario. Retention is conditional on the reviewer possibly still
  # running, which is the only thing that makes keeping the paths worth doing.
  expire_lease "$d"
  local swept
  swept="$(STUB_CODEX_STATUS_SEQUENCE='running' review_round_sweep)"

  [ -d "$d" ] || {
    echo "the sweep RECLAIMED a quarantined round dir" >&2
    printf '%s\n' "$swept" >&2
    return 1
  }
  [ -f "$CODEX_ART" ] || {
    echo "the payload was deleted; there is nothing left to finish the turn with" >&2
    return 1
  }
  [ -f "$d/codex.out" ] || {
    echo "the agent output path was deleted" >&2
    return 1
  }
  # ...and it REPORTS, so the retention is visible rather than silent.
  printf '%s\n' "$swept" | grep -qF "$d: quarantined codex-cancel-unconfirmed" || {
    echo "the sweep did not report the retained dir; got:" >&2
    printf '%s\n' "$swept" >&2
    return 1
  }
}

@test "exactly one outcome line is recorded for that agent" {
  source "$LIB"
  codex_env
  round_dispatch_env
  local out n
  out="$(unconfirmed_dispatch)"

  # This is what actually covers the emitter count's variable-built hole: a
  # second emitter spelled any way at all shows up here as a second line,
  # and the retention assertions above would pass with one present.
  n="$(printf '%s\n' "$out" | grep -cE '^(failed|timeout|verdict:)' || true)"
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 outcome line, got $n:" >&2
    printf '%s\n' "$out" >&2
    return 1
  }
  printf '%s\n' "$out" | grep -qE '^failed codex-cancel-unconfirmed ' || {
    echo "the single line is not the cancel-unconfirmed outcome; got: $out" >&2
    return 1
  }
}

@test "reverting the helper to a bare printf lets the same sweep reclaim the dir and delete the payload" {
  source "$LIB"
  codex_env
  round_dispatch_env
  local d
  d="$CODEX_ROUND_DIR"

  # POSITIVE CONTROL first, in this very row: the real lib must retain the dir
  # under this exact scenario, or "the mutant lost it" proves nothing about the
  # quarantine and everything about a broken fixture.
  unconfirmed_dispatch >/dev/null
  expire_lease "$d"
  # Still running, so the block cannot be resolved — see the note on the row
  # above for why that is the premise and not a fixture convenience.
  STUB_CODEX_STATUS_SEQUENCE='running' review_round_sweep >/dev/null
  [ -d "$d" ] && [ -f "$CODEX_ART" ] || {
    echo "the unmutated lib did not retain the dir, so this row cannot bite" >&2
    return 1
  }

  # Now the pre-AC3b behaviour: the outcome line with no quarantine behind it.
  # Neutering the condition leaves the helper printing exactly what it printed
  # before this spec, which is the state defect 10 describes.
  local mdir
  mdir="$(mutant_lib_dir 's/if ! review_round_quarantine .*/if ! true; then/')" || {
    echo "the mutation changed nothing — there is no quarantine call to neuter" >&2
    return 1
  }

  # A second round dir, so the first one's surviving quarantine cannot make the
  # mutant look protected.
  local d2 art2
  d2="$(review_round_dir_create spec 0055 600)"
  art2="$d2/codex.payload"
  printf 'Reply with a verdict.\n' > "$art2"

  local mout
  mout="$(STUB_CODEX_STATUS_SEQUENCE='running' STUB_CODEX_CANCEL_CONFIRMS=0 \
    bash -c '
      . "$1/review.lib.sh"
      REVIEW_CODEX_POLL_INTERVAL_S=1
      _review_codex_dispatch "$2" codex "$3" "$4" 2
    ' _ "$mdir" "$TEST_DIR/agents.toml" "$art2" "$TEST_DIR/job-store" 2>/dev/null || true)"

  printf '%s\n' "$mout" | grep -qF 'failed codex-cancel-unconfirmed' || {
    echo "the mutant did not reach the cancel path; got: $mout" >&2
    return 1
  }
  [ ! -f "$d2/quarantine" ] || {
    echo "the mutant still quarantined; the mutation did not take effect" >&2
    return 1
  }

  expire_lease "$d2"
  review_round_sweep >/dev/null
  if [ -d "$d2" ]; then
    echo "the mutant's dir survived, so the sweep is not the mechanism and" >&2
    echo "this row does not demonstrate what the quarantine buys" >&2
    return 1
  fi
  [ ! -f "$art2" ] || {
    echo "the payload survived a reclaimed dir, which should be impossible" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055, review remediation (T41/T42) — an unconfirmed cancel ALWAYS
# produces exactly one named outcome.
#
# Found by the scoped review round: the liveness check runs only before the
# launch, and a job may run as long as the round's lease (both default 600 s),
# so a sweep can legitimately reclaim the dir before the cancel path runs.
# `review_codex_cancel_unconfirmed` then returned 2 with no stdout and the
# dispatch swallowed it with `|| true`, so the round recorded NOTHING about a
# reviewer that may still be running — step 4 filed a generic
# `attestation-failed` instead.
# ---------------------------------------------------------------------------

@test "a cancel whose round dir vanished still emits exactly one named outcome" {
  source "$LIB"
  codex_env
  local d out n
  d="$(cancel_unconfirmed_fixture)"
  # The race, made deterministic: the dir is gone by the time the cancel path
  # reaches it.
  rm -rf "$d"
  [ ! -d "$d" ]

  out="$(review_codex_cancel_unconfirmed "$d" job-vanished "$TEST_DIR/root" "$FAKE_REPO" 2>/dev/null || true)"

  n="$(printf '%s\n' "$out" | grep -cE '^failed ' || true)"
  [ "$n" -eq 1 ] || {
    echo "expected exactly 1 named outcome line, got $n:" >&2
    printf '%s\n' "$out" >&2
    echo "with none, the round loses the fact that a reviewer may still be" >&2
    echo "running and files a generic attestation-failed instead." >&2
    return 1
  }
  # Nothing is protected, so it is the quarantine-failed token, not the
  # cancel-unconfirmed one — only the latter means "your paths are kept".
  printf '%s\n' "$out" | grep -qxF 'failed codex-quarantine-failed job-vanished' || {
    echo "the outcome is not the quarantine-failed token with its job id; got: $out" >&2
    return 1
  }
}

@test "a genuinely missing argument is still a caller error with no outcome line" {
  source "$LIB"
  codex_env
  local d out
  d="$(cancel_unconfirmed_fixture)"
  # The complement of the row above, so "always emit a token" does not quietly
  # become "turn every programming error into a round outcome". Without a job
  # id there is nothing actionable to print anyway.
  run review_codex_cancel_unconfirmed "$d" "" "$TEST_DIR/root" "$FAKE_REPO"
  [ "$status" -eq 2 ] || {
    echo "a missing job id must stay a caller error (exit 2); got $status: $output" >&2
    return 1
  }
  out="$(review_codex_cancel_unconfirmed "$d" "" "$TEST_DIR/root" "$FAKE_REPO" 2>/dev/null || true)"
  [ -z "$out" ] || {
    echo "a caller error must emit no outcome line; got: $out" >&2
    return 1
  }
}
