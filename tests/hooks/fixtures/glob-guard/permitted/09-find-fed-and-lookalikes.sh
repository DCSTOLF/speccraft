#!/usr/bin/env bash
# PERMITTED — the two shapes that are NOT globs, plus the `find`-fed here-doc
# conversion AC3 rejected for the live sites but which remains legal shell.
#
# The look-alikes matter because `"${seen[@]}"` and `"${cand[@]}"` both contain
# a `[`, and `commands/arch/orchestrate.lib.sh` and
# `commands/spec/consolidate.lib.sh` carry four such loops between them. A
# recognizer that scans for a bracket before stripping `${…}` expansions flags
# all four, and then the live-surface row reds for a reason that has nothing to
# do with globbing.
fx_lookalikes() {
  local -a seen=("$@")
  local s t
  for s in "${seen[@]}"; do
    printf 'array element: %s\n' "$s"
  done
  for t in sed stat date readlink base64; do
    printf 'literal word: %s\n' "$t"
  done
}

fx_find_fed() {
  local root="$1" line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    printf 'found: %s\n' "$line"
  done <<EOF
$(find "$root" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
EOF
}
