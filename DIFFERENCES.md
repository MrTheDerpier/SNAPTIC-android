# What is different from the PC game

The levels, story, music, physics and moves are the ones from the PC game. The port changes how it is
drawn, how much work happens out of sight, and how you control it.

The port was tuned on a Galaxy A17 (Mali-G68), at 2340x1080. It went from about **10 fps to 45-55
fps**, and graphics memory from **515 MB to 283 MB**. Other phones will give other numbers.

## Things you can see

| | PC | Android |
|---|---|---|
| Resolution of the 3D view | drawn at twice the size, then scaled down | drawn at the size of the pixel art (585x270 on the A17). *Smoother 3D* in the settings brings the PC way back |
| Shape of the picture | 4:3 | the whole screen, or 4:3 if you turn off *Fill Screen* |
| Sharpening | at full screen resolution | at half the size where pixels are big enough, then scaled up. Edges are a tiny bit softer |
| Snow | 8000 flakes per emitter | 2500 |
| Small balls (magnets, marble) | finer | fewer triangles |
| One detailed 3D text | always drawn | hidden from 60 metres on |
| Glass in the distance | full detail | simpler shapes, without the ones that shaded wrongly |
| Bounce effect | 4096 pixel sheet | 2048 pixel sheet, same size on screen |
| Textures | S3TC/BPTC | ETC2/ASTC, which is what phones read. Compression looks slightly different up close |
| Datamosh on teleports | in step with the picture, longer | trails the picture by a few frames and wraps up sooner |
| Text in windows you aren't using | sharp | a bit coarser, until you use them |
| Frame rate limit | none | 60 to begin with |

## Mods

The PC demo has no mods. The port adds a *Mods* page to the title screen, a loader (`mobile/mods/`), and room
for mods' buttons in the touch controls. Without mods, nothing about the game changes. See
[mods/AGENTS.md](mods/AGENTS.md).

## Shaders

- **Sharpening** (`mobile/sharpness_mobile.gdshader`). The original works out 36 Gaussian sums and reads
  25 pixels for every pixel on screen. Those sums repeat for every art pixel, so they are now
  calculated once, and only the 9 reads that matter are left.
- **Upscaling** (`mobile/upscale.gdshader`). Scales the half-size sharpened picture to the screen.
- **Datamosh** (`mosh_error.glsl`, `mosh_unpack.glsl`). To heal after a teleport, the effect measures how
  wrong each 8x8 block is. It did that again for all pixels of the block. Now it happens once per block:
  from 20 ms to 1.5 ms in a test on a computer.
- **Drop shadow** (`drop_shadow_decal.gdshader`). Works out which way the ground faces from the depth
  picture. Asking the engine for normals made it draw them for the whole view, every frame, for this one
  shadow. It can also use a picture of the ground taken from a slightly different place, see below.
- **Skyscrapers** (`skyscraper_matcap.tres`). Colours are clamped, because some phone drivers returned
  invalid numbers that showed up as black dots.
- **A leftover** normal texture input in `game.tscn` was removed. Nothing used it, but it asked
  for those same normals.
- **Data Lens**. Only the part of the secret world behind the window is drawn, not all of it.
- `skip_draw` and `ui_crop` avoid painting layers that are empty or completely covered.

## Performance

**Graphics**

- `fog_culler.gd`: the whole level is one scene, kilometres across, and everything in view was drawn
  even where the fog paints over it. Solid objects behind the fog are skipped. So are surfaces whose
  material throws every pixel away.
- The depth and smear cameras are gone. Each drew the whole level again, and nothing used the result.
- The drop shadow draws the ground below you a second time. That picture now covers a bit more ground and
  is reused for up to five frames, except on moving floors.
- The interface, dialogue, cursor and loading layers are only drawn while there is something on them. The
  level isn't drawn behind full-screen videos.
- No depth prepass and no occlusion buffer. Neither saved anything in these levels.
- Android frame pacing is off, since it snapped to 45, 30 or 23 fps on 90 Hz screens. A fourth screen
  buffer lets the processor and graphics chip work at the same time.

**Processor**

- `zone_sleeper.gd`: hundreds of trigger zones were tested on every physics step. Those far from you
  sleep until you get close.
- `animation_sleeper.gd`: idle animations nobody can see stand still, and jump to the right spot before
  you can see them.
- Magnets and other bodies that never rested now can when they are far away.
- `ready_shapes.gd`, `prepared_shapes.gd`, `bake_shapes.gd`: the level is made of shapes cut out of each
  other (CSG), which the game works out while loading. The build does that ahead of time, collisions
  included. The freeze after loading went from 5.8 to 0.3 seconds on a PC.
- Datamosh frames are read back without waiting and encoded on another thread.
- At most 3 physics steps per frame instead of 8, so a slow frame can't make the next one slower.
- `phone_power.gd`: tells Android how long frames take, so it can raise the clock speed in time.

*Show Performance* in the settings shows frame rate, timings, memory and heat.

## Touch

- Stick on the left, look by dragging on the right, pinch to zoom. The buttons for jump, marble,
  interact, camera, pause and windows are drawn in the style of the game's own windows.
- Size, opacity, look speed and vibration can be set. A gamepad or keyboard still works.
- Windows open bigger, have thicker edges and title bars, and stay out from under the buttons. Sliders,
  checkboxes and lists are large enough for a finger.
- Dragging Anon forgives a near miss, since a finger is wider than a cursor.
- Zip's explanations and the button hints talk about touch controls when you use them.
- *Developer Tools* in the settings adds buttons for the debug menu, the terminal and noclip.
- Progress is saved when you leave the app, because Android may close it without warning.

## Under the hood

- `theora_mosh.dll` only runs on Windows. `theora_mosh/` is a rewrite with the same behaviour, on top of
  libtheora.
- Characters and a few props use the game's already imported models. The recovered project points to
  Blender files that would need Blender to import.
- Editor plugins are switched off. A small one remains that imports dialogue and checks that every script
  and scene loads.
