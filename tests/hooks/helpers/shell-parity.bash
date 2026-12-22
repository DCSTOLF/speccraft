#!/usr/bin/env bash
# Spec 0056 T7 (AC4) — the bash/zsh PARITY HARNESS, extracted from
# `tests/hooks/spec-review-shell-parity.bats` so a second consumer can reuse it
# instead of growing a second copy.
#
# ONE harness, two consumers. AC4 says to reuse the self-tested harness rather
# than write another, and the reason is what the harness is FOR: it exists
# because `tests/hooks/lib-zsh-safety.bats` proves every lib SOURCES under zsh,
# which only runs top-level assignments and function definitions. The function
# BODIES are where the two shells disagree, and a second harness would be a
# second thing that might not actually run them.
#
# CONTRACT — the consuming .bats file's `setup()` MUST define:
#
#   PLUGIN_DIR  repo root
#   TEST_DIR    a writable scratch dir (the probe script is written there)
#   REPO        the fixture repo the probe runs from
#   LIB         the lib sourced into every probe, FIRST
#
# `LIB` is deliberately a variable rather than hardcoded to `review.lib.sh`:
# `spec-review-shell-parity.bats` points it at the review lib, while
# `lib-shell-parity-globs.bats` points it at whichever lib owns the glob under
# test. Hardcoding it would have forced the second consumer to source an
# unrelated lib into every probe.
#
# AND THE HARNESS MUST BE ABLE TO FAIL. Every consumer carries its own pair of
# self-check rows — one probe that MUST differ between the shells, one that must
# not. Without them a consumer passes vacuously, which is exactly the coverage
# gap this harness was written to end. zsh is REQUIRED, never silent-skipped;
# ci.yml installs it, and a silent skip turns the whole file back into the
# illusion of coverage.

require_zsh() {
  command -v zsh >/dev/null 2>&1 || {
    echo "zsh is REQUIRED for this file and must never be silent-skipped (ci.yml installs it)." >&2
    return 1
  }
}

# in_shell <shell> <script> — run <script> with the lib sourced, in <shell>,
# from the fixture repo. Written to a file rather than passed with -c so the
# quoting of the script under test is not itself part of the experiment.
in_shell() {
  local sh="$1" script="$2" f="$TEST_DIR/probe.$$.sh"
  {
    printf '. %s\n' "$LIB"
    printf '%s\n' "$script"
  } > "$f"
  ( cd "$REPO" && "$sh" "$f" 2>&1 )
}

# parity <description> <script> — the core assertion: both shells produce the
# same stdout for the same script. Prints both sides on failure, because
# "they differ" without the two values is not diagnosable.
parity() {
  local what="$1" script="$2" a b
  require_zsh || return 1
  a="$(in_shell bash "$script")"
  b="$(in_shell zsh  "$script")"
  [ "$a" = "$b" ] || {
    echo "SHELL PARITY FAILURE: $what" >&2
    echo "  bash: [$a]" >&2
    echo "  zsh:  [$b]" >&2
    return 1
  }
}

# in_shell_with <shell> <extra-lib> <script> — `in_shell` plus one ADDITIONAL
# lib sourced after `review.lib.sh`.
#
# `review.lib.sh` chains `review-round.lib.sh` and `review-codex.lib.sh`, so
# their bodies are already in scope for `parity`. `commands/spec/new.lib.sh` is
# NOT chained from anything — it is sourced directly by `commands/spec/new.md`
# — so its helpers are invisible to the plain harness and a row calling them
# would compare two identical "command not found" messages and PASS.
in_shell_with() {
  local sh="$1" extra="$2" script="$3" f="$TEST_DIR/probe-x.$$.sh"
  {
    printf '. %s\n' "$LIB"
    [ -z "$extra" ] || printf '. %s\n' "$extra"
    printf '%s\n' "$script"
  } > "$f"
  ( cd "$REPO" && "$sh" "$f" 2>&1 )
}

# in_shell_split <shell> <extra-lib> <script> <stdout-file> <stderr-file> —
# `in_shell_with` with the two streams captured SEPARATELY instead of merged.
#
# `in_shell` folds stderr into stdout, which is right for `parity`: a diagnostic
# is part of what the two shells must agree on. It is wrong for a row that has
# to tell "the function ran and printed nothing" apart from "the shell died
# before the function ran and the glob error landed on stderr" — merged, both
# are just text. Spec 0056 AC4 needs that distinction, so this variant keeps
# them apart and returns the shell's own exit status.
in_shell_split() {
  local sh="$1" extra="$2" script="$3" o="$4" e="$5" f="$TEST_DIR/probe-split.$$.sh"
  {
    printf '. %s\n' "$LIB"
    [ -z "$extra" ] || printf '. %s\n' "$extra"
    printf '%s\n' "$script"
  } > "$f"
  ( cd "$REPO" && "$sh" "$f" ) > "$o" 2> "$e"
}

# parity_lib <extra-lib> <description> <script> — `parity` with an extra lib.
parity_lib() {
  local extra="$1" what="$2" script="$3" a b
  require_zsh || return 1
  a="$(in_shell_with bash "$extra" "$script")"
  b="$(in_shell_with zsh  "$extra" "$script")"
  [ "$a" = "$b" ] || {
    echo "SHELL PARITY FAILURE: $what" >&2
    echo "  bash: [$a]" >&2
    echo "  zsh:  [$b]" >&2
    return 1
  }
}
