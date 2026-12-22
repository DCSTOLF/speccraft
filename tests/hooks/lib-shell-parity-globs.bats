#!/usr/bin/env bats
# Spec 0056 AC3/AC4/AC5 — the eight unguarded globs, executed in BOTH shells.
#
# `tests/hooks/lib-zsh-safety.bats` proves every lib SOURCES under zsh. That
# only runs top-level assignments and function definitions. The eight globs
# this spec converts are all inside function BODIES, and the body is where the
# two shells disagree:
#
#     for d in "$tree"/[0-9][0-9][0-9][0-9]-*; do
#
# Under bash an unmatched glob expands to the pattern itself, the `[ -d "$d" ]`
# guard on the next line rejects it, and the loop `continue`s. Under zsh the
# default `nomatch` option makes an unmatched glob a FATAL ERROR: the script
# dies at the `for` line, before the guard is ever reached. The guard on every
# one of the eight sites is therefore the MARKER of the bug, not a fix for it —
# and `|| true` at the call site does not rescue it either, because the error
# kills the whole script rather than returning a status.
#
# Three row kinds live here, and they are not interchangeable:
#
#   AC4 empty-parent parity — the eight functions over a parent that exists and
#     is empty. These are the RED rows. Each captures stdout and stderr
#     SEPARATELY, records the status from inside the calling shell, and asserts
#     a literal post-call survival marker. The marker is the only observable
#     that separates "the shell died inside the call" from "the function
#     returned non-zero on purpose" — merged streams cannot tell those apart.
#
#   AC5 positive controls — the same eight at exactly ONE match. A conversion
#     that silently stops iterating would still make every AC4 row green, so
#     these rows exist to make that impossible. Each names the mutation that
#     reds it and RUNS it.
#
#   AC3 local_options — `setopt null_glob` is a SHELL-WIDE option. A conversion
#     that sets it without `local_options` changes glob semantics for every
#     caller for the rest of the session, including on the function's early
#     returns. These rows are controls too, and their mutations are run.
#
# TWO OF THE EIGHT AC5 CONTROLS ARE RED AT THIS STEP, and the plan predicted
# them green. `sync_resolve_design_dir` and `orch_find_member_spec` both read
# `${matches[0]}` on the exactly-one-match path, and zsh arrays are 1-INDEXED:
# index 0 is unset, so under zsh both die with `matches[0]: parameter not set`
# at precisely the match count the control uses. That is the defect T11/T12
# fix, reached here from the other direction. The rows stay as written and
# their divergence from the plan is recorded rather than tuned away — a control
# edited until it is green is not a control.
#
# zsh is REQUIRED, never silent-skipped: ci.yml installs it, and a skip would
# turn this file into exactly the illusion of coverage it was written to end.

load helpers/shell-parity

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
  REPO="$TEST_DIR/repo"
  mkdir -p "$REPO"
  # Probe scripts reference the fixture paths through the environment rather
  # than having them spliced into the script text, so the quoting of the
  # script under test is not itself part of the experiment.
  export P1="" P2=""
}

teardown() {
  # A row deliberately plants a mode-000 file; make the tree removable first.
  [ -z "${TEST_DIR:-}" ] || chmod -R u+rwX "$TEST_DIR" 2>/dev/null || true
  [ -z "${TEST_DIR:-}" ] || rm -rf "$TEST_DIR"
}

# --- row machinery -----------------------------------------------------------

# probe <shell> <extra-lib> <script> — run the probe with the two streams kept
# apart in $POUT/$PERR. Never fails: the status is recorded in $PSTATUS so the
# row's own named assertions, not bats' errexit, decide the verdict.
#
# `set +e` is prepended to every probe, and it is not a convenience. `LIB` is
# `review.lib.sh`, which sets `-euo pipefail` at line 29 — so WITHOUT it a
# function that deliberately returns non-zero (`sync_error`,
# `orchestrate_error`, the collision report) kills the probe exactly the way an
# unmatched glob does, and the survival marker stops distinguishing the two.
# `-u` is deliberately LEFT ON: it is what surfaces zsh's 1-indexed arrays.
# Nor does `set +e` rescue the thing under test — zsh's `nomatch` is a fatal
# expansion error, not a non-zero status, and no errexit setting touches it.
# That is the same reason `|| true` at a call site does not rescue it.
probe() {
  POUT="$TEST_DIR/probe.out"
  PERR="$TEST_DIR/probe.err"
  PSTATUS=0
  in_shell_split "$1" "$2" "set +e
$3" "$POUT" "$PERR" || PSTATUS=$?
  return 0
}

# assert_ran — the function was FOUND and RUN. Without this, a row naming a
# function that does not exist passes: both shells print nothing on stdout and
# send their differently-worded diagnostics to stderr, so a stdout comparison
# sees two identical empty strings and agrees.
assert_ran() {
  if grep -qF 'command not found' "$PERR"; then
    echo "PROBE-DID-NOT-RUN: a 'command not found' diagnostic means this row proved nothing" >&2
    cat "$PERR" >&2
    return 1
  fi
}

# assert_survived <shell> — the shell reached the line AFTER the call.
assert_survived() {
  grep -qF 'SURVIVED' "$POUT" || {
    echo "NO-SURVIVAL-MARKER: $1 died inside the call instead of returning from it" >&2
    cat "$PERR" >&2
    return 1
  }
}

# mutant_tree — a private copy of `commands/` a row may rewrite. The WHOLE tree
# is copied, not the one file: `sync.lib.sh`, `consolidate.lib.sh` and
# `review.lib.sh` all self-locate and source siblings relatively, so a lone file
# in a scratch dir would fail to source at all and the mutation would look like
# it worked.
mutant_tree() {
  local d
  d="$(mktemp -d "$TEST_DIR/mutant.XXXXXX")"
  cp -R "$PLUGIN_DIR/commands" "$d/commands"
  printf '%s\n' "$d/commands"
}

# awk_mutate <file> <prog> [awk-args...] — rewrite <file>, REFUSING a mutation
# that changed nothing. An inert mutation is the failure mode that makes a
# control look verified while verifying nothing.
awk_mutate() {
  local f="$1" prog="$2"
  shift 2
  awk "$@" "$prog" "$f" > "$f.mutated" || return 1
  if cmp -s "$f" "$f.mutated"; then
    echo "MUTATION-INERT: the program changed nothing in $f" >&2
    return 1
  fi
  mv "$f.mutated" "$f"
}

# never_iterates <file> <fn> — the AC5 mutation: <fn>'s glob `for` loses its
# operands, so the loop never iterates. This is what a conversion that quietly
# stops enumerating looks like, and every AC4 empty-parent row stays green
# under it.
never_iterates() {
  local prog='
    index($0, fn "() {") == 1 { inf = 1 }
    inf && !hit && $0 ~ /^[[:space:]]*for [A-Za-z_]+ in .*; do$/ {
      sub(/ in .*; do$/, " in ; do"); hit = 1
    }
    inf && $0 == "}" { inf = 0 }
    { print }
  '
  awk_mutate "$1" "$prog" -v "fn=$2"
}

# leak_null_glob <file> <fn> — the AC3 mutation: make the option ESCAPE the
# function, so every later glob in the caller silently changes meaning.
#
# It has to be written in two forms, and finding that out was the point of
# running it. BEFORE the conversion there is no `setopt` to spoil, so the
# mutation injects a bare one. AFTER the conversion, injecting a bare `setopt`
# is INERT: the function's own `local_options` scopes the injected line too, so
# the row stays green and the mutation proves nothing. The post-conversion
# mutation is therefore to STRIP `local_options` from the guard the conversion
# added. Both forms go through `awk_mutate`, which refuses a no-op, so neither
# can be applied silently in the wrong state.
leak_null_glob() {
  if grep -qF 'setopt local_options null_glob' "$1"; then
    local strip='
      index($0, fn "() {") == 1 { inf = 1; print; next }
      inf && $0 == "}" { inf = 0; print; next }
      inf && index($0, "setopt local_options null_glob") {
        sub(/local_options /, "", $0); print; next
      }
      { print }
    '
    awk_mutate "$1" "$strip" -v "fn=$2"
  else
    local inject='
      index($0, fn "() {") == 1 { print; print "  setopt null_glob 2>/dev/null || true"; next }
      { print }
    '
    awk_mutate "$1" "$inject" -v "fn=$2"
  fi
}

# naive_restore <file> <fn> — the other AC3 mutation: the hand-rolled restore.
# Set the option on entry, `unsetopt` it on exit. It restores the option to OFF
# rather than to whatever the caller had, so it corrupts a caller that
# deliberately turned it on — which is the bug `local_options` exists to make
# impossible. Built on `leak_null_glob` because the `unsetopt` is only
# observable once `local_options` is gone: with it in place the function's own
# restore runs last and undoes the hand-rolled one.
naive_restore() {
  leak_null_glob "$1" "$2" || return 1
  local prog='
    index($0, fn "() {") == 1 { inf = 1; print; next }
    inf && $0 == "}" { print "  unsetopt null_glob 2>/dev/null || true"; inf = 0; print; next }
    { print }
  '
  awk_mutate "$1" "$prog" -v "fn=$2"
}

# The option state before and after a call, printed from the calling shell.
OPT_PROBE_PRE='printf "pre:%s\n" "$( [[ -o null_glob ]] && echo on || echo off )"'
OPT_PROBE_POST='printf "post:%s\n" "$( [[ -o null_glob ]] && echo on || echo off )"'

# --- 1. the harness must be able to fail -------------------------------------

@test "the harness detects a genuine bash/zsh difference" {
  require_zsh
  # The difference that started all of this: zsh does not word-split an
  # unquoted parameter expansion. bash prints 2, zsh prints 1. If `parity`
  # cannot see this, every other row in this file is decoration.
  run parity "word splitting" 'v="a b"; set -- $v; printf "%s\n" "$#"'
  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qF 'SHELL PARITY FAILURE'
}

@test "the harness agrees when both shells agree" {
  require_zsh
  parity "a quoted literal" 'printf "%s\n" "same in both"'
}

# --- 2. AC4: the eight globs over an EMPTY parent -----------------------------

@test "AC4 empty-parent parity: pm_next_id" {
  require_zsh
  mkdir -p "$REPO/pm"
  export P1="$REPO/pm"
  local script
  script="$(cat <<'EOS'
pm_next_id "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/pm/new.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF '0001' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: arch_next_id" {
  require_zsh
  mkdir -p "$REPO/design"
  export P1="$REPO/design"
  local script
  script="$(cat <<'EOS'
arch_next_id "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/arch/new.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF '0001' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: orch_find_member_spec" {
  require_zsh
  # BOTH operands of the one `for` are empty here. Either alone is fatal under
  # zsh, which is why this site needs a per-operand fix and not one guard.
  mkdir -p "$REPO/specs/.archive"
  export P1="$REPO"
  local script
  script="$(cat <<'EOS'
orch_find_member_spec "$P1" 0007-beta
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/arch/orchestrate.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF 'rc=0' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: sync_resolve_design_dir" {
  require_zsh
  mkdir -p "$REPO/design"
  export P1="$REPO"
  local script
  script="$(cat <<'EOS'
sync_resolve_design_dir "$P1" 0007
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/sync.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: ws_detect_members" {
  require_zsh
  mkdir -p "$REPO/ws"
  export P1="$REPO/ws"
  local script
  script="$(cat <<'EOS'
ws_detect_members "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/init.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF 'rc=0' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: consolidate_existing_domains" {
  require_zsh
  # THE SURVIVAL MARKER DOES NOT FIRE HERE, and that is the finding. This loop
  # is piped (`for … done | LC_ALL=C sort`), so the whole loop runs in a
  # subshell: zsh's fatal expansion error kills the SUBSHELL, the function's own
  # frame carries on, and `SURVIVED` prints on both sides. What differs is the
  # status the pipeline reports — 0 under bash, non-zero under zsh — so for a
  # piped glob it is the stdout/status comparison that catches the bug and the
  # marker that is silent. A row asserting only the marker would pass this site.
  mkdir -p "$REPO/specs/domains"
  export P1="$REPO"
  local script
  script="$(cat <<'EOS'
consolidate_existing_domains "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/spec/consolidate.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF 'rc=0' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: consolidate_backfill_candidates" {
  require_zsh
  mkdir -p "$REPO/specs"
  export P1="$REPO"
  local script
  script="$(cat <<'EOS'
consolidate_backfill_candidates "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  local extra="$PLUGIN_DIR/commands/spec/consolidate.lib.sh"
  probe bash "$extra" "$script"
  assert_ran
  assert_survived bash
  grep -qF 'rc=0' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "$extra" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "AC4 empty-parent parity: review_hash_compare_outputs" {
  require_zsh
  # The round dir EXISTS and holds no `.out` file — the shape of a round in
  # which every reviewer refused. The function's own "round dir not found"
  # refusal is a different path and is not what this row exercises.
  mkdir -p "$REPO/round"
  export P1="$REPO/round"
  local script
  script="$(cat <<'EOS'
review_hash_compare_outputs "$P1"
printf 'rc=%s\n' "$?"
printf 'SURVIVED\n'
EOS
)"
  probe bash "" "$script"
  assert_ran
  assert_survived bash
  grep -qF 'rc=0' "$POUT"
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "" "$script"
  assert_ran
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
}

@test "a parity row naming a function that does not exist is REFUSED, not passed" {
  require_zsh
  local script
  script="$(cat <<'EOS'
definitely_not_a_function_0056 "$P1"
printf 'SURVIVED\n'
EOS
)"
  # Stdout alone AGREES: neither shell puts anything but the marker on stdout,
  # and their differently-worded diagnostics go to stderr. Survival agrees too —
  # a missing command stops nothing. So a row built from "same stdout" plus
  # "survived" passes here having run no code at all.
  probe bash "" "$script"
  assert_survived bash
  local bash_out; bash_out="$(cat "$POUT")"
  probe zsh "" "$script"
  assert_survived zsh
  [ "$(cat "$POUT")" = "$bash_out" ]
  [ "$bash_out" = "SURVIVED" ]
  # `assert_ran` is the third leg, and it refuses by name.
  run assert_ran
  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qF 'PROBE-DID-NOT-RUN'
}

# --- 3. AC5: the positive controls, at exactly one match ----------------------

@test "AC5 control: pm_next_id at exactly one match" {
  require_zsh
  mkdir -p "$REPO/pm/0003-alpha"
  export P1="$REPO/pm"
  local script='pm_next_id "$P1"'
  local extra="$PLUGIN_DIR/commands/pm/new.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF '0004' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF '0004' "$POUT"
  # Mutation: a conversion that never iterates. Run, not reasoned.
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/pm/new.lib.sh" pm_next_id
  probe zsh "$mut/pm/new.lib.sh" "$script"
  run grep -qF '0004' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: arch_next_id at exactly one match" {
  require_zsh
  mkdir -p "$REPO/design/0003-alpha"
  export P1="$REPO/design"
  local script='arch_next_id "$P1"'
  local extra="$PLUGIN_DIR/commands/arch/new.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF '0004' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF '0004' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/arch/new.lib.sh" arch_next_id
  probe zsh "$mut/arch/new.lib.sh" "$script"
  run grep -qF '0004' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: orch_find_member_spec at exactly one match" {
  require_zsh
  # One ADOPTION match, with both glob operands non-empty so the nomatch death
  # is not what this row measures. See the header: zsh still dies here, on
  # `${matches[0]}`, until T12.
  mkdir -p "$REPO/specs/0009-gamma" "$REPO/specs/.archive/0002-old"
  printf -- '---\ninformed-by: [design/0007-beta]\n---\n' > "$REPO/specs/0009-gamma/spec.md"
  printf -- '---\ninformed-by: [design/0001-other]\n---\n' > "$REPO/specs/.archive/0002-old/spec.md"
  export P1="$REPO"
  local script='orch_find_member_spec "$P1" 0007-beta'
  local extra="$PLUGIN_DIR/commands/arch/orchestrate.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF '0009-gamma' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF '0009-gamma' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/arch/orchestrate.lib.sh" orch_find_member_spec
  probe bash "$mut/arch/orchestrate.lib.sh" "$script"
  run grep -qF '0009-gamma' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: sync_resolve_design_dir at exactly one match" {
  require_zsh
  mkdir -p "$REPO/design/0007-beta"
  export P1="$REPO"
  local script='sync_resolve_design_dir "$P1" 0007'
  local extra="$PLUGIN_DIR/commands/sync.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF '0007-beta' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF '0007-beta' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/sync.lib.sh" sync_resolve_design_dir
  probe bash "$mut/sync.lib.sh" "$script"
  run grep -qF '0007-beta' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: ws_detect_members at exactly one match" {
  require_zsh
  mkdir -p "$REPO/ws/m1/.speccraft"
  printf 'kind: repo\n' > "$REPO/ws/m1/.speccraft/config.yml"
  export P1="$REPO/ws"
  local script='ws_detect_members "$P1"'
  local extra="$PLUGIN_DIR/commands/init.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF 'm1' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF 'm1' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/init.lib.sh" ws_detect_members
  probe bash "$mut/init.lib.sh" "$script"
  run grep -qF 'm1' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: consolidate_existing_domains at exactly one match" {
  require_zsh
  mkdir -p "$REPO/specs/domains"
  printf 'x\n' > "$REPO/specs/domains/auth.md"
  export P1="$REPO"
  local script='consolidate_existing_domains "$P1"'
  local extra="$PLUGIN_DIR/commands/spec/consolidate.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF 'auth' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF 'auth' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/spec/consolidate.lib.sh" consolidate_existing_domains
  probe bash "$mut/spec/consolidate.lib.sh" "$script"
  run grep -qF 'auth' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: consolidate_backfill_candidates at exactly one match" {
  require_zsh
  mkdir -p "$REPO/specs/0009-gamma"
  printf -- '---\nstatus: closed\n---\n' > "$REPO/specs/0009-gamma/spec.md"
  export P1="$REPO"
  local script='consolidate_backfill_candidates "$P1"'
  local extra="$PLUGIN_DIR/commands/spec/consolidate.lib.sh"
  probe bash "$extra" "$script"; assert_ran; grep -qF '0009-gamma' "$POUT"
  probe zsh "$extra" "$script"; assert_ran; grep -qF '0009-gamma' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/spec/consolidate.lib.sh" consolidate_backfill_candidates
  probe bash "$mut/spec/consolidate.lib.sh" "$script"
  run grep -qF '0009-gamma' "$POUT"
  [ "$status" -ne 0 ]
}

@test "AC5 control: review_hash_compare_outputs at exactly one match" {
  require_zsh
  # One `.out` file: the loop must iterate once and report no collision. A
  # conversion that stops iterating returns 0 here too, which is why this row
  # asserts the MUTATION changes the answer rather than asserting rc alone.
  mkdir -p "$REPO/round"
  printf 'alpha\n' > "$REPO/round/claude.out"
  printf 'alpha\n' > "$REPO/round/codex.out"
  export P1="$REPO/round"
  local script='review_hash_compare_outputs "$P1"; printf "rc=%s\n" "$?"'
  probe bash "" "$script"; assert_ran; grep -qF 'rc=1' "$POUT"
  probe zsh "" "$script"; assert_ran; grep -qF 'rc=1' "$POUT"
  local mut; mut="$(mutant_tree)"
  never_iterates "$mut/spec/review.lib.sh" review_hash_compare_outputs
  LIB="$mut/spec/review.lib.sh"
  probe bash "" "$script"
  run grep -qF 'rc=1' "$POUT"
  [ "$status" -ne 0 ]
}

# --- 4. AC3: null_glob must be local_options-scoped ---------------------------

@test "AC3 local_options: a caller with null_glob OFF still has it off afterwards" {
  require_zsh
  mkdir -p "$REPO/pm/0003-alpha"
  export P1="$REPO/pm"
  local script="$OPT_PROBE_PRE
pm_next_id \"\$P1\" >/dev/null
$OPT_PROBE_POST"
  local extra="$PLUGIN_DIR/commands/pm/new.lib.sh"
  probe zsh "$extra" "$script"
  grep -qF 'pre:off' "$POUT"
  grep -qF 'post:off' "$POUT"
  # Mutation: the guard loses its `local_options`, so the option escapes.
  local mut; mut="$(mutant_tree)"
  leak_null_glob "$mut/pm/new.lib.sh" pm_next_id
  probe zsh "$mut/pm/new.lib.sh" "$script"
  grep -qF 'pre:off' "$POUT"
  run grep -qF 'post:off' "$POUT"
  [ "$status" -ne 0 ]
  grep -qF 'post:on' "$POUT"
}

@test "AC3 local_options: a caller with null_glob ON still has it on afterwards" {
  require_zsh
  mkdir -p "$REPO/pm/0003-alpha"
  export P1="$REPO/pm"
  local script="setopt null_glob
$OPT_PROBE_PRE
pm_next_id \"\$P1\" >/dev/null
$OPT_PROBE_POST"
  local extra="$PLUGIN_DIR/commands/pm/new.lib.sh"
  probe zsh "$extra" "$script"
  grep -qF 'pre:on' "$POUT"
  grep -qF 'post:on' "$POUT"
  # Mutation: a hand-rolled restore — `setopt` on entry, `unsetopt` on exit.
  # It restores to OFF rather than to what the caller had, so it corrupts a
  # caller that deliberately turned the option on. `local_options` is what
  # makes a hand-rolled restore unnecessary, and this is the bug it prevents.
  local mut; mut="$(mutant_tree)"
  naive_restore "$mut/pm/new.lib.sh" pm_next_id
  probe zsh "$mut/pm/new.lib.sh" "$script"
  grep -qF 'pre:on' "$POUT"
  run grep -qF 'post:on' "$POUT"
  [ "$status" -ne 0 ]
  grep -qF 'post:off' "$POUT"
}

@test "AC3 local_options: restored on sync_resolve_design_dir's ambiguity return" {
  require_zsh
  # Two design dirs for one id: the `*)` arm reports the ambiguity and returns
  # EARLY. An option set at the top of the function and restored at the bottom
  # never gets restored on this path.
  mkdir -p "$REPO/design/0007-alpha" "$REPO/design/0007-beta"
  export P1="$REPO"
  local script="$OPT_PROBE_PRE
sync_resolve_design_dir \"\$P1\" 0007 >/dev/null 2>&1
printf 'rc=%s\n' \"\$?\"
$OPT_PROBE_POST"
  local extra="$PLUGIN_DIR/commands/sync.lib.sh"
  probe zsh "$extra" "$script"
  grep -qF 'pre:off' "$POUT"
  grep -qF 'post:off' "$POUT"
  local mut; mut="$(mutant_tree)"
  leak_null_glob "$mut/sync.lib.sh" sync_resolve_design_dir
  probe zsh "$mut/sync.lib.sh" "$script"
  run grep -qF 'post:off' "$POUT"
  [ "$status" -ne 0 ]
  grep -qF 'post:on' "$POUT"
}

@test "AC3 local_options: restored on orch_find_member_spec's refusal return" {
  require_zsh
  # An unreadable spec.md makes `get-frontmatter` fail, and the function
  # returns 1 from INSIDE the loop — the earliest return it has, and the one a
  # bottom-of-function restore misses most obviously.
  mkdir -p "$REPO/specs/0001-bad" "$REPO/specs/.archive/0002-old"
  printf -- '---\ninformed-by: [design/0001-other]\n---\n' > "$REPO/specs/.archive/0002-old/spec.md"
  printf -- '---\ninformed-by: [design/0007-beta]\n---\n' > "$REPO/specs/0001-bad/spec.md"
  chmod 000 "$REPO/specs/0001-bad/spec.md"
  export P1="$REPO"
  local script="$OPT_PROBE_PRE
orch_find_member_spec \"\$P1\" 0007-beta >/dev/null 2>&1
printf 'rc=%s\n' \"\$?\"
$OPT_PROBE_POST"
  local extra="$PLUGIN_DIR/commands/arch/orchestrate.lib.sh"
  probe zsh "$extra" "$script"
  grep -qF 'rc=1' "$POUT"
  grep -qF 'pre:off' "$POUT"
  grep -qF 'post:off' "$POUT"
  local mut; mut="$(mutant_tree)"
  leak_null_glob "$mut/arch/orchestrate.lib.sh" orch_find_member_spec
  probe zsh "$mut/arch/orchestrate.lib.sh" "$script"
  run grep -qF 'post:off' "$POUT"
  [ "$status" -ne 0 ]
  grep -qF 'post:on' "$POUT"
}
