#!/usr/bin/env bash
# FORBIDDEN — variant 2: a SUFFIX glob, `/*.md`. This is
# `consolidate_existing_domains`'s shape, and `review_hash_compare_outputs`
# carries the same form with `.out`.
fx_suffix_glob() {
  local dir="$1" d
  for d in "$dir"/*.md; do
    [ -e "$d" ] || continue
    printf '%s\n' "$d"
  done
}
