# TheoraMosh for Android

The game's datamosh effect lives in a Windows library, `theora_mosh.dll`. Android can't load that, so
this is a rewrite with the same behaviour. `prebuilt/` has it ready to use. To compile it yourself, run
`python3 build.py NDK_FOLDER`.

- `src/mosh_codec.*`: the codec, without Godot
- `src/theora_mosh.*`: the part Godot talks to
- `fetch.py`: downloads libogg 1.3.5, libtheora 1.2.0 and godot-cpp 4.5, and applies
  `thirdparty/libtheora-mosh.patch`, which scales motion vectors per block

To try the codec without Godot:

    python3 fetch.py
    cmake -S . -B build/test -DCMAKE_BUILD_TYPE=Release -DMOSH_EXTENSION=OFF -DMOSH_TEST=ON
    cmake --build build/test -j2 && ./build/test/mosh_test [folder for ppm images]

Add `-DMOSH_SANITIZE=ON` for ASAN and UBSAN. libogg, libtheora and godot-cpp keep their own licenses.
