# Upstream RFC draft: the iOS rotation stage for the Mushaf reader

**Status:** a draft only. Nothing is pushed or posted. The owner approves the text at GATE 2 (owner decision D5,
2026-10-25). The text between the two `---` lines is the RFC. The two appendices are the wireframe and the PR
text.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` at `5a813e23` |
| RFC number | 024 in this draft. The next free number on upstream is 023: `develop` has 001 to 021, and the open PR #363 holds 022. The unposted local-notifications draft (`rfc-023-local-notifications.md`, in the folder of the older drafts) also uses 023. Whichever draft posts second takes 024. When the number changes, change the file name, the title, the asset name and the PR text together. Checked on 2026-10-25 with `git ls-tree upstream/develop docs/rfcs/` and `gh pr list --repo thebayaan/Bayaan`. |
| Branch for the RFC PR | `rfc/024-ios-rotation-stage` (not made yet) |
| Files of the RFC PR | `docs/rfcs/024-ios-rotation-stage.md` (the text between the two lines below) and `docs/rfcs/assets/024-ios-rotation-stage.svg` (Appendix A) |
| PR title and body | Appendix B |
| Leak check | See "Leak check" below. |

## Points for the owner

1. **One question, not two options.** The RFC recommends the stage and asks one thing: does Bayaan want a native
   module of this size for a cosmetic defect that lasts about 0.3 s? It says that a "no" is a good answer and
   that the RFC can close. This follows the rule "one recommendation" for upstream RFCs: the RFC does not offer
   a menu.
2. **The evidence comes from our app, not from Bayaan's build.** The frame captures (iOS 18.2 iPhone, iOS 26.5
   iPhone and iPad simulators) came from the fork. The RFC says so. The defect rests on shared code
   (`components/mushaf/main.tsx` on `develop` remounts the four lists on `orientationKey`, and renders them bare),
   but no one has run Bayaan's own `develop` build and captured the turn. Before the post, an agent can capture it
   on the iOS 26.5 simulator and attach two frame strips to the PR. If the defect does not show on `develop`,
   stop: the RFC has no case.
3. **The size is real.** About 1,600 lines of source and 1,770 lines of tests, plus about 60 lines of logic in
   `main.tsx` and a one-level re-indent of the four list branches. D5 says to try to wrap the stage at a higher
   level first, so that `main.tsx` keeps upstream's indent. The RFC does not promise this. It only says that
   Bayaan's choice of wrapper point is open. See "Open questions".
4. **The Skia barrier is a dependency.** `runAfterPendingDraws` (`utils/skiaDeferredDispose.ts`) comes from
   Bayaan PR #391 (open). The RFC names #391 and does not copy it.
5. **The code carries fork labels that the code PR must remove.** Debt-register ids such as `#272`, the issue
   number `#258`, and the word "Mushaf" in the podspec summary appear in comments of the module,
   `MushafRotationStage.tsx`, `useCommitReport.ts`, `pageDrawReport.ts` and `rotationTurnState.ts`. Strip them in
   the code PR. Run the leak check on that PR too.
6. **The `pageForSpread` fix is a separate PR.** It is a bug fix that does not need the stage (the helper, three
   lines in `onViewableItemsChanged`, one test). The fork's debt row for this upstream work asks for it first.
   Today the helper sits in `rotationTurnState.ts`; a separate PR needs the helper in a file of its own. The RFC
   names the fix and says it does not depend on this RFC.
7. **Known limits are in the RFC.** List and Vertical modes still show 3 to 5 frames of an empty page on a turn
   back to portrait (it was about 9 blank frames before the stage). Android has no stage. The RFC says both.
8. **The wireframe** (rule 5) is in Appendix A. Save it as the SVG file of the RFC PR.

## Before you open the RFC PR

1. Make the RFC worktree off `upstream/develop`, on the branch `rfc/024-ios-rotation-stage` (the
   `qariah-rfc-author` procedure, steps 3 and 4). Use the number that is free on the day.
2. Copy the RFC text into `docs/rfcs/024-ios-rotation-stage.md`. Copy Appendix A into
   `docs/rfcs/assets/024-ios-rotation-stage.svg`.
3. Check each `file:line` reference against `upstream/develop` again. They are correct at `5a813e23`.
4. Commit. Put Appendix B into the PR text file.
5. Run the leak check on the worktree and the PR text. Get the owner's sign-off. Then push and open the PR.

## Leak check

Run on 2026-10-25 against an empty scratch repository, with this whole draft as the extra file (the owner notes
and the two appendices are scanned too):

```
bash scripts/rfc-leak-check.sh <empty scratch repo> HEAD <this draft file>
```

Result: `CLEAN` (exit 0). A probe file with a debt-register label gave `LEAK` (exit 1), so the check reads the extra
file. `bash scripts/check-url-leaks.sh --dry-run`: clean. The only brand word in the RFC text is the author line
("Qariah fork"). Run the check again on the RFC worktree and the PR text before the push; the number may change.

---

# RFC-024: A rotation stage for the Mushaf reader on iOS

| Field   | Value |
| ------- | ----- |
| Status  | Proposed (doc-only; a code PR follows only if Bayaan wants the module) |
| Date    | 2026-10-25 |
| Author  | Omar Zarka (Qariah fork) |
| Related | RFC-016 (`016-expo-sdk-56-native-capability-roadmap.md`: native code where it raises the ceiling); #312 (the orientation-key remount); #391 (the Skia deferred dispose) |

## Summary

When the iPhone or iPad turns while the Mushaf reader is open, the reader shows a wrong picture for about 0.3 s: a cropped page, a squeezed page, a page beside empty space, two pages side by side, a neighbour page, or a blank page. This RFC proposes a small iOS container view, `RotationStage`, that covers the reader during the turn with a snapshot of the old frame, moves the snapshot in step with the UIKit rotation animation, and removes it when the new layout has painted the same page. The user sees one page that turns. On Android and web the stage is a plain `View`. The stage changes nothing while the reader is at rest.

The question for the maintainer is whether Bayaan wants a native module of this size to fix a cosmetic defect of 0.3 s. If the answer is no, this RFC can close and nothing else changes.

## Motivation

- **The reader shows wrong frames at every turn on iOS.** A frame strip of a portrait to landscape turn shows the old page cropped by the new frame, then a blank page, then the new page (see the wireframe below). A turn back to portrait shows a squeezed page, then a blank page. On an iPad, the landscape layout has two facing pages, and the turn shows a seam between them. The wrong pictures last about 0.3 s, the time of the UIKit animation.
- **UIKit moves the frame; React Native does not.** On a rotation, UIKit animates the bounds of the window and of every view that the synchronous Fabric layout pass resizes, from the old size to the new size, in about 300 ms. The app cannot turn this animation off. React Native lays out the new page at the final size at once. So the page has its final size inside a frame that is still moving.
- **The page is not ready when the frame arrives.** Skia paints a page asynchronously. `components/mushaf/main.tsx:613` computes `orientationKey` from the window size, and `main.tsx:1186`, `:1197`, `:1208` and `:1250` remount the four lists on it (#312), so that the reader keeps its page after the turn. The remount unmounts every cell. The new page stays hidden until its text draws, and the paged list needs a few more frames to reach its start page. These are the blank and neighbour pages.
- **iOS 26 adds more animations to the views of the reader during the turn**, under suffixed keys. So a fix cannot find the rotation animations by key name. The stage finds them by their timing (see the guard in "What the iOS stage does").
- **A JS-only fix cannot follow the animation.** Only animations in the same Core Animation timeline as the UIKit morph can keep the picture coherent on every frame. A JS mask (an overlay that fades in and out) hides the blank page but not the cropped or squeezed page, and it cannot match the timing.
- **Evidence.** I reproduced the defect and measured the fix in a fork of Bayaan that has this reader. I used the iOS 18.2 iPhone simulator, and the iOS 26.5 iPhone and iPad simulators, with frame captures of each turn. After the stage, 11 turn windows on iOS 18.2 and 13 on iOS 26.5 showed 0 blank, cropped or overlapping frames in the paged reader, and the reader showed the same page before and after each turn. I did not run Bayaan's own `develop` build; the code that causes the defect is the code on `develop` described above.

## Decision

Add a local Expo module, `modules/rotation-stage`, and a thin wrapper in the reader. Bayaan already carries local Expo modules (`modules/bayaan-car`, `modules/bayaan-restart`, `modules/bayaan-widgets`), so this adds a module of an existing kind.

### 1. The module API

```ts
// modules/rotation-stage/index.tsx
export type RotationStageMapping = {
  token: number; // grows with each turn; the native view never applies an old mapping
  orientation: 'portrait' | 'landscape'; // where the turn goes
  fromX: number; fromY: number; fromWidth: number; // the page text in the old layout
  toX: number; toY: number; toWidth: number; // the page text in the new layout
};

export type RotationStageProps = ViewProps & {
  mapping?: RotationStageMapping | null;
  backdropColor?: ColorValue; // the colour behind the old frame while it moves
  pictureTestID?: string | null; // the view whose portrait picture the stage may keep
};

export type RotationStageHandle = {
  // The page to show has painted in the new layout of turn `token`.
  markReady(
    token: number,
    orientation: 'portrait' | 'landscape',
    options: {testID: string | null; waitForMorph: boolean},
  ): void;
  // The shown view drew again: drop the portrait picture.
  pageDrew(newFrame: boolean): void;
};
```

On iOS the module is a Swift view (about 780 lines). On Android and web `RotationStage` renders a plain `View` and the handle does nothing: the Android window manager runs its own rotation animation from a screenshot.

### 2. What the iOS stage does

When the bounds of the stage flip between portrait and landscape:

1. **Cover.** The stage covers itself with a snapshot of the old frame, on a backdrop of the page colour.
2. **Follow.** When JS sends a `mapping`, the stage animates the snapshot from the old place of the page text to the new place, and the live content (one wrapper view) from the old place to its own place. Both use the begin time, duration and curve of the stage's own bounds animation, so both follow the morph on every frame and match each other. Until the morph ends, a run-loop guard removes the animations that UIKit gives the React views inside the stage for the rotation, before every commit. The guard matches an animation by its timing (the morph's begin time, duration and curve; it runs once, does not repeat and does not stay after its end), not by its key. The animations of the app stay.
3. **Lift.** The stage removes the cover in one place, with a cut. It does so when all of these are true: JS has reported that the page to show has painted in the new layout (`markReady`); the view with the named `testID` sits inside the stage and is opaque (the page list is at that page); two display frames have passed. When the new layout shows less than the snapshot (a phone-landscape page in its scroller, or one portrait page after an iPad spread), JS sets `waitForMorph` and the stage also waits for the end of the morph.
4. **Lift at once.** A touch on the stage, a timeout of 1.5 s, or a resize with no animation (a free window resize) removes the cover at once.
5. **Portrait picture.** A phone-landscape snapshot holds only the top lines of the page. So when a turn leaves portrait, the stage can keep a snapshot of the whole portrait page, and a turn back to portrait shows it under the turn's snapshot until the new page has painted. A stale picture is worse than an empty area, so the stage keeps the picture only when the page is at rest and opaque and has not drawn in the last 0.5 s. JS reports each later draw of the page (`pageDrew`), and the stage drops the picture at once.

### 3. The JS half in the reader

- `MushafRotationStage` (about 320 lines) wraps the four lists in `main.tsx`. It starts a turn when `orientationKey` changes, computes the `mapping`, and calls `markReady` when the page has painted. A page counts only when it is the page the reader was on, painted in a layout of the new orientation.
- `rotationStageGeometry.ts` (about 110 lines) computes the mapping. A Mushaf page in landscape is the portrait page scaled to the width, so one uniform scale and one translation map the text block of the old page onto the text block of the new page. It reads the same layout functions as the page renderers.
- `rotationTurnState.ts` (about 100 lines) holds the pure rules of "when is a turn ready".
- `SkiaPage` and `QCFPage` already call `onReady` when their text has drawn; the reader forwards it to the stage. A new `onDraw` prop, with `pageDrawReport.ts` and `useCommitReport.ts` (about 110 lines), reports each later draw of the page.
- `markReady` waits for the draws that Skia has queued, with the `runAfterPendingDraws` barrier of #391, so that "ready" means "on screen".

### 4. Size

| Part | Lines |
| --- | --- |
| Swift view (`RotationStageModule.swift`) | 781 |
| Module JS, podspec, module config | 168 |
| Reader JS: `MushafRotationStage.tsx`, `rotationStageGeometry.ts`, `rotationTurnState.ts`, `pageDrawReport.ts`, `useCommitReport.ts` | 646 |
| Changes to `main.tsx`: logic (imports, the wrapper, the paint and draw reports, a scroll note) | about 60 |
| Changes to `main.tsx`: the four list branches move one level deeper | about 100, whitespace only |
| Changes to `SkiaPage.tsx` and `QCFPage.tsx` (`onDraw`, a paint report) | about 20 |
| Tests (7 files) | about 1,770 |

The source is about 1,600 lines. The iOS pod links one new static framework. There is no new package dependency.

### 5. What this RFC does not include

- **A separate bug fix: an iPad spread keeps the reader's page.** `onViewableItemsChanged` sets the current page to `spreadPrimaryPage(spread)`, the right (odd) page (`main.tsx:109`, `:924`). So an iPad turn to landscape and back moves page 50 to page 49. A helper, `pageForSpread(current, spreadRight)`, keeps the reader's page when the spread shows it. This is about 15 lines and one test, and it does not need the stage. I will send it as its own PR; this RFC does not depend on it.
- **Android.** The Android window manager already animates the turn from a screenshot. A short blank frame (about 0.4 s) still shows on Android, probably because of the same remount. This RFC does not address it.

## Alternatives considered

- **Do nothing.** The defect lasts about 0.3 s. It is cosmetic, and it is Bayaan's decision whether it is worth 1,600 lines. This is the answer to the question above; the other options assume the answer is yes.
- **A JS mask** (a view that hides the reader during the turn and fades out). Rejected: it cannot follow the UIKit animation on each frame, so it hides the blank page but shows the cropped or squeezed page, and it adds its own flicker.
- **Remove the orientation-key remount (#312).** Rejected: the remount is what keeps the reader on its page after a turn (the pixel offset of a paged list survives while the item width changes). Without it, the reader jumps to another page.
- **Lock the reader to one orientation, or turn off the iOS rotation animation.** Rejected: the first removes a feature that Bayaan has, and the second is not possible for an app: the animation belongs to UIKit.
- **A snapshot cover with no mapping** (cover, then cut). Rejected: the cover would show the old frame at its old size while the screen turns, so the page would be cropped or squeezed in the cover instead of in the live view.
- **A `branding` slot for a fork-supplied container.** Rejected for now: every iOS build has the defect, so a shared stage serves Bayaan too. A slot would move the work to each fork and leave Bayaan with the defect.

## Consequences

- **Positive:** the iOS reader turns with one coherent page on every frame in the paged reader. The mapping code is pure and has unit tests; the native view keeps its rules in one file.
- **Neutral:** Android and web behave as today. At rest the reader looks and acts the same.
- **Negative / risks:**
  - About 1,600 lines of source, a small change in `main.tsx`, and a Swift file that Bayaan must keep working across iOS releases. iOS 26 changed how UIKit adds the rotation animations, and the stage had to handle it.
  - The stage depends on UIKit's behaviour during a rotation: that every animation of the turn has the same begin time, duration and curve (measured on iOS 26.5, iPhone and iPad: 120 to 145 animations a turn, none different). A new iOS release can change this. The stage would then show artifacts again until it is adapted; the cover still lifts when the page is ready, or at the timeout.
  - **Known limits.** In List and Vertical modes, a turn back to portrait still shows the shrinking snapshot over an empty page for 3 to 5 frames (about 9 blank frames before the stage). The stage does not cover Android. It was tested in simulators (iPhone and iPad) and on one physical iPhone. A physical iPad is not confirmed. A resize with no animation (a free window in Stage Manager) lifts the cover at once, which is today's behaviour.

## How we'll know it worked

- A 60 fps screen video of the turn, on an iPhone and an iPad (iOS 18 and iOS 26), shows 0 blank, cropped or overlapping frames in the paged reader. The page number is the same before and after each turn.
- A touch during a turn removes the cover at once, and the live page shows within 1.5 s at most. Twenty fast turns in a loop do not crash.
- A tablet-landscape turn and back keeps an even page (with the separate `pageForSpread` fix).
- The cold start and the scroll speed of the reader do not change: the stage adds no work at rest.

## Open questions

- Does Bayaan want a native module of this size for a cosmetic defect of 0.3 s? This is the main question.
- Where should the wrapper sit? Today it wraps the four lists inside `MushafViewer`, which moves their indentation by one level. A wrapper above `MushafViewer` (in `app/mushaf.tsx`) would leave `main.tsx` nearly unchanged, but it is not known whether the native snapshot works there. I will try it before the code PR, if the answer to the first question is yes.
- Should the Android turn get its own stage later? That is a different mechanism (the window manager owns the animation), and it needs its own RFC.

---

## Appendix A: the wireframe (`docs/rfcs/assets/024-ios-rotation-stage.svg`)

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 470" font-family="Helvetica, Arial, sans-serif">
  <title>A portrait to landscape turn of the reader, frame by frame, without and with the rotation stage</title>
  <defs>
    <clipPath id="s0"><rect x="169" y="115" width="66" height="110" rx="6"/></clipPath>
    <clipPath id="s1"><rect x="328" y="121" width="78" height="98" rx="6"/></clipPath>
    <clipPath id="s2"><rect x="483" y="130" width="98" height="80" rx="6"/></clipPath>
    <clipPath id="s3"><rect x="639" y="136" width="116" height="68" rx="6"/></clipPath>
    <clipPath id="b0"><rect x="169" y="295" width="66" height="110" rx="6"/></clipPath>
    <clipPath id="b1"><rect x="328" y="301" width="78" height="98" rx="6"/></clipPath>
    <clipPath id="b2"><rect x="483" y="310" width="98" height="80" rx="6"/></clipPath>
    <clipPath id="b3"><rect x="639" y="316" width="116" height="68" rx="6"/></clipPath>
  </defs>
  <rect x="0" y="0" width="800" height="470" rx="10" fill="#f7f6f2"/>

  <text x="24" y="34" font-size="15" font-weight="700" fill="#2a2a2a">Turning the phone from portrait to landscape, frame by frame</text>

  <!-- column headers -->
  <g font-size="11" fill="#8a887f" text-anchor="middle">
    <text x="202" y="62">0 ms</text>
    <text x="367" y="62">100 ms</text>
    <text x="532" y="62">200 ms</text>
    <text x="697" y="62">300 ms</text>
  </g>
  <line x1="120" y1="72" x2="780" y2="72" stroke="#d8d6cf"/>

  <!-- row labels -->
  <text x="24" y="150" font-size="12" font-weight="700" fill="#2a2a2a">Today</text>
  <text x="24" y="166" font-size="10.5" fill="#8a887f">the page has its</text>
  <text x="24" y="179" font-size="10.5" fill="#8a887f">final size inside</text>
  <text x="24" y="192" font-size="10.5" fill="#8a887f">a frame that still</text>
  <text x="24" y="205" font-size="10.5" fill="#8a887f">moves</text>

  <text x="24" y="330" font-size="12" font-weight="700" fill="#2a2a2a">With the stage</text>
  <text x="24" y="346" font-size="10.5" fill="#8a887f">a snapshot of the</text>
  <text x="24" y="359" font-size="10.5" fill="#8a887f">old frame follows</text>
  <text x="24" y="372" font-size="10.5" fill="#8a887f">the turn</text>

  <!-- ================= Row A: today ================= -->
  <!-- A0: portrait page -->
  <rect x="169" y="115" width="66" height="110" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#s0)" fill="#c9c7bf">
    <rect x="177" y="127" width="50" height="4"/><rect x="177" y="137" width="50" height="4"/>
    <rect x="177" y="147" width="50" height="4"/><rect x="177" y="157" width="50" height="4"/>
    <rect x="177" y="167" width="50" height="4"/><rect x="177" y="177" width="50" height="4"/>
    <rect x="177" y="187" width="50" height="4"/><rect x="177" y="197" width="50" height="4"/>
  </g>

  <!-- A1: cropped page (final landscape width inside the moving frame) -->
  <rect x="328" y="121" width="78" height="98" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#s1)" fill="#c9c7bf">
    <rect x="334" y="131" width="100" height="4"/><rect x="334" y="141" width="100" height="4"/>
    <rect x="334" y="151" width="100" height="4"/><rect x="334" y="161" width="100" height="4"/>
    <rect x="334" y="171" width="100" height="4"/><rect x="334" y="181" width="100" height="4"/>
  </g>
  <text x="367" y="238" font-size="10.5" font-weight="700" fill="#b4472f" text-anchor="middle">cropped page</text>

  <!-- A2: blank page (the lists remount; the text has not drawn) -->
  <rect x="483" y="130" width="98" height="80" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <rect x="491" y="138" width="82" height="64" fill="none" stroke="#d8d6cf" stroke-dasharray="3 3"/>
  <text x="532" y="238" font-size="10.5" font-weight="700" fill="#b4472f" text-anchor="middle">blank page</text>

  <!-- A3: landscape page -->
  <rect x="639" y="136" width="116" height="68" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#s3)" fill="#c9c7bf">
    <rect x="647" y="146" width="100" height="4"/><rect x="647" y="156" width="100" height="4"/>
    <rect x="647" y="166" width="100" height="4"/><rect x="647" y="176" width="100" height="4"/>
    <rect x="647" y="186" width="100" height="4"/>
  </g>
  <text x="697" y="238" font-size="10.5" fill="#6f6d65" text-anchor="middle">new page</text>

  <line x1="120" y1="258" x2="780" y2="258" stroke="#d8d6cf"/>

  <!-- ================= Row B: with the stage ================= -->
  <!-- B0: portrait page -->
  <rect x="169" y="295" width="66" height="110" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#b0)" fill="#c9c7bf">
    <rect x="177" y="307" width="50" height="4"/><rect x="177" y="317" width="50" height="4"/>
    <rect x="177" y="327" width="50" height="4"/><rect x="177" y="337" width="50" height="4"/>
    <rect x="177" y="347" width="50" height="4"/><rect x="177" y="357" width="50" height="4"/>
    <rect x="177" y="367" width="50" height="4"/><rect x="177" y="377" width="50" height="4"/>
  </g>

  <!-- B1: the snapshot of the old frame, moved and scaled toward the new place -->
  <rect x="328" y="301" width="78" height="98" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#b1)">
    <rect x="332" y="310" width="70" height="80" rx="3" fill="#eceae3" stroke="#3a3a3a" stroke-width="1.2"/>
    <g fill="#b4b2aa">
      <rect x="337" y="317" width="60" height="3.5"/><rect x="337" y="325" width="60" height="3.5"/>
      <rect x="337" y="333" width="60" height="3.5"/><rect x="337" y="341" width="60" height="3.5"/>
      <rect x="337" y="349" width="60" height="3.5"/><rect x="337" y="357" width="60" height="3.5"/>
    </g>
  </g>
  <text x="367" y="418" font-size="10.5" font-weight="700" fill="#2f6f4f" text-anchor="middle">snapshot follows the turn</text>

  <!-- B2: the snapshot closer to the new place; the new page paints behind it -->
  <rect x="483" y="310" width="98" height="80" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#b2)">
    <rect x="488" y="316" width="88" height="68" rx="3" fill="#eceae3" stroke="#3a3a3a" stroke-width="1.2"/>
    <g fill="#b4b2aa">
      <rect x="494" y="323" width="76" height="3.5"/><rect x="494" y="331" width="76" height="3.5"/>
      <rect x="494" y="339" width="76" height="3.5"/><rect x="494" y="347" width="76" height="3.5"/>
      <rect x="494" y="355" width="76" height="3.5"/>
    </g>
  </g>
  <text x="532" y="418" font-size="10.5" font-weight="700" fill="#2f6f4f" text-anchor="middle">new page paints behind it</text>

  <!-- B3: the cover lifts; the live page is where the snapshot stood -->
  <rect x="639" y="316" width="116" height="68" rx="6" fill="#ffffff" stroke="#9a988f" stroke-width="1.5"/>
  <g clip-path="url(#b3)" fill="#c9c7bf">
    <rect x="647" y="326" width="100" height="4"/><rect x="647" y="336" width="100" height="4"/>
    <rect x="647" y="346" width="100" height="4"/><rect x="647" y="356" width="100" height="4"/>
    <rect x="647" y="366" width="100" height="4"/>
  </g>
  <text x="697" y="418" font-size="10.5" font-weight="700" fill="#2f6f4f" text-anchor="middle">cover lifts (a cut)</text>

  <text x="24" y="452" font-size="10.5" fill="#6f6d65">The cover lifts when the page the reader was on has painted in the new layout. A touch, or a timeout of 1.5 s, lifts it at once.</text>
</svg>
```

## Appendix B: the PR title and body

Title (the first line of the PR text file):

```
docs(rfcs): RFC-024 a rotation stage for the Mushaf reader on iOS
```

Body:

```
Adds RFC-024 (doc only). It proposes a small iOS container view, `RotationStage`, that covers the Mushaf reader during a rotation with a snapshot of the old frame, moves the snapshot in step with the UIKit rotation animation, and lifts it when the new layout has painted the same page. Android and web: a plain View. At rest, nothing changes.

RFC: https://github.com/omar-zarka/Bayaan/blob/rfc/024-ios-rotation-stage/docs/rfcs/024-ios-rotation-stage.md

- The defect: for about 0.3 s a turn shows a cropped, squeezed, neighbour or blank page.
- The module: about 780 lines of Swift and about 650 lines of reader JS, plus about 60 lines in `main.tsx`.
- The question: is this worth it for a cosmetic defect? If not, please close the RFC. Nothing else depends on it.
- The iPad spread fix (`pageForSpread`) is a separate, small PR and does not need the stage.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
