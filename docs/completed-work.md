# Completed work

This file is the archive for finished tasks. Active work belongs in
[`TODO.md`](TODO.md).

## 2027-01-01 - Menu pictures and title cards from setup

- [x] Setup now makes the translated
  [menu pictures and title cards](localization-tools.md#pictures-of-the-included-languages)
  of all nine languages from the player's disc: main menu, stage selection, memory-card
  screen, yes/no prompts and the 21 stage title cards. Releases carry only the drawn
  words. It needs Python alone, takes about 20 seconds, and a failure does not stop setup.
- [x] Made the [runtime overlay](file-formats.md#cvm--cvmh-containers) give the sectors of
  moved files to other replacements, the largest first. Without it, French title cards
  found no room next to the new menu pictures.
- [x] Rewrote the 18 stage summaries from the Japanese in seven languages, with AI help.
  The machine drafts were unusable. No native speaker has reviewed them.
- [x] Wrote a [CRICMP](file-formats.md#cricmp) packer in Python. It packs all 374 files of
  the disc so that the external program reads back the same contents, none of them larger
  than before.
- [x] Corrected the boxes of the memory-card labels in `ui-layout.json`. They crossed the
  borders between the texture's pieces, which tore longer words apart ("R anhura"), cut
  off letters and left marks beside the cross button.
- [x] Looked at the memory-card screen, the main menu and a stage selection in the running
  game in all nine languages, and at a title card in five.

## 2027-01-01 - FSR 3 in the settings

- [x] Offered [FSR 3](settings.md#output-upscaler) as an experimental output upscaler in
  the options window, the menu in the game and RecompLauncher. FSR 1 stays the default.
- [x] Made the menu say when FSR 3 waits for the next start, which it does in a game that
  was not started with it. The running game keeps its upscaler until then.
- [x] Renamed "FSR 1 sharpness" to "FSR sharpness", as it sharpens FSR 3's picture too.

## 2027-01-01 - FSR 3 in the later missions

- [x] Flew the start of all 35 story phases and the 9 special missions with
  [FSR 3](engine.md#fsr-3), 22 on each graphics card, with a script in a test build. No
  crash, and no error from Vulkan's validation layer.
- [x] Fixed the four faults this showed, as framework patch `0015`: smeared ground near
  the camera, dark dots at the border of what has just come into view, aircraft taken
  for a camera cut, and lasers and tracer rounds that were too dark.
- [x] Compared 15 missions with an 8x picture: 34.4 dB on average, where FSR 1 reaches
  32.3 dB and plain bicubic enlargement 33.2 dB. FSR 3 was the closest in each of them.
- [x] Measured [the frame rate](engine.md#what-fsr-3-costs) in the heaviest ones. At
  1280x960 the integrated Radeon drops to about 55 FPS in two missions of the film
  story, where FSR 1 holds full speed.
- [x] Widened the framework tests `gs_motion` and `gs_fsr3` to cover the four faults.
  They passed on both cards, and failed as they should with each fix taken out.
- [x] Made sure that nothing changes without it: 130 pictures from two missions, drawn
  with FSR 1 and linear scaling, were byte for byte those of the build before.

## 2027-01-01 - FSR 3, as an experiment

- [x] Built [AMD's FSR 3.1.4](engine.md#fsr-3) into the Vulkan renderer from AMD's
  published shaders, as framework patch `0014`. It is off by default. A run
  started with `MACROSS_UPSCALER=fsr3` uses it in flight, and FSR 1 in menus and
  films. The menu in the game can then switch between the two.
- [x] Checked it in the first mission on NVIDIA and AMD against an 8x picture: 37.0 dB,
  where FSR 1 reaches 34.9 dB. AMD's own library gives the same result.
- [x] Measured [the cost](engine.md#what-fsr-3-costs). The integrated Radeon holds full
  speed at 1280x960 and misses it just barely at 1440x1080. The GeForce needs 0.3
  to 0.8 ms.
- [x] Fixed what only the real game showed: every other picture went through FSR 1,
  because the game sends palettes to the end of memory and the renderer took one for a
  write to the picture.
- [x] Added the framework test `gs_fsr3`. It passed at 1x, 2x and 4x on both cards, and
  it failed as it should on 20 of 21 faults put in on purpose. The one it missed, a
  wrong place for the frame before, hardly changes the picture.
- [x] Made sure that nothing changes without it: the game's memory was the same as with
  the build before in each of 6,610 frames, and so were the 13 pictures compared.

## 2027-01-01 - See-through mask for FSR 3

- [x] Made the Vulkan renderer able to tell
  [how much of each pixel is smoke, glow and the like](engine.md#motion-vectors-and-the-hud-layer),
  as framework patch `0013`. This was the last thing FSR 2 and 3 need from the game.
  Off by default; no upscaler uses it yet.
- [x] Checked it in the first mission on NVIDIA and AMD, and with AMD's own FSR 3
  library: with the mask, smoke trails lost their speckles and broken edges, and the
  picture came closer to an 8x one.
- [x] Measured the cost: 0.5 ms of GPU time a frame at 1x on the Radeon in flight,
  3.0 ms at 2x, too little to measure on the GeForce, and nothing when off.
- [x] Widened the framework test `gs_motion` to cover it. It passed at 1x to 3x on
  both cards, and it failed as it should on each of 28 faults put in on purpose,
  one of them on the Radeon alone.

## 2027-01-01 - Sub-pixel shift for FSR 3

- [x] Made the Vulkan renderer able to
  [shift each frame's 3D by part of a pixel](engine.md#motion-vectors-and-the-hud-layer),
  as framework patch `0012`, while the HUD, movies and menus stay still. FSR 2
  and 3 need this to gain detail. Off by default; no upscaler uses it yet.
- [x] Checked it in the first mission on NVIDIA and AMD, and with AMD's own FSR 3
  library: with the shift the picture came closer to an 8x one than without it.
- [x] Widened the framework test `gs_motion` to cover it. It passed at 1x to 3x on
  both cards, and it failed as it should on each of 14 faults put in on purpose.

## 2027-01-01 - Faster FSR 1, and what FSR 3 would cost

- [x] Made [FSR 1](engine.md#fsr-1) more than twice as fast at 1x, as framework
  patch `0011`. On the integrated Radeon it went from 4.3 to 1.8 ms at 1440x1080 and
  from 17.8 to 7.0 ms at 2880x2160, where the whole frame now fits in the time it
  has.
- [x] Added the framework test `gs_fsr`, the first that covers what FSR draws. It
  passed on NVIDIA and AMD, and it failed as it should on each of 24 faults put in
  on purpose.
- [x] Made the cards agree where the window is a whole multiple of the picture.
  Each picked its own neighbouring pixel there before.
- [x] Ran FSR 1 in real windows of four sizes on NVIDIA and AMD, and one too small
  for it, with Vulkan's validation layer, which reported nothing.
- [x] Measured [AMD's FSR 3 and FSR 2 libraries](engine.md#what-fsr-3-costs)
  on the game's frames. The integrated Radeon holds full speed with FSR 3 only up
  to about 1280x960.

## 2026-12-31 - Motion vectors and the HUD layer

- [x] Added [motion vectors, depth and a separate HUD](engine.md#motion-vectors-and-the-hud-layer)
  to the Vulkan renderer, as framework patch `0010`. They are the inputs FSR 2
  and 3 need. Off by default; no upscaler uses them yet.
- [x] Added pictures of them for checking by eye, with `MACROSS_MOTION=1` and F7.
- [x] Measured the cost: 1.1 ms of GPU time a frame at 1x on the Radeon in
  flight, 5.4 ms at 2x, and nothing when off.
- [x] Added the framework test `gs_motion`. It passed at 1x to 3x on NVIDIA and
  AMD, and it failed as it should on each of five faults put in on purpose.

## 2026-12-30 - In-game settings menu

- [x] Added [a menu over the running game](settings.md),
  opened with Escape, Start and Select together, or a PlayStation controller's
  touchpad button. It holds the game and its sound between two frames, and time
  spent in it does not count as time played.
- [x] Made the options window and the menu share one list of options and one
  page, so they cannot drift apart. Both save as before, for RecompLauncher too.
- [x] Added a sharpness setting for FSR 1. The default, 90%, is what was fixed
  before.
- [x] Let the upscaler, sharpness, fullscreen, subtitles and internal resolution
  change in a running game. The menu marks what waits for the next start.
- [x] Added what this needs to the framework, as patch `0006`: a picture drawn
  over the game's in both renderers, holding the game, and new output settings
  while it runs.
- [x] Offered that patch upstream as four separate pull requests:
  [#18](https://github.com/plaught-armor/ps-recomp/pull/18) (sharpness and
  output scaling), [#19](https://github.com/plaught-armor/ps-recomp/pull/19)
  (the picture drawn over the game's),
  [#20](https://github.com/plaught-armor/ps-recomp/pull/20) (holding the game)
  and [#21](https://github.com/plaught-armor/ps-recomp/pull/21) (internal
  resolution).
- [x] Compared runs that change resolution on the way (1x to 2x, 8x, 3x and
  back) with runs started at each one. Every picture matched except the first
  after a change.
- [x] Fixed a fault that the new framework test found in the resolution change:
  a texture decoded before it could be written over its neighbour's, or past the
  end of its buffer.
- [x] Passed the framework's Vulkan comparison at 1x to 3x, now with a change of
  resolution, on NVIDIA and AMD, and the new test of the drawn-over picture.
- [x] Added tests of the menu that need no window. See
  [Port tests](testing.md#port-tests).

## 2026-12-30 - Upstream check, pull requests and FSR measurements

- [x] Confirmed that the pinned `ps-recomp` commit is still the newest on
  `main`.
- [x] Built the port on upstream's unmerged `claude/one-version` branch
  (`e4b99df`) as a trial. It generates the same 8,672 functions, and 15 pictures
  from the logos to the first mission match the current build's exactly at the
  same speed. The pin stays on `main`.
- [x] Offered three of the five local patches upstream, with tests or
  documentation:
  [#15](https://github.com/plaught-armor/ps-recomp/pull/15) (listed function
  entries), [#16](https://github.com/plaught-armor/ps-recomp/pull/16) (16:9) and
  [#17](https://github.com/plaught-armor/ps-recomp/pull/17) (window size).
- [x] Ran the scripted route on integrated AMD graphics: full speed at 1x, and
  nearly the same pictures as on NVIDIA.
- [x] Compared FSR 1 with linear scaling at 1x to 8x on both cards. See
  [Picture quality](recomp-issues.md#picture-quality-and-fsr-1).
- [x] Closed the open question about SIF server `0x80000100`, function `20`. It
  is the controller library's `SetWarningLevel`, which the framework has
  handled since our pull request #3, and it no longer appears in the log.
- [x] Confirmed that `0x002f3118` and `0x00321620` no longer run interpreted.
- [x] Rewrote [recomp-issues.md](recomp-issues.md) and [TODO.md](TODO.md) around
  graphics, FSR and an in-game settings menu, and dropped tasks that were done:
  the multilingual text ships with every release, and title cards, the main
  menu, stage select, memory card screens and prompts have translation tools.

## 2026-12-26 - Upstream framework refresh

- [x] Advanced `ps-recomp` by 437 upstream commits to
  `25954f99e2bf269eb93d27f41fa52509b5836e35`, and Odin to `dev-2026-12`, which
  the framework now requires. The bundled SDL goes from 2.0.16 to 2.32.10.
- [x] Reworked the Sofdec tile batching patch to use the framework's
  decoded-texture cache. It no longer changes or carries compiled shaders.
- [x] Rebased the entry-point, 16:9, timing, and window-size patches. The 16:9
  patch now also covers the software renderer's letterboxing, and the timing
  patch separates waiting for the graphics thread from waiting for the
  graphics card.
- [x] Moved the port to the framework's new register accessor.
- [x] Compared generated output: 8,672 functions in 15 packages, from 8,683.
  The 11 were jump-table cases that the earlier recompiler split from their
  functions and are now part of them. The 375 VU1 programs and 26,868
  instruction pairs are unchanged.
- [x] Passed the exact-original-disc 600-frame smoke test with 598 frames
  shown, no fallback, and an empty fatal field, and repeated 600 frames with
  English text, project-authored system English, and subtitles.
- [x] Compared both framework versions through the opening movie, the first
  mission, and an existing save. Loading before the movie takes ten frames
  longer; movie frames are otherwise pixel-identical at 1x and 3x. The memory
  card list no longer prints a save's name and play time on top of each other.
- [x] Measured work per frame on an RTX 5070: 3.6 ms in the movie (from
  4.5 ms) and 6.0 ms in the first mission (from 6.4 ms).
- [x] Passed the framework's Vulkan GS comparison at scales 1x through 3x on
  NVIDIA and AMD. Its `ps2_iop` test fails nine checks on Windows, with and
  without the local patches.

## 2026-11-21 - Upstream framework refresh

- [x] Rechecked all pinned upstreams. CRICMP and the external translation
  tooling remain at their latest commits; Odin `dev-2026-11a` is newer, but
  the updated framework and port still build with the reproducibly pinned
  `dev-2026-10` toolchain.
- [x] Advanced `ps-recomp` by 193 upstream commits to
  `20ed32d9056920652361020697f2be5481c8c3d5`.
- [x] Removed nine superseded local framework patches after upstream adopted
  their controller, disc hook, presentation, audio, software GS, and texture
  tracking changes.
- [x] Rebased the remaining Sofdec tile batching optimization onto the updated
  Vulkan renderer and both fragment-shader paths.
- [x] Built the port against the clean new upstream and the rebased patch, and
  passed the upstream Vulkan GS comparison at scales 1x through 3x on NVIDIA.
- [x] Passed the exact-original-disc 600-frame smoke on NVIDIA Vulkan with the
  new build hash, 599 frames shown, no fallback, and an empty fatal field.
- [x] Repeated the 600-frame check with the multilingual English table,
  project-authored system English, subtitles, and 25 file overlays active;
  3,107 strings loaded and the same frame, fallback, and fatal assertions
  passed.

## 2026-11-16 - Disc identification and safety

- [x] Identified the supported game as Japanese `SLPM-65405`.
- [x] Recorded the exact image size and SHA-256 in
  [`game.lock.json`](../game.lock.json).
- [x] Recorded the main executable size, SHA-1, and SHA-256.
- [x] Confirmed the outer image is ISO 9660 with 11 root files.
- [x] Mounted the source read-only during exploratory checks.
- [x] Added ignore rules for images, extracted assets, generated code,
  binaries, runtime data, dependencies, and toolchains.
- [x] Confirmed `ETC.CVM` is an all-zero placeholder.

## 2026-11-16 - Framework and toolchain

- [x] Evaluated current PS2 recompilation options.
- [x] Selected `plaught-armor/ps-recomp` with R5900 and Vulkan 1.3 support.
- [x] Verified the selected commit was updated three days before selection,
  satisfying the one-month maintenance requirement.
- [x] Initially pinned framework commit
  `8ab7c5b081fa59f761783787216b067d48120374`.
- [x] Pinned Odin `dev-2026-10` and its Windows archive SHA-256.
- [x] Recorded GPL-3.0 licensing and added the repository license.
- [x] Built the pinned framework's recompiler on Windows.

## 2026-11-16 - Native port

- [x] Exported a game-specific PS2 port.
- [x] Added the generated Odin bootstrap entry point and local runtime
  configuration.
- [x] Added a native PowerShell bootstrap workflow in
  [`tools/setup.ps1`](../tools/setup.ps1).
- [x] Recompiled 8,684 game functions into 15 generated packages.
- [x] Generated approximately 31.57 MiB of native source.
- [x] Linked `port\macross-recomp.exe` successfully.
- [x] Added a Vulkan-first runner in [`tools/run.ps1`](../tools/run.ps1).
- [x] Forced the checked-in PS2 renderer setting to `SW=0`.

## 2026-11-16 - Vulkan verification

- [x] Ran the original game for a bounded 600-frame compatibility test.
- [x] Confirmed selection of an NVIDIA GeForce RTX 5070.
- [x] Confirmed the GPU renderer at scale 1.
- [x] Presented 599 frames before the requested frame-limit exit.
- [x] Confirmed `fallback: false`.
- [x] Confirmed no fatal runtime error during the bounded run.
- [x] Recorded the remaining SIF and dynamic IOP/VU issues rather than hiding
  them.

## 2026-11-16 - Translation integration

- [x] Located the existing Macross PS2 fan-translation tooling.
- [x] Verified its baseline, machine-translation, executable-string, and
  subtitle coverage.
- [x] Detected that the pinned translation revision declares no explicit
  license and kept it external.
- [x] Pinned translation revision
  `4339a4485149a52aa2b0633e093511d452885fb5`.
- [x] Added [`tools/translate.ps1`](../tools/translate.ps1).
- [x] Built a full English image with 1,811 optional radio captions.
- [x] Verified 2,818 writes and a 190,696-byte compressed script with 7,960
  bytes spare in the rebuilt allocation.
- [x] Added an explicit `--allow-patched` / `-AllowPatchedImage` gate after
  confirming the patch intentionally changes 52 ELF strings.
- [x] Recompiled the translated image.
- [x] Completed a second 600-frame Vulkan compatibility run without a fatal
  error.

## 2026-11-16 - Analysis tools

- [x] Implemented a bounds-checked ISO 9660 parser comparing the PVD volume
  size and logical block size, and directory-record extent, length, and
  volume sequence in both byte orders.
- [x] Implemented embedded CVM discovery and reading.
- [x] Implemented exact-disc, executable, container, and ELF inventory output.
- [x] Implemented safe local asset extraction with traversal protection.
- [x] Implemented ELF32 section and symbol parsing.
- [x] Implemented optional symbolic R5900/MIPS disassembly.
- [x] Implemented validated MRG offset-table parsing.
- [x] Implemented recursive MRG classification and local leaf extraction.
- [x] Built and pinned the LGPL-2.1 CRICMP utility for local analysis.
- [x] Decompressed all 310 compressed assets in `BIN.CVM`.
- [x] Inventoried all 691 files in active CVMs.

## 2026-11-16 - Engine and format findings

- [x] Identified Metrowerks MIPS compiler version `2.4.1.01`.
- [x] Identified GFX2 engine/version strings and model/motion signatures.
- [x] Counted 17,684 named ELF symbols.
- [x] Confirmed CVM's embedded ISO begins at `0x1800`.
- [x] Confirmed CRICMP 2.10 header fields and output-size metadata.
- [x] Confirmed the generic MRG offset-table layout and recursive nesting.
- [x] Mapped representative model, motion, texture, and collision archive
  hierarchies.
- [x] Confirmed GFX2OBJ's four top-level offsets.
- [x] Confirmed 32-byte model name records in the sampled `0200` file.
- [x] Confirmed a 106-entry, 176-byte node table by exact boundary arithmetic.
- [x] Confirmed PS2 VIF UNPACK commands in model packet data.
- [x] Confirmed TIM2 alignment mode 1 places the first picture at `0x80`.
- [x] Confirmed VF-1J TIM2 picture sizes, indexed image type, 256-color CLUT,
  dimensions, and archive padding.
- [x] Identified the motion/skeleton `0x3B71` framing and candidate count/frame
  fields.
- [x] Identified the collision signature, AUTH framing, ADX/AFS layout, and
  Sofdec program streams.
- [x] Documented confirmed facts separately from provisional semantics for the
  planned Blender importer.

## 2026-11-16 - Documentation

- [x] Added a user-facing build, run, translation, and analysis guide.
- [x] Documented framework selection and maintenance evidence.
- [x] Documented engine architecture and native runtime boundaries.
- [x] Documented detailed disc, archive, model, texture, motion, collision,
  text, audio, video, and ELF formats.
- [x] Documented recompilation risks and a first-release compatibility bar.
- [x] Documented translation quality, coverage, patching, and legal boundaries.
- [x] Added source attribution and research-confidence rules.
- [x] Moved completed checklist items out of active
  [`TODO.md`](TODO.md).

## 2026-11-16 - Local runtime localization

- [x] Kept the exported publisher
  `localization\_base\strings.csv` and locally imported
  `localization\en-fan\strings.csv` ignored and out of the tracked tree.
- [x] Added the project-authored 47-string `en-system` executable-message mod
  and the `en-fan` manifest, which includes it but requires a locally
  supplied fan table.
- [x] Created the multilingual translation CSV and runtime translation
  functions for release packaging while keeping the raw publisher export,
  Japanese source column, and optional third-party imports private.
- [x] Added launcher selection, CP932 text conversion, CSV import/checking,
  mod inclusion, and runtime string replacement without rewriting the image.
- [x] Preserved inherited settings through environment, player, repository,
  and global precedence; save only changed launcher options in the player
  settings while retaining unrelated rows.
- [x] Added transactional CVM file overlays, including validated in-place or
  zero-filled spare-sector allocation and read-time metadata updates. A failed
  installation does not leave a partial read hook.
- [x] Limited the runtime subtitle change to supported Japanese voiced
  records with attribute `0`; other values, including the still-unknown `2`
  and `3`, are preserved.
- [x] Added synthetic runtime tests for discovery, settings, shadow tables,
  subtitle attributes, and overlay success/failure paths. Full visual and
  in-game subtitle coverage remains open.

## 2026-11-16 - Build and validation hardening

- [x] At the initial pin, recorded an ordered framework patch series that
  included padman handling and the disc-read hook. Setup checks patch state
  and records generated-source provenance; incremental builds check that
  provenance. Legacy generated source without it remains usable only with a
  warning.
- [x] Hardened ELF disassembly with complete file-backed range checks,
  corrected R5900 decoding and jump targets, and per-word `.word` fallback;
  added synthetic ELF tests.
- [x] Added synthetic ISO/CVM and malformed-directory, MRG offset, ELF, and
  patched-image trust tests, including exact-disc hash behavior.
- [x] Added the opt-in [`tests\smoke.ps1`](../tests/smoke.ps1), which builds
  the pinned, patched framework for the exact original disc and strictly
  asserts Vulkan selection, compatibility JSON, frame progress, no fallback,
  and an empty fatal field. Separate synthetic PowerShell tests cover setup
  forwarding, the smoke contract, and patch application.
- [x] Documented the exact-disc smoke command and its limits in
  [`README.md`](../README.md); the earlier 600-frame observations above are
  not evidence of visual correctness or full-game compatibility.

## 2026-11-16 - Rendering, presentation, and slow-host audio

- [x] Reproduced the moving Vulkan model speckles at a deterministic mission
  frame and proved that repeated GPU captures differed while software captures
  were byte-identical.
- [x] Bound fragment-shader GS memory through a coherent descriptor-backed
  storage buffer, eliminating the nondeterministic pixels at both 1x and 4x.
- [x] Moved Vulkan scanout to device-local memory and made host readback lazy.
- [x] Added AMD FSR 1.0.2 EASU + RCAS spatial output scaling with its upstream
  license and a linear fallback for downscaling.
- [x] Added rolling host-speed measurement and adaptive audio resampling. The
  final benchmark matrix recorded zero audio queue dry events in every tested
  renderer mode.
- [x] Replaced overlapping speed windows after they were found to overreact to
  isolated late software-renderer fields and discard audible 800/801-sample
  batches. Disjoint windows and continuous paced queuing eliminated all
  active-music drops in the repeated 1,800-frame route while retaining
  slow-Vulkan adaptation.
- [x] Isolated the remaining main-menu crackle to the real CRI driver's SPU2
  block transfer. Captured ADMA halves now remain ordered across interrupt
  refills, stale callbacks cannot feed a replacement transfer, and the focused
  regression covers source-buffer overwrite, refill order, nonzero offsets,
  buffers larger than the queue, snapshot restoration, restart generation, and
  loop-underflow accounting. The deterministic capture reduced 106
  adjacent-sample jumps above 6,000 to zero.
- [x] Corrected the earlier benchmark route, which covered the opening
  vignette rather than the animated four-option MAIN MENU. On the exact menu,
  software improved from roughly 25 to 31 FPS with nine bit-tested pixel
  specializations and read-only early depth rejection, while Vulkan held
  59.9 FPS with 100% audio at both 1x FSR 1 and 4x linear scaling. Vulkan is
  now the default; software remains an explicit compatibility fallback.
- [x] Captured and locally compiled 71 runtime-uploaded VU1 programs (5,900
  instruction pairs) for the scripted first-mission/action route. The capture
  converged without growth and passed compiled-versus-interpreted comparison
  through 15,000 frames; broader mission coverage remains open.
- [x] Replaced the Vulkan texture hazard tracker's unconditional
  non-page-aligned overrun with block-accurate swizzled texture spans. This
  removed 8,826 redundant snapshots from the profiled worst frame and raised
  frame 8700 from 39.9 to 59.9 FPS. The clean 15,000-frame Vulkan 1x linear
  route held 59.9-60.0 FPS at every recorded gameplay checkpoint with 100%
  audio speed.
- [x] Confirmed that the opening movie and scripted second-mission action
  route add no VU1 programs to the converged 71-program capture. Batched the
  movie's 1,120 repeated 16x16 texture replacements through immutable upload
  data and one final local-memory write, reducing a steady frame from 1,121
  draws and 3,364 barriers to two draws and six barriers. Scale-1 output is
  pixel-identical to the software GS, replacement-tile regression output is
  bit-identical at scales 1x through 3x, and a direct-sampler boundary
  correction makes the odd 3x scale safe. The 3x + FSR 1 movie now holds
  59.9 FPS with 100% audio speed. Restricted the path to the exact Sofdec
  scratch texture after the broader guard admitted gameplay uploads.
- [x] Corrected FSR 1 presentation into Windows `B8G8R8A8` swapchains by
  packing the final RCAS output as BGRA. Internal software and Vulkan frames
  were already identical; the error affected only the presented window and
  caused blue character art and red rather than blue thrusters.
- [x] Surveyed PCSX2, RPCS3, Xenia, RT64/Zelda64Recomp, AMD FSR 3, and NVIDIA
  Streamline. Documented the missing temporal inputs and pacing work instead
  of exposing nonfunctional FSR 3, DLSS, or frame-generation options.
