#!/usr/bin/env bash
# commands/spec/new.lib.sh — testable shell helpers backing /speccraft:spec:new
# (spec 0022, AC5/AC8). Sourced by commands/spec/new.md at runtime and by
# tests/hooks/spec-new-from.bats at test time.
#
# All functions are pure (no top-level side effects). Errors / non-fatal notes
# go to stderr; stdout is reserved for structured output. Mirrors the
# commands/{pm,arch}/new.lib.sh colocation pattern.
#
# The --from bridge is PULL-ONLY and ADVISORY (spec §Lifecycle): a missing,
# deleted, or closed referent NEVER blocks spec:new — an unresolvable link
# surfaces a non-fatal note and the command proceeds (AC8). Plain spec:new
# writes NO informed-by key, keeping byte-shape parity with today (AC5).

set -euo pipefail

# spec_referent_artifact <repo-root> <referent>
# Maps a --from referent (product/<id> or design/<id>) to its artifact file.
# Returns non-zero with a stderr note for an unrecognized referent shape.
spec_referent_artifact() {
  local root="$1" ref="$2"
  case "$ref" in
    product/*) printf '%s\n' "$root/$ref/brief.md" ;;
    design/*)  printf '%s\n' "$root/$ref/design.md" ;;
    *)
      echo "spec_referent_artifact: unrecognized referent '$ref' (expected product/<id> or design/<id>)" >&2
      return 1
      ;;
  esac
}

# spec_extract_section <file> <header>
# Echoes the body lines under "## <header>" up to the next "## " header or EOF.
# A missing file or absent section yields empty output (exit 0) — extraction is
# best-effort and never fatal.
spec_extract_section() {
  local file="$1" header="$2"
  [ -f "$file" ] || return 0
  awk -v h="## $header" '
    $0 == h { grab=1; next }
    grab && /^## / { exit }
    grab { print }
  ' "$file"
}

# spec_new_scaffold <spec-file> <id> <title> <created> <repo-root> [referent]
# Writes a draft spec.md mirroring the commands/spec/new.md template.
#   - With a referent: pulls the referent's Why/What into the new spec and
#     writes a NON-EMPTY `informed-by: [<referent>]` frontmatter key. A missing
#     referent is non-fatal — a note goes to stderr, the advisory link is still
#     recorded, and placeholder sections are used (AC8).
#   - Without a referent: NO informed-by key is written (AC5 byte-shape parity).
spec_new_scaffold() {
  local file="$1" id="$2" title="$3" created="$4" root="$5" ref="${6:-}"
  local why="<motivation>" what="<scope description>" informed_line=""

  if [ -n "$ref" ]; then
    informed_line="informed-by: [$ref]"
    local art ex_why ex_what
    if art="$(spec_referent_artifact "$root" "$ref")" && [ -f "$art" ]; then
      ex_why="$(spec_extract_section "$art" Why)"
      ex_what="$(spec_extract_section "$art" What)"
      if [ -n "$(printf '%s' "$ex_why" | tr -d '[:space:]')" ]; then why="$ex_why"; fi
      if [ -n "$(printf '%s' "$ex_what" | tr -d '[:space:]')" ]; then what="$ex_what"; fi
    else
      echo "spec_new_scaffold: --from referent '$ref' not found; recording advisory link and proceeding" >&2
    fi
  fi

  mkdir -p "$(dirname "$file")"
  {
    echo "---"
    echo "id: \"$id\""
    echo "title: \"$title\""
    echo "status: draft"
    echo "created: $created"
    echo "authors: [claude]"
    echo "packages: []"
    echo "related-specs: []"
    [ -n "$informed_line" ] && echo "$informed_line"
    echo "---"
    echo ""
    echo "# Spec $id — $title"
    echo ""
    echo "## Why"
    echo ""
    printf '%s\n' "$why"
    echo ""
    echo "## What"
    echo ""
    printf '%s\n' "$what"
    echo ""
    echo "## Acceptance criteria"
    echo ""
    echo "1. <observable behavior>"
    echo "2. <observable behavior>"
    echo "3. <observable behavior>"
    echo ""
    echo "## Out of scope"
    echo ""
    echo "- <item>"
    echo ""
    echo "## Open questions"
    echo ""
    echo "_none_"
  } > "$file"
}

# --- spec id allocation (spec 0055 AC8 / AC8a) -----------------------------
#
# `new.md` step 4 used to tell the model to run `ls specs/` and take the
# highest prefix + 1. Consolidation moves a closed spec to
# `specs/.archive/<id>-<slug>/`, so that rule sees a handful of live
# directories where dozens of ids exist, and the id it computes COLLIDES with
# an archived spec — silently, permanently, and leaving every cross-reference
# by id ambiguous. It also ignored `reserves-specs`, the frontmatter field
# spec 0005 added so a follow-up id could be held; 0005 reserves `0006` and
# `0006` was never used, so this repo carries a hole a reservation-blind
# allocator would hand straight out.
#
# PORTABILITY, which is a hard constraint here and not a preference: every
# enumeration goes through `find … | while IFS= read -r`. A `for d in
# "$tree"/*/` loop is fatal under zsh when the glob matches nothing (`nomatch`)
# and these libs run under zsh on macOS, and `for x in $list` iterates ONCE
# under zsh rather than word-splitting. Both shapes are banned in this file.

# _spec_frontmatter <file> — the YAML frontmatter block only, exclusive of its
# `---` fences. Empty when the file does not open with a fence.
#
# Scoping matters: this repo contains `reserves-specs` in indented backticked
# prose, inside an HTML comment, and the field is the kind of thing a spec
# body quotes while discussing it. A `^reserves-specs:` grep over a whole file
# would read any of those as a live reservation and hold an id nobody reserved.
_spec_frontmatter() {
  [ -f "${1:-}" ] || return 0
  awk '
    NR == 1 && $0 != "---" { exit }
    NR == 1                { infm = 1; next }
    infm && $0 == "---"    { exit }
    infm                   { print }
  ' "$1"
}

# spec_ids_for <repo-root> — every four-digit spec id under `specs/` and
# `specs/.archive/`, one per line.
#
# NOT DEDUPLICATED, deliberately. A duplicate id is a defect, and a collector
# that collapsed it would make AC8a's standing uniqueness check structurally
# unable to fail — the check would then prove only that the collector works.
spec_ids_for() {
  local root="${1:-}" tree name
  [ -n "$root" ] || {
    printf 'spec_ids_for: repo root required\n' >&2
    return 2
  }
  for tree in "$root/specs" "$root/specs/.archive"; do
    [ -d "$tree" ] || continue
    find "$tree" -mindepth 1 -maxdepth 1 -type d 2>/dev/null \
      | sed 's|.*/||' \
      | while IFS= read -r name; do
          # `.archive` itself and any non-spec directory fall out here.
          case "$name" in
            [0-9][0-9][0-9][0-9]-*) printf '%s\n' "${name%%-*}" ;;
          esac
        done
  done
}

# spec_reserved_ids <repo-root> — every id held by a `reserves-specs:` key in
# a spec's FRONTMATTER, in either tree, one per line.
spec_reserved_ids() {
  local root="${1:-}" tree f
  [ -n "$root" ] || {
    printf 'spec_reserved_ids: repo root required\n' >&2
    return 2
  }
  for tree in "$root/specs" "$root/specs/.archive"; do
    [ -d "$tree" ] || continue
    find "$tree" -mindepth 2 -maxdepth 2 -name spec.md -type f 2>/dev/null \
      | while IFS= read -r f; do
          _spec_frontmatter "$f" \
            | grep '^reserves-specs:' 2>/dev/null \
            | grep -oE '[0-9]{4}' 2>/dev/null || true
        done
  done
}

# spec_new_next_id <repo-root> — the lowest four-digit id strictly above every
# existing id and not reserved. `0001` for a tree with no specs.
#
# Strictly ABOVE the maximum rather than filling gaps: an id that was used and
# consolidated away, or deliberately skipped, must never be reissued — a
# re-used id makes two different specs answer to one name in every changelog,
# review and cross-reference that already shipped.
spec_new_next_id() {
  local root="${1:-}" id n max=0 reserved cand padded limit
  [ -n "$root" ] || {
    printf 'spec_new_next_id: repo root required\n' >&2
    return 2
  }
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    n="$((10#$id))"
    [ "$n" -le "$max" ] || max="$n"
  done < <(spec_ids_for "$root")

  reserved="$(spec_reserved_ids "$root")"
  cand="$((max + 1))"
  # Bounded so a pathological reservation list cannot spin forever; 1000 is far
  # beyond any plausible run of consecutive reservations, and exceeding it is
  # reported rather than papered over.
  limit="$((cand + 1000))"
  while [ "$cand" -lt "$limit" ]; do
    padded="$(printf '%04d' "$cand")"
    printf '%s\n' "$reserved" | grep -qxF "$padded" || {
      printf '%s\n' "$padded"
      return 0
    }
    cand="$((cand + 1))"
  done
  printf 'spec_new_next_id: no free id within 1000 of %04d; reservations look wrong\n' "$((max + 1))" >&2
  return 1
}
