# Current status

| Area | Status |
|---|---|
| Windows x86-64 native build | Working |
| Software renderer | Compatibility fallback; ~31 FPS on the animated main menu after focused fast paths |
| Vulkan renderer | Recommended; deterministic GS memory ordering and 59.9 FPS on the tested main menu and opening movie; final Mission 2 revalidation is pending |
| Output upscaling | FSR 1 EASU + RCAS or linear scaling on Vulkan, and [FSR 3 as an experiment](engine.md#fsr-3). The default, 1x with FSR 1, is [too low for large windows](recomp-issues.md#picture-quality-and-fsr-1) |
| Graphics cards | NVIDIA, and integrated AMD at 1x; Intel is untested |
| Settings | In a window before the game, and in [a menu over the running game](settings.md) with both renderers. Tested with a keyboard, a mouse and a simulated controller, not yet with a real one |
| Widescreen | Optional 16:9: switches on the game's own widescreen mode, which widens the 3D view; 2D menus and HUD panels stay stretched |
| Audio | Adaptive slow-host pacing plus ordered SPU2 block-transfer capture; the tested menu and opening movie hold full-speed audio |
| Original Japanese image | Reaches a bounded 600-frame compatibility run |
| English-patched image | Recompiles and reaches the same 600-frame run |
| Static EE recompilation | 8,672 functions in 15 generated packages |
| Runtime VU1 programs | Setup compiles the microcode stored in the executable ahead of time (375 programs; a superset of the 71-program first- and second-mission capture); `SDF_Macross.exe` records anything still uncompiled while playing and compiles it in at the next start |
| Runtime localization | Project-created multilingual CSV and runtime translation functions ship with the release, and setup redraws [most menu pictures and all stage title cards](localization.md#included-mods); no native speaker has reviewed any of the nine languages |
| Patched-image translation | External, optional, and reproducibly pinned |
| Full-game compatibility | Not yet established |
| Release-ready port | No; this is an early bring-up and reverse-engineering project |

The successful compatibility run proves that the native executable starts,
selects the PS2 Vulkan GS renderer, and presents frames. It does not yet prove
that every mission, save path, audio path, movie, controller, or ending works.
See [Recompilation issues](recomp-issues.md) and [Remaining work](TODO.md).
