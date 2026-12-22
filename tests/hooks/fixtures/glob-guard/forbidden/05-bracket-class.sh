#!/usr/bin/env bash
# FORBIDDEN — variant 5: a BRACKET CLASS, `[0-9][0-9][0-9][0-9]-*`. This is
# `pm_next_id`'s and `arch_next_id`'s shape. A recognizer keyed on `*` alone
# still catches this one by its trailing `*`, but a recognizer keyed on `/*`
# does not.
fx_bracket_class() {
  local tree="$1" d
  for d in "$tree"/[0-9][0-9][0-9][0-9]-*; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
