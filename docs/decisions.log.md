# Decisions log

| Date (UTC) | Decision | Rationale | Status |
|---|---|---|---|
| 2026-12-17 | Runtime redroid in Docker | High fidelity, high density, low cost | closed |
| 2026-12-18 | Android 15 (SDK 35) instead of 13, image `erstt/redroid:15.0.0_ndk_litegapps_AVD` | Android 13 pull failed on full disk; Android 15 image already local with libndk + LiteGApps and proven working (TikTok, GMS, S22 props) on WSL2 | closed (Pedro, 2026-12-18) |
| 2026-12-17 | arm64 + libndk translation, Android 13 (SDK 33) | TikTok is arm64; covers TikTok/IG requirements | closed |
| 2026-12-17 | GApps pico arm64 required | GMS mandatory | closed |
| 2026-12-17 | Device profile Galaxy S22 (SM-S901B), 1080x2340, dpi 420 | consistent identity surface | closed |
| 2026-12-17 | Per-instance egress container (gluetun/WireGuard or dedicated SOCKS5) | no shared IP | closed |
| 2026-12-17 | Static proxy per identity; rotating only on new account creation | mid-session IP change is a signal | closed |
| 2026-12-17 | One named volume per instance; reset = restore from clean template | no cross-instance state leakage | closed |
| 2026-12-17 | Control via scrcpy + ADB TCP; automation uiautomator2 or Appium | visual + scriptable | closed |
| 2026-12-17 | Accepted limit: Play Integrity / Key Attestation reads container as virtual | hardware-signed key not simulable | accepted |
