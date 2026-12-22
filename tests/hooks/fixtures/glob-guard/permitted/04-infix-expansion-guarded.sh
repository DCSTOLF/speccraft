#!/usr/bin/env bash
# PERMITTED — variant 4, guarded in the `if` form on one line.
#
# The recognizer accepts BOTH wrappers, and that is deliberate rather than
# lenient: the `&&` one-liner returns NON-ZERO under bash (where the `[ -n ]`
# test fails), so in a lib that runs under `set -e` it is only safe where
# another command follows it. The `if` form is safe anywhere. Pinning the
# recognizer to one spelling would have forced the unsafe one.
fx_infix_expansion() {
  local root="$1" id="$2" m
  if [ -n "${ZSH_VERSION:-}" ]; then setopt local_options null_glob; fi
  for m in "$root"/design/"$id"-*/; do
    [ -d "$m" ] || continue
    printf '%s\n' "$m"
  done
}
