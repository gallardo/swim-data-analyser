# AGENTS.md

Guidance for agents working in this repository.

## Project shape

- This is a static Vite application for viewing, editing, and analysing swim FIT files.
- FIT parsing/editing is expected to run client-side in the browser.
- Production output is generated into `dist/`.
- The Docker runtime image should serve static files only with nginx.

## Privacy and networking

- Do not introduce runtime dependencies on external APIs, analytics, telemetry, CDNs, remote fonts, or remote assets.
- Browser-side network calls should remain same-origin unless there is an explicit project decision to change that.
- Keep local fonts and assets under `public/`.
- Remember that container network isolation does not isolate the user's browser. If client JavaScript contacts a remote host, that traffic comes from the browser.
- The nginx runtime config intentionally uses a restrictive Content Security Policy, including `connect-src 'self'`.

## Dependency and build rules

- Use `npm ci` for reproducible installs when `package-lock.json` is present.
- Keep `package.json` and `package-lock.json` in sync.
- Do not use Nix for routine build or runtime changes unless specifically requested.
- Do not add dependencies unless they are necessary for the requested behavior.
- Keep Docker multi-stage: Node/npm in the build stage, static assets only in the final nginx stage.

## Validation

Run these checks after changes that affect build, Docker, networking, static assets, or runtime behavior:

```bash
npm ci
npm run build
./scripts/smoke-test.sh
```

The smoke test builds the Docker image, runs it on `127.0.0.1:8080`, checks security headers, verifies the runtime image does not contain Node build artifacts, and confirms the container cannot reach `https://example.com` when attached to an internal Docker network.

## Documentation

- Keep `LOCAL_PRIVATE_RUN.md` up to date when changing Docker, Compose, nginx, or isolation behavior.
- Clearly distinguish build-time Internet access from runtime container access.
- Document browser-side privacy limitations when relevant.
