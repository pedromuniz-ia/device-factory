# PoC runbook and evidence (WSL2, 2026-12-18)

Host: Samsung 550XDA laptop, Windows 10 19045, Intel i3-1115G4 (2C/4T), 12 GB RAM, 256 GB SSD (C: ~95% used), Intel UHD iGPU.
WSL2 Ubuntu: custom kernel `6.18.58.1-microsoft-standard-WSL2+` (`C:\Users\Pedro Muniz\wsl-kernel\bzImage`), 4 vCPU, ~5.8 GB RAM, `/dev/binderfs` mounted, Docker 29 with containerd snapshotter.

## First-time setup on this host

```powershell
# 1. Keep WSL2 alive (Windows 10 has no vmIdleTimeout) and docker enabled
wsl -u root bash -lc "systemctl enable --now docker"
copy scripts\windows\wsl-keepalive.vbs "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\"
wsl -e sleep infinity   # or run the vbs
```

```bash
# 2. Repo lives in WSL home (not /mnt/c)
cp -r "/mnt/c/Users/Pedro Muniz/Projects/device-factory" ~/device-factory
cd ~/device-factory

# 3. Create an instance (Android 15 image with libndk + LiteGApps)
./scripts/device new lab-1 --profile s22
sleep 60

# 4. Template volume for cheap reset (do it once, on a configured, stopped instance)
./scripts/device stop lab-1
docker volume create df-template-data
docker run --rm --network none -v df-lab-1-data:/src:ro -v df-template-data:/dst \
  busybox:1.36 sh -c 'rm -rf /dst/* && cp -a /src/. /dst/'
./scripts/device start lab-1
```

## Screen mirroring (from Windows)

```powershell
$sc = "C:\path\to\scrcpy-win64-v5.1"
& "$sc\adb.exe" connect 127.0.0.1:6555
& "$sc\scrcpy.exe" -s 127.0.0.1:6555 --no-audio --force-adb-forward --no-clipboard-autosync
```

Adb gotcha: ONLY ONE adb server may hold the TCP connection to `127.0.0.1:6555`.
If the Windows adb is connected and a WSL adb also connects, the device flips to `offline`
(`adb.exe: device offline`, `Could not forward port 27183`). Use Windows adb for scrcpy and
run `adb kill-server` in WSL before switching sides. The `painel-contas` service in WSL uses
adb on ports 5555+ only, so it does not touch 6555.

## Evidence collected

| Check | Result |
|---|---|
| `sys.boot_completed` | `1` after ~60 s |
| `ro.product.model` / `ro.product.brand` | `SM-S901B` / `samsung` |
| `ro.build.fingerprint` | `samsung/r0qxxx/r0q:13/TP1A.220624.014/S901BXXU2CVH9:user/release-keys` (see note) |
| `ro.build.version.sdk` / release | `35` / `15` |
| `wm size` / `wm density` | `1080x2340` / `420` |
| `ro.serialno` | `df-lab-1` |
| `ro.dalvik.vm.native.bridge` | `libndk_translation.so` (needed explicit override on x86_64) |
| GMS packages | `com.google.android.gms`, `com.android.vending`, `com.google.android.gsf` (LiteGApps in image) |
| TikTok | `adb install -r tiktok.apk` Success; launched `NewUserJourneyActivity` -> `I18nSignUpActivityWithNoAnimation` (login screen in pt-BR), pid alive, screenshot rendered |
| scrcpy 5.1 | mirrors and accepts input with `--no-audio --force-adb-forward --no-clipboard-autosync` |
| Restart persistence | `pm list packages` keeps TikTok after stop/start |
| Template reset | `device reset lab-1` -> boot=1, S22 props, packages from template, identity files dropped |

Note: Android 15 system with a fingerprint that says `:13/` is inconsistent; the handoff's
fixed Android 13 fingerprint was kept. A coherent Android 15 S22 fingerprint (One UI 7) and
Samsung launcher/icons are the next cosmetic step, not done.

## Problems hit and fixes (in order)

1. C: drive at 0 bytes free -> WSL ext4 I/O errors, `docker pull` digest mismatch
   (`unexpected commit digest`), truncated files, container `Exited 255`.
   Fix: clean `%LOCALAPPDATA%\Temp` (kept the `opencode` folder).
2. `redroid/redroid:13.0.0-latest` pull failed on the containerd content store; PoC used the
   already local `erstt/redroid:15.0.0_ndk_litegapps_AVD` (Android 15). Decision: stay on 15.
3. TikTok crashed with `UnsatisfiedLinkError ... libnxreword.so is for EM_AARCH64`:
   the image set `ro.dalvik.vm.native.bridge=libnb.so` but only `libndk_translation.so`
   exists. Fix: `scripts/lib.sh` passes `libndk_translation.so` + `ro.enable.native.bridge.exec=1`
   on x86_64 hosts, plus `androidboot.use_memfd=true`.
4. `device reset` deleted `/data/misc/keystore`; lock settings then crash-loop with
   `SP protector key is missing`. Fix: keep keystore; delete only SSAID, persistent_properties,
   accounts DBs, GMS/GSF data.
5. WSL2 idle shutdown on Windows 10 killed dockerd/containers -> port refused. Fix: keepalive
   script, `systemctl enable docker`, `--restart unless-stopped` on containers.
6. Two adb servers (Windows + WSL) fighting -> see adb gotcha.
7. scrcpy audio: no opus encoder -> `--no-audio`; reverse tunnel fails -> `--force-adb-forward`.
8. `androidboot.redroid_gpu_mode=host` (Mesa) made SurfaceFlinger restart-loop on this kernel.
   Default stays `guest` (SwiftShader); `REDROID_GPU_MODE=host` can override.

## Performance reality on this laptop

- One instance under SwiftShader: ~800% CPU during activity (4 threads saturated), ~1.7 GB RAM;
  idle after boot is lighter. Usable for one device, laggy to operate by scrcpy.
- Scaling to 6-8 devices needs a bigger Linux host (2 GB RAM per instance), not this laptop.

## Verdict (Pedro, 2026-12-18)

For 1-3 identities the DIY farm does not beat VMOS cloud at US$5.99/instance/month on
time-to-value; no VPS to be bought now. Keep this PoC parked (costs nothing). Revisit if the
operation goes above ~5-6 simultaneously active profiles, where a 32 GB VPS (~US$25/mo)
beats VMOS pricing.
