# Padmap

Play with a Nintendo Switch 2 Pro Controller on Omarchy, over Bluetooth or USB, and choose what each button does. Games see an Xbox 360 pad, so Xbox Cloud Gaming in Chrome works.

![The controller drawn with every button's Xbox name](docs/padmap.png)

## Two parts

- **`service/`** runs in the background as a system service. It reads the controller and presents the Xbox pad.
- **`padmap`** is the window. It shows what is pressed and changes the map, live.

```bash
bin/build
sudo service/install                        # sudo service/install --remove takes it away
cmake --install build --prefix ~/.local     # adds Padmap to the launcher
```

Hold SYNC on the controller to connect over Bluetooth, or plug it in. The controller is never paired, so it stays paired to its console, and SYNC is needed each time. Stop the service before pairing the controller to a console nearby, or this computer may answer first:

```bash
sudo systemctl stop switch2-xpad-wireless
```

## Shortcuts

| Key | Action |
|---|---|
| ↑ ↓, or a press on the controller | Pick a controller button |
| ← → | Change what it sends |
| P / L | Match A, B, X and Y by position / by letter |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo |
| ? | Show the shortcuts |
| Q | Quit |

## Limits

- No rumble or gyro.
- While the service runs, games see the Xbox pad instead of the original controller.
- Tested with one controller and one Intel Bluetooth adapter.
- Members of the `wheel` group can change the map. It can only send gamepad buttons, never keys.

`bin/test` runs the tests. USB needs a kernel with `hid-nintendo-switch2-usb`, which Omarchy's has.

## Credits

The Bluetooth protocol was worked out by [ndeadly](https://github.com/ndeadly/switch2_controller_research) and others, and [switch2-controllers-linux](https://github.com/trevlars/switch2-controllers-linux) showed the way to connect on Linux.
