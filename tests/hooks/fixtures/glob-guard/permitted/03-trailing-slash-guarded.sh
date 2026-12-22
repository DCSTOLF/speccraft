#!/usr/bin/env bash
# PERMITTED — variant 3 with the sanctioned guard.
fx_trailing_slash() {
  local repo="$1" d
  [ -n "${ZSH_VERSION:-}" ] && setopt local_options null_glob
  for d in "$repo"/specs/*/; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
