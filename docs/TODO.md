# Remaining work

This file lists only unfinished work, most important first. Finished work is in
[completed-work.md](completed-work.md), and the known problems behind these
tasks are in [recomp-issues.md](recomp-issues.md).

The current focus is **better graphics** and **ease of use**: better use of
FSR 1, the rest of the settings menu, and staying close to the upstream
framework.

## 1. In-game settings menu

[The menu](settings.md) works with both renderers. Left to do:

- [ ] Try it with real controllers: Start with Select, the touchpad button, and
  buttons still held as it closes. So far only a simulated one has been used.
- [ ] Let the player change keyboard keys and controller buttons in it. The
  framework can bind both while the game runs (`core/rebind.odin`, and
  `bind_buttons` in `core/input.odin`). The port has to save them, and to add
  the "press a button" step, which exists only for the keyboard.
- [ ] Add the sound delay to it. `audio_apply` can change that at once.
- [ ] Find a way to switch 16:9 and the text language without a restart. The
  game reads its 16:9 flag while it starts, and its text as it loads each table.
- [ ] Fix the resolution it shows when the `settings.tsv` that comes with the
  game is missing and none was saved: the menu says 1x, but the game draws at
  the framework's own default, 3x.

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
- [ ] Check FSR in fullscreen, on an ultrawide screen and on a 4K one. Windows of
  several sizes work on NVIDIA and AMD, and 16:9 has been compared off screen.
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
- [ ] **Play the game with FSR 3.** The settings offer it as
  [an experiment](engine.md#fsr-3), and a script has flown the start of every story
  phase with it. Play whole missions by hand, with boss fights and the menu over the 3D
  view, before it loses that label. [Its cost](engine.md#what-fsr-3-costs) makes it a
  choice for faster cards, not the default. Leave DLSS and frame generation until then.

## 3. Other usability work

- [ ] Settle [issue #2](https://github.com/Tzeentchnet/SDF_Macross/issues/2),
  sticks that do nothing in the tutorial. The game itself locks them until the
  lesson that teaches them, and the reporter has been asked whether they work
  from there on. Check the second tutorial mission too.
- [ ] Test real controllers: mapping, sticks, triggers and vibration. One player
  reports that a wired Xbox controller works in the main game.
- [ ] Test memory cards: create, load, save, and every error message.
- [ ] Consider keeping the sound's pitch when the game runs slowly. It now plays
  slower and lower.

## 4. Upstream framework

The port uses the newest commit of `ps-recomp`'s `main` branch, checked on
2026-12-31.

- [ ] Follow up on the seven pull requests filed on 2026-12-30. None had an
  answer on 2026-12-31. When one is in `main`, move the pin and drop our patch,
  or its part of `0006`.

  | Pull request | Our patch |
  |---|---|
  | [#15](https://github.com/plaught-armor/ps-recomp/pull/15) list function entries discovery misses | `0002-r5900-listed-entries.patch` |
  | [#16](https://github.com/plaught-armor/ps-recomp/pull/16) a widescreen TV setting | `0003-widescreen-aspect.patch` |
  | [#17](https://github.com/plaught-armor/ps-recomp/pull/17) let a port choose the window's size | `0005-window-size-hook.patch` |
  | [#18](https://github.com/plaught-armor/ps-recomp/pull/18) a sharpness setting, and output scaling changed while running | `0006-overlay-hold-and-live-output.patch` |
  | [#19](https://github.com/plaught-armor/ps-recomp/pull/19) draw a picture over the game's | `0006-overlay-hold-and-live-output.patch` |
  | [#20](https://github.com/plaught-armor/ps-recomp/pull/20) hold the game between two frames | `0006-overlay-hold-and-live-output.patch` |
  | [#21](https://github.com/plaught-armor/ps-recomp/pull/21) change the internal resolution while running | `0006-overlay-hold-and-live-output.patch` |

  Each merges cleanly on its own, but some need a rebase once another lands:
  #18 conflicts with #16, #19, #20 and #21, and #19 also with #16 and #20.
- [ ] Move the pin when upstream's `claude/one-version` branch reaches `main`. A
  trial build on it worked, but that was before patch `0006`; see
  [Upstream](recomp-issues.md#upstream-framework). All our open pull requests
  but #17 and #21 conflict with that branch.
- [ ] Make the movie patch (`0001`) general enough to offer. It is tied to the
  one texture address that this game's movies use.
- [ ] Offer the faster FSR 1 and its test (`0011`) once #18, which changes the
  same code, is in `main`.
- [ ] Offer the timing patch (`0004`) once `claude/one-version`, which changes
  the same code, is in `main`.
- [ ] Find out why two framework tests fail on the test PC, with and without our
  patches: `host_frames`, and nine checks of `ps2_iop`.

## 5. Compatibility

- [ ] Play every route and mission to its end, and note crashes, wrong pictures
  and timing faults.
- [ ] Compare compiled with interpreted VU1 programs on every mission and
  effect, and confirm that play records no new ones.
- [ ] Compile the game's I/O modules (IOP). The framework can record and compile
  that code, and the port already loads the result, but setup and
  `SDF_Macross.exe` never make it.
- [ ] Check sound mixing, streamed music and voices, and every movie. Only the
  opening movie, one of four movie files, has been measured.
- [ ] Add runs of an hour or more to the 600-frame start-up test.

## 6. Translation

More translation work is on hold for now.

- [ ] Have fluent speakers review all nine languages. In most of them, the orders
  during missions, objectives and menu notes need it most.
- [ ] Ask a native Chinese speaker about these points, and leave the Chinese text as
  it is until then:
  - [ ] The Unified Forces are 联合军 in `t02.0000` and `t02.0039`, but 统合军 in
    every other line.
  - [ ] The Grand Cannon is 格兰德加农 in `t04.0130`, but 巨炮 in `t01.0767`,
    `t01.0775`, `t01.0797` and `t01.0848`.
  - [ ] The orders (`t03`) have two words for the engine, 发动机 (`t03.0084`,
    `t03.0085`) and 引擎 (`t03.0086`, `t03.0122`), and two for the aircraft,
    机体 (`t03.0092` to `t03.0095`) and 飞机 (`t03.0087`, `t03.0090`, `t03.0091`,
    `t03.0307`).
  - [ ] Up to about 120 radio lines (`t01`) break a row in the middle of a word,
    such as 升/空 in `t01.0054` and 部/队 in `t01.0901`.
- [ ] Translate the menu pictures that are still Japanese in every language. All
  are in `MENU_AUTH.CMP`, which setup already redraws, so most need only a region
  in `ui-layout.json` and a text in `ui.tsv`
  ([how](localization-tools.md#pictures-of-the-included-languages)). The numbers
  are the region's `path`:
  - [ ] Unit descriptions: for choosing a fighter in Free Battle `[2, 10]` to
    `[2, 12]`, and for the card collection `[2, 33]`. The first set lacks one of
    the 16 fighters, which is probably in `[2, 13]`.
  - [ ] Free-battle note: the line under Coloring in Player Data, which says that
    it applies only to Free Battle, `[2, 33]`.
  - [ ] Records: the stage names, `[2, 31]`. Most are already in `ui.tsv`.
  - [ ] Options: the button labels of the nine controller pictures, `[2, 25]` to
    `[2, 29]`, and the notes under Control Type and in Sound Config, probably
    `[2, 24]`.
- [ ] Make `loc_art.py` read the small textures it refuses, for `[2, 13]` and
  `[2, 24]` above. See the TIM2 decoder in section 7.
- [ ] Decide what to do with logos that have Japanese text, such as the title's in
  `TTL.CMP`.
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
- [ ] Finish the TIM2 decoder. [`loc_art.py`](../tools/loc_art.py) already
  undoes the GS swizzle, palette order and PS2 alpha of 4-bit and 8-bit
  textures, and the VF-1J's 512x512 texture comes out right. It refuses sizes
  that do not fill whole memory pages, such as the VF-1J's 64x64 one. Look for
  direct-color textures and mipmaps, and update
  [the format notes](file-formats.md#tim2-textures), which still call the
  swizzle unsolved.
- [ ] Confirm the game-to-Blender coordinate-system, handedness, unit scale,
  matrix order, and UV origin.
- [ ] Decode `.bon` skeleton records and `.mot` animation channels, compression,
  interpolation, frame rate, and transform conventions.
- [ ] Decode the `CLS COLLISION LIBLARY VER 1.00` header, shape records, and
  hierarchy.
- [ ] Implement a Blender add-on only after the parser can round-trip metadata
  and export a known model with correct hierarchy and textures.
- [ ] Add golden metadata tests for the model, motion and collision parsers, with
  synthetic fixtures as the MRG and TIM2 tests have. Never commit extracted game
  assets as test fixtures.
