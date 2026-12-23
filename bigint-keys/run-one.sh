# Runs the scenarios against one version, in a container that's thrown away afterwards.
# Called by ./run.
set -uo pipefail
image=$1 engine=${1%%:*} passed=0 failed=0 finished=

# --rm deletes the container and its data as soon as it stops.
db=$(docker run -d --rm -e POSTGRES_HOST_AUTH_METHOD=trust -e MYSQL_ALLOW_EMPTY_PASSWORD=1 \
  "${REGISTRY:-}$image") || exit
finish() {
  docker kill "$db" >/dev/null
  [ -n "$finished" ] || { echo "  FAIL  stopped before the end"; exit 1; }
}
trap finish EXIT
trap 'exit 130' INT TERM

ok()   { passed=$((passed + 1)); echo "  ok    $1"; }
fail() { failed=$((failed + 1)); echo "  FAIL  $1"; echo "        got: $2"; }

# setup "sql"                          has to work, or the run stops
setup() { local out; out=$(sql "$1" 2>&1) || { echo "  setup failed: $out"; exit 1; }; }

# works "what" "sql"
works() { local out; if out=$(sql "$2" 2>&1); then ok "$1"; else fail "$1" "$out"; fi; }

# refuses "what" "part of the error" "sql"
refuses() {
  local out
  if out=$(sql "$3" 2>&1); then fail "$1" "no error"
  elif [[ $out == *"$2"* ]]; then ok "$1"
  else fail "$1" "$out"; fi
}

# returns "what" "expected" "sql"
returns() {
  local out
  if out=$(sql "$3" 2>&1) && [ "$out" = "$2" ]; then ok "$1"; else fail "$1" "$out"; fi
}

# check.sql has to pass on a good schema and fail on a broken one.
check_passes()  { local out; if out=$(ci_check 2>&1); then ok "CI check passes"; else fail "CI check passes" "$out"; fi; }
check_catches() { local out; if out=$(ci_check 2>&1); then fail "CI check catches it" "$out"; else ok "CI check catches it"; fi; }

. "$engine/client.sh"
for _ in $(seq 120); do ready && break; sleep 0.5; done
ready || { echo "  the database never came up"; exit 1; }

. "$engine/scenarios.sh"
finished=yes
echo "  $passed passed, $failed failed"
[ "$failed" = 0 ] && [ "$passed" -gt 0 ]
