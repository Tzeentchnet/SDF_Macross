# Integrated GPU performance audit

On the tested Radeon iGPU, **keep the GS at 1x (640x448)** for now.
At 2x (1280x896) the GPU alone exceeded the 16.68 ms budget for 59.94 Hz
in every measured scene. At 1x the briefing still waited for the GPU, but
flight spent about 61% of its host frame in VU1 graphics microcode on the CPU.
Those two problems need different fixes.

## Frame budget

* To reach 59.94 Hz at 2x, the Radeon would need at least a **42% reduction**
  in mean GPU time in flight and **57%** in the briefing. Both estimates
  leave no allowance for window presentation or spikes. CPU optimizations
  alone cannot recover 2x on this hardware.
* At 1x, the flight p95 left only 3.35 ms on this desktop. A 20% reduction in
  VU1 time would free about 1.37 ms of average game-thread time if the
  remaining work stayed constant. The benefit to frame time depends on
  how much GPU work overlaps it. Test changes on a slower CPU at 1x first.
* For a player report, compare GPU elapsed time with the budget and check
  fence waits in the **same scene**. A long GPU time with sustained fence
  waits favors lowering internal resolution. A short GPU time with high
  VU1 time and few waits favors CPU optimization. A high GST wait instead
  calls for profiling the GS worker.

## First mission measurements

Windows 11, Ryzen 7 9800X3D, 31.1 GiB usable memory. The two adapters were
the integrated AMD Radeon(TM) Graphics (Windows driver 32.0.21042.62) and
an RTX 5070 (32.0.16.2140). Tested on 2026-12-31 against `a91c6f9` with
the profiling instrumentation, pinned ps-recomp `25954f99e2bf`, Odin
dev-2026-12, speed optimization, original Japanese disc and the default
threaded GS. Each row comes from one scripted run per configuration.
These are measurements on a fast desktop CPU. Slower CPUs, memory
configurations and Intel graphics still need direct testing.

Times are milliseconds per frame. Median and p95 measure host frame intervals
less deliberate pacing. VU1, IOP, fence wait and GPU are means. Over counts
work intervals above 1001/60 ms. **GPU time overlaps host work** and belongs
to submissions retired from a three-slot ring. Compare windows, never add
the GPU column to host time or assign a particular GPU spike to the same
host frame.

| Scene | GPU and scale | Median | p95 | VU1 | IOP | Fence wait | GPU | Over |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Briefing | Radeon 1x | 10.01 | 13.20 | 1.40 | 1.09 | 6.23 | 10.16 | 1/891 |
| | Radeon 2x | 38.02 | 51.28 | 1.38 | 1.13 | 34.27 | 38.69 | 890/891 |
| | RTX 1x | 3.80 | 4.70 | 1.39 | 1.00 | 0.00 | 1.37 | 0/891 |
| Carrier | Radeon 1x | 11.30 | 14.17 | 6.96 | 1.22 | 0.00 | 7.48 | 7/594 |
| | Radeon 2x | 23.83 | 25.76 | 6.89 | 1.29 | 11.39 | 22.79 | 592/594 |
| | RTX 1x | 11.79 | 15.12 | 7.21 | 1.33 | 0.00 | 1.05 | 8/594 |
| Launch | Radeon 1x | 11.57 | 14.97 | 6.32 | 1.11 | 1.35 | 10.07 | 0/594 |
| | Radeon 2x | 34.03 | 55.79 | 6.99 | 1.49 | 22.39 | 34.90 | 587/594 |
| | RTX 1x | 10.32 | 12.72 | 6.40 | 1.09 | 0.00 | 1.14 | 1/594 |
| Flight | Radeon 1x | 11.00 | 13.33 | 6.83 | 1.11 | 0.00 | 9.18 | 7/594 |
| | Radeon 2x | 28.26 | 31.65 | 6.29 | 1.62 | 16.27 | 28.67 | 590/594 |
| | RTX 1x | 10.83 | 13.93 | 6.88 | 1.17 | 0.00 | 1.56 | 3/594 |

The scripts pressed Start every 60 presented frames from 150 to 1590, then
Circle from 1650 at the same interval. Local screenshots confirmed the
briefing, carrier, launch and flight. All three runs showed 6,600 frames
in 6,602 vblanks with identical guest cycle and VU1 start counts, no renderer
fallback and no fatal or unimplemented operation reported. This covers part
of one mission.

A second Radeon 1x run with the final timestamp counter handling gave
9.97 ms median in the briefing and 10.17 ms in flight. Flight still had
negligible fence wait, 9.01 ms mean GPU time and 6.47 ms VU1 time. With
GPU queries off, a control run measured 9.98 and 9.52 ms median respectively
and 5.57 ms of VU1 in flight. An earlier control overlapped the test suite
and was discarded. Variation in CPU sections makes it unsafe to attribute
the full difference to query overhead. Repeat runs before accepting a small
speedup.

The windows are presented frames 3001–3900, 4201–4800, 4801–5400 and
6001–6600. The compatibility checker copies the screen back every 300
vblanks. With two blank vblanks at boot the cost lands in interval 299
modulo 300. We omit that interval and the next two while the queue refills.
The report retains the unfiltered over-budget count and uses all starts in
each 300-frame VU1 window. Other stalls stay in the data, including a
1.18 s host scheduling gap in the RTX carrier run. Use the median and p95
for comparisons. Sections measure elapsed time on the game thread and can
include preemption. GS worker time overlaps that thread too.

These runs are unpaced, headless and draw every frame. They include Vulkan
GS rendering and scanout. They omit the swapchain, output scaling/FSR,
audio device, physical input and localization. They measure throughput and
headroom. They cannot establish displayed FPS, input latency or audio quality.

## Where to optimize

1. **CPU on lower-end machines.** In Radeon 1x flight, 6.83 ms went to VU1
   out of 11.22 ms of host work. About 2.26 ms remained in EE and other
   unclassified work, 1.11 in IOP, 0.41 in VIF transfers and 0.45 in GIF.
   The game thread waited just 0.08 ms for the GS worker. The RTX reduced
   GPU time by 7.62 ms while median host time changed by only 0.17 ms.
   Flight had 2,354,910 compiled VU1 starts and zero interpreted starts.
   A start can still fall back inside a program. A separate RTX 1x diagnostic
   build reported zero EE/VU instruction fallbacks, zero interpreted VU1
   pairs and no missing EE function calls across this route.

   **Start with programs 258 and 292.** They took 46.42% and 18.13% of all
   timed compiled VU1 execution, followed by 129 at 9.00% and 294 at 8.33%.
   These are inclusive tick shares across the whole route, including any GIF
   work inside a dispatch. They are not shares of frame time. Program indices
   depend on the build. Here 258 starts at 0x14f8 (134 pairs, 6,522,603 runs)
   and 292 at 0x1748 (80 pairs, 2,908,801 runs). The 112-pair program 294
   starts at the same address as 292, so a PC alone cannot identify the code.

   VU1 runs synchronously in `ps2/vu/vu.odin` (`vu1_start`, `micro_exec`).
   Both hot routines contain repeated `clamp4`, `vmul`, `vadd` and
   `vu_resolve` operations. First sample those generated routines to
   distinguish vector arithmetic from pipeline checks. Test eliminating
   redundant clamps where the generator can prove lanes already clamped,
   then compare exact SIMD implementations of the truncating multiply.
   Change the emitter in `recomp/vu/vu.odin` and regenerate from disc.
   Preserve PS2 rounding, flags, delayed branches, Q/P timing and
   XGKICK packet ordering. Validate against `MACROSS_VUCHECK=1` and compare
   pictures before benchmarking without comparison enabled. With about
   3,925 starts per flight frame, a GPU dispatch and readback per start
   would add synchronization to this path. Only consider a batched GPU
   implementation for independent runs with proven memory dependencies.

2. **GPU for resolution scaling.** At 2x the GS allocates four local-memory
   sample layers, quadruples scanout pixels and shades more fragments.
   See `ps2/gs/gpu.odin` (`hw_init`, `hw_draw`, `hw_frame`) and
   `ps2/gs/shaders/prim.frag`. The fragment shader emulates GS pixel rules
   with ordered access to color and depth. The scaling and fence waits
   implicate GPU work. These counters cannot distinguish memory bandwidth,
   shader execution and interlock contention.

   On Radeon 1x in the briefing, detailed timestamps for GS frames
   3350–3352 attributed 9.53–9.68 ms of 10.04–10.20 ms to draw groups
   (about 95%). Upload, palette and scanout groups took about 0.25, 0.14
   and 0.12 ms respectively. All three frames had a 1,122-vertex group at
   3.20 ms and a six-vertex group above 1.13 ms. Inspect the render states
   and pixel coverage of those groups first. The timestamps assign
   overlapping work to the last group to finish.

   Prioritize reducing overdraw and redundant destination reads in common
   opaque draws. Check whether a state can skip the old color load for
   full-word frame stores with no blending, destination alpha test, masked
   bits, frame feedback or depth alias. Keep the ordered path elsewhere.
   Validate with the [renderer tests](testing.md#renderer-tests) and matched
   captures. A smaller intermediate scale would need renderer
   work because the existing sample layers assume an integer scale.

3. **IOP and remaining CPU work.** The R3000 IOP executes modules through
   `ps2/iop/thread.odin` and `psx/cpu`. Prototype the framework's learned IOP
   code path on a copy of the player's data, then check audio refill order,
   disc streaming and save behavior. Its entire measured flight section is
   only about 1.1 ms here. The compatibility interpreter count combines IOP
   and EE work. It cannot justify rewriting the EE or treating every
   interpreter entry as an uncompiled game function.

## Reproduce

Run [setup from source](installation.md#from-source) again after changing
the patch series. Then run from the repository root, one profile at a time.

```powershell
python tools/profile_game.py --scale 1
python tools/profile_game.py --scale 2
python tools/profile_game.py --scale 1 --no-timestamps
python tools/profile_game.py --scale 1 --passes 3350
```

The tool uses a temporary copy of the executable and SDL, the image named by
`local.tsv` and fresh player data. It clears inherited `MACROSS_*` overrides
for the child. It prints JSON and keeps the raw log under `.build/profiles`.
Use `--read <log>` to summarize it again. Check the device and scale in each
report. Raw logs can include local paths. On this dual-GPU PC we set
`VK_DRIVER_FILES` in the test process
to the installed Radeon Vulkan driver manifest for AMD runs and used the
default adapter for RTX. Leave the system driver configuration alone.

- `MACROSS_STATS=4` keeps full headless draws and prints `stats: self`
  per frame with nested times removed. Standard 300-frame summaries remain
  inclusive. Uppercase `GPU` is host time in slot reuse and image acquisition,
  `GST` is host time waiting for the GS worker.
- `MACROSS_GPU_TS=-2` uses two Vulkan timestamps per submission. Lowercase
  `gpu` is queue elapsed time per host interval, `fence` is host slot wait
  within `GPU`. A host-only run leaves the device metrics absent.
  `--passes N` instead requests the framework's detailed group trace for
  three frames. This adds many timestamps. Use it for ranking and read the
  `gpu_ts` lines in the log.
- `MACROSS_VU1_STATS=1` counts compiled and interpreted starts. A range
  check miss can simply mean that a different compiled variant matched.
  For program timings and instruction fallbacks, build a separate diagnostic
  executable after setup. The extra counters perturb timing. Use this run
  only to rank work.

```powershell
$pin = (Get-Content recomp.lock.json -Raw | ConvertFrom-Json).framework.commit
& .tools\dev-2026-12\dist\odin.exe build port/src -collection:ps=.deps/ps-recomp `
    "-define:COMMIT=$pin" -define:ENV_PREFIX=MACROSS_ -define:FALLBACK_COUNT=true `
    -use-separate-modules -o:speed -out:.build/counters.exe
python tools/profile_game.py --exe .build/counters.exe
```
