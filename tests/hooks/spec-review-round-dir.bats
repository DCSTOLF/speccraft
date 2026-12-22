#!/usr/bin/env bats
# Spec 0054 Phase E — the persistent round directory (ACs 14, 14a, 14b, 14c, 14e).
#
# The round dir holds the composed payload and the digest sidecar for the life
# of a round. It must outlive the creating shell (reviewers run concurrently and
# the orchestrator does not block on them), be invisible to git in an
# already-initialized repo with NO migration, and be reclaimable after a crash
# without ever deleting a round that is still running.
#
# Reclamation is LEASE-based, never age-based. An age rule cannot tell a round
# that has been running for an hour from one abandoned an hour ago, and this
# spec's rounds legitimately run long.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  LEGACY="$PLUGIN_DIR/tests/hooks/fixtures/review-dispatch/legacy-repo"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
  REPO="$TEST_DIR/repo"
  ROUNDS="$REPO/.speccraft/.review-rounds"
  mkdir -p "$REPO/.speccraft"
  cd "$REPO"
}

teardown() {
  cd /
  rm -rf "$TEST_DIR"
}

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

# dir_mode <dir> — permission bits, portably. `stat` differs between GNU and
# BSD and its GNU format flag is barred by the portability sweep, so the mode
# comes from `ls -ld` instead.
dir_mode() {
  ls -ld "$1" | awk '{print substr($1, 1, 10)}'
}

# ---------------------------------------------------------------------------
# AC14 — create, survive, clean up
# ---------------------------------------------------------------------------

@test "review_round_dir_create makes a 0700 dir under .speccraft/.review-rounds/" {
  source "$LIB"
  run review_round_dir_create spec 0054 600
  [ "$status" -eq 0 ]

  local dir="$output"
  [ -d "$dir" ]
  # Inside the parent, not merely named like it.
  case "$dir" in
    "$ROUNDS"/*) : ;;
    *) echo "round dir is not under $ROUNDS: $dir" >&2; return 1 ;;
  esac
  # 0700: the payload can carry a spec not yet published, so other users on a
  # shared box must not be able to read it.
  [ "$(dir_mode "$dir")" = "drwx------" ] || {
    echo "expected drwx------, got $(dir_mode "$dir")" >&2
    return 1
  }
}

@test "the round dir survives the creating shell" {
  source "$LIB"
  # Created in a SEPARATE shell that then exits. A dir held open only by the
  # creating process would vanish here, and reviewers outlive the shell that
  # launched them.
  local dir
  dir="$(bash -c "cd '$REPO'; source '$LIB'; review_round_dir_create spec 0054 600")"
  [ -n "$dir" ]
  [ -d "$dir" ]
  [ -f "$dir/lease" ]
}

@test "review_round_cleanup removes a round dir" {
  source "$LIB"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$dir/payload.md"

  run review_round_cleanup "$dir"
  [ "$status" -eq 0 ]
  [ ! -d "$dir" ]
}

@test "review_round_cleanup refuses a path outside .review-rounds/" {
  source "$LIB"
  mkdir -p "$TEST_DIR/elsewhere"
  printf 'keep\n' > "$TEST_DIR/elsewhere/keep.txt"

  run review_round_cleanup "$TEST_DIR/elsewhere"
  assert_named_failure 'review-rounds'
  # Asserted per row, not once at the end: a refusal that deleted first and
  # complained afterwards would still "refuse".
  [ -d "$TEST_DIR/elsewhere" ]
  [ -f "$TEST_DIR/elsewhere/keep.txt" ]
}

@test "review_round_cleanup refuses a symlink" {
  source "$LIB"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$dir/payload.md"
  ln -s "$dir" "$ROUNDS/link-to-round"

  run review_round_cleanup "$ROUNDS/link-to-round"
  [ "$status" -ne 0 ]
  # Nothing deleted: neither the link nor, crucially, its target.
  [ -L "$ROUNDS/link-to-round" ]
  [ -d "$dir" ]
  [ -f "$dir/payload.md" ]
}

@test "review_round_cleanup refuses /" {
  source "$LIB"
  # An absent function also "refuses" and deletes nothing, so this row would
  # pass before the function existed. Assert the premise first.
  command -v review_round_cleanup >/dev/null 2>&1 || {
    echo "review_round_cleanup is not defined; this row would pass vacuously" >&2
    return 1
  }
  run review_round_cleanup /
  [ "$status" -ne 0 ]
  [ -d / ]
  [ -d "$REPO" ]
}

@test "review_round_cleanup refuses an escaping .." {
  source "$LIB"
  # An absent function also "refuses" and deletes nothing, so this row would
  # pass before the function existed. Assert the premise first.
  command -v review_round_cleanup >/dev/null 2>&1 || {
    echo "review_round_cleanup is not defined; this row would pass vacuously" >&2
    return 1
  }
  mkdir -p "$TEST_DIR/sibling"
  printf 'keep\n' > "$TEST_DIR/sibling/keep.txt"

  # Lexically under .review-rounds/, but resolves outside it. Comparing the
  # strings instead of the resolved paths is what makes this pass.
  run review_round_cleanup "$ROUNDS/../../../sibling"
  [ "$status" -ne 0 ]
  [ -d "$TEST_DIR/sibling" ]
  [ -f "$TEST_DIR/sibling/keep.txt" ]
}

@test "review_round_cleanup refuses the .review-rounds parent itself" {
  source "$LIB"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"

  # "Inside the parent" must mean strictly inside: wiping the parent would take
  # every concurrent round with it.
  run review_round_cleanup "$ROUNDS"
  [ "$status" -ne 0 ]
  [ -d "$ROUNDS" ]
  [ -d "$dir" ]
}

@test "cleanup resolves symlinks on both sides under a symlinked TMPDIR" {
  source "$LIB"
  # The macOS shape: TMPDIR itself is a symlink, so the repo root resolves to a
  # different prefix than the path the caller holds. Comparing one resolved
  # side against one unresolved side refuses a legitimate round dir (spec 0050
  # defect A).
  local real link
  real="$TEST_DIR/real-tmp"
  link="$TEST_DIR/link-tmp"
  mkdir -p "$real/repo/.speccraft"
  ln -s "$real" "$link"

  cd "$link/repo"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  [ -d "$dir" ]

  run review_round_cleanup "$dir"
  [ "$status" -eq 0 ] || {
    echo "a legitimate round dir reached through a symlinked TMPDIR must be removable; got: $output" >&2
    return 1
  }
  [ ! -d "$dir" ]
}

@test "cleanup resolves a symlinked ancestor of the repo root" {
  source "$LIB"
  local real link
  real="$TEST_DIR/real-parent"
  link="$TEST_DIR/link-parent"
  mkdir -p "$real/nested/repo/.speccraft"
  ln -s "$real" "$link"

  cd "$link/nested/repo"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"

  run review_round_cleanup "$dir"
  [ "$status" -eq 0 ] || {
    echo "a symlinked ANCESTOR must not make the round dir unremovable; got: $output" >&2
    return 1
  }
  [ ! -d "$dir" ]
}

# ---------------------------------------------------------------------------
# AC14a — ignored with no migration
# ---------------------------------------------------------------------------

@test "review_round_dir_create writes .speccraft/.review-rounds/.gitignore containing *" {
  source "$LIB"
  review_round_dir_create spec 0054 600 >/dev/null
  [ -f "$ROUNDS/.gitignore" ]
  grep -qxF '*' "$ROUNDS/.gitignore"
}

@test "the .gitignore write is idempotent across two rounds" {
  source "$LIB"
  review_round_dir_create spec 0054 600 >/dev/null
  local before
  before="$(cat "$ROUNDS/.gitignore")"
  review_round_dir_create spec 0055 600 >/dev/null

  # Byte-identical, not merely "still contains *": an append-per-round would
  # grow the file without ever being noticed.
  [ "$(cat "$ROUNDS/.gitignore")" = "$before" ]
  [ "$(grep -c . "$ROUNDS/.gitignore")" -eq 1 ]
}

@test "git check-ignore reports the round dir and its payload ignored in a fresh repo" {
  source "$LIB"
  git -C "$REPO" init -q
  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$dir/payload.md"

  git -C "$REPO" check-ignore -q "$dir" || {
    echo "the round dir is not ignored" >&2
    return 1
  }
  git -C "$REPO" check-ignore -q "$dir/payload.md" || {
    echo "the round payload is not ignored" >&2
    return 1
  }
}

@test "a pre-0054 installed-base repo ignores the round dir with no re-init" {
  source "$LIB"
  # THE case that matters. The host's .gitignore is the checked-in fixture — a
  # byte-copy of what /speccraft:init wrote before this spec — and it is never
  # touched: no re-init, no template update, no edit. The round dir can only be
  # ignored by the .gitignore written INSIDE .review-rounds/.
  git -C "$REPO" init -q
  cp "$LEGACY/gitignore.pre0054" "$REPO/.gitignore"

  # The fixture must say nothing about the round dir, or this row proves
  # nothing about the mechanism.
  if grep -q 'review-rounds' "$REPO/.gitignore"; then
    echo "the legacy fixture already mentions review-rounds; the row is vacuous" >&2
    return 1
  fi

  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$dir/payload.md"

  git -C "$REPO" check-ignore -q "$dir" || {
    echo "a pre-0054 repo does not ignore the round dir" >&2
    return 1
  }
  git -C "$REPO" check-ignore -q "$dir/payload.md" || {
    echo "a pre-0054 repo does not ignore the round payload" >&2
    return 1
  }

  # And the host's own file is unchanged — "no migration" means exactly that.
  cmp -s "$LEGACY/gitignore.pre0054" "$REPO/.gitignore" || {
    echo "the host's .gitignore was modified; this must need no migration" >&2
    return 1
  }
}

@test "git add -A in a pre-0054 repo stages nothing from the round dir" {
  source "$LIB"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email t@example.com
  git -C "$REPO" config user.name T
  cp "$LEGACY/gitignore.pre0054" "$REPO/.gitignore"

  local dir
  dir="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$dir/payload.md"
  printf 'digest\n' > "$dir/digests.txt"

  git -C "$REPO" add -A
  # check-ignore proves the rule; this proves the OUTCOME an operator would
  # actually hit. A round payload can quote an unpublished spec.
  if git -C "$REPO" diff --cached --name-only | grep -q 'review-rounds'; then
    echo "git add -A staged something from the round dir:" >&2
    git -C "$REPO" diff --cached --name-only >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# AC14e — the timeout parameter is wired, proven by test not signature
# ---------------------------------------------------------------------------

# lease_expiry <dir> — the absolute unix expiry recorded in the lease.
lease_expiry() {
  awk '$1 == "expires_at" { print $2; exit }' "$1/lease"
}

@test "two different timeouts yield two different lease expiries, each timeout plus 300" {
  source "$LIB"
  local now a b ea eb
  now="$(date +%s)"
  a="$(review_round_dir_create spec 0054 600)"
  b="$(review_round_dir_create spec 0055 1800)"
  ea="$(lease_expiry "$a")"
  eb="$(lease_expiry "$b")"

  [ -n "$ea" ] && [ -n "$eb" ] || {
    echo "a lease carried no parseable expires_at (a=$ea b=$eb)" >&2
    return 1
  }
  [ "$ea" != "$eb" ] || {
    echo "both timeouts produced the same expiry ($ea); the parameter is not wired" >&2
    return 1
  }

  # timeout + 300, allowing a couple of seconds for the clock to move between
  # the two creates. Asserted as a window rather than an equality so the row is
  # not flaky, but tight enough that a wrong grace or a dropped timeout fails.
  local want_a=$((now + 600 + 300)) want_b=$((now + 1800 + 300))
  [ "$ea" -ge "$want_a" ] && [ "$ea" -le $((want_a + 5)) ] || {
    echo "expiry a=$ea outside [$want_a, $((want_a + 5))]" >&2
    return 1
  }
  [ "$eb" -ge "$want_b" ] && [ "$eb" -le $((want_b + 5)) ] || {
    echo "expiry b=$eb outside [$want_b, $((want_b + 5))]" >&2
    return 1
  }
}

@test "the .building name the helper chose is recorded by its instrumentation" {
  source "$LIB"
  # AC14e permits interleaving OR instrumentation and this uses the latter: a
  # successful create mv's the .building name away, so listing the directory
  # afterwards cannot observe it. An AC that asserts a state the test cannot
  # reach is the defect round 5 found in AC14d.
  local dir build_name
  dir="$(review_round_dir_create spec 0054 600)"

  # Read from the DURABLE record, not from REVIEW_ROUND_BUILD_NAME: taking the
  # round path by command substitution runs the helper in a subshell, so the
  # variable is discarded before this shell could see it. That is true of every
  # real caller too, which is why the helper writes the name down.
  [ -f "$dir/build-name" ] || {
    echo "the helper recorded no build name" >&2
    return 1
  }
  build_name="$(cat "$dir/build-name")"
  case "$build_name" in
    .building-*) : ;;
    *) echo "unexpected build name: $build_name" >&2; return 1 ;;
  esac

  # The name must carry the SAME absolute expiry as the lease, because the
  # sweep reclaims an abandoned .building dir by reading its name.
  local name_expiry
  # Field 2: the name is `.building-<expiry>-<pid>-<rand>`, so splitting on
  # "-" puts the expiry in $2 and the PID in $3 — reading $3 compares a pid
  # against a timestamp and looks like a mismatch.
  name_expiry="$(printf '%s\n' "$build_name" | awk -F- '{print $2}')"
  [ "$name_expiry" = "$(lease_expiry "$dir")" ] || {
    echo "name expiry $name_expiry != lease expiry $(lease_expiry "$dir")" >&2
    return 1
  }

  # And it is gone: the publish is a rename, not a copy.
  [ ! -d "$ROUNDS/$build_name" ]
}

@test "review_round_lease_expired distinguishes active, expired and unparseable" {
  source "$LIB"
  local dir
  dir="$(review_round_dir_create spec 0054 600)"

  # Captured, never called bare: this lib turns on errexit at source time, and
  # an ACTIVE lease returns 1, which would abort the test body before the
  # assertion could run.
  local rc=0
  review_round_lease_expired "$dir" || rc=$?
  [ "$rc" -eq 1 ] || { echo "a fresh lease must read as active, got $rc" >&2; return 1; }

  printf 'expires_at 1\n' > "$dir/lease"
  rc=0
  review_round_lease_expired "$dir" || rc=$?
  [ "$rc" -eq 0 ] || { echo "an expiry in 1970 must read as expired, got $rc" >&2; return 1; }

  printf 'garbage\n' > "$dir/lease"
  rc=0
  review_round_lease_expired "$dir" || rc=$?
  [ "$rc" -eq 2 ] || { echo "an unparseable lease must be distinguishable, got $rc" >&2; return 1; }

  rm -f "$dir/lease"
  rc=0
  review_round_lease_expired "$dir" || rc=$?
  [ "$rc" -eq 2 ] || { echo "a missing lease must be distinguishable, got $rc" >&2; return 1; }
}

@test "the round dir uses no date -d, which BSD date does not support" {
  # The expiry is now + timeout + 300, computed with shell arithmetic on
  # `date +%s`. GNU's -d would work in CI and fail on macOS.
  run bash -c 'cat "$1"/commands/spec/review*.lib.sh | grep -vE "^[[:space:]]*#" | grep -nE "date[[:space:]]+-d[[:space:]]"' _ "$PLUGIN_DIR"
  [ "$status" -ne 0 ]
}

# ---------------------------------------------------------------------------
# AC14b / AC14c — review_round_sweep: lease-based reclamation
#
# Age is never a reason to delete. A round legitimately running for an hour and
# one abandoned an hour ago look identical by mtime, so every row below fakes
# the mtimes far into the past and asserts the LEASE decided the outcome.
# ---------------------------------------------------------------------------

# age_dir <dir> — backdate a directory so any age-based rule would fire.
age_dir() {
  touch -t 200001010000 "$1"
}

# make_round <kind> <id> <timeout> — create a round and echo its path.
make_round() {
  review_round_dir_create "$1" "$2" "$3"
}

@test "review_round_sweep removes only the dir whose lease has expired" {
  source "$LIB"
  local expired active
  expired="$(make_round spec 0001 600)"
  active="$(make_round spec 0002 600)"
  printf 'payload-active\n' > "$active/payload.md"
  printf 'payload-expired\n' > "$expired/payload.md"

  # Expire one lease outright; both dirs are backdated, so an age rule would
  # take them both.
  printf 'expires_at 1\n' > "$expired/lease"
  age_dir "$expired"
  age_dir "$active"

  run review_round_sweep
  [ "$status" -eq 0 ]

  [ ! -d "$expired" ] || { echo "the expired round was not reclaimed" >&2; return 1; }
  [ -d "$active" ] || { echo "the OLD BUT ACTIVE round was deleted — age drove the decision" >&2; return 1; }
}

@test "the old-but-active round payload is intact after the sweep" {
  source "$LIB"
  local active
  active="$(make_round spec 0002 600)"
  printf 'payload-active\n' > "$active/payload.md"
  age_dir "$active"

  review_round_sweep

  # Not just the directory: the bytes a reviewer is still reading.
  [ -f "$active/payload.md" ]
  grep -qxF 'payload-active' "$active/payload.md"
}

@test "a dir with a missing lease is removed" {
  source "$LIB"
  local d
  d="$(make_round spec 0003 600)"
  rm -f "$d/lease"

  review_round_sweep
  [ ! -d "$d" ]
}

@test "a dir with an unparseable lease is removed" {
  source "$LIB"
  local d
  d="$(make_round spec 0004 600)"
  printf 'this is not a lease\n' > "$d/lease"

  review_round_sweep
  [ ! -d "$d" ]
}

@test "review_round_sweep takes no age or max-age argument" {
  source "$LIB"
  command -v review_round_sweep >/dev/null 2>&1 || {
    echo "review_round_sweep is not defined; this row would pass vacuously" >&2
    return 1
  }
  local d
  d="$(make_round spec 0005 600)"
  age_dir "$d"

  # Passing one is a usage error, not a silently ignored argument: an ignored
  # --max-age would read as "age sweeping is supported" at every call site.
  run review_round_sweep --max-age 3600
  [ "$status" -ne 0 ]
  run review_round_sweep 3600
  [ "$status" -ne 0 ]

  # And the active round is still there — the rejected call deleted nothing.
  [ -d "$d" ]
}

@test "no age or max-age option exists anywhere in the lib" {
  # The companion static check. Comment lines excluded so the lib may explain
  # why age sweeping is refused; the next row proves the filter still bites.
  run bash -c 'cat "$1"/commands/spec/review*.lib.sh | grep -vE "^[[:space:]]*#" | grep -nE "max[-_]age|[-][-]age"' _ "$PLUGIN_DIR"
  [ "$status" -ne 0 ]
}

@test "the age-option guard bites on an executable line" {
  local probe="$TEST_DIR/probe.sh"
  printf '%s\n' '# a comment mentioning max-age must not trip it' > "$probe"
  run sh -c "cat '$probe' | grep -vE '^[[:space:]]*#' | grep -nE 'max[-_]age|--age'"
  [ "$status" -ne 0 ]

  printf '%s\n' 'f() { sweep --max-age 60; }' >> "$probe"
  run sh -c "cat '$probe' | grep -vE '^[[:space:]]*#' | grep -nE 'max[-_]age|--age'"
  [ "$status" -eq 0 ]
}

@test "a fresh .building dir survives a concurrent sweep" {
  source "$LIB"
  # A creator part-way through. Its expiry is in the future, so the sweep must
  # leave it alone — otherwise every round creation races the sweeper.
  local now expiry build
  now="$(date +%s)"
  expiry=$((now + 900))
  mkdir -p "$ROUNDS"
  build="$ROUNDS/.building-$expiry-99999-1"
  mkdir -m 0700 "$build"

  review_round_sweep
  [ -d "$build" ] || { echo "a fresh .building dir was reclaimed mid-creation" >&2; return 1; }
}

@test "a .building dir whose encoded expiry has passed is reclaimed" {
  source "$LIB"
  local build
  mkdir -p "$ROUNDS"
  build="$ROUNDS/.building-1-99999-2"
  mkdir -m 0700 "$build"

  review_round_sweep
  [ ! -d "$build" ] || { echo "an abandoned .building dir was never reclaimed" >&2; return 1; }
}

@test "the sweep reads the expiry off the name and never recomputes it" {
  source "$LIB"
  # Two abandoned builders with DIFFERENT encoded expiries, judged on their
  # own thresholds. A sweep that read one config value, or recomputed from
  # now+timeout, could not tell these apart.
  local now future past
  now="$(date +%s)"
  mkdir -p "$ROUNDS"
  future="$ROUNDS/.building-$((now + 900))-99999-3"
  past="$ROUNDS/.building-$((now - 900))-99999-4"
  mkdir -m 0700 "$future" "$past"
  # Both backdated: only the NAME may decide.
  age_dir "$future"
  age_dir "$past"

  review_round_sweep
  [ -d "$future" ] || { echo "the not-yet-expired builder was reclaimed" >&2; return 1; }
  [ ! -d "$past" ] || { echo "the expired builder was not reclaimed" >&2; return 1; }
}

@test "a published round dir is never matched by the .building rule" {
  source "$LIB"
  # A published round whose lease is active must survive even though an
  # abandoned builder with a long-past expiry sits beside it.
  local published build
  published="$(make_round spec 0006 600)"
  mkdir -p "$ROUNDS"
  build="$ROUNDS/.building-1-99999-5"
  mkdir -m 0700 "$build"
  age_dir "$published"

  review_round_sweep
  [ -d "$published" ] || { echo "a published round was taken by the .building rule" >&2; return 1; }
  [ ! -d "$build" ]
}

@test "a created round survives a sweep looped against a creator looped" {
  source "$LIB"
  command -v review_round_sweep >/dev/null 2>&1 || {
    echo "review_round_sweep is not defined; this row would pass vacuously" >&2
    return 1
  }
  # AC14c, the publish race. Without the build-then-rename ordering, a sweep
  # running concurrently with a creator would see a dir under its FINAL name
  # with no lease yet and reclaim it.
  local sweeper_pid i dir
  bash -c "cd '$REPO'; source '$LIB'; set +e; for i in \$(seq 1 60); do review_round_sweep >/dev/null 2>&1; done" &
  sweeper_pid=$!

  local created=0 survived=0
  for i in 1 2 3 4 5 6 7 8 9 10; do
    dir="$(review_round_dir_create spec "007$i" 600)"
    created=$((created + 1))
    [ -d "$dir" ] && survived=$((survived + 1))
    [ -f "$dir/lease" ] || {
      echo "a published round had no lease: $dir" >&2
      kill "$sweeper_pid" 2>/dev/null || true
      return 1
    }
  done

  wait "$sweeper_pid" 2>/dev/null || true
  [ "$survived" -eq "$created" ] || {
    echo "only $survived of $created rounds survived the concurrent sweep" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC15a / AC15b — quarantine
#
# Two outcomes leave a reviewer that MIGHT STILL BE RUNNING:
# codex-cancel-unconfirmed and subagent-stop-failed. Deleting the round dir
# then would destroy the only record of what was dispatched while the reviewer
# is still live, so the dir is RETAINED and a quarantine record is written.
# Quarantine beats unconditional cleanup, and beats the lease: a quarantined
# dir outlives its own expiry.
# ---------------------------------------------------------------------------

# codex_stub_env — a stub `node` on PATH plus an argv log, so a quarantine
# probe can be observed without a real Codex plugin.
codex_stub_env() {
  STUB_NODE="$PLUGIN_DIR/tests/hooks/stubs/stub-node.sh"
  CODEX_FIX="$PLUGIN_DIR/tests/hooks/fixtures/review-dispatch/codex"
  ARGV_LOG="$TEST_DIR/argv.log"
  FAKE_HOME="$TEST_DIR/home"
  mkdir -p "$TEST_DIR/bin" "$FAKE_HOME/.claude/plugins"
  ln -sf "$STUB_NODE" "$TEST_DIR/bin/node"
  : > "$ARGV_LOG"
  export HOME="$FAKE_HOME"
  export PATH="$TEST_DIR/bin:$PATH"
  export STUB_CODEX_ARGV_LOG="$ARGV_LOG"
  export STUB_CODEX_STATE_DIR="$TEST_DIR"
  export STUB_CODEX_FIXTURE_DIR="$CODEX_FIX"
}

make_companion_root() {
  mkdir -p "$1/scripts" "$1/.claude-plugin"
  printf '// stub companion\n' > "$1/scripts/codex-companion.mjs"
  printf '{ "name": "codex", "version": "1.0.6" }\n' > "$1/.claude-plugin/plugin.json"
}

q_field() {
  awk -v k="$2" '$1 == k { $1 = ""; sub(/^[ \t]+/, ""); print; exit }' "$1/quarantine"
}

@test "review_round_quarantine records the id, outcome, time and mode" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0054 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  run review_round_quarantine "$d" task-abc123 codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  [ "$status" -eq 0 ]
  [ -f "$d/quarantine" ]

  [ "$(q_field "$d" id)" = "task-abc123" ]
  [ "$(q_field "$d" outcome)" = "codex-cancel-unconfirmed" ]
  [ "$(q_field "$d" mode)" = "codex-plugin" ]
  # A timestamp, so an operator can tell a quarantine from last week from one
  # from a minute ago.
  printf '%s\n' "$(q_field "$d" at)" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' || {
    echo "expected an ISO-8601 UTC timestamp, got: $(q_field "$d" at)" >&2
    return 1
  }
}

@test "a codex-plugin quarantine records the canonical resolved companion root" {
  source "$LIB"
  codex_stub_env
  local d real link
  d="$(review_round_dir_create spec 0054 600)"
  real="$TEST_DIR/real-root"
  link="$TEST_DIR/link-root"
  make_companion_root "$real"
  ln -s "$real" "$link"

  # Recorded CANONICAL: the probe later runs against this path, possibly long
  # after the symlink that named it has gone.
  review_round_quarantine "$d" task-1 codex-cancel-unconfirmed codex-plugin "$link" "$REPO"
  [ "$(q_field "$d" root)" = "$(cd "$real" && pwd -P)" ]
}

@test "a codex-plugin quarantine without a root is a named error" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0054 600)"

  # Without a root there is nothing to probe, and probing an arbitrary install
  # would ask the wrong companion about someone else's job.
  run review_round_quarantine "$d" task-1 codex-cancel-unconfirmed codex-plugin
  assert_named_failure 'root'
  [ ! -f "$d/quarantine" ]
}

@test "a subagent quarantine omits the root" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0054 600)"

  run review_round_quarantine "$d" agent-7 subagent-stop-failed subagent
  [ "$status" -eq 0 ]
  [ "$(q_field "$d" mode)" = "subagent" ]
  [ -z "$(q_field "$d" root)" ] || {
    echo "a subagent quarantine must record no companion root; got: $(q_field "$d" root)" >&2
    return 1
  }
}

@test "review_round_quarantined returns zero for a quarantined dir" {
  source "$LIB"
  codex_stub_env
  local d clean rc=0
  d="$(review_round_dir_create spec 0054 600)"
  clean="$(review_round_dir_create spec 0055 600)"
  review_round_quarantine "$d" agent-7 subagent-stop-failed subagent

  review_round_quarantined "$d" || rc=$?
  [ "$rc" -eq 0 ]
  rc=0
  review_round_quarantined "$clean" || rc=$?
  [ "$rc" -ne 0 ]
}

@test "review_round_cleanup refuses a quarantined dir and deletes nothing" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$d/payload.md"
  review_round_quarantine "$d" agent-7 subagent-stop-failed subagent

  run review_round_cleanup "$d"
  assert_named_failure 'quarantin'
  [ -d "$d" ]
  [ -f "$d/payload.md" ]
  [ -f "$d/quarantine" ]
}

@test "review_round_sweep reports and does not delete a quarantined dir whose lease expired" {
  source "$LIB"
  codex_stub_env
  # The probe must say the job is STILL RUNNING, so the quarantine is genuinely
  # UNRESOLVED — which is the state AC15a's "reports and does not delete" rule
  # is about. The sweep now probes (it previously did not), so a stub left on
  # its default `completed` would make this row assert the opposite thing: a
  # resolvable quarantine, which the sweep is supposed to reclaim.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  local d
  d="$(review_round_dir_create spec 0054 600)"
  printf 'payload\n' > "$d/payload.md"
  review_round_quarantine "$d" task-xyz codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root-a" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  run review_round_sweep
  [ "$status" -eq 0 ]
  [ -d "$d" ] || { echo "a quarantined dir was deleted by the sweep" >&2; return 1; }
  [ -f "$d/payload.md" ]

  # Which assertion is load-bearing, since the protection is doubled on
  # purpose: retention alone does NOT prove the sweep's own branch, because
  # review_round_cleanup independently refuses a quarantined dir — disabling
  # the sweep's check leaves this row passing. The row that catches that is
  # "the sweep report line is grep-able in the stated shape", because the
  # cleanup refusal retains the dir silently and emits no report.
  #
  # Both layers are kept: the sweep decides to report, and cleanup is the
  # backstop for any future caller that deletes without asking.
}

@test "a quarantined dir outlives its own expired lease" {
  source "$LIB"
  codex_stub_env
  # The probe must say the job is STILL RUNNING, so the quarantine is genuinely
  # UNRESOLVED — which is the state AC15a's "reports and does not delete" rule
  # is about. The sweep now probes (it previously did not), so a stub left on
  # its default `completed` would make this row assert the opposite thing: a
  # resolvable quarantine, which the sweep is supposed to reclaim.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  local d
  d="$(review_round_dir_create spec 0054 600)"
  review_round_quarantine "$d" task-xyz codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root-a" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"
  age_dir "$d"

  # Three sweeps: it is quarantine, not a not-yet-expired lease, that retains it.
  review_round_sweep >/dev/null
  review_round_sweep >/dev/null
  review_round_sweep >/dev/null
  [ -d "$d" ]
}

@test "the sweep report line is grep-able in the stated shape" {
  source "$LIB"
  codex_stub_env
  # The probe must say the job is STILL RUNNING, so the quarantine is genuinely
  # UNRESOLVED — which is the state AC15a's "reports and does not delete" rule
  # is about. The sweep now probes (it previously did not), so a stub left on
  # its default `completed` would make this row assert the opposite thing: a
  # resolvable quarantine, which the sweep is supposed to reclaim.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  local d
  d="$(review_round_dir_create spec 0054 600)"
  review_round_quarantine "$d" task-xyz codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root-a" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  run review_round_sweep
  [ "$status" -eq 0 ]
  # <dir>: quarantined <outcome> <id> lease-expired <iso-ts>
  printf '%s\n' "$output" \
    | grep -qE "^$d: quarantined codex-cancel-unconfirmed task-xyz lease-expired [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$" || {
    echo "the report line is not in the stated shape; got: $output" >&2
    return 1
  }
}

@test "removing the quarantine file lets the same sweep reclaim the dir" {
  source "$LIB"
  codex_stub_env
  # The probe must say the job is STILL RUNNING, so the quarantine is genuinely
  # UNRESOLVED — which is the state AC15a's "reports and does not delete" rule
  # is about. The sweep now probes (it previously did not), so a stub left on
  # its default `completed` would make this row assert the opposite thing: a
  # resolvable quarantine, which the sweep is supposed to reclaim.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  local d
  d="$(review_round_dir_create spec 0054 600)"
  review_round_quarantine "$d" task-xyz codex-cancel-unconfirmed codex-plugin "$TEST_DIR/root-a" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  review_round_sweep >/dev/null
  [ -d "$d" ]

  # Operator action: the one escape hatch that needs no probe.
  rm -f "$d/quarantine"
  review_round_sweep >/dev/null
  [ ! -d "$d" ]
}

@test "a quarantined codex-plugin round is reclaimed after a stub status reports the job inactive" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0054 600)"
  root="$TEST_DIR/root-live"
  make_companion_root "$root"
  review_round_quarantine "$d" task-live codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  # The job is terminal now, so the quarantine's reason is gone.
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  run review_round_quarantine_resolve "$d"
  [ "$status" -eq 0 ]
  [ ! -f "$d/quarantine" ]

  # And the sweep can now do its job.
  review_round_sweep >/dev/null
  [ ! -d "$d" ]
}

@test "the SWEEP itself reclaims a quarantine whose job has terminated" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0054 600)"
  root="$TEST_DIR/root-sweep-live"
  make_companion_root "$root"
  review_round_quarantine "$d" task-sweep codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  # The row above calls review_round_quarantine_resolve itself and only then
  # sweeps — so it passed even though the sweep never probed anything, and a
  # quarantine whose job had long since finished was reported forever and the
  # round dir leaked until someone deleted it by hand. AC15a says the SWEEP
  # reclaims it once a later status confirms termination, so the sweep has to
  # be the only thing called here. Found by cross-model review, round 6.
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  run review_round_sweep
  [ "$status" -eq 0 ]
  [ ! -d "$d" ] || {
    echo "the sweep did not reclaim a resolvable quarantine; it reported:" >&2
    printf '%s\n' "$output" >&2
    return 1
  }
}

@test "the sweep reports, and does not delete, a quarantine whose job is still running" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0054 600)"
  root="$TEST_DIR/root-sweep-busy"
  make_companion_root "$root"
  review_round_quarantine "$d" task-busy2 codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  printf 'expires_at 1\n' > "$d/lease"

  # The premise for the row above: probing must not have become "delete on any
  # probe". A live job keeps its dir AND keeps its grep-able report line.
  export STUB_CODEX_STATUS_SEQUENCE='running'
  run review_round_sweep
  [ "$status" -eq 0 ]
  [ -d "$d" ] || { echo "a live job's round dir must survive the sweep" >&2; return 1; }
  printf '%s\n' "$output" | grep -qF 'quarantined' || {
    echo "a retained quarantine must still be reported; got: $output" >&2
    return 1
  }
}

@test "the sweep retains a subagent quarantine, which no probe can resolve" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0054 600)"
  review_round_quarantine "$d" agent-9 subagent-stop-failed subagent
  printf 'expires_at 1\n' > "$d/lease"

  # No shell-reachable API reports whether a subagent is alive, so the resolver
  # refuses outright (AC15b) and the sweep must treat that refusal as "still
  # quarantined" rather than as a probe it may ignore.
  run review_round_sweep
  [ "$status" -eq 0 ]
  [ -d "$d" ] || {
    echo "a subagent quarantine must never be reclaimed by a probe" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qF 'quarantined' || {
    echo "the retained subagent quarantine must be reported; got: $output" >&2
    return 1
  }
}

@test "the sweep retains a codex-plugin quarantine whose probe cannot run" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0054 600)"
  # A record with no companion root: the resolver returns an error, not a
  # verdict. An implementation that reclaimed on any non-success would delete a
  # round whose reviewer may still be running — the worst available outcome.
  printf 'id task-noroot\noutcome codex-cancel-unconfirmed\nmode codex-plugin\n' > "$d/quarantine"
  printf 'expires_at 1\n' > "$d/lease"

  run review_round_sweep
  [ "$status" -eq 0 ]
  [ -d "$d" ] || {
    echo "an unprobeable quarantine must be retained, never reclaimed" >&2
    return 1
  }
}

@test "a still-running job leaves the quarantine in place" {
  source "$LIB"
  codex_stub_env
  local d root rc=0
  d="$(review_round_dir_create spec 0054 600)"
  root="$TEST_DIR/root-busy"
  make_companion_root "$root"
  review_round_quarantine "$d" task-busy codex-cancel-unconfirmed codex-plugin "$root" "$REPO"

  export STUB_CODEX_STATUS_SEQUENCE='running'
  review_round_quarantine_resolve "$d" || rc=$?
  [ "$rc" -ne 0 ]
  [ -f "$d/quarantine" ] || { echo "a still-running job must stay quarantined" >&2; return 1; }
}

@test "the status probe goes to the root recorded in the quarantine file, not a re-resolved one" {
  source "$LIB"
  codex_stub_env
  local d recorded other
  d="$(review_round_dir_create spec 0054 600)"
  recorded="$TEST_DIR/root-recorded"
  other="$TEST_DIR/root-other"
  make_companion_root "$recorded"
  make_companion_root "$other"

  review_round_quarantine "$d" task-rec codex-cancel-unconfirmed codex-plugin "$recorded" "$REPO"

  # NOW make re-resolution produce a DIFFERENT answer: installed_plugins.json
  # points only at `other`. An implementation that re-resolves instead of
  # reading the record back would probe `other` and still look correct on
  # every other row — this is the only row that proves the field is USED.
  printf '{ "version": 2, "plugins": { "codex@openai-codex": [{ "scope": "user", "installPath": "%s", "version": "1.0.6" }] } }\n' \
    "$other" > "$FAKE_HOME/.claude/plugins/installed_plugins.json"

  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  run review_round_quarantine_resolve "$d"
  [ "$status" -eq 0 ]

  grep -qF -- "$recorded/scripts/codex-companion.mjs status task-rec" "$ARGV_LOG" || {
    echo "the probe did not go to the RECORDED root:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
  if grep -qF -- "$other/scripts/codex-companion.mjs" "$ARGV_LOG"; then
    echo "the probe went to a re-resolved root instead of the recorded one:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}

@test "two installations with one quarantined job each are probed with their own companion" {
  source "$LIB"
  codex_stub_env
  local d1 d2 r1 r2
  d1="$(review_round_dir_create spec 0054 600)"
  d2="$(review_round_dir_create spec 0055 600)"
  r1="$TEST_DIR/inst-1"
  r2="$TEST_DIR/inst-2"
  make_companion_root "$r1"
  make_companion_root "$r2"
  review_round_quarantine "$d1" job-one codex-cancel-unconfirmed codex-plugin "$r1" "$REPO"
  review_round_quarantine "$d2" job-two codex-cancel-unconfirmed codex-plugin "$r2" "$REPO"

  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  review_round_quarantine_resolve "$d1" >/dev/null
  review_round_quarantine_resolve "$d2" >/dev/null

  # Per-root call counts: each job asked its OWN companion about itself.
  [ "$(grep -cF -- "$r1/scripts/codex-companion.mjs status job-one" "$ARGV_LOG")" -eq 1 ]
  [ "$(grep -cF -- "$r2/scripts/codex-companion.mjs status job-two" "$ARGV_LOG")" -eq 1 ]
  [ "$(grep -cF -- "$r1/scripts/codex-companion.mjs status job-two" "$ARGV_LOG")" -eq 0 ]
  [ "$(grep -cF -- "$r2/scripts/codex-companion.mjs status job-one" "$ARGV_LOG")" -eq 0 ]
}

@test "a quarantined subagent round is reclaimed by no probe" {
  source "$LIB"
  codex_stub_env
  local d rc=0
  d="$(review_round_dir_create spec 0054 600)"
  review_round_quarantine "$d" agent-7 subagent-stop-failed subagent

  review_round_quarantine_resolve "$d" || rc=$?
  [ "$rc" -ne 0 ] || {
    echo "a subagent quarantine must not resolve itself" >&2
    return 1
  }
  [ -f "$d/quarantine" ]

  # And nothing was asked of any companion: there is no subagent equivalent of
  # `status <job-id>`, so only an operator removing the file resolves this.
  [ "$(grep -c 'codex-companion.mjs' "$ARGV_LOG")" -eq 0 ] || {
    echo "a companion was probed for a SUBAGENT quarantine:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
}

@test "no Agent-tool termination query is attempted for a quarantined subagent round" {
  # Negative over the lib: there is no API by which a shell can ask whether a
  # subagent is still alive, so reaching for one would be inventing a
  # capability. Comment lines excluded; the next row proves the filter bites.
  run bash -c 'cat "$1"/commands/spec/review*.lib.sh | grep -vE "^[[:space:]]*#" | grep -nE "TaskStop|AgentStatus|agent-status"' _ "$PLUGIN_DIR"
  [ "$status" -ne 0 ]
}

@test "the Agent-tool guard bites on an executable line" {
  local probe="$TEST_DIR/probe2.sh"
  printf '%s\n' '# a comment mentioning TaskStop must not trip it' > "$probe"
  run sh -c "cat '$probe' | grep -vE '^[[:space:]]*#' | grep -nE 'TaskStop|AgentStatus|agent-status'"
  [ "$status" -ne 0 ]

  printf '%s\n' 'f() { TaskStop "$1"; }' >> "$probe"
  run sh -c "cat '$probe' | grep -vE '^[[:space:]]*#' | grep -nE 'TaskStop|AgentStatus|agent-status'"
  [ "$status" -eq 0 ]
}

@test "no exit path both quarantines and deletes" {
  source "$LIB"
  codex_stub_env
  local d outcome
  # The job is still running, so neither quarantine is resolvable. That is the
  # premise of the whole row: "quarantine beats cleanup" is a claim about a
  # reviewer that may STILL BE ALIVE. A resolvable quarantine is a different
  # case, and the sweep is now required to reclaim that one (AC15a).
  export STUB_CODEX_STATUS_SEQUENCE='running'
  # AC15a. Asserted for BOTH quarantining outcomes: the two rules are mutually
  # exclusive by construction, not by the order a caller happens to use.
  for outcome in codex-cancel-unconfirmed subagent-stop-failed; do
    d="$(review_round_dir_create spec 0054 600)"
    printf 'payload\n' > "$d/payload.md"
    if [ "$outcome" = codex-cancel-unconfirmed ]; then
      review_round_quarantine "$d" job-x "$outcome" codex-plugin "$TEST_DIR/root-a" "$REPO"
    else
      review_round_quarantine "$d" agent-x "$outcome" subagent
    fi

    # Direct cleanup: refused.
    run review_round_cleanup "$d"
    [ "$status" -ne 0 ] || {
      echo "$outcome: cleanup deleted a quarantined dir" >&2
      return 1
    }
    [ -d "$d" ]

    # Sweep with an expired lease: reports, does not delete.
    printf 'expires_at 1\n' > "$d/lease"
    review_round_sweep >/dev/null
    [ -d "$d" ] || {
      echo "$outcome: the sweep deleted a quarantined dir" >&2
      return 1
    }
    [ -f "$d/payload.md" ]
  done
}

# ---------------------------------------------------------------------------
# Spec 0055 AC3a — a quarantine block records its JOB-STORE cwd
#
# The companion keys its job store by git workspace root, resolved per
# invocation from `--cwd` when present and from its own process cwd otherwise.
# A quarantine block therefore has to carry the cwd the job was LAUNCHED with:
# a probe against a guessed root answers `No job found` for a live job, and the
# sweep would then reclaim the dir under a running reviewer. Until this AC the
# resolver passed `$PWD`, which is only correct by accident.
# ---------------------------------------------------------------------------

@test "a codex-plugin quarantine records the job-store cwd beside the root" {
  source "$LIB"
  codex_stub_env
  local d root cwd
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  cwd="$TEST_DIR/workspace-a"
  make_companion_root "$root"
  mkdir -p "$cwd"

  run review_round_quarantine "$d" task-abc codex-cancel-unconfirmed codex-plugin "$root" "$cwd"
  [ "$status" -eq 0 ]
  [ "$(q_field "$d" cwd)" = "$(cd "$cwd" && pwd -P)" ] || {
    echo "expected the launch cwd recorded; got: '$(q_field "$d" cwd)'" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  # The root is still recorded: the two answer different questions — which
  # companion to ask, and which job store it should look in.
  [ "$(q_field "$d" root)" = "$(cd "$root" && pwd -P)" ]
}

@test "a codex-plugin quarantine call with five arguments is refused by name" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  # Without this refusal the production writer could emit cwd-less blocks that
  # the resolver then retains FOREVER — and because retention is the safe
  # direction, nothing would ever report it. With it, only genuinely
  # pre-existing records can be legacy.
  run review_round_quarantine "$d" task-abc codex-cancel-unconfirmed codex-plugin "$root"
  assert_named_failure 'cwd'
  [ ! -f "$d/quarantine" ] || {
    echo "a refused write must publish nothing; found:" >&2
    cat "$d/quarantine" >&2
    return 1
  }
}

@test "a relative cwd is recorded CANONICALIZED, exactly as the root is" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"
  mkdir -p "$REPO/nested/work"

  # A relative cwd recorded verbatim would be re-resolved against whatever
  # directory the later sweep happens to run in — a different job store, and by
  # this AC's own rule a `No job found` for a live job.
  cd "$REPO/nested"
  review_round_quarantine "$d" task-rel codex-cancel-unconfirmed codex-plugin "$root" work
  cd "$REPO"

  [ "$(q_field "$d" cwd)" = "$(cd "$REPO/nested/work" && pwd -P)" ] || {
    echo "expected a canonical absolute cwd; got: '$(q_field "$d" cwd)'" >&2
    return 1
  }
  case "$(q_field "$d" cwd)" in
    /*) : ;;
    *) echo "recorded cwd is not absolute: '$(q_field "$d" cwd)'" >&2; return 1 ;;
  esac
}

@test "a subagent quarantine still takes no cwd and no root" {
  source "$LIB"
  codex_stub_env
  local d
  d="$(review_round_dir_create spec 0055 600)"

  # No shell-reachable API can ask whether a subagent is alive, so there is no
  # job store to key and nothing for a cwd to mean.
  run review_round_quarantine "$d" agent-7 subagent-stop-failed subagent
  [ "$status" -eq 0 ]
  [ -z "$(q_field "$d" cwd)" ] || {
    echo "a subagent quarantine must record no cwd; got: $(q_field "$d" cwd)" >&2
    return 1
  }
  [ -z "$(q_field "$d" root)" ]

  # The halves above assert only that a field is ABSENT, and today no block has
  # a cwd at all, so on their own they cannot fail — the shape this repo has
  # recorded as an inert assertion. What makes this row bite is the converse:
  # a subagent call that is GIVEN a cwd must be REFUSED, not silently stripped.
  # Ignoring a positional the caller meant is the same "accepted and dropped"
  # class AC3b removes elsewhere in this spec.
  local d2
  d2="$(review_round_dir_create spec 0055 600)"
  run review_round_quarantine "$d2" agent-7 subagent-stop-failed subagent "" "$TEST_DIR"
  assert_named_failure 'subagent'
  [ ! -f "$d2/quarantine" ]
}

@test "quarantine recovery probes the recorded cwd when invoked from an unrelated directory" {
  source "$LIB"
  codex_stub_env
  local d root cwd elsewhere
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  cwd="$TEST_DIR/workspace-a"
  elsewhere="$TEST_DIR/unrelated"
  make_companion_root "$root"
  mkdir -p "$cwd" "$elsewhere"

  review_round_quarantine "$d" task-cwd codex-cancel-unconfirmed codex-plugin "$root" "$cwd"

  # Resolve from a directory that is NOT the recorded cwd. An implementation
  # that passes its own `$PWD` would send the probe to a different job store
  # and read `No job found` for a job that is merely elsewhere — which this
  # helper cannot tell from "not terminal yet".
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  cd "$elsewhere"
  run review_round_quarantine_resolve "$d"
  cd "$REPO"
  [ "$status" -eq 0 ]

  grep -qF -- "--cwd $(cd "$cwd" && pwd -P)" "$ARGV_LOG" || {
    echo "the probe did not carry the RECORDED cwd:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  }
  if grep -qF -- "--cwd $(cd "$elsewhere" && pwd -P)" "$ARGV_LOG"; then
    echo "the probe carried the resolver's own cwd instead of the recorded one:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}

@test "a legacy block with no cwd line is retained with a named diagnostic" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  # Hand-written, NOT produced by the writer: the five-argument refusal above
  # makes a cwd-less codex-plugin block unproducible, so only a genuinely
  # pre-existing record can have this shape.
  {
    printf 'id task-legacy\n'
    printf 'outcome codex-cancel-unconfirmed\n'
    printf 'mode codex-plugin\n'
    printf 'at 2026-01-01T00:00:00Z\n'
    printf 'root %s\n' "$(cd "$root" && pwd -P)"
  } > "$d/quarantine"

  # Retained with a NAMED diagnostic, never probed against a guessed cwd: a
  # wrong guess deletes a live reviewer's output path, which fails silently and
  # then reports subagent-no-output as the reviewer's fault.
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  run review_round_quarantine_resolve "$d"
  printf '%s\n' "$output" | grep -qF 'quarantine-missing-cwd' || {
    echo "expected a named missing-cwd diagnostic; got: $output" >&2
    return 1
  }
  [ -f "$d/quarantine" ] || {
    echo "a legacy block must be RETAINED, not dropped" >&2
    return 1
  }
  if grep -qF -- 'status task-legacy' "$ARGV_LOG"; then
    echo "a cwd-less block must not be probed at all:" >&2
    cat "$ARGV_LOG" >&2
    return 1
  fi
}


# ---------------------------------------------------------------------------
# Spec 0055 AC3a — the carry-over is guarded EXPLICITLY, not by an ambient
# shell option
#
# The writer assembles into a same-dir temp and publishes with `mv -f`. The
# `{ … } > "$tmp"` group's exit status is only its LAST command's, so a failed
# carry-over `cat` reaches the rename, publishes a record that has lost every
# previously-appended block, and returns 0. That is the round-8 defect the
# append behaviour exists to prevent (`review-round.lib.sh` round-8 comment).
#
# Today it does not happen — but only because `review.lib.sh:29` sets
# `set -euo pipefail`, and errexit aborts the function before the rename. That
# protection is INCIDENTAL: nothing states it, nothing tests it, it is an
# ambient option any caller can turn off, and `run` in bats disables errexit
# outright. The premise row below proves the hazard is one `set +e` away, which
# is the whole argument for checking the carry-over's own status instead.
# ---------------------------------------------------------------------------

# mutant_round_lib <sed-expr> [<target>] — a COPY of commands/spec/ with one
# file mutated (default review-round.lib.sh). Echoes the directory; returns 1
# when the mutation changed nothing, which would otherwise make every negative
# here pass against an unmodified lib.
mutant_round_lib() {
  local src="$PLUGIN_DIR/commands/spec" dir="$TEST_DIR/mutant/spec"
  local target="${2:-review-round.lib.sh}"
  rm -rf "$TEST_DIR/mutant"
  mkdir -p "$dir"
  cp "$src"/*.sh "$dir/"
  sed "$1" "$src/$target" > "$dir/$target"
  if cmp -s "$src/$target" "$dir/$target"; then
    return 1
  fi
  printf '%s\n' "$dir"
}

# write_two_blocks <lib-dir> <round-dir> <root> — first block with the real
# writer's contract, second through whatever lib-dir provides. Echoes the
# second call's exit status.
write_two_blocks() {
  local libdir="$1" d="$2" root="$3" rc=0
  bash -c ". '$libdir/review.lib.sh' && review_round_quarantine '$d' job-keep codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || { echo "setup write failed ($rc)" >&2; return 2; }
  rc=0
  bash -c ". '$libdir/review.lib.sh' && review_round_quarantine '$d' job-second codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1 || rc=$?
  printf '%s\n' "$rc"
}

@test "with errexit off, the carry-over status check alone refuses a failed copy" {
  # Each guard must be independently sufficient, and both are exercised with
  # errexit OFF: the point of checking the copy explicitly is that correctness
  # stops depending on an ambient shell option any caller can disable (bats'
  # own `run` does). Measured before this AC landed, with `set -e` removed and
  # nothing else changed, the pre-fix writer returned 0, kept one block, and
  # dropped the earlier reviewer's handle.
  #
  # Here the BLOCK-COUNT check is neutralized, so the carry-over status check
  # is the only thing left standing.
  source "$LIB"
  codex_stub_env
  local d root dir before rc=0
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  dir="$(mutant_round_lib 's|-ne $((prior + 1))|-lt 0|; s|cat -- "$dir/quarantine" \&\& printf|cat -- "$dir/quarantine.absent" \&\& printf|')" || {
    echo "the mutation changed nothing — the count check or the carry-over copy has moved" >&2
    return 1
  }
  sed 's|^set -euo pipefail|set -uo pipefail|' "$PLUGIN_DIR/commands/spec/review.lib.sh" > "$dir/review.lib.sh"

  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-keep codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1
  before="$TEST_DIR/before-a"
  cp "$d/quarantine" "$before"

  rc=0
  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-second codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || {
    echo "with the count check gone, the carry-over status check must still refuse" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  cmp -s "$before" "$d/quarantine" || {
    echo "the prior record was not preserved:" >&2
    diff "$before" "$d/quarantine" >&2 || true
    return 1
  }
}

@test "with errexit off, the block-count check alone refuses a lost carry-over" {
  # The converse: the carry-over's status check is neutralized (the `!` is
  # dropped, so a failed copy is not detected there), leaving the arithmetic as
  # the only guard. It is the check that catches a lost carry-over which no
  # per-field check can — a record missing every prior block still has a
  # perfectly well-formed new one.
  source "$LIB"
  codex_stub_env
  local d root dir before rc=0
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  dir="$(mutant_round_lib 's|if ! { cat -- "$dir/quarantine"|if { cat -- "$dir/quarantine.absent"|')" || {
    echo "the mutation changed nothing — the carry-over guard has moved" >&2
    return 1
  }
  sed 's|^set -euo pipefail|set -uo pipefail|' "$PLUGIN_DIR/commands/spec/review.lib.sh" > "$dir/review.lib.sh"

  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-keep codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1
  before="$TEST_DIR/before-b"
  cp "$d/quarantine" "$before"

  rc=0
  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-second codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || {
    echo "with the carry-over guard gone, the block-count check must still refuse" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  cmp -s "$before" "$d/quarantine" || {
    echo "the prior record was not preserved:" >&2
    diff "$before" "$d/quarantine" >&2 || true
    return 1
  }
}

@test "a failed carry-over read preserves the prior record even with errexit off" {
  # The requirement: correctness must not depend on an ambient shell option.
  # Same mutant and same `set +e` as the premise row — the ONLY difference is
  # that the writer is expected to check the carry-over's own status.
  source "$LIB"
  codex_stub_env
  local d root dir before rc
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  dir="$(mutant_round_lib 's|cat -- "$dir/quarantine"|cat -- "$dir/quarantine.absent"|')" || return 1
  sed 's|^set -euo pipefail|set -uo pipefail|' "$PLUGIN_DIR/commands/spec/review.lib.sh" > "$dir/review.lib.sh"

  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-keep codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1
  before="$TEST_DIR/before"
  cp "$d/quarantine" "$before"

  rc=0
  bash -c ". '$dir/review.lib.sh' && review_round_quarantine '$d' job-second codex-cancel-unconfirmed codex-plugin '$root' '$REPO'" >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || {
    echo "a failed carry-over read must report failure on its own, not rely on errexit" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  cmp -s "$before" "$d/quarantine" || {
    echo "the prior record was not left byte-identical:" >&2
    diff "$before" "$d/quarantine" >&2 || true
    return 1
  }
}

@test "a failed write leaves no orphan temp in the round dir" {
  # A stale `.quarantine.tmp.<pid>` is litter an operator reading the dir has
  # to interpret, and it is exactly the shape the writer's own comment warns
  # about being mistaken for a half-written record. Reproduced today in BOTH
  # bash and zsh: errexit aborts the function between the group and the
  # rename, so the temp is created and then abandoned.
  source "$LIB"
  codex_stub_env
  local d root dir
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  dir="$(mutant_round_lib 's|cat -- "$dir/quarantine"|cat -- "$dir/quarantine.absent"|')" || return 1
  write_two_blocks "$dir" "$d" "$root" >/dev/null || return 1

  if ls "$d"/.quarantine.tmp.* >/dev/null 2>&1; then
    echo "an orphaned temp survived a failed write:" >&2
    ls -a "$d" >&2
    return 1
  fi
}

@test "the published record's block count is the prior count plus one" {
  source "$LIB"
  codex_stub_env
  local d root
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"

  review_round_quarantine "$d" job-one codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  [ "$(review_round_quarantine_count "$d")" -eq 1 ]
  review_round_quarantine "$d" job-two codex-cancel-unconfirmed codex-plugin "$root" "$REPO"
  [ "$(review_round_quarantine_count "$d")" -eq 2 ] || {
    echo "expected the second block to APPEND; count is $(review_round_quarantine_count "$d")" >&2
    cat "$d/quarantine" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055 AC3a — the diagnostic reaches the operator through the SWEEP
#
# The sweep calls `review_round_quarantine_resolve "$entry" >/dev/null 2>&1`,
# discarding BOTH streams, and then prints a generic retention line built from
# `_review_quarantine_field`, which stops at the FIRST match. So a direct
# resolver test can pass while an operator running the sweep cannot tell why a
# block survived or how to release it safely — which is exactly how spec 0054's
# round 9 defect hid, its `|| true` swallowing a refusal.
# ---------------------------------------------------------------------------

# mixed_quarantine <round-dir> <root> — a legacy codex block with NO cwd
# followed by a new-format block carrying one. Hand-written, because the
# writer now refuses to produce the legacy shape.
mixed_quarantine() {
  local d="$1" root="$2"
  {
    printf 'id task-legacy\n'
    printf 'outcome codex-cancel-unconfirmed\n'
    printf 'mode codex-plugin\n'
    printf 'at 2026-01-01T00:00:00Z\n'
    printf 'root %s\n' "$root"
    printf '\n'
    printf 'id task-modern\n'
    printf 'outcome codex-cancel-unconfirmed\n'
    printf 'mode codex-plugin\n'
    printf 'at 2026-01-01T00:00:00Z\n'
    printf 'root %s\n' "$root"
    printf 'cwd %s\n' "$REPO"
  } > "$d/quarantine"
}

@test "the sweep over a mixed quarantine file names the missing-cwd block and clears only the new-format one" {
  source "$LIB"
  codex_stub_env
  local d root out
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"
  mixed_quarantine "$d" "$(cd "$root" && pwd -P)"
  printf 'expires_at 1\n' > "$d/lease"

  # The modern block's job is terminal, so it is resolvable; the legacy block
  # cannot be probed at all and must be retained.
  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  out="$TEST_DIR/sweep.out"
  review_round_sweep > "$out" 2>/dev/null || true

  # (a) The diagnostic is on STDOUT, naming the block. Asserted on an extracted
  # line rather than on all of $output: the resolver writes via review_error to
  # stderr, the sweep's retention lines go to stdout, and bats merges the two —
  # so an $output assertion would be satisfied by the wrong stream.
  grep -qE "quarantine-missing-cwd .*task-legacy|task-legacy.*quarantine-missing-cwd" "$out" || {
    echo "the sweep did not surface the missing-cwd diagnostic on stdout:" >&2
    cat "$out" >&2
    return 1
  }
  # ...and it names the dir it is talking about, since a sweep reports many.
  grep -qF -- "$d" "$out" || {
    echo "the diagnostic does not name the round dir:" >&2
    cat "$out" >&2
    return 1
  }

  # (b) + (c) the legacy block is retained, the modern one cleared.
  [ -d "$d" ] || { echo "the sweep deleted a dir holding an unresolvable block" >&2; return 1; }
  [ -f "$d/quarantine" ] || { echo "the legacy block was not retained" >&2; return 1; }
  grep -q '^id task-legacy' "$d/quarantine" || {
    echo "the legacy block is gone:" >&2
    cat "$d/quarantine" >&2
    return 1
  }
  if grep -q '^id task-modern' "$d/quarantine"; then
    echo "the resolvable block should have been cleared:" >&2
    cat "$d/quarantine" >&2
    return 1
  fi
  [ "$(review_round_quarantine_count "$d")" -eq 1 ]
}

@test "the sweep's missing-cwd report fails when the resolver output is suppressed" {
  source "$LIB"
  codex_stub_env
  local d root dir out
  d="$(review_round_dir_create spec 0055 600)"
  root="$TEST_DIR/root-a"
  make_companion_root "$root"
  mixed_quarantine "$d" "$(cd "$root" && pwd -P)"
  printf 'expires_at 1\n' > "$d/lease"

  # Restore the pre-AC3a suppression. Without this bite row the assertion above
  # could be satisfied by the generic retention line, which names only the
  # FIRST block because `_review_quarantine_field` stops at the first match.
  dir="$(mutant_round_lib 's|review_round_quarantine_resolve "$entry" 2>&1|review_round_quarantine_resolve "$entry" 2>/dev/null|')" || {
    echo "the suppression mutation changed nothing — the sweep no longer captures the resolver" >&2
    return 1
  }

  export STUB_CODEX_STATUS_SEQUENCE='cancelled'
  out="$TEST_DIR/sweep-muted.out"
  bash -c ". '$dir/review.lib.sh' && cd '$REPO' && review_round_sweep" > "$out" 2>/dev/null || true

  if grep -q 'quarantine-missing-cwd' "$out"; then
    echo "the diagnostic survived the suppression, so the row does not prove the capture:" >&2
    cat "$out" >&2
    return 1
  fi
}
