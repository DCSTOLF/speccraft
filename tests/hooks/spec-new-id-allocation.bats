#!/usr/bin/env bats
# Spec 0055 AC8 / AC8a / AC8b — allocating a spec id.
#
# `commands/spec/new.md` step 4 says: "run `ls specs/ 2>/dev/null` to list
# existing spec dirs, take the highest NNNN prefix + 1". That rule is
# ARCHIVE-BLIND. Consolidation moves a closed spec to `specs/.archive/<id>-…`,
# so `ls specs/` sees six directories in this repo where fifty-three ids
# exist, and the next id it computes COLLIDES with an archived spec. The
# collision is silent and permanent: two specs share an id, and every
# cross-reference by id becomes ambiguous.
#
# It also ignores `reserves-specs`, a frontmatter field spec 0005 introduced
# precisely so a follow-up id could be held. Spec 0005 reserves `0006` and
# `0006` WAS NEVER USED — a live gap this repo still carries.
#
# Three things are being pinned, and the third is the one that would otherwise
# ship dead:
#
#   AC8  — `spec_new_next_id` exists and is correct, including reservations.
#   AC8a — a STANDING uniqueness check over the live tree, not a one-off audit.
#   AC8b — the SHIPPED step-4 text is extracted and RUN. A name grep is not a
#          pin: step 4 is prose a model executes, and the bootstrap that
#          defines the function lived in step FIVE, so a `spec_new_next_id`
#          call dropped into step 4 as-is would invoke an unsourced function.
#          That is the spec-0052 shape where a capability shipped dead past
#          nine review rounds because no call site passed the new arguments.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/new.lib.sh"
  CMD="$PLUGIN_DIR/commands/spec/new.md"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
}

teardown() {
  cd /
  rm -rf "$TEST_DIR"
}

# ---------------------------------------------------------------------------
# fixture helpers
# ---------------------------------------------------------------------------

# mkspec <root> <specs|archive> <id> [<reserved-id>] — one spec dir with real
# frontmatter. `<reserved-id>` writes a COLUMN-0 `reserves-specs:` key.
mkspec() {
  local root="$1" where="$2" id="$3" res="${4:-}" dir
  case "$where" in
    specs)   dir="$root/specs/$id-fixture" ;;
    archive) dir="$root/specs/.archive/$id-fixture" ;;
    *) echo "mkspec: unknown tree '$where'" >&2; return 2 ;;
  esac
  mkdir -p "$dir"
  {
    printf -- '---\n'
    printf 'id: %s\n' "$id"
    printf 'title: fixture %s\n' "$id"
    printf 'status: closed\n'
    [ -z "$res" ] || printf 'reserves-specs: ["%s"]\n' "$res"
    printf -- '---\n\n# fixture %s\n' "$id"
  } > "$dir/spec.md"
}

# mkspec_prose_reservation <root> <id> <fake-reserved-id> — a spec that NAMES
# the field in body prose without reserving anything. Both shapes this repo
# really contains are reproduced: a backticked, INDENTED mention (as in
# `specs/.archive/0005-rust-language-support/spec.md:491`) and one inside an
# HTML comment (as in `specs/.archive/0033-ci-regression-hardening/spec.md:12`).
mkspec_prose_reservation() {
  # Two statements, not one `local`: bash expands EVERY argument of `local`
  # before any of its assignments takes effect, so `dir="$root/…"` on the same
  # line reads an unbound `$root` and dies under `set -u`. Caught here; the
  # same shape in a lib would be a live defect.
  local root="$1" id="$2" fake="$3"
  local dir="$root/specs/.archive/$id-prose"
  mkdir -p "$dir"
  {
    printf -- '---\n'
    printf 'id: %s\n' "$id"
    printf 'status: closed\n'
    printf -- '---\n\n'
    printf '<!-- ID allocation: %s remains RESERVED (reserves-specs: ["%s"]) -->\n\n' "$fake" "$fake"
    printf 'Prose about the field, which reserves nothing:\n\n'
    printf '      `reserves-specs: ["%s"]`. Optional; absent on most specs.\n\n' "$fake"
    # And the strongest shape: COLUMN 0, but in the BODY rather than the
    # frontmatter. Only a reader scoped to the frontmatter block can reject
    # this one — a `^reserves-specs:` grep over the whole file cannot.
    printf 'reserves-specs: ["%s"]\n' "$fake"
  } > "$dir/spec.md"
}

# naive_next_id <root> — the SHIPPED rule, reproduced test-side so the defect
# is RUN rather than described. Deliberately archive-blind, exactly as
# `new.md` step 4 reads today.
naive_next_id() {
  local max=0 id
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ "$((10#$id))" -le "$max" ] || max="$((10#$id))"
  done < <(ls -d "$1"/specs/[0-9]*/ 2>/dev/null | sed 's|.*/\([0-9]\{4\}\)-.*|\1|')
  printf '%04d\n' "$((max + 1))"
}

# next_id_ignoring_reservations <root> — the other half-fix: scans both trees
# but honours no reservation.
next_id_ignoring_reservations() {
  local max=0 id
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ "$((10#$id))" -le "$max" ] || max="$((10#$id))"
  done < <(spec_ids_for "$1")
  printf '%04d\n' "$((max + 1))"
}

# live_max_id — the highest id in THIS repo, across both trees, derived rather
# than written down. A literal would turn the live row into a time bomb that
# reds the moment the next spec is created.
live_max_id() {
  { ls -d "$PLUGIN_DIR"/specs/[0-9]*/ "$PLUGIN_DIR"/specs/.archive/[0-9]*/ 2>/dev/null; } \
    | sed 's|.*/\([0-9]\{4\}\)-.*|\1|' | sort -n | tail -1
}

# stub_state <fixture-root> — a `speccraft-state` that answers the two
# subcommands the shipped step-4 fence calls, so the fence can be RUN.
stub_state() {
  mkdir -p "$TEST_DIR/bin"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'case "$1" in\n'
    printf '  plugin-root) printf "%%s\\n" "%s" ;;\n' "$PLUGIN_DIR"
    printf '  find-root)   printf "%%s\\n" "%s" ;;\n' "$1"
    printf '  *) exit 64 ;;\n'
    printf 'esac\n'
  } > "$TEST_DIR/bin/speccraft-state"
  chmod +x "$TEST_DIR/bin/speccraft-state"
}

# step4_fence [<file>] — the shipped bash fence that allocates the id.
# Extracted from the command markdown and RUN, which is the only thing that
# can show the bootstrap reaches it.
step4_fence() {
  awk '
    /^   ```bash$/ { inf = 1; buf = ""; next }
    inf && /^   ```$/ {
      if (buf ~ /spec_new_next_id/) { printf "%s", buf; exit }
      inf = 0; buf = ""; next
    }
    inf { line = $0; sub(/^   /, "", line); buf = buf line "\n" }
  ' "${1:-$CMD}"
}

# ---------------------------------------------------------------------------
# premise rows
# ---------------------------------------------------------------------------

@test "spec_new_next_id and spec_ids_for are defined" {
  # EXISTENCE FIRST. Without this, every behavioural row below is satisfied by
  # `command not found` — a non-zero status and a message naming the function.
  source "$LIB"
  command -v spec_new_next_id >/dev/null 2>&1 || {
    echo "spec_new_next_id is not defined; every row below would pass vacuously" >&2
    return 1
  }
  command -v spec_ids_for >/dev/null 2>&1 || {
    echo "spec_ids_for is not defined; the uniqueness rows would pass vacuously" >&2
    return 1
  }
}

@test "this repo really has specs in BOTH trees, so the live rows are not vacuous" {
  local live archived
  live="$(ls -d "$PLUGIN_DIR"/specs/[0-9]*/ 2>/dev/null | grep -c . || true)"
  archived="$(ls -d "$PLUGIN_DIR"/specs/.archive/[0-9]*/ 2>/dev/null | grep -c . || true)"
  [ "$live" -ge 1 ] || { echo "no live specs; the live rows prove nothing" >&2; return 1; }
  [ "$archived" -ge 1 ] || {
    echo "no archived specs — then the archive-blind rule would not be wrong" >&2
    echo "here, and the live rows below cannot demonstrate the defect" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC8 — the allocator
# ---------------------------------------------------------------------------

@test "spec_new_next_id returns one above the highest id across specs and specs archive" {
  source "$LIB"
  # DERIVED, not a literal. A row asserting "returns 0056" reds the moment spec
  # 0056 is created — a test that breaks on the next ordinary use of the thing
  # it tests. The invariant is what matters and it is checked against the real
  # tree, reservations and all.
  local max got want
  max="$(live_max_id)"
  [ -n "$max" ] || { echo "could not derive the live maximum id" >&2; return 1; }
  got="$(spec_new_next_id "$PLUGIN_DIR")"
  want="$(printf '%04d\n' "$((10#$max + 1))")"
  [ "$got" = "$want" ] || {
    echo "expected $want (one above the live maximum $max), got '$got'" >&2
    return 1
  }
  # And it is strictly above every id that exists, which is the property the
  # arithmetic is a proxy for.
  local id
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ "$((10#$got))" -gt "$((10#$id))" ] || {
      echo "allocated $got, which is not above the existing id $id" >&2
      return 1
    }
  done < <(spec_ids_for "$PLUGIN_DIR")
}

@test "spec_new_next_id returns 0001 for an empty fixture" {
  source "$LIB"
  mkdir -p "$TEST_DIR/empty/specs"
  [ "$(spec_new_next_id "$TEST_DIR/empty")" = "0001" ] || {
    echo "got '$(spec_new_next_id "$TEST_DIR/empty")' for an empty tree" >&2
    return 1
  }
  # No `specs/` at all is the fresh-repo case and must behave the same.
  mkdir -p "$TEST_DIR/bare"
  [ "$(spec_new_next_id "$TEST_DIR/bare")" = "0001" ] || {
    echo "got '$(spec_new_next_id "$TEST_DIR/bare")' for a tree with no specs/" >&2
    return 1
  }
}

@test "spec_new_next_id counts archived ids, not just live ones" {
  source "$LIB"
  local r="$TEST_DIR/mixed"
  mkspec "$r" specs   0002
  mkspec "$r" archive 0009
  # The whole defect in one assertion: the highest id is ARCHIVED.
  [ "$(spec_new_next_id "$r")" = "0010" ] || {
    echo "expected 0010 (one above the archived 0009), got '$(spec_new_next_id "$r")'" >&2
    return 1
  }
}

@test "spec_new_next_id skips an id reserved by reserves-specs at max+1" {
  source "$LIB"
  local r="$TEST_DIR/reserved"
  mkspec "$r" archive 0009 0010      # 0009 reserves the very next id
  [ "$(spec_new_next_id "$r")" = "0011" ] || {
    echo "expected 0011 (0010 is reserved), got '$(spec_new_next_id "$r")'" >&2
    cat "$r/specs/.archive/0009-fixture/spec.md" >&2
    return 1
  }
  # A RUN of a consecutive reservation, so skipping is a loop and not a +1.
  local r2="$TEST_DIR/reserved2"
  mkspec "$r2" archive 0009 0010
  mkspec "$r2" archive 0008 0011
  [ "$(spec_new_next_id "$r2")" = "0012" ] || {
    echo "expected 0012 with 0010 and 0011 both reserved, got '$(spec_new_next_id "$r2")'" >&2
    return 1
  }
}

@test "reserves-specs is read from frontmatter only, never from prose" {
  source "$LIB"
  local r="$TEST_DIR/prose"
  mkspec "$r" archive 0009
  # Reproduces both shapes this repo really contains: a backticked indented
  # mention and one inside an HTML comment. Neither reserves anything, so a
  # loose grep would hold 0010 and hand back 0011.
  mkspec_prose_reservation "$r" 0007 0010
  [ "$(spec_new_next_id "$r")" = "0010" ] || {
    echo "prose was read as a reservation: got '$(spec_new_next_id "$r")', want 0010" >&2
    grep -rn 'reserves-specs' "$r" >&2
    return 1
  }
}

@test "the allocated id is zero-padded to four digits" {
  source "$LIB"
  local r="$TEST_DIR/pad"
  mkspec "$r" specs 0008
  local got; got="$(spec_new_next_id "$r")"
  [ "$got" = "0009" ] || { echo "got '$got'" >&2; return 1; }
  case "$got" in
    [0-9][0-9][0-9][0-9]) : ;;
    *) echo "'$got' is not four digits; a bare 9 breaks every id-prefixed path" >&2; return 1 ;;
  esac
}

# ---- the defect, REPRODUCED AND RUN rather than asserted about -------------

@test "an allocator that scans only specs returns a colliding id on the archived fixture" {
  source "$LIB"
  local r="$TEST_DIR/collide"
  mkspec "$r" specs   0002
  mkspec "$r" archive 0009
  local naive fixed
  naive="$(naive_next_id "$r")"
  fixed="$(spec_new_next_id "$r")"
  # The shipped rule hands back 0003, and 0003 is free here — so the assertion
  # is not "naive is wrong in general" but that it is BELOW an id already taken,
  # which is what makes a collision inevitable rather than possible.
  [ "$naive" != "$fixed" ] || {
    echo "the naive rule agreed with the fixed one, so this fixture does not" >&2
    echo "exercise the defect at all" >&2
    return 1
  }
  [ "$((10#$naive))" -le 9 ] || {
    echo "expected the archive-blind rule to land at or below the archived 0009," >&2
    echo "got '$naive'" >&2
    return 1
  }
  # And on the shape that actually collides: the archived id is max+1 of live.
  local r2="$TEST_DIR/collide2"
  mkspec "$r2" specs   0002
  mkspec "$r2" archive 0003
  [ "$(naive_next_id "$r2")" = "0003" ] || {
    echo "expected the naive rule to return the already-taken 0003" >&2
    return 1
  }
  [ "$(spec_new_next_id "$r2")" = "0004" ] || {
    echo "the fixed allocator must not collide: got '$(spec_new_next_id "$r2")'" >&2
    return 1
  }
}

@test "an allocator that ignores reservations returns the reserved id" {
  source "$LIB"
  local r="$TEST_DIR/ignore-res"
  mkspec "$r" archive 0009 0010
  [ "$(next_id_ignoring_reservations "$r")" = "0010" ] || {
    echo "the reservation-blind variant did not return the reserved id, so this" >&2
    echo "row does not exercise the second half of the fix" >&2
    return 1
  }
  [ "$(spec_new_next_id "$r")" = "0011" ] || {
    echo "the fixed allocator handed back a reserved id" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC8a — a STANDING uniqueness check
# ---------------------------------------------------------------------------

@test "no spec id appears twice across specs and specs archive" {
  source "$LIB"
  # Starts GREEN on the live tree, which is why the row below exists: a check
  # that has never failed is indistinguishable from one that cannot.
  local dupes
  dupes="$(spec_ids_for "$PLUGIN_DIR" | sort | uniq -d)"
  [ -z "$dupes" ] || {
    echo "these spec ids exist in more than one place:" >&2
    printf '%s\n' "$dupes" >&2
    local d
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      ls -d "$PLUGIN_DIR"/specs/"$d"-* "$PLUGIN_DIR"/specs/.archive/"$d"-* 2>/dev/null >&2
    done <<< "$dupes"
    return 1
  }
}

@test "the duplicate-id row fails on a fixture holding one id in specs and the same id archived" {
  source "$LIB"
  local r="$TEST_DIR/dupe"
  # The EXACT shape the archive-blind allocator produces — one live, one
  # archived — not merely two directories in one tree, which is a different
  # and much less likely mistake.
  mkspec "$r" specs   0003
  mkspec "$r" archive 0003
  local dupes
  dupes="$(spec_ids_for "$r" | sort | uniq -d)"
  [ "$dupes" = "0003" ] || {
    echo "the collector did not report 0003 as duplicated; got: '$dupes'" >&2
    echo "ids seen:" >&2
    spec_ids_for "$r" >&2
    return 1
  }
}

@test "spec_ids_for does not deduplicate, or a duplicate could never be seen" {
  source "$LIB"
  local r="$TEST_DIR/nodedupe"
  mkspec "$r" specs   0003
  mkspec "$r" archive 0003
  local n; n="$(spec_ids_for "$r" | grep -c .)"
  [ "$n" -eq 2 ] || {
    echo "expected 2 lines for a duplicated id, got $n — a collector that" >&2
    echo "deduplicates makes the uniqueness row structurally unable to fail" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC8b — the SHIPPED invocation, extracted and RUN
# ---------------------------------------------------------------------------

@test "new.md sources the lib before it allocates an id" {
  local src_line alloc_line
  src_line="$(grep -n 'source .*new\.lib\.sh' "$CMD" | head -1 | cut -d: -f1)"
  alloc_line="$(grep -n 'spec_new_next_id' "$CMD" | head -1 | cut -d: -f1)"
  [ -n "$src_line" ] || { echo "new.md never sources new.lib.sh" >&2; return 1; }
  [ -n "$alloc_line" ] || { echo "new.md never calls spec_new_next_id" >&2; return 1; }
  [ "$src_line" -lt "$alloc_line" ] || {
    echo "new.md calls spec_new_next_id at line $alloc_line but sources the lib" >&2
    echo "at line $src_line — the call would invoke an unsourced function" >&2
    return 1
  }
}

@test "the shipped step-4 invocation, extracted and RUN, allocates on a fixture with archived ids and a reservation" {
  local fence r="$TEST_DIR/shipped"
  fence="$(step4_fence)"
  [ -n "$fence" ] || {
    echo "no bash fence in new.md calls spec_new_next_id, so there is nothing" >&2
    echo "to run and a name grep would be the only pin — which AC8b rejects" >&2
    return 1
  }
  mkspec "$r" specs   0002
  mkspec "$r" archive 0009 0010     # archived maximum, and max+1 reserved
  stub_state "$r"
  # RUN the shipped text in a shell that has only the stub on PATH, so the
  # bootstrap inside the fence is what makes the function available. If the
  # `source` were still in a later step this fails with "command not found".
  local out
  out="$(cd "$r" && PATH="$TEST_DIR/bin:$PATH" bash -c "set -euo pipefail
$fence
printf '%s\n' \"\$NEXT_ID\"" 2>&1)" || {
    echo "the shipped fence failed to run:" >&2
    printf '%s\n' "$out" >&2
    return 1
  }
  [ "$out" = "0011" ] || {
    echo "the shipped fence allocated '$out', expected 0011 (0009 archived, 0010 reserved)" >&2
    return 1
  }
}

@test "the extracted invocation fails when its return value is discarded" {
  # Control for the row above: it must assert on the fence's RESULT, not merely
  # that the fence ran. A fence that called the allocator and threw the answer
  # away would otherwise pass.
  local fence r="$TEST_DIR/discard"
  fence="$(step4_fence | sed 's|^NEXT_ID="\$(spec_new_next_id \(.*\))"$|spec_new_next_id \1 >/dev/null; NEXT_ID=""|')"
  printf '%s\n' "$fence" | grep -qF 'NEXT_ID=""' || {
    echo "the mutation did not apply; the fence shape has changed:" >&2
    step4_fence >&2
    return 1
  }
  mkspec "$r" specs   0002
  mkspec "$r" archive 0009 0010
  stub_state "$r"
  local out
  out="$(cd "$r" && PATH="$TEST_DIR/bin:$PATH" bash -c "set -euo pipefail
$fence
printf '%s\n' \"\$NEXT_ID\"" 2>&1)" || true
  [ "$out" != "0011" ] || {
    echo "the discarding mutant still produced 0011, so the row above is inert" >&2
    return 1
  }
}

@test "new.md no longer instructs the model to allocate by listing specs" {
  # The archive-blind instruction itself, not just the presence of the fix: a
  # model handed both follows whichever it reads first.
  grep -qF 'ls specs/' "$CMD" && {
    echo "new.md still tells the model to allocate from \`ls specs/\`:" >&2
    grep -nF 'ls specs/' "$CMD" >&2
    return 1
  }
  return 0
}

@test "the ls-specs absence row bites when the instruction is restored" {
  local copy="$TEST_DIR/new.md"
  cp "$CMD" "$copy"
  printf '%s\n' '4. Allocate next ID: run `ls specs/ 2>/dev/null` to list existing spec dirs.' >> "$copy"
  grep -qF 'ls specs/' "$copy" || {
    echo "the restored instruction was not detected, so the row above is inert" >&2
    return 1
  }
}
