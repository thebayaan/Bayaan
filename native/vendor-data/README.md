<!-- @ai-generated -->
# Data the native apps keep a copy of

The native apps take their databases and texts from the React Native app's `data/` folder. These five files were
removed there on 26 December 2026, with the Quran Foundation integration (pull request 641), and the native apps
still read them:

| File | What the native apps do with it |
| --- | --- |
| `data/mushaf/digitalkhatt/digital-khatt-15-lines.db` | The line layout of the 604-page Madani and IndoPak Mushaf |
| `data/mushaf/qcf/qpc-mushaf-layout.db`, `qpc-quran-script.db` | The QCF layouts and their text |
| `data/SaheehInternational.translation-with-footnote-tags.json` | The bundled Saheeh International translation |
| `data/ibn-kathir-tafseer-compact.json` | The bundled tafseer of Ibn Kathir |

They are byte for byte the files of commit `c03d3070a`. `scripts/sync-assets.sh` and the two staging scripts use a
file from the React Native folder when it is there and the copy here when it is not.

The React Native app now ships Clear Quran as its only bundled translation and downloads Saheeh International
from the Quran Foundation. The native apps cannot download from there yet, so they still bundle it. Whether they
may go on doing so is a decision for the owner.
