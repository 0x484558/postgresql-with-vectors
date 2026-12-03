#!/usr/bin/env bash
set -euo pipefail

if (( $# < 1 || $# > 2 )); then
    printf 'Usage: %s IMAGE [EXPECTED_PG_VERSION]\n' "$0" >&2
    exit 2
fi

engine=${CONTAINER_ENGINE:-docker}
image=$1
expected_version=${2:-18.7}
if [[ ! $expected_version =~ ^18\.[0-9]+$ ]]; then
    printf 'Expected a PostgreSQL 18 patch version, got %s\n' "$expected_version" >&2
    exit 2
fi

script=${BASH_SOURCE[0]}
test_dir=.
if [[ $script == */* ]]; then
    test_dir=${script%/*}
fi
container=$("$engine" create --pull=never --network=none \
    --env POSTGRES_HOST_AUTH_METHOD=trust \
    "$image")
watchdog=
client=

cleanup() {
    local status=$?
    trap - EXIT INT TERM ALRM
    if [[ -n $watchdog ]]; then
        kill "$watchdog" 2>/dev/null || true
        wait "$watchdog" 2>/dev/null || true
    fi
    if [[ -n $client ]]; then
        kill "$client" 2>/dev/null || true
        wait "$client" 2>/dev/null || true
    fi
    if (( status != 0 )); then
        "$engine" logs "$container" >&2 || true
    fi
    "$engine" rm --force --volumes "$container" >/dev/null || status=1
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'printf "PostgreSQL smoke test timed out\n" >&2; exit 124' ALRM

# Use a host-side deadline even if postgres or its client stops responding.
(
    sleep 180 &
    timer=$!
    trap 'kill "$timer" 2>/dev/null || true; exit' TERM
    wait "$timer"
    kill -ALRM "$$"
) &
watchdog=$!

"$engine" start "$container" >/dev/null &
client=$!
wait "$client"
client=

# The official entrypoint also starts a temporary server during initdb.
until "$engine" exec "$container" sh -ec '
    read -r process < /proc/1/comm
    test "$process" = postgres
    exec pg_isready -q -h /var/run/postgresql -U postgres -d postgres
' 2>/dev/null; do
    if [[ $("$engine" inspect --format '{{.State.Running}}' "$container") != true ]]; then
        printf 'PostgreSQL container stopped during startup\n' >&2
        exit 1
    fi
    sleep 1
done

"$engine" exec -i \
    --env PGCONNECT_TIMEOUT=5 --env 'PGOPTIONS=-c statement_timeout=60000' \
    "$container" psql -X -w -h /var/run/postgresql -U postgres -d postgres \
    -v ON_ERROR_STOP=1 -v "expected_version=$expected_version" \
    < "$test_dir/smoke.sql" &
client=$!
wait "$client"
client=
printf 'PostgreSQL %s extension smoke test passed\n' "$expected_version"
