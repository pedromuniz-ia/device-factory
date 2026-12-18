# TASK B — redroid tags / GApps / kernel / boot props

Researched 2026-12-17. (`gemini-api` was skipped: prepaid credits depleted — HTTP 402.)

## 1. redroid image tag for Android 13 + arm64 + libndk

- Docker Hub `redroid/redroid` Android 13 tags: `13.0.0-latest` and `13.0.0_64only-latest` (plus pinned date builds `13.0.0-240527`, `13.0.0_64only-240527`). No `-libndk`-suffixed tag exists for 13 — both `latest` tags are multi-arch `linux/amd64` + `linux/arm64`. https://hub.docker.com/r/redroid/redroid/tags
- `redroid-doc`: "Published redroid images already got libndk_translation included" (native bridge prebuilt, `zhouziyang/libndk_translation`). https://github.com/remote-android/redroid-doc#native-bridge-support
- Correction to the handoff assumption: there is no `13.0.0_64only-libndk-latest` tag. Default should be `redroid/redroid:13.0.0_64only-latest` on an arm64 host, or `redroid/redroid:13.0.0-latest` on amd64 (needs libndk translation).
- libndk translation is an x86_64-host feature only; on arm64 hosts `arm64-v8a` APKs run natively (`_64only` = no 32-bit ARM, no Mesa Intel/AMD Vulkan). https://github.com/holtdroid/holtdroid-redroid
- Caveat (2026, third-party): `libndk_translation` for API 33 is pinned at `x86_64-33_r15`; r16+ ships no translation. Later redroid-doc versions may drop libndk from some tags — verify `ro.ndk_translation.version` inside the image before relying on it. https://github.com/holtdroid/holtdroid-redroid
- 32-bit/64-bit caveat: `13.0.0_64only-latest` runs only `arm64-v8a` on arm64; use plain `13.0.0-latest` if 32-bit ARM libs are needed.

## 2. GApps (MindTheGapps arm64, Android 13)

- Package: MindTheGapps 13.0.0 arm64 — https://github.com/MindTheGapps/13.0.0-arm64/releases/latest (also listed by LineageOS wiki as the Android 13 ARM64 package: https://wiki.lineageos.org/gapps)
- Method A (image layering, simplest, community-confirmed): build a thin Dockerfile that fetches the MindTheGapps zip, unzips it, and `COPY`s `system/` (and `product/` if present in the zipped tree) onto `/system/` of `redroid/redroid:13.0.0-latest`; then boot with `ro.setupwizard.mode=DISABLED` to skip the GMS setup wizard. https://github.com/remote-android/redroid-doc/issues/887#issuecomment-3546169392
- Method B: `ayasa520/redroid-script` with `-mtg` (MindTheGapps), supports Android 12–14 and `_64only` variants. https://github.com/ayasa520/redroid-script (docs: https://deepwiki.com/ayasa520/redroid-script/4.1-google-apps-packages)
- Method C (heavy, AOSP build from source): `android-builder-docker`, MindTheGapps branch revision `tau` for Android 13, add `$(call inherit-product, vendor/gapps/arm64/arm64-vendor.mk)` to `device/redroid/redroid_arm64/device.mk`; skip the `Patch GApps files` section for Android 13 (it was for Android 12). https://github.com/remote-android/redroid-doc/blob/master/android-builder-docker/README.md and https://github.com/remote-android/redroid-doc/issues/717
- OpenGApps pico is effectively Android 11-only; for Android 13 use MindTheGapps (or LiteGapps `-lg`). https://deepwiki.com/ayasa520/redroid-script/4.1-google-apps-packages
- After first boot, grant Play Services / Play Store permissions (System settings → Apps → show system apps → enable permissions) — reported needed on redroid GApps setups. https://ivonblog.com/en-us/posts/redroid-android-docker

## 3. Host kernel requirements (Ubuntu)

- Minimum: kernel 5.0+ for binderfs (`CONFIG_ANDROID_BINDERFS`), 5.10+ recommended; Ubuntu 22.04 (5.15) and 24.04 (6.8) ship `binder_linux` in `linux-modules-extra-$(uname -r)`. https://github.com/remote-android/redroid-doc#getting-started and https://github.com/fullstacksolutiondev/redroid-arm64-notes
- Install + load: `apt install linux-modules-extra-$(uname -r)` then `modprobe binder_linux devices="binder,hwbinder,vndbinder"`. https://github.com/remote-android/redroid-doc#getting-started
- Verify: `lsmod | grep binder`; binderfs mount `mkdir -p /dev/binderfs && mount -t binder binder /dev/binderfs && ls /dev/binderfs` (expect `binder-control`, `binder`, `hwbinder`, `vndbinder`). https://github.com/fullstacksolutiondev/redroid-arm64-notes
- `ashmem_linux`: `modprobe ashmem_linux` is in the official quickstart; Android 13 uses memfd so ashmem is legacy/optional. https://github.com/remote-android/redroid-doc#getting-started
- Page size must be 4096 (`getconf PAGESIZE`) — ARM64 hosts with 16K/64K pages fail. https://github.com/fullstacksolutiondev/redroid-arm64-notes
- Kernel config check (if building your own): `CONFIG_ANDROID_BINDER_IPC=y`, `CONFIG_ANDROID_BINDERFS=y`, `CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`.
- Docker must be `--privileged` (or specific caps + binder device mounts), and `/data` must be a writable volume. https://github.com/remote-android/redroid-doc

## 4. Boot parameters / props / ADB

- Display & DPI are kernel cmdline args after the image name: `androidboot.redroid_width=1080`, `androidboot.redroid_height=2340`, `androidboot.redroid_dpi=420`, plus `androidboot.redroid_fps=60`. https://github.com/remote-android/redroid-doc#configuration (Docker Hub overview)
- GPU mode: `androidboot.redroid_gpu_mode=host` (host GPU via Mesa, Intel/AMD) or `guest` (software rendering). https://ivonblog.com/en-us/posts/redroid-android-docker
- Custom props are passed the same way as bare `ro.*` / `persist.*` arguments after the image name (e.g. `ro.product.model=SM-S901B`, `ro.product.brand=samsung`, `ro.product.manufacturer=samsung`, `ro.product.device=r0q`, `ro.product.name=r0qxxx`, `ro.build.fingerprint=...`, `ro.product.locale=pt-BR`, `persist.sys.timezone=America/Sao_Paulo`, `ro.setupwizard.mode=DISABLED`). https://github.com/remote-android/redroid-doc/blob/master/android-builder-docker/README.md (entrypoint example)
- libndk-related props (amd64 host only): `ro.product.cpu.abilist0`, `ro.enable.native.bridge.exec=1`, `ro.dalvik.vm.native.bridge=libndk_translation.so`. https://ivonblog.com/en-us/posts/redroid-android-docker
- ADB is exposed on container port `5555` (`-p 127.0.0.1:<hostport>:5555` recommended, never public); connect with `adb connect localhost:<hostport>`; screen with `scrcpy -s localhost:<hostport>`. https://github.com/remote-android/redroid-doc#getting-started

## 5. arm64 vs x86_64 notes

- arm64 host: no translation needed, `_64only` image; binderfs + privileged still required.
- x86_64 host: `13.0.0-latest` + libndk translation baked in; Mesa for Intel/AMD GPU (`androidboot.redroid_gpu_mode=host`), Nvidia not recommended. https://ivonblog.com/en-us/posts/redroid-android-docker

## Unknowns / to verify on the target host

- Whether the target Linux host is arm64 or amd64 (the handoff says arm64 + libndk, which is contradictory: libndk is only meaningful on amd64). Check with `uname -m` before choosing the image tag.
- Exact contents/hash of the MindTheGapps 13.0.0 arm64 release zip (system/ vs product/) — inspect before layering.
- Docker Hub tags page shows `13.0.0_64only-latest` last pushed ~2 years ago (240527); confirm the image still boots on the target kernel.
