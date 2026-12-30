# Changelog

Earlier versions: docs/release-notes-0.3.0.md, -0.4.0.md and -0.4.1.md.

## 0.5.27

Details: [docs/release-notes-0.5.27.md](docs/release-notes-0.5.27.md). From a tester's report and logs on 0.5.26 (MacBook
Air M1, VITURE Luma Ultra), and a request from a tester with an XREAL Aura. Nothing here has been tried on a Mac with
glasses yet.

- **The screens stay level after a recenter with the head tilted.** A recenter by hand took the head's whole pose as one
  fixed turn. With the head 20 degrees down, the room was then tilted by those 20 degrees and the screens leant more the
  further you looked to a side. The heading is now taken about the room's upright, the pitch about the head's own
  sideways axis, and the roll on the head's side, so the screen you look at still comes to the middle, level.
- **Text keeps its size when you switch to 3D.** The glasses' display is plugged in again by a 3D switch, and macOS then
  put the floating screens back at all of their pixels with no doubling, so everything was half the size until a restart.
  0.5.26 put this right only when the screens were first placed. They are now looked at again after each switch. A size
  you picked in System Settings is left alone.
- **PC screens: your voice can reach the Mac.** With Microphone turned on for a PC screen in Pocket XR on Android, the
  glasses' or phone's microphone plays into BlackHole, a free virtual microphone you install on the Mac. Pick BlackHole
  2ch as the microphone in the app that should hear you. Asked for by a tester with an XREAL Aura. A first version for
  testing. It needs an Android version that is not out yet. Not tried with glasses.

## 0.5.26

Details: [docs/release-notes-0.5.26.md](docs/release-notes-0.5.26.md). A tester's report (PR 74), and a pull request
from aaaldo.

- **Screens at the size they were asked for.** macOS could open a floating screen at all of its pixels with no
  doubling, so text was half the size meant. Seen in a tester's log (MacBook Air M1, macOS 27, VITURE Luma Ultra):
  Readability asked for 1440 x 810 HiDPI and the screen came out at 2880 x 1620 points. When the screens are first
  placed, each one's mode is now read, and one of the size asked for is picked from the modes macOS lists if it
  differs. The log says what was asked, what macOS opened and what was changed. A size picked later in System Settings
  is left alone. Not yet tried on a Mac that shows the fault.
- **Text size says when it does nothing.** Readability uses its own size, so a note now says so under Text size while
  Readability is on.
- **Screen ratio** setting: 16:9, 16:10, 24:9 or 32:9 floating screens. Takes effect when Pocket XR opens again.
  From aaaldo (PR 49). Not tried with glasses for this release.
- **VITURE Luma Ultra: no longer looked for over USB HID.** The same log shows macOS lists no HID device for it, so
  the USB HID switch could never work. Its pose is worked out by VITURE's own software on the computer. With a Luma
  Ultra plugged in, Pocket XR now listens on 127.0.0.1:4242 for that pose (OpenTrack's UDP packet, as XR Linux Driver
  sends on Linux) and turns the screens with it. Position is not used. Nothing for the Mac sends it yet: that needs a
  separate program with VITURE's software. Settings and the glasses report say this. Tested with made-up poses only,
  not with glasses.

## 0.5.25

Details: [docs/release-notes-0.5.25.md](docs/release-notes-0.5.25.md). Two pull requests from aaaldo.

- **Recenter on the screen being looked at.** Recenter centres the screen the head points at (the drawn pose, so
  Smooth Follow's anchor is included), or the nearest one between screens, in yaw and pitch. A recenter by hand takes
  the whole head pose, roll included. The startup recenter and the one when the gyro bias is first known take only
  the heading, so the room stays level with gravity. The "Recentre follows head tilt" setting and its 15 degree
  threshold are removed. From aaaldo (PR 51).
- **Motion sensor tuning per glasses model.** A custom axis map (a signed permutation kept to a proper rotation) and
  yaw sensitivity, 25% to 300%, saved per USB vendor and product id. Pitch and roll stay at 100% because gravity
  corrects them. Behind Show sensor settings, off by default. From aaaldo (PR 48).
- Built on the Intel Air with both PRs on 0.5.24; the core checks pass (1875). Neither PR has been tried with glasses.

## 0.5.24

Details: [docs/release-notes-0.5.24.md](docs/release-notes-0.5.24.md). Issue #33, Mike's plug-in blinks, and four pull
requests from aaaldo.

- **Restart and HiDPI on Intel Macs (issue #33).** Restart waited for nothing: the new copy opened before the old one
  quit, so both ran for a moment. A small shell now waits for the old process to exit (30 s at most). The virtual
  displays' real mode is read back once it is ready (it reads 1x1 straight after apply) and the layout and capture
  use it. PR 52. Tried with the Aura on the Intel Air: Text size 125% and Restart, one process at a time, both eyes
  the same, head tracking, no black area after unplugging.
- **Fewer display changes on a plug-in.** A replug restarts as soon as the glasses are on USB, before unmirroring.
  New virtual displays are arranged once, after 3 s. No faster 2D refresh switch while 3D is on its way. The Mac's
  built-in screen mode is put back in the same change that unmirrors it. PR 53. Tried with the Aura: Mike still saw
  about 5 blinks. macOS's mirroring and the Aura's 2D to 3D switch remain, and on replugs the Aura renegotiated its
  link twice more with no command from Pocket XR before it (not explained).
- **VITURE Pro 2** as its own model: axes, HID interface 0, 50 degree diagonal. From aaaldo (PR 44), measured on a Pro 2.
- **Three taps switch view** is a setting, off by default. From aaaldo (PR 46).
- **Live movement visualisation**: yaw right positive, roll shown, the head before Smooth Follow's anchor. From aaaldo (PR 47).
- **Smooth Follow speed**, 1% to 100%, default 100%. From aaaldo (PR 50).
- PRs 44, 46, 47 and 50 have not been tried with glasses.

## 0.5.23

Details: [docs/release-notes-0.5.23.md](docs/release-notes-0.5.23.md). Four pull requests from outside contributors.

- **French.** The UI is localised through String Catalogs (Resources/Localization/Source) compiled into committed
  `.lproj` files, so the command line tools build still works. English and French, 626 strings. Locale-aware numbers
  and dates. Checks in scripts/localize-check.sh (needs Xcode). From aaaldo (PR 37). See docs/LOCALIZATION.md.
- **App icon** (Resources/AppIcon.icns, the logo from pocket-xr/pocket-xr docs/brand). From aaaldo (PR 38).
- **Depth between windows** in 3D side by side, off by default (Settings, Picture). Reads only window positions and
  order, no titles or contents. Ported from the Windows app by Felix3322 (PR 42).
- **Head scroll in Steady mode** now spans the least to the greatest yaw, so it reaches every floating screen when
  This Mac's screen is shown. From Felix3322 (PR 41).
- Compiled on the Intel Air, the core checks pass (1775) and the app opens in English and French. Not yet tried with
  glasses.

## 0.5.22

Details: [docs/release-notes-0.5.22.md](docs/release-notes-0.5.22.md). From 90hex's report on 0.5.21 (XREAL 1S on a
MacBook, 6 Dec 2026): half screens, a blank screen in front, Settings lost, and glasses that stayed broken after
quitting until macOS's display settings file was deleted.

- **Glasses set to mirror the Mac's screen.** His glasses mirror the Mac's screen whenever they are plugged in.
  Pocket XR covers the glasses' display with its own picture, and only logged the mirroring: with the Mac's screen
  leading the set macOS does not list the glasses at all, and with the glasses leading it the Mac's own screen shows
  Pocket XR's picture too, so Settings cannot be found. The glasses (or the Mac's screen mirroring them) are now taken
  out of mirroring while Pocket XR runs (DisplayMirror). With no glasses screen listed, the one display that mirrors
  and is neither the Mac's nor Pocket XR's is taken for the glasses; with two such it guesses at neither.
- **Display changes last only while Pocket XR runs.** Taking out of mirroring, the glasses' 2D / 3D display mode and
  the arrangement beside the Mac's screen were made "for the session" and outlasted a quit. They are now made for the
  app only (CGCompleteDisplayConfiguration .forAppOnly), so macOS puts its own back when Pocket XR quits, even after a
  crash. The PC screens host's own arranging is unchanged.
- **The picture follows its display.** When the glasses' display moved without changing size (arranged, or back from
  a re-plug, such as Steady mode's Ultrawide 3840 x 1080 to 3D's 3840 x 1080), the picture stayed where it was, part
  off the display's edge with the glasses' empty desktop beside it. It is now moved with it. The log line for the
  glasses' display now gives its place and whether it is in a mirror set.
- **Reset to defaults turns Steady mode off.** The saved choice went off but the glasses stayed in Steady mode, and a
  restart then saved it as on again. Turning the saved choice off (Reset, a restored settings file) now ends Steady
  mode.
- Compiled on the Intel Air and the core checks pass (1717, with the new mirror checks). Not yet tried with glasses:
  Mike has only an Aura, which was not plugged in, and mirroring at plug-in has never been tried with Pocket XR. Not
  explained yet without his log: the pointer that never showed. In Steady mode the 1S is in Ultrawide, which macOS
  offers at 60 Hz only.

## 0.5.21

Details: [docs/release-notes-0.5.21.md](docs/release-notes-0.5.21.md). A second look at 90hex's settings report (XREAL
1S on a Mac, the report 0.5.12 came from): every control in the settings window checked against what the app reads.

- **Eye distance and Edge fade rest in Steady mode.** Steady mode draws one flat picture for both eyes with no edge
  fade, so both did nothing there while looking live. They are now greyed out with a note, as 3D and Pointer follows
  head have been since 0.5.12.
- **The Steady mode switch in Settings waits for the settings link**, as the control panel and the menu do. Before
  the link was open it could be clicked, sprang back off and queued a change; now it is greyed out with a note until
  the link opens. "These glasses cannot do Steady mode" no longer also says "or their settings link is not open".
- Every other control was checked: each is read by the app, and those that wait for a restart say so. `--render-ui`
  also draws the Glasses pane with no settings link.
- Compiled on the Intel Air, the core checks pass (1708) and `--render-ui` draws the greyed controls and notes. Not yet
  tried with glasses.

## 0.5.20

Details: [docs/release-notes-0.5.20.md](docs/release-notes-0.5.20.md).

- **PC screens no longer get stuck reconnecting.** The host's UDP stream ports (base + 9 to + 11, 50998 to 51000 for
  base 50989) are inside macOS's temporary-port range (49152 and up). When one was taken, the stream failed to start
  and every retry failed too. SETUP now swaps a taken port for a free one (HostPorts, the phone reads it from
  `server_port=`), a failed start answers 503 and closes what it opened, and a resume with a stream left over stops
  the old session first. Found on Windows on 5 Dec 2026; compiled on the Intel Air, not yet tried with a phone.

## 0.5.19

Details: [docs/release-notes-0.5.19.md](docs/release-notes-0.5.19.md). From corvusmod's VITURE Luma Ultra report
([#21](https://github.com/pocket-xr/pocket-xr-mac/issues/21)).

- **VITURE glasses' cameras are found, the right way round.** A Luma Ultra's camera is 0C45:636B, its camera maker's
  (Sonix) USB vendor with no glasses name, so Glasses camera never found it. Under USB camera it was taken as facing
  the person and mirrored, so the right hand showed as the left. GlassesCamera now also knows VITURE's cameras by
  vendor and product, as VITURE's SDK 2.4.3 does: 0C45:636B (Luma Pro, Luma Cyber, Luma Ultra) and 0C45:6368 (Beast).
  Such a camera is the glasses camera and is not mirrored.
- Compiled on the Intel Air and the core checks pass (1708). Not yet tried with VITURE glasses; the camera's width of
  view is taken as a common webcam's.

## 0.5.18

Details: [docs/release-notes-0.5.18.md](docs/release-notes-0.5.18.md).

- **Readability fits your glasses.** Readability made its screen 34 degrees wide on every pair of glasses, meant to be
  one screen pixel to one glasses pixel on the XREAL Air. That took the Air's 46 degrees as its width across, but 46 is
  its diagonal (about 41 across). So the 1440 pixels were stretched over about 1590 of the Air's (a little soft) and
  squeezed into about 960 of the Aura's (smaller, and pixels lost). On the Air the screen is now a little narrower. The width now comes from the glasses' own field
  (GlassesOptics.fovYDeg): 2 atan(4/3 tan(fovY / 2)), as wide as 1440 of their pixels across the middle of the picture.
  The Air about 31 degrees, the One 34, the One Pro 39, the Aura 49 (also with no glasses plugged in).
- Readability turned on before, or with other glasses: when glasses are plugged in, its width follows them, unless the
  width was changed by hand since. The log says "Readability: width 34 -> 49 degrees for XREAL Aura".
- The Settings note shows the width for the glasses plugged in.
- Compiled on the Intel Air and the core checks pass. Not yet tried with glasses.

## 0.5.17

Details: [docs/release-notes-0.5.17.md](docs/release-notes-0.5.17.md). From a Reddit report (an XREAL Aura plugged
straight into a MacBook Pro M3 Pro: the pointer lost on a small far screen, text "very pixelated" below about 90 % in
Steady mode, and a far-sighted user who cannot read the laptop's own screen).

- **Sharper text on smaller screens.** Each glasses pixel was read from a screen's picture with one bilinear sample,
  so a screen drawn smaller than its own pixels (a 1920 pixel screen across fewer glasses pixels: Steady mode under
  100 %, three screens in a row, smaller or further screens, Sharper text and Text size's HiDPI pictures) skipped most
  of its pixels and text broke up. The renderer now takes 2 x 2 to 4 x 4 samples spread over each glasses pixel when a
  screen is drawn smaller than its pixels (ScreenSampling), and one, as before, when it is drawn at its size or larger.
  On the Aura, about 30 glasses pixels a degree, the usual 1920 pixel screen 40 degrees wide is drawn at about two
  thirds of its pixels.
- **A ring shows where the pointer lands.** When the pointer moves onto a floating screen from the Mac's own screen, a
  ring in the glasses closes in on it for 1.2 s (PointerLocator); also after Control-Option-P and a click on the control
  panel's map.
- **This Mac's screen in the glasses** (Settings, Space, Screens; off by default): one more screen, left of the
  floating screens, showing the Mac's own screen as it is, captured at its own pixels, so it can be read in the glasses
  without moving apps over. The floating screens keep their numbers (OwnScreenPanel). With Pocket mode on it shows the
  black that covers the Mac's screen.
- Compiled on the Intel Air and the core checks pass. None of it has been tried with glasses yet.

## 0.5.16

Details: [docs/release-notes-0.5.16.md](docs/release-notes-0.5.16.md). From a Reddit report (a VITURE Pro XR on a
MacBook Air M1: no head tracking on the Mac, while the same glasses track on Android).

- **First generation VITURE head tracking.** The Pro XR, Pro, Luma, Luma Pro and Luma XR (USB 35CA:1019, 101D, 1131,
  1121, 1141) don't answer the protocol the Beast does, which was all the Mac sent. They now get their own reader, a
  port of Pocket XR for Android's (1.6.7, VitureGen1Protocol): the motion start (command 0x15) goes to HID interface 1
  and the motion is read from interface 0. The two public write-ups build the start differently, so when no motion
  comes within 3 s the other way is sent, each twice. The glasses send three angles; VitureGen1Framer turns them back
  into the gyro and accelerometer readings the fusion takes, so recentre works as for other glasses. The Beast keeps
  its reader. Still behind Settings, **Head tracking for XREAL Air and VITURE (USB HID)**.
- The three angles are roll, pitch and heading, built heading first, then pitch, then roll about the head's own front,
  as Android 1.6.59 (pocket-xr/pocket-xr#240) does after a user saw roll inverted there: built roll first, a roll
  leaked into a nod once the head turned away from the glasses' zero heading, and facing backwards it came out
  inverted at twice the rate.
- Untested on a Mac: the project has no first generation VITURE glasses. Android's reader tracks on a tester's Luma XR.

## 0.5.15

Details: [docs/release-notes-0.5.15.md](docs/release-notes-0.5.15.md). From pocket-xr/pocket-xr#214 and a Reddit user
(the MacBook's own screen showed on the phone, its external monitors never did).

- **External monitors on the phone.** A phone PC screen set to Screen "Its own" (Pocket XR 1.6.51, virtualDisplay=0)
  now shows one of this Mac's own screens instead of an extra one: host 1 the built-in screen (or the main one on a Mac
  without one), host 2 the next monitor, then left to right as System Settings arranges them (HostOwnScreen.ordered,
  HostOwnScreens). Before, the phone's flag was only logged and only host 1 could show the main screen. The Mac's
  "Screen 1 is this Mac's own screen" still works as before. The glasses, Pocket XR's own screens and mirror copies
  are never offered. Asked for a screen the Mac doesn't have, the launch is refused with a message saying so, instead
  of showing screen 1 twice; the capture never falls back to the main screen for an own screen.
- Not yet tried with an external monitor.


Details: [docs/release-notes-0.5.14.md](docs/release-notes-0.5.14.md). From a Reddit report (an XREAL Aura puck
streaming this Mac's screens, 29 Nov 2026).

- **Screen 1 can be this Mac's own screen.** Settings, "Screen 1 is this Mac's own screen" (off by default): the phone's
  first PC screen shows the Mac's main screen, the one with the menu bar, instead of an extra screen. It is scaled to
  the phone's window with its shape kept, and the phone's pointer skips the bars at the sides (HostOwnScreen). The
  other screens stay extra screens.
- **Apps opened from a phone's PC screen open there.** macOS put a newly opened app's windows on the Mac's main screen,
  which the phone could not see. An app that starts within 8 s of the phone's last click or key now has the windows it
  opens in its first 6 s moved to the screen that phone streams, centred and shrunk to fit (LaunchFollower,
  LaunchFollow). Each window is moved once, so it can be moved back. Uses Accessibility, which the phone's mouse and
  keys already need. Windows of apps that were already open are left alone.
- Each app start while a phone uses this Mac's screens logs what the follower did with it, and why.
- Tried on Mike's Intel Air with his Aura puck: screen 1 streamed the Air's own screen with sound and input, with no
  extra screen made beside it; Books opened from the glasses landed on the PC screen (macOS put it there, so the
  follower had nothing to move; a move itself not yet seen). Core checks pass (1603).

## 0.5.13

Details: [docs/release-notes-0.5.13.md](docs/release-notes-0.5.13.md). From a Reddit report (XREAL 1S, M4 Pro MacBook
Pro, 0.5.12).

- **No screen inside a screen.** One floating screen showed "infinity screens becoming smaller and smaller": it had
  Pocket XR's own glasses picture in it, so it showed itself without end. Each screen's capture now leaves out the
  glasses window (DisplayCapture.leaveOut), whatever macOS does with the displays; the Launcher and hand calibration,
  which belong on a screen, stay in. Any floating screen macOS has put into a mirror set is taken out of it when the
  glasses' display appears and again 2 s later, and the glasses' own mirroring is logged.
- Compiled on the Intel Air and the core checks pass (1584). Not yet tried with glasses; the exact way the glasses
  picture got into his screen is not known without his log.

## 0.5.12

Details: [docs/release-notes-0.5.12.md](docs/release-notes-0.5.12.md). From a developer's report (XREAL 1S on a Mac).

- **Faster than 60 frames a second.** The virtual displays were made at 60 Hz and captured at 60 frames a second
  whatever the glasses could show, and the glasses' 3D mode was picked at 60 Hz before faster ones. Now the virtual
  displays and their capture run at the glasses' fastest rate up to 120 Hz (StereoMode.screensHz, with 60 Hz offered
  too), the 3D mode is picked at its highest rate up to 120 Hz (as on Android), and a display left at 60 Hz when the
  same size is offered faster is switched (StereoMode.faster).
- **Quick pointer** (Settings, Head tracking, off by default): Pocket XR draws the pointer itself at each frame from
  where macOS says it is (PointerSpot, QuickPointer), and capture leaves macOS's own pointer out, so the pointer no
  longer waits for screen capture.
- **Settings in Steady mode**: the Space pane's Size and shape card showed the normal sizes in Steady mode, where they
  do nothing; it now shows Steady mode's Size and Screen gap, as the control panel does. Layout says it is not used
  there. 3D is greyed out in Steady mode (settings and control panel) with a note: Steady mode puts the glasses in
  Ultrawide, one flat 32:9 picture, so the app draws it once; 3D comes back when Steady mode ends. Pointer follows head
  is greyed out too (it never acted in Steady mode). `--render-ui` also draws three panes in Steady mode.
- **Hands with a camera that faces you** (the Mac's own, a webcam): the launcher and recentre now want the palm to your
  face, which for that camera is the back of the hand (HandPalm.towardFace). With "palm to the camera", the palm a
  pinching hand shows that camera made pinch and hold recentre instead of dragging a window.
- Checked with the core checks (1584 + new) and compiled on the Intel Air. Not yet tried with glasses: the faster
  rates, Quick pointer, and the hand change with real hands.

## 0.5.11

Details: [docs/release-notes-0.5.11.md](docs/release-notes-0.5.11.md).

- **Up to six screens, from three** (one constant, ScreenLimit.most). Settings, Space, Screens and the menu go from 1
  to 6; the default stays 2. Layouts for 4 to 6: the row (Four to Six across, narrowed so it never goes round past
  179 degrees), Two rows (Stacked with 4 or more), Main + a column of up to five, and Theater with flanks further out,
  left then right. The displays on the Mac are laid out the same way.
- **Screens for your phone** (Settings, Pocket XR), 1 to 6, default 3: only that many hosts run and are announced
  by mDNS; hosts 4 to 6 on bases 53989, 54989 and 55989. Takes effect without a restart; a host whose phone is
  streaming takes no new stream and stops when that stream ends. Each virtual screen is still made only when the
  phone asks for it. `PocketXR --host --host-screens N` sets it for the headless host.
- **PC screens from a Windows PC**: up to six Apollos; without mDNS, ports past 49989 are tried only while the one
  before answers.
- Checked with the core checks (every layout, 1 to 6 screens; starting and stopping hosts) and compiled on the Intel
  Air. Not yet run live with more than three screens: not in the glasses, and not with more than three PC screens
  streaming to the phone. Changing the phone's number while it streams is untried.

## 0.5.10

Details: [docs/release-notes-0.5.10.md](docs/release-notes-0.5.10.md).

- **Taps on the glasses: softer taps count.** The detector is now the Steam Deck's 0.7.11 one. A tester found the
  first one (which 0.5.8 ported) needed a lot of force. What sets a tap apart is how suddenly it starts, so a tap is
  now a jolt of at least 0.25 g that jumps 0.15 g within 3 ms. It may last up to 150 ms, and the frame ringing after
  it counts as part of the same tap. Taps 0.2 to 0.7 s apart make a run, so about 2 a second works.
- **Tap sensitivity** (Settings, Head tracking), 25% to 300%: higher for softer taps, lower if it acts when you did
  not tap. 100% is the Deck's default, which the tester liked.
- Every jolt now goes to the log with its strength, how long it lasted, the head's turn and whether it counted (and
  why not), at most 120 lines a minute, so a missed tap shows up. Checked with the Deck's tests on made-up motion;
  not yet tried on a Mac with glasses.

## 0.5.9

Details: [docs/release-notes-0.5.9.md](docs/release-notes-0.5.9.md).

- **3D on glasses that macOS keeps at 1920 x 1080.** When glasses switch to 3D they come back offering a 3840 x 1080
  mode and split whatever arrives into a left and a right half. If macOS kept them at 1920 x 1080, Pocket XR drew one
  picture across the whole width: each eye got half of it, stretched, and the two ran into each other in the middle
  (a user's XREAL 1S on an M4 Pro, November 2026). Now, when the glasses say they are in 3D (or, with no settings
  link, when 3D is on and a 3840 x 1080 mode is offered), Pocket XR switches their display to that mode itself, as
  Pocket XR on the phone does. If no such mode is offered, 3D is turned off and Settings, Picture says why, instead of
  a broken picture. The log lists the modes the glasses offer, what they report for 3D, and the size the picture is
  drawn at. Not yet tried with the 1S or on Apple Silicon; on the Aura with an Intel Mac macOS picked the mode itself.

## 0.5.8

Details: [docs/release-notes-0.5.8.md](docs/release-notes-0.5.8.md).

- **Text size** (Settings, Space, Screens): Standard, 125% or 150%. Everything on every screen is drawn larger, at the
  same width as seen, so the side screens of three do not move further out. Each screen gets fewer points (1536 x 864,
  1280 x 720) and is made HiDPI, so it stays sharp. Takes effect when Pocket XR opens again. For a user's report (the
  XREAL 1S on an M4 Pro, November 2026): with three screens the text was too small, and bringing them **Nearer** would
  not help. Nearer only changes how far away the screens look; each keeps its width as seen, so text stays the same
  size. Making them **Bigger** instead moves the side screens further out, past the edge of the glasses' view, where
  turning your head (head tracking) brings them in. Not yet tried with glasses.
- The XREAL 1S on an M4 Pro is the first report of Pocket XR working on an Apple Silicon Mac (README).

- **Taps on the glasses** (Settings, Head tracking), off by default: tap the glasses' frame twice to recentre, three
  times to switch the view. Switching the view is the Mac's nearest to the Steam Deck's switch between the Space and
  Steady mode: Steady mode on or off where the glasses have it (the Aura, the One series), else Body Anchor and Smooth
  Follow in turn. The taps are read from the head tracking stream, for every model the Mac reads it from, with the
  Deck's detector and its values: a sharp jolt away from the 30 ms average, quiet before it, over within 40 ms, the
  head turning slower than 60 degrees a second, and two or three such taps 0.08 to 0.45 s apart. Checked with made-up
  motion (taps, head turns, walking, hard steps); not yet tried with real taps on glasses, on the Mac or the Deck.

## 0.5.7

Details: [docs/release-notes-0.5.7.md](docs/release-notes-0.5.7.md).

- **Stay awake on the power adapter** (Settings, Help, Pocket XR; also in the menu under **Show this Mac on your
  phone**), off by default. While this Mac is plugged in, it does not go to sleep when left idle; its screen still can.
  For reaching it from your phone away from home, over Tailscale or the like: a sleeping Mac's Tailscale sleeps too, and
  a wake packet only travels on the local network. On battery, or with the setting off, the Mac sleeps as usual. Uses
  some power. Closing a MacBook's lid still sleeps it unless a display is connected. Not yet tried with a phone over
  Tailscale.

## 0.5.6

Details: [docs/release-notes-0.5.6.md](docs/release-notes-0.5.6.md).

- **XBX glasses' display is found.** Pocket XR found the glasses' display only by a maker's name in it (XREAL, NREAL,
  VITURE, ROKID or RAYNEO). The XBX A01+ names its display "xbx a01+" (seen on Windows, November 2026), so it was never
  found. Now a name with "XBX" counts, and so does a screen whose name is the plugged-in glasses' USB product name,
  ignoring case. Not tried with XBX glasses on a Mac.

## 0.5.5

Details: [docs/release-notes-0.5.5.md](docs/release-notes-0.5.5.md).

- **Smooth Follow shows a whole screen.** With two screens side by side, Smooth Follow kept the middle of the row in
  front, which is the gap between them, so only half of each screen could be seen, and as the screens follow the head
  neither could be turned to (an XREAL Air, 22 Nov 2026). Now, with Head scroll off, Smooth Follow settles on the middle
  of the screen nearest where you look. Moving the pointer onto another screen brings that one in front, and so does a
  quick turn of the head past halfway to it. With one or three screens the middle screen is in front, as before.
  Body Anchor and Head scroll are unchanged. Not yet tried with glasses.

## 0.5.4

Details: [docs/release-notes-0.5.4.md](docs/release-notes-0.5.4.md).

- **Readability** (Settings, Space, Screens), for any glasses, off by default: one screen at 1440 x 810, shown 34
  degrees wide and centred, so text is larger and drawn about one screen pixel to one glasses pixel (42 pixels a
  degree, against 48 for the usual 1920 x 1080 at 40 degrees). Turning it on keeps the number of screens, the size
  and any screens moved by hand; turning it off puts exactly those back. The layout, distance, curve, Sharper text and
  the Space's place are left alone. The screen's size takes effect when Pocket XR opens again. The log has a line with
  the before and after values each time. From Dmitriy's own change (one 1440 x 810 screen at 30 degrees); 34 degrees
  here because 30 would draw text no larger than the usual screens on a Mac. Not yet tried with glasses.

## 0.5.3

Details: [docs/release-notes-0.5.3.md](docs/release-notes-0.5.3.md).

- The first XREAL Air's display is found. macOS names it just "Air", with no maker's name, so Pocket XR never took it
  for the glasses: head tracking ran, but nothing was drawn in them. A screen named "Air", "Air 2", "Air 2 Pro" or
  "Air 2 Ultra" is now the glasses' display while Air-family glasses are on USB; never the Mac's built-in screen.
  Pocket mode no longer covers it. The Air 2 names are assumed; untested. Not yet tried with an Air.

Thanks to **Dmitriy** for the logs from his XREAL Air on a MacBook Air that showed this.

## 0.5.2

Details: [docs/release-notes-0.5.2.md](docs/release-notes-0.5.2.md).

- XBX A01 and A01+ head tracking, take two: if the glasses' interface 1 stays silent for about 6 s, Pocket XR wakes
  their controller on interface 0 the way XR Gaming's driver does (a start-up handshake, then a "heartbeat" every
  100 ms), asks again, then tries interface 2, and uses whichever sends motion. The heartbeat stops with head tracking.
  The log names each HID interface tried and the first bytes each sends. Ported from Pocket XR for Steam Deck 0.6.1.
  Not yet tried with the glasses.
- USB HID head tracking diagnostic, in the glasses report and the log: the samples a second the HID reader reads,
  the steps the fusion used and dropped (with the last dropped step's time difference), the time stamps' unit, and the
  glasses frames drawn a second. "Reports a second" is now counted 4 times a second rather than on each frame drawn, so
  it no longer reads 0 just because no frame was drawn. Head tracking itself is unchanged. For an XREAL Air on a Mac
  that read 0 reports a second while its samples arrived. Not yet tried with an Air.

Thanks to **Pierre Zammit** for testing the Steam Deck version with his XBX A01+ and sending logs, and to
**BlackSniper7** (Reddit) for the XBX A01+ glasses report on the Mac, which led to these changes.

## 0.5.1

Details: [docs/release-notes-0.5.1.md](docs/release-notes-0.5.1.md).

- Waking this Mac from the phone (Wake-on-LAN): a paired phone now gets this Mac's real MAC address (of the network
  interface it reaches) instead of zeros, so it can send the wake packet it already sends to other computers. The menu
  says whether **Wake for network access** is on, and on a MacBook that it works only on the power adapter. Seen
  working on an Intel MacBook Air on its adapter, over Wi-Fi.
- A stream starting wakes the Mac fully and keeps it awake until the stream ends. Woken by the phone, macOS woke the
  Air only halfway, with its screen off, so the stream had no picture, and it went back to sleep within a minute.
- The phone's pointer now lands where it points. macOS can move Pocket XR's screen after a stream starts (here, when
  the built-in screen went back to its own size), and the pointer kept the old place: it landed 160 points to the
  left and could not reach the right edge.
- "No picture" now says why: the Mac's screens asleep, Screen Recording not allowed, or no screen offered.

## 0.5.0

Details: [docs/release-notes-0.5.0.md](docs/release-notes-0.5.0.md).

- Show this Mac on your phone with nothing else installed: Pocket XR's own host replaces Sunshine and the separate
  Pocket XR PC helper (the helper's pairing and virtual screens are built in, its allowed phones taken over).
- One permissions message for Screen & System Audio Recording and Accessibility, with a Reopen button; the phone is
  told why when the screen may not be recorded.
- Faster on Intel Macs: the newest picture only waits for the encoder, a still screen is resent about 10 times a
  second, H.264 where HEVC cannot run in low-latency mode (host time 22 ms to 17-18 ms on an Intel MacBook Air).
- "Show another computer in these glasses": for glasses plugged into this Mac, which is left out of the list.
- Head tracking: XBX A01 and A01+ (HID interface 1); the XREAL Air's start command sent as the working macOS driver
  sends it; the Glasses report says why no reports come. Untested on these glasses.

Thanks to **BlackSniper7** (Reddit) for the XBX A01+ glasses report that led to XBX A01 and A01+ head tracking, and
to **MiaRabbitFan** (Reddit) for the XREAL Air glasses report (0 reports a second) that led to the Air's start
command fix and the clearer head tracking line.
