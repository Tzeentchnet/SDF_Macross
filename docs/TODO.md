# Remaining work

This file lists only unfinished work, most important first. Finished work is in
[completed-work.md](completed-work.md), and the known problems behind these
tasks are in [recomp-issues.md](recomp-issues.md).

The current focus is **better graphics** and **ease of use**: better use of
FSR 1, the rest of the settings menu, and staying close to the upstream
framework.

## 1. In-game settings menu

[The menu](settings.md) works with both renderers. Left to
do:

- [ ] Try it with real controllers: Start with Select, the touchpad button, and
  buttons still held as it closes. So far only a simulated one has been used.
- [ ] Add the sound delay and the keyboard keys to it. Both can change at once.
- [ ] Find a way to switch 16:9 and the text language without a restart. The
  game reads its 16:9 flag while it starts, and its text as it loads each table.

## 2. Graphics and FSR

The measurements are in
[Picture quality](recomp-issues.md#picture-quality-and-fsr-1).

- [ ] **Choose the internal resolution automatically.** The shipped default, 1x
  with FSR 1, asks FSR for far more enlargement than AMD recommends. Pick a
  resolution from the window's size that keeps FSR within 2x a side, and stay
  at 1x on graphics chips that cannot hold full speed above it. Update the
  render presets to match.
- [ ] **Average the pixels when the window is smaller than the picture.** The
  linear filter skips pixels, so on a 1080p screen 8x gains little over 4x.
  Offer this upstream.
- [ ] Try smoothing edges before FSR at 1x and 2x. The renderer has no
  antialiasing, and FSR sharpens the jagged edges it is given.
- [ ] Check FSR in a real window on NVIDIA and AMD: fullscreen, resizing, 16:9
  and an ultrawide screen. So far only the shader itself has been compared on
  both.
- [ ] Add an automatic test of the FSR pass. Screenshots are taken before it,
  so no test covers what it draws.
- [ ] **Fix the 16:9 menus and HUD.** They are stretched by a third. Draw the 2D
  layer at 3/4 width, and fix the title screen, whose backdrop leaves a black
  strip 80 pixels wide at the left. See [Widescreen](engine.md#widescreen).
- [ ] Check 16:9 beyond the first mission: movies, later missions, Battroid and
  GERWALK views, and every menu.
- [ ] Let the player choose the graphics card. The framework takes the first one
  that Vulkan lists, which on a laptop could be the slower one.
- [ ] Test on Intel graphics, and on more than one driver version.
- [ ] Look for slow scenes in the remaining missions, and repeat the
  second-mission transformation route.
- [ ] Leave FSR 2 and 3, DLSS and frame generation until the renderer can supply
  motion vectors, depth and a separate 2D layer. See
  [the limits](engine.md#fsr-1-and-temporal-upscaling-limits).

## 3. Other usability work

- [ ] Let the player change keyboard keys and controller buttons. The framework
  already has the parts for keyboard keys (`core/rebind.odin`).
- [ ] Test controllers: mapping, sticks, triggers and vibration on real pads.
- [ ] Test memory cards: create, load, save, and every error message.
- [ ] Consider keeping the sound's pitch when the game runs slowly. It now plays
  slower and lower.

## 4. Upstream framework

The port uses the newest commit of `ps-recomp`'s `main` branch, checked on
2026-12-30.

- [ ] Follow up on the seven pull requests filed on 2026-12-30. When one is in
  `main`, move the pin and drop our patch, or its part of `0006`. The last four
  touch some of the same lines, so rebase those still open whenever one lands.

  | Pull request | Our patch |
  |---|---|
  | [#15](https://github.com/plaught-armor/ps-recomp/pull/15) list function entries discovery misses | `0002-r5900-listed-entries.patch` |
  | [#16](https://github.com/plaught-armor/ps-recomp/pull/16) a widescreen TV setting | `0003-widescreen-aspect.patch` |
  | [#17](https://github.com/plaught-armor/ps-recomp/pull/17) let a port choose the window's size | `0005-window-size-hook.patch` |
  | [#18](https://github.com/plaught-armor/ps-recomp/pull/18) a sharpness setting, and output scaling changed while running | `0006-overlay-hold-and-live-output.patch` |
  | [#19](https://github.com/plaught-armor/ps-recomp/pull/19) draw a picture over the game's | `0006-overlay-hold-and-live-output.patch` |
  | [#20](https://github.com/plaught-armor/ps-recomp/pull/20) hold the game between two frames | `0006-overlay-hold-and-live-output.patch` |
  | [#21](https://github.com/plaught-armor/ps-recomp/pull/21) change the internal resolution while running | `0006-overlay-hold-and-live-output.patch` |

- [ ] Move the pin when upstream's `claude/one-version` branch reaches `main`. A
  trial build on it already works; see
  [Upstream](recomp-issues.md#upstream-framework).
- [ ] Make the movie patch (`0001`) general enough to offer. It is tied to the
  one texture address that this game's movies use.
- [ ] Offer the timing patch (`0004`) once that branch is in `main`, which
  changes the same code.

## 5. Compatibility

- [ ] Play every route and mission to its end, and note crashes, wrong pictures
  and timing faults.
- [ ] Compare compiled with interpreted VU1 programs on every mission and
  effect, and confirm that play records no new ones.
- [ ] Compile the game's I/O modules (IOP). The framework can record and compile
  that code, and the port already loads the result, but setup and
  `SDF_Macross.exe` never make it.
- [ ] Check sound mixing, streamed music and voices, and every movie. Only the
  opening movie has been measured.
- [ ] Add runs of an hour or more to the 600-frame start-up test.

## 6. Translation

More translation work is on hold for now.

- [ ] Have fluent speakers review all nine languages. The Chinese story and
  briefings need it most.
- [ ] Review the nine entries that were left untranslated on purpose, and keep
  save names compatible.
- [ ] Add tools for the remaining art with Japanese text: unit descriptions,
  free-battle notes, records and logos.
- [ ] Find out what subtitle attributes `2` and `3` do.

## 7. Blender importer and asset formats

- [ ] Decode every field in the 176-byte `GFX2OBJ` node record and establish
  parent/child, mesh, material, visibility, and transform semantics.
- [ ] Implement a VIF command-stream decoder, including `STCYCL`, masks,
  signed/unsigned UNPACK modes, row/column registers, alignment, and VU-memory
  addressing.
- [ ] Determine the VU-side vertex program semantics and map unpacked streams
  to positions, normals, UVs, colors, weights, bones, and triangle strips.
- [ ] Confirm strip restart/degenerate conventions and winding order across
  multiple models.
- [ ] Decode TIM2 pixel and CLUT storage for every observed image type,
  including palette permutation, GS swizzle, mipmaps, and PS2 alpha expansion.
- [ ] Confirm the game-to-Blender coordinate-system, handedness, unit scale,
  matrix order, and UV origin.
- [ ] Decode `.bon` skeleton records and `.mot` animation channels, compression,
  interpolation, frame rate, and transform conventions.
- [ ] Decode the `CLS COLLISION LIBLARY VER 1.00` header, shape records, and
  hierarchy.
- [ ] Implement a Blender add-on only after the parser can round-trip metadata
  and export a known model with correct hierarchy and textures.
- [ ] Add golden metadata tests using synthetic fixtures; never commit extracted
  game assets as test fixtures.
