# Switch 2 Mac

A native macOS menu bar app that connects a Nintendo Switch 2 Pro Controller over Bluetooth and turns
it into key presses for games, or into analog input for emulators.

It is a Swift rewrite of [Switch2 Bridge](https://github.com/mlstr0m/switch2bridge-macos) by Aurélien
Desert. It installs beside the original and does not change its settings.

## Features

- **A layout per game.** A profile takes over while its game is in front.
- **Works with any keyboard layout.** Keys are sent by position, so Thai, French or any other layout
  can be active.
- **Analog sticks for emulators** through a DSU (cemuhook) server: Dolphin, Cemu, Ryujinx.
- **Motion for emulators**, experimental and off by default.
- **Switch layouts from the controller** by holding a button.
- **Battery level** in the menu, with a warning when it runs low.
- **Profiles as files**, to share the keys of a game.
- **Factory stick calibration** read from the controller.
- **An input test** that lights up each button on a drawing of the controller.
- **English and Thai**, switched under Settings › General.
- **Automatic updates** through Sparkle.

## Requirements

macOS 14 or later. The window takes the Liquid Glass look on macOS 26 and later. Building needs
Xcode 26 or later.

## Install

```bash
./scripts/build_app.sh
cp -R "dist/Switch 2 Mac.app" /Applications/
```

The setup assistant opens on first launch and asks for Accessibility, which sends the key presses, and
Bluetooth. It opens again whenever Accessibility is missing.

If System Settings shows the app as allowed but no keys arrive, the permission belongs to a build with
another signature. Choose **Allow…** in the setup assistant: it removes the old entry and asks again.

## Use

1. Quit Switch2 Bridge if it is running. Both apps want the controller and the same DSU port.
2. Hold the small SYNC button on the controller until its lights sweep.
   This is needed every time: after any other button the controller only answers the console it is paired with.

The app waits for the controller whenever it is open. To connect only on request, turn off **Connect
automatically** in the settings and use **Connect Controller** in the menu. While the app waits, it also
picks up a controller you are pairing with something else; choose **Stop Waiting** first.

The controller never appears in the Bluetooth settings of macOS. The icon in the menu bar fills in when
it is connected.

**Settings…** has the layouts. Click a key to change it, or add a profile and pick its app. Inputs a
profile does not set come from the Default layout.

Hold **C** for half a second to go to the next layout: Default, each profile, then back to Automatic. The
button can be changed or turned off under Settings › General. A key set for that button is sent as a
short tap when the button is let go, so choose one that no game needs to hold.

**Export…** on a profile's page saves it as a file, and **Add Profile › Import…** reads one. The file has
every key, including those from the Default layout, so it plays the same on another Mac.

For motion in an emulator, turn on **Send motion** under Settings › Analog Output.

## Settings file

`~/Library/Application Support/Switch 2 Mac/mappings.json`. On first launch it is copied from Switch2
Bridge if that has one. The format is the same, plus `profile_order`,
`ble.auto_connect`, `dsu.motion` and `shortcuts.next_profile` (a button name, or `null` for off).

- A key is a character (`"e"`), a name (`"<enter>"`, `"<up>"`, `"<f5>"`), a key code (`"<key:82>"`) or
  `null` for none.
- A profile's `match` lists bundle IDs, app names or executable names.

After editing it by hand, choose Reload under Settings › General. Logs are in
`~/Library/Logs/Switch 2 Mac/`.

## Development

```bash
swift test                                      # no controller or permissions needed
./scripts/check_translations.sh                 # every text has a Thai translation
ARCHS="arm64 x86_64" ./scripts/build_app.sh     # universal build
```

### Translations

Texts are written in English inside `tr("…")`, and `App/th.lproj/Localizable.strings` has the Thai ones.
For another language, add a folder like it, list the language in `CFBundleLocalizations` in
`App/Info.plist`, and add it to `Localization.Choice`.

### Releases

```bash
./scripts/create_signing_identity.sh    # once
./scripts/make_release.sh 1.1.0         # writes dist/release, publishes nothing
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
| `design/icons` | The first icon and the other drafts |

`Switch2Bridge.py`, `dsu_server.py` and their tests are the original Python app, kept as the reference
for the rewrite. The Release workflow still builds that app.

### Protocol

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

## Credits

- [Switch2 Bridge](https://github.com/mlstr0m/switch2bridge-macos) by Aurélien Desert (MIT)
- [switch2_controller_research](https://github.com/ndeadly/switch2_controller_research) by ndeadly
- [kennethreitz/switch2bridge-macos](https://github.com/kennethreitz/switch2bridge-macos) (MIT) and
  [BlueRetro](https://github.com/darthcloud/BlueRetro) for the command protocol
- [SDL](https://github.com/libsdl-org/SDL) (zlib) and [Dolphin](https://github.com/dolphin-emu/dolphin) for
  the motion axes and gyroscope calibration
- [cemuhook-protocol](https://github.com/v1993/cemuhook-protocol)
- [Sparkle](https://sparkle-project.org) (MIT)
- [SettingsKit](https://github.com/Aeastr/SettingsKit) by Aeastr (MIT)

MIT License, see [LICENSE](LICENSE). Not affiliated with Nintendo.
