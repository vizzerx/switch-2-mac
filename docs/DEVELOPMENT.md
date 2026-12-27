# Development

Needs Xcode 26 or later.

```bash
swift test                                      # no controller or permissions needed
./scripts/check_translations.sh                 # every text has a Thai translation
ARCHS="arm64 x86_64" ./scripts/build_app.sh     # universal build
```

## Translations

Texts are written in English inside `tr("…")`, and `App/th.lproj/Localizable.strings` has the Thai ones.
For another language, add a folder like it, list the language in `CFBundleLocalizations` in
`App/Info.plist`, and add it to `Localization.Choice`.

## Releases

```bash
./scripts/create_signing_identity.sh    # once
./scripts/make_release.sh 1.1.0         # tests, then writes dist/release; publishes nothing
```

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

`Switch2Bridge.py`, `dsu_server.py` and their tests are the original Python app, kept as the reference
for the rewrite. They are not tested or released from here.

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
