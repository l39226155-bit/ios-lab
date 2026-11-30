#!/usr/bin/env bash
# Sourced by test-core.sh and tools/run-core-tests.sh; not meant to be executed.
#
# `swift test` exits 0 even when nothing ran, so the count it reports decides:
# "Executed N tests" with N > 0 means tests really executed. Reading the number
# instead of the warning line keeps this working if Swift rewords the warning.
require_executed_tests() { # <swift test output>
  local count
  count=$(printf '%s\n' "$1" \
    | awk '/Executed [0-9]+ tests/ { if ($2 + 0 > n) n = $2 + 0 } END { print n + 0 }')
  [ "$count" -gt 0 ] && return 0
  echo "error: no test was executed ($count) - the run is empty" >&2
  return 1
}
