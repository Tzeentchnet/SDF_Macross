# Engine findings

## Summary

The game uses a Sega AM2 PlayStation 2 engine whose rendering layer identifies
itself as:

```text
GFX2 Ver.0.958R PS2MCW Build:Aug 27 2003 22:40:59
```

Model and animation signatures include:

```text
GFX2OBJ/PS2;0200
GFX2OBJ/PS2;0100
GFX2GMOT0300
```

The executable was built with:

```text
MW MIPS C Compiler (2.4.1.01)
PlayStation2
```

No public source engine has been identified. “GFX2” is therefore used as the
name exposed by the binary itself, not as a claim about a separately released
engine.

## Main executable

| Property | Value |
|---|---|
| File | `SLPM_654.05` |
| Format | ELF32 |
| Endianness | Little-endian |
| Machine | MIPS / PS2 R5900 |
| Entry point | `0x00100008` |
| Main load file offset | `0x80` |
| Main load virtual address | `0x00100000` |
| Main load file size | `2,939,136` bytes |
| Main load memory size | `7,103,360` bytes |
| Named `.symtab` entries | `17,684` |
| Translation tool's usable symbols | `17,423` |

The full symbol table is a major advantage. It supplies boundaries and names
for gameplay, rendering, text, sound, and platform functions that would
otherwise require extensive control-flow recovery.

Representative symbol families and strings found in the ELF include:

- `GFX2*` - object, draw, material, texture, and scene operations;
- `MOT_*` and `_am2mMotionCalc` - motion expansion and evaluation;
- `STR_*` - string lookup and display attributes;
- `NAVI_*` - radio/portrait/caption presentation;
- `SND_*` - voice and sound playback;
- `SPRFNT_*` and `utl_cros_font_load` - sprite-font handling;
- `MIS_*` - mission logic;
- `g_pad_buf` and `padRead` - PS2 controller state; and
- CRI/Sofdec/ADX middleware version and entry-point strings.

## Runtime architecture

The native port does not replace every PS2 subsystem with game-specific PC
code. It combines statically translated game functions with the generic
`ps-recomp` runtime:

```text
SLPM_654.05
  -> R5900 function discovery from ELF symbols
  -> Odin source, one native procedure per guest function
  -> native Windows x86-64 executable
  -> ps-recomp PS2 runtime
       - guest memory and kernel
       - DMA and GIF
       - Vulkan GS renderer
       - VU execution
       - IOP/HLE and interpreter
       - IPU/video services
       - SDL2 host window/input/audio
```

The current generation step emits:

- 8,672 recompiled functions;
- 15 generated packages; and
- approximately 31.57 MiB of generated source in 17 files.

The final native executable is approximately 28.9 MiB before distribution
packaging.

## Rendering path

The game builds PS2-native rendering data:

1. GFX2 scene/model code selects nodes, materials, and draw packets.
2. Model packet data contains VIF command streams.
3. VIF UNPACK commands populate VU memory.
4. VU programs transform/prepare vertices.
5. GIF packets configure and feed the GS.
6. The `ps-recomp` GS implementation renders those operations through
   Vulkan 1.3.

The Vulkan renderer is therefore below the original engine's packet-building
layer. Asset conversion is not required merely to run the game, although
decoding those assets is required for a Blender importer.

## Rendering and presentation

The checked-in [`settings.tsv`](../settings.tsv) selects Vulkan for reliable
full-speed play. The software renderer remains available as a compatibility
fallback. [`tools/run.ps1`](../tools/run.ps1) can select either path without
opening the launcher.

### Measured performance and audio

The first optimized-build measurements used an NVIDIA GeForce RTX 5070, a
1280x960 window, and a deterministic interval in the opening vignette. Each
row is the 300-frame report ending at presented frame 1500:

| Renderer | Internal/output scaling | FPS | Work avg / p95 | Present avg | Audio dry | Average audio speed |
|---|---|---:|---:|---:|---:|---:|
| Software | Native, SDL presentation | 59.9 | 12.93 / 15.50 ms | 0.72 ms | 0 | 100% |
| Vulkan | 1x, linear | 52.6 | 18.92 / 19.47 ms | 11.50 ms | 0 | 87% |
| Vulkan | 1x, FSR 1 | 52.1 | 19.10 / 19.72 ms | 11.66 ms | 0 | 86% |
| Vulkan | 2x, FSR 1 | 51.0 | 19.54 / 20.33 ms | 12.01 ms | 0 | 84% |
| Vulkan | 4x, linear downscale | 45.8 | 21.78 / 22.10 ms | 14.18 ms | 0 | 76% |

Those measurements were initially mistaken for the animated main menu and led
to the wrong global software-renderer recommendation. The actual four-option
MAIN MENU is reached deterministically with
`Start@1200,Start@1500,Circle@1700`. Stable reports from frames 2100 through
2700 show the opposite result:

| Renderer | Internal/output scaling | FPS | Work avg | Audio dry/dropped | Audio speed |
|---|---|---:|---:|---:|---:|
| Software, original generic paths | Native, SDL presentation | 24.8-25.4 | 39.4-40.3 ms | 0/0 | ~42% |
| Software, menu fast paths | Native, SDL presentation | 31.0-31.3 | 31.9-32.3 ms | 0/0 | adaptive |
| Vulkan | 1x, FSR 1 | 59.9 | 8.79-8.99 ms | 0/0 | 100% |
| Vulkan | 4x, linear downscale | 59.9 | 8.91-9.01 ms | 0/0 | 100% |

Inclusive VU1 timing contains VIF, GIF, and software GS work. Focused
instrumentation attributed roughly 30 ms of the slow software frames to
rasterization invoked by GIF/XGKICK, not to VU microcode alone. Nine
bit-equivalent software pixel specializations plus safe read-only early depth
rejection reduce that cost but cannot make the menu full speed. Vulkan is
therefore the default and recommendation. Existing explicit player settings
retain their normal precedence and are not silently rewritten.

### First-mission VU1 and Vulkan workload

The game uploads VU1 microprograms through VIF `MPG` at runtime; they are not
present in the executable's `.vutext`. Before capture, the deterministic first
mission spent roughly 37-39 ms per frame in interpreted VU1 work and ran at
about 23-25 FPS at Vulkan 1x, 2x, and 2x with FSR 1. Resolution was secondary.

A private local capture of the scripted mission and action-heavy player route
contains 71 VU1 programs and 5,900 instruction pairs. Compiling it reduced VU1
work to roughly 2.5-5 ms. The expanded set passed compiled-versus-interpreted
comparison through all 15,000 scripted frames, and a repeated miss-capture run
added no bytes. This proves coverage only for that route; captures are derived
game code, remain ignored, and are not distributed.

Players never had that capture, so released builds interpreted all of this
microcode and missions ran at about 25 FPS on any GPU. The microcode is,
however, stored in the executable's data as VIF `MPG` packets starting at VU
assembler symbols (`.vu.N`, `_$label`): a resident renderer set loaded at
0x0000-0x3c30, a small set at 0x0000, and two effect sets loaded over the
renderer's low addresses. Setup now extracts it from the player's own disc
with [`tools/vu1_static.py`](../tools/vu1_static.py) and compiles it ahead of
time. The rebuilt images match the three captured images byte for byte, and
the statically found entry points (symbols, run starts, branch targets, the
pair after each program end, JR/JALR or B/BAL delay slot, and `IADDIU`
constants naming a loaded pair) include all 84 captured entries. A fresh
build compiles 375 programs (26,868 pairs) and still takes about 90 seconds.

The remaining frame-8700 hitch came from an over-conservative Vulkan texture
hazard. An 8x8 PSMT4 texture at the final 256-byte local-memory block was
reported as wrapping from page 511 into framebuffer page 0 merely because its
base was not page-aligned. One profiled frame consequently recorded 9,041
draws, 18,230 global barriers, and 8,826 redundant snapshots before the next
frame waited about 76 ms on its fence.

Texture page ranges now account for the swizzled blocks actually reached in
the last page. On the same route, the corresponding frame records 247 draws,
610 barriers, and no snapshot for that texture. Frame 8700 improved from 39.9
to 59.9 FPS; its 300-frame work report fell from 18.01 ms average / 81.95 ms
p95 to 5.48 / 7.77 ms, with presentation falling from 9.87 to 0.23 ms.
Windowed Vulkan 1x linear then held 59.9-60.0 FPS at frames 8100, 8400, 8700,
9000, 12000, and 14700 with 100% audio speed and correct captured images.

### Opening-movie tile uploads

A full `VU_CAPTURE=miss` pass through the opening Sofdec movie and a
20,000-frame second-mission action route added no bytes to the 71-program
capture. Runtime-uploaded VU code was therefore not the cause of either
reported slowdown.

The opening movie instead uploaded and immediately sampled the same complete
16x16 PSMCT32 texture once for each of its 1,120 screen tiles. The generic
Vulkan path serialized every mutation through local memory, decoded the
texture again, and split the draw stream. A steady movie frame consequently
recorded 1,120 uploads, 1,120 decodes, 1,121 draws, and 3,364 global barriers.
It ran at roughly 44-49 FPS and reduced adaptive audio speed to 74-82%.

Complete uploads to the observed Sofdec scratch texture (PSMCT32, base pointer
13456, buffer width 1, 16x16 pixels) that the next draw samples now skip local
memory. The framework patch
[`0001-batch-vulkan-video-tiles.patch`](../patches/ps-recomp/0001-batch-vulkan-video-tiles.patch)
copies each tile from the slot's upload ring into fresh space in the
framework's decoded-texture cache, where the draw's ordinary texture lookup
finds it. The copies depend on nothing queued, so consecutive tiles share one
render pass; only the last upload is committed to local memory, before another
consumer or the frame boundary. The patch changes no shader. Every other
destination, format, size, render-to-texture, partial, paletted, mipmapped, or
overlapping transfer keeps the generic path.

The current framework still needs this patch. Without it, a movie frame takes
a steady 21.2 ms of work (about 47 FPS) on an RTX 5070; with it, 3.6 ms. The
previous framework and patch took 4.5 ms.

At odd scales, raster interpolation can place a 1:1 sprite coordinate just
below its integer texel boundary, where nearest sampling takes the texel
before. The patch moves a tile's texture coordinates by far less than one GS UV
fixed-point step to prevent it. The framework's hardware-GS regression compares
replacement tiles with the software GS bit for bit at scales 1x through 3x.
Movie output at ten frames between 1210 and 1800 is also pixel-identical to
the previous framework's at 1x and 3x.

The host estimates sustained emulation speed over disjoint four-field groups
and feeds it to the existing cubic audio resampler. A single moderately slow
group is treated as scheduling jitter unless the next group is also slow;
speeds below 80% take effect immediately so the 50 ms latency budget cannot
run dry while waiting for confirmation. Slow Vulkan modes remain synchronized
by playing audio more slowly and at a lower pitch. This is not pitch-preserving
time stretch, and it does not make a slow renderer full speed.

The earlier rolling estimator reused each late field in four overlapping
windows and recovered more slowly than it reacted. In the full-speed software
path, occasional 18-26 ms frames therefore lowered the resampling step long
after the queue had recovered. The overfilled queue then discarded one or two
complete 800/801-sample batches per five-second reporting interval, producing
music stutters even though the dry-event count stayed at zero. Initial checks
of the raw pre-resampler capture found no clipping or long silence, but those
checks were not sufficient to rule out the source mixer.

Paced playback also preserves transient catch-up audio instead of discarding a
batch as soon as the queue exceeds the old two-frame slack. The queue may grow
to the supported 250 ms maximum before a hard safety drop; fast-forward keeps
its target-based dropping behavior so it cannot leave delayed sound behind.

With disjoint timing groups and continuous paced queuing, the same 1,800-frame
software route held 59.9 FPS, 100% audio speed, and zero dropped batches in
every active-music interval. A slow Vulkan 1x run still adapted to 85% at
51.1 FPS and recorded neither a dry event nor a dropped batch.

Detailed adjacent-sample analysis later found a separate source-level fault in
the main-menu music. That route uses the game's CRI driver to feed SPU2 through
`sceSdBlockTrans`; FMOD and the framework's ADX HLE ring are inactive. The
runtime mixed a future 800/801-frame host batch by rereading the live IOP
double buffer. A batch could cross into a 512-frame half before its interrupt
handler refilled it, or reread a half after a later refill had overwritten it.
The result was stale or reordered PCM at half-buffer boundaries.

The patched SPU2 path captures the initial ADMA buffer into a bounded stereo
queue, exposes each refilled half only after its interrupt handler returns, and
rejects callbacks from an older stopped transfer by generation. The queue
preserves stream order while larger source buffers are captured progressively;
loop underflows are counted and covered by the SPU regression. In the
deterministic menu capture, adjacent-sample jumps above 8,000 fell from 53 to
zero, jumps above 6,000 fell from 106 to zero, and the maximum jump fell from
15,423 to 5,678. The corrected output kept one constant 1,312-sample alignment
offset throughout every tested active segment instead of accumulating further
delay, so the stream no longer drifts slower over time.

### Vulkan GS ordering fix

GS local memory was previously accessed by the fragment shader through a
physical buffer-reference pointer. On the tested RTX 5070, fragment-shader
pixel interlock did not reliably make those storage writes visible to later
overlapping primitives. The result was nondeterministic black pixels that
moved even while the game was paused.

The fragment path now binds GS memory as a conventional coherent Vulkan
storage-buffer descriptor. Compute shaders retain buffer-device-address
access. Repeated frame-7200 captures are byte-identical at both 1x and 4x, and
visual inspection of both captures shows the aircraft without the moving
black speckles. AMD and Intel validation remains open.

The scanout buffer is also device-local. Host-visible readback is allocated
and copied only for screenshots, thumbnails, and other CPU consumers rather
than every presented frame.

### FSR 1

The Vulkan presentation path offers AMD FidelityFX Super Resolution 1.0.2:
EASU spatial upscaling followed by RCAS sharpening. It operates only on the
current color image, so it fits the PS2 GS output available here. When either
internal dimension exceeds the centered 4:3 presentation target, the renderer
uses the existing linear downscale instead.

Framework patch `0011` made it more than twice as fast at 1x. The formulas are still
AMD's, but the old shader read the picture from a plain buffer, and a small
graphics chip spent more time finding and unpacking the pixels than on the
filter. Now:

1. The picture is copied to a texture, where the card's own hardware does that
   work.
2. A first pass finds the edges, once for each pixel the game drew. AMD's shader
   finds them again for each pixel of the window.
3. EASU enlarges the picture, with 16-bit arithmetic if the card has it.
4. RCAS sharpens it, and the result is copied to the window.

GPU time in first-mission flight at 1x. A frame has 16.7 ms, and the last two
columns are the game and FSR 1 together:

| Picture | Radeon integrated, old | Radeon integrated, new | Whole frame, old | Whole frame, new |
|---|---:|---:|---:|---:|
| 960x720 | 1.7 ms | 0.5 ms | 8.8 ms | 7.8 ms |
| 1280x960 | 3.4 ms | 1.4 ms | 10.2 ms | 8.5 ms |
| 1440x1080 | 4.3 ms | 1.8 ms | 11.2 ms | 9.3 ms |
| 1920x1440 | 7.8 ms | 2.9 ms | 15.0 ms | 10.6 ms |
| 2880x2160 (4K, 4:3) | 17.8 ms | 7.0 ms | 25.2 ms | 14.8 ms |

So at 4K that chip went from about 40 frames a second to within the limit, with
little to spare. Enlarging from 2x instead costs 0.6 to 1.2 ms more. On the RTX
5070 it went from 0.65 to 0.32 ms at 4K. These pictures were drawn off screen, so
showing them on a 4K display is not included.

Between 5% and 8% of the colour values differ from the old shader's, most of them
by one step of 255, and the two look the same side by side. The framework test
[`gs_fsr`](testing.md#renderer-tests) compares the result with AMD's formulas.

Windows commonly exposes a `B8G8R8A8` swapchain, and the copy to it does not
reorder colours. RCAS therefore writes blue first for that format and red first
for `R8G8B8A8`; unrecognized swapchain formats fall back to the image-blit path.
An earlier version always wrote red first, which made character art blue and ship
thrusters red in the window while screenshots stayed correct.

### Motion vectors and the HUD layer

FSR 2 and 3 build a sharper picture from several frames. For that they must
know where each pixel was in the frame before and how far away it is, and they
must not touch the HUD. The GS is told none of this: it gets finished
triangles in screen positions. Framework patch `0010` works it out, `0012`
adds the sub-pixel shift below, `0013` the see-through mask, and `0015` what the
later missions needed. All are off by default, and [FSR 3](#fsr-3) turns on what
it needs.

- **Motion.** A triangle's corners keep their places on its texture from frame
  to frame, so those places name it. Where many triangles share a name, such
  as the tiles of the sea, the order they are drawn in and the way they were
  already moving tell them apart. Each frame's solid triangles are drawn again
  to write how far every pixel moved.
- **Cut-off ground.** The game cuts large triangles off at the edge of the view,
  and the pieces are different ones every frame. Near the camera one can fill half
  the picture. Where such a piece was is worked out from how the triangles around it
  moved.
- **Cuts.** When most triangles are new or moved too far, and they also cover most of
  the picture, the camera has cut to another place. The frame then says so instead of
  giving wrong vectors. Going by their number alone is not enough: an aircraft that
  flies in can bring more triangles than everything that was there.
- **HUD.** The game draws its HUD last, at depth `0x7fffffff`. The picture is
  copied just before, and the HUD is also drawn into a layer of its own.
- **Sub-pixel shift.** FSR gains detail only if its pixels fall on slightly
  different points of the scene each frame. So every triangle with perspective is
  moved by the same part of a pixel, in the order of places that AMD uses. The HUD,
  movies, fades and menus have no perspective and stay where they are. The motion
  leaves the shift out, as FSR expects.
- **See-through mask.** Smoke, engine glow and explosions have no motion of their
  own here: the vectors are those of the solid thing behind them, and FSR would
  smear them. The mask gives, for every pixel, the share of its colour that comes
  from such things, so that FSR can rely less on earlier frames there. It is
  worked out as the game draws, so things hidden behind the jet do not count.
  Markings that lie on a surface move with it and do not count either. Movies and
  menus are all mask, and the HUD that is taken off is not in it.

`MACROSS_MOTION=1` turns it on for a run. F7 then changes what the window
shows: the motion, the depth, the scene without its HUD, the HUD alone, both
joined again, the last frame moved by the vectors, what that gets wrong, and the
see-through mask in orange.
In the motion picture the colour is the direction (right red, down yellow to
green, left cyan, up violet) and its strength the speed. Stripes mark solid
surfaces whose place in the frame before is not known, and blue means nothing solid.
`MACROSS_MOTION_VIEW` starts with one of them, by the name in the framework's
`docs/settings.md`, and `MACROSS_MOTION_LOG=1` logs a line for each frame.

`MACROSS_MOTION_JITTER=40` turns on the shift, with 40 places to go through.
Only FSR 3 takes it out again, so without FSR 3 the picture shakes: it is for
testing only. FSR 3 chooses the number itself, as AMD advises: 8 places times the
square of the enlargement, which is 40 from 1x to 1440x1080. Two numbers, such as
`0.5,0`, move every frame by that many pixels right and down instead.

Cost per frame in first-mission flight, on the
[profiling route](performance-audit.md), two runs each. A frame has 16.7 ms:

| Graphics card | Internal resolution | GPU, off | GPU, on | Host work, off | Host work, on |
|---|---:|---:|---:|---:|---:|
| Radeon integrated graphics | 1x | 7.3 ms | 8.4 ms | 7.7 ms | 8.3 ms |
| Radeon integrated graphics | 2x | 19.7 ms | 25.1 ms | 19.5 ms | 24.8 ms |
| GeForce RTX 5070 | 2x | 2.1 ms | 2.4 ms | 7.8 ms | 8.2 ms |

GPU is the mean and host work, which includes waiting for the GPU, the median.
The game's own picture is byte for byte the same with it on. With it off, frame
times are the same as without the patch. On a route of
10,830 frames through the first mission, with firing and transforming, the HUD
came off all 6,306 frames that had one.

These times are from before the see-through mask. On the Radeon the mask adds
0.5 ms of GPU time at 1x and 3.0 ms at 2x, and on the GeForce too little to measure.
The sub-pixel shift adds no time that could be measured on either.

How the shift and the mask were checked, in the first mission and its briefings:

- Shifted by exactly one pixel, the 3D was the unshifted picture one pixel over in
  all 12 scenes, on the GeForce and the Radeon. The HUD had not changed.
- Four 1x frames with the HUD off, each shifted by half a pixel another way, were
  woven together. They matched the real 2x picture almost exactly (58 to 89 dB);
  one 1x frame enlarged did not (26 to 39 dB).
- AMD's FSR 3.1.6, run outside the game from 1x to 1440x1080, came closer to an 8x
  picture with the shift (36.4 dB) than without it (35.9 dB). Plain bicubic
  enlargement reached 34.4 dB. The jet's stepped edges became smooth.
- The mask was tried the same way, on ten frames of the launch and the flight, all
  with the shift. FSR reached 36.4 dB with it, 34.6 dB without it, and bicubic
  enlargement 34.1 dB. Where the mask covers more than a quarter of the pixel, the
  three were 36.5, 32.7 and 37.0 dB: FSR adds nothing to smoke, but no longer spoils
  it. Missile trails lost their speckles and broken edges. Giving FSR twice the
  mask's value, up to 0.9, was slightly better still: 36.6 and 37.1 dB.
- The mask was the same from run to run. Between the two cards it differed in at
  most 0.03% of the pixels.

Known limits:

- See-through things still have no motion of their own. The mask only tells an
  upscaler to rely on them less, so smoke and glow gain less detail than solid
  things do.
- Glowing marks that pass behind the radar join again slightly brighter than
  the game draws them.
- A flat picture that the scene is drawn over, such as the portrait in a briefing,
  is shifted only from the second frame it appears in.
- Texture packs are untested. A HUD drawn from a pack stays in the picture.

### FSR 3

AMD's FSR 3.1.4 can enlarge the picture in place of FSR 1, as framework patches
`0014` and `0015`. It is an experiment and off by default. The options window, the
menu in the game and RecompLauncher offer it as
[an output upscaler](settings.md#output-upscaler). For a single run:

```powershell
.\tools\run.ps1 -Renderer Vulkan -Scale 1 -Upscaler FSR3
```

`MACROSS_UPSCALER=fsr3` does the same. In a game that started with FSR 3, the menu can
switch between FSR 3, FSR 1 and linear at any moment, which is the easiest way to
compare them.

- **AMD's own shaders.** They come from the FidelityFX SDK 1.1.4 and are compiled
  into the renderer, so there is no library to ship, and any card that can run them
  may. The framework does what AMD's library does around them. Two places in them are
  changed, each marked `ps-recomp`.
- **The HUD stays out of it.** FSR 3 gets the scene without the HUD. The HUD is
  enlarged as FSR 1 would and laid over the result, and FSR 1's sharpening goes over
  both, so the sharpness option works as before.
- **FSR 1 fills in.** Menus, films and loading screens have no 3D to follow, so
  FSR 1 enlarges them. It also does all the work on a card that cannot run FSR 3.
- **The game has to start with it**, because the motion vectors need memory that is set
  aside then. Chosen in the menu of a game that did not, it waits for the next start,
  and the game keeps the upscaler it has until then.

Pictures from 15 missions, from the briefing and the launch to 30 seconds of flight,
enlarged from 1x to 1440x1080 and compared with an 8x picture, without the HUD and
with the sharpness at its default. Higher is closer; the figures are the means of the
missions' own means:

| Part of the picture | FSR 3 | FSR 1 | Plain bicubic |
|---|---:|---:|---:|
| Everything | 34.4 dB | 32.3 dB | 33.2 dB |
| Solid things | 34.0 dB | 31.5 dB | 32.5 dB |
| Smoke, glow and the like | 31.4 dB | 30.8 dB | 31.5 dB |

FSR 3 was the closest over the whole picture in every one of the 15, by 0.7 to 3.1 dB
over FSR 1. The sea loses its speckle, and coasts, buildings and the machine's outline
get smoother. In an earlier check on ten frames of the first mission, before patch
`0015`, the two cards agreed within 0.1 dB on average, and so did AMD's own 3.1.6
library on nine of them.

The later missions showed four faults that the first one had not. Patch `0015` fixes
them:

- Large pieces of ground near the camera smeared while moving, as their motion was not
  known.
- Dark dots ran along the border of whatever had just come into view. AMD's shader
  counted pixels without a past as black ones.
- An aircraft or an explosion with thousands of triangles could pass for a camera cut,
  and the picture lost its detail for a moment.
- Lasers and tracer rounds came out speckled and 10 to 30 of 255 brightness levels too
  dark. The mask now goes up to 1 where AMD advises to stop at 0.9.

What was tried is the first 15 to 30 seconds of flight in all 35 story phases and the 9
special missions, 22 on each card, flown by a script in a test build that starts any
mission. None crashed, and Vulkan's validation layer reported no error. Nobody has
played whole missions with FSR 3 yet.

Known limits:

- Limbs that move fast close to the camera get frayed edges where they uncover the
  background. This is how AMD's method behaves there; FSR 1 shows steps instead.
- In space a turning camera can dim the stars. In the mission measured, where the whole
  sky counts as see-through, 84 to 100% of their light was left, and 97 to 99% with
  FSR 1.
- Edges seen through an engine's flame stay as stepped as with FSR 1. AMD's library
  does the same there: the mask tells it to rely on the newest frame.
- On NVIDIA, the same frames can give a picture that differs in the last digit of
  its 16-bit colours from one run to the next. It cannot be seen.
- Texture packs, the two-player battles and the tutorial were not tried.

#### What FSR 3 costs

GPU time in first-mission flight at 1x on the integrated Radeon, drawn off screen.
A frame has 16.7 ms. FSR 3's own time includes the HUD, the sharpening and the copy
to the window; the whole frame also includes the motion vectors, which take 2.0 ms:

| Picture | FSR 3 | Whole frame with FSR 3 | Whole frame with FSR 1 | Full speed with FSR 3 |
|---|---:|---:|---:|---|
| 960x720 | 4.9 ms | 13.4 ms | 7.5 ms | Yes |
| 1280x960 | 7.1 ms | 15.6 ms | 8.1 ms | Yes, with little to spare |
| 1440x1080 | 8.5 ms | 16.9 ms | 8.5 ms | No, about 59 FPS |
| 1920x1440 | 13.6 ms | 22.2 ms | 10.0 ms | No, about 45 FPS |

- In a real 1280x960 window the Radeon held 59.7 to 59.9 FPS for two and a half
  minutes, flight included, with no late frame.
- **The window the game opens by itself can be too large for it.** It grows with the
  display's scaling: on the test PC it opened at 1728x1296, and there the Radeon
  averaged 53 FPS over the second minute, flight included.
- **On a faster card it is cheap.** On the RTX 5070 FSR 3 took 0.3 ms at 1440x1080,
  0.4 ms at 1920x1440 and 0.8 ms at 2880x2160, and the motion vectors 0.2 ms.
- **Some later missions are heavier for the Radeon.** The table below is from a real
  window, held to the console's 59.94 FPS, over 29 seconds of flight. The missions
  are the heaviest of the 35 story phases on that chip, and the first one flown:

| Mission (the game's number) | FSR 3 at 1280x960 | FSR 3 at 960x720 | FSR 1 at 1280x960 |
|---|---:|---:|---:|
| 32, film story | 55.5 FPS | 58.6 FPS | 59.9 FPS |
| 27, film story | 55.4 and 55.8 FPS | 59.1 FPS | 56.7 and 59.7 FPS |
| 19, last of the TV story | 59.2 FPS | not measured | not measured |
| 1, TV story | 59.9 FPS | not measured | not measured |

  The 56.7 comes from a single bad second that did not return in the second run.

- On the RTX 5070 mission 27 ran at 57.7 to 59.9 FPS at 1920x1400 in four runs. Another
  program was rendering on the same card at times. At 1280x960 it held 59.9 FPS.
- Finding the triangles again takes the processor 0.2 to 1 ms in most frames. Single
  frames in which thousands of new ones appear took up to 15 ms.
- At 2x internal resolution the Radeon is over budget before any upscaler.

Before this was built, AMD's signed libraries were timed on the same chip:

- FSR 3.1.6 took 7.6 ms at 1280x960 and 9.0 ms at 1440x1080, without the mask. The
  shaders of 3.1.4 were faster, and the two gave nearly the same picture.
- FSR 2.3.4 took 7.5 ms at 1440x1080.
- FSR 4 is not an option on this chip: AMD's library (SDK 2.4.0) offers only those
  two versions for it.

### Limits on temporal upscaling

DLSS and frame generation are still not offered, and FSR 3 only as the experiment
above. Frame generation also needs presentation pacing and latency work, and would
be the wrong substitute for making every mission run at full speed.

What other projects do:

- [gta-sa-ps2-recompiled](https://github.com/batinium/gta-sa-ps2-recompiled/blob/main/docs/UPSCALING.md),
  a PS2 port with MetalFX and DLSS, draws much of its scene natively and takes
  motion from those draws' matrices in both frames. Everything else gets the
  camera's motion, and its HUD goes through the upscaler with the picture.
- PCSX2 exposes FidelityFX Contrast Adaptive Sharpening, not FSR temporal
  reconstruction.
- RPCS3 and Xenia contain FSR 1 EASU/RCAS presentation implementations.
- RT64/Zelda64Recomp matches draw calls, interpolates transforms, and
  re-renders them; it is not FSR 3 or DLSS optical-flow frame generation.

Adding DLSS through Streamline would also require a separate compatibility,
redistribution, and GPL review before any implementation decision. Source
links and revisions are recorded in [Research sources](sources.md).

### Widescreen

The game has its own 16:9 mode, chosen by the console's TV setting rather
than an in-game option. Sony's library call at `0x001f7048` reads the screen
type from `GetOsdConfigParam` (syscall `0x4b`, bits 1-2: 0 is 4:3, 2 is 16:9).
`0x00262cb0` stores it at `0x006487e8` (getter `0x00262bd0`). The settings
set-up at `0x00192a80` turns it into a flag at `0x0052ef75`, which ten
functions read:

- The camera's projection scale drops from 524.33 to 394.23, almost exactly
  3/4, so the 3D view is 4/3 as wide and drawn squeezed into the 640-pixel
  picture (`0x00268920`).
- Some 2D layouts move by 80 pixels, the margin the 3/4 squeeze leaves on each
  side of a 640-pixel screen (for example `0x0016cf80` and `0x0018f680`).

Framework patch `0003-widescreen-aspect.patch` adds `ASPECT=16:9`. It reports
screen type 16:9 to the game and shows the picture at 16:9 (opening the
window at that shape too, for the software renderer). In the first-mission
route this widens the 3D view with correct proportions: the launch shot shows
both wingtips, which 4:3 crops. The targeting markers drawn from 3D positions
keep their shape. Menus, HUD panels, the pilot portrait and the title logo are
not adapted and appear 4/3 wider. The title screen's backdrop is moved right by
80 pixels, which leaves a black strip at its left edge. Ultrawide would need a
further projection patch; the game knows only 4:3 and 16:9.

## Models, hierarchy, and motion

Model archives generally contain separate branches for:

- a list/manifest;
- one or more `GFX2OBJ` model leaves;
- a motion list followed by skeleton and motion records;
- TIM2 textures; and
- for some enemies, collision data.

The `GFX2OBJ` model is not a conventional desktop mesh with a flat vertex
array and face-index table. It combines:

- named metadata records;
- a secondary metadata table;
- a fixed-size node table; and
- VIF packets consumed by PS2 vector-unit code.

Historical experiments that ignored the hierarchy produced overlapping model
parts and flicker. A correct importer must resolve the 176-byte node records
and transformations before joining or displaying submeshes.

Motion archives use a manifest whose first item is normally a `.bon` skeleton,
followed by `.mot` clips. The file framing is known, but channel compression,
interpolation, and node binding remain to be decoded. See
[File formats](file-formats.md).

## Text and UI

Text is split across three mechanisms:

1. `JPN.CVM/BOOTDAT.CMP` record strings;
2. offset-table string pools in the same decompressed file; and
3. 52 in-place Shift-JIS system messages in the executable.

The sprite font already contains usable Latin glyphs. Dialogue, narration, and
radio text can therefore be translated without replacing the font.

Some visible Japanese is art, not text. Stage-title cards, logos, and portions
of the 2D menu are TIM2 textures and need a separate image-editing pipeline.

The radio-caption path already exists in the game. A character in the
six-byte record ID controls whether the engine draws the caption, while timing
comes from the associated voice playback duration.

## Audio and video

Audio uses CRI middleware:

- loose ADX streams for music/dialogue;
- an AFS archive containing 2,926 voice entries;
- stage sound-bank data inside mission archives; and
- runtime calls such as `SND_GetVoicePlayTime`.

Movies are Sofdec `.SFD` files stored in `MOV.CVM`. Their streams begin as
MPEG program streams. The PS2 runtime's IPU and IOP paths remain important for
correct movie playback even though the main EE program is statically
recompiled.

## Confidence and limits

Confirmed findings come from the exact supported image, its symbols, bounded
parsers, and successful native runs. Important limits remain:

- a 600-frame boot run is not a full compatibility test;
- significant IOP code is still interpreted;
- the private first-mission VU1 capture is not distributed and does not cover
  unvisited routes, missions, or effects;
- one SIF call is unimplemented;
- model packet semantics are not yet sufficiently decoded for Blender; and
- several authoring, mission, collision, and animation fields remain unknown.

Unknown fields are documented as unknown rather than assigned meanings from a
single sample.
