# Night Shift in the glasses

Pocket XR draws the screens in the glasses itself. macOS's Night Shift is applied by the display pipeline and does
not reach the glasses' own display, so the glasses keep a cool white while the Mac's screen warms.

**Settings, Picture, Night Shift in the glasses** (off by default) makes the glasses follow the Mac's Night Shift: the
same schedule, the same warmth, and the same "Turn on until tomorrow". The schedule and the warmth stay in System
Settings, Displays, Night Shift. Pocket XR only reads them and never changes them.

## The private API

Night Shift has no public API. Like Lunar, Pocket XR uses `CBBlueLightClient` from
`/System/Library/PrivateFrameworks/CoreBrightness.framework`, loaded at runtime with `dlopen` and messaged through
the Objective-C runtime. Unlike Lunar, Pocket XR calls no setters: no `setEnabled:`, `setStrength:`, `setMode:` or
`setSchedule:`.

`getBlueLightStatus:` fills a 40-byte C struct. Pocket XR passes a 64-byte buffer and reads these offsets, measured on
macOS 27.2.1:

| Offset | Field |
| --- | --- |
| 0 | `BOOL active` (on now, from the schedule or "until tomorrow") |
| 1 | `BOOL enabled` (the manual switch; logged, not used to decide) |
| 2 | `BOOL sunSchedulePermitted` |
| 4 | `int mode` (0 none, 1 sunset to sunrise, 2 custom) |
| 8, 12 | custom start hour, minute |
| 16, 20 | custom end hour, minute |
| 24 | `unsigned long long disableFlags` |
| 32 | `BOOL available` |

`getCCT:` gives the colour temperature macOS is asking for, and `getStrength:`, `getWarningCCT:` and
`getWarningStrength:` are the fallback when `getCCT:` is missing. The measured range is 2700 K to 6000 K, with 4100 K
at the halfway point. `getBlueLightStatus:` and `getCCT:` need no extra permission.

On macOS 27.2.1, a scheduled Night Shift at 17:13 reported `active = 1`, `enabled = 0`, mode 1, 22:00-07:00,
available, 2700 K. That is why the code uses `active`, not `enabled`. The four states to check on a new macOS are:
off, scheduled but outside its window, scheduled and inside its window, and "Turn on until tomorrow".

## The tint

The renderer multiplies every colour it draws by three per-channel gains, the same shape as a gamma table. The gains
are worked out on the CPU from the CCT and passed in the panel uniforms; the shader does one multiply per pixel. They
are normalised on 6500 K, so 6500 K is neutral and 6000 K (Night Shift's coolest) is slightly warm:

| CCT | R | G | B |
| --- | --- | --- | --- |
| 2700 K | 1.000 | 0.656 | 0.350 |
| 4100 K | 1.000 | 0.820 | 0.682 |
| 6000 K | 1.000 | 0.969 | 0.947 |

The gains come from a black-body white-point approximation. They are a first approximation: compare a white page on
the Mac's screen and in the glasses at 2700 K, 4100 K and 6000 K, and tune the gains if they do not match. If a
diagonal gain is not close enough, the next step is a 3x3 chromatic adaptation matrix applied in linear light.

## What to prove with glasses and on Intel

- The glasses and the Mac's screen have the same dominant colour at 2700 K, 4100 K and 6000 K.
- The glasses' display is not already tinted by macOS Night Shift, and ScreenCaptureKit does not already capture the
  tint; either would apply the warmth twice.
- The sunset and sunrise changes are not a hard jump. If `getCCT:` reports the target immediately while macOS ramps,
  add a local ease of 30 to 60 seconds.
- `getBlueLightStatus:` and `getCCT:` stay fast enough on the Intel MacBook Air that the 0.25 s tick does not stall.
  If they do not, move the reads to a serial background queue.
- macOS 14 reports the same status layout as macOS 27.2.1.

`PocketXR --night-shift-test` prints what macOS reports and the gains the glasses would draw, without glasses and
without changing anything.
