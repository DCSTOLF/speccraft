#!/usr/bin/env bash
# PERMITTED — prose describing the hazard, with no code shape at all.
#
# Under zsh the default `nomatch` option makes an unmatched glob a fatal
# expansion error rather than a literal word, so a loop over the children of an
# empty directory aborts the interpreter outright. The existence guard on the
# first line of such a loop body is therefore the marker of the bug and not a
# fix for it, and `|| true` at the call site does not rescue it either: the
# error is not a status for `||` to read.
#
# A guard keyed on the words "glob", "for" or "unmatched" rather than on the
# syntax flags this file, which is how a reviewer discovers it is reading
# prose and not code.
fx_prose() {
  printf 'nothing to iterate\n'
}
