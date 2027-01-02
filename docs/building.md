# Building and releases

[Install from source](installation.md#from-source) first. The commands below
run from PowerShell in the repository root.

## What setup writes

Generated and downloaded files are kept under ignored paths:

- `.deps\` - pinned dependency checkouts
- `.tools\` - Odin and other local tools
- `.build\` - generated configuration and analysis output
- `.local\` - local runtime data and patched images
- `port\src\rec\` - generated native source
- `port\macross-recomp.exe` - native executable
- `local.tsv` - local disc and runtime paths
- `localization\multilingual-mt\languages\<tag>\files\` - translated
  [menu pictures and title cards](localization-tools.md#pictures-of-the-included-languages),
  listed in `localization\multilingual-mt\ui-files.json`

After the disc is verified, setup skips the build when the last one was made
from the same inputs: the framework pin and patch series, the recompiler
configuration, `setup.ps1`, the port's sources, the disc image and any VU1
capture (recorded in `.build\build.stamp`). Pass `-Force` to rebuild anyway.

The pictures are checked at each setup, also when the build is skipped, and made
again if what they are made from changed. `-SkipPictures` leaves them as they
are, and so does `-RecompileOnly`. Neither deletes them.

`.build\build.inputs` lists the release files that the build and the pictures
come from. `SDF_Macross.exe` runs setup again when one of them changed.

To regenerate source without linking the final executable:

```powershell
.\tools\setup.ps1 -Image "F:\path\to\Macross.iso" -RecompileOnly
```

## Rebuild after a change

For port-source edits after setup, rebuild using the existing generated code:

```powershell
.\tools\build.ps1
# Or use -Fast for a minimally optimized debug build.
```

The incremental build checks generated-source provenance against the locked
framework, patch series, recompiler configuration, and generated files.
Recorded mismatches fail the build. Legacy output without provenance is
accepted with a warning, not proven current; a missing generated
configuration also produces a warning. Rerun full setup after changing the
image, framework, patch series, or recompilation configuration, and to
replace legacy output with verified provenance.

After pulling a framework-pin update, remove only the ignored
`.deps\ps-recomp` checkout before rerunning setup so it clones the newly
locked commit. Generated game source and runtime data are stored elsewhere.

## VU1 microcode

The game uploads VU1 graphics microprograms at runtime which are not present in
the ELF's `.vutext`. An uncompiled program remains correct but runs in the
slower interpreter. Setup compiles the microcode stored in the executable
ahead of time: [`tools/vu1_static.py`](../tools/vu1_static.py) finds the VIF
`MPG` packets that start at VU assembler symbols, rebuilds the micro-memory
images the game loads (the resident renderer, with each effect set loaded over
it), and lists their entry points from symbols, branch targets, program ends
and `IADDIU` jump constants. It writes `.build\vu1-capture.bin`, followed by
any `-Vu1Capture` file, for the recompiler. On the first- and second-mission
routes this reproduces all three captured images byte for byte and every
captured entry (375 programs instead of 81). If extraction fails, setup
warns and uses the `-Vu1Capture` file alone.

### Capture more programs

`SDF_Macross.exe` does this automatically for players: each start sets
`MACROSS_VU_CAPTURE=miss` and `MACROSS_VU1_CAPTURE=<data>\vu1-capture.bin`
(unless you set `MACROSS_VU1_CAPTURE` yourself, or set `MACROSS_VU_CAPTURE`
to something other than `miss`), passes that file to setup with
`-Vu1Capture`, and rebuilds before playing whenever the capture has grown
since the last build (`<data>\vu1-capture.built` holds the size it was built
from). If a build with the capture fails, it builds without it.

To capture programs from the missions you play yourself, then compile them
into a local release:

```powershell
$env:MACROSS_VU_CAPTURE = "1"
$env:MACROSS_VU1_CAPTURE = Join-Path $PWD ".local\vu1-capture.bin"
.\port\macross-recomp.exe --play
Remove-Item Env:\MACROSS_VU_CAPTURE, Env:\MACROSS_VU1_CAPTURE

.\tools\setup.ps1 `
  -Image "F:\path\to\Macross.iso" `
  -Vu1Capture ".local\vu1-capture.bin"
```

Close the game after visiting the scenes to capture. `VU_CAPTURE=1`
intentionally interprets every visited program while recording it. After
rebuilding, use `VU_CAPTURE=miss` with the same capture path to run known
programs as compiled code and append only newly encountered programs. Do not
run concurrent capture sessions against one file.

The capture contains code derived from the player's disc, remains ignored
under `.local\`, and must not be committed or redistributed. Re-run setup
after extending it so the newly seen programs are included. Unknown programs
still fall back to the interpreter, so one route's converged capture is not
evidence of full-game coverage.

## Package a release

Package a release from a committed tree, then attach the zip to the GitHub
release tagged with the same version:

```powershell
.\tools\package.ps1 -Version 0.1.0
# .build\release\SDF_Macross-v0.1.0-Windows-x64.zip
```

The zip contains `SDF_Macross.exe`, `recomplauncher.json` and the project's
sources and scripts, never game files or generated code.
