# Manual installation

[RecompLauncher](../README.md#install-with-recomplauncher) does all of this for
you. Use this page to install the game without it, from a release or from
source.

## Requirements

- Windows 10 or Windows 11, x86-64
- PowerShell
- [Python 3](https://www.python.org/downloads/), with **Add python.exe to
  PATH** ticked in its installer
- [Git](https://git-scm.com/download/win)
- A Vulkan 1.3-capable GPU and current graphics driver
- A legally obtained [matching disc image](#supported-disc)
- Internet access during the first setup, to fetch the pinned framework and
  Odin toolchain
- About 9 GB of free memory while the game is built

## From a release

1. Download `SDF_Macross-v<version>-Windows-x64.zip` from
   [Releases](https://github.com/Tzeentchnet/SDF_Macross/releases) and unzip
   it.
2. Drop your disc image on `SDF_Macross.exe`. The first start translates the
   menu pictures and title cards and builds the game, which takes a few minutes.
3. Double-click `SDF_Macross.exe` from then on.

To update, unzip the new release over the old one. The next start builds the
game again if the release changed it.

Settings, memory cards and logs are kept in `.local\runtime` in the same
folder. See [Options, command line and logs](running.md).

## From source

Clone this repository, then run setup from PowerShell in its root:

```powershell
.\tools\setup.ps1 `
  -Image "F:\Recomp_GameSource\Chou Jikuu Yousai Macross (Japan).iso" `
  -ExactDisc
```

`-ExactDisc` checks the complete image SHA-256. Without it, setup still
validates disc size and structure, the boot target, and the executable's size,
format, and SHA-1.

On first installation, setup downloads Odin `dev-2026-12` and verifies the
archive SHA-256. It uses the framework commit in
[recomp.lock.json](../recomp.lock.json), applies the ordered
[framework patch series](../patches/ps-recomp/series), builds the recompiler,
generates native source, and builds the port. Existing tool installations are
reused.

Setup also makes the translated
[menu pictures and title cards](localization-tools.md#pictures-of-the-included-languages)
of the nine included languages from your disc image, about 50 MB in
`localization\multilingual-mt\languages`. If that fails, it says so and goes
on, and those pictures stay Japanese. Add `-SkipPictures` to leave them out.

Then start the game:

```powershell
.\port\macross-recomp.exe
```

[Building and releases](building.md) covers rebuilding after a change and what
setup writes where.

## Supported disc

Only this image is currently supported:

| Property | Value |
|---|---|
| Title | Chou Jikuu Yousai Macross (Japan) |
| Serial | `SLPM-65405` |
| Image size | `1,230,897,152` bytes |
| Image SHA-256 | `221e4137cc1b197b262c58604143d92d2fdb3dd82d6b464870c6bbf1c68a27df` |
| Main executable | `SLPM_654.05` |
| Executable SHA-1 | `84ff167ee9612966e5027beabb7b920e7cf18920` |
| Executable SHA-256 | `5e51cf5ecb8f344ccab90f7d99df04ff050fadba025579e4369c4abe0ebe75a1` |

To see your image's SHA-256:

```powershell
Get-FileHash "F:\path\to\Macross.iso"
```

The same region and revision are required because static recompilation depends
on exact code addresses and function boundaries. An image with a changed
executable requires an explicit trust flag
([External patched-image workflow](patched-image.md)). Without `-ExactDisc`,
changes elsewhere in a structurally valid image are not authenticated.
