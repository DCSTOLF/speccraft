#!/usr/bin/env bats
# Spec 0056 AC3 — the STATIC guard: no shell function in `commands/` or
# `hooks/` may loop over a glob without first making that glob null-safe.
#
# `lib-shell-parity-globs.bats` executes the eight known sites under zsh. This
# file is the other half: it stops a NINTH from being written. The two are not
# redundant — a behavioural row can only cover a site someone thought to name,
# and the defect class here is "a new loop nobody remembered to convert".
#
# THE FIXTURES COME FIRST, AND THERE ARE SIX FORBIDDEN ONES FOR A REASON. The
# eight live sites exhibit six distinct syntactic variants, and a guard
# mutation-tested on `for x in "$dir"/*` alone matches four of the eight and
# passes the rest — the infix `"$id"-*/`, the bracket class and the second
# operand of a two-operand `for` all slip through. The forbidden fixture set is
# what makes that impossible to ship.
#
# THE PERMITTED SET IS WHERE THE OVER-REPORTING LIVES, and two of its nine
# fixtures exist because of mistakes already made in this spec:
#
#   - a comment quoting the shape must not fire. `review-round.lib.sh` and
#     `review-codex.lib.sh` each carry a comment quoting the very form they
#     avoid; a guard that reads documentation as code reds the tree on its own
#     explanation. T5 shipped exactly that bug and the mutation run caught it.
#   - `"${seen[@]}"` contains a `[`. Four live loops iterate arrays that way,
#     so a recognizer that looks for a bracket before stripping `${…}` flags
#     all four and the live-surface row then reds for a reason that has nothing
#     to do with globbing.
#
# The guard recognizes BOTH wrappers of the sanctioned idiom — the `&&`
# one-liner AC3 spells out and the single-line `if` form. That is not leniency:
# the `&&` form returns NON-ZERO under bash, where the `[ -n ]` test fails, so
# in a lib carrying `set -e` it is only safe when another command follows it.
# Pinning the recognizer to one spelling would have forced the unsafe one.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  FIX="$PLUGIN_DIR/tests/hooks/fixtures/glob-guard"
  TEST_DIR="$(mktemp -d)"
}

teardown() {
  [ -z "${TEST_DIR:-}" ] || rm -rf "$TEST_DIR"
}

# --- the guard itself --------------------------------------------------------

# GLOB_GUARD_AWK — flag every `for` loop over a glob that is not preceded, IN
# THE SAME FUNCTION, by the sanctioned null_glob guard.
#
# Same function is load-bearing and AC3 says so explicitly: `local_options`
# restores the caller's options when the function it was set in RETURNS, so a
# guard in a *different* function has already been undone by the time the loop
# runs. It would read as correct while doing nothing.
GLOB_GUARD_AWK='
  FNR == 1 { infn = 0; guarded = 0 }

  /^[A-Za-z_][A-Za-z0-9_]*[[:space:]]*[(][)][[:space:]]*[{]/ { infn = 1; guarded = 0; next }
  infn && /^[}]/ { infn = 0; guarded = 0; next }

  infn && index($0, "ZSH_VERSION") \
       && index($0, "setopt local_options null_glob") { guarded = 1; next }

  {
    line = $0
    sub(/^[[:space:]]+/, "", line)
    if (substr(line, 1, 1) == "#") next
    sub(/[[:space:]]#.*$/, "", line)
    if (line !~ /^for[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]+in[[:space:]]/) next

    operands = line
    sub(/^for[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]+in[[:space:]]+/, "", operands)
    sub(/;[[:space:]]*do[[:space:]]*$/, "", operands)
    gsub(/[$][{][^}]*[}]/, "", operands)
    if (operands !~ /[*?[]/) next
    if (guarded) next

    printf "FLAG %s:%d: %s\n", FILENAME, FNR, line
  }
'

# glob_guard_scan <root>… — every flag under the given roots, one per line.
# Scans `.sh` and `.bash` files only; nothing else in these trees is shell.
glob_guard_scan() {
  local root
  local -a files=()
  for root in "$@"; do
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      files+=("$f")
    done <<EOF
$(find "$root" -type f \( -name '*.sh' -o -name '*.bash' \) 2>/dev/null | LC_ALL=C sort)
EOF
  done
  # No shell files under the root is a legitimate answer — zero flags — and
  # must NOT become `awk` reading stdin and hanging the suite.
  [ "${#files[@]}" -gt 0 ] || return 0
  awk "$GLOB_GUARD_AWK" "${files[@]}"
}

# flag_count <root>… — how many flags the scan produced.
flag_count() {
  glob_guard_scan "$@" | grep -c '^FLAG' || true
}

# --- rows --------------------------------------------------------------------

@test "the glob guard FLAGS every unguarded glob-loop variant" {
  local out; out="$(glob_guard_scan "$FIX/forbidden")"
  # One flag per fixture, and the fixture NAMED, so a guard that matches four
  # of six cannot pass on the total.
  local v
  for v in 01-bare-star 02-suffix-glob 03-trailing-slash \
           04-infix-expansion 05-bracket-class 06-two-operands; do
    printf '%s\n' "$out" | grep -qF "$v.sh" || {
      echo "VARIANT-NOT-FLAGGED: $v — this is a variant the guard misses" >&2
      printf '%s\n' "$out" >&2
      false
    }
  done
  [ "$(printf '%s\n' "$out" | grep -c '^FLAG')" -eq 6 ]
}

@test "every guarded counterpart passes the glob guard" {
  local out; out="$(glob_guard_scan "$FIX/permitted")"
  if [ -n "$out" ]; then
    echo "FALSE-POSITIVE: the guard flagged a permitted fixture" >&2
    printf '%s\n' "$out" >&2
    false
  fi
  # And the permitted set really is the full nine — a scan over an empty
  # directory also produces no output.
  [ "$(ls "$FIX/permitted" | wc -l)" -eq 9 ]
}

@test "a comment carrying the glob-loop shape does not fire the guard" {
  # Three commented shapes in one file, including one with the bracket class.
  [ "$(grep -cE '^[[:space:]]*#.*for [A-Za-z_]+ in ' "$FIX/permitted/07-comment-carries-the-shape.sh")" -eq 3 ]
  [ "$(flag_count "$FIX/permitted/07-comment-carries-the-shape.sh")" -eq 0 ]
  # The fixture BITES: uncomment one and the guard fires.
  local mut="$TEST_DIR/uncommented.sh"
  sed 's|^  # for f in |  for f in |' "$FIX/permitted/07-comment-carries-the-shape.sh" > "$mut"
  if cmp -s "$mut" "$FIX/permitted/07-comment-carries-the-shape.sh"; then
    echo "MUTATION-INERT: the uncomment changed nothing" >&2
    false
  fi
  [ "$(flag_count "$mut")" -eq 1 ]
}

@test "the glob guard does not fire on the three live comment sites, keyed by content not line" {
  # Keyed by CONTENT: a line number would break on the next edit above it and
  # the row would then be pinning a coincidence.
  local site
  for site in \
    'so there is no `for f in "$parent"/*` to be fatal on an unmatched glob under' \
    'an unmatched glob is a FATAL error, so `for entry in "$parent"/*` aborted' \
    '`for f in "$dir"/*.subagent` would abort the caller on any round with no'
  do
    grep -rqF "$site" "$PLUGIN_DIR/commands" || {
      echo "COMMENT-SITE-GONE: the guard's over-report case is no longer in the tree" >&2
      echo "  $site" >&2
      false
    }
  done
  # None of the three files carries a flag ON ITS COMMENT. `review.lib.sh` does
  # carry one real site (line 1893) and that is the live-surface row's business,
  # not this one — so the two comment-only files are what this row scans.
  [ "$(flag_count "$PLUGIN_DIR/commands/spec/review-round.lib.sh")" -eq 0 ]
  [ "$(flag_count "$PLUGIN_DIR/commands/spec/review-codex.lib.sh")" -eq 0 ]
}

@test "a find-fed here-doc and an array expansion pass the glob guard" {
  local f="$FIX/permitted/09-find-fed-and-lookalikes.sh"
  [ "$(flag_count "$f")" -eq 0 ]
  # The look-alikes are really there: an array expansion carrying a `[`, and a
  # literal word list.
  grep -qF 'for s in "${seen[@]}"' "$f"
  grep -qF 'for t in sed stat date readlink base64' "$f"
  # And the file really does feed a loop from `find` through a here-doc.
  grep -qF 'while IFS= read -r line' "$f"
  # BITE: strip the `${…}` stripping out of the guard and the array loop is
  # flagged. Run, not reasoned.
  printf '%s\n' "$GLOB_GUARD_AWK" | grep -qF 'gsub('
  local mutant_awk
  mutant_awk="$(printf '%s\n' "$GLOB_GUARD_AWK" | grep -vF 'gsub(')"
  if printf '%s\n' "$mutant_awk" | grep -qF 'gsub('; then
    echo "MUTATION-INERT: the expansion-stripping line survived the mutation" >&2
    false
  fi
  [ "$(awk "$mutant_awk" "$f" | grep -c '^FLAG')" -eq 1 ]
}

@test "the guard requires the setopt in the SAME function as the loop" {
  # Take a PASSING fixture and move its guard into a sibling function. Nothing
  # about the guard line changes — only which function it sits in.
  local mut="$TEST_DIR/wrong-function.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'fx_sets_the_option() {\n'
    printf '  [ -n "${ZSH_VERSION:-}" ] && setopt local_options null_glob\n'
    printf '  printf %%s\\\\n "set it over here"\n'
    printf '}\n\n'
    printf 'fx_bare_star() {\n'
    printf '  local root="$1" child\n'
    printf '  for child in "$root"/*; do\n'
    printf '    [ -e "$child" ] || continue\n'
    printf '    printf %%s\\\\n "$child"\n'
    printf '  done\n'
    printf '}\n'
  } > "$mut"
  grep -qF 'setopt local_options null_glob' "$mut"
  [ "$(flag_count "$mut")" -eq 1 ]
  # The control: the same guard line, in the same function as the loop, clears
  # it. Without this the row would pass on a guard that never recognizes the
  # idiom at all.
  [ "$(flag_count "$FIX/permitted/01-bare-star-guarded.sh")" -eq 0 ]
}

@test "the live commands/ and hooks/ surfaces carry no unguarded glob loop" {
  local out; out="$(glob_guard_scan "$PLUGIN_DIR/commands" "$PLUGIN_DIR/hooks")"
  if [ -n "$out" ]; then
    echo "UNGUARDED-GLOB-LOOP: a shipped function loops over a glob with no null_glob guard" >&2
    printf '%s\n' "$out" >&2
    false
  fi
}

@test "the guard BITES: adding and removing pm_next_id's guard flips the verdict" {
  # pm_next_id is the smallest of the eight sites and the one whose guard a
  # later refactor is most likely to drop. Both directions are RUN.
  local src="$PLUGIN_DIR/commands/pm/new.lib.sh"
  local with="$TEST_DIR/with-guard.lib.sh" without="$TEST_DIR/without-guard.lib.sh"
  awk '
    index($0, "pm_next_id() {") == 1 {
      print
      print "  [ -n \"${ZSH_VERSION:-}\" ] && setopt local_options null_glob"
      next
    }
    { print }
  ' "$src" > "$with"
  if cmp -s "$src" "$with"; then
    echo "MUTATION-INERT: the guard insertion changed nothing" >&2
    false
  fi
  [ "$(flag_count "$with")" -eq 0 ]
  grep -v 'setopt local_options null_glob' "$with" > "$without"
  [ "$(flag_count "$without")" -eq 1 ]
}

@test "the glob guard honours its scan root" {
  # A root with no shell file at all: zero flags, and no hang. `awk` with no
  # file operands reads stdin, so an unguarded scan of an empty tree would
  # block the whole suite rather than fail.
  mkdir -p "$TEST_DIR/empty/nested"
  printf 'not shell\n' > "$TEST_DIR/empty/README.md"
  [ "$(flag_count "$TEST_DIR/empty")" -eq 0 ]
  # And a scan of the forbidden fixtures reports SIX, not six plus whatever the
  # live tree holds: the root argument bounds the walk.
  [ "$(flag_count "$FIX/forbidden")" -eq 6 ]
  # Two roots at once sum, rather than the second replacing the first.
  [ "$(flag_count "$FIX/forbidden" "$TEST_DIR/empty")" -eq 6 ]
}
