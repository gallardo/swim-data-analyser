# Local private run

This repository builds a static Vite app. The FIT parsing and editing code runs in the browser with `FileReader`, `@garmin/fitsdk`, IndexedDB, and local static assets. The container only serves files from `dist/`.

## Network model

- Build time: Docker may need Internet access to pull base images and for `npm ci` to download packages from the npm registry, unless those layers are already cached locally or you use a local registry/cache.
- Runtime container: the nginx container does not need Internet access. It serves static files only.
- Browser runtime: the user's browser still has its own network access. If JavaScript attempted to send data to a remote host, that traffic would originate from the browser, not from the container. The nginx config adds a Content Security Policy with `connect-src 'self'` to block browser JavaScript from connecting to non-local origins when the app is served through this container.

External links in the UI point to GitHub, Creative Commons, and the archived Swimming Watch Tools page. They are normal links and are not requested automatically by the app. Clicking them will use the browser's network.

## Local Docker build

For normal local use, run:

```bash
./run-local-private.sh
```

The script creates the internal Docker network if needed, builds `swim-data-analyser:local` if it is missing, and starts the app at `http://127.0.0.1:8080`.

It runs two containers:

- `swim-data-analyser`: the static nginx app, attached only to the internal Docker network.
- `swim-data-analyser-proxy`: a local nginx proxy that publishes `127.0.0.1:8080` and forwards requests to the app through the internal network.

This split is intentional. Some Docker runtimes do not publish host ports from containers attached directly to an `internal` bridge network.

Useful options:

```bash
./run-local-private.sh --build   # force rebuild and run
./run-local-private.sh --status  # show container status
./run-local-private.sh --stop    # stop and remove the container
```

If port 8080 is already in use, choose another local port:

```bash
PORT=8081 ./run-local-private.sh
```

Manual build:

```bash
docker build -t swim-data-analyser:local .
```

The final image is based on `nginx:1.27-alpine` and contains only the generated static files plus nginx configuration. `node_modules` and build tools remain in the build stage.

## Isolated Docker run

Create an internal Docker network:

```bash
docker network create --internal swim-isolated
```

Run the app bound only to localhost:

```bash
docker run -d \
  --name swim-data-analyser \
  --network swim-isolated \
  swim-data-analyser:local

cat > /tmp/swim-data-analyser-proxy.conf <<'EOF'
server {
    listen 80;
    server_name _;

    location / {
        resolver 127.0.0.11 valid=10s ipv6=off;
        set $upstream http://swim-data-analyser:80;
        proxy_pass $upstream;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

docker run -d \
  --name swim-data-analyser-proxy \
  --network bridge \
  -p 127.0.0.1:8080:80 \
  -v /tmp/swim-data-analyser-proxy.conf:/etc/nginx/conf.d/default.conf:ro \
  nginx:1.27-alpine

docker network connect swim-isolated swim-data-analyser-proxy
```

Open:

```text
http://127.0.0.1:8080
```

Stop it with `Ctrl+C`, or from another terminal:

```bash
docker rm -f swim-data-analyser-proxy
docker stop swim-data-analyser
```

## Verify container isolation

Run the automated smoke test:

```bash
./scripts/smoke-test.sh
```

It builds a temporary image, starts the app on `127.0.0.1:18080`, checks the CSP header, checks that the final image does not contain Node build artifacts, and verifies that the app container cannot reach `https://example.com` while attached to an internal Docker network.

The runtime image is not intended to be a diagnostics environment. If you want to verify the Docker network independently of the app image, attach a temporary Alpine container to the same internal network:

```bash
docker run --rm --network swim-isolated alpine:3.20 \
  sh -c "wget -T 5 -O- https://example.com"
```

Expected result: DNS resolution or connection fails because `swim-isolated` is an internal network.

You can also verify that the app container has no `node_modules`:

```bash
docker run --rm --entrypoint sh swim-data-analyser:local \
  -c "test ! -d /usr/share/nginx/html/node_modules && echo no-node-modules"
```

## Portainer / Compose

This repository includes `docker-compose.yml`:

```bash
docker compose up --build
```

It builds `swim-data-analyser:local`, publishes the app as `127.0.0.1:8080:80`, and places the service on an internal Docker network.

In Portainer, create a Stack from this repository or paste the Compose file. If the Portainer host supports host-IP port bindings, keep:

```yaml
ports:
  - "127.0.0.1:8080:80"
```

If Portainer or the Docker environment ignores host-IP bindings, the port may be exposed on all host interfaces. In that case, restrict access with the host firewall or put the service behind a local-only reverse proxy.

If you prefer to build the image outside Portainer first:

```bash
docker build -t swim-data-analyser:local .
docker compose up
```

## Browser DevTools check

To confirm that loading and editing a FIT file does not contact external services:

1. Open `http://127.0.0.1:8080`.
2. Open browser DevTools and select the Network tab.
3. Enable Preserve log.
4. Clear the log.
5. Load a local `.fit` or `.zip` file through the app.
6. Confirm that requests are only to `127.0.0.1:8080` or local static paths such as `/assets/...`, `/data/example.fit`, `/manifest.webmanifest`, or service worker files.
7. Confirm there are no requests to GitHub, npm, Garmin, analytics services, CDNs, remote fonts, or other external hosts.

For a stricter check, use a fresh browser profile, disable extensions, and clear service workers/storage before testing.

## Stronger isolation

For higher assurance, use one of these approaches:

- Run the app in a VM that has no network adapter or only host-only networking.
- Use a separate browser profile with no extensions and no saved accounts.
- Temporarily block the browser process with a host firewall while using the app.
- Use browser DevTools or a local proxy to audit all attempted browser requests.
