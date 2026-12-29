<img src="docs/icon-purple.png" width="96" alt="ARC15 icon">

# ARC15

Your apps and controls on an arc. Swipe in from a corner of the screen, slide to a button and let go. Let go near the corner to cancel.

For rootless iOS 15, by 0utlier.

## Features

- **15 kinds of button:** Open an App, Home, App Switcher, Previous App, Lock, Control Center, Notification Center, Siri, Screenshot, Screen Recording, Flashlight, Play/Pause, Mute, Power Options and Remote Companion
- The arc follows your finger as it opens and closes
- Works in apps, on the Home Screen and on the Lock Screen
- Any corner, with adjustable drag distance and sensitivity
- Your own picture for any button, including apps
- Export and import your buttons and settings

## Requirements

- iOS 15 with a rootless jailbreak such as Dopamine
- An arm64 device (A11 or older). There is no arm64e build for A12 and newer yet.
- PreferenceLoader

## Install

Download the `.deb` from Releases, open it in Sileo, install it and respring. Then go to **Settings > ARC15 > Buttons**.

## Buttons

Tap a button in **Settings > ARC15 > Buttons** to give it a picture from your photo library. Drag and pinch to center it in the circle. **Use Original Icon** puts the old one back.

**Power Options** can offer any of these. With one selected, the button does it straight away. With more, it shows a list. With none, the button is removed.

| Option | What it does |
|---|---|
| Respring | Restarts SpringBoard and the display services with `sbreload` |
| Restart SpringBoard | Restarts SpringBoard only |
| Safe Mode | Restarts SpringBoard without tweaks, through ElleKit |
| Power Off | Shuts the phone down |

## Remote Companion

ARC15 works both ways with [Remote Companion](https://github.com/saihgupr/remotecompanion) through its add-on system. Install both and ARC15 appears under Settings > Add-ons in Remote Companion.

**From ARC15 to Remote Companion.** Add a Remote Companion button to the arc and pick a number from 1 to 8. In Remote Companion, add the trigger **ARC15: Button** with the same number and attach any actions to it.

**From Remote Companion to ARC15.** Add the action **Open ARC15** to any trigger. The arc opens and stays open so you can tap a button. Tap anywhere else to close it, or it closes by itself after 10 seconds.

## Backup

**Export** saves your buttons, their pictures and your settings as a small JSON file. **Import** reads it back, skipping any app that is no longer installed and telling you which ones it skipped.

## Build

Needs clang, lld, [ldid](https://github.com/ProcursusTeam/ldid), dpkg-deb, and Python 3 with `cairocffi`. Theos is not required. The SDK comes from [theos/sdks](https://github.com/theos/sdks).

    SDK=/path/to/iPhoneOS15.6.sdk ./build.sh

| Path | What it is |
|---|---|
| `tweak/ARC15.m` | The arc, its gesture and settings, and a guard against crash loops |
| `tweak/A15Actions.m` | What each button does, and the log |
| `tweak/A15Geometry.h` | Layout maths, tested by `test/geometry_test.c` |
| `prefs/A15Prefs.m` | The Settings pane |
| `addon/` | The Remote Companion add-on |
| `resources.py` | Settings layout, plists and icons |

## Troubleshooting

**Settings > ARC15 > Copy Diagnostic Log** copies the log, which is at `/var/mobile/Library/Logs/arc15.log`. If SpringBoard stops early twice in a row, ARC15 sits out the next launch so you can remove it.

## Credit

Original Arc by @Muirey03 on X. ARC15 is a new tweak with its own code and artwork.
