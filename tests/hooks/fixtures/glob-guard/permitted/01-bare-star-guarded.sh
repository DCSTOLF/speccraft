#!/usr/bin/env bash
# PERMITTED — variant 1 with the sanctioned guard, in the `&&` form AC3 spells
# out literally.
fx_bare_star() {
  local root="$1" child
  [ -n "${ZSH_VERSION:-}" ] && setopt local_options null_glob
  for child in "$root"/*; do
    [ -e "$child" ] || continue
    printf '%s\n' "$child"
  done
}
