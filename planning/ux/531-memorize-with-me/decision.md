# Decision — 531-memorize-with-me

Artifact: https://claude.ai/artifact/8m57xcKk93qhcRjbsQnkJx (published 2026-11-06)
Reply: "B, but make it just the memorize with me row. Let them find other people to listen to by going to the other existing rows" (the owner, in chat, 2026-11-06)
Chosen: B — the "Memorize with me" chip beside "Follow Along" on every reciter card and row; the Listen tab gets one new row, "Memorize with me".
Changes asked: the Listen tab gets no other new row. "Listen with me" has no row, no badge and no string. The existing rows ("Browse by Rewaya", "Browse by Country", the rest of `homeRowConfig`) stay as they are; a user finds the other qariahs there. The B cells already show this, so no cell changed.
Approved cells: mocks/B-light-a10s.png, mocks/B-dark-a10s.png, mocks/B-light-iphone.png, mocks/B-dark-iphone.png, mocks/B-rtl-a10s.png (the Listen tab), mocks/B-light-a10s-grid.png (Browse Reciters), mocks/B-light-a10s-list.png (the reciter list)
Implementation task: not yet scheduled (Sprint 52 scope gate; the task line gets `**Mock:** planning/ux/531-memorize-with-me/decision.md (option B)`)

Strings for the implementation (the `qariah` namespace): "Memorize with me" / "احفظ معي" (the chip, the row title); `qariah:a11y.reciterCard` "{{name}}, {{count}}, {{rewayah}}, {{tags}}" / "{{name}}، {{count}}، {{rewayah}}، {{tags}}". `qariah:homeRows.listenWithMe` is not needed.

Settled before this set (from #531): the icon is option A "Recite aloud" (2026-10-27); the feature builds in Sprint 52.
