# NOTICE: OmniRoute v3.8 Self-Hosted AI Gateway template

## Software in the image

| Component | Version | Source | Licence | How it is used |
|---|---|---|---|---|
| OmniRoute | 3.8.53 (tag `v3.8.53`, released 2026-11-06) | Official image `diegosouzapw/omniroute:3.8.53@sha256:b52a17661a1aff42ffb78f349f423e986dfc55b57274f28559f8387622ef8ee4` (multi-arch index; amd64 manifest `sha256:86937e53…8d0090d7`), built by the upstream project from https://github.com/cheaper-inference/OmniRoute | MIT, Copyright (c) 2026 diegosouzapw. The licence text and the project's `THIRD_PARTY_NOTICES.md` are in the upstream repository; the image carries the bundled npm packages' own licence files under `/app/node_modules`. | Unmodified, used as the base image. Started with its own `check-permissions.sh` and `dev/run-standalone.mjs`. |
| Node.js, Debian 13 (trixie) | Node.js 26.12.1 on `node:26.12.1-trixie-slim` | Part of the OmniRoute image | MIT (Node.js); Debian packages under their own licences (`/usr/share/doc`) | Runtime of OmniRoute and of the start-up wrapper |
| better-sqlite3, bcryptjs | as shipped in the OmniRoute 3.8.53 image | Part of the OmniRoute image (`/app/node_modules`) | MIT, BSD-3-Clause (bcryptjs) | Imported by `railway-setup.mjs` to read and write OmniRoute's settings and to hash the dashboard password the same way OmniRoute does (bcrypt, cost 12) |

Nothing else is downloaded or installed at build time.

## Written for this template

All files in this package were written for this template: `services/omniroute/Dockerfile`, `railway-start.sh`, `railway-setup.mjs`, `railway-config.mjs`, the tests in `services/omniroute/test/`, and `template.json`, `TEMPLATE.md`, `README.md` and this file. No code or text was copied from OmniRoute or from other Railway templates. The settings keys the wrapper writes (`password`, `requireLogin`, `setupComplete`, `blockedProviders`, `noAuthFallbackDisabledProviders`, `excludeTosAvoid` in the `key_value` table, namespace `settings`) and the provider ids it blocks were taken from reading the OmniRoute 3.8.53 source listed below.

The icon is OmniRoute's own `public/apple-touch-icon.png` at tag `v3.8.53`, referenced by URL on jsDelivr. It identifies the software the template deploys.

## Upstream sources checked (2026-11-14, read only, nothing executed locally)

- `gh release list -R cheaper-inference/OmniRoute`: v3.8.53 is the latest release (2026-11-06). Repository licence MIT.
- Docker Hub `diegosouzapw/omniroute` tags and registry manifests: `3.8.53` (also `latest` on 2026-11-14) = index `sha256:b52a1766…ef8ee4`; amd64 image 527 MB compressed, 13 layers; image config (user `node`, entrypoint `/app/check-permissions.sh`, `DATA_DIR=/app/data`, `REQUIRE_API_KEY=true`); layer file lists (`/usr/bin/setpriv`, `/app/node_modules/bcryptjs`, `/app/node_modules/better-sqlite3`, `/app/dev/run-standalone.mjs`, no `/app/bin/reset-password.mjs`).
- Source tarball of tag `v3.8.53`: `Dockerfile` (runner-base stage), `scripts/check-permissions.sh`, `scripts/dev/run-standalone.mjs`, `scripts/build/bootstrap-env.mjs` (JWT_SECRET, STORAGE_ENCRYPTION_KEY and API_KEY_SECRET generated once and kept in `DATA_DIR/server.env`), `scripts/build/runtime-env.mjs` (`OMNIROUTE_HOSTNAME`, heap sizing), `scripts/dev/peer-stamp.mjs`, `scripts/dev/healthcheck.mjs`, `src/app/healthz/route.ts`, `src/app/api/auth/login/route.ts`, `src/lib/auth/managementPassword.ts` (INITIAL_PASSWORD only seeds an empty database), `bin/reset-password.mjs`, `bin/cli/settings-store.mjs`, `src/lib/db/settings.ts`, `src/shared/utils/apiAuth.ts`, `src/sse/services/auth.ts` (`OMNIROUTE_API_KEY` env key, synthetic no-auth credentials), `src/sse/services/noAuthProviderSettings.ts`, `src/shared/constants/providers/{noauth,web-cookie,oauth}.ts`, `src/shared/constants/providers/apikey/{gateways,specialty-media}.ts`, `src/shared/validation/schemas/misc.ts` (password max 200), `.env.example`, `.env.selfhost.example`, `README.md`.

## Market templates reviewed

Read for comparison only; nothing copied.

| Template | Source | Notes |
|---|---|---|
| `omniroute` ("OmniRoute") | `diegosouzapw/omniroute:latest` + Redis | Unpinned `latest`; no password variable (empty `INITIAL_PASSWORD`); sets `CLOUD_URL` to a third-party service |
| `omni-route` ("OmniRoute") | `diegosouzapw/omniroute` | Unpinned; no healthcheck; heap 2048 MB on any plan |
| `omniroute-hardened-ai-gateway` | `diegosouzapw/omniroute@sha256:77b38c54…` | Digest-pinned, generated password and key; inline base64 start command |
| `omniroute-3` and its variants | `diegosouzapw/omniroute:3.8.51@sha256:8bd462c9…` | Pinned to 3.8.51 |

## Names and affiliation

OmniRoute is a name of its respective owners; provider and tool names belong to their owners. This is a community template; it is not affiliated with, sponsored or endorsed by the OmniRoute authors, any AI provider or Railway. Users are responsible for using only accounts and keys they are entitled to, within each provider's terms, and for complying with Railway's Fair Use Policy, which forbids evading usage limits and operating proxy or anonymization services.
