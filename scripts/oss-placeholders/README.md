# OSS placeholder data

These files are injected by `scripts/publish-to-public.sh` over the real
catalog/fallback/timestamp data when building the public mirror
(`Qariah/mobile-app`). The real data is kept only in the private workspace
and on Qariah storage; the public tree ships these placeholders so it builds
and runs without revealing any storage-origin paths.

- `catalog.json`          -> `assets/data/catalog.json`
- `reciters-fallback.json` -> `data/reciters-fallback.json`
- `timestampManifest.json` -> `data/timestampManifest.json` + `assets/data/timestampManifest.json`

A fork should replace these with its own catalog and set
`EXPO_PUBLIC_CATALOG_URL` (see `.env.example`).
