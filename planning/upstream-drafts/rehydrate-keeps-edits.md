# Upstream draft: a foreground retry keeps the edits made while a store was read-only

Status: DRAFT. Not posted. Qariah issue #911, TECH_DEBT #192. The owner decides when to post.

Target: `thebayaan/Bayaan`, base `develop`. Files: `services/rehydrateOnForeground.ts`,
`services/__tests__/rehydrateOnForeground.test.ts`.

## Title

fix(storage): keep the edits made while a store could not read its key

## Body

When the hydrating read of a persisted store fails (iOS file protection before the first
unlock, a full disk), the store works in memory and `persistStorage()` does not write.
`initForegroundRehydration` reads the key again at the next foreground. When that read
resolves, `persist` merges the saved state over memory. An edit that the user made while
the store was read-only (a new favorite, a setting) is lost, and nothing saves it.

This change records, for each store that has not hydrated, the top-level keys that change.
Before a retry reads, it takes the in-session values of those keys. After the read
resolves, it calls `setState` with them, so they win over the saved values, and the
normal write saves them. A read that resolves (the first one or a retry) ends the
tracking, so a store that hydrates at boot pays one `subscribe` and one unsubscribe.

Limits:

- A change made while the retry read is in flight (a few milliseconds) is not recorded,
  because the merge of the read changes the same state.
- The unit is a top-level key. A scalar key takes the in-session value. A list or a map
  grew from the defaults in memory, so it is not taken whole (that would replace ten saved
  favorites with the one added): `mergeEdit()` applies only the user's added, changed and
  removed entries to the saved value. Items compare by JSON value.

Tests: a failed read, an edit of one key, then a successful read. The edited key keeps the
edit, the other keys take the saved values, and storage gets one write that holds both. A
second failed read keeps the edits. No edit writes nothing. A first read that resolves
stops the tracker.

## Diff

Take the diff of the two files from the Qariah PR of issue #911, without the
`// @ai-start` / `// @ai-end` markers and the TECH_DEBT references.
