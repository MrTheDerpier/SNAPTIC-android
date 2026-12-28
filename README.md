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

## What you need

- **Your copy of the game**: `snaptic.exe` from Steam. On macOS, where Steam doesn't offer to install it,
  copy it from a Windows or Linux computer
- [gore](https://github.com/figurophobia/gore) 0.5.0, and
  [GDRE Tools](https://github.com/GDRETools/gdsdecomp/releases/tag/v2.7.4) **2.7.4**. Other versions of
  GDRE write slightly different files, and `gore setup` gets the newest one, so download it yourself
- Windows, macOS or Linux, with about 5 GB of free disk space
- [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (the normal one, not .NET) and
  its export templates, which you can install from Godot under *Editor > Manage Export Templates*
- Python 3.8 or newer. No extra packages
- The Android SDK with *build-tools*, *NDK (Side by side)* and *CMake*. The easiest way is
  [Android Studio](https://developer.android.com/studio), under *Settings > Languages & Frameworks >
  Android SDK > SDK Tools*. It brings its own Java too; without it you need JDK 17 or newer
- A 64-bit Android phone with Vulkan

## Turn the game into a project

The game's files are encrypted. `gore` unpacks them using your own `snaptic.exe`, and GDRE Tools makes a
project out of the result. No key is included here, so please don't post it in the issues.

    gore extract snaptic.exe -o raw
    gore recover raw -o project --gdre path/to/gdre_tools.x86_64

The GDRE program is called `gdre_tools.exe` on Windows. On macOS it is inside the app, at
`Godot RE Tools.app/Contents/MacOS/Godot RE Tools`.

Two messages at the end can be ignored: that a `theora_mosh` file is missing (the build makes it), and
that Godot 4.5.0 is needed (4.7.2 is right). Don't open `project` in Godot before building.

## Build it

Download this repo (*Code > Download ZIP*, or `git clone`), open a terminal in its folder and run:

**Windows** (PowerShell)

    $env:GODOT = "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"
    py build.py C:\path\to\project

**macOS**

    GODOT=/Applications/Godot.app/Contents/MacOS/Godot python3 build.py /path/to/project

**Linux**

    GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 python3 build.py /path/to/project

On Windows, keep the folders close to the drive, like `C:\snaptic`. Some of the game's file names are so
long that Windows gives up on them otherwise.

The app ends up in `out/SNAPTIC.apk`. Your project folder is only read, never changed.

| Setting | Meaning | Default |
|---|---|---|
| `GODOT` | the Godot program | `godot` |
| `GODOT_TEMPLATES` | folder with `android_release.apk` | where Godot installs them |
| `ANDROID_HOME` | the Android SDK | where Android Studio puts it |
| `ANDROID_NDK_HOME` | the NDK | the newest one in the SDK |
| `JAVA_HOME` | the JDK | your installed one, or Android Studio's |
| `KEYSTORE`, `KEYSTORE_PASS` | your own signing key | a new `work.keystore` |
| `JOBS` | how many compilers run at once | 2 |

Keep `work.keystore`. Android only accepts an update signed with the same key, and otherwise you have
to uninstall the app first, which deletes your save.

## Which files work

The changes are made for one exact version: Steam build **26094718** of the demo. The script compares
every file it is going to change before touching anything. If it says files are `different` or
`missing`, then the game was updated, another GDRE version was used, or the project was opened in
Godot, which rewrites files. Recover it again into an empty folder and use that untouched.

## How it works

1. Copies your project and applies `changes/`
2. Draws the touch buttons and app icons from the game's own window buttons and icon
3. Builds `theora_mosh/`, an Android version of the library behind the datamosh effect
4. Imports everything with textures for phones
5. Builds the level's shapes ahead of time, so the phone doesn't have to
6. Loads every script and scene once as a check, then exports and signs the app

`changes/files` holds new files. `changes/patches` holds edits to game files. A normal diff would quote
the original code, so these only say which lines to take from your copy, plus the lines that are new:

    = 10-45          lines 10 to 45 of your file
    + text           a new line
    ~ [[7,0,31],"x"] characters 0 to 31 of your line 7, then "x"

`tools/portpatch.py` makes and applies them.

## What has been tested

The whole build, from `snaptic.exe` to a signed APK, was run on Linux. On Windows and macOS, every push
[tests](.github/workflows/platforms.yml) everything that doesn't need the game: finding the tools,
applying changes, compiling the datamosh library, and exporting and signing a small app. If the real
build fails for you there, please open an issue with the log it names.

## License

[MIT](LICENSE) for everything written for this port. The game, its art and its name are not covered: they
belong to SNAPTIC LLC. That includes the screenshots, and the parts of the game that `changes/` refers to.
`theora_mosh/thirdparty/libtheora-mosh.patch` changes libtheora and stays under libtheora's BSD license.
