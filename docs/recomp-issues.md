# Recompilation issues

Known problems and limits of the recompiled game, and how to investigate a new
one. Planned work is in [TODO.md](TODO.md).

## What has been checked

| Check | Result |
|---|---|
| 600-frame [smoke test](testing.md#end-to-end-windows-smoke-test) on the exact Japanese disc (2026-12-26) | 598 frames shown, no fallback, no fatal error. The same with English text, English system messages and subtitles |
| Scripted route through the opening movie and menus into the first mission, 14,500 frames, NVIDIA GeForce RTX 5070 (2026-12-30) | No fatal error, no unknown system call, no game function left to the interpreter |
| The first 6,400 frames of that route on integrated AMD Radeon graphics (2026-12-30) | Full speed at 1x. In 13 compared pictures, at most 140 of 286,720 pixels differ from NVIDIA's, nearly all of them slightly |

These runs prove a start, some menus and part of one mission. They do not
cover:

- the other missions, routes and endings, or every Valkyrie form and enemy;
- unusual transparency and other rare graphics states;
- streamed music and voices, and movies after the opening one;
- real controllers, vibration, and memory card errors; or
- long sessions.

Name the tested scene and its length in any claim about compatibility. Repeat
the smoke test after a change to the framework, the compiler, the recompiler's
settings or the runtime.

## Picture quality and FSR 1

### The default resolution is too low for FSR

The game ships with 1x internal resolution (640x448) and FSR 1. AMD's own
[header](https://github.com/plaught-armor/ps-recomp/blob/25954f99e2bf269eb93d27f41fa52509b5836e35/ps2/gs/shaders/ffx_fsr1.h)
calls FSR 1's quality good from 1x to 4x the **area**, and wants a picture
without noise. The default asks for more on every common screen:

| Picture in the window | 1x | 2x | 3x |
|---|---:|---:|---:|
| 1280x960 (the default window at 100% scaling) | 4.3x | 1.1x | shrunk |
| 1440x1080 (1080p, 4:3) | 5.4x | 1.4x | shrunk |
| 1920x1440 (1440p, 4:3) | 9.6x | 2.4x | 1.1x |
| 2560x1440 (1440p, 16:9) | 12.9x | 3.2x | 1.4x |

The result is visibly jagged edges, which FSR then sharpens. Four frames (the
main menu, the first conversation, the launch deck and the first mission) were
compared with the same frames drawn at 8x and averaged down. Higher is closer
(PSNR in dB, mean of the four):

| Drawn at | 1920x1440, linear | 1920x1440, FSR 1 | 1440x1080, linear | 1440x1080, FSR 1 | 1440x1080, averaged |
|---|---:|---:|---:|---:|---:|
| 1x | 25.8 | 25.0 | 26.0 | 25.1 | |
| 2x | 30.5 | 29.2 | 30.9 | 29.4 | |
| 3x | 33.8 | 32.0 | 34.7 | | 35.0 |
| 4x | 37.4 | | 37.2 | | 38.8 |
| 8x | | | 39.5 | | reference |

Each step in resolution matters far more than the choice of upscaler. This
measure does not reward sharpening, so FSR's lower numbers do not prove that it
looks worse than linear scaling. "Averaged" is what a better filter for smaller
windows would give; the game has only the linear one today.

One default cannot suit every PC. In the first mission the RTX 5070 took no
longer at 3x than at 1x. The integrated AMD graphics took about 12 ms a frame
at 1x, 26 ms at 2x and 57 ms at 3x, where full speed allows 16.7 ms. These runs
had no window, so they leave out [the cost of FSR itself](engine.md#fsr-1).

### Limits of the FSR pass

- It runs only when the window is at least as large as the internal picture in
  both directions. Otherwise the picture is scaled with a linear filter.
- It works on the finished picture, so text and HUD are upscaled too. AMD
  advises drawing them afterwards.
- It needs a window format of 8-bit RGBA or BGRA; others get linear scaling.
- Screenshots are taken before it, so they never show what it does.
- Graphics cards round its sums a little differently, so pictures from two cards
  are alike but not the same byte for byte.

### Widescreen

The game's 16:9 mode widens only the 3D view. Menus, HUD panels and portraits
are stretched by a third, and the title screen has a black strip at the left.
It has been checked only as far as the first mission. See
[Widescreen](engine.md#widescreen).

### Resolution changes in a running game

The menu can change the internal resolution without a restart. The picture on
screen is then built from what the game's video memory held at 1x, so anything
the game does not draw again keeps its old detail. In the compared scenes only
the first frame after a change differed from a run started at that resolution.

## Runtime gaps

### Interpreted IOP code

The game's own code is compiled, but the modules for the PlayStation 2's I/O
processor (file streaming, sound, controllers, memory cards) are interpreted.
They took about 1 ms of a 10 to 12 ms frame in the first mission on a Ryzen 7
9800X3D, and will take longer on a slower processor.

The framework can record this code and compile it, and the port loads the result
if the player's data folder has one. Nothing in this project makes it yet.

### Graphics microcode found only in play

Setup compiles the 375 VU1 programs stored in the executable
([`vu1_static.py`](../tools/vu1_static.py)). Any it misses run in the
interpreter, slowly, until play records them for the next build. None were
missed on the scripted routes, but not every mission, model and effect has been
tried.

### Game functions that discovery misses

The recompiler starts a function after each `jr $ra`, at each `jal` target and
at each prologue. It misses one that only a computed `jalr` reaches when the
function before it ends in a tail jump. At run time the log then says
`ee: interpreting <address> ... no function registered`.

[`recomp-entries.tsv`](../tools/recomp-entries.tsv) lists such functions, and
patch `0002` adds the option that reads it. It holds the four Regult shot
helpers that `ENMRGT_GrdStrikeFunc` calls. Listing them adds 4 functions to the
other 8,668 and changes no other generated line. Two that were on this list
before, `0x002f3118` and `0x00321620`, are no longer reported.

## Windows and graphics cards

Upstream tests mostly on Linux. This project has tried one Windows 11 PC, with
NVIDIA and integrated AMD graphics. Intel graphics have not been tried.

The framework uses the first Vulkan 1.3 device in the system's list and has no
setting for it. On a PC with two graphics chips that could be the slower one.
The game's log names the one in use.

## Upstream framework

Checked on 2026-12-30: the [pinned commit](framework-selection.md) is still the
newest on `ps-recomp`'s `main`. Newer work is on branches that upstream has not
merged, because its owner wants to play real games on it first. The combined one
is `claude/one-version`. It adds many fixes to system calls, I/O modules and
arithmetic, a fast-forward, and Android and browser versions.

The port was built on that branch (`e4b99df`) as a trial:

- it generates the same 8,672 functions and 375 VU1 programs;
- all 15 pictures compared, from the logos to the first mission's pause menu,
  are identical to the current build's, at the same speed; and
- three small conflicts, all in `ps2/host/platform.odin`, had to be resolved in
  our patches.

So the branch gives this game nothing visible yet, and the move should be easy
once it is in `main`. Until then the port stays on `main`.

**Our patch files must not be applied to another commit as they are.** They
carry no context lines, so Git can put a line in the wrong place without an
error. That happened twice in this check. Commit them on the pinned version
first, then rebase or cherry-pick them onto the new one.

## Generated code and builds

- Generated source holds game code. It is large and stays out of version
  control, as do recorded and extracted microcode.
- Counts of functions and packages are a useful alarm, but equal counts do not
  prove equal behavior.
- The Odin compiler is pinned, because a change to it can affect both the
  framework and the generated code.
- Rerun setup after changing the disc, the framework, a patch or the
  configuration. Quick builds check where the generated source came from, but
  for old output without that record they only warn.
- The disc image's path is kept in the ignored `local.tsv`. Rerun setup after
  moving the image.
- The build is tied to addresses in one executable. Another region or revision
  is not supported, even if it reaches the same title screen.

## Patched executables

The disc check expects the executable's SHA-1 to be
`84ff167ee9612966e5027beabb7b920e7cf18920`. The tested external English patch
gives `4180733603198a9aeb69bd12d18b4d5a78129d99`, because it changes 52 system
messages inside the executable.

[`setup.ps1`](../tools/setup.ps1) accepts such an image only with
`-AllowPatchedImage`. That skips the executable's SHA-1 and nothing else: disc
size, boot file, executable size and ELF structure are still checked, and
`-ExactDisc` still demands the original disc. Changes outside the executable are
not detected without `-ExactDisc`, so use the option only for a patch made from
a reviewed, pinned checkout.

Runtime localization, subtitles, file replacements and text export check for the
original executable by SHA-256, and `-AllowPatchedImage` does not change that.
Turn them off when using a patched image.

## Translation

How to translate and which tools exist is in [localization.md](localization.md).
Open problems:

- No native speaker has reviewed any of the nine languages. The story, briefings
  and radio lines were corrected with AI help after machine translation.
- The game breaks text at a fixed number of characters, even inside a word, and
  drops rows that do not fit. The shipped lines are broken by hand to avoid it.
- Some pictures are still Japanese in every language: unit descriptions, the
  free-battle note, the stage names in the records, the button labels and two
  notes in the options, and logos. [TODO.md](TODO.md#6-translation) says where
  they are.
- The subtitle option changes attribute `0` to `1` on supported voiced lines.
  What `2` and `3` mean is not known.
- The external image patch has limits of its own. `JPN.CVM` has no free sectors,
  so a larger file inside it has to move, and a changed `BOOTDAT.CMP` length must
  be written in both byte orders.

## Investigating a new failure

1. Reproduce it on the exact original image.
2. Record the framework commit, Odin version, graphics card, driver and command
   line. The game's log has all but the last.
3. Reduce it to the earliest frame or input sequence that always shows it.
4. Decide where it comes from: game code, an I/O module, VU code, GS drawing,
   host input or sound, or patched data.
5. Compare the original and translated games only once the original is
   understood.
6. Make the smallest change that models the missing behavior.
7. Rerun the 600-frame checks and the reproduction.

Do not hide an error behind a default that looks like success. A missing service
should stay visible in the log until it is implemented and tested.

## Before calling the port complete

- every route played to its end;
- correct pictures on NVIDIA, AMD and Intel graphics;
- controllers and memory cards tested;
- music, voices and every movie tested;
- no unknown system or I/O call in ordinary play; and
- repeatable builds and packages that contain no publisher data.
