# Options, command line and logs

## Options

[The settings menu](settings.md) explains every option, with pictures. You can
change them in three places, which share the same saved settings:

- in the menu over the running game: **Escape**, or **Start** and **Select**
  held together on a controller
- in the options window that `port\macross-recomp.exe` opens before the game
- in the game's settings in RecompLauncher, where that window does not open

The game's windows open larger on a scaled display, as far as they fit, and
always draw at the monitor's own resolution. Changed options are saved in the
[data directory](#data-directory). [Settings and
migration](localization.md#settings-and-migration) gives the order in which
settings files and environment variables apply.

Measured performance, the Vulkan speckle fix, adaptive-audio behavior, and what
DLSS and frame generation still need are documented in
[Rendering and presentation](engine.md#rendering-and-presentation).

## The game's command line

```powershell
.\port\macross-recomp.exe --play        # start directly, with the saved options
.\port\macross-recomp.exe --launcher    # open the options window even if turned off
```

For one run, `--game <image>` plays a disc image other than the one setup
recorded, and `--set NAME=VALUE` overrides one saved option (`SW`, `SCALE`,
`UPSCALER`, `SHARPNESS`, `ASPECT`, `LOC`, `LANG`, `SYSTEM_EN`, `SUBTITLES`,
`FULLSCREEN` or `LAUNCHER`) the way its `MACROSS_` environment variable would.
Neither changes the saved options:

```powershell
.\port\macross-recomp.exe --play --set SCALE=2 --set FULLSCREEN=1
```

`--export-strings <file.csv>` writes the disc's text table and exits. See
[Export the Japanese text](localization-tools.md#export-the-japanese-text).

[`tools\run.ps1`](../tools/run.ps1) bypasses the options window by default and
overrides saved rendering options for that run. `-Scale` takes 1 through 8 and
`-Upscaler` takes `Linear`, `FSR1` or `FSR3`, which is
[an experiment](engine.md#fsr-3):

```powershell
# Measured full-speed path at native internal resolution
.\tools\run.ps1 -Renderer Vulkan -Scale 1 -Upscaler FSR1

# Software compatibility fallback
.\tools\run.ps1 -Renderer Software

# Show the options window instead of starting immediately
.\tools\run.ps1 -Launcher
```

A bounded compatibility run is useful for automation:

```powershell
.\tools\run.ps1 -Headless -Frames 600
```

Headless compatibility runs bypass the options window and saved player
settings. Inspect runtime output for the selected renderer, presented-frame
count, fallback state, and fatal errors. For automated assertions, use the
[end-to-end smoke test](testing.md#end-to-end-windows-smoke-test).

## SDF_Macross.exe

`SDF_Macross.exe`, built from [app/main.odin](../app/main.odin), is the one
program players start. It runs `tools\setup.ps1` when the game is not built
yet, or was built from an older release, then starts
`port\macross-recomp.exe` with the same options:

```powershell
.\SDF_Macross.exe --game "F:\path\to\Macross.iso"     # build if needed, then play
.\SDF_Macross.exe --prepare --game "F:\path\to\Macross.iso" [--data <dir>] [--force]
```

`--prepare` only builds (or reports `Already built`) and exits with setup's
code.

It also records graphics microcode that was not compiled yet while you play,
and builds it in at the next start. See
[VU1 microcode](building.md#vu1-microcode).

### Data directory

Settings, memory cards and logs go in `<data>`: `--data`, else
`RECOMPLAUNCHER_DATA`, else the data directory in `local.tsv`, else
`.local\runtime`. RecompLauncher uses its `recompdata` folder inside the
install.

### RecompLauncher

RecompLauncher reads [recomplauncher.json](../recomplauncher.json) from the
release zip. The player picks their disc image, the launcher checks it and runs
`SDF_Macross.exe --prepare` as its setup step, then starts
`SDF_Macross.exe --play`.

Its settings page edits `<data>\settings.json`. When that file exists the game
reads and saves its options there (as `software`, `scale`, `upscaler`,
`sharpness`, `aspect`, `loc`, `lang`, `system_english`, `subtitles`,
`fullscreen` and `launcher`) instead of `settings.tsv`. In the launcher's Big
Picture mode the game starts fullscreen.

## Logs

`SDF_Macross.exe` writes everything setup and the game print to
`<data>\logs\setup-<time>.log` and `game-<time>.log`, keeping the newest five
of each. A game log is enough to look into a problem without asking for more.
Besides what the runtime prints, it has:

| Line | What it says |
|---|---|
| `app:` | The release and its commit, when the run started and ended, and whether it crashed |
| `game:` | The build (its stamp, date and ps-recomp commit) and the disc image's file name |
| `pc:` | Windows version, processor, memory, and each graphics card with its driver |
| `settings:` | Every option and where its value comes from, and any other `MACROSS_*` variables set |
| `graphics:` | The graphics device and driver in use, V-Sync and the frame limiter |
| `display:` | The window, the monitor's resolution and refresh rate, and its display scaling |
| `setting changed:` | Options changed in the options window or in the game's menu, and F11 while playing |
| `slow frame:` | Each frame over 100 ms (up to ten a minute): what took the time, and what else happened, such as the window being moved |
| `perf:` | Frame times each minute and for the whole run at exit. `work` is a frame without the wait that keeps the game at 59.94 fps |

The game has no V-Sync or frame limiter option; the log states what it does.
Logs stay on the PC. They name graphics drivers and the disc image's file
name, but none of these lines has a folder path. Setup logs do.
