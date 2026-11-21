# Critique — sprint 55 task 1, the update card

## Round 1

A (all 5 cells) · T1 · The filled "Update" button is 36 pt tall, and the note names no hitSlop · Make the button 44 pt tall, or add hitSlop 8 top and bottom and name it in the note (rule A5).
fixed: the notes of A.html and B.html name hitSlop 8 top and bottom on the Update control (36 + 16 = 52 pt).

B (all 5 cells) · T1 · The outlined "Update" chip is 32 pt tall in the 52 pt banner, and the note names no hitSlop · Add hitSlop 8 top and bottom, and name it in the note (rule A5).
fixed: the same note (32 + 16 = 48 pt).

A (all 5 cells) · H3 · The "Update" button label is 13 pt Bold. 13 pt is not in the type scale, and a label is Medium · Use 14 pt Medium (rules T1, T2).
fixed: the button label is 14 pt Medium (`.primary`).

B (all 5 cells) · H3 · The banner title is 14 pt SemiBold, but A uses Bold; the chip label is 13 pt SemiBold · Make the title Bold, and the chip label 14 pt Medium (rule T2).
fixed: the banner title is Bold; the chip label is 14 pt Medium.

A-light-a10s, A-dark-a10s, A-rtl-a10s · T4 · The filled "Update" button sits at the leading edge · Align it to the trailing edge of the card, below the close button, with 8 pt or more between them (rules C1, A5).
fixed: the button sits in its own row at the trailing edge (left in RTL), below the close button.

Verdict: FIX 5 (all fixed).

## Round 2
A (all 5 cells) · T3 · The Update button's hitSlop (8 pt on top) brings its touch area to 4 pt below the 44 × 44 close button; the visible gap is 12 pt · Set the Update button's top margin to 14 pt so that the touch areas are 8 pt apart.
fixed: `.primary` top margin 14 pt (was 10 pt); the touch areas are now 8 pt apart. The cells were rendered again.

Verdict: FIX 1 (fixed). No third round: the one round-2 finding was a 4 pt margin, fixed as the critic wrote it. The owner sees this note.
