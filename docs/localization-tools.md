# Localization tools

Reference for the scripts that work with the game's text, letters and
pictures. To correct a few lines or start a new language, follow
[Translate the game yourself](translating.md) first; it uses only two of these
commands. How the game reads the results is in [Localization](localization.md).

| Task | Command |
|---|---|
| [Get the Japanese text from your disc](#export-the-japanese-text) | `macross-recomp.exe --export-strings` |
| [Look for mistakes in a table](#check) | `loc_csv.py check` |
| [Give the game letters it does not have](#font) | `loc_csv.py font` |
| [Put several tables side by side](#merge-and-strip) | `loc_csv.py merge` |
| [Remove the Japanese before sharing](#merge-and-strip) | `loc_csv.py strip` |
| [Bring in the external fan translation](#import-external) | `loc_csv.py import-external` |
| [Draft a language with a local model](#draft-a-language-by-machine) | `loc_mt.py strings`, `loc_mt.py titles` |
| [Redraw the stage title cards](#stage-title-cards) | `loc_art.py extract`, `loc_art.py render` |
| [Redraw menus and the memory-card screen](#menu-pictures) | `loc_art.py render-ui` |
| [Change a picture of an included language](#pictures-of-the-included-languages) | `loc_art.py pack-ui`, `loc_art.py install-ui` |

Run everything from the game's folder, in PowerShell. The scripts need Python
3; `font` and all of `loc_art.py` but `install-ui` also need Pillow
(`python -m pip install Pillow`).
Each one lists all its options with `--help`.

## What must stay private

The Japanese text, and every picture file that `loc_art.py` reads or writes,
is the publisher's work. Only the `ui.bin` files of `pack-ui` are not: they
hold nothing but the drawn words. Keep the rest on your PC. Git ignores
`localization\_base\strings.csv`, `localization\en-fan\strings.csv`,
`localization\multilingual-mt\languages\*\files\` and everything under
`.local\`. Other places are **not** ignored, including the `files` folder of a
mod of your own, so check `git status` before you commit.

## Export the Japanese text

```powershell
.\port\macross-recomp.exe --export-strings .\localization\_base\strings.csv
```

This starts the game without a window, reads its text from your disc and
writes 3,190 rows. It replaces the file if there is one.

| Column | What it holds |
|---|---|
| `key` | `tNN.IIII`, the table and the row in it, or `exe.AAAAAAAA` for a system message |
| `offset` | Where the text is in `BOOTDAT`, in hexadecimal |
| `speaker`, `voice` | Numbers of the speaking character and of the voice recording |
| `caption` | `1` if the disc shows the line, `0` if it is only spoken |
| `shared` | The first key that uses the same text in the file |
| `max_bytes` | For `exe` rows, the most bytes a translation may take |
| `ja` | The Japanese |
| `notes` | Empty |

In a spreadsheet, import all columns as **Text**. Otherwise offsets such as
`0012e4` turn into numbers.

## loc_csv.py

### check

```powershell
python .\tools\loc_csv.py check .\localization\italian\strings.csv `
  --base .\localization\_base\strings.csv `
  --lang it `
  --font .\localization\italian\languages\it\font.bin
```

It reports keys that are malformed or used twice, letters that the game can't
show, and rows longer than `--width`, if you give one. With `--base` it also
reports keys the game does not have, system messages that are too long, and
changed `%` codes. It ends with an error if it finds any problem.

`--width` is one number for the whole table, while the game's text boxes
differ. [Make it fit](translating.md#make-it-fit) has the sizes, and a snippet
that checks each table against its own.

### font

```powershell
python .\tools\loc_csv.py font .\localization\italian\strings.csv `
  --lang it `
  --font .\.local\fonts\noto-ofl\NotoSans-VF.ttf `
  --variation SemiBold `
  -o .\localization\italian\languages\it\font.bin
```

This draws the letters that the column uses and the game's font lacks. It
takes TTF, OTF, TTC and OTC files.

| Option | When to use it |
|---|---|
| `--variation SemiBold` | The font file holds several weights. Leave it out for a file with one |
| `--face-index N` | The file is a collection (TTC, OTC) and you want a font other than the first |
| `--override-cjk` | For Chinese. It also draws characters that the game's font has, which would otherwise keep their Japanese shapes |
| `--size N` | The size to draw at before the letter is fitted, 28 unless you change it |

The included packs use Noto Sans SemiBold, because its normal weight looks
thin beside the game's own letters. Simplified Chinese uses Noto Sans SC with
`--variation Regular --override-cjk`; without the `--variation`, that font
file draws its thinnest weight. Both fonts are under the SIL Open Font License
1.1. Keep the license text with a pack that you share.

A pack is always the same for the same table and font. It has room for 67
narrow letters (accented Latin, Cyrillic, and `¡ ¿ ª « º »`) and 2,820 wide
characters. The command stops if there are more, or if the font lacks a letter
you need.

Letters are fitted into the 20-by-20 area that the game draws. Narrow ones are
at most 11 pixels wide and stand on the same line as the game's own. Only two
rows are left below that line, so a letter with a tail, such as `ç`, stands one
row higher and has a shorter tail.

### merge and strip

`merge` makes one workbook with the Japanese and the languages of all the
tables you name, for comparing them. Keep it under `.local\`:

```powershell
python .\tools\loc_csv.py merge .\localization\_base\strings.csv `
  .\localization\multilingual-mt\strings.csv `
  .\localization\italian\strings.csv `
  -o .\.local\translations\all.csv
```

`strip` removes the Japanese, some information columns, and rows without a
translation:

```powershell
python .\tools\loc_csv.py strip .\.local\translations\all.csv `
  -o .\.local\translations\all-without-ja.csv
```

It does not make a text yours to share if somebody else wrote it.

### import-external

The `en-fan` mod is empty until you fill it from the
[external fan translation](patched-image.md). Check out the revision pinned in
[recomp.lock.json](../recomp.lock.json), look through it, export the Japanese
text, then run:

```powershell
python .\tools\loc_csv.py import-external `
  .\localization\_base\strings.csv `
  .\.deps\macross-translation `
  .\localization\en-fan\strings.csv
```

It reads that project's hand-checked menu text and its machine translation;
add `--baseline-only` for the first alone. It lists entries that match nothing
in your export and ends with an error if there are any. `--with-ja` keeps the
Japanese, for use on your PC only.

## Draft a language by machine

`loc_mt.py` translates the Japanese with an NLLB model on your PC. It never
downloads anything and sends nothing out. You need Python with `torch`,
`transformers` and `sentencepiece`, and a copy of
[`facebook/nllb-200-distilled-600M`](https://huggingface.co/facebook/nllb-200-distilled-600M),
whose CC-BY-NC-4.0 license does not allow commercial use.

The result is a starting point at best. From a line that welcomes you to the
Valkyrie corps, it made "Benvenuto al gruppo Barkley dell'Unione Terrestre".
Every row needs to be read against the original.

For a language that the tool does not know, first add it to `LOCALES` in
[tools/loc_mt.py](../tools/loc_mt.py) with its
[NLLB code](https://github.com/facebookresearch/flores/blob/main/flores200/README.md#languages-in-flores-200):

```python
"it": "ita_Latn",
```

Then make a draft and turn it into a table for your own mod:

```powershell
python .\tools\loc_mt.py strings .\localization\_base\strings.csv `
  -o .\.local\translations\it-draft.csv `
  --locales it `
  --model .\.local\models\nllb-200-distilled-600M

python .\tools\loc_csv.py strip .\.local\translations\it-draft.csv `
  -o .\localization\italian\strings.csv
```

> **Do not write a draft over `localization\multilingual-mt\strings.csv`.**
> That table started as output of this tool, but thousands of its lines have
> been corrected since. The tool writes only the columns it is told to, so it
> would undo the corrections and drop European Portuguese.

| Option | What it does |
|---|---|
| `--locales it fr` | The languages to translate. Without it: `es-MX`, `pt-BR`, `zh-Hans`, `fr`, `de`, `hu` and `uk` |
| `--include-table FILE` | Copies the language columns and notes of another table into the result |
| `--override-table FILE` | Puts the filled cells of another table over the result. Keep your corrections in such a file if you run the tool more than once |
| `--device cpu` | Runs without the graphics card, slowly |
| `--with-ja` | Keeps the Japanese in the result, for use on your PC only |

Every drafted row is marked `UNREVIEWED MACHINE TRANSLATION` in `notes`. The
tool keeps `%` codes and line breaks, leaves the save names empty, and stops
if a translation loses one of those codes. It stores what it has translated in
a `.mt-cache.json` file beside the result, so a second run is quick. NLLB
knows one kind of Spanish and one of Portuguese; it does not write Mexican or
Brazilian on purpose.

## Before you redraw pictures

`loc_art.py` needs three things besides Pillow. `pack-ui` needs no CRICMP, and
`install-ui` none of them.

**Your language in its list.** For one that is not included, add its tag to
`LOCALES` near the top of [tools/loc_art.py](../tools/loc_art.py).

**CRICMP**, the program that packs and unpacks the game's compressed files.
You build it once, with a C compiler. With GCC (for example
`winget install BrechtSanders.WinLibs.POSIX.UCRT`, then a new PowerShell
window):

```powershell
git clone https://github.com/zeesworth/cricmp.git .\.deps\cricmp
git -C .\.deps\cricmp checkout 5faf238dea4157ca6ff72c4b1342bfb90ed0b590
git -C .\.deps\cricmp apply --ignore-whitespace `
  ..\..\patches\cricmp\0001-limit-repeat-token-length.patch
gcc -O2 -o .\.deps\cricmp\cricmp.exe .\.deps\cricmp\main.c `
  .\.deps\cricmp\cricmp_dec.c .\.deps\cricmp\cricmp_enc.c
```

The patch matters: without it, long repeats are packed wrongly. `loc_art.py`
unpacks everything it packs and compares, so it refuses a CRICMP without the
patch rather than writing a broken file.

**A font for each language**, as `--font it=PATH`, or `--font all=PATH` for
all of them. Add `--variation it=SemiBold` for a file with several weights.

## Stage title cards

Setup makes these for the included languages, as [described
below](#pictures-of-the-included-languages). This section is for a mod of your own.

The 21 title cards are `SBTTL_*.CMP` files. Take them from your disc image and
unpack them:

```powershell
python .\tools\extract_assets.py "F:\path\to\Macross.iso" JPN.CVM `
  .\.local\sbttl-cmp --pattern "SBTTL_*.CMP"

python .\tools\loc_art.py extract .\.local\sbttl-cmp `
  -o .\.local\sbttl-work `
  --cricmp .\.deps\cricmp\cricmp.exe
```

`.local\sbttl-work\reference` now has a PNG of each card, and
`.local\sbttl-work\titles.tsv` one row per card, with Tabs between the
columns. Write your titles in your language's column. A card without a title
stays as on the disc.

If you fill in the `ja` column from the PNGs, `loc_mt.py titles` can draft the
others:

```powershell
python .\tools\loc_mt.py titles .\.local\sbttl-work\titles.tsv `
  -o .\.local\sbttl-work\titles-draft.tsv `
  --locales it `
  --model .\.local\models\nllb-200-distilled-600M
```

Draw the cards into your mod:

```powershell
python .\tools\loc_art.py render .\.local\sbttl-work `
  .\.local\sbttl-work\titles.tsv `
  -o .\localization\italian `
  --cricmp .\.deps\cricmp\cricmp.exe `
  --locales it `
  --font it=C:\Windows\Fonts\segoeui.ttf
```

They land in `localization\italian\languages\it\files\JPN.CVM\`, and the game
uses them at its next start.

The top 60 rows of a card are the title, the only part that is redrawn. Below
it, `STAGE:P-01` and the like keep the original art. A title gets the same
blue glow as the original, in the card's own 16 colors, and is made smaller
until it stays 9 pixels clear of the edges.

The cards are often larger than the disc's own and then need free space in
`JPN.CVM`, which comes from a smaller `MENU_AUTH.CMP`. If the log says
`needs N unallocated sectors`, [draw the menu pictures](#menu-pictures) too, or
shorten some titles.

## Menu pictures

Setup makes these for the included languages, as [described
below](#pictures-of-the-included-languages). This section is for a mod of your
own.

`render-ui` redraws the main menu, the stage selection, the memory-card screen
and the two yes/no prompts. Take the files it needs from your disc image:

```powershell
$Iso = "F:\path\to\Macross.iso"
python .\tools\extract_assets.py $Iso JPN.CVM .\.local\analysis\ui --pattern "*.MRG"
python .\tools\extract_assets.py $Iso JPN.CVM .\.local\analysis\ui `
  --pattern "MENU_AUTH.CMP" --cricmp .\.deps\cricmp\cricmp.exe --decompress-cmp
```

[localization/ui-layout.json](../localization/ui-layout.json) says where each
text is in the pictures, and gives each one an `id`. Make a table of the 54 of
them:

```powershell
New-Item -ItemType Directory -Force .\.local\translations | Out-Null
$Layout = Get-Content .\localization\ui-layout.json -Raw | ConvertFrom-Json
$Layout.assets.regions.id | Where-Object { $_ } | Select-Object -Unique |
    ForEach-Object { [pscustomobject]@{ id = $_; it = $_ } } |
    Export-Csv .\.local\translations\ui-it.tsv -Delimiter "`t" -NoTypeInformation -Encoding UTF8
```

The `it` column starts as a copy of the `id`, so if you draw it as it is, the
preview shows which text goes where. Then replace each with your translation,
and draw again. No cell of the column may be empty.

```powershell
python .\tools\loc_art.py render-ui .\.local\analysis\ui `
  .\.local\translations\ui-it.tsv `
  .\localization\ui-layout.json `
  -o .\localization\italian `
  --cricmp .\.deps\cricmp\cricmp.exe `
  --locales it `
  --font it=C:\Windows\Fonts\segoeui.ttf `
  --preview-dir .\.local\translations\ui-preview
```

Look at the PNGs in the preview folder before you start the game. The spaces
are small, and a long text is made smaller to fit, so a short wording reads
better than an exact one. `--override-table` takes a second table with an
`id` column whose filled cells replace those of the first.

The memory-card screen comes from three files: `CRSDAT.MRG` and `CRSDATAT.MRG`
in `JPN.CVM`, and a copy of `CRSDAT.MRG` directly on the disc, which the first
memory-card check at startup reads. The command writes all three.

`ui-layout.json` does not cover every picture yet. Unit descriptions, the
free-battle note, the stage names in the records, and the button labels and two
notes in the options are missing. [TODO.md](TODO.md#6-translation) lists where
they are.

## Pictures of the included languages

Releases can't contain the finished pictures, because most of each one is the
publisher's. They contain the words alone, already drawn, and setup paints
those over the pictures of the player's own disc:

| File in `localization\multilingual-mt\` | What it is |
|---|---|
| `ui.tsv` | The 56 texts of the menus and title cards, one column for each language |
| `languages\<tag>\ui.bin` | The same texts drawn in their sizes, made by `pack-ui` |
| `languages\<tag>\files\` | The finished pictures, made by `install-ui` on each PC |
| `ui-files.json` | Which of those files setup made, and from what |

To change a text, edit `ui.tsv` and draw that language again. This needs Pillow
and [the fonts of the included packs](#font), but no disc:

```powershell
python .\tools\loc_art.py pack-ui .\localization\multilingual-mt\ui.tsv `
  .\localization\ui-layout.json `
  -o .\localization\multilingual-mt `
  --locales fr `
  --font all=.\.local\fonts\noto-ofl\NotoSans-VF.ttf --variation all=SemiBold
```

For Simplified Chinese, use `--font zh-Hans=` with the Noto Sans SC file and
`--variation zh-Hans=Regular`. Write `\n` in a text to start a new line there.
Draw all languages again after a change to `ui-layout.json`.

The `titles` in that file say which text each title card shows. Most are also in
the stage selection, so one row of `ui.tsv` serves both. Write a text that is
too long for the menu in a row of its own, as `enemy_search_title` does.

Setup then makes the pictures. To make them without the rest of setup:

```powershell
python .\tools\loc_art.py install-ui "F:\path\to\Macross.iso" `
  .\localization\ui-layout.json .\localization\multilingual-mt
```

It takes about 20 seconds for the nine languages, and does nothing if the
pictures are already made from the same files. It stops before writing anything
if a file on the disc is not the original release's, or if a language's pictures
need more room than the disc's own. After a change to the texts, start the game
once in that language to see that everything fits.

Files that setup did not make, such as your own from `render` or `render-ui`,
stay as they are. Delete them to get the included ones. If one of them is larger
than setup's, setup leaves out the title cards that need more room than on the
disc, because the game does not start without enough room.

## Add a language to the release

These changes put a language in the game's own list, beside the nine included
ones:

1. a column in `localization\multilingual-mt\strings.csv`, without the
   Japanese;
2. a `language.it` row in
   [mod.tsv](../localization/multilingual-mt/mod.tsv), with the language's
   English name;
3. the same name and tag in the **Text language** choices of
   [recomplauncher.json](../recomplauncher.json), in the order of the table's
   columns;
4. a font pack in `localization\multilingual-mt\languages\it\font.bin`, from a
   font that may be shared, with its license text;
5. a column in `localization\multilingual-mt\ui.tsv`, and the `ui.bin` that
   [`pack-ui`](#pictures-of-the-included-languages) draws from it with the
   same font; and
6. the tag in `LOCALES` of `loc_art.py`, and of `loc_mt.py` if you used it.

Do not add anything under `files`: the finished pictures contain the publisher's
art. Run the
[localization tests](testing.md) before you send it: they check that the font
pack and the pictures match their tables and that RecompLauncher offers
every column.
