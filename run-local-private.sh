#!/usr/bin/env sh
set -eu

IMAGE="${IMAGE:-swim-data-analyser:local}"
CONTAINER="${CONTAINER:-swim-data-analyser}"
PROXY_CONTAINER="${PROXY_CONTAINER:-${CONTAINER}-proxy}"
NETWORK="${NETWORK:-swim-isolated}"
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8080}"
PROXY_IMAGE="${PROXY_IMAGE:-nginx:1.27-alpine}"
FORCE_BUILD=0

usage() {
  cat <<EOF
Usage: ./run-local-private.sh [--build|--rebuild] [--stop] [--status]

Environment overrides:
  IMAGE      Docker image tag. Default: swim-data-analyser:local
  CONTAINER  Container name. Default: swim-data-analyser
  PROXY_CONTAINER
             Localhost proxy container. Default: <CONTAINER>-proxy
  NETWORK    Internal Docker network. Default: swim-isolated
  HOST       Published host address. Default: 127.0.0.1
  PORT       Published host port. Default: 8080
  PROXY_IMAGE
             Proxy image. Default: nginx:1.27-alpine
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

proxy_exists() {
  docker container inspect "$PROXY_CONTAINER" >/dev/null 2>&1
}

proxy_running() {
  [ "$(docker inspect -f '{{.State.Running}}' "$PROXY_CONTAINER" 2>/dev/null || printf false)" = "true" ]
}

port_binding() {
  docker port "$PROXY_CONTAINER" 80/tcp 2>/dev/null || true
}

has_expected_port_binding() {
  [ "$(port_binding)" = "$HOST:$PORT" ]
}

ensure_host_port_available() {
  if command -v lsof >/dev/null 2>&1; then
    if lsof -nP -iTCP@"$HOST":"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
      fail "$HOST:$PORT is already in use. Stop the process using it, or run with another port, for example: PORT=8081 ./run-local-private.sh"
    fi
  fi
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
  if container_running && proxy_running; then
    if has_expected_port_binding; then
      log "Running: http://$HOST:$PORT"
    else
      log "Running, but proxy port 80 is not published as $HOST:$PORT"
      current_binding="$(port_binding)"
      if [ "$current_binding" ]; then
        log "Current port binding: $current_binding"
      else
        log "Current port binding: none"
      fi
      log "Run './run-local-private.sh' to recreate it with the expected localhost binding."
    fi
    docker ps --filter "name=^/${CONTAINER}$"
    docker ps --filter "name=^/${PROXY_CONTAINER}$"
  elif container_running; then
    log "App container is running, but proxy container is not running."
    log "Run './run-local-private.sh' to recreate the local proxy."
    docker ps --filter "name=^/${CONTAINER}$"
  elif proxy_running; then
    log "Proxy container is running, but app container is not running."
    log "Run './run-local-private.sh' to recreate both containers."
    docker ps --filter "name=^/${PROXY_CONTAINER}$"
  elif container_exists; then
    log "Container exists but is stopped: $CONTAINER"
  else
    log "Container does not exist: $CONTAINER"
  fi
}

stop_container() {
  if proxy_exists; then
    log "Stopping and removing proxy container: $PROXY_CONTAINER"
    docker rm -f "$PROXY_CONTAINER" >/dev/null
  fi

  if container_exists; then
    log "Stopping and removing app container: $CONTAINER"
    docker rm -f "$CONTAINER" >/dev/null
  fi

  if ! container_exists && ! proxy_exists; then
    log "No local private run containers exist."
  fi
}

proxy_config_path() {
  printf '%s/%s.conf' "${TMPDIR:-/tmp}" "$PROXY_CONTAINER"
}

write_proxy_config() {
  config_path="$(proxy_config_path)"
  cat > "$config_path" <<EOF
server {
    listen 80;
    server_name _;

    location / {
        resolver 127.0.0.11 valid=10s ipv6=off;
        set \$upstream http://$CONTAINER:80;
        proxy_pass \$upstream;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
}

start_proxy() {
  write_proxy_config
  config_path="$(proxy_config_path)"

  log "Starting localhost proxy on http://$HOST:$PORT"
  docker run -d \
    --name "$PROXY_CONTAINER" \
    --network bridge \
    -p "$HOST:$PORT:80" \
    -v "$config_path:/etc/nginx/conf.d/default.conf:ro" \
    "$PROXY_IMAGE" >/dev/null

  docker network connect "$NETWORK" "$PROXY_CONTAINER"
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

if container_running && proxy_running; then
  if has_expected_port_binding; then
    log "Already running: http://$HOST:$PORT"
    exit 0
  fi

  log "Proxy is running without the expected $HOST:$PORT binding; recreating containers"
  stop_container
elif container_running || proxy_running; then
  log "Found a partial run; recreating containers"
  stop_container
fi

if container_exists; then
  log "Removing stopped container: $CONTAINER"
  docker rm "$CONTAINER" >/dev/null
fi
if proxy_exists; then
  log "Removing stopped proxy container: $PROXY_CONTAINER"
  docker rm "$PROXY_CONTAINER" >/dev/null
fi

ensure_host_port_available

log "Starting app container on internal network: $NETWORK"
docker run -d \
  --name "$CONTAINER" \
  --network "$NETWORK" \
  "$IMAGE" >/dev/null

if ! start_proxy; then
  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  fail "could not start localhost proxy on $HOST:$PORT. The port may already be in use; try PORT=8081 ./run-local-private.sh"
fi

log "Ready: http://$HOST:$PORT"
