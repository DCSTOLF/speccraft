#!/usr/bin/env bats
# Spec 0055 AC7 — every hook command survives a plugin root containing a space.
#
# All five entries in `hooks/hooks.json` interpolate the placeholder BARE:
#
#     ${CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh
#
# Claude Code hands that string to a shell, which word-splits it. Installed
# under `~/Library/Application Support/...`, or any path with a space, the
# shell tries to execute the first word and the hook NEVER RUNS — and it fails
# in the worst available way, because a hook that does not run looks exactly
# like a hook that ran and had nothing to say. The TDD guard, the drift scan
# and the session-start memory injection would all be silently absent.
#
# WHAT THIS FILE REFUSES TO DO. A grep for a quote character somewhere in the
# file is not the check — it passes while four of five entries are still bare,
# and it passes on a quote in a comment. So:
#
#   1. the quoting row asserts it SAW FIVE command entries, so it cannot pass
#      on a file whose structure changed under it;
#   2. the bite row builds FIVE mutants, one per entry, because a single
#      re-introduced bare placeholder is the realistic regression;
#   3. the load-bearing row EXECUTES each command string from a root whose
#      path contains a space and requires a marker per hook. No static
#      assertion can establish that, and this is the only row that would have
#      caught the defect as an operator meets it.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  HJ="$PLUGIN_DIR/hooks/hooks.json"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
  # The space is the point, and it is in a path COMPONENT rather than only at
  # the end, so a fix that merely trims cannot pass.
  SPACED="$TEST_DIR/plugin dir with space"
}

teardown() {
  rm -rf "$TEST_DIR"
}

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

# hook_commands [<file>] — every `command` string, one per line.
hook_commands() {
  jq -r '[.hooks[][].hooks[].command] | .[]' "${1:-$HJ}"
}

# command_count [<file>]
command_count() {
  jq -r '[.hooks[][].hooks[].command] | length' "${1:-$HJ}"
}

# quoted_count [<file>] — entries whose placeholder is inside double quotes.
quoted_count() {
  jq -r '[.hooks[][].hooks[].command]
         | map(select(test("\"\\$\\{CLAUDE_PLUGIN_ROOT\\}")))
         | length' "${1:-$HJ}"
}

# hook_scripts [<file>] — the `hooks/<name>.sh` basenames the commands invoke.
hook_scripts() {
  hook_commands "${1:-$HJ}" \
    | grep -oE 'hooks/[A-Za-z0-9_.-]+\.sh' \
    | sed 's|^hooks/||' \
    | sort -u
}

# unquote_one <file> <script-basename> — a mutant with exactly ONE entry's
# placeholder put back to the bare form. Built with `jq` rather than `sed` so
# the escaping is the serializer's problem and the mutant is valid JSON by
# construction — a malformed mutant would fail the row for the wrong reason.
unquote_one() {
  jq --arg n "$2" '
    .hooks |= with_entries(
      .value |= map(.hooks |= map(
        if (.command | contains("/hooks/" + $n))
        then .command = "${CLAUDE_PLUGIN_ROOT}/hooks/" + $n
        else . end
      ))
    )' "$1"
}

# install_marker_stubs — a stub per referenced hook script under the SPACED
# root. Each stub records that it ran, and nothing else: the hooks' real
# behaviour is tested elsewhere and is not what this file is about.
install_marker_stubs() {
  local name
  mkdir -p "$SPACED/hooks" "$TEST_DIR/markers"
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    {
      printf '#!/usr/bin/env bash\n'
      printf 'printf "ran\\n" > "%s/markers/%s"\n' "$TEST_DIR" "$name"
    } > "$SPACED/hooks/$name"
    chmod +x "$SPACED/hooks/$name"
  done < <(hook_scripts)
}

# run_commands_from <file> — run every command string from <file> with
# CLAUDE_PLUGIN_ROOT set to the spaced root. Returns 0 always; the markers are
# the oracle, not the exit status, because a word-split command exits non-zero
# in a way a caller could mistake for a hook's own refusal.
run_commands_from() {
  local cmd
  while IFS= read -r cmd; do
    [ -n "$cmd" ] || continue
    CLAUDE_PLUGIN_ROOT="$SPACED" sh -c "$cmd" </dev/null >/dev/null 2>&1 || true
  done < <(hook_commands "$1")
  return 0
}

missing_markers() {
  local name missing=""
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    [ -f "$TEST_DIR/markers/$name" ] || missing="$missing $name"
  done < <(hook_scripts)
  printf '%s' "${missing# }"
}

# ---------------------------------------------------------------------------
# premise rows — without these every row below can pass on a changed file
# ---------------------------------------------------------------------------

@test "hooks.json is valid JSON and holds exactly five command entries" {
  jq -e . "$HJ" >/dev/null || {
    echo "hooks/hooks.json is not valid JSON" >&2
    return 1
  }
  local n; n="$(command_count)"
  [ "$n" -eq 5 ] || {
    echo "expected 5 hook commands, found $n — if a hook was added or removed," >&2
    echo "this count and the five-mutant row below both need updating" >&2
    hook_commands >&2
    return 1
  }
}

@test "every hook command interpolates CLAUDE_PLUGIN_ROOT at all" {
  # The placeholder is what makes the quoting question exist. A command that
  # hard-coded a path would pass the quoting row trivially and be a worse bug.
  local cmd n=0
  while IFS= read -r cmd; do
    [ -n "$cmd" ] || continue
    case "$cmd" in
      *CLAUDE_PLUGIN_ROOT*) n=$((n + 1)) ;;
      *) echo "command does not use CLAUDE_PLUGIN_ROOT: $cmd" >&2; return 1 ;;
    esac
  done < <(hook_commands)
  [ "$n" -eq 5 ] || { echo "saw $n commands, expected 5" >&2; return 1; }
}

@test "the marker-stub harness finds the five hook scripts and runs them" {
  # Premise for the execution rows: if the stub installer or the marker check
  # is broken, the spaced-path row cannot distinguish a quoting bug from a
  # harness bug — and the safe-looking direction is the wrong one.
  local n; n="$(hook_scripts | grep -c .)"
  [ "$n" -eq 5 ] || {
    echo "expected 5 hook scripts, derived $n:" >&2
    hook_scripts >&2
    return 1
  }
  install_marker_stubs
  # Run them DIRECTLY, with no placeholder and no quoting involved, so this row
  # tests only the harness.
  local name
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    "$SPACED/hooks/$name" </dev/null
  done < <(hook_scripts)
  [ -z "$(missing_markers)" ] || {
    echo "the harness itself failed to record: $(missing_markers)" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC7 — the static shape
# ---------------------------------------------------------------------------

@test "no hook command field carries a bare unquoted CLAUDE_PLUGIN_ROOT" {
  local n q
  n="$(command_count)"
  q="$(quoted_count)"
  # Asserted as a COUNT against the number of entries seen, not as the absence
  # of a pattern: an absence grep over this file passes the moment the JSON
  # structure changes and the extractor returns nothing at all.
  [ "$n" -eq 5 ] || { echo "saw $n commands, expected 5" >&2; return 1; }
  [ "$q" -eq "$n" ] || {
    echo "$q of $n hook commands quote the placeholder; these do not:" >&2
    jq -r '.hooks[][].hooks[].command
           | select(test("\"\\$\\{CLAUDE_PLUGIN_ROOT\\}") | not)' "$HJ" >&2
    echo "an unquoted placeholder word-splits on any plugin root with a space," >&2
    echo "and the hook then does not run at all." >&2
    return 1
  }
}

@test "the quoting row bites on any single re-introduced bare placeholder" {
  local name mutant q n
  n="$(command_count)"
  # FIVE mutants, one per entry. A single bare placeholder is the realistic
  # regression — a check satisfied by "some entry is quoted" would pass on it.
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    mutant="$TEST_DIR/mutant-$name.json"
    unquote_one "$HJ" "$name" > "$mutant"
    jq -e . "$mutant" >/dev/null || {
      echo "the mutant for $name is not valid JSON; the mutation is wrong, not the code" >&2
      return 1
    }
    [ "$(command_count "$mutant")" -eq "$n" ] || {
      echo "the mutant for $name changed the command count; it must only unquote" >&2
      return 1
    }
    q="$(quoted_count "$mutant")"
    [ "$q" -eq $((n - 1)) ] || {
      echo "unquoting $name left $q of $n quoted, expected $((n - 1)):" >&2
      hook_commands "$mutant" >&2
      return 1
    }
  done < <(hook_scripts)
}

# ---------------------------------------------------------------------------
# AC7 — the behaviour, which is the part a grep cannot reach
# ---------------------------------------------------------------------------

@test "all five hooks execute from a plugin root containing a space" {
  install_marker_stubs
  run_commands_from "$HJ"
  local missing; missing="$(missing_markers)"
  [ -z "$missing" ] || {
    echo "these hooks did not run from a plugin root with a space: $missing" >&2
    echo "the command strings, as shipped:" >&2
    hook_commands >&2
    echo "root used: $SPACED" >&2
    return 1
  }
}

@test "the spaced-path row fails on the pre-fix unquoted command" {
  # The control for the row above, and it has to exist: once the fix lands that
  # row passes, and nothing would then show it could ever have failed. Every
  # entry is reverted to the bare form and NOT ONE marker may appear.
  local name mutant="$TEST_DIR/all-bare.json"
  cp "$HJ" "$mutant"
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    unquote_one "$mutant" "$name" > "$mutant.tmp" && mv "$mutant.tmp" "$mutant"
  done < <(hook_scripts)
  [ "$(quoted_count "$mutant")" -eq 0 ] || {
    echo "the all-bare mutant still has quoted entries; the mutation is wrong" >&2
    return 1
  }

  install_marker_stubs
  run_commands_from "$mutant"
  local ran=""
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    [ ! -f "$TEST_DIR/markers/$name" ] || ran="$ran $name"
  done < <(hook_scripts)
  [ -z "$ran" ] || {
    echo "a bare placeholder still ran from a spaced root:$ran" >&2
    echo "so the spaced-path row proves nothing — check that \$SPACED really" >&2
    echo "contains a space and that the stubs are not on PATH" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC7 — the shipped validator agrees
# ---------------------------------------------------------------------------

@test "claude plugin validate reports no hook-quoting warning" {
  command -v claude >/dev/null 2>&1 || skip "the claude CLI is not on PATH"
  # ⚠ THE EXIT STATUS IS NOT THE ORACLE. The validator exits 0 whether or not
  # it warns, so branching on `$status` would make this row inert (plan.md §6
  # ruling 6). Its OUTPUT is the oracle.
  local out
  out="$(cd "$PLUGIN_DIR" && claude plugin validate . 2>&1 || true)"
  printf '%s\n' "$out" | grep -qiE 'unquoted|quote.*CLAUDE_PLUGIN_ROOT|CLAUDE_PLUGIN_ROOT.*quote' && {
    echo "the validator still reports a quoting warning:" >&2
    printf '%s\n' "$out" | grep -iE 'unquoted|quote' >&2
    return 1
  }
  return 0
}
