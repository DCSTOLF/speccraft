# Domain requirement archive

Verbatim superseded requirement text demoted from a domain file by spec consolidation. Append-only.

## ci-and-e2e | spec 0055 | MODIFY
- A test that spends real money or needs credentials CI does not have is gated by an explicit env knob and SKIPS BY NAME, never passes silently: `SPECCRAFT_LIVE_CODEX_SMOKE=1` arms ACs 26/26a, and without it each prints `AC26 skipped: SPECCRAFT_LIVE_CODEX_SMOKE is not 1 …` so both appear in the CI log by name. The gate that declares the suite green is WORDED to exclude them, stated first, so a reader grep-asserting it cannot conclude the gated work ran; non-gated sibling rows assert that exactly two tests skip and that neither PASSES (a pass without the knob would mean a live round ran in CI), that CI never sets the knob, and that both titles name it. Where such a body cannot be executed in CI at all, a static check on its CALLS stands in — an arity guard reading the adapter's own doc headers caught four wrong signatures in the live bodies that would otherwise have failed only on the one host that matters (backfilled from spec 0054)

