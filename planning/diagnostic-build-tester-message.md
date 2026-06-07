# Diagnostic build — tester WhatsApp messages

Paired with the flag-gated catch-all diagnostic APK (branch `diag/boot-freeze`,
build 1279, prelive env, `EXPO_PUBLIC_DIAGNOSTIC_MODE=true`). Send Message 1
to gather context; send Message 2 together with the APK file.

The build auto-reports to Sentry: cold-start phase it stalled in (`boot_step`),
JS-thread stalls (`diagnostic-js-stall`), native ANRs, and device tier
(RAM / free storage / model) — so the answers below + the build together pin
down which freeze class it is.

---

## Message 1 — questions (send first)

> Assalamu alaykum 🙏 Thank you for flagging that the app freezes for you — I
> really want to get it fixed, and your phone is exactly the kind we need to
> test on. Could you help me with a few quick questions?
>
> 1. When it freezes — does it get stuck on the opening logo / loading screen
>    and never opens? Or does it open fine and then freeze later (on a certain
>    screen, or when you tap something)? If it's a certain screen, which one?
>
> 2. Does it happen *every* time you open the app, or only sometimes?
>
> 3. When it freezes, does the app close by itself — or does it just stay frozen
>    until you force-close it?
>
> 4. What phone do you have (model + Android version), and roughly how much free
>    storage is left on it?
>
> 5. Are you signed in with a Qariah account, or just using it without signing
>    in? And does it freeze right after you install, or after you've used it for
>    a bit?
>
> 6. Are you usually on wifi / mobile data when it freezes, or sometimes
>    offline?
>
> No rush — even partial answers help a lot. JazakAllah khair 🤍

---

## Message 2 — send with the APK file attached

> I'm also sending you a special version of the app 👇 It looks exactly the
> same, but it quietly records what's happening when it freezes so we can see
> precisely where it gets stuck.
>
> To install:
> 1. Download the file I sent.
> 2. Tap it to install — your phone may ask you to "allow installing from this
>    source"; just allow it. It replaces your current Qariah app (your data
>    stays).
> 3. Open it and use it normally. If it freezes, please try to make it freeze
>    2–3 times, then force-close it as you normally would.
>
> That's it — it sends me the diagnostics automatically. Thank you so much 🙏

---

## Notes for us (don't send)

- If their installed app has a **higher** versionCode than 1279, Android blocks
  the install as a downgrade — have them uninstall first, or (if they're
  technical) `adb install -r -d`.
- Build is **prelive** env (matches the public-beta they likely have). If it
  turns out they're on the **prod Play store** build, rebuild off `qariah-main`
  with the same flag for an env-faithful repro.
- After they reproduce, filter Sentry by tag `diagnostic_build:true` (also
  `ram_tier`, `scope:cold-start`, `scope:diagnostic`).
