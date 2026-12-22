#!/usr/bin/env bash
# PERMITTED — variant 6, guarded in the `if` form. ONE guard covers BOTH
# operands: `null_glob` is a property of the expansion, not of a pattern, so
# per-operand work is needed for the READABILITY check and not for this.
fx_two_operands() {
  local root="$1" d
  if [ -n "${ZSH_VERSION:-}" ]; then setopt local_options null_glob; fi
  for d in "$root"/specs/*/ "$root"/specs/.archive/*/; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
  done
}
