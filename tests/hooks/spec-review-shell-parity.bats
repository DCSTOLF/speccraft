#!/usr/bin/env bats
# Spec 0054 AC27 — the review libs must BEHAVE the same in bash and in zsh.
#
# This file exists because of a whole class of defects that shipped past both a
# full bats suite and two cross-model review rounds.
#
# `tests/hooks/lib-zsh-safety.bats` already proves every lib SOURCES cleanly
# under zsh. That is necessary and not sufficient: sourcing only runs the
# top-level assignments and function definitions. The function BODIES were
# never executed under zsh by anything, and the bodies are where the two
# shells disagree.
#
# The disagreement that bit, in one line:
#
#     zsh does not word-split an unquoted parameter expansion.
#
# So `for m in $REVIEW_VALID_MODES` iterates ONCE under zsh with the whole
# string "cli acp codex-plugin subagent" as a single element, and the mode
# check rejects every mode it is supposed to accept — while printing a
# diagnostic that lists the mode as valid. And `$digest "$p"`, where `$digest`
# holds "shasum -a 256", tries to execute a command whose name contains two
# spaces.
#
# These are not edge cases. The `.md` command bodies `source` these libs into
# whatever shell the agent's Bash tool runs, which on macOS is zsh. Every
# affected function is on the main path of a review round.
#
# zsh is REQUIRED here, never silent-skipped — the same rule spec 0029 and
# spec 0030 set for their zsh legs, and ci.yml installs it. A silent skip would
# turn this whole file into the coverage it is meant to replace.

setup() {
  PLUGIN_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  LIB="$PLUGIN_DIR/commands/spec/review.lib.sh"
  export PATH="$PLUGIN_DIR/bin:$PATH"
  TEST_DIR="$(mktemp -d)"
  REPO="$TEST_DIR/repo"
  mkdir -p "$REPO/.speccraft"
  cd "$REPO"
  git init -q .
  git config user.email t@example.com
  git config user.name  Test
  printf 'guardrails\n'  > .speccraft/guardrails.md
  printf 'index\n'       > .speccraft/index.md
  printf '# arch\n'      > .speccraft/architecture.md
  printf '# conventions\n' > .speccraft/conventions.md
  git add -A
  git commit -q -m init
}

teardown() {
  cd /
  rm -rf "$TEST_DIR"
}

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

NEWLIB() { printf '%s\n' "$PLUGIN_DIR/commands/spec/new.lib.sh"; }

# ---------------------------------------------------------------------------
# The parity harness must itself be able to fail. A harness that cannot
# distinguish the shells would pass this whole file vacuously, which is exactly
# the failure mode the file was written to end.
# ---------------------------------------------------------------------------

@test "the parity harness detects a genuine bash/zsh difference" {
  require_zsh
  # ZSH_VERSION is set in zsh and unset in bash, so this script MUST differ.
  run parity 'a deliberately shell-dependent probe' 'echo "${ZSH_VERSION:-no-zsh}"'
  [ "$status" -ne 0 ] || {
    echo "the harness reported parity on a script that cannot be equal" >&2
    return 1
  }
}

@test "the parity harness agrees on a shell-independent probe" {
  parity 'a shell-independent probe' 'echo stable'
}

# ---------------------------------------------------------------------------
# The word-splitting class, function by function.
# ---------------------------------------------------------------------------

@test "review_digest agrees across shells" {
  # `$digest "$p"` with $digest = "shasum -a 256". Under zsh this executes a
  # command literally named 'shasum -a 256'. Every reference digest, every
  # payload digest and the whole tree snapshot run through here.
  parity 'review_digest' 'review_digest .speccraft/index.md || echo "FAILED rc=$?"'
}

@test "review_context_tier agrees across shells for every table entry" {
  # `for entry in $REVIEW_INLINE_SET` / `$REVIEW_REFERENCE_SET`. Under zsh no
  # path is in any tier, so the composer refuses every file it is given.
  parity 'review_context_tier over the whole table' '
for p in .speccraft/guardrails.md .speccraft/index.md .speccraft/architecture.md .speccraft/conventions.md; do
  printf "%s=%s\n" "$p" "$(review_context_tier "$p" 2>&1 | head -1)"
done'
}

@test "review_agent_mode accepts every valid mode in both shells" {
  # `for m in $REVIEW_VALID_MODES`. The diagnostic lists the mode as valid
  # while rejecting it, which is the worst kind of error message.
  cat > .speccraft/agents.toml <<'EOF'
[[agents]]
name = "a_cli"
mode = "cli"
cmd = ["cat"]
input = "stdin"

[[agents]]
name = "a_acp"
mode = "acp"
acp_agent = "codex"

[[agents]]
name = "a_plugin"
mode = "codex-plugin"
model = "gpt-5-codex"

[[agents]]
name = "a_sub"
mode = "subagent"
model = "opus"
EOF
  parity 'review_agent_mode over all four modes' '
for a in a_cli a_acp a_plugin a_sub; do
  printf "%s=%s\n" "$a" "$(review_agent_mode .speccraft/agents.toml "$a" 2>&1 | head -1)"
done'
}

@test "_review_outcome_kind agrees across shells for every outcome token" {
  # `for entry in $REVIEW_VERDICTS` / `$REVIEW_NON_VERDICTS`. This decides
  # whether a round is complete and whether quorum was met, so a zsh
  # misclassification silently changes a round's verdict.
  parity '_review_outcome_kind over verdicts and non-verdicts' '
for o in approve approve-with-comments changes-requested reject refused timeout failed attestation-failed nonsense; do
  printf "%s=%s\n" "$o" "$(_review_outcome_kind "$o" 2>&1 | head -1)"
done'
}

@test "_review_tree_is_volatile agrees across shells" {
  # `for v in $REVIEW_TREE_VOLATILE`. Under zsh nothing is volatile, so every
  # round reports the orchestrator's own bookkeeping writes as a reviewer
  # writing out of bounds.
  parity '_review_tree_is_volatile over the closed set' '
for p in .speccraft/state.json .claude/settings.local.json .speccraft/.review-rounds/x tests/e2e/.logs/a README.md; do
  if _review_tree_is_volatile "$p"; then printf "%s=volatile\n" "$p"; else printf "%s=counted\n" "$p"; fi
done'
}

@test "review_tree_snapshot agrees across shells" {
  parity 'review_tree_snapshot' 'review_tree_snapshot . 2>&1 | head -5'
}

@test "the composer agrees across shells" {
  # The end-to-end consequence: if tiering disagrees, no payload composes at
  # all under zsh, and the round dies before any reviewer is reached.
  printf '# spec\n' > "$TEST_DIR/spec.md"
  parity 'review_compose_payload byte count' '
out="$(review_compose_payload '"$PLUGIN_DIR"'/templates/prompts/review.md '"$TEST_DIR"'/spec.md \
  --inline .speccraft/guardrails.md .speccraft/index.md \
  --reference .speccraft/architecture.md .speccraft/conventions.md \
  --digest-out '"$TEST_DIR"'/d.txt 2>&1)" || echo "COMPOSE FAILED"
printf "%s\n" "${#out}"'
}

# ---------------------------------------------------------------------------
# Round-directory identity. Not a word-splitting bug, but the same root cause:
# a bash assumption that zsh does not share.
# ---------------------------------------------------------------------------

@test "two rounds created from one shell get distinct directories, in both shells" {
  require_zsh
  # zsh gives a command-substitution subshell the SAME $RANDOM as its parent
  # unless the parent touches RANDOM in between, and every real caller takes
  # the path by `$(review_round_dir_create ...)`. Two rounds then share one
  # directory, and the first round's cleanup deletes the second's payload.
  local sh out a b
  for sh in bash zsh; do
    out="$(in_shell "$sh" '
a="$(review_round_dir_create spec 0054 600)"
b="$(review_round_dir_create spec 0054 600)"
[ "$a" = "$b" ] && echo COLLISION || echo distinct')"
    printf '%s: %s\n' "$sh" "$out" >&2
    [ "$out" = "distinct" ] || {
      echo "two rounds share one directory under $sh: $out" >&2
      return 1
    }
  done
}

# ---------------------------------------------------------------------------
# Dispatch must reach the command for a real, array-form registry.
# ---------------------------------------------------------------------------

@test "review_dispatch_agent reaches an array-form cli command in both shells" {
  require_zsh
  # Every real registry writes `cmd = ["codex", "exec", ...]`; this repo's own
  # does. review_dispatch_agent read it with review_agent_field, which returns
  # the RAW TOML text, so the shell tried to execute the word `["codex",`.
  cat > .speccraft/agents.toml <<'EOF'
[[agents]]
name = "arr"
mode = "cli"
cmd = ["cat"]
input = "stdin"
EOF
  printf 'PAYLOAD-MARKER\n' > art.txt
  local sh out
  for sh in bash zsh; do
    out="$(in_shell "$sh" 'review_dispatch_agent .speccraft/agents.toml arr art.txt || echo "DISPATCH FAILED rc=$?"')"
    printf '%s: %s\n' "$sh" "$out" >&2
    printf '%s\n' "$out" | grep -qF 'PAYLOAD-MARKER' || {
      echo "array-form cmd did not reach the command under $sh: $out" >&2
      return 1
    }
  done
}

@test "review_dispatch_agent passes a multi-word array cmd as separate arguments" {
  require_zsh
  # A multi-element array must arrive as separate argv entries. A fix that
  # merely re-joined the array into one command string would pass the
  # single-word row above and still break every real registry, all of which are
  # multi-word: `["codex", "exec", "--sandbox", "workspace-write"]`.
  cat > .speccraft/agents.toml <<'EOF'
[[agents]]
name = "multi"
mode = "cli"
cmd = ["tr", "a-z", "A-Z"]
input = "stdin"
EOF
  printf 'row\n' > art.txt
  local sh out
  for sh in bash zsh; do
    out="$(in_shell "$sh" 'review_dispatch_agent .speccraft/agents.toml multi art.txt || echo "DISPATCH FAILED rc=$?"')"
    printf '%s: %s\n' "$sh" "$out" >&2
    printf '%s\n' "$out" | grep -qF 'ROW' || {
      echo "a multi-word array cmd was not passed as separate arguments under $sh: $out" >&2
      return 1
    }
  done
}

@test "an argv element containing a space is a named refusal, not silently split" {
  require_zsh
  # The stated limitation of the frozen `review_dispatch_payload <cmd> <mode>
  # <artifact>` signature: a space-joined string cannot carry an argv element
  # that itself contains a space. Refusing by name is the only honest option —
  # splitting it would dispatch a command line nobody wrote and then attribute
  # the resulting failure to the reviewer.
  cat > .speccraft/agents.toml <<'EOF'
[[agents]]
name = "spacey"
mode = "cli"
cmd = ["awk", "{ print }"]
input = "stdin"
EOF
  printf 'row\n' > art.txt
  local sh out
  for sh in bash zsh; do
    # `|| echo`, not `; echo`: review.lib.sh turns on errexit in the shell that
    # sources it, so a bare `;` would abort the probe before it could report.
    out="$(in_shell "$sh" 'review_dispatch_agent .speccraft/agents.toml spacey art.txt || echo "rc=$?"')"
    printf '%s: %s\n' "$sh" "$out" >&2
    printf '%s\n' "$out" | grep -qF 'containing a space' || {
      echo "an embedded-space argv element must be refused BY NAME under $sh: $out" >&2
      return 1
    }
    printf '%s\n' "$out" | grep -qF 'rc=2' || {
      echo "the refusal must be non-zero under $sh: $out" >&2
      return 1
    }
  done
}

@test "review_agent_argv emits one argv word per line, losslessly" {
  cat > .speccraft/agents.toml <<'EOF'
[[agents]]
name = "spacey"
mode = "cli"
cmd = ["awk", "{ print }"]
input = "stdin"
EOF
  source "$LIB"
  run review_agent_argv .speccraft/agents.toml spacey
  [ "$status" -eq 0 ]
  # Two elements, and the second keeps its interior space — which is exactly
  # the information review_agent_cmd's space-joined form destroys, and the
  # reason the refusal above can be made at all.
  [ "$(printf '%s\n' "$output" | grep -c .)" -eq 2 ] || {
    echo "expected 2 argv words; got: $output" >&2
    return 1
  }
  printf '%s\n' "$output" | grep -qxF '{ print }' || {
    echo "the embedded space was not preserved; got: $output" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# AC18b — the subagent preflight. Its membership test over a frontmatter
# `tools:` list is the same shape as the mode and tier tables, and it decides
# whether a reviewer is LAUNCHED, so a zsh answer of "no tool is present"
# refuses every reviewer and a "yes, all of them" launches one that cannot
# write its verdict.
# ---------------------------------------------------------------------------

@test "review_subagent_preflight agrees across shells on all three arms" {
  mkdir -p "$REPO/agents"
  cat > "$REPO/agents/good.md" <<'A'
---
name: good
tools: [Read, Grep, Glob, Bash(shasum:*), Write]
---
body
A
  cat > "$REPO/agents/nowrite.md" <<'A'
---
name: nowrite
tools: [Read, Grep, Glob]
---
body
A
  cat > "$REPO/agents/editor.md" <<'A'
---
name: editor
tools: [Read, Edit, Write]
---
body
A
  parity 'review_subagent_preflight over refuse / pass / warn' '
for t in nowrite good editor speccraft:good missing; do
  printf "%s => %s\n" "$t" "$(review_subagent_preflight "$PWD/agents" "$t" 2>&1 | head -1)"
done'
}

@test "the preflight parity row would notice a shell that refused everything" {
  # Premise. Both shells failing IDENTICALLY is invisible to a parity check, so
  # pin the bash-side ANSWERS too: the row above proves the two agree, and this
  # one proves what they agree ON.
  mkdir -p "$REPO/agents"
  cat > "$REPO/agents/good.md" <<'A'
---
name: good
tools: [Read, Grep, Glob, Bash(shasum:*), Write]
---
body
A
  cat > "$REPO/agents/nowrite.md" <<'A'
---
name: nowrite
tools: [Read, Grep, Glob]
---
body
A
  local sh out
  for sh in bash zsh; do
    command -v "$sh" >/dev/null 2>&1 || { echo "$sh required" >&2; return 1; }
    out="$(in_shell "$sh" 'review_subagent_preflight "$PWD/agents" good')"
    [ "$out" = "ok" ] || {
      echo "$sh refused an agent that declares Write: [$out]" >&2
      return 1
    }
    out="$(in_shell "$sh" 'review_subagent_preflight "$PWD/agents" nowrite')"
    [ "$out" = "failed subagent-launch missing-write-tool" ] || {
      echo "$sh accepted an agent with no Write: [$out]" >&2
      return 1
    }
  done
}

# ---------------------------------------------------------------------------
# A sourced lib must not mutate the caller's shell state.
# ---------------------------------------------------------------------------

@test "review_with_deadline leaves the caller's fd 9 open" {
  # conventions.md: 'A sourced helper must not clobber the caller's EXIT trap',
  # generalized. review_with_deadline dups stdin to fd 9 and then closes fd 9
  # in the CALLER, because the lib is sourced. A caller holding the standard
  # `exec 9>lock; flock 9` advisory lock loses it silently, and two rounds then
  # enter a section that was meant to be exclusive.
  local sh out
  for sh in bash zsh; do
    command -v "$sh" >/dev/null 2>&1 || { echo "$sh required" >&2; return 1; }
    out="$(in_shell "$sh" '
exec 9>'"$TEST_DIR"'/lock
review_with_deadline 5 true >/dev/null 2>&1
if printf "x" >&9 2>/dev/null; then echo "fd9-open"; else echo "fd9-CLOSED"; fi')"
    printf '%s: %s\n' "$sh" "$out" >&2
    [ "$out" = "fd9-open" ] || {
      echo "review_with_deadline closed the caller's fd 9 under $sh" >&2
      return 1
    }
  done
}

# ---------------------------------------------------------------------------
# The static guard. The rows above pin the sites that bit; this one keeps the
# CLASS from coming back in code written after this spec closes.
# ---------------------------------------------------------------------------

@test "no review lib iterates an unquoted scalar with for" {
  # `for x in $LIST` is the shape. It reads as portable and is not: bash splits
  # the expansion, zsh does not. Membership belongs in a padded `case`, which
  # behaves identically in both shells.
  local hits
  hits="$(grep -nE '^[[:space:]]*for[[:space:]]+[A-Za-z_][A-Za-z_0-9]*[[:space:]]+in[[:space:]]+\$[A-Za-z_][A-Za-z_0-9]*[[:space:]]*;?[[:space:]]*(do)?[[:space:]]*$' \
    "$PLUGIN_DIR"/commands/spec/review*.lib.sh 2>/dev/null || true)"
  [ -z "$hits" ] || {
    echo "unquoted scalar iteration (splits in bash, not in zsh):" >&2
    printf '%s\n' "$hits" >&2
    echo "Use a padded case membership test, or emit one item per line." >&2
    return 1
  }
  # Premise check: the pattern must actually match the shape it forbids, or
  # this assertion is the vacuous negative the spec argues against.
  printf 'for m in $LIST; do\n  :\ndone\n' > "$TEST_DIR/canary.lib.sh"
  grep -qE '^[[:space:]]*for[[:space:]]+[A-Za-z_][A-Za-z_0-9]*[[:space:]]+in[[:space:]]+\$[A-Za-z_][A-Za-z_0-9]*[[:space:]]*;?[[:space:]]*(do)?[[:space:]]*$' \
    "$TEST_DIR/canary.lib.sh" || {
    echo "the guard pattern cannot match the shape it forbids" >&2
    return 1
  }
}

@test "no review lib executes an unquoted scalar as a command" {
  # `$cmd < "$art"` and `$digest "$p"`. Same root cause, worse symptom: the
  # whole string becomes one command NAME.
  local hits
  hits="$(grep -nE '^[[:space:]]*(\||&&|\|\||;)?[[:space:]]*\$[A-Za-z_][A-Za-z_0-9]*[[:space:]]+["<-]' \
    "$PLUGIN_DIR"/commands/spec/review*.lib.sh 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"
  [ -z "$hits" ] || {
    echo "unquoted scalar executed as a command (one word under zsh):" >&2
    printf '%s\n' "$hits" >&2
    echo "Resolve to a wrapper function, or expand a real array." >&2
    return 1
  }
  printf '  $cmd < "$art"\n' > "$TEST_DIR/canary2.lib.sh"
  grep -qE '^[[:space:]]*(\||&&|\|\||;)?[[:space:]]*\$[A-Za-z_][A-Za-z_0-9]*[[:space:]]+["<-]' \
    "$TEST_DIR/canary2.lib.sh" || {
    echo "the guard pattern cannot match the shape it forbids" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Spec 0055 AC10 — review_round_sweep must survive an unmatched glob
#
# Found by running the sweep under zsh while implementing AC3a's diagnostic
# capture. In zsh an unmatched glob is a FATAL error, so `for entry in
# "$parent"/*` and `for entry in "$parent"/.building-*` each abort the function
# the moment their pattern matches nothing — an empty rounds parent for the
# first, and NO `.building-` dir for the second, which is the normal case.
#
# The effect under zsh, which is the default shell on macOS: the sweep reports
# published rounds (the first loop's output appears), then dies before the
# builder-reclamation loop and returns non-zero, so abandoned `.building-`
# dirs are never reclaimed and a caller sees a failure.
#
# The repo had already written this rule down for itself — `find`, not a glob,
# in `review_subagent_active_list`, with a comment naming the exact hazard —
# and then the sweep violated it twice. bats runs under bash, so 1112 green
# rows could not see it.
# ---------------------------------------------------------------------------

@test "review_round_sweep survives an EMPTY rounds parent under both shells" {
  require_zsh || return 1
  local script out rc
  script='mkdir -p .speccraft/.review-rounds
review_round_sweep
printf "swept rc=%s\n" "$?"'

  for sh in bash zsh; do
    out="$(in_shell "$sh" "$script")" || true
    printf '%s\n' "$out" | grep -qF 'swept rc=0' || {
      echo "$sh: the sweep did not complete over an empty parent:" >&2
      printf '%s\n' "$out" >&2
      return 1
    }
  done
}

@test "review_round_sweep reaches the builder loop under both shells when no .building- dir exists" {
  require_zsh || return 1
  local script out
  # A published round exists, so the FIRST loop matches; nothing is
  # `.building-*`, so only the second pattern is unmatched. This isolates the
  # builder loop, which is the one that is unmatched in the normal case.
  script='review_round_dir_create spec 0055 600 >/dev/null
review_round_sweep
printf "swept rc=%s\n" "$?"'

  for sh in bash zsh; do
    out="$(in_shell "$sh" "$script")" || true
    printf '%s\n' "$out" | grep -qF 'swept rc=0' || {
      echo "$sh: the sweep aborted before completing:" >&2
      printf '%s\n' "$out" >&2
      return 1
    }
    if printf '%s\n' "$out" | grep -qF 'no matches found'; then
      echo "$sh: an unmatched glob was fatal:" >&2
      printf '%s\n' "$out" >&2
      return 1
    fi
  done
}

@test "review_round_sweep still reclaims an expired .building- dir under both shells" {
  require_zsh || return 1
  local script out
  # The positive control: proving the loop no longer aborts is worthless if the
  # fix reached it by never iterating. `1` is an expiry long past.
  script='p="$(review_round_parent)"
mkdir -p "$p/.building-1-aaaa"
printf "payload\n" > "$p/.building-1-aaaa/payload.md"
review_round_sweep >/dev/null
printf "builder present=%s\n" "$([ -d "$p/.building-1-aaaa" ] && echo yes || echo no)"'

  for sh in bash zsh; do
    out="$(in_shell "$sh" "$script")" || true
    printf '%s\n' "$out" | grep -qF 'builder present=no' || {
      echo "$sh: an expired builder was not reclaimed:" >&2
      printf '%s\n' "$out" >&2
      return 1
    }
  done
}

@test "review_round_sweep leaves an UNexpired .building- dir alone under both shells" {
  require_zsh || return 1
  local script out
  script='p="$(review_round_parent)"
mkdir -p "$p/.building-99999999999-bbbb"
review_round_sweep >/dev/null
printf "builder present=%s\n" "$([ -d "$p/.building-99999999999-bbbb" ] && echo yes || echo no)"'

  for sh in bash zsh; do
    out="$(in_shell "$sh" "$script")" || true
    printf '%s\n' "$out" | grep -qF 'builder present=yes' || {
      echo "$sh: a live builder was reclaimed:" >&2
      printf '%s\n' "$out" >&2
      return 1
    }
  done
}

# ---------------------------------------------------------------------------
# Spec 0055 AC10 — every helper THIS SPEC adds or changes, executed in both
# shells. Not "the ones it adds": `review_round_sweep` is why that distinction
# is normative, and the rows above are the scar.
#
# Each of these was exercised under zsh by hand during implementation and
# agreed. That is explicitly NOT what AC10 asks for, and the scoped review
# round was right to say so: a transcript in `tasks.md` stops being evidence
# the moment anybody edits the function.
# ---------------------------------------------------------------------------

@test "the parity harness detects a difference in an extra lib too" {
  require_zsh
  # TWO things, because either alone leaves the extension able to pass
  # vacuously.
  #
  # (1) the extra arm can FAIL at all.
  run parity_lib "$(NEWLIB)" 'a deliberately shell-dependent probe' 'echo "${ZSH_VERSION:-no-zsh}"'
  [ "$status" -ne 0 ] || {
    echo "parity_lib reported parity on a script that cannot be equal" >&2
    return 1
  }
  # (2) the extra lib is really IN SCOPE. Without this, every row below
  # compares two identical "command not found" messages and passes.
  local out
  out="$(in_shell_with bash "$(NEWLIB)" 'command -v spec_new_next_id >/dev/null && echo in-scope || echo ABSENT')"
  [ "$out" = "in-scope" ] || {
    echo "spec_new_next_id is not in scope with the extra lib loaded: [$out]" >&2
    return 1
  }
  out="$(in_shell_with zsh "$(NEWLIB)" 'command -v spec_new_next_id >/dev/null && echo in-scope || echo ABSENT')"
  [ "$out" = "in-scope" ] || {
    echo "spec_new_next_id is not in scope under zsh: [$out]" >&2
    return 1
  }
}

@test "spec_new_next_id agrees across shells" {
  # The highest-risk shape in this spec for zsh: it iterates a list of ids.
  # `for x in $list` iterates ONCE under zsh, so an archive-blind maximum and
  # a reservation set would both collapse to one element — silently, with a
  # plausible four-digit answer.
  parity_lib "$(NEWLIB)" 'spec_new_next_id over an empty, a live and an archived tree' '
mkdir -p t/specs t/specs/.archive/0009-f t/specs/0002-f
printf -- "---\nid: 0009\nreserves-specs: [\"0010\"]\n---\n" > t/specs/.archive/0009-f/spec.md
printf -- "---\nid: 0002\n---\n" > t/specs/0002-f/spec.md
mkdir -p empty/specs
printf "empty=%s\n"    "$(spec_new_next_id empty)"
printf "mixed=%s\n"    "$(spec_new_next_id t)"
printf "nospecs=%s\n"  "$(spec_new_next_id nosuchtree)"
'
}

@test "spec_ids_for agrees across shells" {
  parity_lib "$(NEWLIB)" 'spec_ids_for across both trees, duplicates included' '
mkdir -p t/specs/0003-a t/specs/.archive/0003-a t/specs/.archive/0009-b
for d in t/specs/0003-a t/specs/.archive/0003-a t/specs/.archive/0009-b; do
  printf -- "---\nid: x\n---\n" > "$d/spec.md"
done
# SORTED for comparison: find order is filesystem order and is not a contract.
printf "ids=%s\n"   "$(spec_ids_for t | sort | tr "\n" " ")"
printf "count=%s\n" "$(spec_ids_for t | grep -c .)"
printf "dupes=%s\n" "$(spec_ids_for t | sort | uniq -d | tr "\n" " ")"
'
}

@test "spec_reserved_ids agrees across shells" {
  parity_lib "$(NEWLIB)" 'spec_reserved_ids, frontmatter versus prose' '
mkdir -p t/specs/.archive/0009-f t/specs/.archive/0007-p
printf -- "---\nid: 0009\nreserves-specs: [\"0010\", \"0011\"]\n---\n" > t/specs/.archive/0009-f/spec.md
{ printf -- "---\nid: 0007\n---\n\n"
  printf "      reserves-specs: [\"0099\"] in prose\n"
  printf "reserves-specs: [\"0098\"]\n"; } > t/specs/.archive/0007-p/spec.md
printf "reserved=%s\n" "$(spec_reserved_ids t | sort | tr "\n" " ")"
'
}

@test "review_reviewers_table_valid agrees across shells" {
  parity 'review_reviewers_table_valid over all four candidate shapes' '
printf "codex approve\nclaude-p approve\n" > o.txt
printf "# R\n\n## Reviewers\n\n| Agent | Mode | Model | Vendor |\n| - | - | - | - |\n| codex | a | b | openai |\n| claude-p | a | b | anthropic |\n" > good.md
printf "# R\n\n## Findings\n\nnone\n" > nosec.md
printf "# R\n\n## Reviewers\n\n| Agent | Mode | Model |\n| - | - | - |\n| codex | a | b |\n" > novend.md
printf "# R\n\n## Reviewers\n\n| Agent | Mode | Model | Vendor |\n| - | - | - | - |\n| codex | a | b | openai |\n" > miss.md
for f in good nosec novend miss; do
  printf "%s=%s\n" "$f" "$(review_reviewers_table_valid "$f.md" o.txt)"
done
'
}

@test "review_record_dispatch_outcome agrees across shells" {
  parity 'review_record_dispatch_outcome on a real token, a quoting verdict and silence' '
printf "failed codex-quarantine-failed job-7\n" > tok.out
printf "The round may print failed codex-quarantine-failed when a write fails.\n" > quote.out
: > empty.out
for f in tok quote empty; do
  : > oc.txt
  rc=0; review_record_dispatch_outcome ag "$f.out" oc.txt || rc=$?
  printf "%s rc=%s recorded=[%s]\n" "$f" "$rc" "$(cat oc.txt | tr "\n" "|")"
done
'
}

@test "review_round_quarantine agrees across shells" {
  parity 'review_round_quarantine: refusals, a write, and idempotence' '
rc=0; out="$(review_round_quarantine "" id1 codex-cancel-unconfirmed codex-plugin 2>&1)" || rc=$?
printf "nodir rc=%s named=%s\n" "$rc" "$(printf "%s" "$out" | grep -c "review_round_quarantine")"
rc=0; out="$(review_round_quarantine . id1 codex-cancel-unconfirmed bogus-mode 2>&1)" || rc=$?
printf "badmode rc=%s\n" "$rc"
d="$(review_round_dir_create spec 0055 600)"
rc=0; review_round_quarantine "$d" job-1 codex-cancel-unconfirmed codex-plugin /r /c >/dev/null 2>&1 || rc=$?
printf "write rc=%s blocks=%s\n" "$rc" "$(grep -c "^id " "$d/quarantine")"
rc=0; review_round_quarantine "$d" job-1 codex-cancel-unconfirmed codex-plugin /r /c >/dev/null 2>&1 || rc=$?
printf "idem rc=%s blocks=%s\n" "$rc" "$(grep -c "^id " "$d/quarantine")"
rc=0; review_round_quarantine "$d" job-2 codex-cancel-unconfirmed codex-plugin /r /c >/dev/null 2>&1 || rc=$?
printf "second rc=%s blocks=%s cwd=%s\n" "$rc" "$(grep -c "^id " "$d/quarantine")" "$(grep -c "^cwd " "$d/quarantine")"
'
}

@test "_review_codex_round_dir_live agrees across shells" {
  parity '_review_codex_round_dir_live over all four refusal clauses' '
rc=0; _review_codex_round_dir_live /nonexistent >/dev/null 2>&1 || rc=$?
printf "missing rc=%s\n" "$rc"
d="$(review_round_dir_create spec 0055 600)"
rc=0; _review_codex_round_dir_live "$d" >/dev/null 2>&1 || rc=$?
printf "live rc=%s\n" "$rc"
ln -s "$d" linkdir
rc=0; _review_codex_round_dir_live linkdir >/dev/null 2>&1 || rc=$?
printf "symlink rc=%s\n" "$rc"
mkdir -p outside
rc=0; _review_codex_round_dir_live outside >/dev/null 2>&1 || rc=$?
printf "notchild rc=%s\n" "$rc"
printf "1\n" > "$d/lease"
rc=0; _review_codex_round_dir_live "$d" >/dev/null 2>&1 || rc=$?
printf "expired rc=%s\n" "$rc"
'
}

@test "review_codex_cancel_unconfirmed agrees across shells" {
  # ⚠ THE FIRST DRAFT OF THIS PROBE FELL INTO THE VERY CLASS THIS FILE EXISTS
  # FOR. It looped `for args in "" "d" "d j" ...` and called
  # `review_codex_cancel_unconfirmed $args` unquoted — and zsh does not
  # word-split an unquoted expansion, so zsh passed ONE argument "d j" where
  # bash passed two. It reported a parity failure in the function when the
  # difference was in the probe. Each arity is now spelled out as a separate
  # call with explicit arguments, so the probe cannot depend on splitting.
  parity 'review_codex_cancel_unconfirmed: arg refusals and the vanished-dir token' '
probe() {
  label="$1"; shift
  rc=0; out="$(review_codex_cancel_unconfirmed "$@" 2>&1)" || rc=$?
  printf "%s rc=%s named=%s\n" "$label" "$rc" \
    "$(printf "%s" "$out" | grep -c "review_codex_cancel_unconfirmed")"
}
probe none
probe dir-only d
probe dir-job d j
probe dir-job-root d j r
rc=0; out="$(review_codex_cancel_unconfirmed /nonexistent job-9 /r /c 2>/dev/null)" || rc=$?
printf "vanished rc=%s token=[%s]\n" "$rc" "$out"
'
}

@test "_review_install_review agrees across shells" {
  # Added after review round 2 named it as an AC10 gap: the installer was
  # shipped without a parity row, and bats runs under bash.
  parity '_review_install_review: publish, overwrite, and leave no temp behind' '
mkdir -p d
printf "prior\n" > d/review.md
printf "new\n"   > cand.md
rc=0; _review_install_review d/review.md cand.md || rc=$?
printf "install rc=%s content=%s temps=%s\n" "$rc" "$(cat d/review.md)" \
  "$(ls -A d | grep -c "^\.review\.")"
printf "second\n" > cand2.md
rc=0; _review_install_review d/review.md cand2.md || rc=$?
printf "overwrite rc=%s content=%s temps=%s\n" "$rc" "$(cat d/review.md)" \
  "$(ls -A d | grep -c "^\.review\.")"
rc=0; _review_install_review "" x >/dev/null 2>&1 || rc=$?
printf "noargs rc=%s\n" "$rc"
rc=0; _review_install_review d/review.md /nonexistent >/dev/null 2>&1 || rc=$?
printf "nosrc rc=%s content=%s temps=%s\n" "$rc" "$(cat d/review.md)" \
  "$(ls -A d | grep -c "^\.review\.")"
'
}

@test "review_finalize_round with a staged candidate agrees across shells" {
  # The changed function itself, on BOTH its new paths — refused and accepted.
  # `speccraft-state` is stubbed, so the probe exercises the lib rather than
  # the binary, and the two shells are compared on the same stub.
  parity 'review_finalize_round: a refused and an accepted staged publish' '
mkdir -p stub spec
cat > stub/speccraft-state <<"EOS"
#!/usr/bin/env bash
case "$1" in
  find-root) printf "%s\n" "$PWD" ;;
  review-snapshot) printf "%s\n" "2222222222222222222222222222222222222222222222222222222222222222" ;;
esac
exit 0
EOS
chmod +x stub/speccraft-state
PATH="$PWD/stub:$PATH"
printf "codex approve\nclaude-p approve\n" > oc.txt
printf "# S\n" > spec/spec.md
printf "prior\n" > spec/review.md
printf "# S\n" > spec/review-snapshot.md
printf "# R\n\n## Findings\n\nnone\n" > bad.md
printf "# R\n\n## Reviewers\n\n| Agent | Mode | Model | Vendor |\n| - | - | - | - |\n| codex | cli | inherit | openai |\n| claude-p | cli | inherit | anthropic |\n" > good.md
rc=0; out="$(review_finalize_round spec 1 oc.txt spec "" "" bad.md 2>/dev/null)" || rc=$?
printf "refused rc=%s synth=[%s] review=%s\n" "$rc" \
  "$(printf "%s\n" "$out" | grep "^synthesis:")" "$(cat spec/review.md)"
printf "%s\n" "$out" | grep -E "^(responses_complete|approval_quorum_met|status):"
rc=0; out="$(review_finalize_round spec 1 oc.txt spec "" "" good.md 2>/dev/null)" || rc=$?
printf "accepted rc=%s synth=[%s] review=%s\n" "$rc" \
  "$(printf "%s\n" "$out" | grep "^synthesis:")" "$(head -1 spec/review.md)"
printf "%s\n" "$out" | grep -E "^status:"
rc=0; review_finalize_round spec 1 oc.txt code "" "" good.md >/dev/null 2>&1 || rc=$?
printf "code-with-candidate rc=%s\n" "$rc"
'
}
