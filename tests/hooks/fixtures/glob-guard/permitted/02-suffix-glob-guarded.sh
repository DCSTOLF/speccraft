#!/usr/bin/env bash
# PERMITTED — variant 2 with the sanctioned guard.
fx_suffix_glob() {
  local dir="$1" d
  [ -n "${ZSH_VERSION:-}" ] && setopt local_options null_glob
  for d in "$dir"/*.md; do
    [ -e "$d" ] || continue
    printf '%s\n' "$d"
  done
}
