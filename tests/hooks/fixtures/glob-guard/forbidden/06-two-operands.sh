#!/usr/bin/env bash
# FORBIDDEN — variant 6: TWO glob operands in ONE `for`. This is
# `orch_find_member_spec`'s shape, and it is the variant that makes a
# per-operand fix necessary: EITHER operand being unmatched is fatal under
# zsh, so a fix that only considers the first leaves the site broken.
fx_two_operands() {
  local root="$1" d
  for d in "$root"/specs/*/ "$root"/specs/.archive/*/; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
