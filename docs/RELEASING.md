# Releasing Pocket XR for Mac

No Mac is needed: GitHub's Macs build, sign and notarise it (`.github/workflows/release.yml`).

1. On main, set the version and build in `Resources/Info.plist` and write `docs/release-notes-<version>.md`.
2. On GitHub: Actions, Release, Run workflow, on main.
3. "Build" runs without keys. "Sign and notarise" then waits: press Review deployments and approve it.
4. It ends with a draft release holding `PocketXR-Mac-<version>.zip`. Look it over, then press Publish release.

## Setting up the keys

Once, and again when the certificate runs out (about a year), on a Windows PC with the GitHub CLI signed in:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\release\setup-windows.ps1
```

It makes the signing key on that PC and opens the two Apple pages where the certificate and the notarisation key come
from. Only the Apple account's owner (Account Holder) can make a Developer ID certificate. The keys go to the `release`
environment of this repository, which gives them only to a run from main that a reviewer has approved. Nothing secret
goes in the repository, and pull requests never get a key: they try the same steps with a stand-in certificate.

A release can still be made on a Mac with a Developer ID certificate: `scripts/make-app.sh direct-universal`, then
`scripts/notarise.sh`.

## The Glasses Bridge

`glasses-bridge/` is a separate Apache-2.0 program for the VITURE Luma Ultra, released on its own
(`.github/workflows/glasses-bridge.yml`).

1. On main, set the version and build in `glasses-bridge/Info.plist` and write `glasses-bridge/release-notes.md`.
2. On GitHub: Actions, Glasses Bridge, Run workflow, on main. Approve "Sign and draft" when it waits.
3. It ends with a draft pre-release. Keep it a pre-release when publishing: Pocket XR's own updates come from the latest
   release.

VITURE's libraries can't go in this repository or in a workflow's artifacts, only in the finished bridge. They are in a
private repository, which the workflow reads with a read-only deploy key: the public half is on that repository, the
private half is the `VITURE_SDK_READ_KEY` secret of the `release` environment here.
