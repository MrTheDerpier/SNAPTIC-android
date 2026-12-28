#!/bin/sh
# Starts build.py. Gets Python first if this computer has none.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; python="$here/deps/python/bin/python3"
works() { "$1" -c 'import sys, zlib, ssl; sys.exit(sys.version_info < (3, 8))' 2> /dev/null; }
# On a Mac without developer tools, python3 is only a button to install those.
if [ "$(uname)" != Darwin ] || xcode-select -p > /dev/null 2>&1 || [ "$(command -v python3)" != /usr/bin/python3 ]; then
	if command -v python3 > /dev/null && works python3; then exec python3 "$here/build.py" "$@"; fi
fi
if [ ! -x "$python" ]; then
	case "$(uname) $(uname -m)" in
		"Darwin arm64") name=aarch64-apple-darwin; sum=d48c41b0e03bb060c3a87e18b00e4b1947671fb0286fa6c9066e1637f40c82c8;;
		"Darwin x86_64") name=x86_64-apple-darwin; sum=f42a1c210e73a27dcbecb5bafc0ef6733b5d9f2606c73fc714ecef3e3428cfc0;;
		"Linux x86_64") name=x86_64-unknown-linux-gnu; sum=ff74eb4cbfedf13968cb04545b4626bbcd1c05bf976f7dbaa625cb5143ef44b7;;
		*) echo "STOP: this needs macOS, or Linux on an x86_64 processor" >&2; exit 1;;
	esac
	echo "Getting Python"
	mkdir -p "$here/deps"; cd "$here/deps"
	curl -fL --retry 4 -o python.tar.gz "https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.13.18+20261215-$name-install_only_stripped.tar.gz"
	if command -v sha256sum > /dev/null; then echo "$sum  python.tar.gz" | sha256sum -c -; else echo "$sum  python.tar.gz" | shasum -a 256 -c -; fi
	tar -xzf python.tar.gz; rm python.tar.gz; cd - > /dev/null
fi
exec "$python" "$here/build.py" "$@"
