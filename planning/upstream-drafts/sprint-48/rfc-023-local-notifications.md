# Upstream RFC draft: RFC-023, local notifications

**Status:** a draft only. Nothing is pushed or posted. The owner reads it first.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` at `5a813e23` |
| RFC number | 023. `develop` has 001 to 021. The open PR #363 holds 022 (`docs/rfcs/022-local-backup.md`). Checked on 2026-10-20 with `git ls-tree upstream/develop docs/rfcs/` and `gh pr list --repo thebayaan/Bayaan`. |
| Branch for the RFC PR | `rfc/023-local-notifications` (not made yet) |
| Files of the RFC PR | `docs/rfcs/023-local-notifications.md` (the text between the two lines below) and `docs/rfcs/assets/023-local-notifications.svg` (Appendix A) |
| PR title and body | Appendix B |
| Leak check | `bash scripts/rfc-leak-check.sh <empty scratch repo> HEAD <this file>`: `CLEAN` (exit 0), 2026-10-20. A probe file with a sprint label gave `LEAK` (exit 1), so the check reads the extra file. A case-sensitive grep for the lowercase fork name finds nothing; only the name "Qariah" shows (3 lines). `bash scripts/check-url-leaks.sh --dry-run`: clean (it does not scan this folder). Run the check again on the RFC worktree with the PR text before the push. |

## Points for the owner

1. **The `added_at` field.** RFC-013 rejected the addition of `surah_metadata` to the upstream catalog type. This draft obeys that rule: the date enters through the entries of the "what is new" source (`RecitationEntry.addedAt`), not through a new upstream catalog field. If you want to propose the catalog field itself, the draft must answer the RFC-013 argument.
2. **Parts of the design that the code does not have yet:** the Friday and "continue listening" schedules, the tap routes, the iOS soft prompt, the write of the holdout arm, and the four analytics events. The draft describes them as the design. Post the RFC after that code lands, so that the code PR can follow soon.
3. **Changes from the fork code, for a generic engine:**
   - With no "what is new" source, the background run checks only the announcement. (The fork code stops with `no_catalog_source`.)
   - The engine registers the background task only when the config offers a type that the task posts.
   - Generic names: the MMKV id `notifications`, the task name `catalog-check`, the i18n namespace `notifications`, the Android channel ids without a prefix.
4. **A new effect on Bayaan's binary.** `expo-task-manager` is an Expo legacy auto-plugin. When the package is installed, prebuild adds the iOS `fetch` background mode, also with no opt-in. The draft says this in "Migration" and asks it in "Open questions".
5. **The wireframe** (rule 5) is in Appendix A. Save it as the SVG file of the RFC PR.

## Before you open the RFC PR

1. Make the RFC worktree off `upstream/develop`, on the branch `rfc/023-local-notifications` (the upstream RFC procedure, steps 3 and 4).
2. Copy the RFC text into `docs/rfcs/023-local-notifications.md`. Copy Appendix A into `docs/rfcs/assets/023-local-notifications.svg`.
3. Check each `file:line` reference against `upstream/develop` again. They are correct at `5a813e23`.
4. Commit. Put Appendix B into the PR text file.
5. Run the leak check on the worktree and the PR text. Get the owner's sign-off. Then push and open the PR.

---

# RFC-023: On-device notifications (`branding.localNotifications`)

| Field   | Value |
| ------- | ----- |
| Status  | Proposed (doc-only; the code PR follows when the shape is agreed) |
| Date    | 2026-10-20 |
| Author  | Omar Zarka (Qariah fork) |
| Related | RFC-007 (branding seam), RFC-010 (catalog version endpoint), RFC-013 (the catalog shape stays with each fork), RFC-021 (a per-surface on/off list) |

## Summary

This RFC adds an opt-in notification engine that runs only on the device, and one config field, `branding.localNotifications`. The engine has five notification types: a new recitation from a favorite reciter, a new recitation from any reciter, a Friday Al-Kahf reminder, a "continue listening" reminder, and the announcement of the new features of an update. It sends at most one notice each local day, in a fixed order. A background task (`expo-background-task`) checks the catalog for new recitations. Each app supplies the source of "what is new". A settings page gives one switch for each type. An optional holdout arm measures the effect on retention. There is no server and no push token. When the field is undefined (Bayaan's default), the engine defines nothing, registers nothing, shows nothing and posts nothing.

## Motivation

- **The app cannot reach a user who does not open it.** Bayaan has `expo-notifications` and its config plugin (`app.config.js:211`). `utils/notificationUtils.ts:10` can register for an Expo push token, but no code calls it. A user who does not open the app does not see new recitations, and does not learn about the new features of an update.
- **An update does not announce itself.** After a store update, the new binary does not run until something starts it. The update pages of `components/modals/WhatsNewOnboarding` reach only the users who open the app.
- **Server push needs infrastructure.** Push needs an APNs key, an FCM project, a token store, a sender, a send screen for staff, and privacy changes. Local notifications need none of these. They also let an app measure whether notifications change retention before it builds the server side.
- **Retention needs a control group.** One build changes many things. Without a holdout arm, a change in D1, D7 or D28 retention cannot be given to the notifications. The engine has an optional holdout, plus the opt-in rate and the open rate for each type.
- **The integration points are shared files.** Qariah built this engine. It touches `entry.ts`, `services/appBoot.ts`, `data/reciterData.ts` and the Settings index. Only the source of "what is new" is specific to a fork. A seam keeps those files equal to upstream for every fork.

## Decision

### 1. The config field

```ts
// config/branding.d.ts
import type {LocalNotificationsConfig} from '@/types/localNotifications';

export interface Branding {
  /**
   * The on-device notification engine (RFC-023). Undefined: no engine.
   * Nothing is defined, registered, shown or posted.
   */
  localNotifications?: LocalNotificationsConfig;
}
```

```ts
// types/localNotifications.ts
import type {Reciter, Rewayat} from '@/data/reciterData';

export type NotificationType =
  | 'followed_recitation'
  | 'new_recitation'
  | 'kahf_friday'
  | 'continue_listening'
  | 'whats_new';

export interface LocalNotificationsConfig {
  /**
   * The types that the app offers (the order does not matter). Undefined:
   * each type that this config can serve. The two recitation types need
   * `whatIsNew`.
   */
  types?: readonly NotificationType[];
  /** The source of new recitations. Undefined or null: no recitation types. */
  whatIsNew?: WhatIsNewSource | null;
  /** The release announcement of this build (`YYYY-MM-<slug>`), or null. */
  announcementId?: string | null;
  /** The analytics feature flag of the measurement holdout. Undefined: no holdout. */
  holdoutFlagKey?: string;
}

export interface WhatIsNewSource {
  /**
   * The recitations of a catalog, each key once. Default: one entry for each
   * listed surah (`surah_list`) of each rewayah, complete, with no date.
   */
  listRecitations?: (reciters: readonly Reciter[]) => RecitationEntry[];
  /**
   * The catalog for a background run, or null. `url` is the per-version
   * snapshot URL of the RFC-010 version document, when the document has one.
   * Default: fetch `url`; with no `url`, null.
   */
  loadCatalog?: (hint: {
    url?: string;
    signal: AbortSignal;
  }) => Promise<Reciter[] | null>;
}

export interface RecitationEntry {
  /** `reciterId|rewayahId|surah|from|to`; `from` and `to` are empty for a complete surah. */
  key: string;
  reciter: Reciter;
  rewayah: Rewayat;
  surah: number;
  /** Only for a partial recording. A change of range is a new recitation. */
  range?: {from: number; to: number};
  /** Optional. `YYYY-MM-DD` (UTC): the day that the recitation first appeared. */
  addedAt?: string;
}
```

`whatIsNew` holds functions. A fork's `app.config.js` can `require()` `config/branding.js` in Node (see the header of that file), so a fork supplies the source through a getter with a lazy `require()`, as for its other runtime providers.

### 2. The types

| Type | When | A tap opens | Posted by |
| --- | --- | --- | --- |
| `followed_recitation` | A favorite reciter (`favoriteReciterIds`, `services/player/store/favoriteRecitersStore.ts:11`) has a new recitation | The recitation (the reciter page at that surah and rewayah) | The catalog check |
| `new_recitation` | Any other reciter has a new recitation | The recitation | The catalog check |
| `kahf_friday` | Each Friday at 09:00 local time | The recitations of surah 18 | The OS (a weekly trigger) |
| `continue_listening` | 3 calendar days after the last play, at the same local time. Each play moves it. | The restore of the last session | The OS (a date trigger) |
| `whats_new` | The first background run of an upgraded build that has an announcement id (section 9) | The home tab | The catalog check |

- A new recitation of a favorite reciter gives only a `followed_recitation` candidate.
- Each recitation type gives one candidate. One new recitation gives a notice that opens it. Two or more give one summary notice (the count, and the reciter of the newest one). The summary opens the home tab. With one notice each day, a second single notice would wait or be lost, so the summary starts at two.
- Each notification carries `{type, target}` in its `data`. The tap handler maps the target to a route.

### 3. One notice each local day, in a fixed order

`pickNotification` chooses at most one candidate for each local calendar day:

1. Nothing for a user in the holdout, without permission, or when a notice already went out today (`lastNotifiedDay`).
2. Else, the first candidate of the first type in this order whose switch is on (a missing value is off):
   `followed_recitation`, `whats_new`, `new_recitation`, `kahf_friday`, `continue_listening`.

A favorite reciter is the most personal reason. The announcement comes once and only for a short time after an update. The two reminders come back each week, so they are last.

**Held-back keys.** The candidates that lose to the order or to the daily limit keep their recitation keys out of the saved snapshot. So the next check finds them again. The keys of a type whose switch is off, and every key of a user in the holdout or without permission, go into the snapshot. So a later "on" does not announce old recitations.

**The OS-scheduled types.** The OS fires `kahf_friday` and `continue_listening` when the app does not run. The engine cannot apply the daily limit at that time. These two types keep their own limits: once a week, and one pending notice that each play replaces.

### 4. The catalog check

A **snapshot** is the set of recitation keys of a catalog. The engine keeps the last snapshot in MMKV. `runCatalogCheck` does these steps in this order. Each step that fails stops the check with a status, and the check never throws.

1. Read the preferences. If the stored preferences cannot be read, stop. Save nothing and post nothing.
2. Compare the catalog with the last snapshot (`diffCatalog`).
3. Build the candidates and pick at most one (section 3).
4. Save the new snapshot: the old snapshot, plus each new key that is not held back. The save must read back the written value. If the save fails, stop without a post: a post with an unsaved snapshot posts the same notice again at the next check.
5. Post the picked candidate. If the post fails, save the snapshot again with its keys held back, so the next check tries again.
6. Record today as the day of the last notice.

The rules of the snapshot:

- **The first check announces nothing.** With no snapshot (a new install, or the first build with the engine), the check saves the snapshot and posts no recitation. So no user gets the whole catalog as "new".
- **An empty snapshot is not a baseline.** A failed catalog load gives an empty catalog. The engine does not save it, and it does not compare against it.
- **Old keys stay in.** A catalog that comes back incomplete must not make its missing recitations "new" when they come back. The cost: a recitation that the catalog removes and lists again later is not announced again.

### 5. The source of "what is new"

The engine does not know how an app's catalog marks a new recitation. The source tells it:

- **`listRecitations`** gives the recitations of a catalog. The default gives one entry for each listed surah of each rewayah, as complete recordings with no date. The key format allows a range, so a fork with partial recordings gets a new key when a range changes.
- **`addedAt`** (optional) orders the new recitations, newest first. With no date, the order is the reciter name, then the rewayah id, then the surah. The engine uses no other field of the catalog.
- **`loadCatalog`** gives the catalog for a background run. The engine first reads the RFC-010 version document (`branding.catalogVersionEndpoint`, `config/branding.d.ts:120`). When the version is the version of the last check, nothing is held back, and no announcement waits, the run stops before it fetches a catalog. Else the engine calls `loadCatalog` with the per-version `url` of the document. With no version endpoint, the engine calls `loadCatalog` on each run. With no source, the background run checks only the announcement.

Qariah's source is an example. Its catalog has partial recordings and a first-seen date for each recitation. Its `listRecitations` reads the range and the date of each listed surah. Its `loadCatalog` fetches the per-version snapshot, else its live catalog. Bayaan can use the default source (`whatIsNew: {}`), a source over its own API, or no source.

The date stays out of the upstream catalog type, by the rule of RFC-013: the catalog shape is the business of each fork. A fork puts the date into its own catalog and gives it to the engine through `addedAt`.

### 6. The runs

**The background run** uses `expo-background-task` (BGTaskScheduler on iOS, WorkManager on Android):

- `entry.ts` defines the task `catalog-check` at module scope. The OS can start the app only to run the task (an iOS background launch, an Android headless start), so the definition must exist before the router mounts. With no config, `entry.ts` defines nothing.
- A new boot step after `markBoot('catalog-ready')` (`services/appBoot.ts:64`) registers the task with a minimum interval of 12 hours. The step returns at once and does its work after 5 seconds, so it adds nothing to the cold start. The step registers the task only when the config offers a type that the task posts: a recitation type with a source, or `whats_new`.
- The step does not register the task for a user in the holdout. It unregisters a task that an earlier start registered.
- The step does not register the task when the status is not `Available` (on iOS, Background App Refresh is off).
- A registered task stays as it is. A new registration can move the next run later.
- One run at a time in each process.
- The run waits up to 5 seconds for the favorites store to read its stored value. If the read does not finish, the run stops: a followed recitation would get the wrong type.
- The task always reports success to the OS. A failed check is a status, with one Sentry breadcrumb.

**The foreground run** checks the catalog that the app has in memory, with no fetch. It waits for the next catalog load of this start (the background refresh, or the RFC-010 version poll), and for 5 seconds after the boot step. It gives up after 2 minutes. At the boot step, the catalog in memory can be the bundled one or an old cache, and a first check on it would save too small a snapshot. To get the signal, `data/reciterData.ts` adds a listener list to `markRecitersUpdated` (`data/reciterData.ts:41`): `subscribeRecitersUpdated(listener)`.

**Cold start.** Only `expo-task-manager` is on the cold-start path (`defineTask` needs it). The engine requires the rest, `expo-background-task` and `expo-notifications`, on first use.

### 7. Posting

The engine calls the native side through an injected interface, so its logic has unit tests with a fake:

```ts
export interface Notifier {
  schedule(candidate: NotificationCandidate, trigger: NotificationTrigger): Promise<string>;
  cancel(id: string): Promise<void>;
  cancelByType(type: NotificationType): Promise<void>;
  getPermission(): Promise<'granted' | 'denied' | 'undetermined'>;
}
// NotificationTrigger: {kind: 'immediate'} | {kind: 'date'; at: number}
//   | {kind: 'weekly'; weekday: number; hour: number; minute: number}
```

The `expo-notifications` implementation:

- **The text** of a candidate is an i18n key with parameters. The notifier renders it when it posts, in the app language at that time. A key that no locale file has stops the post with an error, so a notice never shows a raw key. The keys of that candidate stay held back.
- **The notification id** is the candidate's dedupe key, so a second post of the same notice replaces the first.
- **Android channels:** one for each type, so a user can also turn off one type in the system settings. The names follow the app language, and the engine renames the channels once in each process.
- **In the foreground**, a notice shows as a banner and in the list, with no sound and no badge.
- **Permission:** an iOS provisional or ephemeral grant counts as allowed.

### 8. Preferences and storage

- **Preferences:** a persisted zustand store, version 1. It has one flat boolean for each type (default on), `softPromptAnswered`, and `lastNotifiedDay`. The engine decides only from a successful read. A failed read (for example, iOS before the first unlock after a reboot) leaves the defaults in memory. A decision from those defaults would post a type that the user turned off, or post twice on one day. So after a failed read, the engine reads once more, then posts nothing. It also does not write `lastNotifiedDay` over values that it could not read.
- **Engine state:** one MMKV instance, `notifications`, opened lazily in a `try`. It holds the snapshot (versioned JSON), the version of the last check, a "keys held back" flag, the last announced id, and the holdout arm. The writes of the snapshot and of the announced id read back their values. When MMKV does not open, a check posts nothing.

### 9. The release announcement

`announcementId` names the announcement of a build, in the format `YYYY-MM-<slug>` (for example `2026-11-widgets`). The year and the month come first, so a newer id sorts after an older one. The engine uses an id, not the app version, because test builds can share one version.

The rule, for each start of a build:

| Case | Action |
| --- | --- |
| No id, or the id was already announced | Nothing |
| The id sorts before the last announced id (an older build installed over a newer one) | Nothing |
| A new install (no earlier start wrote a last seen version, `utils/versionUtils.ts:34`) | Post nothing. The first foreground start records the id. |
| An upgrade, and the user opens the app | Record the id. Cancel a pending `whats_new` notice. The update pages show in the app. |
| An upgrade, in the background run | Give `whats_new` to the daily pick (section 3). Record the id only after the notice posts. |

- The foreground record runs from a root effect at the first `active` app state, not from the boot. `bootApp()` also runs for a background launch, and a record there would stop the notice.
- The engine reads the last seen version at the mount, before the user can close the update pages, because that close writes the version.
- Each id needs two keys in each language of the app: `notifications:announcement.<id>.title` (40 characters or fewer) and `notifications:announcement.<id>.body` (100 characters or fewer). They have no parameters. A unit test fails when a key is missing or too long.

### 10. The settings page and the permission

![The Notifications settings page and the daily notice](./assets/023-local-notifications.svg)

- **The page:** a new route, `app/(tabs)/(d.settings)/notifications.tsx`, with a row in the App & Data section of the Settings index (`app/(tabs)/(d.settings)/index.tsx:94`), after Language. It has one switch for each offered type.
- **The switches** stay disabled until the stored preferences are read. When the read fails, they stay disabled, and one line says why. A switch changed over the defaults would write the defaults over the stored choices.
- **The banner:** when the permission is off, a banner shows at the top. Its button shows the system dialog while the system can still ask. Else it opens the system settings of the app (`Linking.openSettings()`). The page reads the permission again on focus and when the app comes back to the foreground. The switches stay usable while the permission is off.
- **The holdout:** a user in the holdout has no row. The route redirects to the Settings index, because a deep link can still reach it. The page reads the arm again on each focus.
- **Right to left:** the rows use `flexDirection: 'row'`, which React Native mirrors.
- **The iOS soft prompt:** after the first completed play, a card asks for notifications, with "Allow" and "Not now". "Allow" shows the system dialog (alert and sound, no badge). "Not now" sets `softPromptAnswered`, and the app does not ask again by itself. The page can still ask. On Android 13+, the engine does not show its own prompt. An app usually asks for `POST_NOTIFICATIONS` already, for its media playback notification.

### 11. The measurement holdout

- With `holdoutFlagKey` set, the engine reads the flag once and stores the arm on the device: `holdout` or `notify`.
- With analytics consent off, the user is not in the experiment. The arm is `notify`: the user gets notifications, and no event measures them.
- An unknown arm counts as the holdout until the engine knows it. A user in the holdout must never get a notice.
- A user in the holdout gets no notice, no soft prompt, no settings row or page, and no background task.
- An analytics super property carries the arm on every event. Compare D1, D7 and D28 retention between the arms.
- Four events, each with `type`, through the existing analytics service (`services/analytics/events.ts`): `notification_permission_prompted`, `notification_permission_result`, `notification_scheduled` and `notification_opened`. For `whats_new`, the events also carry the announcement id.

## How an app opts in

1. Add `'expo-background-task'` to the `plugins` of the app config. On iOS, it adds the `processing` background mode and the `com.expo.modules.backgroundtask.processing` task identifier. Android needs no manifest entry of its own.
2. Set `branding.localNotifications`. Bayaan, with no recitation types:

   ```js
   localNotifications: {
     types: ['kahf_friday', 'continue_listening', 'whats_new'],
     announcementId: null,
   },
   ```

   A fork with its own catalog source:

   ```js
   localNotifications: {
     get whatIsNew() {
       return require('./whatIsNewSource').default;
     },
     announcementId: '2026-11-widgets',
     holdoutFlagKey: 'notifications_holdout',
   },
   ```

3. Add the text keys of the types and of each announcement id to each locale.
4. Rebuild natively (prebuild runs the plugin).

## Platform limits

**iOS**

- BGTaskScheduler decides when the task runs. The 12-hour interval is a minimum, not a schedule. iOS runs the task less often for an app that the user seldom opens, and those users are the target of a reminder. So a "new recitation" notice can come hours or days after the upload, or not at all.
- With Background App Refresh off, the engine registers no task. Only the foreground run and the OS-scheduled types work.
- The system can drop a pending task request at an app update. So the `whats_new` notice reaches fewer iOS devices. The update pages in the app cover each user who opens it.
- A background task does not run on a simulator. On a device, the Xcode debugger command `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.expo.modules.backgroundtask.processing"]` starts it.
- Before the first unlock after a reboot, the app cannot read its storage. The run posts nothing: a missed notice, never a wrong one.

**Android**

- WorkManager runs the work. Doze and the app standby buckets defer it. OEM battery managers (for example on Samsung, Xiaomi and OnePlus devices) can delay it more, or stop it.
- A force stop in the system settings stops the work until the next open of the app.
- WorkManager work continues after an app update, so the first run of the new binary can post `whats_new`. A store update often installs at night, so the notice usually comes the next morning.
- Android 13+ needs the `POST_NOTIFICATIONS` permission.

**Both:** the OS-scheduled types fire on time with the app closed, but outside the daily limit (section 3).

## Privacy

- Everything runs on the device. There is no push token, no server and no new endpoint.
- The background run reads the same catalog files that the app reads in the foreground: the RFC-010 version document and the catalog.
- The favorites, the play history and the snapshot stay on the device.
- A notice shows only the names of reciters and surahs.
- The events go through the existing analytics service and its consent. With consent off, the engine sends no event.
- Local notifications need no APNs key and no new iOS capability.

## Migration

- **Bayaan: none, unless it opts in.** With `localNotifications` undefined, `entry.ts` defines no task, the boot step registers nothing, the Settings index has no row, the route redirects, no preferences are read, and nothing posts.
- **New dependencies:** `expo-background-task` and `expo-task-manager` go into `package.json`, so they link into every build. The `expo-background-task` plugin is per app (step 1 above). But `expo-task-manager` is an Expo legacy auto-plugin: when the package is installed, prebuild adds the iOS `fetch` background mode, also with no opt-in.
- **An app that turns the engine on for current users:** the first check on each device saves the snapshot and announces nothing (section 4).
- **Stored data:** the preferences store is new (version 1). No stored data moves.

## Alternatives considered

- **Server push first.** Push reaches every user at once and does not depend on the OS scheduler. It needs an APNs key, an FCM project, a token store, a sender, a send screen and privacy changes. Rejected as the first step: the local engine needs none of this, and it measures first whether notifications change retention. The types, the preferences, the settings page and the holdout carry over to push without a change.
- **A foreground check only (no background task).** Simpler, with no new native dependency. Rejected: it reaches only users who open the app, and those users already see the new recitations in the app.
- **Each type posts on its own schedule.** Rejected: one notice each day, in a fixed order, protects the user from too many notices, and the held-back keys keep a lost notice for the next day.
- **A date field in the upstream catalog type** (for example `surah_metadata[].added_at`). Rejected by the rule of RFC-013: Bayaan would take a field that it does not fill. The optional `addedAt` of the source entries gives the same order.
- **The app version as the announcement key.** Rejected: test builds can share one version, and a version cannot tell them apart. An id that sorts by date can.
- **A render slot for the settings page.** Rejected: every app wants the same switches, and a shared page keeps one behavior for the permission banner and the holdout.

## Consequences

- **Positive:** Bayaan gets a way to reach users with no server. A fork plugs in its own catalog through one source, and the shared files stay equal to upstream. Retention can be measured against a holdout.
- **Neutral:** with the field undefined, the behavior does not change.
- **Negative / risks:**
  - A new native dependency links into every build, and the legacy `expo-task-manager` plugin adds the iOS `fetch` background mode at prebuild.
  - Background delivery is best effort on both platforms.
  - The OS-scheduled types fire outside the daily limit.
  - A missing text key stops the post of its type. That is the intent (never a raw key), but it makes the text a part of each release.

## How we'll know it worked

- Unit tests with a fake notifier prove these rules: the first check, the comparison, the summary, the daily limit, the order, the switches, the holdout, the held-back keys, "save before post", the announcement rule, and "no decision after a failed read".
- A build with `localNotifications` undefined registers no task (`TaskManager.isTaskRegisteredAsync('catalog-check')` is false) and shows no Settings row.
- On an Android release build, `adb shell cmd jobscheduler run -f <package> <job id>` runs the task. The first run gives `first_check`, and a run after a catalog change posts the right notice.
- On an iOS device, the debugger command in "Platform limits" runs the task and posts the right notice.
- The cold start does not get slower with the engine on.
- After a release, the D1, D7 and D28 retention of the two arms can be compared.

## Open questions

- Should the soft prompt also show on Android for an app that does not ask for `POST_NOTIFICATIONS` at launch?
- Is the iOS `fetch` background mode from the `expo-task-manager` auto-plugin acceptable in Bayaan's binary before Bayaan opts in?
- If Bayaan's API can send a first-seen date for each recitation, a later RFC can add it to `Rewayat`. This RFC does not decide it.
- Should the two OS-scheduled types move into the background check, so that the daily limit covers them? That would make them depend on the OS scheduler too.
- Should a later RFC add a remote announcement file (in the RFC-017 envelope), so that an announcement needs no new build? The id rule stays the same.

---

## Appendix A: the wireframe (`docs/rfcs/assets/023-local-notifications.svg`)

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 740 470" font-family="Helvetica, Arial, sans-serif">
  <rect x="0" y="0" width="740" height="470" rx="10" fill="#f7f6f2"/>

  <!-- ============ Panel A: Settings, Notifications ============ -->
  <rect x="40" y="28" width="300" height="410" rx="26" fill="#ffffff" stroke="#d8d6cf" stroke-width="2"/>
  <text x="62" y="60" font-size="11" fill="#9a988f">‹ Settings</text>
  <text x="62" y="84" font-size="17" font-weight="700" fill="#2a2a2a">Notifications</text>

  <!-- permission banner (only while the permission is off) -->
  <rect x="62" y="98" width="256" height="66" rx="12" fill="#fbf3e4" stroke="#ecdcbc"/>
  <text x="76" y="118" font-size="10.5" fill="#3a3a3a">Notifications are off for this app</text>
  <text x="76" y="131" font-size="10.5" fill="#3a3a3a">in your phone settings.</text>
  <rect x="76" y="138" width="116" height="20" rx="10" fill="#2a2a2a"/>
  <text x="134" y="152" font-size="10" font-weight="700" fill="#ffffff" text-anchor="middle">Allow notifications</text>
  <text x="200" y="152" font-size="9.5" fill="#9a988f">or Open Settings</text>

  <!-- one switch for each type -->
  <text x="62" y="188" font-size="10.5" font-weight="700" fill="#8a887f" letter-spacing="1">NOTIFICATION TYPES</text>

  <rect x="62" y="198" width="256" height="40" rx="10" fill="#f4f3ee" stroke="#e6e4dc"/>
  <text x="74" y="215" font-size="11.5" font-weight="700" fill="#3a3a3a">New from reciters you follow</text>
  <text x="74" y="229" font-size="9.5" fill="#9a988f">A favorite reciter adds a recitation</text>
  <rect x="272" y="209" width="34" height="18" rx="9" fill="#3a3a3a"/>
  <circle cx="297" cy="218" r="7" fill="#ffffff"/>

  <rect x="62" y="244" width="256" height="40" rx="10" fill="#f4f3ee" stroke="#e6e4dc"/>
  <text x="74" y="261" font-size="11.5" font-weight="700" fill="#3a3a3a">New recitations</text>
  <text x="74" y="275" font-size="9.5" fill="#9a988f">Any reciter adds a recitation</text>
  <rect x="272" y="255" width="34" height="18" rx="9" fill="#3a3a3a"/>
  <circle cx="297" cy="264" r="7" fill="#ffffff"/>

  <rect x="62" y="290" width="256" height="40" rx="10" fill="#f4f3ee" stroke="#e6e4dc"/>
  <text x="74" y="307" font-size="11.5" font-weight="700" fill="#3a3a3a">Friday Al-Kahf reminder</text>
  <text x="74" y="321" font-size="9.5" fill="#9a988f">Each Friday morning</text>
  <rect x="272" y="301" width="34" height="18" rx="9" fill="#3a3a3a"/>
  <circle cx="297" cy="310" r="7" fill="#ffffff"/>

  <rect x="62" y="336" width="256" height="40" rx="10" fill="#f4f3ee" stroke="#e6e4dc"/>
  <text x="74" y="353" font-size="11.5" font-weight="700" fill="#3a3a3a">Continue listening</text>
  <text x="74" y="367" font-size="9.5" fill="#9a988f">A few days after you last listened</text>
  <rect x="272" y="347" width="34" height="18" rx="9" fill="#d8d6cf"/>
  <circle cx="281" cy="356" r="7" fill="#ffffff"/>

  <rect x="62" y="382" width="256" height="40" rx="10" fill="#f4f3ee" stroke="#e6e4dc"/>
  <text x="74" y="399" font-size="11.5" font-weight="700" fill="#3a3a3a">New features</text>
  <text x="74" y="413" font-size="9.5" fill="#9a988f">When an update brings new features</text>
  <rect x="272" y="393" width="34" height="18" rx="9" fill="#3a3a3a"/>
  <circle cx="297" cy="402" r="7" fill="#ffffff"/>

  <!-- ============ Panel B: one notice each day ============ -->
  <rect x="400" y="28" width="300" height="410" rx="26" fill="#2f3a45" stroke="#d8d6cf" stroke-width="2"/>
  <text x="422" y="60" font-size="11" fill="#c9d1d9">Lock screen, on three days</text>

  <rect x="420" y="76" width="260" height="74" rx="14" fill="#ffffff"/>
  <rect x="432" y="88" width="20" height="20" rx="5" fill="#d8d6cf"/>
  <text x="460" y="102" font-size="9.5" font-weight="700" fill="#8a887f">APP</text>
  <text x="668" y="102" font-size="9.5" fill="#9a988f" text-anchor="end">Monday</text>
  <text x="432" y="124" font-size="11.5" font-weight="700" fill="#2a2a2a">New from Reciter A</text>
  <text x="432" y="139" font-size="10.5" fill="#5a5a5a">Surah Al-Kahf</text>

  <rect x="420" y="162" width="260" height="74" rx="14" fill="#ffffff"/>
  <rect x="432" y="174" width="20" height="20" rx="5" fill="#d8d6cf"/>
  <text x="460" y="188" font-size="9.5" font-weight="700" fill="#8a887f">APP</text>
  <text x="668" y="188" font-size="9.5" fill="#9a988f" text-anchor="end">Tuesday</text>
  <text x="432" y="210" font-size="11.5" font-weight="700" fill="#2a2a2a">3 new recitations</text>
  <text x="432" y="225" font-size="10.5" fill="#5a5a5a">The newest is from Reciter B</text>

  <rect x="420" y="248" width="260" height="74" rx="14" fill="#ffffff"/>
  <rect x="432" y="260" width="20" height="20" rx="5" fill="#d8d6cf"/>
  <text x="460" y="274" font-size="9.5" font-weight="700" fill="#8a887f">APP</text>
  <text x="668" y="274" font-size="9.5" fill="#9a988f" text-anchor="end">Friday 09:00</text>
  <text x="432" y="296" font-size="11.5" font-weight="700" fill="#2a2a2a">Friday Al-Kahf reminder</text>
  <text x="432" y="311" font-size="10.5" fill="#5a5a5a">Listen to Surah Al-Kahf today</text>

  <text x="422" y="356" font-size="10.5" fill="#c9d1d9">At most one notice each local day.</text>
  <text x="422" y="374" font-size="10.5" fill="#c9d1d9">Order: a followed reciter, new features,</text>
  <text x="422" y="390" font-size="10.5" fill="#c9d1d9">new recitations, Al-Kahf, continue.</text>
  <text x="422" y="410" font-size="10.5" fill="#c9d1d9">A notice that loses waits for the next day.</text>

  <text x="40" y="458" font-size="10.5" fill="#8a887f">A. Settings, Notifications: one switch for each type; the banner shows while the permission is off.<tspan dx="18">B. The daily limit.</tspan></text>
</svg>
```

## Appendix B: the PR title and body

Title (the first line of the PR text file):

```
docs(rfcs): RFC-023 on-device notifications (branding.localNotifications)
```

Body:

```
Adds RFC-023 (doc only). It proposes an opt-in notification engine that runs only on the device, behind one config field, `branding.localNotifications`. With the field undefined, Bayaan's behavior does not change.

RFC: https://github.com/omar-zarka/Bayaan/blob/rfc/023-local-notifications/docs/rfcs/023-local-notifications.md

- Five types: a new recitation from a favorite reciter, a new recitation, a Friday Al-Kahf reminder, "continue listening", and the announcement of an update.
- At most one notice each local day, in a fixed order.
- A background catalog check (`expo-background-task`) with a "what is new" source that each app supplies.
- A settings page with one switch for each type, and an optional measurement holdout.
- No server and no push token.

The code PR follows when the shape is agreed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
