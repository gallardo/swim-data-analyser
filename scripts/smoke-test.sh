#!/usr/bin/env sh
set -eu

if [ "${IMAGE:-}" ]; then
  REMOVE_IMAGE=0
else
  IMAGE="swim-data-analyser:smoke-$$"
  REMOVE_IMAGE=1
fi
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8080}"
NETWORK="${NETWORK:-swim-isolated-smoke-$$}"
CONTAINER="${CONTAINER:-swim-data-analyser-smoke-$$}"
CREATED_NETWORK=0

cleanup() {
  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  if [ "$CREATED_NETWORK" = "1" ]; then
    docker network rm "$NETWORK" >/dev/null 2>&1 || true
  fi
  if [ "$REMOVE_IMAGE" = "1" ]; then
    docker rmi "$IMAGE" >/dev/null 2>&1 || true
  fi
}

trap cleanup EXIT INT TERM

log() {
  printf '%s\n' "$*"
}

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

wait_for_http() {
  i=0
  while [ "$i" -lt 20 ]; do
    if curl -fsS "http://$HOST:$PORT/" >/dev/null 2>&1; then
      return 0
    fi
    i=$((i + 1))
    sleep 0.5
  done
  return 1
}

log "Building $IMAGE"
docker build -t "$IMAGE" .
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  log "Build result was not loaded into Docker; retrying with DOCKER_BUILDKIT=0"
  DOCKER_BUILDKIT=0 docker build -t "$IMAGE" .
fi
docker image inspect "$IMAGE" >/dev/null 2>&1 \
  || fail "built image $IMAGE is not available to docker run"

log "Creating internal Docker network $NETWORK"
docker network create --internal "$NETWORK" >/dev/null
CREATED_NETWORK=1

log "Starting container on http://$HOST:$PORT"
docker run -d \
  --name "$CONTAINER" \
  --network "$NETWORK" \
  -p "$HOST:$PORT:80" \
  "$IMAGE" >/dev/null

wait_for_http || fail "app did not respond on http://$HOST:$PORT"

log "Checking HTTP response"
curl -fsS "http://$HOST:$PORT/" | grep -q "Swim Data Analyser" \
  || fail "home page does not contain expected app title"

log "Checking security headers"
curl -fsSI "http://$HOST:$PORT/" | grep -qi "Content-Security-Policy:.*connect-src 'self'" \
  || fail "Content-Security-Policy with connect-src 'self' not found"

log "Checking localhost-only port binding"
docker port "$CONTAINER" 80/tcp | grep -q "^$HOST:$PORT$" \
  || fail "container is not bound to $HOST:$PORT"

log "Checking final image does not contain Node build artifacts"
docker exec "$CONTAINER" sh -c \
  'test ! -d /usr/share/nginx/html/node_modules && ! command -v node >/dev/null 2>&1' \
  || fail "runtime image contains node_modules or node"

log "Checking container egress is blocked by the internal network"
docker exec "$CONTAINER" sh -c \
  'command -v wget >/dev/null 2>&1 && ! wget -T 5 -O- https://example.com >/dev/null 2>&1' \
  || fail "container could reach https://example.com, or wget is missing from the runtime image"

log "Smoke test passed"
