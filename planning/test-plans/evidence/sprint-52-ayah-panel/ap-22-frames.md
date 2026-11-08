# AP-22 — touch-target frames (uiautomator bounds; 1066 dp window, 1.5 px per dp)

| Control | Bounds (px) | Size (dp) | 44 dp? |
|---|---|---|---|
| Close panel (`ayah-panel-close`) | [1522,55][1588,121] | 44 × 44 | yes |
| Tafseer segment (`ayah-panel-tab-tafsir`) | [1096,139][1252,196] | 104 × 38 | no — height 38 |
| Reflections segment | [1252,139][1409,196] | 105 × 38 | no — height 38 |
| Personal Notes segment | [1409,139][1566,196] | 105 × 38 | no — height 38 |
| Segmented control track (style `segments`) | about [1091,134][1570,201] | 319 × 44 | the track only |
| Add Personal Note (`ayah-panel-add-note`) | [1091,224][1389,290] | 199 × 44 | yes |
| Verse-card ••• in the list view ("More options for ayah 67:1") | [1252,24][1297,71] | 30 × 31 | see step 2 |
| Card (800 dp, 2 px per dp): segments | [287,820][629,896] | 171 × 38 | no — height 38 |
| Card: Close panel | [1255,710][1343,798] | 44 × 44 | yes |

## Step 2 — taps outside a frame that is under 44 dp

- Segments: a tap 1 dp above the Reflections segment (y = 137 px) and 1 dp below the Personal Notes segment (y = 198 px) did not change the tab; a tap 3 dp above Tafseer (y = 134) also did nothing. So the touch area of a segment is its 38 dp frame. Code read to explain the result: `components/mushaf/ayah-panel/AyahSidePanel.tsx` styles `segments` (`minHeight: 44`, `padding: 3`) and `segment` (`minHeight: 38`), no `hitSlop` on the segment `Pressable`.
- Verse-card •••: see the line added below after the list-view tap test.
- Verse-card ••• (List + Vertical, 1066 dp, frame [1252,1024][1297,1070] for 67:2): a tap 5 dp to the right (x = 1304), 5 dp above (y = 1018) and 6 dp to the left (x = 1243) of the frame each opened the verse actions for 67:2; a tap on the card 100 dp away (x = 1150) opened nothing. So the ••• has a touch area of about 44 dp (hitSlop). PASS for the •••.
