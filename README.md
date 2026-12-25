<p align="center">
  <img src="banner.jpg" alt="Padmap, for Omarchy" width="100%">
</p>

<p align="center">
  <b>Play with a Nintendo Switch 2 Pro Controller on <a href="https://omarchy.org">Omarchy</a>, over Bluetooth or USB.</b><br>
  Xbox Cloud Gaming ready · a profile per game · rumble · battery in the bar
</p>

<p align="center">
  <img alt="Omarchy 4" src="https://img.shields.io/badge/Omarchy-4-e8743b?style=flat-square&labelColor=1c1917">
  <img alt="Omarchy shell plugin" src="https://img.shields.io/badge/shell%20plugin-Quickshell-e8743b?style=flat-square&labelColor=1c1917">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-e8743b?style=flat-square&labelColor=1c1917">
</p>

<p align="center">
  <a href="#get-started">Get started</a> ·
  <a href="#what-you-get">What you get</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#limits">Limits</a> ·
  <a href="#update-and-remove">Remove</a>
</p>

<p align="center">
  <img src="docs/padmap.png" alt="The Padmap window: the controller with what every button sends, profiles, rumble and dead zone" width="640">
</p>

Chrome doesn't know this controller's buttons, and Linux only drives it over a cable. Padmap reads it, wirelessly too, and shows games an Xbox 360 pad.

## Get started

**1. Install the plugin.** It adds a button to the bar.

```bash
omarchy plugin add https://github.com/JeoCrypto/omarchy-padmap --enable
```

**2. Finish setting up.** Click the button, then *Finish setting up*. That opens a terminal and runs [`setup`](setup), which builds the window and asks for your password to install the [controller service](service/install). Or run it yourself:

```bash
~/.config/omarchy/plugins/io.github.jeocrypto.padmap/setup
```

**3. Hold SYNC on the controller** until it connects, or plug it in. Start your game after that.

SYNC is needed each time. The controller is never paired with the computer, so it stays paired to its console.

## What you get

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🎮 Works in Xbox Cloud Gaming</h3>
      Games see an Xbox pad, in Chrome and anywhere else.
    </td>
    <td width="50%" valign="top">
      <h3>🗂️ A profile per game</h3>
      Up to 12 maps. Switch from the bar, the window or a key, in the middle of a game.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>🔤 By letter or by position</h3>
      Nintendo and Xbox swap A with B and X with Y. Match the letters the game shows, or where your thumb expects them.
    </td>
    <td valign="top">
      <h3>📳 Rumble</h3>
      Games can shake the controller, as strongly as you like, up to the safe limit the Linux driver uses.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>🔋 Battery in the bar</h3>
      An estimate from the battery's voltage, over Bluetooth.
    </td>
    <td valign="top">
      <h3>💻 Lid closed, game on</h3>
      While a controller is connected, closing the lid doesn't suspend the computer, so a game on a TV keeps going.
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/panel.png" alt="The bar panel: connection, battery, profiles, button matching and rumble" width="304">
</p>

In the window, a button that sends Xbox's A, B, X or Y shows it in green, red, blue or yellow, in your theme's shades.

The back buttons GL and GR, Capture and C do nothing until you give them an Xbox button. **Stick dead zone** ignores a stick that drifts.

## Keys

On the controller, with the d-pad while you hold **C**:

| Buttons | Action |
|---|---|
| C + ↑ | Bring Xbox Cloud Gaming to the front, full screen |
| C + ↓ | Leave full screen |
| C + → / ← | Move it to the next / previous screen |

These need the bar button, and work while C sends nothing, as it does at first. The game doesn't see the d-pad while you hold C. `padmap-ctl game front`, `window`, `next` and `previous` do the same from a script or a key.

In the window:

| Key | Action |
|---|---|
| ↑ ↓, or a press on the controller | Pick a controller button |
| ← → | Change what it sends |
| 1 – 9 | Use a profile |
| N / F2 / Delete | New, rename or remove a profile |
| P / L | Match A, B, X and Y by position / by letter |
| T | Try the rumble |
| U | Switch between Xbox pad and original, with a cable |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo |
| ? | Show the shortcuts |
| Q | Quit |

For a key that goes to the next profile, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + F9", "Next controller profile", "omarchy-shell io.github.jeocrypto.padmap nextProfile")
```

`padmap-ctl` does the same from scripts, such as `padmap-ctl profile Forza`. Run it alone for the list. To keep the battery level out of the bar, add `"showBattery": false` to the widget in `~/.config/omarchy/shell.json`.

## Languages

Padmap follows the language picked in Omarchy under Setup > Region > Language, without a restart: Arabic, Brazilian Portuguese, Chinese (Simplified), Czech, Danish, Dutch, English, Finnish, French, German, Italian, Japanese, Korean, Norwegian, Polish, Portuguese, Russian, Spanish, Swedish, Turkish and Ukrainian. Others show English.

Most were translated by an AI and not yet read by a native speaker. Corrections are welcome in [`src/i18n`](src/i18n) for the window and [`i18n`](i18n) for the bar.

## Limits

- No gyro, and no battery level over a cable.
- Over Bluetooth there is only the Xbox pad. With a cable, *Original* leaves the controller as it is, for games that know it; Xbox Cloud Gaming needs the Xbox pad.
- While a controller is connected, a closed laptop stays awake, so don't put it in a bag like that. Over Bluetooth the controller disconnects after 15 idle minutes.
- To pair the controller to a console nearby, first run `sudo systemctl stop switch2-xpad-wireless`, or this computer may answer it first.
- Tested with one controller, one Intel Bluetooth adapter and Omarchy 4.5.

## What it installs

`setup` puts the window, `padmap-ctl` and a launcher entry in `~/.local`. With your password it adds:

- `/usr/local/bin/switch2-xpad`, the service: Python, no dependencies
- two systemd units and a udev rule, which start it
- `/var/lib/switch2-xpad`, your settings

The service runs as root in a restricted sandbox without network access, because it creates the virtual pad and uses Bluetooth directly. Members of the `wheel` group can change its settings. Those can only send gamepad buttons, never keys.

## Update and remove

```bash
omarchy plugin update io.github.jeocrypto.padmap
~/.config/omarchy/plugins/io.github.jeocrypto.padmap/setup
omarchy restart shell
```

To remove everything, your profiles included:

```bash
~/.config/omarchy/plugins/io.github.jeocrypto.padmap/setup --remove
omarchy plugin remove io.github.jeocrypto.padmap
```

## Development

`bin/test` builds the window and runs every test. None of them needs a controller.

| Part | Where |
|---|---|
| Bar button and panel | `Panel.qml`, `i18n/`, `bin/padmap-ctl` |
| Window, Qt 6 | `src/` |
| Controller service | `service/` |

## Requirements

- Omarchy 4. `setup` needs `cmake`, a C++ compiler and Qt 6, which Omarchy includes.
- A cable needs a kernel with `hid-nintendo-switch2-usb`, which Omarchy's has.

## Credits

The Bluetooth protocol was worked out by [ndeadly](https://github.com/ndeadly/switch2_controller_research) and others. [switch2-controllers-linux](https://github.com/trevlars/switch2-controllers-linux) showed the way to connect on Linux. The rumble limit and frequencies are the Linux driver's.

Not affiliated with Nintendo or Microsoft.

---

<p align="center">
  <b>Part of the Golden Gate set for Omarchy</b><br>
  <a href="https://github.com/JeoCrypto/omarchy-golden-gate-theme">Golden Gate theme</a> ·
  <a href="https://github.com/JeoCrypto/omarchy-glass-dock">Glass Dock</a> ·
  <a href="https://github.com/JeoCrypto/omarchy-control-center">Control Center</a> ·
  <a href="https://github.com/JeoCrypto/omarchy-spotlight-apps">Spotlight Apps</a> ·
  <a href="https://github.com/JeoCrypto/omarchy-snap-layouts">Snap Layouts</a> ·
  <a href="https://github.com/JeoCrypto/omarchy-padmap">Padmap</a>
</p>

<p align="center"><sub>Contributed by <a href="https://vgsi.pt">VGSI</a> · MIT licence</sub></p>
