# Pocket XR for Mac 0.5.26

- **Text that came out far too small should now be the right size.** With Readability on, macOS could open the floating
  screen at 2880 x 1620 instead of 1440 x 810, so everything on it was half the size it should be. Pocket XR now checks
  each screen when it opens and puts it at the size you chose. From a tester's log (MacBook Air M1). Not yet tried on
  a Mac that shows the problem.
- **Screen ratio.** In Settings, Space, choose 16:9, 16:10, 24:9 or 32:9 screens. A wider screen shows more desktop at
  the same size, with smaller text, so raise Text size or Size to read it. Takes effect when Pocket XR opens again.
  From aaaldo (PR 49). Not yet tried with glasses for this release.
- **A clearer Text size setting.** Readability uses its own text size, so Settings now says that Text size does nothing
  while Readability is on.
- **VITURE Luma Ultra.** Its head tracking does not work on a Mac yet. It needs VITURE's own software, which Pocket XR
  does not include. Settings and the glasses report now say so, and Pocket XR no longer looks for it in the wrong
  place.

If something looks wrong, Help, Send logs to Mike makes a zip of the log to send.

## Install

Download `PocketXR-Mac-0.5.26.zip`, unzip it and move **Pocket XR** to Applications. One app for Intel and Apple
Silicon, signed with a Developer ID and notarised by Apple.

Pocket XR is a community project, not made by or affiliated with XREAL or VITURE.
