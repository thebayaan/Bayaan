# Proposal — automatic timestamps for uploaded recitations

**Status:** Proposal, 2026-10-30; revised 2026-10-31 with the owner decisions (section 12) and the prior art (section 2.1); revised again the same day from the owner's review comments: Hafs first, and a pilot on two surahs before the gold set (decisions 7 and 8). No code yet.
**Goal:** Every recitation that the ops console serves gets ayah timestamps and word timestamps for the follow-along feature. A pipeline makes them, and an independent check verifies them before the app can read them.
**Priority:** Accuracy and precision first. Cost and speed come second.

---

## 1. Summary

1. **Align against the exact text of the rewayah.** Use the DigitalKhatt word databases that the app already bundles for Hafs, Warsh, Qalun, al-Bazzi, Qunbul, al-Duri, al-Susi and Shu'bah. The highlight then refers to the same words that the Mushaf shows.
2. **Use three passes:** a pause segmenter, then a coarse match of text to audio (this finds repeats, skips and extra speech), then a fine CTC forced alignment. A last step moves each ayah start to the true speech onset.
3. **Verify with a second, independent model.** Cut each ayah from the audio and recognize it with a different model. Publish only when the two models agree and all checks pass. Send the rest to a person in the ops console.
4. **Measure, do not assume.** No public benchmark has women reciters or a rewayah other than Hafs. Build a small hand-labelled gold set from our own catalog first. Pick the models and the thresholds from the measurements on that set. **Start with Hafs, and prove the pipeline on two surahs before the gold set** (decisions 7 and 8, section 6.2).
5. **Publish through the paths that exist.** The app already reads `<timestamp CDN>/{rewayat_id}/{NNN}.json` (RFC-015) and gates on `has_timestamps` and `timestamps_surah_list`. Full Hafs surahs need no app change. Three app changes (section 8) are necessary for corrections, for non-Hafs partials and for exact highlight timing.
6. **Word-level from day one; the word highlight is a late decision.** The alignment is word-level by nature, so every file carries word segments from the first run. The ayah file is derived from them. Whether the app shows a word highlight is decided at the end of Phase 1, on the gold-set numbers (section 3).
7. **Reuse the prior art.** QUL's segment format and editor design, the Apache-2.0 MFA Hafs aligner, the MIT `quran-asr-tiny` aligner and the MIT segmenter are the starting points. Tilawa (Yazin's on-device recognizer) solves a different problem (section 2.1).

---

## 2. What exists today

| Fact | Where |
|---|---|
| Follow-along is ayah-level. The app reads `AyahTimestamp[]` (`surahNumber`, `ayahNumber`, `timestampFrom`, `timestampTo`, `durationMs`, all in ms). | `types/timestamps.ts`, `docs/features/ayah-timestamps.md` |
| The highlight switches on `timestampFrom` only. `binarySearchAyah` returns the last ayah with `from <= position`. A gap keeps the previous ayah lit. So **the ayah start is the value that matters.** | `utils/timestampUtils.ts:21` |
| The app reads the position every 200 ms. This adds 0–200 ms of lag (mean 100 ms) to every switch. | `hooks/useAyahTracker.ts:27` |
| Only one Qariah reciter has timings: Zaynab Talha, 114 surahs, bundled in the JS bundle (958 KB). They came from an archived source. In all 114 surahs the last ayah has a placeholder length of exactly 10,000 ms. | `assets/data/timings/index.ts` |
| Qariah sets its own timestamp CDN base in `.env.local` (`EXPO_PUBLIC_TIMESTAMP_CDN_BASE`). No catalog rewayah sets `has_timestamps` today. | `config/branding.js:123` |
| The app caches timings in SQLite by (rewayah, surah) and never fetches them again. A corrected file does not reach a device that already has the old one. | `services/timestamps/TimestampService.ts`, `TimestampDatabaseService.ts` |
| For a non-Hafs reciter, the app infers the verse numbering from the entry count. A partial surah (not numbered 1..n) gets no follow-along. | `utils/timestampNumbering.ts:125` |
| The ops console keeps every upload as a version and copies the served version to the key that the app plays. A partial is a declared ayah range. | `qariah-ops-console/functions/_lib/audio-keys.ts`, `.../audio/upload-complete.ts` |

**Catalog scope (bundled `assets/data/catalog.json`):** 68 reciters, 79 rewayat, 1,595 surah files, of which 329 are partials (an ayah range).

| Rewayah | Rewayat | Reference text in the app |
|---|---|---|
| Hafs | 42 | Yes |
| Warsh | 21 | Yes |
| Qalun | 5 | Yes |
| al-Susi, Shu'bah (2 each); al-Duri, al-Bazzi (1 each) | 6 | Yes |
| al-Kisa'i, Khalaf 'an Hamza (1 each) | 2 | **No** — out of scope until a text exists |
| English, Spanish, Russian translation | 3 | Out of scope — a different problem (two languages) |

### 2.1 Prior art (outside the repo)

Checked 2026-10-31. Every item is Hafs-only unless the row says otherwise. None covers women reciters.

| Project | What it is | Licence | What we take |
|---|---|---|---|
| **QUL** (Tarteel, `qul.tarteel.ai`) | Word segments for 59 of 133 listed recitations, in the quran.com format (`segments: [[word, start_ms, end_ms], …]`, `timestamp_from`, `timestamp_to`). Two browser tools fix segments by hand: "Surah Audio Segments" and "Ayah Audio Segments". An "Audio Segmentations" tool shows statistics, plays the live highlight and flags missing or misaligned words. | CMS code MIT; data terms not stated | The file format for word segments. The editor and the validation tool as the design of our Timings tab. |
| **`cpfair/quran-align`** (2017) | The word aligner behind many quran.com timings (PocketSphinx). Mean deviation about 73 ms, standard deviation 139 ms, on six recordings. | MIT | A baseline number. Ayah-by-ayah audio only. |
| **Quran-Lab `mfa-quran-hafs`** | A Montreal Forced Aligner acoustic model for Hafs: about 110 h of training audio, its own 20,967-entry dictionary, MFA 3.4. Phone-boundary jitter 10–20 ms median against signal landmarks. Finds that QUL word starts are about 245 ms early against the physical onset. Does not model a pause inside an ayah; 5% of mujawwad speech uncovered. | **Apache-2.0** | The primary candidate aligner for Hafs. The confirmation of our onset rule (section 3): agreement with quran.com or QUL is not a precision measure. |
| **Tilawa** (Yazin, `yazinsai/tilawa`, 345 stars) | An on-device recognizer for live recitation: 16 kHz audio in, `surah:ayah` and a word cursor out. A streaming Zipformer2-CTC phoneme model (66 MB int8; 251 tajweed-phoneme tokens; 40 ms output frames) feeds a dynamic-programming word tracker. Web, Node and React Native through ONNX runtime; Core ML for iOS 18+. A correction mode flags a skipped ayah, a substitution and an omission. Self-reported: phoneme error rate 3.59%; browser real-time factor 0.1. | Code MIT. Default model, vocabulary and corpus **NPL-1.2**: no charge for the model or any feature it powers. FastConformer path MIT / CC-BY-4.0. | **Not the core of this pipeline.** It answers "which word is the reciter on now" for a live microphone. It does not refine onsets, it has no reported timing precision, and its output is at 40 ms frames. It is Hafs only. The NPL-1.2 licence blocks a commercial reuse of the open-source pipeline (decision 5). Two uses remain: its FastConformer weights (CC-BY-4.0) as a verifier candidate, and the whole engine for a later "recite along" feature (the Sprint 49 "Follow my recitation" beta is that feature). |
| **Quran-Lab `zipformer_p-arabic-v3`** | The base model of Tilawa: 65.5 M parameters, streaming, ONNX and Core ML. Its card says duration grading must come from forced alignment, not from the emitted symbols. | **NPL-1.2** | Same as Tilawa. |
| **`quranlab/quran-audio`** (dataset) | Audio for 15 qiraat and riwayat, Warsh included, with word timing for 44 recordings: 11 from `quran-align`, 33 by forced alignment with an Arabic wav2vec2 model. States about 1% alignment artifacts. Carries a `numbering_divergence_risk` flag for Warsh. | Timing CC-BY; audio mixed | A second check set with Warsh audio. An artifact rate to beat. |
| **`its3li/quran-word-timings`** | One reciter, 114 surahs, 77,429 words. Method: Whisper (Quran fine-tune) finds the ayah; a wav2vec2 letter model at 20 ms places each letter; stretches with no letters are heard again for repeats; 2.9% of words carry a flag. A blind test of 101 disputed words chose it over quran.com 90 to 8. | CC0 | Confirms the shape of our pipeline (locate, then letters, then repeats, then flags). The rule "flag an unsure word, do not hide it". |
| **Tadabur** (2026 paper) | 1,400 h, 600 reciters, word timestamps from WhisperX. The authors write that the word timestamps are not always precise. Only verse coverage was measured. | CC BY-NC 4.0 | Confirms that Whisper timestamps are not precise enough. Not used. |
| **`quranic-phonemizer`** (QUD) | Grapheme-to-phoneme for **Hafs and Warsh**, with the waqf and ibtida' transformations. | Check the repository LICENSE | The Warsh route, if a phoneme model wins the Phase 0 bake-off. |
| QUD alignment benchmark, `recitations-segmenter`, `quran-word-align` | See sections 4.3, 6.1 and 6.4. | MIT | Already in the plan. |

Three conclusions:

1. **Nobody publishes a verified timing pipeline for women reciters or for Warsh.** The gold set (section 6) stays necessary.
2. **The format question is settled.** Word segments go in the quran.com/QUL triplet form. QUL's tools and its3li's files use it, and the app's reader accepts extra fields.
3. **Commercial-safe candidates exist for every role** (Apache-2.0 MFA, MIT `quran-asr-tiny`, CC-BY-4.0 FastConformer, MIT segmenter). The NC models stay out of the default path (decision 3).

---

## 3. Targets

Two different properties. Each gets its own number.

- **Accuracy** — the highlight is on the correct ayah. A *gross error* is an ayah start that is wrong by more than 500 ms, or on the wrong word.
- **Precision** — how close a correct ayah start is to the true speech onset.

| Metric | Target (confirm in Phase 0) |
|---|---|
| Gross errors in published files | 0 |
| Verifier recall on injected faults (section 5.3) | ≥ 99% |
| Ayah start error after a pause (waqf): median / P95 | ≤ 30 ms / ≤ 100 ms |
| Ayah start error with no pause (wasl): P95 | ≤ 150 ms |
| W1: word starts inside the "not noticed" window, from 125 ms early to 45 ms late, after the app's fixed lead | ≥ 95% |
| W2: word starts inside the "acceptable" window, from 185 ms early to 90 ms late, after the same lead | ≥ 99.5% |
| W3: word starts more than 250 ms wrong, or on the wrong word, with no verifier flag | 0 |
| W4: words with a verifier flag (more means too much review work) | ≤ 2% |
| W5: labelled word starts in each group, from two labellers | ≥ 2,000 |
| Failures in the spot check of auto-approved surahs | < 1% |

**The word-highlight gate (new numbers, 2026-10-31; the owner asked for new ones in the review):** the app ships a word highlight for a group only when W1 to W5 pass on the gold set at the Phase 1 exit. A group is one rewayah and one recording type (studio, old, live). If a group fails, it keeps the ayah highlight, and the word segments stay in its files for a later attempt.

- **Why the windows are not symmetric.** The windows are the detection and acceptability limits for sound and picture out of step (ITU-R BT.1359). People notice a picture that is 45 ms late, but a picture that is early only at 125 ms. A highlight is a picture, so it may be early by more than it may be late.
- **The lead.** The app applies one fixed lead for each platform (section 8.3), so that the error falls inside the window. The data keeps the true onset (the rule below). Phase 0 measures the lead together with the decoder offset (section 6.5).
- **Why the old numbers changed.** The old gate (95% within 100 ms, 99.5% within 250 ms) was symmetric. It let 5% of words light up to 100 ms late, and people notice 45 ms. It also did not count unflagged wrong words or set a sample size.
- **Why 2,000 words.** With 2,000 labelled starts and 0 gross errors, the true rate is below 0.15% (95% confidence). With fewer words, a pass can be chance.
- **A limit of the source.** ITU-R BT.1359 measures lip-sync on television, not a text highlight. The pilot (section 6.2) checks the windows: the labeller also marks each word highlight that looks early or late in a replay with the lead applied.

**Rule for the data:** a file holds the true onset. If the app must switch a little before the voice, the app applies that offset. The data does not. The Quran-Lab MFA card measured QUL word starts about 245 ms before the physical onset, so agreement with QUL or quran.com is not a precision measure. The gold set labels the physical onset.

The 200 ms poll in the app is larger than the precision target. Section 8 item 3 removes that lag. Without it, data better than about 50 ms does not show on screen.

---

## 4. Pipeline

```
ops console: a version is served
        │  job: reciter, rewayah id, surah, version id, range
        ▼
job list (Cloudflare Queue) ──► alignment worker (the Mac, Phases 0–3; a GPU container later), pinned models
                        1 prepare    decode the exact version bytes, sha256, audio facts
                        2 text       rewayah words + optional parts (isti'adha, basmala, takbir)
                        3 segment    pause segmenter, 20 ms frames
                        4 match      recognize each segment, align to the text → repeats, skips, extra speech
                        5 align      CTC forced alignment per window, garbage token between words
                        6 refine     move each ayah start to the speech onset (5 ms resolution)
                        7 verify     independent checks (section 5) → approved | review | rejected
        ▼
R2 staging ──► ops console "Timings" tab (the ops team reviews flags)
        ▼
publish: {NNN}.json (ayat + word segments) + {NNN}.meta.json, then catalog coverage via mutateCatalog
```

### 4.1 Prepare

- Download the **version key**, not the served key. The job then refers to exact bytes. Record the sha256 of the bytes.
- Decode to 16 kHz mono with ffmpeg for the models. Keep the time base of the original file.
- Record the audio facts: CBR or VBR, a Xing/LAME header and its seek table, the encoder delay, and the duration.
  - An MP3 decoder that ignores the encoder delay moves every time by about 25–50 ms. The pipeline must use the same rule as the players on the devices. Phase 0 measures this on both platforms.
  - A VBR file with no seek table can seek to the wrong place on Android. That breaks tap-to-seek, not the linear highlight. Flag such files. The fix is a lossless remux that adds the table, as a new version.

### 4.2 Reference text

- Read the words of the rewayah from `data/mushaf/digitalkhatt/dk_words_<rewayah>.db` (Hafs: `digital-khatt-v2.db`). These words use the Hafs verse slots. `RewayahVerseMapService` gives the rewayah numbering.
- For a partial, use only the declared range, plus one ayah on each side as a guard.
- Add the optional parts as optional tokens: isti'adha, the basmala (not for surah 9; it is ayah 1 of al-Fatiha in Hafs only), takbir, and the closing phrase. The aligner can skip an optional token.

### 4.3 Segment

Run `recitations-segmenter` (MIT, Wav2Vec2-BERT, 20 ms frames). It splits a recitation at its pauses. A long surah (al-Baqarah is about 2 hours) then becomes short windows, and the fine alignment stays inside memory. Known limit: it marks a sakt as a full stop. Step 4 tolerates that.

### 4.4 Match (coarse)

Recognize each segment with the primary acoustic model. Align the recognized letters to the reference text with a local sequence alignment (the "tasmee'" method). This step finds:

- **Repeats.** A reciter goes back and recites words again. This is frequent in mujawwad and in live recordings.
- **Skips.** An ayah in the declared range that the audio does not contain.
- **Extra speech.** Isti'adha, takbir, audience, a teacher, a correction.
- **A wrong file.** The audio is a different surah or a different range than the catalog says.

### 4.5 Align (fine)

For each matched window, run a forced alignment against the exact words, with a garbage token allowed between words. The output is a start and an end for each recited word. Two aligner types compete in Phase 0: CTC Viterbi (20 ms frames; `quran-asr-tiny`, FastConformer) and HMM-GMM (10 ms frames; the Quran-Lab MFA Hafs model). The MFA model is the favourite for Hafs: its phone boundaries sit 10–20 ms from the signal landmarks. It cannot align Warsh.

### 4.6 Refine the ayah starts

CTC boundaries can be one or two frames early or late. Most ayah starts follow a pause. For each ayah start, search from −200 ms to +100 ms for the speech onset (energy and spectral flux, 5 ms hop), inside the pause that step 3 found. For a start with no pause (wasl), keep the CTC boundary and mark it `wasl`.

### 4.7 Rules for the ayah file

- One entry for each ayah, in order. `from(n)` = the onset of the first word of ayah n. `to(n)` = `from(n+1)`. This is the same convention as the Zaynab Talha file.
- `to` of the last ayah = the end of its last voiced sound. No placeholder length.
- A repeat that goes back into ayah n keeps ayah n lit until ayah n+1 starts. The word file keeps every recited word in time order, repeats included.
- Hafs al-Fatiha: the basmala is ayah 1. Other surahs: the basmala comes before `from(1)`, and the app shows no highlight there (current behavior).

---

## 5. Verification

The verifier must not trust the aligner. Each check uses a different signal.

### 5.1 Checks

| # | Check | Fails when |
|---|---|---|
| V1 | Structure | Entries are not in order, overlap, leave the audio duration, or miss an ayah of the declared range. |
| V2 | Content | Step 4 finds a different surah or range, a skipped ayah, or unexplained speech longer than 3 s. |
| V3 | Second model | Each ayah clip is recognized by a **different** model. The letter error rate against the expected ayah is above the threshold, or the clip matches the ayah shifted by one word better than the ayah itself. |
| V4 | Agreement | The start from the second model's own alignment differs from the primary start by more than 150 ms. |
| V5 | Onset | A non-wasl ayah start is not at a speech onset (sound on both sides of it). |
| V6 | Confidence | The minimum word CTC score is below the reciter's own 1st percentile. |
| V7 | Rate | An ayah length is more than 3 standard deviations from the reciter's rate (letters per second). |

**Result:** `approved` (all pass), `review` (only V4–V7 fail, with the list of ayat), or `rejected` (V1–V3 fail: a wrong file, a wrong range or a wrong rewayah). A rejected job tells the uploader what is wrong.

### 5.2 Review by the ops team (ops console "Timings" tab)

The owner chose the ops team as the reviewer, in the ops console (decision 1). The tab is Phase 2 work in `qariah-ops-console`.

- A waveform with one region for each ayah, and one marker for each word inside the open ayah. The flagged ayat and words are marked.
- Play from 1 s before a boundary. Drag a boundary. "Snap to onset" moves it to the nearest onset. Keyboard: play, previous flag, next flag, accept.
- An edit makes a new timing revision and an audit entry (the reviewer's identity goes to the private audit log only).
- Design source: QUL's "Surah Audio Segments" editor and its "Audio Segmentations" validation page (section 2.1). QUL's CMS is a Rails application, so the console gets its own small editor with the same functions, not a port.
- **A rewayah reader.** A flagged Warsh, Qalun or other non-Hafs file needs a reviewer who reads that rewayah. The queue marks such a job `needs rewayah reader`. Hafs comes first (decision 7), so the owner names that person before Phase 4 starts (section 12).

### 5.3 Prove the verifier

- **Injected faults.** Take correct files from the gold set. Shift one start by a word, by 300 ms and by 1 s; remove an ayah; swap the surah; change the declared range; use the text of the wrong rewayah. The verifier must catch ≥ 99%. Run this in CI for every pipeline change.
- **Spot check.** A person checks 5 random starts in 1 of every 10 auto-approved surahs. This gives a measured failure rate in production. If it goes above 1%, stop auto-approval and tighten the thresholds.

---

## 6. Phase 0: pilot, gold set and model choice

### 6.1 Why

The public Quran alignment benchmark (QUD Technologies) has 16 recordings and 12 reciters. All are men and all are Hafs. Its ground truth edges are about 50–100 ms. The model figures in published projects are agreement with Quran.com timings, which are not exact. None of this tells us the error on a woman's voice, on Warsh, or on a 1920s recording. Only our own labels can.

### 6.2 Pilot: two surahs first (decision 8)

Prove the pipeline end to end on two Hafs surahs before anybody labels the full gold set.

- **Surahs:** an-Naba (78, 40 ayat, about 5 minutes) and Ya-Sin (36, 83 ayat, about 20 minutes). In the bundled catalog, 11 and 10 of the 42 Hafs rewayat have them as full files (count of 2026-10-31), and Zaynab Talha's legacy file covers both.
- **Recordings:** 5 Hafs rewayat × 2 surahs = 10 recordings, about 2 hours: Zaynab Talha, two studio recordings, one old or noisy recording, one live recording with repeats.
- **Labels:** one person labels every ayah start (about 600 marks) and the word starts in 5 ayat of each surah (about 500 marks). A second person checks a 20% sample.
- **Runs:** every candidate in section 6.4 runs on all 10 recordings and gives the same metric table as section 6.6. The audio audit (6.5) runs on the 10 files too.
- **Exit:** the owner reads the pilot table. The gold set starts only when the best aligner-verifier pair meets the ayah targets of section 3 on the pilot. If it does not, the pipeline changes first; nobody labels the gold set before that.
- **Size:** about one week of calendar time; the labels are 2–3 person-days.

### 6.3 Gold set (Hafs first, decision 7)

- About 25 Hafs recordings, 4–5 hours, from our catalog; the pilot recordings count. Include: studio recordings, old and noisy recordings, live or mujawwad recordings with repeats, partials, and short and long surahs.
- Warsh, Qalun and the other rewayat get their own gold-set recordings (about 15, 2–3 hours) before Phase 4 starts, not now.
- Two people label every ayah start, and word starts on a subset of at least 2,000 words in each group (W5, section 3), in the same review tool. A difference of more than 100 ms goes to a third person. The agreement between the two people is the floor of what we can measure.
- Zaynab Talha's 114 surahs are a free check: compare the pipeline output with the legacy file, then listen at each large difference.

### 6.4 Candidates

Licence policy (decision 3): the default path uses only Apache-2.0, MIT and CC-BY models, so the pipeline can be open-sourced for any user (decision 5). A non-commercial model (NPL-1.2, CC BY-NC) may serve as the verifier only, and only when no permissive model reaches the targets. The meta file names every model, so a reader of the output can see which licence applies.

| Role | Candidate | Licence | Note |
|---|---|---|---|
| Segmenter | `obadx/recitation-segmenter-v2` | MIT | Quran-trained, 20 ms, about 3 GB of GPU memory; runs on the Mac CPU slower |
| Aligner A (Hafs) | Quran-Lab `mfa-quran-hafs` (MFA 3.4, HMM-GMM, 10 ms) | **Apache-2.0** | 10–20 ms median phone-boundary jitter; Hafs only; no pause inside an ayah, so step 3 must cut at pauses first |
| Aligner B (all rewayat) | `quran-asr-tiny` (Conformer-CTC, 16 M parameters), as in `quran-word-align` | MIT | Quran-trained on Hafs audio; aligns any letter text, so it is the Warsh candidate; runs on a CPU |
| Aligner C | FastConformer Arabic CTC (`fastconformer_full_mixed`, from Tilawa) | MIT / CC-BY-4.0 | Text CTC; a different family from A and B |
| Aligner D | A Wav2Vec2 Quran letter model (for example `rabah2026/wav2vec2-large-xlsr-53-arabic-quran`, used by `its3li`) or Quran Muaalem | **Licence to confirm** | 20 ms letter posteriors |
| Verifier only, if needed | Quran-Lab Zipformer phoneme model (Tilawa default) | **NPL-1.2** | A phoneme family, different from the letter models; non-commercial |
| Not used | MMS forced aligner (`mms-300m-1130`) | CC BY-NC 4.0 | Generic; a permissive Quran model beats it in every published comparison |
| Not used | Whisper / WhisperX timestamps | — | Too coarse; Tadabur confirms it |

The best model on the gold set becomes the primary aligner. A model from a **different family** becomes the verifier (V3, V4). Two models trained on the same data can make the same error, so they must differ. A likely pair: MFA (HMM-GMM) as the aligner and a CTC model as the verifier for Hafs; `quran-asr-tiny` as the aligner and FastConformer as the verifier for Warsh.

### 6.5 Audio audit

Read the header of every served file (an HTTP range request for the first bytes). Count VBR files with no seek table, and find the encoder delays. Measure the start offset on one iOS and one Android release build: play a file with a known click and compare the reported position.

### 6.6 Exit

A table: each candidate × each group of the gold set → median, P95, gross error rate. The owner then approves the models and the thresholds. The pilot (6.2) gives the same table first, on the 10 pilot recordings.

---

## 7. Output and publish

| Key (under the timestamp CDN base) | Content | Read by |
|---|---|---|
| `{rewayat_id}/{NNN}.json` | `AyahTimestamp[]`, the current contract, plus one new field for each entry: `segments: [[wordIndex, startMs, endMs], …]` in the quran.com/QUL form, every recited word in time order, repeats included | The app now (it ignores `segments`); the word highlight later |
| `{rewayat_id}/{NNN}.meta.json` | Audio sha256, version id, pipeline version, model ids, licences and hashes, metrics for each ayah and word, flags, review state | The ops console and audits |

- **One file, not two.** `TimestampFetchService` checks only the fields it reads, so `segments` passes through today. Al-Baqarah grows from about 30 KB to about 150 KB; the device caches it once. If Phase 1 finds a surah above 200 KB, split the words into `{NNN}.words.json`.
- **Do not name a person in a public key.** The reviewer's identity goes to the private audit log in `qariah-backups`, as for the catalog.
- **Catalog:** set `has_timestamps: true` and an **explicit** `timestamps_surah_list` through `mutateCatalog` (the four-key write). Never write an empty list: for the R2 path, an empty list means "all surahs".
- **A new version is served.** Remove that surah from `timestamps_surah_list` in the same catalog write, and queue a new job. The app then shows no highlight instead of a wrong one. Optional later: when the new version is the same performance re-encoded, find the offset by cross-correlation and carry the timings over, then verify again.
- **Zaynab Talha stays bundled (decision 4).** The pipeline still runs on her 114 surahs in Phase 0 (a free comparison) and in Phase 1. The verified output replaces `assets/data/timings/index.ts` in a normal app release, which removes the 10,000 ms placeholder on every last ayah. A move to R2 stays possible later with no pipeline change.

---

## 8. App changes

`TimestampFetchService`, `TimestampService` and `timestampNumbering` are upstream Bayaan files. Each change below needs the `upstream-first-refactor-check` skill and, probably, an RFC (hard rule #1). Bayaan has the same problems with its own mirror.

1. **Timing revision.** The catalog carries a revision for each covered surah. The SQLite cache stores it and fetches again when it changes. Without this, a correction never reaches a device that already cached the surah. **Until this ships, a file must be correct when it is first published.** That makes the review gate stricter in Phase 1.
2. **Explicit numbering.** The catalog or the meta file declares the numbering (Hafs slots or rewayah verses) and the first ayah. The app stops the inference from the entry count. This unlocks partials for every non-Hafs rewayah.
3. **Exact switch time.** Set a timer for the next known `from` instead of the 200 ms poll (or poll at 50 ms). This removes up to 200 ms of lag, which is larger than all of the alignment error. Apply one fixed lead for each platform, which Phase 0 measures (section 3, W1 and W2).
4. **Word highlight** from `segments`, if the gate in section 3 passes. It depends on 8.3: a 200 ms poll cannot follow two to three words per second. The Mushaf already lays out and draws each word on its own (`components/mushaf/skia/SkiaLine.tsx`, `wordInfos`), so this is a highlight-state change, not a layout change. The catalog enables it for each rewayah (`has_word_timestamps`), so a rewayah that fails the gate keeps the ayah highlight.

Known limit outside this work: Bluetooth output adds about 150–250 ms that the player position does not include.

---

## 9. Where it runs, and cost

**Decision 2: the Mac runs it, for Phases 0–3 and the backfill.** The owner's Mac has free cycles, and the models fit: MFA is a CPU program, and the CTC models are small (16 M to 120 M parameters). Nothing in the audio publish path waits for a timing job, so a delay of hours costs nothing.

- **Shape:** the pipeline is its own repository and a Python command-line program (`align <job>`), with pinned model revisions and weight hashes. The same program runs in a container. A move to a serverless GPU later is then a configuration change, not a rewrite. If that move comes, Modal is the recommendation: per-second billing, scale to zero, a Python-first API. RunPod serverless is the alternative.
- **Trigger:** the ops console writes a job to a Cloudflare Queue when a version is served. A `launchd` agent on the Mac polls the queue every 15 minutes, in the pipeline's own checkout (never a path inside `~/claude/qariah-v2`, by the standing rule), and posts a run-health line the way the daily tasks do. Run the backfill under `caffeinate`.
- **Known limits of the Mac, and the controls:** it sleeps (the queue keeps the job; a missed poll is visible in the run-health line); its scheduled tasks have failed silently before (the ops console shows "timings pending since" for each served version, so a stuck queue is visible to the ops team); one GPU-class job at a time (the segmenter needs about 3 GB; use the MPS backend or the CPU).
- **Not used:** GitHub Actions (no jobs until 2026-11-01, a 6-hour job limit, no GPU).
- **Speed and cost (estimate, Phase 0 measures it):** the catalog is about 400 hours of audio. The small CTC models run at a real-time factor of about 0.05 on an Apple Silicon CPU, so one pass takes about a day. Segmenter, aligner and verifier together: two to three days for the backfill, at no cost. A new upload (a surah of 15 minutes) takes a few minutes.
- **Repeatable:** the meta file records the pipeline version. A pipeline change runs the gold set and the injected faults first. It must not make any metric worse.
- **Open source (decision 5):** the repository holds no Qariah secret from the first commit (R2 access through environment variables; the ops console hook stays in the console repository). Licence MIT. The gold-set audio cannot be published (the reciters' rights), but the labels, the metric script and the injected-fault tests can. Publish only after the exit of Phase 4 (section 10).

---

## 10. Phases

| Phase | Content | App change | Exit |
|---|---|---|---|
| 0 | Pilot on two surahs (6.2), then the Hafs gold set, the model bake-off, the audio audit, the Zaynab comparison; all on the Mac | None | The pilot table, then the metric table; the owner approves the models and the thresholds |
| 1 | Worker, verifier, injected-fault tests; backfill full Hafs surahs (ayat + word segments); publish `approved` only; Zaynab's bundled file replaced | None | Hafs full surahs live; spot-check rate measured; **the word-highlight gate decided** (section 3) |
| 2 | Ops console Timings tab for the ops team, the serve trigger, the queue poll on the Mac; review queue for `review` jobs | None | A new upload gets timings with no manual step when it passes |
| 3 | RFCs and app changes 8.1–8.3 | Yes | Corrections reach devices; non-Hafs partials work; no poll lag |
| 4 | Warsh, Qalun and the other rewayat: their gold-set recordings and labels, a named rewayah reader, then the backfill, after their numbers pass | No (after Phase 3) | All rewayat with a reference text; a month of spot checks under 1% |
| 5 | Word highlight (8.4), for each rewayah that passed the gate | Yes | — |
| 6 | Open-source release of the pipeline (decision 5); offer to Bayaan | No | The README carries the gold-set numbers |

Phases 0 to 3 are Hafs only (decision 7). Phase 0 does not start the gold set before the pilot passes (decision 8). Phase 1 can publish full **non-Hafs** surahs too, but only when the count of entries is not ambiguous for the app's inference. Phase 3 removes that limit. Phase 5 can start before Phase 4 when Hafs alone passed the gate.

---

## 11. Risks

| Risk | Control |
|---|---|
| Models trained on men reciters do worse on women's voices | The gold set measures it; V3 and V4 catch it for each file |
| Text differences between rewayat | Align against the rewayah's own text; reject a file whose best match is a different rewayah |
| A device has old timings after a correction | App change 8.1; strict review until then |
| A new audio version makes the timings wrong | The serve step removes coverage in the same catalog write |
| The two models make the same error | Use different model families; injected-fault tests |
| A licence that forbids our use, or blocks the open-source release | Permissive models in the default path (Apache-2.0, MIT, CC-BY); an NC model only as the verifier, named in the meta file |
| Wrong decoder offset | Phase 0 measures the offset on both platforms |
| The Mac is asleep or its poll fails silently | The queue keeps the job; the ops console shows "timings pending since" for each served version; a run-health line for each poll |
| Word timings pass on Hafs studio audio and fail on old recordings | The gate is decided for each rewayah; a failed group keeps the ayah highlight |
| The pilot passes and the gold set fails on a group the pilot did not have | The gold set holds every group; the thresholds come from the gold set, not from the pilot |

---

## 12. Owner decisions

Taken 2026-10-31:

| # | Decision | Effect in this document |
|---|---|---|
| 1 | **The ops team reviews**, in the ops console. | Section 5.2: the Timings tab is Phase 2 work, with a `needs rewayah reader` flag. |
| 2 | **The Mac runs the pipeline.** | Section 9: a command-line program in its own repository, a queue poll under `launchd`, the backfill under `caffeinate`; the container is the later option (Modal). |
| 3 | **Non-commercial is acceptable, but prefer a commercial-safe licence.** | Section 6.4: permissive models in the default path; an NC model only as the verifier, and only if no permissive model reaches the targets. |
| 4 | **Zaynab Talha stays bundled.** | Section 7: the pipeline re-times her, and the verified file replaces the bundled one in an app release. |
| 5 | **Open-source the pipeline when it works; then offer it to Bayaan too.** | Sections 9 and 10: no secret in the repository from day one; MIT; the release is Phase 6, after a month of spot checks under 1%. |
| 6 | **Word-level if the accuracy supports it; decide late.** | Section 3: the gate; section 7: word segments in every file from the first run; section 8.4 and Phase 5. |
| 7 | **Hafs first** (review comment, 2026-10-31). | Sections 6.3 and 10: the gold set and Phases 0 to 3 are Hafs only; the other rewayat get their gold-set labels and a named reader before Phase 4. |
| 8 | **Prove it on one or two surahs before the full set** (review comment, 2026-10-31). | Section 6.2: a pilot on an-Naba and Ya-Sin with 5 Hafs rewayat, before any gold-set labelling. |

In the review of 2026-10-31 the owner approved the plan as a whole, the licence policy (3), the Mac (2) and the open-source release (5), and marked the word-highlight gate "Change". The owner then asked for new numbers, a merge and the start of the pilot. The new gate is W1 to W5 in section 3.

Still open:

1. **The rewayah reader.** Deferred by decision 7. Name the person on the ops team who reads Warsh and Qalun before Phase 4 starts. If nobody, a flagged non-Hafs file waits for a named outside reader.
2. **Tilawa.** Not for this pipeline (section 2.1). It fits a later "recite along" feature (the user recites; the app follows). Decide then, with its NPL-1.2 licence in view.

---

## Sources

- QUD Technologies, Quran Recitation Alignment Benchmark: https://github.com/QUD-Technologies/quran-alignment-benchmark (corpus: `docs/CORPUS.md`; tasks: `docs/TASKS.md`)
- `recitations-segmenter`: https://github.com/obadx/recitations-segmenter, model https://huggingface.co/obadx/recitation-segmenter-v2
- Quran Muaalem: https://obadx.github.io/quran-muaalem/en/muaalem/
- `quran-word-align` (quran-asr-tiny, agreement with Quran.com timings): https://github.com/voltarostudio/quran-word-align
- MMS forced aligner and `ctc-forced-aligner`: https://huggingface.co/MahmoudAshraf/mms-300m-1130-forced-aligner, https://github.com/MahmoudAshraf97/ctc-forced-aligner
- Whisper timestamps too coarse for alignment: https://github.com/Mahmoudmnb/quran-recitation-analysis
- QUL (Tarteel): timestamp tools https://qul.tarteel.ai/docs/timestamp, segment format https://qul.tarteel.ai/docs/with-segments, recitations https://qul.tarteel.ai/resources/recitation, CMS code https://github.com/TarteelAI/quranic-universal-library
- `cpfair/quran-align`: https://github.com/cpfair/quran-align
- Quran-Lab MFA Hafs acoustic model: https://huggingface.co/Quran-Lab/mfa-quran-hafs
- Tilawa (Yazin): https://tilawa.dev, https://github.com/yazinsai/tilawa (licence notes in `NOTICE.md`; the word tracker in `packages/core/src/recitation/`), the post https://x.com/yazins/status/2108073614545170558
- Quran-Lab Zipformer phoneme model: https://huggingface.co/Quran-Lab/zipformer_p-arabic-v3
- `quranlab/quran-audio` dataset: https://huggingface.co/datasets/quranlab/quran-audio
- `its3li/quran-word-timings`: https://github.com/its3li/quran-word-timings
- Tadabur: https://arxiv.org/abs/2604.18932, https://github.com/fherran/tadabur
- `quranic-phonemizer` (QUD): https://pypi.org/project/quranic-phonemizer/, https://github.com/QUD-Technologies/quranic-phonemizer
- ITU-R BT.1359-1, relative timing of sound and vision for broadcasting (detection +45 ms / −125 ms, acceptability +90 ms / −185 ms): https://www.itu.int/rec/R-REC-BT.1359
