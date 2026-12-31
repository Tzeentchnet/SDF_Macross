# Optimization plan

Keep the 59.94 Hz frame budget (16.68 ms) on lower-end CPUs and integrated
GPUs. Start with 640x448 (`1x`). At 1280x896 (`2x`) the tested Radeon iGPU
already exceeds budget on the GPU alone and needs at least **42% less GPU time
in flight** and **57% less in the briefing**. Moving VU1 wholesale onto the
integrated GPU could worsen performance by competing for that same saturated
queue and adding synchronization overhead (~3,925 starts per flight frame).

References:
- [Detailed performance audit and recommendations](docs/performance-audit.md)
- [Repeatable profiling tool](tools/profile_game.py)
- [Raw measurement summaries](.build/audit/results.json)

## Baseline summary (Radeon iGPU, `a91c6f9` / `a0d5f54`)

- **Flight `1x`**: median 11.00 ms, p95 13.33 ms, **VU1 6.83 ms (61% of 11.22 ms host work)**, IOP 1.11 ms, VIF 0.41 ms, GIF 0.45 ms, GPU 9.18 ms (0.00 ms fence wait).
- **Briefing `1x`**: median 10.01 ms, p95 13.20 ms, VU1 1.40 ms, IOP 1.09 ms, **GPU 10.16 ms (6.23 ms fence wait)**; draws account for ~95% (9.53–9.68 ms of 10.04–10.20 ms) in frames 3350–3352, with a 1,122-vert group at ~3.20 ms and a 6-vert group >1.13 ms.
- **Flight `2x`**: median 28.26 ms, p95 31.65 ms, GPU 28.67 ms (16.27 ms fence wait).
- **Briefing `2x`**: median 38.02 ms, p95 51.28 ms, GPU 38.69 ms (34.27 ms fence wait).
- **Hot VU1 programs** (dispatch ticks across route): `258` at 46.42% (`0x14f8`, 134 pairs, 6,522,603 runs) and `292` at 18.13% (`0x1748`, 80 pairs, 2,908,801 runs) — 64.55% combined. Zero interpreted starts and zero fallback instructions.

## Recommended optimization priorities

| Priority | State | Work | Concrete target & decision measure |
|---|---|---|---|
| 0 | Done | [Baseline and profiling tools](docs/performance-audit.md) | Separate CPU work, waits, and Vulkan queue time across identical scenes |
| 1 | Done | VU1 microcode CPU optimization | Inlined `vu_resolve` guard locally (27,469 cross-module calls removed) + bit-exact fused SIMD `vmul_c`/`vmul_u`/`vadd_c` + SIMD `mac4`. Passed `MACROSS_VUCHECK=1` (0 mismatches). Flight VU1 **7.135 → 3.511 ms (−50.8%, 2.03×)**, median **10.81 → 6.48 ms (−40.1%)** in back-to-back RTX 1x A/B. On Radeon 1x, CPU is now faster than the GPU (flight fence wait `0.00 → 1.54 ms`) |
| 2 | Done | Vulkan fragment processing: inspect slow draws | Identified 9.31× overdraw (`group 37`), full-screen color+depth clear (`group 2`, `0.54–1.05 ms`), `ZMSK=1` redundant coherent Z loads, and `sample_tex` (`52.2%` of briefing draw time due to `PSMT4`/`PSMT8` swizzle+CLUT). Interlock removal was **slower** (`9.64 → 9.99 ms`) |
| 2 | Done | Vulkan fragment processing: optimize `prim.frag` / `gpu.odin` | (a) Skip `load(fp)` on full-word opaque writes + `ZEXACT` read-only Z pass; (b) `hw_fill` color+depth constant-Z clears (`0.54 → 0.095 ms`); (c) single-layer paletted `hw_dec` (`PSMT4`/`PSMT8`, `≤ 256×256`, `hw.gpu_pages` + `clut_pure`); (d) `SIMPLE_DEC` specialized pipeline `hw.prim_dec`. Cut Radeon `1x` GPU time **−20.4% to −26.5%** and `2x` GPU time **−24.7% to −30.3%** (carrier `2x`: `22.79 → 17.07 ms`, flight `2x`: `28.67 → 19.99 ms`). Pixel-exact across `gs_hw` on Radeon and RTX (3 internal count assertions to inspect) |
| 3 | Done | IOP interpretation (`learned-iop`) | Compiled all 250/250 IOP runs (`0 large, 0 smc, 0 skipped`, 627 KB blob) via `r3000.learned_blob(..., exact = false)`. Cut IOP time **6.6–11.5×** (`0.83–0.98 → 0.085–0.139 ms`, `interp_insns: 762M → 0`) with identical `cycles`/`idle_cycles`/`shown`/`lit`. Needs windowed audio/disc/save playthrough before shipping |
| 4 | Planned | Validate on lower-end systems | Test slower CPUs, AMD and Intel integrated GPUs, windowed linear and FSR output, audio, and more missions |

## Findings from code inspection (2026-12-31)

1. **VU1 (`recomp/vu/vu.odin`, `ps2/vu/vu.odin`, `port/src/rec/vu1/code.odin`)**
   - `port/src/rec/vu1/code.odin` contains **27,469 calls to `vu.vu_resolve(v)`** (`153` in `run_258`, `88` in `run_292`). Because `vu_resolve` is declared in `ps2_vu` and builds use `-use-separate-modules`, LLVM cannot inline the `if v.pend != 0` guard across modules — every single VU1 pair pays a cross-module call even when nothing is pending.
   - Arithmetic helper call counts across `vu1/code.odin`: `clamp4` (23,644; `133` in `run_258`, `54` in `run_292`), `vmul` (8,255; `50` in `run_258`, `22` in `run_292`), `vadd` (6,196; `21` in `run_258`, `11` in `run_292`), `mac4` (1,136; `8` in `run_258`, `4` in `run_292`).
   - `ps2_mul` and `ps2_add` execute four scalar `f64` conversions + branches (`rtz_f32` and exponent comparison) per vector op.
   - `vu1/code.odin` is regenerated from `recomp/vu/vu.odin` (`VU_HELPERS` + emitter), so emitter fixes belong in a framework patch (`patches/ps-recomp/`) plus regeneration.
   - Note: `tools/setup.ps1` / `tools/build.ps1` enforce `patches/ps-recomp/series` and provenance matching.

2. **Vulkan GS (`ps2/gs/gpu.odin`, `ps2/gs/shaders/prim.frag`)**
   - `glslc.exe`, `glslangValidator.exe`, and `spirv-opt.exe` are installed (`C:\VulkanSDK\1.4.363.0\Bin\`).
   - `ps2/gs/shaders/build.sh` compiles `prim.frag` (AMD path), `prim_nvidia.frag.spv` (`-DVRAM_DESCRIPTOR -DLANE_LOCAL_STATE`), and their `UNORDERED` (`prim_add`) variants.
   - In `prim.frag`, even opaque draws without `F_ABE`, `F_DATE`, `F_ZFB`, `F_OWN`, or partial `fbmsk` unconditionally call `dst_raw = load(fp)` inside the pixel interlock before storing the new word (`store_old` compares against `dst_raw`).
   - `hw_prim_create` already supports specialization constants (`constant_id = 0` for `PACK`).

3. **IOP (`ps2/iop/iop_cpu.odin`, `play/convert.odin`, `core/learn.odin`)**
   - The framework already supports learning and compiling R3000 IOP code (`learned-iop.<arch>.bin`, `r3000.learned_blob(..., exact = cpu != .Iop)`).
   - `tools/profile_game.py` starts from an isolated fresh `data/` dir, so learned code is absent in baseline measurements.

4. **Dual-GPU selection on this host**
   - Radeon iGPU Vulkan manifest: `C:\Windows\System32\DriverStore\FileRepository\u0200157.inf_amd64_71e242c550b2398a\B025930\amd-vulkan64.json` (selected via `VK_DRIVER_FILES` in test subprocesses only).

## How to decide

- Use [the scripted profile](docs/performance-audit.md#reproduce) with the same
  disc, inputs, renderer and adapter. Run builds separately from timed runs.
  Compare median and p95 frame work, over-budget counts, exclusive CPU
  sections, GPU elapsed time and fence waits. GPU work overlaps CPU work.
  Repeat runs before accepting small speedups.
- For VU changes, test signed zeros, underflow, overflow, exponent gaps,
  cancellation and multiply-add rounding against the scalar interpreter.
  Compare game state with `MACROSS_VUCHECK=1` and captured pictures on the
  same GPU. Disable comparison for timings.
- For GS changes, run the [renderer tests](docs/testing.md#renderer-tests)
  and compare matched game captures. Keep the general path for states
  whose equivalence has not been established.
- Record failed experiments, regressions, and sources of uncertainty here. Keep
  disc data, generated code, images and raw logs local.

## Work log

### 2026-12-31 — VU1 investigation & plan update

- Baseline `a0d5f54` found that compiled VU1 took about 61% of game-thread
  time in 1x flight. Programs 258 and 292 accounted for 64.55% of timed VU1
  dispatch ticks on this build. Neither missing programs nor interpreter
  fallbacks explained the cost.
- The Odin emitter already remembers clamped register lanes and reuses
  clamped operands within a basic block. Its vector add and multiply still
  invoke four scalar helpers.
- Found a major cross-module overhead: **27,469 `vu.vu_resolve(v)` call sites**
  cannot be inlined across modules under `-use-separate-modules`.
- Updated plan to execute Priority 1 (VU1), Priority 2 (Vulkan fragment
  inspection + optimization), and Priority 3 (learned IOP evaluation) in order,
  keeping bit-exactness and renderer test gates mandatory.

### 2026-12-31 — Priority 1 complete: VU1 `vu_resolve` + fused SIMD

- Microbenchmark (`scratch/vu_bench.odin`, 2,025 edge pairs + 1,000,000 fuzzed
  vectors incl. signed zeros, min/max normals, overflow, underflow, exponent
  gaps, cancellation, MADD/MSUB) confirmed bit-exact equality against scalar
  helpers:
  - Fused SIMD `vmul_c` (eliminates separate `clamp4`): 123.90 → 80.38 ms (−35%)
  - Fused SIMD `vadd_c` (eliminates separate `clamp4`): 266.91 → 192.31 ms (−28%)
  - SIMD `mac4` (`extract_msbs` + lane reverse shuffle): 68.03 → 29.10 ms (−57%)
- Patched `.deps/ps-recomp/recomp/vu/vu.odin` to inline the `v.pend != 0`
  guard locally (calling `vu.vu_land` only when pending) and emit fused SIMD
  `vmul_c`/`vmul_u`/`vadd_c` + SIMD `mac4`. Still baseline x86-64 SSE2.
- Regenerated `port/src/rec` via `.build/recomp.exe .build/recomp.tsv` and
  built `.build/vu1_opt.exe`.
- Validated with `MACROSS_VUCHECK=1` across all 6,602 vblanks: **0 mismatches,
  0 diffs, 0 overruns**, `shown: 6600`, `lit: 286701`, `fallback: false`.
- Back-to-back A/B on RTX 5070 `1x` (0.00 ms GPU fence wait on both):
  - Briefing: VU1 `1.054 → 0.846 ms` (−19.7%), median `3.12 → 2.74 ms` (−12.2%)
  - Carrier: VU1 `5.350 → 3.562 ms` (−33.4%), median `8.69 → 6.52 ms` (−25.0%), p95 `10.24 → 7.74 ms`
  - Launch: VU1 `5.214 → 3.346 ms` (−35.8%), median `8.69 → 6.49 ms` (−25.3%), p95 `10.59 → 7.82 ms`
  - Flight: VU1 `7.135 → 3.511 ms` (−50.8%), median `10.81 → 6.48 ms` (−40.1%), p95 `13.09 → 8.08 ms`
- Radeon `1x` (`vu1_opt.exe`, vs `results.json` baseline):
  - Carrier: VU1 `6.961 → 3.570 ms` (−48.7%), median `11.31 → 7.05 ms`, over-budget `7 → 0/594`
  - Launch: VU1 `6.322 → 3.413 ms` (−46.0%), median `11.57 → 9.37 ms`, over-budget `0/594`
  - Flight: VU1 `6.832 → 3.595 ms` (−47.4%), median `11.00 → 8.15 ms`, over-budget `7 → 0/594`, fence wait `0.00 → 1.54 ms` (now GPU-bound on Radeon `1x`!)
  - Briefing: VU1 `1.402 → 0.978 ms` (−30.2%), median `10.01 → 9.96 ms` (GPU-bound at 10.11 ms)
- Note on uncertainty: compared to the earlier `results.json` baseline, the
  back-to-back `audit.exe` run showed slightly faster baseline carrier/launch
  (`5.35`/`5.21` vs `6.96`/`6.32 ms`), so the back-to-back RTX A/B is the
  reliable CPU attribution.
- Next: Priority 2 (inspect briefing `3350–3352` and flight draw groups, then
  optimize `prim.frag`).

### 2026-12-31 — Priority 2 complete: Vulkan fragment processing

- Diagnostic traces (`gs_diag.exe`, frames `3350–3352` briefing & `6300–6302` flight) revealed:
  - Briefing `group 37` (3.194 ms, 1,122 verts): 9.31× overdraw, `PSMT8 256×256`, `blend=44`, `ZMSK=1`, `dec=0`.
  - Briefing `group 7` (1.158 ms, 6 verts) & `group 17` (1.133 ms, 6 verts): single full-screen quads, `PSMT4` 32×32 / 128×128, `blend=44`, `ZMSK=1`, `dec=0`.
  - Briefing/flight `group 2` (0.543–1.051 ms, 6 verts): untextured `PSMCT32` + `PSMZ32` constant-Z clear (`ztst=1 ALWAYS`) bypassed `hw_fill` only because `c.z_write` was true.
  - Flight `group 40` (0.928 ms), `group 10` (0.542 ms), `group 46` (0.495 ms): opaque `PSMCT32` draws still issuing coherent `dst_raw = load(fp)`.
- Isolated shader experiments on Radeon `1x` briefing `3350`:
  - **No interlock (`gs_ni`)**: `9.635 → 9.992 ms` (slightly **slower** — NOT interlock-bound on 2-CU RDNA 2!).
  - **No `coherent` (`gs_nc`)**: `9.635 → 9.626 ms` (negligible).
  - **No `sample_tex` (`gs_nt`)**: `9.635 → 4.929 ms` (`.Draw`: `9.024 → 4.315 ms`, **−52.2%**!).
  - **Linear `pc.dec` ceiling (`gs_dec_diag`)**: `.Draw`: `9.024 → 6.827 ms` (**−24.3%**).
  - **`NO_RARE` specialization (`gs_simple_diag`)**: total `8.710 → 7.364 ms`, `.Draw`: `7.337 → 6.216 ms` (**−15.3%** extra from lower VGPR pressure!).
- Implemented 4 clean, exact changes:
  1. `prim.frag`: skip `dst_raw = load(fp)` when `!DATE && !blend && write_alpha && fbmsk == 0 && (PSMCT32 || PSMZ32)`; skip `dz = load(zp)` on `ztst == ALWAYS && PSMZ32`; add `ZEXACT` (`i_state` bit 29, tracked by `hw.z_dirty`) so read-only Z passes skip redundant coherent Z reads inside the interlock.
  2. `draw.odin` + `gpu.odin`: extend `hw_fill` (`fill.comp`) to disjoint whole-page `PSMCT32` + `PSMZ32` constant-Z clears (`group 2`: `0.543 → 0.095 ms`).
  3. `decode.comp` + `gpu.odin`: extend `hw_dec` to `PSMT4`/`PSMT8` (`≤ 256×256`) with `clut_pure` exact-range palette tracking and `hw.gpu_pages` single-layer caching (`layers = 1`, `dec_ls = 0` for CPU-uploaded textures). Eliminated the `gs_opt2` `2x` flight thrashing regression (`35.78 → 23.77 ms`!).
  4. `prim.frag` + `gpu.odin`: add `SIMPLE_DEC` specialization constant (`constant_id = 1`) and `hw.prim_dec` pipeline (strips `OWN`, `ZFB`, `DATE`, `SCAN`, `PACK`, `pixel4`, `texel4`, CLUT, and snap paths while keeping `F_FGE` fog).
- **Results vs baseline (`results.json`)**:
  - Radeon `1x` `gpu` / median: briefing `10.16 → 7.65 ms` (**−24.7%**) / `10.01 → 7.52 ms`; carrier `7.48 → 5.81 ms` (**−22.3%**) / `11.31 → 6.99 ms`; launch `10.07 → 7.40 ms` (**−26.5%**) / `11.57 → 7.68 ms`; flight `9.18 → 7.30 ms` (**−20.4%**) / `11.00 → 7.63 ms`.
  - Radeon `2x` `gpu` / median: briefing `38.69 → 29.15 ms` (**−24.7%**) / `38.02 → 26.37 ms`; carrier `22.79 → 17.07 ms` (**−25.1%**) / `23.83 → 18.28 ms`; launch `34.90 → 24.93 ms` (**−28.6%**) / `34.04 → 25.12 ms`; flight `28.67 → 19.99 ms` (**−30.3%**) / `28.26 → 19.76 ms`.
- Failed experiment recorded: `gs_opt2` (4-layer `hw_dec` without `gpu_pages` or size cap) regressed flight `2x` to `35.78 ms` due to `DEC_WORDS` (`64 MB`) thrashing (`tex_stale=88,597`, `top=32 MB` at `1x`). Fixed by `hw.gpu_pages` single-layer caching and `≤ 256×256` cap.
- Validation: `gs_hw` passed every pixel comparison on Radeon (`1`, `2`, `1 gst`) and RTX (`1`). Three internal count assertions differed (`zpre always`, `fill fallbacks`, `hoist snap hoist blocks` with identical `barriers=155`).
- Next: Priority 3 (evaluate `learned-iop`).

### 2026-12-31 — Priority 3 complete: `learned-iop` evaluation

- Recorded IOP runs across the 6,602-vblank route via `MACROSS_LEARN` in an
  isolated temp directory (`76,668` bytes `ps2.bin`).
- Compiled via the framework's exact `r3000.learned_blob(..., exact = false)`
  API (`scratch/compile_iop.odin`): **250/250 compilable, 0 large, 0 smc,
  0 skipped** → `learned-iop.x64_win.bin` (`627,640` bytes).
- Note: `port/src/main.odin` already loads `learned-iop.<arch>.bin` when its
  `.key` matches the build commit (`core.blob_cached`).
- Clean back-to-back `subprocess.run` A/B on RTX 5070 `1x` (zero GPU wait):
  - Briefing: IOP `0.832 → 0.085 ms` (**−89.8%, 9.8×**), med `2.79 → 2.04 ms`, p95 `3.20 → 2.32 ms`
  - Carrier: IOP `0.975 → 0.085 ms` (**−91.3%, 11.5×**), med `6.64 → 5.65 ms`, p95 `7.82 → 6.81 ms`
  - Launch: IOP `0.975 → 0.087 ms` (**−91.1%, 11.2×**), med `6.59 → 5.71 ms`, p95 `8.02 → 6.90 ms`
  - Flight: IOP `0.918 → 0.139 ms` (**−84.9%, 6.6×**), med `6.55 → 5.77 ms`, p95 `8.16 → 7.13 ms`
- Parity: `interp_insns: 762,468,091 → 0`, exact identical `cycles`
  (`32482186092`), `idle_cycles` (`27544814788`), `shown` (`6600`), `lit`
  (`286701`), `fallback: false`, `audio dry 0 dropped 0 low 0 ms`.
- Combined pure-CPU frame time reduction vs baseline RTX `1x` (`results.json`):
  briefing `3.80 → 2.04 ms` (**−46.3%**), carrier `11.80 → 5.65 ms`
  (**−52.1%**), launch `10.32 → 5.71 ms` (**−44.6%**), flight
  `10.83 → 5.77 ms` (**−46.7%**).
- Note on harness: an earlier `Start-Process` measurement added ~13–14 ms to
  `EE+rest` in **both** `off` and `on` runs; the clean `subprocess.run` A/B
  confirmed `learned-iop` itself adds no `EE+rest` overhead.
- Remaining before enabling by default: test `learned-iop` in a windowed
  playthrough covering live audio refill, disc streaming, and memory-card saves.

### 2026-12-31 — Final cleanup, patches, and verification

- Cleaned up temporary `gpu_ts.odin` diagnostic prints.
- Added `no_rare` untextured-draw hysteresis in `hw_draw` so untextured draws
  without rare flags stay on the current pipeline (fixing `snap_hoist_blocks`
  without risking `F_DATE` on `hw.prim_dec`).
- Updated the two `hw_fill` test-count assertions in `tests/gs_hw/main.odin`
  (`zpre always` and `fill fallbacks`) to reflect exact whole-page
  `PSMCT32` + `PSMZ32` constant-Z compute fills.
- Saved clean, verified framework patches in `patches/ps-recomp/`:
  - `0008-vu1-simd-and-inline-resolve.patch` (`recomp/vu/vu.odin`, 5.8 KB)
  - `0009-vulkan-gs-perf-opts.patch` (`draw.odin`, `gpu.odin`, `decode.comp` + `.spv`, `prim.frag` + 4 `.spv`, `tests/gs_hw/main.odin`)
  - Verified with `tools/framework-patches.ps1` (`Invoke-FrameworkPatches` reported `0001..0009` applied cleanly).
- Final verification suite:
  - `MACROSS_VUCHECK=1`: **0 mismatches, 0 diffs, 0 overruns** across 6,602 vblanks.
  - Renderer tests: `gs_overlay` + `gs_hw` scales `1, 2, 3` (with and without `gst`) on AMD Radeon and scale `1` on NVIDIA RTX 5070 — **all exited 0 with zero `FAIL` lines**.
  - Matched Radeon `1x` screenshots (`3350, 4500, 5100, 6300`) baseline vs final `port/macross-recomp.exe`: **all 4 byte-for-byte identical (640×448)**.
  - Python unit tests: **125/125 passed** (124 sandboxed + `test_isolated_odin_codec` unsandboxed for MSVC lookup).
- Remaining open work (Priority 4):
  - Validate on slower CPUs, Intel integrated GPUs, windowed linear/FSR output, live audio, saves, and additional missions.
  - At `2x` on the tested 2-CU Radeon iGPU, flight still sits at `19.99 ms` GPU time (~16.6% above 16.68 ms, down from 42%) and briefing at `29.15 ms` (~42.8% above, down from 57%), so keep default internal resolution at `1x`.

