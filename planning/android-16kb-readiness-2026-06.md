# Android 15+ 16 KB page-size readiness audit — 2026-06-12 (S34.3)

**Verdict: ✅ READY. All 32 `arm64-v8a` native libs are 16 KB-aligned. No action needed. 16 KB misalignment is RULED OUT as a cause of the #140 One UI 7 / Android 15 boot-hang.**

## Why this matters

Android 15+ can run with a 16 KB memory-page size (vs the historical 4 KB). A native `.so` whose `PT_LOAD` segments are aligned to only 4 KB (`0x1000`) cannot be `mmap`'d on a 16 KB-page kernel → the loader fails → the app crashes/hangs at launch on those devices. Our fleet is moving onto exactly these OS versions (PostHog: Android 15 ≈ 3 %, Android 16 ≈ 8 % and growing), and #140 is a boot-hang cluster on One UI 7 / Android 15–16 — so 16 KB was a *candidate* explanation worth ruling in or out.

## Method (static, no device — "the API problem")

- Source: the shipped release APK `qariah-3.1.8-1303-bootgate-c5ddce2.apk`. The S34.0 upstream merge added only a JS devDependency (`@aws-sdk/client-s3`) — **no native deps changed** — so this APK's `.so` set is byte-identical to what the sprint tree builds. (Caveat: not a fresh sprint-tree build; native-lib-equivalent.)
- Tool: NDK 27.1.12297006 `llvm-readelf -l`, min `PT_LOAD` segment `Align` per lib.
- Pass criterion: every `LOAD` segment aligned to ≥ `0x4000` (16384 = 16 KB).
- Command:
  ```bash
  READELF=~/Library/Android/sdk/ndk/27.1.12297006/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-readelf
  unzip -o -q <apk> 'lib/arm64-v8a/*.so' -d /tmp/s34-16kb
  for so in /tmp/s34-16kb/lib/arm64-v8a/*.so; do
    "$READELF" -l "$so" | awk '$1=="LOAD"{print $NF}' | sort | head -1   # min LOAD align
  done
  ```

## Result — 32 / 32 PASS

Every `arm64-v8a` lib reports min `LOAD` align `0x4000` (16 KB):

`libNitroMmkv` · `libNitroModules` · `libanimation-decoder-gif` · `libappmodules` · `libavif_android` · `libc++_shared` · `libdatastore_shared_counter` · `libexpo-modules-core` · `libexpo-sqlite` · `libexpo-updates` · `libfbjni` · `libgesturehandler` · `libgifimage` · `libhermestooling` · `libhermesvm` · `libimagepipeline` · `libjsi` · `libmmkv` · `libnative-filters` · `libnative-imagetranscoder` · `libreact_codegen_RNCSlider` · `libreact_codegen_rnscreens` · `libreact_codegen_rnsvg` · `libreact_codegen_safeareacontext` · `libreactnative` · `libreanimated` · `librnscreens` · `librnskia` · `libsentry-android` · `libsentry` · `libstatic-webp` · `libworklets`

— including the usual 16 KB-laggards (Hermes, Skia/`librnskia`, Reanimated, RN core). **Zero 4 KB-aligned libs.** Expo SDK 55 + AGP + NDK 27 align to 16 KB by default, and every third-party prebuilt in our dependency set has caught up.

## Field corroboration (stronger than the static check)

PostHog shows **active v2 users on Android 15 (6) and Android 16 (16)** in the last 28 days. Those are 16 KB-page-capable devices that **successfully launch and use v2** — if any bundled lib were 4 KB-aligned, the loader would fail on them and they couldn't be active. So 16 KB readiness is confirmed both statically *and* in production.

## Implications

- **No build change needed.** v2 is 16 KB-ready today.
- **#140 (One UI 7 boot-hang): 16 KB misalignment ELIMINATED as a cause.** The boot-hang is something else (the field signal points at the `appInitializer` non-critical batch on OEM-throttled devices — see the cold-start analysis + S34.1 timing probe; or an OEM-specific issue to repro on the A35 / Samsung RTL).
- **No 32-bit caveat that matters:** the 16 KB-page requirement applies to 64-bit (`arm64-v8a`); `armeabi-v7a` (32-bit) devices don't use 16 KB pages, so they're out of scope. (Our sideload APK ships arm64 + armeabi-v7a per B4; the Play AAB splits per-ABI.)

## Re-run trigger

Re-audit only when a native dependency or the AGP/NDK toolchain is bumped (those are the only things that can regress lib alignment). Otherwise this stands.
