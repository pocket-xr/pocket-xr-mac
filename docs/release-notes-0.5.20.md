# Pocket XR for Mac 0.5.20

- **VITURE Pro 2 XR Glasses are recognised as their own model.** The Pro 2 (USB 35CA:1301) is VITURE's second generation
  beside the Beast. Its raw motion stream is the protocol Pocket XR already reads, on its one HID interface, 0. The
  glasses are named "VITURE Pro 2" in Settings and in the Glasses report. **Head tracking starts with the glasses,
  without the experimental USB HID switch**, which stays for the XREAL Air family and other VITURE models. Tested on a
  VITURE Pro 2 on a Mac.
- **Motion sensor settings** (Settings, Glasses): each pair keeps its own axis map and sensitivity. Automatic uses the
  model's own layout. A custom map says which sensor axis each app axis reads (x right, y up, z back) and with which
  sign; choosing an axis another row uses swaps the two. Sensitivity is 25% to 300%, with its own value for pitch, yaw
  and roll. 100% keeps the glasses' own motion. Higher makes the screens move more for the same head turn.
- **Mount roll and mount pitch** correct a sensor mounted at an angle against the display. **Level now** measures them
  while the glasses are held level; the sliders can also be set by hand. This keeps a yaw from turning into a roll.
- **Three taps switch view is off by default** (Settings, Head tracking, under Taps on the glasses). A double tap that
  catches a third jolt no longer switches Body Anchor and Smooth Follow by accident; the menu and shortcut still do.
  Turn it on to use three taps for Steady mode, or Body Anchor and Smooth Follow.
- The axis map and sensitivity are applied before the fusion draws a pose. A change of axes restarts head tracking so
  the gyro bias is learnt in the new head axes; a sensitivity change takes effect at once. The log and the Glasses
  report say which map and sensitivity are in use.
- **Recentre puts the middle of the screen you are looking at in the centre of the view**, on every axis: yaw, pitch
  and roll. It uses the screen under the gaze, or the nearest one between screens. This fixes a view that stayed above
  or below the centre after recentring.
- The VITURE Pro 2 starts with **x left, y back, z up**, measured on the Pro 2. The custom map is there to correct that
  if another pair shows a different layout.
- For VITURE head tracking on other models, turn on **Head tracking for XREAL Air and other VITURE models (USB HID)**
  in Settings. The Pro 2 starts its own.

The VITURE glasses' camera fixes from 0.5.19 are unchanged.

## Install

Download `PocketXR-Mac-0.5.20.zip`, unzip it and move **Pocket XR** to Applications. One app for Intel and Apple
Silicon, signed with a Developer ID and notarised by Apple.

Pocket XR is a community project, not made by or affiliated with XREAL or VITURE.
