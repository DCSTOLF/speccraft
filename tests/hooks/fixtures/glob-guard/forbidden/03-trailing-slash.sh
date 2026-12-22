#!/usr/bin/env bash
# FORBIDDEN — variant 3: a TRAILING-SLASH glob, `/*/`, which restricts the
# match to directories. This is `consolidate_backfill_candidates`'s shape.
fx_trailing_slash() {
  local repo="$1" d
  for d in "$repo"/specs/*/; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
