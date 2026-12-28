<div align="center">

<img src="docs/images/icon.png" width="128" alt="">

# Switch 2 Mac

Play Mac games with a Nintendo Switch 2 Pro Controller, over Bluetooth.

[**Download**](https://github.com/vizzerx/switch-2-mac/releases/latest) · [Report a problem](https://github.com/vizzerx/switch-2-mac/issues)

**English** · [ภาษาไทย](README.th.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/controller-dark.png">
  <img src="docs/images/controller-light.png" width="760" alt="The settings window: a connected controller, with the pressed A and ZL buttons lit up on a drawing of it">
</picture>

</div>

macOS does not support this controller by itself. Switch 2 Mac sits in the menu bar and connects to it. Over
Bluetooth it turns the buttons and sticks into key presses for games, or into analog input for emulators. With
a USB-C cable, games see a real gamepad.

## Features

- **Stays paired with your Switch 2.** Hold SYNC to play on the Mac, or press any other button to go back to
  the console.
- **A layout per game.** A profile takes over while its game is in front.
- **Switch layouts from the controller** by holding a button, even in a full-screen game.
- **Any keyboard layout.** Keys are sent by position, so Thai, French or any other layout can be active.
- **Analog sticks for emulators** such as Dolphin, Cemu and Ryujinx, through a DSU (cemuhook) server.
- **Motion for emulators.** Experimental, off by default.
- **A real gamepad over USB-C.** With a cable, games see the controller itself, with fully analog sticks.
- **Battery level** in the menu, with a warning when it runs low.
- **Input test** that lights up each button you press.
- **Profiles as files**, to share the keys of a game.
- **English and Thai**, with automatic updates.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/profile-dark.png">
  <img src="docs/images/profile-light.png" width="620" alt="The page of a profile, with its apps and the key of each button">
</picture>

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

1. Download the zip from the [latest release](https://github.com/vizzerx/switch-2-mac/releases/latest),
   open it, and move **Switch 2 Mac** to the Applications folder.
2. Open the app. macOS blocks it the first time, because it is not notarized by Apple. Go to
   **System Settings › Privacy & Security**, scroll down and choose **Open Anyway**.
3. Follow the setup assistant. It asks for two permissions:
   - **Accessibility**, to press keys in your games
   - **Bluetooth**, to connect to the controller

To build it yourself instead, see [Development](docs/DEVELOPMENT.md).

## Connect the controller

Hold the small **SYNC** button on the controller until its lights sweep. A green banner says when it is
connected.

<img src="docs/images/banner.png" width="215" alt="Banner: Controller connected, Layout: Platformer">

SYNC is how you choose the Mac, each time you connect. The app does not change the pairing stored in the
controller, so any other button still calls your Switch 2, with no need to pair it again. The controller
never appears in the Bluetooth settings of macOS.

The app waits for the controller whenever it is open, so it also picks up one you are pairing with
something else. Choose **Stop Waiting** in the menu first, or turn off **Connect automatically**.

### With a cable

Plug the controller in with USB-C while the app is open. SYNC is not needed, and the pairing with your
Switch 2 stays as it is. Open the game after the app, so that it knows which button is which.

Tested with CrossOver and Ryujinx. Games that only use Apple's game controller support do not see it. For
those, open the game's profile and set **When connected by cable** to **Press keys**. The choice for all other
games is on the **Controller** page. Motion only works over Bluetooth.

## Set up your games

<img src="docs/images/menu.png" width="260" align="right" alt="The menu: battery, disconnect, profile, settings">

Choose **Settings…** in the menu.

- **Change a key:** pick a layout, click a key and press the new one.
- **Add a game:** choose **Add Profile** and pick its app. Buttons you leave alone use the Default layout.
- **Switch by hand:** hold **C** for half a second for the next layout. The button can be changed or turned
  off under **General**. A key set for that button is sent as a short tap when you let go, so choose one
  that no game needs to hold.
- **Share a profile:** use **Export…** on its page, and **Add Profile › Import…** to read one.

For an emulator, add a DSU client with the address `127.0.0.1` and port `26760`. Motion is turned on under
**Analog Output**.

<br clear="right">

## Troubleshooting

**The controller does not connect.** Hold SYNC until the lights sweep; a short press or another button is
not enough. Quit Switch2 Bridge if it is running, since both apps want the controller.

**It is connected, but no keys arrive.** Bring the game to the front: keys are not sent while the settings
are. If System Settings already shows the app as allowed under Accessibility, that entry may belong to an
older build. Choose **Allow…** in the setup assistant to replace it.

**Something else.** [Open an issue](https://github.com/vizzerx/switch-2-mac/issues) and attach the log from
`~/Library/Logs/Switch 2 Mac/`. It names the apps you had in front, so look through it first.

## Settings file

`~/Library/Application Support/Switch 2 Mac/mappings.json`. On first launch it is copied from Switch2
Bridge if that has one. The format is the same, plus `profile_order`,
`ble.auto_connect`, `dsu.motion`, `usb.mode` (`controller` or `keys`, also in a profile) and `shortcuts.next_profile` (a button name, or `null` for off).

- A key is a character (`"e"`), a name (`"<enter>"`, `"<up>"`, `"<f5>"`), a key code (`"<key:82>"`) or
  `null` for none.
- A profile's `match` lists bundle IDs, app names or executable names.

After editing it by hand, choose **Reload** under Settings › General.

## Credits

Switch 2 Mac is a Swift rewrite of [Switch2 Bridge](https://github.com/mlstr0m/switch2bridge-macos) by
Aurélien Desert, whose work on the protocol made it possible. It installs beside the original and does not
change its settings.

- [switch2_controller_research](https://github.com/ndeadly/switch2_controller_research) by ndeadly
- [kennethreitz/switch2bridge-macos](https://github.com/kennethreitz/switch2bridge-macos) (MIT) and
  [BlueRetro](https://github.com/darthcloud/BlueRetro) for the command protocol
- [SDL](https://github.com/libsdl-org/SDL) (zlib) and [Dolphin](https://github.com/dolphin-emu/dolphin) for
  the motion axes and gyroscope calibration
- [procon2-mac](https://github.com/caqlayan/procon2-mac) (MIT) by Arda Caglayan Ercan, for how the controller
  starts over USB
- [cemuhook-protocol](https://github.com/v1993/cemuhook-protocol)
- [Sparkle](https://sparkle-project.org) (MIT)
- [SettingsKit](https://github.com/Aeastr/SettingsKit) by Aeastr (MIT)

MIT License, see [LICENSE](LICENSE). Not affiliated with or endorsed by Nintendo.
