# Remaining work

Completed milestones are recorded in
[completed-work.md](completed-work.md). This file intentionally
contains only unfinished work.

## Runtime compatibility

- [ ] Play through every route and mission while recording deterministic
  checkpoints, crashes, rendering errors, and timing-sensitive behavior.
- [ ] Identify and implement or correctly route SIF server `0x80000100`,
  function `20`.
- [ ] Verify the statically extracted VU1 programs (`tools/vu1_static.py`)
  with compiled-versus-interpreted comparison on every route, mission, and
  effect, and confirm that miss capture adds nothing there. The scripted
  first- and second-mission routes' captured programs are all included.
- [ ] Reduce interpreted IOP execution by identifying hot modules and selecting
  a safe recompilation or HLE strategy for each.
- [ ] Validate controller mapping, analog input, vibration, memory-card
  creation/load/save, audio mixing, ADX streaming, and SFD playback beyond
  the now full-speed tested opening movie.
- [ ] Test Vulkan behavior on AMD and Intel hardware and on more than one
  driver version.
- [ ] Profile remaining missions and effects for Vulkan GS hazards. The
  scripted first-mission route sustains 59.94 Hz after correcting false
  texture-page overlap. Revalidate the second-mission transformation route
  now that direct upload batching is restricted to the Sofdec scratch texture;
  frame generation is not a substitute for real full-speed frames.
- [ ] Validate FSR 1 across AMD and Intel hardware, fullscreen, window
  resizing, ultrawide letterboxing, and representative 1x/2x scenes.
- [ ] Check the 16:9 mode (`ASPECT=16:9`) beyond the scripted first-mission
  route: movies, later missions, Battroid/GERWALK views, and every menu.
  Consider patching the 2D layer (menus, HUD panels, portraits) to draw at
  3/4 width, and the title screen's backdrop, which the game moves right by
  80 pixels in 16:9 and leaves a black strip at the left edge. See
  [Widescreen](engine.md#widescreen).
- [ ] Evaluate pitch-preserving time stretch if lower-pitched adaptive audio
  during unavoidable slow rendering is not acceptable.
- [ ] Revisit temporal upscaling or frame interpolation only after the
  renderer can provide stable motion vectors, conventional depth, temporal
  jitter/history, reactive masks, UI separation, and correct latency/pacing;
  review DLSS/Streamline redistribution compatibility before using it.
- [ ] Add long-running soak tests beyond the current 600-frame boot check.

## Recompiler and build

- [ ] Package the project-created multilingual translation CSV and runtime
  translation functions while excluding the ISO, extracted files, generated
  code derived from the executable, raw publisher export, Japanese source
  column, optional third-party imports, and publisher-derived rendered assets.
- [ ] Recheck upstream maintenance before each dependency update and record the
  new commit/date/license evidence before changing the lock file.

## Blender importer and asset formats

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

## Translation

- [ ] Have a fluent Japanese-speaking translator review the machine-produced
  story translation.
- [ ] Audit the nine intentionally untranslated entries and preserve save-name
  compatibility where required.
- [ ] Translate texture-based title cards, logos, and menu art through a
  separate, legally clean art pipeline.
- [ ] Thicken the font packs' letters to match the game's own, which have
  heavier strokes: accented letters look thin beside them. A heavier Noto
  Sans instance (`--variation Medium` or `SemiBold`) is the first thing to
  try; compare it in the game before rebuilding every pack.
- [ ] Test all subtitle attributes and determine the behavior of record
  attributes `2` and `3`.
