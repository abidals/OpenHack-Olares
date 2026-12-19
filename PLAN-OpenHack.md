# PLAN — OpenHack on Olares

Context file for maintaining, updating and upgrading this app chart.
Read this before touching the chart, the Dockerfile or the image tag.

Upstream: <https://github.com/openhackai/OpenHack> · <https://openhack.com>
Packaged here: OpenHack **v2.1.1** (Linux x64 + arm64), chart version `0.1.0`.

---

## 1. What OpenHack is (facts that shape the chart)

- A **local AI security scanner**: reviews source code and runs authorized
  pentests against web apps; results in a browser dashboard + CLI.
- Distributed as a **single self-contained executable** (embedded Bun runtime,
  dashboard assets, pentest engine). GitHub Releases ship `linux-x64` and
  `linux-arm64` archives (glibc; **not** musl/Alpine). v2.1.1 is the current
  release; the installer/updater normally targets macOS/Linux desktops.
- The dashboard listens on **`127.0.0.1:6969` only** (hardcoded in
  `src/server/index.ts`) and rejects any request whose `Host`/`Origin` is not
  localhost (`src/server/security.ts`). There is **no switch** to bind
  elsewhere or to allow other hosts.
- **No bundled database.** The whole workspace is files under `OPENHACK_HOME`
  (default `~/.openhack`): `settings.json`, `credentials.json`, scan reports,
  findings, triage, chats, pentest engagements.
- **No login page** of its own; access control is expected to come from the
  environment it runs in.
- Mutating API calls require the `X-OpenHack-Client: dashboard` header and
  JSON bodies ≤ 64 KB. No WebSockets, no SSE — the UI polls.
- Telemetry (one anonymous install/update event) and the in-app updater are
  both disableable by env: `OPENHACK_TELEMETRY=0`,
  `OPENHACK_NO_UPDATE_CHECK=1`.
- **Pentests need Docker** (their own sandboxed engine + egress proxy). The
  source scanner does not.
- License: **AGPL-3.0-only** from v2.0.1 onward (v2.0.0 and earlier: MIT).

## 2. Deployment architecture

One Deployment named `openhack` (matches the app name, so `runAsUser`
injection applies), one pod, three roles:

| Container | Image | Role |
|---|---|---|
| `openhack` | `ghcr.io/abidals/openhack:<ver>` (multi-arch) | Runs `openhack dashboard --no-open --home /data --port 6969` as uid 1000 |
| `proxy` | `nginx:1.27.4-alpine` | Sidecar in the **same network namespace**; listens `0.0.0.0:8080`, forwards to `127.0.0.1:6969` |
| `init-permissions` | `beclab/aboveos-busybox:1.37.0` (uid 0) | Non-recursive `chown 1000:1000` of the userspace mount roots |

**Why the proxy sidecar exists.** The app binds loopback-only and its
local-request guard rejects foreign `Host`/`Origin`. Containers in a pod share
the network namespace, so the sidecar reaches the app on loopback and
presents the identity the app accepts:

- `proxy_set_header Host 127.0.0.1:6969`
- `proxy_set_header Origin ""` (drop the browser origin; the app needs none)

This keeps **upstream code and security headers untouched** (no patching, so
future versions drop in cleanly). The app's `X-Frame-Options: DENY` and
`frame-ancestors 'none'` are therefore preserved, which is why the entrance
uses `openMethod: window` (a real browser tab) instead of an iframe inside the
Desktop — stripping those headers to allow framing would re-open clickjacking.

All nginx runtime paths point at `/tmp` and the stock entrypoint is bypassed,
so nginx runs fine as uid 1000.

**Entrance**: `dashboard` → Service `openhack-svc:8080`, `authLevel: private`
(the Olares login wall is the app's access control: only registered/invited
users of the instance get in, and they need no second login because OpenHack
has none), `openMethod: window`.

## 3. Storage and data safety

| Mount | Value | Contents | Lifetime |
|---|---|---|---|
| `/data` | `.Values.userspace.appData` | `OPENHACK_HOME`: settings, credentials, scans, findings, chats, pentest engagements | Per-app, JuiceFS, **backed up**; survives restarts/upgrades; deleted only by `market uninstall --delete-data` |
| `/home/openhack/Home` | `.Values.userspace.userData` | The user's Drive Home; projects to scan live in `Home/OpenHack/` | User-owned; **never** deleted by uninstall |

- The workspace ("database") is app-private by design: credentials included.
  It is *not* exposed in Drive; reports are read in the dashboard.
- **Uploads/downloads of files**: OpenHack's API caps bodies at 64 KB and has
  no upload endpoint — by design it scans directories. So code enters the app
  through Drive: users upload projects to `Home/OpenHack/` with the Files app
  (or web), then pick that folder in the dashboard's folder browser. The
  `permission.userData: [Home/OpenHack/]` declaration grants exactly that
  folder; the init container creates it on first install.
- Upgrades keep `/data` untouched (same namespace, same hostPath). Reinstall
  without `--delete-data` keeps it too.

## 4. Security decisions

- **uid 1000 end-to-end**: image `USER 1000:1000`, manifest `runAsUser: true`,
  pod-level `securityContext`. The only root container is the `beclab/`
  permissions init (the platform's sanctioned exception), non-recursive chown.
- **No telemetry, no in-app update checks** (`OPENHACK_TELEMETRY=0`,
  `OPENHACK_NO_UPDATE_CHECK=1`): nothing phones home from inside the instance;
  updates are a chart/image decision, never a container write to itself.
- **No secrets in the chart.** AI provider keys are entered by the user in the
  dashboard (Settings → Provider) and stored in the workspace on appData with
  owner-only permissions. The chart never carries keys.
- **Entrance is private**: the Olares sign-in is the gate ("registered or
  invited users only"). `public` would expose an unauthenticated scanner to
  the internet — deliberately not chosen.
- **Least privilege on the filesystem**: only `/data` and the declared Home
  subfolder are mounted. The app reads project code but never executes it.
- **Pentests (Docker-in-Docker) are out of scope for v1** — see §7.

## 5. AI provider / local AI integration

OpenHack speaks to any **OpenAI-compatible endpoint** (custom provider) plus
OpenAI / Anthropic / Morph keys. This satisfies "access to the local AI API":

- **Olares Router / local models**: in the dashboard, Settings → Provider →
  add a custom endpoint (OpenAI-compatible, Chat Completions), base URL = the
  Router gateway endpoint of your instance, key = a Router API key. Scans need
  a model with tool calling.
- Vendor keys can be pasted in the same UI (never committed anywhere).
- The app accepts `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` / `MORPH_API_KEY`
  env vars too, but the chart intentionally does not inject them (secrets stay
  out of Helm values); the dashboard UI is the supported path.

## 6. Image and release pipeline

- `docker/build.sh <version>`: downloads the official release archives for
  both arches, **verifies SHA-256**, extracts the binaries, builds one image
  per arch with an explicit `--platform`, asserts the built arch, pushes both
  arch tags, combines them into a multi-arch manifest list, and finishes with
  a credential-less `manifest inspect` (proves anonymous pull).
- Registry: `ghcr.io/abidals/openhack`. **ghcr packages start private** —
  after the first push set the package visibility to *public*
  (package page → Package settings → Danger Zone → Change visibility;
  there is no REST/GraphQL endpoint for it), otherwise Olares nodes cannot
  pull. Done for `2.1.1` on 2026-12-19.
- `spec.supportArch: [amd64, arm64]` matches the manifest list; the live node
  arch only needs to be one of them.
- Note: smoke-running the **amd64** image on an Apple Silicon host hits a
  known JavaScriptCore-under-emulation assertion. It is an emulator artifact;
  the official x64 release runs on real amd64 hardware (verified on the
  target node at deploy time).

## 7. Known limitations / future work

1. **Pentests need Docker inside the pod** (their sandbox + egress proxy).
   Not provided in v1: DinD on a managed cluster means privileged containers,
   which conflicts with the platform's root/privilege policy and with the
   "no leaks" goal. The dashboard detects the missing Docker and links to
   Docker's install page; source scans are fully functional.
   *Future option*: a dedicated DinD chart or an external engine host.
2. **No in-app auth** — by upstream design; the Olares entrance is the gate.
   If a future version adds its own login, revisit `authLevel` and the proxy.
3. **64 KB API body cap** — file transfer goes through Drive, not the UI.
4. **Single replica** (`strategy: Recreate`): hostPath userspace mounts must
   not be shared by two pods.
5. Screenshots in `assets/screenshots/` are official upstream product
   captures (fictional demo data). Replace with captures of your own running
   instance if you want instance-faithful gallery images.

## 8. Updating to a new OpenHack version

1. Bump in `docker/build.sh` invocation and `openhack/values.yaml`
   (`image.tag`), `Chart.yaml` (`version` + `appVersion`), and
   `OlaresManifest.yaml` (`metadata.version` = Chart version, `spec.versionName`).
2. `cd docker && ./build.sh <new-version>` (checksums + gate + push).
3. Set ghcr package visibility public if this is a first push under a new tag.
4. `olares-cli chart lint ./openhack` → `olares-cli chart package ./openhack`
   → `olares-cli market upload ./openhack-<ver>.tgz`
   → `olares-cli market upgrade openhack -s upload --version <chart-ver> --watch`.
5. The workspace on appData is version-agnostic file state; OpenHack keeps
   scan history across upgrades. If an upgrade misbehaves, uninstall without
   `--delete-data` and reinstall the previous chart version.

## 9. Repo layout

```
├── README.md               install + usage for end users
├── PLAN-OpenHack.md        this file
├── LICENSE                 packaging license (upstream app: AGPL-3.0-only)
├── assets/
│   ├── openhack-icon-256.png     Market/Desktop icon (256×256, from upstream SVG)
│   ├── openhack.svg              upstream icon source
│   ├── openhack-icon-src.svg     icon composition source
│   └── screenshots/              gallery images (promoteImage/featuredImage)
├── docker/
│   ├── Dockerfile          glibc base, uid 1000, release binary
│   └── build.sh            download → verify → build → push → anonymous check
└── openhack/               the Olares chart (folder name = app name)
    ├── Chart.yaml
    ├── OlaresManifest.yaml
    ├── values.yaml
    └── templates/
        ├── deployment.yaml
        ├── service.yaml
        └── configmap-proxy.yaml   nginx sidecar config
```

## 10. Verification record (v0.1.0 / app 2.1.1)

- `olares-cli chart lint ./openhack` → OK
- Image gate: checksums OK (x64+arm64); per-arch builds assert arch;
  arm64 smoke: container runs as `uid=1000(openhack)`,
  `/api/health` answers, foreign `Host` → 403 direct / 200 through the proxy,
  foreign `Origin` passes the proxy and reaches body validation.
- Multi-arch manifest + anonymous pull check via `docker/build.sh`.
- Deploy to the target instance exercised the full loop (see git history).
- Deployed 2026-12-19: `market install` reached `running`; pod 4/4 ready
  (app + proxy + two platform mesh sidecars), 0 restarts; the readiness probe
  (HTTP through the proxy) is green; dashboard startup logs present; entrance
  resolved with `authLevel: private`, `openMethod: window`.
- Gotcha seen once: the first install ended `downloadFailed` because the ghcr
  package was still private — the node's anonymous pull got `401 Unauthorized`
  at `ghcr.io/token`. Making the package public fixed it; expect this on any
  fresh registry account.
- Gotcha seen once (local machine, not the chart): a stale `osxkeychain`
  github.com credential can hijack `git push` even when a good PAT is passed
  via askpass; push with `git -c credential.helper= push …` to bypass it.