#!/usr/bin/env sh
set -eu

IMAGE="${IMAGE:-swim-data-analyser:local}"
CONTAINER="${CONTAINER:-swim-data-analyser}"
NETWORK="${NETWORK:-swim-isolated}"
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8080}"
FORCE_BUILD=0

usage() {
  cat <<EOF
Usage: ./run-local-private.sh [--build|--rebuild] [--stop] [--status]

Environment overrides:
  IMAGE      Docker image tag. Default: swim-data-analyser:local
  CONTAINER  Container name. Default: swim-data-analyser
  NETWORK    Internal Docker network. Default: swim-isolated
  HOST       Published host address. Default: 127.0.0.1
  PORT       Published host port. Default: 8080
EOF
}

log() {
  printf '%s\n' "$*"
}

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

docker_required() {
  command -v docker >/dev/null 2>&1 || fail "docker is not installed or not in PATH"
  docker info >/dev/null 2>&1 || fail "docker is not running or is not accessible"
}

image_exists() {
  docker image inspect "$IMAGE" >/dev/null 2>&1
}

container_exists() {
  docker container inspect "$CONTAINER" >/dev/null 2>&1
}

container_running() {
  [ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null || printf false)" = "true" ]
}

ensure_internal_network() {
  if docker network inspect "$NETWORK" >/dev/null 2>&1; then
    [ "$(docker network inspect -f '{{.Internal}}' "$NETWORK")" = "true" ] \
      || fail "Docker network '$NETWORK' already exists but is not internal"
    return
  fi

  log "Creating internal Docker network: $NETWORK"
  docker network create --internal "$NETWORK" >/dev/null
}

build_image() {
  log "Building Docker image: $IMAGE"
  docker build -t "$IMAGE" .

  if ! image_exists; then
    log "Build result was not loaded into Docker; retrying with DOCKER_BUILDKIT=0"
    DOCKER_BUILDKIT=0 docker build -t "$IMAGE" .
  fi

  image_exists || fail "built image '$IMAGE' is not available to docker run"
}

print_status() {
  if container_running; then
    log "Running: http://$HOST:$PORT"
    docker ps --filter "name=^/${CONTAINER}$"
  elif container_exists; then
    log "Container exists but is stopped: $CONTAINER"
  else
    log "Container does not exist: $CONTAINER"
  fi
}

stop_container() {
  if container_exists; then
    log "Stopping and removing container: $CONTAINER"
    docker rm -f "$CONTAINER" >/dev/null
  else
    log "Container does not exist: $CONTAINER"
  fi
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --build|--rebuild)
      FORCE_BUILD=1
      ;;
    --stop)
      docker_required
      stop_container
      exit 0
      ;;
    --status)
      docker_required
      print_status
      exit 0
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      fail "unknown argument: $1"
      ;;
  esac
  shift
done

docker_required
ensure_internal_network

if [ "$FORCE_BUILD" = "1" ] || ! image_exists; then
  build_image
else
  log "Using existing Docker image: $IMAGE"
fi

if container_running; then
  log "Already running: http://$HOST:$PORT"
  exit 0
fi

if container_exists; then
  log "Removing stopped container: $CONTAINER"
  docker rm "$CONTAINER" >/dev/null
fi

log "Starting app on http://$HOST:$PORT"
docker run -d \
  --name "$CONTAINER" \
  --network "$NETWORK" \
  -p "$HOST:$PORT:80" \
  "$IMAGE" >/dev/null

log "Ready: http://$HOST:$PORT"
