# Development

Needs Xcode 26 or later.

```bash
swift test                                      # no controller or permissions needed
./scripts/check_translations.sh                 # every text has a Thai translation
ARCHS="arm64 x86_64" ./scripts/build_app.sh     # universal build
```

## OpenJoystickDriver

macOS only lets apps with an entitlement from Apple create a gamepad. OpenJoystickDriver has it, so
`build_app.sh` puts its notarized app into `Contents/Helpers`, unchanged. `scripts/fetch_driver.sh` downloads
the pinned version once and checks its hash and signer.

`VirtualGamepad.swift` starts it as a child process, not through Launch Services. macOS then counts the
Accessibility permission of this app for it. The same goes for Bluetooth, and with it the driver would connect
to the controller too, show games a second gamepad and get in the way of reconnecting. So `sandbox-exec` keeps
it from Bluetooth LE, and from the service that places menu bar icons. Its window is closed as soon as it
opens. It has no settings for any of these. If it fails to start twice, it is started with its icon, and after
that without the sandbox. After changing the pinned version, check that neither icon nor window shows, also
with no `~/Library/Application Support/OpenJoystickDriver`, and that `ojd controller list` stays empty while
the controller is connected over Bluetooth.

`ojd virtual feed` prints what games ask of the motors. `RumblePlayer` turns that into the reports of
`RumbleSignal`, which go to a Bluetooth characteristic of their own, or by cable to HID report 0x02 while the
controller is held.

Do not create or remove virtual gamepads in tests while CrossOver is open: `gamecontrollerd` can get stuck in
the kernel, which only a restart clears.

## Translations

Texts are written in English inside `tr("…")`, and `App/th.lproj/Localizable.strings` has the Thai ones.
For another language, add a folder like it, list the language in `CFBundleLocalizations` in
`App/Info.plist`, and add it to `Localization.Choice`.

## Releases

```bash
./scripts/create_signing_identity.sh    # once
./scripts/make_release.sh 1.1.0         # tests, then writes dist/release; publishes nothing
```

Write what is new in `docs/releases/VERSION.md` first. It becomes the notes in the update window, and with
`install.md` added those of the GitHub release.

Releases are tagged `mac-v1.1.0`. Plain `v1.x` tags belong to the Python app.

macOS ties the Accessibility permission to the app's signature. Sign every release with the same
certificate, or users have to allow the app again after each update.

Installed copies read `appcast.xml` from the latest GitHub release and only accept updates signed with
the Sparkle key in the maintainer's keychain. Back up both the key (`generate_keys -x file`) and the
certificate; without the key, installed copies cannot be updated.

| Path | Contents |
|---|---|
| `Sources/Switch2Core` | Report decoding, calibration, layouts, key output, DSU server |
| `Sources/Switch2Mac` | Bluetooth, menu bar item, settings window |
| `tests/Switch2CoreTests` | Tests of the core |
| `App` | Info.plist, translations and the Icon Composer icon |
| `docs` | This page and the images of the README |
| `design/icons` | The first icon and the other drafts |

The original Python app, the reference for the rewrite, is in the history up to commit `0162589`.

## Protocol

Reports arrive as notifications on characteristic `7492866c-ec3e-4619-8258-32755ffcc0f9`. Controllers
without it are probed for the characteristic that streams input, and the result is remembered.

| Byte | Bits from 0x01 to 0x80 |
|---|---|
| 1 | Plugged in, charging, then four bits of battery level (0–9) |
| 2 | B, A, Y, X, R, ZR, +, right stick press |
| 3 | Down, Right, Left, Up, L, ZL, −, left stick press |
| 4 | Home, Capture, GR, GL, C |
| 5–7, 8–10 | Left and right stick, two packed 12-bit values each |

The motion data in these reports is packed in a format nobody has documented for Bluetooth. With motion
on, the app switches to input report 0x05 on `ab7de9be-89fe-49ad-828f-118f09df7fd2`, which has the raw
accelerometer and gyroscope values at 0x30 and the buttons in another order. The controller streams one
input report at a time. What the gyroscope reads while the controller lies still for two
seconds is taken off as drift.
