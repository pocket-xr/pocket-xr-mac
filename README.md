# Pocket XR for Mac

Your Mac's apps on your XR glasses, as screens held still in space while you turn your head.

It is the Mac version of [Pocket XR](https://github.com/pocket-xr/pocket-xr), the free and open source spatial desktop
for Android phones, and of [Pocket XR for Steam Deck](https://github.com/pocket-xr/pocket-xr-deck). Same glasses,
same rules, no account and no paid tier.

> **Still early.** Pocket XR for Mac is developed with the **XREAL Aura on an Intel MacBook Air (macOS 14)**. There it
> showed one to three screens, 3D, head tracking, Steady mode, the control panel, saved arrangements, the launcher,
> Pocket mode, a game controller, and hand tracking with the Aura's camera and with the Mac's own. Users have reported
> the **XREAL 1S on a MacBook Pro with an M4 Pro**, the **XREAL Aura on a MacBook Pro with an M3 Pro**, the **XREAL
> Air on a MacBook Air** and the **VITURE Luma Ultra** showing their screens (see [Glasses](#glasses)). If you try it,
> please use **Send logs to Mike** in the menu, whether it works or not.

## Download

1. Download `PocketXR-Mac-0.5.20.zip` from [Releases](https://github.com/pocket-xr/pocket-xr-mac/releases/latest) and
   open it. Move **Pocket XR** to Applications.
2. Plug your glasses in and open Pocket XR. It lives in the menu bar, under a pair of glasses.
3. macOS asks to allow **Screen Recording**: allow it in System Settings, Privacy & Security, Screen Recording, then
   open Pocket XR again. It is how Pocket XR shows your screens in the glasses.

Needs macOS 14 or newer. One app for Intel and Apple Silicon Macs (on Apple Silicon, users' reports so far: an
M4 Pro with the XREAL 1S and an M3 Pro with the XREAL Aura).

## Show this Mac on your phone

New in 0.5.0: Pocket XR on your phone can show this Mac's screens in the glasses, with no Sunshine and no separate PC
helper. Allow the phone once on the Mac, then allow Pocket XR under **Screen & System Audio Recording** and
**Accessibility** when it asks. Each phone PC screen gets its own virtual screen here, at the shape of the phone's window.
Pocket XR replaces the old **Pocket XR PC helper** app: it offers to quit it, and you can then move it and Sunshine to
the Bin. Seen working with one phone and an Intel MacBook Air; see [the release notes](docs/release-notes-0.5.0.md) for
what is untested.

**Waking this Mac from your phone** (Wake-on-LAN, new in [0.5.1](docs/release-notes-0.5.1.md)): once paired, the phone learns this Mac's network address and, when
the Mac does not answer, sends it a wake packet. macOS wakes for it only with **Wake for network access** on (System
Settings, Battery, Options; on a desktop Mac, Energy). On a MacBook that is only while it is plugged in. A MacBook with
its lid closed sleeps unless an external display is connected. Pocket XR's menu (**Show this Mac on your phone**) says
whether the setting is on; Pocket XR never changes it. Seen working with an Intel MacBook Air on its adapter, lid open:
the phone woke it, its screen came on, and the picture came about 4 s after the stream started. On battery it did not
wake. When a stream starts, Pocket XR wakes the Mac fully (the phone's packet alone wakes it with its screens off) and
keeps it awake until the stream ends. Not tried: a desktop Mac, Ethernet, or a closed lid with an external display.

**Reaching this Mac from away from home** (Tailscale or the like): a wake packet only travels on the local network, and
a sleeping Mac's Tailscale is asleep too, so the phone cannot wake it from elsewhere. Turn on **Stay awake on the power
adapter** (Settings, Help, Pocket XR, or the menu under **Show this Mac on your phone**). While the Mac is plugged in, it
then does not sleep when left idle; its screen still can, and on battery it sleeps as usual. It uses some power. Closing
a MacBook's lid still sleeps it unless a display is connected. A tester reached a Mac Studio over Tailscale from the
XREAL Aura's puck on a phone's hotspot (December 2026), with laggy picture. Tailscale sends traffic through its relay
servers (DERP) when it can't link the two ends directly; on the Mac, `tailscale ping <the other device's name>` says
`via DERP` when relayed. Turning on UPnP or NAT-PMP on the home router, or forwarding UDP 41641 to the Mac, usually gives
a direct link ([Tailscale's guide](https://tailscale.com/kb/1082/firewall-ports)). Not yet tried by us.

## How it works

Pocket XR adds 1 to 6 screens to your Mac, to the right of its own screen. Move the pointer off the right edge and
it is on them: drag apps there, click and type as usual. In your glasses, those screens float in front of you and
stay put as you turn your head. With glasses that do 3D side by side, they sit at a real depth.

## Build

On a Mac with macOS 14 or newer and Xcode (or its command line tools):

```bash
scripts/make-cert.sh
```

That makes a signing certificate for testing, once, so macOS remembers Pocket XR's Screen Recording permission
between builds. Then:

```bash
scripts/core-check.sh
```

```bash
scripts/make-app.sh
```

The app's translations live in `Resources/Localization/Source` as String Catalogs and are compiled into the committed
`.lproj` files that `make-app.sh` puts in the bundle. To change a translation, edit the catalog, then run
`scripts/localize.sh` and `scripts/localize-check.sh` on a Mac with Xcode. The generated files stay in the repository,
so building with only the command line tools still works; see [Localization](docs/LOCALIZATION.md).

On a Mac with only the command line tools, where `swift build` stops at "Invalid manifest", build without SwiftPM:

```bash
scripts/make-app.sh direct
```
```bash
open "build/Pocket XR.app"
```

The first time, macOS asks to allow Screen Recording: allow it in System Settings, Privacy & Security, Screen
Recording, then open Pocket XR again.

Check the glasses and head tracking on their own, in Terminal:

```bash
"build/Pocket XR.app/Contents/MacOS/PocketXR" --usb
```

```bash
"build/Pocket XR.app/Contents/MacOS/PocketXR" --imu-test
```

## Use

Pocket XR lives in the menu bar, under the glasses icon. A two minute tour opens the first time and stays in the menu.

- **Recentre**, **Steady mode**, **3D side by side**.
- **Layout**: side by side, main + side, stacked or theater. **Bigger**, **Smaller**, **Nearer**, **Further**, **More
  curve**, **Less curve**.
- **Tracking**: Body Anchor (screens stay in the room) or Smooth Follow (they drift back in front of you), or off.
- **Screens**: 1, 2 or 3.
- **Text too small?** **Text size** (Settings, Space, Screens: 125% or 150%) draws everything larger on every screen,
  sharp, without making the screens wider. **Nearer** and **Further** only change how far away the screens look: each
  keeps its width as seen, so they do not make text larger.
- **Screen ratio** (Settings, Space, Screens): 16:9 (1920 x 1080), 16:10 (1920 x 1200), 24:9 (2880 x 1080) or
  32:9 (3840 x 1080). A wider ratio gives more desktop at the same Size, with smaller text; **Sharper text** doubles
  the pixels. Takes effect when Pocket XR opens again.
- **Readability** (Settings, Space, Screens): one screen at 1440 x 810, as wide as 1440 of your glasses' pixels, so
  each screen pixel is one glasses pixel and text is larger (0.5.18 fits the width to the glasses).
- **Lost the pointer?** A ring in the glasses shows where it lands each time it moves onto a floating screen (0.5.17).
  Control-Option-P brings it to the screen you look at, and a click on a screen in the control panel's map sends it
  there.
- **This Mac's screen in the glasses** (Settings, Space, Screens; off by default): one more screen, left of the
  others, showing the Mac's own screen as it is, so it can be read in the glasses without moving apps over (0.5.17,
  not yet tried with glasses).
- **Depth between windows** (Settings, Picture, 3D; off by default; not yet tried with glasses): in 3D side by side,
  each window on a screen is drawn a little behind the one in front of it, and the desktop behind them all, so the
  windows stand apart as things at different distances do. The front window, the menu bar and menus stay at the
  screen's own distance; with Stage Manager on, its strip of waiting apps is one level behind the windows on the
  stage. Each level back is the same step of 1 / distance, so the same shift between the eyes on a
  near or a far screen: about 2.5 pixels a level at the usual amount, 5 at the most. Pocket XR reads only where the
  windows are and their order (no titles, nothing in them), about thirty times a second while it is on.
- **Settings…**: a live picture of your Space, presets, eye distance, brightness, the glow around the screen you look
  at and its colour, edge fade, head scroll, pointer follows head, the tracking readings, a Glasses report, settings
  saved to and restored from a file, open at login.
- **Tour of Pocket XR**, **Send logs to Mike** and **Quit and put the glasses back**.

A **control panel** on the Mac's own screen holds all of it in one place: a map of the displays (click a screen to
send the pointer there), a pad to drag the screens and pinch or scroll to resize them, saved arrangements, and one
screen more or fewer. Holding Control and Option, moving the pointer carries the screens and scrolling resizes them.

- **Launcher** (Control-Option-Space): your Mac's apps on a floating screen, with pinned apps and search as you type.
- **Pocket mode** (Control-Option-K): the Mac's own screens go black and the pointer stays on the floating screens.
- **Game controller**: a remote for the Space while the left stick is held in. Right stick moves the screens, the
  triggers resize them, the buttons recentre, change layout, switch Steady mode and open the launcher.
- **Hand tracking** (Control-Option-H): point and pinch, seen by the glasses' camera, or by the Mac's camera turned
  to face you (an air trackpad). A pinch clicks once Pocket XR is allowed under Accessibility. On a 2018 MacBook Air
  it finds a hand three or four times a second with the Aura's camera.
- **Taps on the glasses** (Settings, Head tracking; off by default): tap the frame twice to recentre, three times to
  switch the view (Steady mode on or off where the glasses have it, else Body Anchor and Smooth Follow in turn). Read
  from the head tracking stream, so it needs head tracking. **Tap sensitivity** beside it: higher for softer taps.
  Not yet tried on a Mac with glasses.

Every control has a key that works in any app, all with Control-Option: R recentre, S Steady mode, = and - size,
] and [ distance, . and , curve, L next layout, D 3D, P pointer to the screen you look at, Space the launcher,
K Pocket mode, H hand tracking. Any of them can be changed in Settings, Shortcuts (for keys another app
already uses).

Left on the phone: window gestures on a trackpad drawn on the phone, the on-screen gamepad and game keys, and PC VR.

To see every tour step and settings pane as pictures, without glasses:

```bash
"build/Pocket XR.app/Contents/MacOS/PocketXR" --render-ui ~/Desktop/pocket-xr-pictures
```

To check Depth between windows without glasses (this Mac's windows and their levels, then made-up windows drawn off
screen in 3D, each level checked against where it should be for each eye):

```bash
"build/Pocket XR.app/Contents/MacOS/PocketXR" --window-depth ~/Desktop/pocket-xr-depth.png
```
## Glasses

| Glasses | Head tracking | 3D side by side |
| --- | --- | --- |
| XREAL Aura | Yes, seen working | Yes, Pocket XR turns it on, seen working |
| XREAL Aura on an M3 Pro MacBook Pro | A user's report (December 2026): works, plugged straight in. Small text in Steady mode was blurry below about 90 % until 0.5.17 | Not said |
| XREAL 1S | A user's report (M4 Pro MacBook Pro, Nov 2026): works, three screens; head tracking not said | 3D showed everything in the middle until 0.5.9; not yet retried |
| XREAL One, One Pro, One Pro+ | Written, not tried on a Mac | Written, not tried on a Mac |
| XREAL Air | A user's report (MacBook Air): head tracking ran, and screens showed once Pocket XR found the display macOS names "Air" (0.5.3); Smooth Follow half screens fixed in 0.5.5 | From the glasses' own menu |
| XREAL Air 2, Air 2 Pro, Air 2 Ultra, other VITURE models | Experimental switch in Settings, not tried on a Mac | From the glasses' own menu |
| VITURE Pro 2 | Works on a Mac: 3D, and head tracking with the experimental USB HID switch | From the glasses' own menu |
| VITURE Luma Ultra | A user's report ([#21](https://github.com/pocket-xr/pocket-xr-mac/issues/21), 0.5.11): two screens shown; head tracking not tried (the switch was off). Hand tracking worked with the USB camera setting, mirrored. A second user (M1 MacBook Air, 0.5.25, December 2026): no head tracking. It is not read over USB HID; its pose needs VITURE's own software (see below) | From the glasses' own menu |
| VITURE Pro XR, Pro, Luma, Luma Pro, Luma XR (first generation) | Experimental switch in Settings, their own protocol (0.5.16, from a Pro XR user on an M1 MacBook Air with no head tracking), untested on a Mac | From the glasses' own menu |
| XBX A01+ | A user's report ([#43](https://github.com/pocket-xr/pocket-xr-mac/issues/43), December 2026): head tracking works with the experimental USB HID switch on. It can take 6 to 8 seconds to start | From the glasses' own menu |
| XBX A01 | Experimental switch in Settings, untested | From the glasses' own menu |

USB HID head tracking for the XREAL Air family, the XBX and VITURE (including the Pro 2) is off until **Head tracking
for XREAL Air and VITURE (USB HID)** is turned on in Settings. macOS may also want Pocket XR allowed under Privacy &
Security, **Input Monitoring**. If no head tracking comes, the glasses report (control panel) says why: the HID device
it looked for, whether it opened, whether the start was taken, and Input Monitoring.

The **VITURE Luma Ultra** is different: it has no motion stream of its own to read, and VITURE's software works its
pose out on the computer. While one is plugged in, Pocket XR listens on 127.0.0.1:4242 for that pose from another
program on the same Mac, in OpenTrack's UDP packet: six little endian doubles, x y z, then yaw, pitch and roll in
degrees (x north, y west, z up; yaw positive to the left, pitch positive down). Only the turning is used. There is no
such program for the Mac yet, so the Luma Ultra has no head tracking on a Mac today.

Settings on the glasses themselves, as on Android:

**Steady mode**, where the glasses hold the picture still themselves, is written for the Aura and the One series as on
Android. It was seen working with the Aura on a Mac on 16 November 2026; the One series has not been tried on a Mac.
Pocket XR remembers whether you left Steady mode on and turns it back on when the glasses connect, and the control
panel's **Screen gap** sets the space between screens in Steady mode.

- **XREAL Aura:** nothing to do.
- **XREAL One series:** use **Follow** mode and turn **Stabilizer off** in the glasses' menu.

## What it sends to the glasses

Pocket XR reads the glasses' motion. On the Aura and the One series it also sends the settings Pocket XR on Android
has already proven: 2D and 3D, Ultrawide, screen size, Spatial Anchor and follow mode. It never sends a firmware
command or a guessed one.

## Thanks

People whose reports led to fixes:

- **BlackSniper7** (Reddit): the XBX A01+ glasses report that led to XBX A01 and A01+ head tracking (0.5.0, 0.5.2).
- **Pierre Zammit**: testing the Steam Deck version with his XBX A01+ and sending logs, which led to the XBX's controller
  heartbeat (0.5.2), and logs from Windows that showed the XBX's display name, which led to looking for it by that
  name (0.5.6).
- **MiaRabbitFan** (Reddit): the XREAL Air glasses report (0 reports a second) that led to the Air's start command
  fix and the clearer head tracking line in the Glasses report (0.5.0).
- **Dmitriy Cherdantsev**: logs from his XREAL Air on a MacBook Air, which showed Pocket XR never found the Air's
  display, named just "Air" by macOS (0.5.3), the idea for Readability (0.5.4), and the report that Smooth Follow
  showed half of each screen (0.5.5).
- **Accurate_Citron_774** (Reddit): the first Apple Silicon report, with the XREAL 1S on an M4 Pro, which led to Text
  size (0.5.8), the 3D switch (0.5.9) and the fix for a screen showing itself inside itself (0.5.13).
- **Pierre Zammit**, again: asking for taps on the glasses (0.5.8) and recording his taps' values (0.5.10).
- **Woodboah** (Reddit): this Mac's own screen as a PC screen on the Aura's puck, and apps opening on the PC screen
  (0.5.14); and external monitors, with **aaronstockdale** (0.5.15).
- **corvusmod**: the first VITURE report, with the Luma Ultra ([#21](https://github.com/pocket-xr/pocket-xr-mac/issues/21)).
- Reddit users with a VITURE Pro XR on an M1 MacBook Air (VITURE head tracking, 0.5.16) and an XREAL Aura on an M3
  Pro MacBook Pro (sharper small text in Steady mode, 0.5.17).

## Licence

GPL-3.0, as Pocket XR. Pocket XR is a community project, not made by or affiliated with XREAL or VITURE.

`glasses-bridge/` is a separate program under the Apache License 2.0, with its licence beside its source.

The part that lets your phone show this Mac's screens (`Sources/PocketXR/Host*.swift`, `Sources/CHostNet`) speaks
the same protocol as Moonlight, and is compatible with Moonlight clients. It is ported in part from LizardByte's
Sunshine and ClassicOldSong's Apollo (both GPL-3.0), through Pocket XR for Windows' host. It also uses two pieces of
moonlight-common-c, each with its own MIT licence beside its source: ENet by Lee Salzman (`Sources/CHostNet/enet/LICENSE`)
and nanors by Joseph Calderon (`Sources/CHostNet/nanors/LICENSE`).
