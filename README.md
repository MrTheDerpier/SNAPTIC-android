# SNAPTIC for Android

An unofficial Android port of the **SNAPTIC Demo**, built on your computer from your own copy of the
game. You get touch controls, windows you can use with a finger, and a renderer that runs at 45 to
55 fps on a Galaxy A17, where the first version managed about 10.

| | |
|---|---|
| ![Anon next to Zip, with the touch controls](docs/zip.jpg) | ![Zip introducing himself](docs/dialogue.jpg) |
| ![Running past the red pillars](docs/pillars.jpg) | ![Running through the first hall](docs/running.jpg) |

These show an earlier version of the port, running on a PC at the size of the phone's screen. The buttons
have been redrawn since:

![The current buttons: marble, jump, interact, camera, windows, pause, and three developer ones](docs/buttons.png)

[DIFFERENCES.md](DIFFERENCES.md) lists what is different from the PC game and why.

**There is no game in here.** Apart from the screenshots, there is nothing from it: no APK, levels, sound
or original code, and please don't ask for them. SNAPTIC belongs to SNAPTIC LLC, who have nothing to do
with this project. The demo is [free on Steam](https://store.steampowered.com/app/5273300/). If you like
it, support the full game. Please don't share the APK you build either.

## Build it

You need the free [SNAPTIC Demo](https://store.steampowered.com/app/5273300/), about 4 GB of free disk
space and a 64-bit Android phone with Vulkan. The script gets everything else.

1. Install the demo in Steam. On a Mac, where Steam doesn't offer it, copy `snaptic.exe` from another
   computer.
2. Download this repo with *Code > Download ZIP* and unpack it. On Windows, put it close to the drive,
   like `C:\snaptic`, because some of the game's file names are very long.
3. Start the script:
   - **Windows:** double-click `build.bat`
   - **macOS and Linux:** run `./build.sh` in a terminal
4. Copy `out/SNAPTIC.apk` to your phone and open it there.

It finds the game in your Steam library. If the game is somewhere else, drop `snaptic.exe` on `build.bat`,
or run `./build.sh /path/to/snaptic.exe`.

The first time, it downloads about 350 MB of tools and asks you to agree to Google's terms for the Android
ones. They all go into the `deps` folder, so nothing is installed on your computer. To clean up afterwards,
delete `deps` and `work`.

Delete only `deps` if you want to make mods, since `work` has the unpacked game to test them with.

Keep `work.keystore`. Android only accepts an update signed with the same key, and otherwise you have to
uninstall the app first, which deletes your settings and mods. To use a key of your own, set `KEYSTORE` and
`KEYSTORE_PASS`.

## Mods

The title screen has a *Mods* page. Press *Install Mod*, pick a zip, and it's on. There you can also change a
mod's options, switch it off or uninstall it.

Get these as zips from the [releases](https://github.com/MrTheDerpier/SNAPTIC-android/releases). Don't unzip them:

| | |
|---|---|
| **Anon Colors** | A window to change the color of Anon, with glow and rainbow |
| **Not Responding** | Run through the sky on error messages |
| **LAN Cable** | A grappling hook made of an ethernet cable |
| **Solid Doodle** | Draw platforms, trampolines and rocket roads with your finger |
| **Cursor Boss** | Fight a giant mouse cursor in its own arena |
| **Fake Online** | Fake players that run around, follow you, flee, ragdoll, chat and help fight the Cursor Boss |
| **Ragdoll Control** | Go limp whenever you like, with 23 settings |
| **Handy Buttons** | Slow motion, last checkpoint, datamosh, can't die |
| **Moon Gravity** | Jump higher and fall slower |
| **Drag Anywhere** | Throw Anon around from the start |

They need version 1.15 of the port, and Ragdoll Control can have its button on the right from 1.16. Their code is in [mods/examples](mods/examples). `python3 mods/mod.py pack` and
the folder makes a zip of it.

To make your own, point a coding agent at [mods/AGENTS.md](mods/AGENTS.md) and say what you want, or read it
yourself. A mod is a small Godot script with a `mod.json` and an icon.

Mods are programs, and can do anything the game can. Only install ones from people you trust. If the game
crashes with mods on, it starts without them the next time.

## Which files work

The changes are made for one exact version: Steam build **26094718** of the demo. The script compares
every file it is going to change before touching anything. If it says files are `different` or
`missing`, the game was probably updated.

## How it works

1. Downloads the tools, each in the exact version this was tested with, and checks them:
   [gore](https://github.com/figurophobia/gore), [GDRE Tools](https://github.com/GDRETools/gdsdecomp),
   [Godot](https://godotengine.org/), [Java](https://adoptium.net/) and Android's build tools. If there is
   no Python, `build.bat` and `build.sh` get that first
2. Unpacks your copy of the game with gore and turns it into a Godot project with GDRE Tools
3. Applies `changes/`, and draws the touch buttons and app icons from the game's own window buttons and icon
4. Imports everything with textures for phones
5. Builds the level's shapes ahead of time, so the phone doesn't have to
6. Loads every script and scene once as a check, then exports and signs the app

The game's files are encrypted. gore finds the key in your own `snaptic.exe`. It isn't included here, and
the script keeps it out of the logs, so please don't post it in the issues.

`theora_mosh/` is an Android version of the library behind the datamosh effect, with its source.

`changes/files` holds new files. `changes/patches` holds edits to game files. A normal diff would quote
the original code, so these only say which lines to take from your copy, plus the lines that are new:

    = 10-45          lines 10 to 45 of your file
    + text           a new line
    ~ [[7,0,31],"x"] characters 0 to 31 of your line 7, then "x"

`tools/portpatch.py` makes and applies them.

## What has been tested

The whole thing, from `snaptic.exe` to a signed APK, was run on Linux. On Windows and macOS, every push
[tests](.github/workflows/platforms.yml) all steps with a tiny project instead of the game, starting without
Python or any of the tools. If the real build fails for you there, please open an issue with the log it
names.

## License

[MIT](LICENSE) for everything written for this port. The game, its art and its name are not covered: they
belong to SNAPTIC LLC. That includes the screenshots, and the parts of the game that `changes/` refers to.
`theora_mosh/thirdparty/libtheora-mosh.patch` changes libtheora and stays under libtheora's BSD license.
