# Testing

Run commands from the repository root.

## Synthetic and contract tests

Run synthetic parser, patched-image trust, disassembler, and localization tool
tests without a game image:

```powershell
python -m unittest tests.test_disc_image tests.test_inspect_game tests.test_mrg tests.test_disasm_elf tests.test_cricmp tests.test_localization_tools tests.test_vu1_static tests.test_profile_game
.\tests\test_setup_verify.ps1
.\tests\test_smoke_contract.ps1
.\tests\test_framework_patches.ps1
.\tests\test_package.ps1
```

The disassembler's real-Capstone integration test is skipped if Capstone is
unavailable; localization's isolated Odin codec test is skipped if Odin is
unavailable. The patch tests use synthetic Git fixtures. The packaging test
builds release zips from a small repository in the temporary folder, and is
skipped if Odin is unavailable. The PowerShell tests do not require a disc or
GPU; run them in both Windows PowerShell 5.1 and PowerShell 7.

## Frame profiling

The [performance audit](performance-audit.md#reproduce) includes a repeatable
first-mission run with exclusive host timings, Vulkan timestamps and VU1 counters.

## Port tests

These compile the port, so they need a finished setup, but no disc or GPU:

| Test | Checks |
|---|---|
| `runlog` | What the game writes to its [log](../port/src/runlog.odin), and the [size its windows open at](../port/src/display.odin) |
| `menu` | The [menu in the game](../port/src/menu.odin) without its window: what each key, button and click does, what waits for the next start, and that every text fits |
| `runtime_localization` | Settings files, localization mods, fonts, file replacements and subtitles |

```powershell
$Odin = ".tools\dev-2026-12\dist\odin.exe"
$env:PATH += ";$PWD\port"   # for SDL2.dll
foreach ($Test in "runlog", "menu", "runtime_localization") {
    & $Odin test tests\$Test -collection:game=port -collection:ps=.deps\ps-recomp -define:ENV_PREFIX=MACROSS_ -use-separate-modules "-out:.build\${Test}_test.exe"
}
```

## Renderer tests

The framework's `gs_hw` compares the Vulkan renderer with the software one,
including a change of resolution while running, `gs_overlay` checks the picture
a menu draws over the game, `gs_fsr` checks [FSR 1](engine.md#fsr-1) against
AMD's formulas worked out on the processor, `gs_motion` checks the
[motion vectors, HUD layer, sub-pixel shift and see-through
mask](engine.md#motion-vectors-and-the-hud-layer), and `gs_fsr3` checks
[FSR 3](engine.md#fsr-3) on a scene of its own: closer to a much larger picture than
FSR 1, no trails, nothing left after a cut, no dark dots where new ground comes into
view, thin beams as bright as they should be, and the HUD untouched.
They need a graphics card but no disc. Run them after a change to a framework
patch:

```powershell
$Odin = ".tools\dev-2026-12\dist\odin.exe"
$env:PATH += ";$PWD\port"
foreach ($Test in "gs_overlay", "gs_fsr", "gs_fsr3", "gs_motion", "gs_hw") {
    & $Odin build .deps\ps-recomp\tests\$Test -collection:ps=.deps\ps-recomp -o:speed "-out:.build\$Test.exe"
}
.build\gs_overlay.exe
.build\gs_fsr.exe
.build\gs_fsr3.exe
foreach ($Scale in 1, 2, 3) { .build\gs_motion.exe $Scale }
foreach ($Scale in 1, 2, 3) { .build\gs_hw.exe $Scale; .build\gs_hw.exe $Scale gst }
```

Run `gs_hw` with a scale, as above. Without one it starts six copies at once,
and a faulty renderer can then hang the graphics driver until a restart. No
output that starts with `FAIL`, and exit code 0, is a pass.

## VU tests

The framework's `vu_macro` and `vu_micro` run recompiled VU code against the
interpreter on random registers, NaN and infinity patterns included, and
compare every result bit. They need neither a disc nor a graphics card. Run
them after a change to a framework patch. They start `odin` themselves, so it
must be on the path:

```powershell
$env:PATH = "$PWD\.tools\dev-2026-12\dist;$env:PATH"
foreach ($Test in "vu_macro", "vu_micro") {
    odin run .deps\ps-recomp\tests\$Test -collection:ps=.deps\ps-recomp "-out:.build\$Test.exe"
}
```

A pass prints `0 failing` and exits with code 0. `MACROSS_VUCHECK=1` compares only
the values a run of the game reaches, so it does not replace these.

## End-to-end Windows smoke test

For the opt-in end-to-end Windows build and Vulkan smoke test, supply the
**original exact disc**, not a patched image:

```powershell
.\tests\smoke.ps1 -Image "F:\path\to\Macross.iso" -Frames 600
```

The smoke test runs full setup with `-ExactDisc`, then headless Vulkan at scale
1. It requires successful exits, a Vulkan device line, exactly one GPU
renderer line, and exactly one strictly parsed `compat` JSON record. Duplicate
object keys are rejected case-insensitively. The record must contain:

- `system: "ps2"`;
- `result: "frames"`;
- the locked framework commit;
- integer `frames` at least the requested limit;
- integer `shown` with `0 < shown <= frames`;
- boolean `fallback: false`; and
- an empty `fatal` string.

Exactly one matching `frames: ... reached` line is also required. The default
and minimum are 600 frames. Setup and run timeouts default to 1,800 and 600
seconds; adjust them with `-SetupTimeoutSeconds` and `-RunTimeoutSeconds`.
Timeouts stop the child process tree, and inherited `MACROSS_*` overrides are
cleared.

The smoke test regenerates source, rebuilds the executable, and rewrites
`local.tsv` for the supplied image. It proves bounded startup and frame
progress, not visual correctness or a full playthrough.
