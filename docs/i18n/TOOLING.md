<!-- @ai-generated -->

# Localization Tooling (Zero-Crowdin Engine)

Bayaan ships a Git-native, zero-TMS localization toolkit designed to scale to 40+ languages today and plug into Crowdin (or Weblate) later with zero rework.

## Architecture & Source of Truth

| Artifact | Path | Purpose |
|---|---|---|
| Master Islamic Glossary (JSON) | `i18n/glossary/bayaan-glossary.json` | 32 canonical Islamic/Quranic terms (`ar` + `en` + Wave 1 `id`, `ur`, `tr`, `fr`, `bn`, `ms`), policy rules, and machine-checkable `forbiddenTerms` traps. |
| Crowdin / TBX Glossary CSV | `i18n/glossary/bayaan-glossary.csv` | Exportable CSV synced with `bayaan-glossary.json` for direct Crowdin Glossary import. |
| Key Disambiguation & Budgets | `i18n/context/metadata.json` | Context notes for ambiguous/single-word keys (`Rev`, `Resume`, `Salah`, `Loop`, `None`, `Root`, `Readings`, `Theme`, `Free`, etc.) and hard compact-UI `maxLength` budgets. |
| Strict Automated QA Validator | `scripts/i18n/qa-check.ts` | Blocking CI gate (`npm run i18n:qa`) covering every locale folder under `i18n/locales/`. |
| Dual-Source Incremental AI CLI | `scripts/i18n/translate.ts` | Incremental `en` + `ar` AI translator (`npm run i18n:translate`) with SHA-256 hash diffing and QA self-healing retries. |
| Crowdin Ready Template | `crowdin.yml.example` | Drop-in Crowdin config when enabling community proofreading later. |

## Strict QA Gate (`npm run i18n:qa`)

Runs in `.github/workflows/i18n.yml` on every push and PR, automatically covering `en`, `ar`, and every newly added locale directory under `i18n/locales/`.

```bash
# Validate all locales present in i18n/locales/
npm run i18n:qa

# Validate specific locale(s)
npm run i18n:qa -- --lang id,ur,tr,fr,bn,ms

# Machine-readable JSON output or strict warning mode
npm run i18n:qa -- --json --strict-warnings

# Guard against accidental writes to sacred paths
npm run i18n:qa -- --check-sacred-paths i18n/locales/ar/common.json,data/adhkar.json
```

### Enforced Checks

1. **100% Key Coverage & Integrity**: No missing namespace files, invalid JSON, missing keys, extra keys, or empty strings.
2. **Exact `{{var}}` Placeholder Parity**: Verifies variable sets match `en` and catches malformed braces (`{count}` instead of `{{count}}`, unclosed `{{`).
3. **Exact Rich-Text Tag Parity**: Verifies balanced `<brand>...</brand>` (and any future `<Trans>` tags) match `en` 1:1.
4. **Dynamic CLDR Plural Validation (`Intl.PluralRules`)**: Enforces exact required categories and forbids extraneous suffixes for any locale (`id`/`ms` = `[other]`, `ur`/`tr`/`bn` = `[one, other]`, `fr`/`es` = `[one, many, other]`, `ru`/`pl` = `[one, few, many, other]`, `ar` = all 6).
5. **Islamic Glossary Trap Bans**: Hard-fails critical mistranslations from `bayaan-glossary.json` (e.g., `"Ayah"` in `id`/`ms` which means *Father*; `"party"`/`"partai"`/`"parti"` for `Hizb`; `"bab"`/`"chapitre"`/`"bölüm"` for `Surah`), safely stripping `{{...}}` placeholders first so `{{ayah}}` never false-positives.
6. **Compact UI Length Budgets & Runaway Warning**: Hard-fails overflow on fixed-width chrome (`common:tabs.*` ≤ 14, `sort.*` ≤ 8, `settings:themePicker.*` ≤ 10, `common:actions.*` ≤ 18 with `showMore`/`showLess` ≤ 24 and `hideSidebar`/`showSidebar` ≤ 28) and warns on runaway length `> max(2.4 × en, en + 24)`.
7. **LLM Artifact & Untranslated Detection**: Hard-fails markdown fences, `TODO`/`FIXME`/`UNTRANSLATED`, and `"Translation:"` preambles; warns on multi-word verbatim English copies.
8. **RTL / BiDi Sanity**: For RTL locales (`ar`, `ur`, `fa`, `ps`, `ku`, `ug`, `dv`, etc.), hard-fails deprecated BiDi controls (`\u202A`–`\u202E`), unbalanced Unicode isolates (`\u2066`–`\u2068` / `\u2069`), and unbalanced parentheses/brackets/guillemets.

## Incremental Dual-Source Translator CLI (`npm run i18n:translate`)

Translates any ISO/BCP-47 locale using **both** `en` and human-authored gold-standard `ar`, matched glossary rules, `metadata.json` context, and exact CLDR plural targets.

```bash
# Preview batch plan + token & USD cost estimates (no API key needed)
npm run i18n:translate -- --lang id,ur,tr,fr,bn,ms --dry-run

# Translate incrementally (auto-detects GEMINI_API_KEY, ANTHROPIC_API_KEY, or OPENAI_API_KEY)
GEMINI_API_KEY=... npm run i18n:translate -- --lang id,ms

# Pick a specific provider or model
ANTHROPIC_API_KEY=... npm run i18n:translate -- --lang fr --provider anthropic
OPENAI_API_KEY=... npm run i18n:translate -- --lang tr --provider openai --model gpt-4.1

# Record hashes for already human-translated locales so future releases only translate deltas
npm run i18n:translate -- --lang id,ur,tr,fr,bn,ms --sync-hashes
```

### Guardrails

- **Incremental Hash Diffing**: Stores per-locale SHA-256 hashes of `(en, ar, context)` in `i18n/.translation-hashes.json`, skipping unchanged complete keys on subsequent runs.
- **Self-Healing QA Loop**: Validates every translated batch through `qa-check.ts` and automatically retries failing batches with the exact QA error diff before writing any file.
- **Sacred-Path Protection**: Hard-refuses to translate `en` or `ar`, and refuses writes to `data/**`, `assets/data/**`, `i18n/locales/ar/**`, `targets/widgets/ayat.json`, and `targets/widgets/surahs.json`.

## Plugging Into Crowdin Later

Because canonical locale JSONs (`i18n/locales/`), glossary (`i18n/glossary/bayaan-glossary.csv`), context metadata (`i18n/context/metadata.json`), and QA gate (`scripts/i18n/qa-check.ts`) all live in Git, enabling Crowdin later is a drop-in copy of `crowdin.yml.example` → `crowdin.yml` with zero file reorganization.
