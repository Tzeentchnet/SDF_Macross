// The launcher: a small options window shown before the game starts. The
// choices are saved to the player's settings.tsv (config.odin) when the game
// starts or the window closes. The game then boots in this process, so closing
// the launcher before it does releases its window and SDL first.
package main

import "core:fmt"
import sdl "vendor:sdl2"

Launch_Result :: enum {
	Play,
	Quit,
}

// The options, then Play and Quit.
@(private = "file") PLAY :: len(Option_Row)
@(private = "file") QUIT :: PLAY + 1

@(private = "file")
page_fill :: proc(p: ^Ui_Page, o: ^Options, rows: ^[QUIT + 1]Ui_Row) {
	for r in Option_Row {rows[r] = {label = option_label(r), value = option_value(o, r)}}
	rows[PLAY] = {label = "Play", button = true}
	rows[QUIT] = {label = "Quit", button = true}
	p.rows = rows[:]
	switch p.sel {
	case PLAY: p.help = "Save these options and start the game."
	case QUIT: p.help = "Save these options and exit."
	case: p.help = option_help(o, Option_Row(p.sel))
	}
}

// Show the launcher; the choices are written into cfg.
launcher_run :: proc(cfg: ^Config, mods: []Loc_Mod) -> Launch_Result {
	launcher_migrate_system_selection(cfg)
	o := options_make(cfg, mods)
	if sdl.Init({.VIDEO, .EVENTS, .GAMECONTROLLER}) != 0 {
		fmt.eprintln("launcher: SDL_Init:", sdl.GetError())
		return .Play
	}
	defer sdl.Quit()
	width, height := display_fit(UI_W * 2, UI_H * 2)
	win := sdl.CreateWindow(TITLE, sdl.WINDOWPOS_CENTERED, sdl.WINDOWPOS_CENTERED, width, height, {.RESIZABLE, .ALLOW_HIGHDPI})
	if win == nil {
		fmt.eprintln("launcher: SDL_CreateWindow:", sdl.GetError())
		return .Play
	}
	defer sdl.DestroyWindow(win)
	ren := sdl.CreateRenderer(win, -1, {.PRESENTVSYNC})
	if ren == nil {ren = sdl.CreateRenderer(win, -1, {.SOFTWARE})}
	if ren == nil {
		fmt.eprintln("launcher: SDL_CreateRenderer:", sdl.GetError())
		return .Play
	}
	defer sdl.DestroyRenderer(ren)
	sdl.RenderSetLogicalSize(ren, UI_W, UI_H)
	tex := sdl.CreateTexture(ren, .ARGB8888, .STREAMING, UI_W, UI_H)
	if tex == nil {
		fmt.eprintln("launcher: SDL_CreateTexture:", sdl.GetError())
		return .Play
	}
	defer sdl.DestroyTexture(tex)
	px := make([]u32, UI_W * UI_H)
	defer delete(px)
	pads: [dynamic]^sdl.GameController
	defer {
		for p in pads {sdl.GameControllerClose(p)}
		delete(pads)
	}
	rows: [QUIT + 1]Ui_Row
	page := Ui_Page {
		status = "PC recompilation - options",
		keys   = "Arrows/D-pad: choose   Enter/A: select   Esc/B: quit",
		alpha  = 255,
	}
	stick: Ui_Stick

	for {
		free_all(context.temp_allocator)
		page_fill(&page, &o, &rows)
		ui_draw(px, &page)
		sdl.UpdateTexture(tex, nil, raw_data(px), UI_W * 4)
		sdl.RenderClear(ren)
		sdl.RenderCopy(ren, tex, nil, nil)
		sdl.RenderPresent(ren)

		ev: sdl.Event
		if !sdl.WaitEventTimeout(&ev, 250) {continue}
		for {
			#partial switch ev.type {
			case .QUIT: return .Quit
			case .CONTROLLERDEVICEADDED:
				if p := sdl.GameControllerOpen(ev.cdevice.which); p != nil {append(&pads, p)}
			}
			// The mouse's position is on the page already (RenderSetLogicalSize).
			x, y: int
			if ev.type == .MOUSEMOTION {x, y = int(ev.motion.x), int(ev.motion.y)}
			if ev.type == .MOUSEBUTTONDOWN {x, y = int(ev.button.x), int(ev.button.y)}
			switch a := ui_action(&ev, &stick, &page, x, y); a {
			case .None:
			case .Up, .Down: ui_move(&page, a)
			case .Left, .Right:
				if page.sel < PLAY {option_change(&o, Option_Row(page.sel), a == .Left ? -1 : 1)}
			case .Accept:
				switch page.sel {
				case PLAY: return .Play
				case QUIT: return .Quit
				case: option_change(&o, Option_Row(page.sel), 1)
				}
			case .Back: return .Quit
			case .Start: return .Play
			}
			if !sdl.PollEvent(&ev) {break}
		}
	}
}
