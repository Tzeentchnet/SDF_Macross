# Chou Jikuu Yousai Macross PC Recomp

<a href="https://recomplauncher.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://recomplauncher.com/assets/press/launcher/badge-light.svg"><img alt="Get it on RecompLauncher" src="https://recomplauncher.com/assets/press/launcher/badge-dark.svg" height="48"></picture></a>

Play the Japanese PlayStation 2 game **Chou Jikuu Yousai Macross**
(`SLPM-65405`) as a native Windows program. Your PC recompiles the game from
your own disc image, using the
[`ps-recomp` framework](docs/framework-selection.md) and its Vulkan renderer.
No game files are included here.

Note that the whole game has not been confirmed to
work. See [Current status](docs/status.md).

## Install with RecompLauncher

You need:

- Windows 10 or 11, 64-bit
- Graphics with a current driver that supports Vulkan 1.3. Graphics built into
  the processor can be enough ([Speed](#speed)).
- [Python 3](https://www.python.org/downloads/) (tick **Add python.exe to
  PATH** in its installer) and [Git](https://git-scm.com/download/win), which
  building the game uses
- Your own disc image (`.iso`) of the Japanese release. Other regions and
  revisions do not work ([check yours](docs/installation.md#supported-disc)).

Then:

1. Install [RecompLauncher](https://recomplauncher.com/get) and open it.
2. Find **Chou Jikuu Yousai Macross**
   ([its page](https://recomplauncher.com/game/sdf-macross)) and press
   **Install**.
3. Choose your disc image and press **Set Up**. This downloads the build tools
   and builds the game, which takes a few minutes.
4. Press **Play**.

RecompLauncher also installs new versions. The
[release notes](https://github.com/Tzeentchnet/SDF_Macross/releases) say what
each one changes. To do without RecompLauncher, see
[Manual installation](docs/installation.md).

## Playing

Resolution, upscaling, 16:9, fullscreen and language are in the game's
settings in RecompLauncher. While you play, **Escape** opens the same settings
over the game, and so do **Start** and **Select** held together on a controller.
[The settings menu](docs/settings.md) explains each setting, with pictures.

![The settings menu over the game](docs/images/ui/game-menu.png)

Some starts take a few minutes: the game is built again after an update, or to
speed up graphics code it met for the first time while you played.

If something goes wrong, the **Logs** button under the settings opens the logs
of the last runs. Include the newest one when you
[report a problem](https://github.com/Tzeentchnet/SDF_Macross/issues). Logs can
contain folder paths, so look through them before you post them.

### Speed

The game is meant to run at 59.94 frames per second, as on the PlayStation 2.
When your PC cannot keep up, the game and its sound slow down. If that happens,
[choose a lower render preset](docs/settings.md#which-picture-settings-to-choose).

Two graphics chips have been measured with v0.1.7, in the first mission and with
a fast processor:

| Graphics | Full speed at |
|---|---|
| AMD Radeon built into a Ryzen 7 9800X3D | 1x (**Performance**, the default), not 2x |
| GeForce RTX 5070 | 1x and 4x |

## Languages

The game can show its text in English or
[eight other languages](docs/localization.md#included-mods), with captions for
radio lines, without changing your disc image. No native speaker has reviewed
the translations yet, so expect mistakes. You can correct lines or add a
language yourself: [Translate the game yourself](docs/translating.md) shows how.

![The same tutorial briefing line in all nine languages](docs/images/localization-briefing.png)

The same tutorial briefing line in all nine languages. Many other lines are
still rough.

## Documentation

For players:

- [Manual installation](docs/installation.md)
- [The settings menu](docs/settings.md)
- [Options, command line and logs](docs/running.md)
- [Current status](docs/status.md)
- [Translate the game yourself](docs/translating.md)
- [How localization works](docs/localization.md)

For developers:

- [Building and releases](docs/building.md)
- [Testing](docs/testing.md)
- [Integrated GPU performance audit and profiling](docs/performance-audit.md)
- [Localization tools](docs/localization-tools.md)
- [Analysis tools](docs/analysis-tools.md)
- [Engine findings](docs/engine.md)
- [File formats and Blender-importer notes](docs/file-formats.md)
- [Recompilation issues](docs/recomp-issues.md)
- [Framework selection](docs/framework-selection.md)
- [External patched-image workflow](docs/patched-image.md)
- [Research sources](docs/sources.md)
- [Completed work](docs/completed-work.md)
- [Remaining work](docs/TODO.md)

## Acknowledgements

Thank you to everyone who has improved this project with a pull request:

- [ivoefcarvalho-netizen](https://github.com/ivoefcarvalho-netizen): European
  Portuguese translation
  ([#1](https://github.com/Tzeentchnet/SDF_Macross/pull/1))

## Legal

You must supply your own copy of the game. Do not share the disc image, files
extracted from it, or the code generated from it. This project's code is under
the [GPL-3.0](LICENSE). [Legal and repository boundaries](docs/legal.md) has
the details.
