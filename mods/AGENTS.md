# Making mods for SNAPTIC on Android

This is written for coding agents, and works for people too. A mod is a zip with a `mod.json`, a Godot
script and an icon. The user installs it in the title screen under *Mods > Install Mod*.

## Do this

```sh
python3 mods/mod.py new my-mod      # a folder with a small working mod
# edit my-mod/mod.json, my-mod/main.gd and my-mod/icon.png
python3 mods/mod.py check my-mod    # finds mistakes without the game
python3 mods/mod.py test my-mod     # runs it in the real game, without a window
python3 mods/mod.py pack my-mod     # makes my-mod.zip
```

`test` needs `build.bat` or `build.sh` to have run once, since that leaves the unpacked game in
`work/game`. It installs the mod, plays a level, presses the mod's buttons, tries all options, switches the
mod off, and prints every script error with its line. It ends with `done, 0 bad` if all went well. It
doesn't play the game for you: check with your own `print()` or `push_error()` that the mod does what it
should. `push_error()` counts as bad.

**If you can't run `test`, say so to the user.** Don't claim a mod works when only `check` passed.

## Rules that matter

1. **Check for null before using anything typed.** The app is a release build. There,
   `var n: Node = null; n.get_child(0)` **crashes the whole game**, and other mistakes are skipped without a
   message. `test` runs a debug build, which reports both.
2. **Mods are only switched on and off in the title screen**, never inside a level. So whatever you do to
   the player or a level needs no undoing: both are gone by then. Whatever outlives a level does (`Engine`,
   `Input`, resources). Use `change()` or `_mod_disabled()` for those.
3. **Every level has a new player.** Set things up in `_player_ready()`, and don't keep the player in a
   variable without `is_instance_valid()`.
4. **No `class_name`** in mods. Use `const Other = preload("other.gd")`, relative to the script.
5. **Files in a mod aren't imported by Godot.** `load("picture.png")` doesn't work on them. Use
   `texture()`, `sound()` and `model()`. Scenes (`.tscn`), scripts, `.tres` and `.gdshader` work with
   `resource()`, but such a scene can't refer to a picture or sound in the mod. Set those in code.
6. **It has to run on a phone at 60 fps.** Don't search the whole level or make nodes every frame.
7. No internet: the app doesn't have that permission. No native libraries either.
8. Don't copy files of the game into a mod. Load them from `res://`.

## mod.json

```json
{
	"api": 1,
	"id": "moon-gravity",
	"name": "Moon Gravity",
	"version": "1.0",
	"author": "Your name",
	"description": "Jump higher and fall slower.",
	"website": "https://example.com",
	"requires": ["another-mod-id"],
	"options": [
		{"key": "gravity", "type": "slider", "label": "Gravity", "min": 0.1, "max": 2, "step": 0.05, "default": 0.35, "help": "1 is normal."},
		{"key": "marble", "type": "toggle", "label": "Marble too", "default": true},
		{"key": "mood", "type": "choice", "choices": ["Calm", "Wild"], "default": "Calm"},
		{"key": "title", "type": "text", "default": "Hello"}
	]
}
```

| Key | |
|---|---|
| `api` | **Needed.** Version of this API, now `1` |
| `id` | **Needed.** `a-z 0-9 - _`. Never change it: a zip with the same id is an update, and keeps the user's options |
| `name`, `version` | **Needed.** Any text |
| `author`, `description`, `website` | Shown in the menu. The website has to start with `https://` |
| `main`, `icon` | Other names than `main.gd` and `icon.png`. The icon should be square, 128x128 is plenty. png, jpg or webp |
| `requires` | Ids of mods that have to run first. This one doesn't start without them |
| `options` | The menu draws these. Every one needs `key`, `type` and `default`. `label` and `help` are optional |

`mod.json` has to be at the top of the zip, or in the only folder there.

## main.gd

Extends `Mod`, which is a `Node` that exists while the mod is on. `_process`, `_physics_process` and `_input`
work as usual, and stop while the game is paused.

```gdscript
extends Mod


func _player_ready(player: Player) -> void:
	player.can_mouse_drag = true
```

**Called by the game.** Override what you need:

| | |
|---|---|
| `_mod_enabled()` | The mod was switched on, or the game started with it on |
| `_mod_disabled()` | About to be switched off |
| `_title_opened(level: Node)` | The title screen is there. `level` is the scene behind it |
| `_level_started(level: Node)` | A level was loaded or reloaded |
| `_player_ready(player: Player)` | The player of that level can be used |
| `_option_changed(key: String, value: Variant)` | The user moved an option. Only happens in the title screen |

**For you to call:**

| | |
|---|---|
| `option("key")` | What the user chose: `bool` for toggle, `float` for slider, `String` for choice and text |
| `set_option("key", value)` | Changes it |
| `change(object, ^"property", value)` | Sets it, and puts the old value back when the mod is switched off |
| `replace_resource("res://...", with)` | From now on, the game loads `with` instead. Call it in `_mod_enabled()`. Use the same type of resource. Scripts that `preload` the file and are already running keep the old one |
| `add_button("name", icon, callable, KEY_1)` | A touch button in the top left while playing, about six fit. Returns its input action, for `Input.is_action_pressed()`. The icon should be white on transparent. The key is optional |
| `put_button_right(action)` | Moves that button next to the marble button, for things needed in the middle of the action. Three fit there, for all mods together. New in 1.16, so use `if has_method(&"put_button_right"): call(&"put_button_right", action)` to also run on 1.15 |
| `light_button(action, on)`, `show_button(action, on)` | Make it look pressed, or hide it |
| `texture("a.png")`, `sound("a.ogg")`, `model("a.glb")`, `resource("a.tscn")` | Load files of the mod. `model()` gives a `Node3D` |
| `file("a.txt")` | The path of any file in the mod, for `FileAccess` |
| `toast("text")` | A short message on screen |
| `save_value("key", value)`, `load_value("key", default)` | Remembered until the mod is uninstalled. Give a default that isn't null |
| `is_mod_on("id")` | Whether another mod runs |
| `info`, `folder` | The contents of `mod.json`, and where the mod is |

## Finding your way in the game

After a build, the whole game is in `work/game`. Read it instead of guessing: `grep -rn` there answers most
questions. All its classes can be used by name. Good places to start:

| | |
|---|---|
| `Global.get_player()`, `.get_camera_holder()`, `.get_world()` | The player, the camera, the parent of the level. Can be null |
| `actors/player/player.gd` | `Player`. Its `player_mode` is `CHARACTERBODY`, `MARBLE` or `RAGDOLL`, each with its own body: `characterbody`, `marble`, `ragdoll_torso`. `get_current_body()` gives the right one |
| `player.velocity` | Works in every mode |
| `player.velocity_component` | `teleport_entity(transform, velocity)`, and `movement_configs` with speeds and gravity. Those are shared resources that outlive the level: add a `MovementModifier` and remove it in `_mod_disabled()`, see `moon-gravity` |
| `player.movement_state_machine` | `current_state`, one of `actors/player/player_states/` |
| `player.health`, `player.checkpoint_saver` | `damageable` and `killable`, and `get_respawn_position()` |
| `Settings` | Everything in the options menu. Read them freely, but setting one is stored like the user did it, and stays after the mod is gone |
| `GameInput.get_move_vector()` | The stick or the movement keys. Actions: `jump`, `do_marble`, `interact`, `orient_camera`, `pause` |
| `AudioManager.play_sound_effect(SFX.Name.JUMP)` | The sounds are in `autoloads/audio/sfx_registry.gd` |
| `LevelLoader.load_level(LevelLoader.LevelName.GYM)` | `mirraxis` is the real level, `gym` and `test_room` are small |
| `TheoraMoshEffect.instance` | `mosh()` smears the picture. Can be null |
| `WindowsScreen.instance` | The desktop with the draggable windows. Can be null |
| `game/debug/dev_commands.gd` | The developer commands. Short examples of how to teleport, spawn windows and more |

`_level_started()` gets the level itself: `level.find_children("*", "MagnetArea3D", true, false)` once is
fine. Levels have thousands of nodes, so don't do it every frame.

**Good to know:**

- The root of `mirraxis` is a plain `Node`, not a `Node3D`. The small levels hide that mistake.
- `mirraxis` starts with an intro of about 40 seconds, and `test_room` with a video. A `toast()` from
  `_player_ready()` is never seen there. Wait until `CutscenePlayer.instance` is null or not `is_covering_screen()`.
- `Player` itself never moves. Its position is `player.get_current_body().global_position`.
- To throw the player up, set `velocity` and, on foot, go to the state `Aerial` with
  `{&"min_gravity_duration": 99.0}`. Otherwise the game cuts the jump short.
- What the player touches can be freed at any time, also by other mods. A freed object can't be passed to a
  typed argument or looped over as a typed variable: take a `Variant` and ask `is_instance_valid()`.
- The left half of the screen is the movement stick. Buttons of mods are on that side too, so make them
  tap on and tap off instead of holding.
- `_input()` of a mod gets fingers before the game does. `get_viewport().set_input_as_handled()` keeps them from it.
- `WindowsScreen` survives a reload of the level.
- `mirraxis` has no walls that Anon can cling to, only `test_room` does. It is also nearly white, so glowing
  (additive) effects are invisible there.
- The finished app isn't exactly the project that `mod.py test` runs. For example, the paths of a `SceneState` start with
  `./` in the project, but not in the app. If something works in the test and not on the phone, look for that first.
- `Player.ragdoll()` also works during dialogue, whose state is called `Locked`. Check for that yourself.
- With `player.health.killable` off, *Respawn* in the pause menu hides Anon and never brings them back, since it
  waits for a death. `handy-buttons` shows how to deal with that.
- In `gym`, the picture doesn't come from `Global.get_camera_holder().camera`. Ask the viewport for its camera.
- Pictures drawn with a `SubViewport` don't work in `test`, which has no graphics. Skip them if
  `DisplayServer.get_name() == "headless"`. `test --window` has graphics.

The code uses static types everywhere, tabs, and Godot 4.7. Nodes you add to `level` disappear with it.

## Examples

- [drag-anywhere](examples/drag-anywhere): the shortest useful mod
- [moon-gravity](examples/moon-gravity): options, and changing shared resources safely
- [handy-buttons](examples/handy-buttons): touch buttons, slow motion, teleporting, datamosh
- [anon-colors](examples/anon-colors): a window on the game's desktop, and private copies of shared materials
- [not-responding](examples/not-responding): making solid things in the level, launching the player
- [lan-cable](examples/lan-cable): taps on the world, forces on the player in all three modes, a cable
- [solid-doodle](examples/solid-doodle): taking over fingers, a toolbar, building meshes and collision
- [cursor-boss](examples/cursor-boss): an enemy, a place of its own, a health bar, music
- [fake-online](examples/fake-online): many characters with the looks and moves of Anon, kept cheap
- [ragdoll-control](examples/ragdoll-control): physics of the ragdoll, presets that move other options

Some of these use members that start with `_`, because there is no public way. That works, but can break with
an update of the port.

## When it goes wrong on the phone

The mod's page in the menu shows errors from starting it, with a button that copies them. If the game
crashes with mods on, they are all held back the next time, and the menu names the mod if it crashed while
starting. The user can then disable it. Ask for that text, and look for a missing null check first.
