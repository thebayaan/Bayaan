# `assets/branding/` — Qariah brand artwork

This directory holds every image referenced by `config/branding.js`. Replacing
a file here is the only thing the design team needs to do to swap Qariah's
brand artwork — `app.config.ts` reads paths from `config/branding.js`, so no
code changes are required to ship a redesign.

## Status — production artwork (Sprint 10)

The PNGs in this directory are **Qariah brand artwork**, generated from the
master logo at `_source/qariah-logo-short.png` (a 1024² PNG with transparent
background). They replaced the inherited Bayaan placeholders in the Sprint-10
brand-artwork rollout (see `DIVERGENCE_LEDGER.md`, "placeholder artwork → real"
row).

The master source files (`_source/qariah-logo-short.png`,
`_source/qariah-logo-full.jpeg`) live in `_source/` — the leading underscore
keeps them out of any glob-based Expo asset registration. They ship in git but
not in the app bundle.

## Brand colors

These are encoded both in `config/branding.js` (splash + adaptive bg) and in
the PNG variants themselves. Keep them in sync when iterating:

| Color | Hex | Used for |
|---|---|---|
| Qariah Teal | `#2f5059` | Q ring + book + tab on the logo; iOS dark icon bg; splash dark bg |
| Qariah Sage | `#a4bba9` | Inner circle on the logo; iOS light icon bg; splash light bg; Android adaptive bg |

## Files

| File | Used by | Treatment |
|---|---|---|
| `icon.png` | iOS asset catalog (legacy primary) | Logo on Sage `#a4bba9`, 1024² opaque |
| `ios-light.png` | iOS 18+ icon (light) | Same as `icon.png` |
| `ios-dark.png` | iOS 18+ icon (dark) | **Inverted-color** logo (sage Q + teal interior) on Teal `#2f5059` bg, 1024² opaque |
| `ios-tinted.png` | iOS 18+ icon (tinted) | White silhouette on transparent — system applies user's tint color at runtime |
| `adaptive-icon.png` | Android adaptive icon foreground | Logo on transparent, scaled to 62% of canvas so it survives any mask shape (circle / squircle / rounded square). Composited at runtime against `androidAdaptive.backgroundColor` = Sage. |
| `notification_icon.png` | Android notification icon | **Q outline + mushaf** silhouette — Android strips color to alpha-only, so we drop the sage interior (becomes transparent) and convert the dark-teal Q ring, tab, and mushaf to white. The mushaf detail survives at status-bar scale; it grounds the icon as Qariah's even when monochrome. White-on-transparent. |
| `splash-icon.png` | Splash logo (light mode) | Logo on transparent, centered in 1200² canvas. Sits on Sage `backgroundColor`. |
| `splash-icon-dark.png` | Splash logo (dark mode) | Inverted-color logo on transparent, centered in 1200² canvas. Sits on Teal `backgroundColorDark`. |

## Regenerating

If `_source/qariah-logo-short.png` changes, regenerate the 8 variants with:

```bash
SRC=assets/branding/_source/qariah-logo-short.png
OUT=assets/branding
TMP=/tmp/qariah-icon-build
mkdir -p "$TMP"

# Intermediates: inverted logo + Q-only silhouette
magick "$SRC" -fuzz 18% \
  -fill '#ff00ff' -opaque '#2f5059' \
  -fill '#2f5059' -opaque '#a4bba9' \
  -fill '#a4bba9' -opaque '#ff00ff' \
  "$TMP/logo-inverted.png"

magick "$SRC" -fuzz 18% -transparent '#a4bba9' \
  -channel RGB -evaluate set 100% +channel \
  "$TMP/q-with-mushaf-white.png"

# 1+2. iOS legacy + light: logo on Sage
magick "$SRC" -resize 560x560 -background '#a4bba9' -gravity center -extent 1024x1024 -alpha off "$OUT/icon.png"
cp "$OUT/icon.png" "$OUT/ios-light.png"

# 3. iOS dark: inverted logo on Teal
magick "$TMP/logo-inverted.png" -resize 560x560 -background '#2f5059' -gravity center -extent 1024x1024 -alpha off "$OUT/ios-dark.png"

# 4. iOS tinted: white silhouette
magick "$SRC" -resize 560x560 -background transparent -gravity center -extent 1024x1024 \
  -channel RGB -evaluate set 100% +channel "$OUT/ios-tinted.png"

# 5. Android adaptive: 70% scale, transparent
magick "$SRC" -resize 720x720 -background transparent -gravity center -extent 1024x1024 "$OUT/adaptive-icon.png"

# 6+7. Splash light/dark: 50% scale, transparent
magick "$SRC" -resize 600x600 -background transparent -gravity center -extent 1200x1200 "$OUT/splash-icon.png"
magick "$TMP/logo-inverted.png" -resize 600x600 -background transparent -gravity center -extent 1200x1200 "$OUT/splash-icon-dark.png"

# 8. Android notification: Q outline + mushaf, white-on-transparent
magick "$TMP/q-with-mushaf-white.png" -resize 870x870 -background transparent -gravity center -extent 1024x1024 "$OUT/notification_icon.png"
```

The recipe is also baked into the rollout PR's commit message for archaeology.

Splash screen background colors are configured in `config/branding.js`
(`assets.splash.backgroundColor` / `backgroundColorDark`), not in the PNGs
themselves.
