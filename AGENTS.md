# For agents

- **Making a mod?** Everything is in [mods/AGENTS.md](mods/AGENTS.md). You don't need to touch anything
  outside of the folder of your mod.
- **Changing the port itself?** `build.py` builds the app, `changes/` holds the changes to the game, and
  [DIFFERENCES.md](DIFFERENCES.md) says what they do. `changes/` is made by `tools/portpatch.py make`, so
  don't edit the `.port` files by hand.
- Never commit files of the game, its encryption key, a built APK, or anything from `work/`, `out/` and `deps/`.
