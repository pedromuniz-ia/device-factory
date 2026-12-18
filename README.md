# device-factory

Self-hosted "VMOS": N isolated Android instances in Docker (redroid), each with a Galaxy S22 profile, its own egress, scrcpy display and cheap reset.

See [HANDOFF.md](HANDOFF.md) for context/decisions, [docs/poc-runbook.md](docs/poc-runbook.md) for the tested runbook, evidence and gotchas, [docs/research-tags.md](docs/research-tags.md) for verified tags/kernel/GApps notes and [docs/review-task-d.md](docs/review-task-d.md) for the review findings.

Status: **PoC done and parked** (2026-12-18). Decision: Android 15. Verdict for the current
volume (1-3 identities): use VMOS cloud at US$5.99/instance/month, not a VPS. Revisit this
project if the operation exceeds ~5-6 simultaneously active profiles.

## This machine: WSL2 (tested 2026-12-18)

Host: WSL2 Ubuntu, kernel `6.18.58.1-microsoft-standard-WSL2+` (custom `wsl-kernel/bzImage`), x86_64, 4 vCPU, ~5.8 GB RAM, `/dev/binderfs` mounted. Docker uses the containerd snapshotter. C: on Windows MUST have free space: at 0 bytes free the WSL disk returned I/O errors (pull digest mismatch, truncated files, container exit 255).

Working PoC image: `erstt/redroid:15.0.0_ndk_litegapps_AVD` (Android 15, libndk + LiteGApps), because `redroid/redroid:13.0.0-latest` failed to pull during the disk-full episode. On this image pass `ro.dalvik.vm.native.bridge=libndk_translation.so` — the image's own `libnb.so` prop is wrong (this is already done by `scripts/lib.sh` on x86_64 hosts, together with `ro.enable.native.bridge.exec=1` and `androidboot.use_memfd=true`).

Template volume: `df-template-data` (cloned from a configured `lab-1`). `scripts/device reset` clones it and deletes SSAID, persistent_properties, accounts DBs and GMS/GSF data. Do NOT delete `/data/misc/keystore` alone: lock settings keep a synthetic password key there (`SP protector key is missing` boot loop).

scrcpy on this setup needs `--no-audio --force-adb-forward --no-clipboard-autosync` (reverse tunnel fails over WSL2 TCP adb; no opus encoder). Run on Windows: `scrcpy.exe -s 127.0.0.1:6555 --no-audio --force-adb-forward --no-clipboard-autosync` (WSL publishes 127.0.0.1 ports to Windows).

## Host prerequisites (Ubuntu, Linux)

- Kernel 5.10+ with binderfs, 4 KB pages (`getconf PAGESIZE` == 4096).
- `apt install linux-modules-extra-$(uname -r)` then `modprobe binder_linux devices="binder,hwbinder,vndbinder"`; `lsmod | grep binder`.
- `mkdir -p /dev/binderfs && mount -t binder binder /dev/binderfs` (if not auto-mounted).
- Docker, `adb`, `scrcpy`.
- Image: `erstt/redroid:15.0.0_ndk_litegapps_AVD` (Android 15, libndk + LiteGApps; default). Alternatives: `redroid/redroid:15.0.0_64only-latest` (no GApps) or `redroid/redroid:13.0.0-latest` (amd64, libndk) / `13.0.0_64only-latest` (arm64). Override with `REDROID_IMAGE`.
- GApps: MindTheGapps 13.0.0 arm64 layered on the image (see research notes); boot with `ro.setupwizard.mode=DISABLED`.
- Clean template volume `df-template-data`: boot one instance, finish GMS setup, stop it, then `docker run --rm -v <instance-volume>:/src:ro -v df-template-data:/dst busybox:1.36 cp -a /src/. /dst/`.

## Usage

```bash
scripts/device new lab-1 --profile s22 [--proxy socks5://...]
scripts/device start lab-1 | stop lab-1
scripts/device screen lab-1          # adb connect + scrcpy -s 127.0.0.1:<port>
scripts/device reset lab-1           # recreate volume from df-template-data + new identity files
scripts/device destroy lab-1
scripts/device list
```

State lives in `state/<name>.env` (flat `KEY=VALUE`, readable by Docker Compose via `--env-file`). ADB ports start at 6555 and are bound to `127.0.0.1`.

Compose alternative (same state file, external volume/network from `device new`):

```bash
docker compose --env-file state/lab-1.env -f compose/docker-compose.base.yml up -d
```

VPN/gluetun: copy `net/gluetun.env.example` to `net/gluetun-<name>.env`, uncomment the `gluetun` service and the redroid `network_mode`/`depends_on`/DNS comment in the compose file.

## Known gaps (Phase 2)

- `--proxy` is stored as metadata only; no per-instance egress container is wired by `scripts/device` yet.
- VPN mode in compose is manual (comments), not a separate override file; DNS-through-tunnel (`androidboot.redroid_net_dns1=127.0.0.1`) must be uncommented.
- No warm-up script (scroll/follow/like with jitter) yet.
- `ro.serialno` is `df-<name>` (derived from instance name); replace with a stored random serial if correlation matters.
- Stale `state/.lock` after SIGKILL blocks commands until removed.
