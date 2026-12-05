# Recompilation issues

## Verified compatibility baseline

Two earlier 600-frame compatibility runs have completed:

| Image | Result |
|---|---|
| Exact Japanese `SLPM-65405` image | Native build reached requested frame limit |
| Full English/subtitle patch | Recompiled native build reached requested frame limit |

Observed runtime properties:

- Vulkan GS renderer selected;
- NVIDIA GeForce RTX 5070 selected;
- internal render scale 1;
- 599 frames presented before the 600-frame limit;
- `fallback: false`; and
- no fatal runtime error.

This baseline should be rerun after any framework, toolchain, recompilation
configuration, executable patch, or low-level runtime change. The new
[`tests\smoke.ps1`](../tests/smoke.ps1) automates a strict exact-original-disc
build and bounded Vulkan check; its contract is described in the
[testing guide](testing.md#end-to-end-windows-smoke-test). It does not assert
correct images or gameplay.

## Known runtime gaps

### Previously observed SIF operation

An earlier compatibility run reported:

```text
SIF server 80000100 fno 20
```

The pinned framework now handles padman command `0x14` (`20`) for
`SetWarningLevel` and fills the controller capability mask. The compatibility
label can describe a padman subcommand as well as an RPC function number; the
observed call path and behavior still need in-game verification. Suppressing a
message without reproducing the operation is not a fix.

### EE functions that discovery misses

The recompiler finds Emotion Engine functions from `jal` targets,
prologues, the code after a `jr $ra` and returning leaf functions. Code
that only a computed `jalr` reaches, starts without a prologue and leaves
by a tail jump matches none of these: it is folded into the function before
it as unreachable code, and at run time it is interpreted
(`ee: interpreting <entry> ... no function registered` in the game log).

[`tools/recomp-entries.tsv`](../tools/recomp-entries.tsv) lists such
entries, and framework patch
[`0002-r5900-listed-entries.patch`](../patches/ps-recomp/0002-r5900-listed-entries.patch)
adds the `entries` option that reads it. It holds the Regult shot helpers
`RgtShootEfctBeamR/L` and `RgtShootAALaserR/L`, which
`ENMRGT_GrdStrikeFunc` calls through `$s2`. Adding them leaves the other
8,679 generated functions unchanged.

Still interpreted on the first mission: `0x002f3118` (inside `crsGfxInit`)
and `0x00321620` (`execStgTV01Ph2`).

### Interpreted IOP code

The Emotion Engine executable is heavily statically recompiled, but IOP-side
behavior still relies on dynamic/interpreted execution. This affects areas such
as file streaming, sound, controller services, memory cards, and movie
playback.

Priority should be based on measured hot paths and compatibility failures, not
on converting every IOP instruction preemptively.

### Uncaptured VU microcode

No VU1 programs were present in the initial export. The game uploads its
microprograms at runtime from VIF `MPG` packets in the executable's data;
setup now compiles those ahead of time (`tools/vu1_static.py`), and play
records anything still uncompiled for the next build. The private 71-program
capture now converges on the scripted first- and second-mission routes, but capture should still cover every route,
model type, effect, and movie or menu scene before treating the set as
complete.

An incomplete static VU set can be more dangerous than explicit interpretation
if it incorrectly assumes a dynamic program is known.

### Limited behavioral coverage

Boot and frame presentation do not validate:

- mission scripting;
- every Valkyrie form and enemy;
- transparent effects and unusual GS state;
- ADX music/voice streaming;
- Sofdec playback;
- all controller modes and vibration;
- memory-card create/load/save/error handling;
- route progression and endings; or
- long-session resource behavior.

Compatibility claims must name the tested scene and duration.

## Windows and Vulkan concerns

Upstream describes Windows game use as comparatively untested even though it
has Windows automation. This project supplies useful evidence for one machine,
not broad platform certification.

Potential driver-sensitive areas include:

- framebuffer feedback;
- texture formats and palette state;
- blending and PS2 alpha semantics;
- interlacing;
- depth precision;
- synchronization around GS transfers; and
- presentation timing.

Test AMD and Intel hardware before making a general Windows compatibility
claim.

## Patched executable trust

The original disc check expects the executable SHA-1:

```text
84ff167ee9612966e5027beabb7b920e7cf18920
```

The tested full translation produced:

```text
4180733603198a9aeb69bd12d18b4d5a78129d99
```

The difference is intentional: 52 executable-resident system strings are
patched. [`tools/setup.ps1`](../tools/setup.ps1) requires
`-AllowPatchedImage`, which maps to the verifier's `--allow-patched` option.

This is a trust gate, not a second identity check. It waives only the original
executable SHA-1 requirement; disc size, boot target, executable size and ELF
structure are still checked. `-ExactDisc` independently enforces the original
whole-disc hash even with `-AllowPatchedImage`. Only use the relaxed check for
a patch generated from a reviewed, pinned translation checkout. Without
`-ExactDisc`, changes outside the executable are not authenticated by that
executable hash.

Runtime localization, subtitles, file overlays, and string export have a
separate original-executable SHA-256 gate. `-AllowPatchedImage` does not bypass
it; disable those features when using an externally patched executable.

## Generated-code and build concerns

- Generated source is large and must stay out of version control.
- Function/package counts are useful regression signals, but matching counts
  do not prove matching semantics.
- Odin is pinned because compiler changes may affect both framework build and
  generated-code behavior.
- Setup applies the ordered, checked-in framework patch series. Incremental
  builds validate the framework, patch, configuration, and generated-source
  provenance; missing legacy provenance is only a warning, not proof of
  freshness. A missing generated configuration also produces a warning.
  Rerun setup after changing the disc, framework, patches, or configuration.
- VU1 programs uploaded through runtime VIF `MPG` are absent from `.vutext`
  but stored in the ELF's data. Setup extracts them from the player's disc
  (`tools\vu1_static.py`, 375 programs) and appends any
  `-Vu1Capture <file>` recorded while playing. The 71 programs of the scripted
  first-mission/action route are all included; programs the extraction
  misses still use the interpreter until play records them. Extracted and
  recorded captures contain disc-derived code and must remain local.
- The source image path is written to ignored `local.tsv`; moving the image
  requires rerunning setup.
- Recompilation is tied to executable addresses. A different region or
  revision cannot be treated as compatible because it boots to the same title.

## Translation-specific issues

- The story translation is unreviewed machine translation.
- The external image patch enables 1,811 captions. The separate runtime
  subtitle option changes only attribute `0` to `1` for supported Japanese
  voiced records, preserving other values including `2` and `3`. Their
  semantics and window overflow still need in-game validation.
- English wraps by character count rather than word boundaries.
- Art-based Japanese remains in TIM2 textures.
- If the rebuilt `BOOTDAT.CMP` changes length, both ISO 9660 little- and
  big-endian length fields must be updated.
- `JPN.CVM` has no free sectors. The external translation tool relocates an
  expanded container into the all-zero `ETC.CVM` allocation and updates outer
  directory metadata.

## Triage procedure

When a new failure appears:

1. reproduce it on the exact original image;
2. record framework commit, Odin version, GPU, driver, and command line;
3. reduce to the earliest deterministic frame or input sequence;
4. determine whether the failure is EE code, IOP service, VU execution, GS
   rendering, host input/audio, or patched data;
5. compare original and translated images only after the original path is
   understood;
6. make the smallest runtime or binding change that models the missing
   behavior; and
7. rerun both 600-frame baselines plus the focused reproducer.

Do not replace errors with success-shaped defaults. Missing services should
remain visible in logs until their behavior is implemented and tested.

## Compatibility definition for a first release

A first public build should require, at minimum:

- a complete playthrough of each route;
- correct Vulkan output on NVIDIA, AMD, and Intel;
- controller and memory-card coverage;
- ADX and SFD playback coverage;
- no unknown SIF calls in ordinary play;
- documented handling of dynamic VU and IOP code;
- repeatable original and translated builds; and
- packaging that contains no publisher data.
