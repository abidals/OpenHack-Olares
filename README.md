# OpenHack for Olares

[OpenHack](https://github.com/openhackai/OpenHack) — the open-source AI
security scanner — packaged as an Olares app. It reviews your source code and
runs authorized pentests against web apps you are allowed to test, and shows
every finding with evidence, validation and a proof of concept in a browser
dashboard.

This repository contains the **Olares chart** and the **container image build**
for it. The image runs the official OpenHack release binary (v2.1.1) unmodified;
all integration happens at the chart level.

- Upstream: <https://github.com/openhackai/OpenHack> · <https://openhack.com>
- Upstream license: **AGPL-3.0-only** (the embedded binary keeps its license;
  source and build instructions live upstream)
- Chart/packaging license: see [LICENSE](LICENSE)

## What you get on Olares

- One tap from the Desktop opens the OpenHack dashboard in a browser tab
  (behind your Olares sign-in — the app has no login page of its own).
- Scan history, findings, notes and configuration persist in the app's
  private storage on your instance and survive updates.
- Projects to scan live in your Drive under `Home/OpenHack/`: upload code with
  the Files app, then point OpenHack at the folder from the dashboard.
- Bring your own AI: OpenAI, Anthropic, Morph, or any OpenAI-compatible
  endpoint — including **your Olares Router / local models** (Settings →
  Provider → custom endpoint).
- No telemetry leaves the instance; the in-app updater is disabled (updates
  are delivered as chart/image upgrades).

## Install

Requirements: an Olares instance **≥ 1.12.6** and the
[Olares CLI](https://www.olares.com/docs/developer/install/cli-olares-cli)
signed in (`olares-cli profile login`).

**Option A — release package (easiest).** Download `openhack-0.1.0.tgz` from
[Releases → v0.1.0](https://github.com/abidals/OpenHack-Olares/releases/tag/v0.1.0),
then upload it to your own instance's store and install:

```bash
olares-cli market upload openhack-0.1.0.tgz
olares-cli market install openhack -s upload --watch
```

**Option B — from source.**

```bash
git clone https://github.com/abidals/OpenHack-Olares.git
cd OpenHack-Olares

olares-cli chart package ./openhack          # builds openhack-0.1.0.tgz
olares-cli market upload ./openhack-0.1.0.tgz
olares-cli market install openhack -s upload --watch
```

The container image (`ghcr.io/abidals/openhack`) is public and multi-arch
(amd64 + arm64); your node pulls it anonymously.

> Updating later: bump the version per `PLAN-OpenHack.md` §8, then
> `market upgrade openhack -s upload --version <chart-version>`.

## First run

1. Open **OpenHack** from the Desktop.
2. **Settings → Provider**: connect an AI provider. For local/instance models
   add a custom OpenAI-compatible endpoint (your Olares Router gateway URL and
   a Router API key). Scans require a model with tool calling.
3. Put a project in `Home/OpenHack/` (Files app → upload) and start a scan
   from the dashboard, or type its path in the folder browser.

Notes:

- **Pentests** (attacker-style testing of a running web app) require Docker
  inside the app, which this chart intentionally does not provide; the source
  scanner is fully functional. See `PLAN-OpenHack.md` §7.
- OpenHack reads project code but never executes it; source excerpts are sent
  only to the AI provider you configure.

## Build the image yourself

```bash
cd docker
./build.sh 2.1.1        # downloads + checksum-verifies the release, builds
                        # amd64+arm64, pushes, verifies anonymous pull
```

Requires Docker with buildx and a registry login able to push
(`ghcr.io` needs a **classic** personal access token with `write:packages`;
set the new package's visibility to *public* after the first push).

## Repository layout

See `PLAN-OpenHack.md` §9 — chart in `openhack/`, image build in `docker/`,
icon and gallery in `assets/`.