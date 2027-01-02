# Localization

The game can show its text in another language, with letters and pictures to
match, without changing your disc image or rebuilding anything.

| You want to | Read |
|---|---|
| Play in one of the included languages | [The settings menu](settings.md#text-language): choose a **Text language** |
| Correct lines, or add a language | [Translate the game yourself](translating.md), step by step with screenshots |
| Use the scripts: text export, checks, fonts, machine drafts, title cards and menu pictures | [Localization tools](localization-tools.md) |
| Know how the game loads a translation | This page |

This works with the original Japanese release, `SLPM-65405`, only. Before it
uses a translation, radio subtitles or the text export, the game checks that
its executable is the original:

```text
SHA-256 5e51cf5ecb8f344ccab90f7d99df04ff050fadba025579e4369c4abe0ebe75a1
```

A disc image that was patched with a translation fails this check, even if it
was set up with `-AllowPatchedImage`. Turn these options off to play one. The
[external patched-image workflow](patched-image.md) describes such images; you
don't need it for anything on this page.

## Included mods

Each folder in `localization\` is a mod: a translation, or a set of
replacement files.

| Mod | Contents |
|---|---|
| `multilingual-mt` | The included translations: English, Spanish (Mexico), Portuguese (Brazil), Portuguese (Portugal), Chinese (Simplified), French, German, Hungarian and Ukrainian |
| `en-system` | 47 system messages in English: memory card, installation, calibration and dialog buttons. The **English system messages** option puts them on top of any text language |
| `en-fan` | Empty. It is for an [external fan translation](localization-tools.md#import-external) that you import yourself, because it has no license that allows including it |

No native speaker has reviewed any of the nine languages, so expect mistakes.

- They started as machine drafts from the Japanese. European Portuguese is an
  AI translation from
  [pull request #1](https://github.com/Tzeentchnet/SDF_Macross/pull/1).
- In Mexican Spanish, Brazilian Portuguese, French, German, Hungarian and
  Ukrainian, the story, briefings, scenes and radio lines have since been
  rewritten against the Japanese, with AI help.
- In Chinese that is done for the radio lines only. Its story and briefings
  are still poor.
- Orders during missions, objectives and menu notes are the roughest part in
  most languages.

The main menu, the stage selection with its summaries, the stage title cards,
the memory-card screen and the yes/no prompts are pictures. Setup
[redraws them](localization-tools.md#pictures-of-the-included-languages)
for all nine languages from your own disc image.

Some pictures are [not translated yet](TODO.md#6-translation) and still Japanese
in every language: unit descriptions, the free-battle note under Coloring, the
stage names in the records, and the button labels and two notes in the options.

## Settings and migration

[The settings menu](settings.md) explains what each option does, and
[the game's command line](running.md#the-games-command-line) how to override
one for a single run. The game looks for each option in this order and takes
the first value it finds:

1. `--set NAME=VALUE`, or a `MACROSS_` environment variable, even an empty
   one;
2. the player's own file in the [data directory](running.md#data-directory):
   `settings.json` if it exists, as RecompLauncher makes it, otherwise
   `settings.tsv`;
3. `settings.tsv` in the game's folder, which comes with the release;
4. the framework's global settings; and
5. the built-in default.

| `settings.tsv` | `settings.json` | Value |
|---|---|---|
| `LOC` | `loc` | The mod's folder name, or empty for the disc's text |
| `LANG` | `lang` | The column of its `strings.csv` |
| `SYSTEM_EN` | `system_english` | English system messages |
| `SUBTITLES` | `subtitles` | Radio subtitles |

The rest are the options for the picture and the window: `SW`, `SCALE`,
`UPSCALER`, `SHARPNESS`, `ASPECT`, `FULLSCREEN` and `LAUNCHER`.

The options window saves only what the player changes, and leaves other rows
of the file as they are. An option set for one run wins over what is saved.
Headless compatibility runs ignore saved settings.

## Subtitles

Most radio lines have text on the disc that the game never shows, because it
marks them as voice only. **Radio subtitles** changes that mark, byte 2 of the
line's record ID, from ASCII `0` to `1`, if the original text is Japanese
prose. Lines marked `1`, `2` or `3` stay as they are; what `2` and `3` do is
not fully known. How the added captions look has not been checked in every
mission.

The external image patcher has a subtitle patch of its own, which enables
1,811 lines. That number does not describe this option.

## Files of a mod

```text
localization\<mod>\mod.tsv
localization\<mod>\strings.csv
localization\<mod>\languages\<tag>\font.bin
localization\<mod>\languages\<tag>\files\...
localization\<mod>\files\...
```

`multilingual-mt` also has `ui.tsv`, `languages\<tag>\ui.bin` and
`ui-files.json`. Setup uses them to make the files under `files`; the game does
not read them. Their format is described in `build_ui_pack` of
[tools/loc_art.py](../tools/loc_art.py).

A mod needs `strings.csv`, `files`, or both. The rest is optional. Folders
whose name starts with `_` or `.` are ignored.

### mod.tsv

One setting per row, as UTF-8 with a Tab between name and value. Rows that
start with `#` are comments.

| Row | Meaning |
|---|---|
| `name` | The name in the options window. Without it, the folder's name |
| `author`, `description` | Shown below the options while the mod is chosen |
| `include` | Mods to load first, separated by commas |
| `language.<tag>` | The name of one column, for a table with several: `language.es-MX`, then `Spanish (Mexico)` |
| `ascii_punctuation` | `1`, the default, turns typographic quotes, dashes and the like into plain ones. `0` leaves them |

Use plain letters in names, because the options window has no others. A mod
with several languages appears once for each, with the tag in front:
`[fr] French`. A `language.` row for a column that does not exist is an error.

Included mods load in the order given, then the mod itself. A filled cell
replaces an earlier one; an empty cell does not. An included mod without the
chosen language is skipped. A missing mod, or two that include each other, is
an error. The English system messages load last.

### strings.csv

UTF-8 with commas: a `key` column, and one column for each language, named with
a [BCP-47 tag](https://en.wikipedia.org/wiki/IETF_language_tag) such as `en` or
`pt-BR`. Keys are `tNN.IIII` for a row of one of the game's 11 text tables, or
`exe.AAAAAAAA` for one of 109 system messages in the executable. The game
ignores the columns `offset`, `speaker`, `caption`, `voice`, `shared`,
`max_bytes`, `notes` and `context`, and does not offer `ja` as a language.

An empty or missing row shows the disc's text. A malformed or repeated key
rejects the table, and the game does not start.

System messages stay inside the space they have in the executable, and must
keep the original's `%` codes in the same order. One that does not is left as
on the disc, with a line in the log. Rows `t06.0017` to `t06.0023` are the
names under which the game finds its saves. Leave them empty.

### font.bin

The game's text is Shift-JIS, and its font has no accented Latin letters and
draws Cyrillic as wide as Japanese. A font pack gives such letters unused
codes, and their pictures. A letter that is neither in the font nor in a pack
shows as `?`, and the log counts them.

The packs of a mod and of the mods it includes load together. If two give the
same letter different codes, the game does not start.

The format, version 1, is little-endian: the 8 bytes `MCFNT1\0\0`, a `u32`
number of records, then for each a `u32` Unicode code point, a `u16` game
code, a `u16` that is zero, and 512 bytes of picture (32 by 32 pixels, 4 bits
each, of which the game draws the upper left 20 by 20). Narrow letters use the
single bytes `80`, `A0`, `A2` to `DF` and `FD` to `FF`. Wide ones use the
Shift-JIS lead bytes `85`, `86`, `EB`, `EC`, `EF` and `F0` to `F9`, with the
usual second bytes.

### Replacement files

A file directly in `files` replaces the file of that name on the disc. A
folder in `files`, such as `JPN.CVM`, stands for a container on the disc, and
each file in it replaces the file of that name at the top level of the
container. Upper and lower case don't matter. Folders inside a container are
not supported. `languages\<tag>\files` works the same way for one language, and
wins over `files`.

- A file directly on the disc must keep its size. One in a container may grow
  if there is free space in or right after the container. The space of other
  files that had to move counts as free.
- It takes an `.iso` with sectors of 2,048 bytes.
- The game checks the disc's structure, every name and all sizes before it
  uses any file. If one does not fit, it uses none.
- The disc image is only read. Don't change the replacement files while the
  game runs.

## What may be shared

`strings.csv`, `mod.tsv`, `ui.tsv`, and font packs and `ui.bin` files made from
a font that allows it can be shared. The Japanese export, imported fan text, and every file under `files`
hold other people's work and stay on your PC. The included packs are drawn
from Noto Sans and Noto Sans SC, whose licenses are in
[NotoSans-OFL.txt](../localization/multilingual-mt/NotoSans-OFL.txt) and
[NotoSansSC-OFL.txt](../localization/multilingual-mt/NotoSansSC-OFL.txt). See
[Legal and repository boundaries](legal.md).

The automated checks of all this are in [Testing](testing.md). They do not
prove that every screen looks right.
