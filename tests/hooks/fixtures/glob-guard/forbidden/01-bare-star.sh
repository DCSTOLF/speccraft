#!/usr/bin/env bash
# FORBIDDEN — variant 1: a BARE `/*` operand. This is `ws_detect_members`'s
# shape. Under zsh an unmatched `"$root"/*` is a fatal expansion error and the
# `[ -e ]` guard below is never reached.
fx_bare_star() {
  local root="$1" child
  for child in "$root"/*; do
    [ -e "$child" ] || continue
    printf '%s\n' "$child"
  done
}
