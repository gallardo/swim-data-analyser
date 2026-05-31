# AGENTS.md

Guidance for agents working in this repository. Keep changes small, testable, and aligned with the privacy goals of the project.

## Working principles

- Make small, semantic, traceable changes. Each commit should implement one coherent idea and leave the repository in a stable state.
- Keep refactors separate from behavior changes.
- Prefer the simplest implementation that satisfies the requirement.
- Follow the existing project style before introducing new patterns.
- Validate inputs and fail clearly where user-controlled data is handled.
- Never log, commit, or document secrets, private FIT data, passwords, tokens, or generated private material.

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

## Git workflow

- Use scoped branch names under an agent prefix, for example `<agent>/feat/local-private-runtime` or `<agent>/test/docker-smoke-test`.
- Use Conventional Commits: `<type>(<scope>): <summary>` when a scope is useful, otherwise `<type>: <summary>`.
- Common commit types: `feat`, `fix`, `test`, `docs`, `refactor`, `chore`, `build`, `ci`, `style`, `perf`, `revert`.
- Keep commits atomic. Do not mix documentation, test, refactor, and behavior changes unless they are inseparable.
- If a release is prepared, follow SemVer and include release notes summarizing user-visible changes and compatibility risks.

## Validation

Run these checks after changes that affect build, Docker, networking, static assets, or runtime behavior:

```bash
npm ci
npm run build
./scripts/smoke-test.sh
```

The smoke test builds the Docker image, runs it on `127.0.0.1:8080`, checks security headers, verifies the runtime image does not contain Node build artifacts, and confirms the container cannot reach `https://example.com` when attached to an internal Docker network.

Prefer focused checks while iterating, then run the relevant full validation set before handoff. If a check cannot be run, state why.

## Documentation

- Keep `LOCAL_PRIVATE_RUN.md` up to date when changing Docker, Compose, nginx, or isolation behavior.
- Clearly distinguish build-time Internet access from runtime container access.
- Document browser-side privacy limitations when relevant.
- Update `README.md` only when user-facing setup, behavior, commands, or examples change.
- Add code comments only for non-obvious reasoning. Prefer intent-focused documentation over redundant implementation notes.

## Handoff

When handing off work, report the files changed, validation commands run, compatibility or privacy risks, and any remaining follow-up work.
