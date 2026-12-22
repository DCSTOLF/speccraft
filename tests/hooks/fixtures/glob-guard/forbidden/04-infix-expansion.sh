#!/usr/bin/env bash
# FORBIDDEN — variant 4: an INFIX expansion inside the pattern, `"$id"-*/`.
# This is `sync_resolve_design_dir`'s shape. The `*` sits between two quoted
# expansions, so a recognizer that only looks at the end of the operand misses
# it.
fx_infix_expansion() {
  local root="$1" id="$2" m
  for m in "$root"/design/"$id"-*/; do
    [ -d "$m" ] || continue
    printf '%s\n' "$m"
  done
}
