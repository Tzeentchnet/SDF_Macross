# Translate the game yourself

This guide shows how to correct lines you don't like, and how to add a
language of your own. Your changes go in a small folder beside the game. The
disc image is never changed, nothing has to be rebuilt, and you can switch
back in the options at any time.

- [What you need](#what-you-need)
- [Correct a line](#correct-a-line)
- [Make it fit](#make-it-fit)
- [Add a language](#add-a-language)
- [Titles and menus drawn as pictures](#titles-and-menus-drawn-as-pictures)
- [When something goes wrong](#when-something-goes-wrong)
- [Share your work](#share-your-work)

## What you need

- The game, [installed](../README.md#install-with-recomplauncher) and working.
- A text editor that saves UTF-8, such as Notepad, or a spreadsheet program.
- For letters the game's font does not have, such as `è` or `ő`:
  [Python 3](https://www.python.org/downloads/), which installing the game
  already uses, and Pillow (`python -m pip install Pillow`).

The commands below run in PowerShell, in the game's folder: the one with
`SDF_Macross.exe`. Open that folder in Explorer, type `powershell` in the
address bar and press Enter.

## Correct a line

### 1. Find its key

Every text has a key, such as `t02.0000`. The included translations are in
`localization\multilingual-mt\strings.csv`, one row per key and one column per
language. Search that file for the words you saw in the game. A line may be
split over two or more rows of text there, so search for two or three words
only.

If you can't find it, let the game show you. This makes a language in which
every text is its own key:

```powershell
New-Item -ItemType Directory -Force .\localization\show-keys | Out-Null
Import-Csv .\localization\multilingual-mt\strings.csv -Encoding UTF8 |
    Where-Object { $_.en -and $_.key -like "t*" } |
    Select-Object key, @{ Name = "en"; Expression = { $_.key } } |
    Export-Csv .\localization\show-keys\strings.csv -NoTypeInformation -Encoding UTF8

.\port\macross-recomp.exe --play --set LOC=show-keys --set LANG=en --set SUBTITLES=1
```

![Four screens of the game showing keys in place of their text](images/ui/show-keys.png)

The game's font leaves a gap after the dot. There is no space in the key
itself. Text that is not a key here, such as `PAUSE` or `BRIEFING ROOM`, is
part of a picture. Delete the `show-keys` folder when you no longer need it.

### 2. Put your version in a folder of your own

Don't edit `multilingual-mt` itself: the next update of the game replaces it.
Make your own folder, with only the lines you change, and let it use the
included translation for the rest. Keep a copy of it outside the game's folder
too.

`localization\my-fixes\mod.tsv` names it. The gap in each row must be one Tab:

```text
name	My fixes
description	My own corrections on top of the included English.
include	multilingual-mt
```

`localization\my-fixes\strings.csv` holds your lines. The second column is the
language you play in: `en`, `es-MX`, `pt-BR`, `pt-PT`, `zh-Hans`, `fr`, `de`,
`hu` or `uk`.

```text
key,en
t02.0000,"Hello, and welcome to the Valkyrie Corps!
I'm Lieutenant Emma Granger, your navigator."
```

Put quotes around a text that has a comma or a line break in it, and write a
quote inside such a text twice (`""`). This makes both files for you, if you
would rather not type the Tabs:

```powershell
New-Item -ItemType Directory -Force .\localization\my-fixes | Out-Null
@(
    "name`tMy fixes"
    "description`tMy own corrections on top of the included English."
    "include`tmultilingual-mt"
) | Set-Content .\localization\my-fixes\mod.tsv -Encoding UTF8
@(
    'key,en'
    't02.0000,"Hello, and welcome to the Valkyrie Corps!'
    'I''m Lieutenant Emma Granger, your navigator."'
) | Set-Content .\localization\my-fixes\strings.csv -Encoding UTF8
```

### 3. Play with it

Open the game's options window, choose your folder's name as the
**Text language**, then **Play**:

```powershell
.\port\macross-recomp.exe --launcher
```

![The options window with "My fixes" chosen as the text language](images/ui/options-window.png)

RecompLauncher's own settings page lists only the included languages, so use
this window for yours.

![The same line before and after the change](images/ui/own-line.png)

The included line is on the left, yours on the right. The game reads the files
when it starts, so close and start it again after each change.

Turn on **Radio subtitles** to see the radio lines that are voice-only on the
disc. Turn off **English system messages** if you change memory-card messages:
it puts its own 47 on top of yours.

## Make it fit

The game does not shrink text, and it does not know where words end. In a text
box, a row that is too long continues on the next one, even in the middle of a
word, and whatever does not fit in the last row is lost. A menu text runs off
both sides of the screen.

![Too much text on a story page, in the radio box and in the pause menu](images/ui/line-too-long.png)

Break the rows yourself, with a real line break or with `\n`. A Chinese or
Japanese character takes the room of two letters.

| Keys | What they are | Room |
|---|---|---|
| `t00` | Mission briefings | 2 rows of 47 |
| `t01` | Radio messages | 4 rows of 28 |
| `t02` | Scenes between missions | 2 rows of 47 |
| `t03` | Orders and hints during a mission | The included languages stay within 4 rows of 29 |
| `t04` | Story pages | 3 rows of 56 |
| `t05` | Stage names | You can skip these: the game does not seem to show them. The stage names on screen are [pictures](#titles-and-menus-drawn-as-pictures) |
| `t06` | Results, saving and unplugged controllers | Short labels, 1 row. The room for `t06.0013` to `t06.0016` has not been measured |
| `t07` | Help line in the pause menu | 1 row, up to about 65 |
| `t08` | Help and equipment notes in the main menu | English stays within 4 rows of 35 |
| `t09` | Replay camera labels | Already English. Leave these empty |
| `t10` | Mission objectives | 3 rows, up to about 30 |
| `exe` | Memory card, hard disk and controller messages | A limit in bytes: the `max_bytes` column of the included table |

This lists the rows of the first five text boxes that are too long. Change
the folder name and `en` to yours:

```powershell
$Box = @{ t00 = 47, 2; t01 = 28, 4; t02 = 47, 2; t04 = 56, 3 }
Import-Csv .\localization\my-fixes\strings.csv -Encoding UTF8 | ForEach-Object {
    $Size = $Box[$_.key.Substring(0, 3)]
    $Lines = $_.en -split '\r?\n|\\n'
    $Longest = ($Lines | Measure-Object Length -Maximum).Maximum
    if ($Size -and ($Longest -gt $Size[0] -or $Lines.Count -gt $Size[1])) {
        "$($_.key): $Longest characters, $($Lines.Count) rows"
    }
}
```

## Add a language

The example is Italian, with the language tag `it`. Use your own language's
[BCP-47 tag](https://en.wikipedia.org/wiki/IETF_language_tag) in its place.

### 1. Make a table to fill in

```powershell
New-Item -ItemType Directory -Force .\localization\italian | Out-Null
"name`tItalian" | Set-Content .\localization\italian\mod.tsv -Encoding UTF8
Import-Csv .\localization\multilingual-mt\strings.csv -Encoding UTF8 |
    Where-Object { $_.en } |
    Select-Object key, @{ Name = "context"; Expression = { $_.en } }, it |
    Export-Csv .\localization\italian\strings.csv -NoTypeInformation -Encoding UTF8
```

The new table has the key, the English text in `context` for you to read, and
an empty `it` column. The game ignores `context`. To work from another
included language, write its tag in place of `$_.en` in the `Expression`.

The English is a draft with mistakes of its own. If you read Japanese,
[export the Japanese text](localization-tools.md#export-the-japanese-text) and
translate from that.

### 2. Translate

Fill in the `it` column, in any order. A row you leave empty shows the disc's
Japanese, so you can play with a half-finished table.

- Never change a key.
- Keep `%s`, `%d` and similar codes, in the same order. The game puts names
  and numbers there.
- Skip the stage names in `t05` if you like. The game does not seem to show them.
- Leave out what the table leaves out. The rows without English are labels
  that are already English in the game, and save names (`t06.0017` to
  `t06.0023`) that must not change, or the game would not find its saves.

In a spreadsheet program, import the file as UTF-8 with a comma as the
separator and every column as **Text**. Save it as CSV, UTF-8, with commas. In
some countries Excel writes semicolons instead, which the game can't read;
LibreOffice Calc lets you choose.

### 3. Give the game your letters

The game's font has plain letters only. Others come out as `?` until you build
a font pack from a font on your PC:

```powershell
python .\tools\loc_csv.py font `
  .\localization\italian\strings.csv `
  --lang it `
  --font C:\Windows\Fonts\seguisb.ttf `
  -o .\localization\italian\languages\it\font.bin
```

![The same radio line without and with a font pack](images/ui/accented-letters.png)

Semi-bold fonts such as `seguisb.ttf` (Segoe UI Semibold) match the game's own
letters best. The pack holds only the letters your table uses, so build it
again when you add new ones. If you want to share the pack, use a font whose
license allows that, such as [Noto Sans](https://fonts.google.com/noto). For
Chinese, see [font](localization-tools.md#font).

### 4. Check it, then play

```powershell
python .\tools\loc_csv.py check `
  .\localization\italian\strings.csv `
  --lang it `
  --font .\localization\italian\languages\it\font.bin
```

`0 problems` means that the table can be read and every letter can be shown.
It does not check that the text fits; see [Make it fit](#make-it-fit) for
that. Then choose the language in the options window, as
[above](#3-play-with-it).

Play at least the tutorial and the first mission, save, load, and open the
pause menu. Look for `?`, cut-off text, and words that are split between rows.

## Titles and menus drawn as pictures

The stage title cards, the main menu, the stage selection and the memory-card
screen are pictures, not text. For the included languages, setup draws them in
your language. For a language of your own, the tools can redraw them from your
disc image:

![The main menu and a stage title card redrawn in Italian](images/ui/new-language-art.png)

This takes more setup than the text does. See
[Stage title cards](localization-tools.md#stage-title-cards) and
[Menu pictures](localization-tools.md#menu-pictures). To correct a picture of an
included language, see
[Pictures of the included languages](localization-tools.md#pictures-of-the-included-languages).

## When something goes wrong

Started from PowerShell, the game prints there what it did with your files.
Started with RecompLauncher or `SDF_Macross.exe`, it writes that to the newest
`game-` file in the [logs folder](running.md#logs). Look for lines that start
with `loc:`.

| What it says or does | What to do |
|---|---|
| Your folder is not in the options window | Its name must not start with `_` or `.`, and it needs a `strings.csv` with a `key` column and a language column |
| `invalid language column "key;en"` | The file has semicolons. Save it with commas |
| `duplicate key` | The same key is in the file twice. Delete one row |
| `has an invalid key` or `unknown executable key` | A key is mistyped |
| `keys name no string in the game's tables` | A key has a number that does not exist |
| `malformed manifest row` | A row of `mod.tsv` has no Tab between its two parts |
| `includes '...', which is not installed` | `include` in `mod.tsv` names a folder that does not exist |
| `language label ... has no matching strings.csv column` | A `language.` row in `mod.tsv` does not match a column of the table |
| `characters with no game-font mapping shown as '?'` | [Build the font pack](#3-give-the-game-your-letters) |
| `maps U+... differently from another font pack` | See below |
| `is ... bytes; its slot holds ...` | Shorten that system message. Until then the disc's text stays |
| `does not keep the original's %-conversions in order` | A `%s` or `%d` is missing, new or moved |
| `no localization mod '...'` | The name after `LOC=` is not a folder in `localization` |

A mistake in the table's structure stops the game before it opens. A problem
with one system message only leaves that message as it was.

**Two font packs.** A folder that includes `multilingual-mt` also uses its font
pack for the language, and two packs can't both define a letter. So a folder
with corrections should not have a `font.bin`, and can use the letters that
the included language already uses. A new letter shows as `?`. To add one,
put your changes in `multilingual-mt\strings.csv` and build that language's
pack again, and keep a copy of both files: updates replace them.

## Share your work

Corrections and new languages are welcome. Open an
[issue](https://github.com/Tzeentchnet/SDF_Macross/issues) and attach your
`strings.csv`, or send a pull request. Please say:

- what you translated from, and whether you used machine translation or AI;
- whether you speak the language natively; and
- which screens and missions you have looked at in the game.

If you worked from the Japanese export, remove the publisher's text first:

```powershell
python .\tools\loc_csv.py strip .\localization\italian\strings.csv -o .\italian-to-share.csv
```

Never share the disc image, the Japanese export, or the `.CMP` and `.MRG`
files that the picture tools make: they contain the publisher's work. See
[Legal and repository boundaries](legal.md).

To add a language to the game's own list, a pull request also needs
[a few more changes](localization-tools.md#add-a-language-to-the-release).
