<div align="center">

<img src="docs/images/hero.jpg" width="820" alt="Switch 2 Mac: a Switch 2 Pro Controller in front of a MacBook that runs a game">

# Switch 2 Mac: use a Switch 2 Pro Controller on macOS

Play Mac games with a Nintendo Switch 2 Pro Controller, over Bluetooth or USB-C.

[**Download**](https://github.com/vizzerx/switch-2-mac/releases/latest) · [Report a problem](https://github.com/vizzerx/switch-2-mac/issues)

**English** · [ภาษาไทย](README.th.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/controller-dark.png">
  <img src="docs/images/controller-light.png" width="760" alt="The settings window: a connected controller, with the pressed A and ZL buttons lit up on a drawing of it">
</picture>

</div>

macOS does not support this controller by itself. Switch 2 Mac sits in the menu bar and connects to it.
Games then see an Xbox or DualSense controller with fully analog sticks, or get key presses if they only
support the keyboard. You choose for each game.

## Features

- **Stays paired with your Switch 2.** Hold SYNC to play on the Mac, or press any other button to go back to
  the console.
- **A real gamepad for games,** over Bluetooth and USB-C, with fully analog sticks. Works with CrossOver and
  native Mac games.
- **Rumble** from games, over Bluetooth and USB-C, with adjustable strength.
- **GL and GR** act as any other button you choose, for example a press of the left stick.
- **Or key presses,** for games without controller support.
- **A profile per game,** with its own keys, A/B/X/Y order and choice of gamepad or keyboard. It takes over
  while the game is in front.
- **Switch profiles from the controller** by holding a button, even in a full-screen game.
- **Play in the background,** on one display while someone works on another. Depends on the game, see
  [below](#as-a-game-controller-over-bluetooth).
- **Any keyboard layout.** Keys are sent by position, so Thai, French or any other layout can be active.
- **Analog sticks for emulators** such as Dolphin and Cemu, through a DSU (cemuhook) server.
- **Motion for emulators.** Experimental, off by default.
- **Battery level** in the menu, with a warning when it runs low.
- **Disconnects when you forget it,** after 30 minutes without use over Bluetooth, or a time you choose.
- **Input test** that lights up each button you press.
- **Profiles as files**, to share the keys of a game.
- **English and Thai**, with updates that show what is new before you install them.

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
   - **Accessibility**, to press keys and create the gamepad
   - **Bluetooth**, to connect to the controller

To build it yourself instead, see [Development](docs/DEVELOPMENT.md).

## Connect the controller

Hold the small **SYNC** button on the controller until its lights sweep. A green banner says when it is
connected.

<img src="docs/images/banner.png" width="215" alt="Banner: Controller connected, Profile: Platformer">

SYNC is how you choose the Mac, each time you connect. The app does not change the pairing stored in the
controller, so any other button still calls your Switch 2, with no need to pair it again. The controller
never appears in the Bluetooth settings of macOS.

The app waits for the controller whenever it is open, so it also picks up one you are pairing with
something else. Choose **Stop Waiting** in the menu first, or turn off **Connect automatically**.

A controller that is not used for 30 minutes is disconnected, which saves its battery. The **Controller** page
has other times, and **Never**.

### As a game controller over Bluetooth

Games see a gamepad with fully analog sticks as soon as the controller is connected. Connect it before you
open the game. OpenJoystickDriver, which comes with the app, creates the gamepad in the background.

If the controller presses keys instead, choose **Games See › Game Controller** in the menu. This can happen
with settings from version 1.2.0 or older. The choice belongs to the active profile.

Games see an Xbox controller, so their button names follow that one; the **Controller** page has DualSense
too. The page of each profile, and the **Games See** menu, choose whether A, B, X and Y match by position or by
letter. Tested with CrossOver.

An Xbox controller has no GL, GR and C. On the page of a profile you can choose which button GL and GR act as;
C does not reach the game.

The controller rumbles when a game asks for it, also by cable. The strength, and a button to test it, are on the
**Controller** page.

To play on one display while someone works on another, turn on **Play in the background** on the same page and
open the game again. The game keeps its profile then, and games built on SDL read the controller behind other
windows. Those that use Apple's game controller support decide this themselves, and many ignore it there.

If games stop seeing any controller, quit CrossOver and restart the Mac. macOS can get stuck when a gamepad
disappears while CrossOver is open, so quit CrossOver before you plug in a cable or quit this app.

### With a cable

Plug the controller in with USB-C while the app is open. SYNC is not needed, and the pairing with your
Switch 2 stays as it is. Open the game after the app, so that it knows which button is which.

Games see the same Xbox or DualSense controller as over Bluetooth. For a game that needs keys, open its profile
and set **Games see** to **Keyboard**. The choice for all other games is on the **Default** page. Without the
Accessibility permission games see the controller itself, which those that only use Apple's game controller
support do not recognize. Motion only works over Bluetooth.

## Set up your games

<img src="docs/images/menu.png" width="260" align="right" alt="The menu: battery, disconnect, profile, what games see, settings">

Choose **Settings…** in the menu.

- **Change a key:** pick a profile, click a key and press the new one.
- **Add a game:** choose **Add Profile** and pick its app. Buttons you leave alone use the Default profile.
- **Switch by hand:** hold **C** for half a second for the next profile. The button can be changed or turned
  off under **General**. A key set for that button is sent as a short tap when you let go, so choose one
  that no game needs to hold.
- **Share a profile:** use **Export…** on its page, and **Add Profile › Import…** to read one.

For an emulator, add a DSU client with the address `127.0.0.1` and port `26760`. Motion is turned on under
**Emulators**.

<br clear="right">

## Troubleshooting

**The controller does not connect.** Hold SYNC until the lights sweep; a short press or another button is
not enough. Quit Switch2 Bridge if it is running, since both apps want the controller.

**It is connected, but no keys arrive.** Bring the game to the front: keys are not sent while the settings
are. If System Settings already shows the app as allowed under Accessibility, that entry may belong to an
older build. Choose **Allow…** in the setup assistant to replace it.

**It lags or drops out over Bluetooth.** Move closer, and keep USB 3 hubs and drives away from the Mac and
the controller, since they can disturb Bluetooth. A USB-C cable avoids the problem. The log notes a weak signal
and gaps in the input.

**Something else.** [Open an issue](https://github.com/vizzerx/switch-2-mac/issues) and attach the log from
`~/Library/Logs/Switch 2 Mac/`. It names the apps you had in front, so look through it first.

## Settings file

`~/Library/Application Support/Switch 2 Mac/mappings.json`. On first launch it is copied from Switch2
Bridge if that has one. The format is the same, plus `profile_order`,
`ble.auto_connect`, `ble.idle_minutes` (0 for never), `gamepad.background`, `dsu.motion`, `usb.mode` and `ble.mode` (`controller` or `keys`; `usb.mode` in a profile
counts for both), `gamepad.type` (`xbox`, `xbox-apple` or `dualsense`), `gamepad.follow_letters`, `gamepad.gl` and
`gamepad.gr` (a button name or `none`; these three also in a profile), `gamepad.rumble` (`off`, `light` or `normal`) and
`shortcuts.next_profile` (a button name, or `null` for off).

- A key is a character (`"e"`), a name (`"<enter>"`, `"<up>"`, `"<f5>"`), a key code (`"<key:82>"`) or
  `null` for none.
- A profile's `match` lists bundle IDs, app names or executable names.

After editing it by hand, choose **Reload** under Settings › General.

## Credits

Switch 2 Mac is a Swift rewrite of [Switch2 Bridge](https://github.com/mlstr0m/switch2bridge-macos) by
Aurélien Desert, whose work on the protocol made it possible. It installs beside the original and does not
change its settings.

- [OpenJoystickDriver](https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver) by Krystian Järveäär (MIT)
  creates the gamepad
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
