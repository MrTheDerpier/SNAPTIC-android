# TheoraMosh for Android

The game's datamosh effect lives in a Windows library, `theora_mosh.dll`. Android can't load that, so
this is a rewrite with the same behaviour. `../build.sh` builds it for you.

- `src/mosh_codec.*`: the codec, without Godot
- `src/theora_mosh.*`: the part Godot talks to
- `fetch.sh`: downloads libogg 1.3.5, libtheora 1.2.0 and godot-cpp 4.5, and applies
  `thirdparty/libtheora-mosh.patch`, which scales motion vectors per block

To try the codec without Godot:

    ./fetch.sh
    cmake -S . -B build/test -DCMAKE_BUILD_TYPE=Release -DMOSH_EXTENSION=OFF -DMOSH_TEST=ON
    cmake --build build/test -j2 && ./build/test/mosh_test [folder for ppm images]

Add `-DMOSH_SANITIZE=ON` for ASAN and UBSAN. libogg, libtheora and godot-cpp keep their own licenses.
