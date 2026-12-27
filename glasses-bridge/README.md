# Glasses Bridge for Mac

Sends the VITURE Luma Ultra's head pose to Pocket XR for Mac. A separate program under the Apache License
2.0 (LICENSE in this folder), not part of the GPL-3.0 app: neither contains nor loads the other, and all that passes
between them is a UDP packet on this Mac. Compatible with VITURE glasses; not made by or affiliated with VITURE.

- `glasses_bridge.c`: the program. It loads VITURE's `libcarina_vio.dylib` and `libglasses.dylib` from its own folder
  (or `--lib FOLDER`) when it runs. **No VITURE file is here, and none may go in a public repository.**
- `test/run.sh`: tries it with a stand-in library. Run it with `bash test/run.sh`.

## What has been checked

- With the stand-in library: the start order, the packet's angles and place, about 240 poses a second, waiting for the
  glasses, and a clean stop. Its packets also turned Pocket XR for Mac's own head tracking code the right way.
- 27 December 2026: the function shapes, axes and units match the headers in VITURE's Mac SDK 2.4.3, and its library
  exports every function called here. `predict_time` is in seconds. The Luma Ultra is product 1101 or 1104 (`--product`).
- Not checked: running with VITURE's real library, a Mac, or glasses.

## Limits

- VITURE's Mac library is for Apple Silicon only. An Intel Mac can build and sign this but not run it with glasses.
- Whether macOS asks for a permission (USB or camera) is not known.

## Build and release

`.github/workflows/glasses-bridge.yml` does it on GitHub's Macs, started by hand on main; docs/RELEASING.md has the steps.
`package.sh` builds the program and puts it in a folder with VITURE's `libglasses.dylib`, `libcarina_vio.dylib` and
`libusb-1.0.0.dylib`, all signed with the same Developer ID. VITURE's licence (read 27 December 2026) allows that in
object code, as part of the program and never on its own, and VITURE's LICENSE and NOTICE go with it. Use SDK 2.4.2 or
later. Get the SDK from VITURE; it is not in this repository.

The program has the camera entitlement and a camera sentence in case the tracking library needs the glasses' cameras
through macOS. Whether it does is not known.
