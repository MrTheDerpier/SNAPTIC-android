#!/bin/bash
# Downloads the libraries TheoraMosh is built from into thirdparty/ and godot-cpp/.
set -euo pipefail
cd "$(dirname "$0")"
get() { # folder, sha256, url
	[ -e "$1/.ready" ] && return
	curl -fL --retry 3 -o "$1.tar.gz" "$3"
	echo "$2  $1.tar.gz" | sha256sum -c -
	rm -rf "$1"; mkdir -p "$1"; tar -xzf "$1.tar.gz" -C "$1" --strip-components=1; rm "$1.tar.gz"
}
get thirdparty/libogg 0eb4b4b9420a0f51db142ba3f9c64b333f826532dc0f48c6410ae51f4799b664 https://downloads.xiph.org/releases/ogg/libogg-1.3.5.tar.gz
touch thirdparty/libogg/.ready
get thirdparty/libtheora 279327339903b544c28a92aeada7d0dcfd0397b59c2f368cc698ac56f515906e https://downloads.xiph.org/releases/theora/libtheora-1.2.0.tar.gz
[ -e thirdparty/libtheora/.ready ] || patch -d thirdparty/libtheora -p1 < thirdparty/libtheora-mosh.patch
touch thirdparty/libtheora/.ready
if [ ! -e godot-cpp/.ready ]; then
	rm -rf godot-cpp
	git clone -q --depth 1 --branch godot-4.5-stable https://github.com/godotengine/godot-cpp godot-cpp
	[ "$(git -C godot-cpp rev-parse HEAD)" = e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77 ] || { echo "STOP: godot-cpp is not the expected version"; exit 1; }
	touch godot-cpp/.ready
fi
