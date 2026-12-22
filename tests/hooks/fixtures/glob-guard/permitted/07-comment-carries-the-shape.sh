#!/usr/bin/env bash
# PERMITTED — the shape appears ONLY inside comments. This is the live case:
# `review-round.lib.sh` and `review-codex.lib.sh` each carry a comment quoting
# the very form they avoid, and a guard that reads them as code would red the
# tree on its own documentation. That has already happened once in this spec,
# to the lint workflow's own fixture row.
fx_comment_only() {
  local parent="$1"
  # for f in "$parent"/* ; do
  #   for d in "$parent"/*/; do
  # for x in "$parent"/[0-9]*; do
  printf '%s\n' "$parent"
}
