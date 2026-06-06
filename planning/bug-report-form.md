# Qariah — Bug Report Form (shareable)

A clean, user-facing questionnaire to send to testers. Two formats below: a
**copy-paste version** (WhatsApp / email) and a **Google Form field list**.
Source/rationale lives in `planning/user-feedback-triage-2026-06.md`; this file
is the version meant to go *to users* — no internal jargon.

> Why the first few fields matter: device model + OS version + app build number
> + roughly when it happened are exactly what let us find your crash in our
> error-tracking and fix it faster. The app build number is in
> **Settings → About** (tap the version).

---

## A. Copy-paste version (WhatsApp / email / DM)

```
Thanks for helping test Qariah 🌿 To help us fix this fast, could you fill in
what you can? (Even a few of these helps.)

1. Phone model:            (e.g. Samsung Galaxy S25 Ultra, iPhone 15 Pro)
2. Android/iOS version:    (e.g. Android 14, iOS 26.5)
3. App build number:       (Settings → About → tap the version, e.g. 3.1.8 (1271))
4. When did it happen?:     (date + rough time, and your timezone)
5. Where did you get the app?: (Play Store / TestFlight / sent-to-me APK)

6. What happened?
7. What did you expect to happen instead?
8. Step-by-step, how can we make it happen again?
9. Which reciter + surah (+ ayah) were you on, if any?
10. Does it happen every time, sometimes, or just once?
11. Were you on Wi-Fi, mobile data, or offline?
12. A screenshot or (even better) a screen recording — please attach if you can 🙏
```

---

## B. Google Form field list

Build a Form with these questions (▢ = short text, ◉ = multiple choice, ⬚ = long text, 📎 = file upload):

| # | Question | Type | Notes |
|---|---|---|---|
| 1 | Phone model | ▢ short text | required |
| 2 | Android / iOS version | ▢ short text | required |
| 3 | App build number (Settings → About) | ▢ short text | required |
| 4 | When did it happen? (date, time, timezone) | ▢ short text | required |
| 5 | Where did you install the app? | ◉ Play Store / TestFlight / Sent-to-me APK | required |
| 6 | What happened? | ⬚ long text | required |
| 7 | What did you expect instead? | ⬚ long text | |
| 8 | Steps to reproduce | ⬚ long text | |
| 9 | Reciter + surah (+ ayah) involved | ▢ short text | |
| 10 | How often? | ◉ Every time / Sometimes / Just once | |
| 11 | Connection | ◉ Wi-Fi / Mobile data / Offline | |
| 12 | Screenshot or screen recording | 📎 file upload | encourage recordings |

---

## C. Optional follow-ups by bug type

If the report is about… ask one extra:

- **App won't open / stuck on the logo** → Does it hang forever or eventually open? Does force-stop + reopen help? Were you online or offline? A screen recording of the launch is gold.
- **Audio stops / restarts** → Was the app in front, or in the background / screen off? Is battery optimization on for Qariah (Settings → Battery)?
- **Wrong ayah / scroll position / Mushaf** → First time you opened that surah, or every time? "Regular mushaf" or the translations view?
- **Wrong reciter name / player** → Which reciter did you start with, then switch to? Does the *audio* match the name shown? Does reopening the player fix it?
- **Missing reciter / wrong info** → Exact reciter name + spelling, and where you expected to see them.
