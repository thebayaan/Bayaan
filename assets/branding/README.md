# `assets/branding/` — Qariah brand artwork

This directory holds every image referenced by `config/branding.ts`. Replacing
a file here is the only thing the design team needs to do to swap Qariah's
brand artwork — `app.config.ts` reads paths from `config/branding.ts`, so no
code changes are required to ship a redesign.

## Status — placeholder artwork (Sprint 0)

The PNGs in this directory are **inherited copies of Bayaan's icon and splash
artwork**, used verbatim as placeholders so iOS + Android builds succeed end-to-end
during Sprint 0 boot-gate verification. They will be replaced with Qariah-specific
artwork before launch (tracked in `DIVERGENCE_LEDGER.md`).

## Files

| File | Used by | Notes |
|---|---|---|
| `icon.png` | iOS asset catalog (legacy primary) | Square 1024×1024 |
| `ios-dark.png` | iOS 18+ icon (dark) | Single-channel + alpha |
| `ios-light.png` | iOS 18+ icon (light) | Standard color |
| `ios-tinted.png` | iOS 18+ icon (tinted) | Single-channel + alpha |
| `adaptive-icon.png` | Android adaptive icon foreground | 1024×1024, transparent edges |
| `notification_icon.png` | Android notification icon | White-on-transparent, monochrome |
| `splash-icon.png` | Splash logo (light mode) | Centered, transparent background |
| `splash-icon-dark.png` | Splash logo (dark mode) | Centered, transparent background |

Splash screen background colors are configured in `config/branding.ts`
(`assets.splash.backgroundColor` / `backgroundColorDark`), not in the PNGs
themselves.
