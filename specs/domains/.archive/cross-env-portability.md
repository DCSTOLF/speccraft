# Domain requirement archive

Verbatim superseded requirement text demoted from a domain file by spec consolidation. Append-only.

## cross-env-portability | spec 0055 | MODIFY
- Every `commands/**/*.lib.sh` that resolves its own directory uses the single canonical cross-shell idiom `${BASH_SOURCE[0]:-$0}` so it sources under bash and real zsh with `set -u`; an exact-form grep guard rejects any other `${BASH_SOURCE[0]}` use, and a real-`zsh -uc 'source …'` leg (zsh is a declared test prerequisite, never silently skipped) pins it (spec 0029)

## cross-env-portability | spec 0055 | MODIFY
- No zsh-reserved identifier (`status`, `path`, `pipestatus`, …) is assigned as a shell variable in any `commands/**/*.lib.sh`, enforced by an exact-form grep guard plus an authoritative real-`zsh -uc "source <lib>"` backstop leg with empty stderr (spec 0030)

