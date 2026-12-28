#!/bin/bash
# Builds the Android app from your own copy of the game. See README.md.
# Usage: ./build.sh PROJECT_FOLDER
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$here/work"; out="$here/out"; game="$work/game"; logs="$work/logs"
say() { printf '\n== %s\n' "$*"; }
stop() { echo "STOP: $*" >&2; exit 1; }
quiet() { # log name, command...
	local log="$logs/$1.log"; shift
	"$@" > "$log" 2>&1 || { tail -15 "$log"; stop "that step failed, the whole log is in $log"; }
}

[ $# = 1 ] && [ -f "$1/project.godot" ] || stop "give the folder of your recovered project, the one with project.godot in it"
source_dir="$(cd "$1" && pwd)"
[ -d "$source_dir/.godot/imported" ] || stop "$source_dir has no .godot/imported folder. It has to be the folder as it was recovered, hidden files included"
case "$here/" in "$source_dir"/*) stop "keep this repo outside of the project folder";; esac

GODOT="${GODOT:-godot}"; SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
need=(python3 cmake make c++ curl git patch tar unzip convert java keytool)
for c in "${need[@]}" "$GODOT"; do command -v "$c" > /dev/null || stop "$c is missing"; done
version="$("$GODOT" --version 2> /dev/null | tail -1)"
[[ "$version" == 4.7.2.stable* ]] || stop "this needs Godot 4.7.2, not $version. Point GODOT at it"
templates="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/4.7.2.stable"
[ -f "$templates/android_release.apk" ] || stop "Godot's 4.7.2 export templates are missing from $templates"
JAVA="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")}"
newest() { ls -d "$1"/*/ 2> /dev/null | sort -V | tail -1 | sed 's,/$,,'; }
tools="$(newest "$SDK/build-tools")"; ndk="${ANDROID_NDK_HOME:-$(newest "$SDK/ndk")}"
[ -x "$tools/apksigner" ] || stop "Android build-tools are missing from $SDK. Set ANDROID_HOME if they are elsewhere"
[ -f "$ndk/build/cmake/android.toolchain.cmake" ] || stop "the Android NDK is missing from $SDK"
mkdir -p "$logs" "$out"

say "Copying the project"
rm -rf "$game"; cp -r "$source_dir" "$game"

say "Changing it"
python3 -I "$here/tools/portpatch.py" apply "$here/changes" "$game"

say "Drawing buttons and icons"
mkdir -p "$game/mobile/buttons"
python3 -I "$here/tools/make_buttons.py" "$game" "$game/mobile/buttons"
"$here/tools/make_launcher.sh" "$game"

say "Building the datamosh library (slow the first time)"
mosh="$here/theora_mosh"; bin="$game/game/post_processing/theora_mosh/bin"; mkdir -p "$bin"
quiet fetch "$mosh/fetch.sh"
quiet mosh-linux cmake -S "$mosh" -B "$mosh/build/linux" -DCMAKE_BUILD_TYPE=Release
quiet mosh-linux cmake --build "$mosh/build/linux" -j"${JOBS:-2}" --target theora_mosh
quiet mosh-android cmake -S "$mosh" -B "$mosh/build/android" -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 -DANDROID_STL=c++_static
quiet mosh-android cmake --build "$mosh/build/android" -j"${JOBS:-2}" --target theora_mosh
cp "$mosh/build/linux/libtheora_mosh.so" "$bin/libtheora_mosh.linux.template_release.x86_64.so"
cp "$mosh/build/android/libtheora_mosh.so" "$bin/libtheora_mosh.android.template_release.arm64.so"

# Godot gets settings of its own here, so yours stay as they are.
export XDG_CONFIG_HOME="$work/config"; mkdir -p "$XDG_CONFIG_HOME/godot"
cat > "$XDG_CONFIG_HOME/godot/editor_settings-4.7.tres" <<EOF
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "$JAVA"
export/android/android_sdk_path = "$SDK"
EOF
godot() { "$GODOT" --headless --path "$game" "$@"; }

# Godot prints errors about editor plugins that aren't in the game. Those are harmless, so look at
# results instead of at its exit code.
say "Importing (slow)"
godot --import > "$logs/import.log" 2>&1 || true
say "Preparing the level's shapes"
godot -s res://mobile/bake_shapes.gd > "$logs/bake.log" 2>&1 || true
grep "^BAKE" "$logs/bake.log" || true
for f in ready_shapes prepared_shapes; do [ -s "$game/mobile/$f.res" ] || stop "$f.res was not made, see $logs/bake.log"; done
say "Checking every script and scene"
PORT_CHECK=1 godot --editor > "$logs/check.log" 2>&1 || true
grep "PORT_CHECK" "$logs/check.log" || stop "the check did not finish, see $logs/check.log"
grep -q "PORT_CHECK done: .* 0 bad" "$logs/check.log" || stop "some files don't load, see $logs/check.log"

say "Exporting"
rm -f "$work/unsigned.apk"
godot --export-release Android "$work/unsigned.apk" > "$logs/export.log" 2>&1 || true
[ -s "$work/unsigned.apk" ] || { tail -15 "$logs/export.log"; stop "nothing was exported, see $logs/export.log"; }

say "Signing"
key="${KEYSTORE:-$here/work.keystore}"; export KEYSTORE_PASS="${KEYSTORE_PASS:-snaptic}"
[ -f "$key" ] || quiet key keytool -genkeypair -keystore "$key" -storepass:env KEYSTORE_PASS -keypass:env KEYSTORE_PASS \
	-alias snaptic -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=My own build"
"$tools/apksigner" sign --v4-signing-enabled false --ks "$key" --ks-pass env:KEYSTORE_PASS --out "$out/SNAPTIC.apk" "$work/unsigned.apk"
"$tools/apksigner" verify "$out/SNAPTIC.apk"
"$tools/zipalign" -c -P 16 4 "$out/SNAPTIC.apk" || stop "the APK is not aligned"
rm "$work/unsigned.apk"
say "Done: $out/SNAPTIC.apk"
echo "Keep $key. Android only installs an update over the old app if both were signed with the same key."
