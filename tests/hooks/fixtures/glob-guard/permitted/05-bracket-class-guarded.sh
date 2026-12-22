#!/usr/bin/env bash
# PERMITTED — variant 5, guarded in the `if` form.
fx_bracket_class() {
  local tree="$1" d
  if [ -n "${ZSH_VERSION:-}" ]; then setopt local_options null_glob; fi
  for d in "$tree"/[0-9][0-9][0-9][0-9]-*; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
