#!/usr/bin/env sh
# Spec 0055 T38 — a `node` stand-in whose job store is keyed by `--cwd`, the
# way the real Codex companion's is.
#
# WHY A SECOND STUB EXISTS. The shared stub-node.sh is cwd-BLIND: it answers
# `status` for any job from any directory. That makes it useless for the defect
# this spec is about, because it cannot fail the way the companion failed and
# therefore cannot distinguish the fix from the bug. This stub resolves a store
# from the `--cwd` value, or — when the flag is ABSENT — from its own $PWD,
# which is exactly the companion's rule. A job written under one store and
# queried under another answers `No job found` on stderr with a non-zero exit,
# which is the symptom an operator actually meets.
#
# Knobs, all read from the environment:
#   STUB_CWD_STORE        store parent (default /tmp/stub-cwd-store)
#   STUB_CWD_STATUS       `completed` (default) or `running`
#   STUB_CWD_RESULT_FILE  the JSON `result` cats
#   STUB_CWD_ARGV_LOG     when set, every invocation's argv is appended
#
# This file lives in stubs/ rather than fixtures/ for the same reason
# stub-node.sh does: tests-portability-sweep.bats exempts fixtures/ because a
# fixture is inert data, and this script is EXECUTED — it is dropped on PATH as
# `node` — so under fixtures/ a GNU-only form in it would be hidden from the
# sweep. Keep it POSIX: no `local`, no `[[`, no GNU-only flags.
#
# It is installed by `plant_cwd_keyed_node` (spec-review-codex.bats), which
# MUST `rm -f` the destination first: codex_env leaves a SYMLINK there pointing
# at stub-node.sh in the working tree, and copying through that symlink would
# overwrite a tracked file.
set -u
[ -z "${STUB_CWD_ARGV_LOG:-}" ] || printf '%s\n' "$*" >>"$STUB_CWD_ARGV_LOG"
case ${1:-} in
--version | -v)
	printf 'v20.20.2\n'
	exit 0
	;;
esac
sub=${2:-help}

# The store key: --cwd when given, else this process's own directory.
cwd=$PWD
prev=
for a in "$@"; do
	[ "$prev" = "--cwd" ] && cwd=$a
	prev=$a
done
# The cwd is absolute, so nesting it under the parent yields a unique store
# with no hashing and no non-POSIX tooling.
store="${STUB_CWD_STORE:-/tmp/stub-cwd-store}$cwd"
job=task-cwdkeyed-1

no_job() {
	printf 'No job found with id %s\n' "$job" >&2
	exit 1
}

case $sub in
setup)
	printf '{ "ready": true, "nextSteps": [] }\n'
	;;
task)
	mkdir -p "$store"
	: >"$store/job"
	printf '{ "jobId": "%s", "status": "queued" }\n' "$job"
	;;
status)
	[ -f "$store/job" ] || no_job
	st=${STUB_CWD_STATUS:-completed}
	# A cancel that reached THIS store is what makes the job cancelled; a
	# cancel that landed in another store leaves this one running, which is
	# the codex-cancel-unconfirmed path.
	[ -f "$store/cancelled" ] && st=cancelled
	printf '{ "job": { "id": "%s", "status": "%s" } }\n' "$job" "$st"
	;;
result)
	[ -f "$store/job" ] || no_job
	cat -- "$STUB_CWD_RESULT_FILE"
	;;
cancel)
	[ -f "$store/job" ] || no_job
	: >"$store/cancelled"
	printf '{ "job": { "id": "%s", "status": "cancelled" }, "cancelled": true }\n' "$job"
	;;
*)
	printf 'cwd-keyed stub: unhandled subcommand %s\n' "$sub" >&2
	exit 64
	;;
esac
exit 0
