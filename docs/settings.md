# The settings menu

The settings menu opens over the running game. In it you change the picture,
the text language and the subtitles without leaving the game.

![The settings menu over the game, with a star at the aspect ratio](images/ui/game-menu.png)

- [Open and close it](#open-and-close-it)
- [Compare settings on the game's own picture](#compare-settings-on-the-games-own-picture)
- [When a change takes effect](#when-a-change-takes-effect)
- [What each option does](#what-each-option-does)
- [Which picture settings to choose](#which-picture-settings-to-choose)
- [The same options outside the game](#the-same-options-outside-the-game)

## Open and close it

Any of these opens the menu while you play:

- **Escape** on the keyboard
- **Start** and **Select** held together on a controller. Press Start first:
  the game uses Select alone to switch weapons
- the touchpad button of a PlayStation controller

The game and its sound stop while the menu is open, and go on where they were.

| In the menu | Keyboard | Controller |
|---|---|---|
| Choose an option | Up and down arrows | D-pad or left stick |
| Change it | Left and right arrows, or Enter | D-pad left and right, or A (Cross) |
| See the picture without the menu | Hold Tab | Hold Y (Triangle) |
| Go back to the game | Escape | B (Circle) or Start |

With the mouse, point at an option and click its arrows.

**Back to the game** closes the menu too. **Quit game** ends the game, and asks
for a second press first: anything you have not saved to the game's memory card
is lost. Both save your settings.

A button you still hold as the menu closes reaches the game only when you press
it again.

## Compare settings on the game's own picture

Hold **Tab**, or **Y** (Triangle) on a controller, and the menu shrinks to the
option you are on. Change it while you hold the button, and you see what the
upscaler and the sharpness do to the same picture.

![The FSR sharpness option at the foot of the clear picture](images/ui/settings-hold-tab.png)

The line under the menu's title says what you are looking at. "Picture:
640x448, shown at 1280x960 (FSR 1)" means that the game draws 640x448 pixels
and FSR 1 enlarges them to 1280x960.

## When a change takes effect

| When | Options |
|---|---|
| At once | Output upscaler (FSR 3 only if the game was started with it), FSR sharpness, display, show the options window, and radio subtitles from the next line on |
| When you go back to the game | Render preset, internal resolution |
| The next time you start the game | Text language, English system messages, renderer, aspect ratio, and FSR 3 otherwise |

A star marks each option that is waiting for the next start. With the software
renderer, the preset, resolution, upscaler and sharpness wait for it too.

## What each option does

### Text language

The language of the story, menus and subtitles: the disc's Japanese, one of
[nine included translations](localization.md#included-mods), or
[your own](translating.md). No native speaker has reviewed the included ones
yet, so expect mistakes.

It also sets the language of the menu pictures and stage title cards, which
setup makes for all nine translations. There is no separate option for them. A
few pictures, such as unit descriptions and the button labels in the game's
options, are [still Japanese](localization.md#included-mods) in every language.

![The same tutorial briefing line in all nine languages](images/localization-briefing.png)

### English system messages

Shows 47 of the game's own messages in English, such as those about saving,
loading, memory cards and controller calibration, and the Yes and No of their
dialogs.

It is meant for playing in Japanese. The included translations already cover
these messages. If you play in one other than English, leave it off, or these 47
appear in English instead.

### Radio subtitles

Many radio lines are only spoken on the disc. This shows them as text, in the
text language you chose.

![A radio call in the first mission, without and with its subtitle](images/ui/settings-subtitles.png)

### Renderer

What draws the game. Keep **Vulkan**, which uses your graphics card. **Software**
uses the processor instead. It is much slower, and is there for PCs where Vulkan
does not work. The internal resolution, upscaler and sharpness only do something
with Vulkan.

### Render preset

Sets the internal resolution and the upscaler together:

| Preset | Internal resolution | Upscaler |
|---|---|---|
| Performance (the default) | 1x | FSR 1 |
| Balanced | 2x | FSR 1 |
| Quality | 3x | Linear |

Any other combination is shown as **Custom**.

![Part of the same picture, enlarged, with each preset](images/ui/settings-presets.png)

### Internal resolution

How many pixels the game draws, from 1x (640x448, as on the PlayStation 2) to 8x
(5120x3584). This changes the picture more than any other option: edges get
smoother and distant objects clearer. It also asks the most of your graphics
card.

If the card has too little memory for the one you choose, the menu says so and
the game stays at the one it had.

### Output upscaler

How the picture is enlarged to fill your window or screen.

- **FSR 1** keeps edges crisp, and suits 1x and 2x. It cannot add detail that
  the game did not draw.
- **Linear** is softer.
- **FSR 3 (experimental)** builds each picture from several frames, so it shows more
  detail than FSR 1, and steadier edges. It is meant for 1x and 2x.

FSR 1 and FSR 3 only work when your window is at least as large as the internal
resolution. When it is smaller, the picture is shrunk with the linear filter,
whatever you choose here.

**Before you choose FSR 3:**

- It can slow the game down on graphics built into the processor. The one AMD chip
  tested fell to about 55 FPS in the two heaviest missions, in a 1280x960 window. A
  GeForce RTX 5070 kept full speed there.
- It takes effect the next time you start the game. Once the game has started with it,
  you can switch between all three at any moment, which makes it easy to compare them.
- Only the 3D view uses it. In menus and films the line under the menu's title says
  "FSR 1". If it says so in flight too, in a game started with FSR 3, your graphics card
  cannot run it.
- Nobody has played the whole game with it yet. Limbs that move fast close to the
  camera can look frayed. If anything else looks wrong, go back to FSR 1, and
  [report it](https://github.com/Tzeentchnet/SDF_Macross/issues).

### FSR sharpness

How strongly FSR 1 or FSR 3 sharpens the picture, from 0% to 100% in steps of 10. The
default is 90%. Try a lower value if edges look harsh or grainy. It does nothing
when the line under the menu's title says "linear".

![Part of the same picture at 1x, enlarged: linear, and FSR 1 at 0% and 90% sharpness](images/ui/settings-upscaler.png)

### Aspect ratio

- **4:3** is the shape the game was made for.
- **16:9** turns on the game's own widescreen mode. You see more at both sides,
  but menus, portraits and most of the flight display are stretched, and the
  title screen has a black strip at the left.

![The same moment of the first mission in 4:3 and in 16:9](images/ui/settings-aspect.png)

### Display

**Windowed** or **Fullscreen**. **F11** switches as well, at any time, but only
until you quit. What you choose in the menu is kept.

### Show the options window

Whether the [options window](#the-same-options-outside-the-game) opens before
the game. **Only with --launcher** starts the game directly.

## Which picture settings to choose

Start with the preset that fits your graphics:

| Your PC | Preset |
|---|---|
| Graphics built into the processor | Performance |
| A separate graphics card | Quality |

In the first mission, a GeForce RTX 5070 was no slower at 3x than at 1x. The one
built-in AMD chip tested held full speed only at 1x. Other cards have not been
measured, so if the game slows down, go one step lower.

If the game still runs at full speed, go up until its picture is at least as
large as your screen:

| Screen | 4:3 | 16:9 |
|---|---|---|
| 1920x1080 | 3x | 3x |
| 2560x1440 | 4x | 4x |
| 3840x2160 | 5x | 6x |

From there on, the choice of upscaler makes no difference in fullscreen.

## The same options outside the game

**In the options window.** `macross-recomp.exe` opens this window before the
game, unless you turned it off. **Play** starts the game with what you chose.

![The options window before the game](images/ui/options-window.png)

**In RecompLauncher.** The game's settings there have the same options, except
the render preset and the options window, which does not open when you start the
game from RecompLauncher.

It does not matter where you change an option: the menu, the options window and
RecompLauncher all use the same saved settings.
[Options, command line and logs](running.md) says where they are kept, and how
to change an option for a single run.
