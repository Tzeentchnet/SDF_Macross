// The settings menu over the running game: Escape, Select and Start together,
// or a PlayStation controller's touchpad button. The game is held between two
// frames, with its sound, while the menu is open (host.hold), so no emulated
// time passes and the game does not know.
//
// It lists the options window's options (options.odin). What the runtime can
// change, it changes at once; the rest is saved for the next start, and a star
// marks what still waits for it. The internal resolution changes as the menu
// closes: the held picture cannot be drawn again.
//
// L3 and R3 are the game's transform buttons, so they are not used here.
package main

import "core:fmt"
import "core:strings"
import "core:time"
import "ps:core"
import gs "ps:ps2/gs"
import host "ps:ps2/host"
import sdl "vendor:sdl2"

// The options, then these two.
@(private = "file") RESUME :: len(Option_Row)
@(private = "file") QUIT :: RESUME + 1
MENU_ROWS :: QUIT + 1

// How solid the page is over the game, and how dark the game behind it.
@(private = "file") ALPHA :: 232
@(private = "file") SHADE :: 0.35

// The menu without its window: what is chosen, and what each press does.
Menu_State :: struct {
	opts:     Options, // over cfg
	cfg:      Config, // as chosen
	running:  Config, // as the running game has it
	vulkan:   bool,
	captions: bool, // subtitles can be switched in the running game
	fsr3:     bool, // and so can FSR 3: the game was started with it
	page:     Ui_Page,
	rows:     [MENU_ROWS]Ui_Row,
	stick:    Ui_Stick,
	look:     bool, // the page is hidden but for the selected row
	sure:     bool, // Quit was chosen once
	problem:  string, // shown in place of the picture's sizes
}

Menu_Event :: enum {
	None,
	Changed, // an option: menu_waiting says what still waits
	Resume,
	Quit,
}

@(private = "file")
menu: struct {
	using state: Menu_State,
	on:          bool,
	l:           Local,
	known:       bool, // the installed languages have been read
	before:      Config, // as last saved, for the log
	open:        bool,
	opened:      time.Tick,
	px:          []u32,
	at:          [2]i32, // the page's place in the window, and its size there
	size:        [2]i32,
	want:        bool, // a controller asked for it (menu_pad)
	key, touch:  bool, // Escape and the touchpad button were down at the last vblank
	done:        bool,
}

menu_init :: proc(l: Local, cfg: Config) {
	menu.on, menu.l = true, l
	menu.cfg, menu.running = cfg, cfg
	menu.cfg.dirty, menu.running.dirty = {}, {}
	menu.fsr3 = cfg.upscaler == .Fsr3
	if core.env("HEADLESS") != "1" {host.pad_hook = menu_pad}
}

// Select and Start together ask for the menu. The game sees neither.
menu_pad :: proc(p: ^core.Net_Input) {
	COMBO :: core.Buttons{.Select, .Start}
	if COMBO <= p.buttons {
		p.buttons -= COMBO
		menu.want = true
	}
}

// Run at each vblank (ps2.Boot.vblank), on the thread that owns the window.
menu_vblank :: proc() {
	if !menu.on || core.headless {return}
	key := sdl.GetKeyboardState(nil)[sdl.Scancode.ESCAPE] != 0
	touch := false
	for pad in core.input.pads {
		touch ||= pad != nil && sdl.GameControllerGetButton(pad, .TOUCHPAD) != 0
	}
	open := menu.want || key && !menu.key || touch && !menu.touch
	menu.key, menu.touch, menu.want = key, touch, false
	if open {menu_run()}
}

// The menu is closing, or the game is quitting with it open: keep what was
// chosen, and take the time it was open out of the time played.
menu_quit :: proc() {
	if !menu.open {return}
	menu.open = false
	runlog_resume(time.tick_since(menu.opened))
	menu_save()
}

@(private = "file")
menu_save :: proc() {
	if menu.cfg.dirty == {} {return}
	if !config_save(menu.l, menu.cfg) {return}
	menu.cfg.dirty = {}
	b := strings.builder_make(context.temp_allocator)
	config_changes(&b, menu.before, menu.cfg, fmt.tprintf("menu, at %s", runlog_clock()))
	fmt.eprint(strings.to_string(b))
	if menu.cfg.fullscreen != menu.before.fullscreen {log_display()}
	menu.before = menu.cfg
}

@(private = "file")
menu_run :: proc() {
	context.allocator = core.long_allocator()
	if !menu.known {
		menu.known = true
		menu.px = make([]u32, UI_W * UI_H)
		launcher_migrate_system_selection(&menu.cfg)
		menu.opts = options_make(&menu.cfg, loc_mods(menu.l.root))
	}
	menu.vulkan, menu.captions = host.output_can_change(), loc_subtitles_live()
	// F11 switches without saving.
	menu.cfg.fullscreen, menu.running.fullscreen = display_fullscreen(), display_fullscreen()
	menu.before, menu.open, menu.opened = menu.cfg, true, time.tick_now()
	sdl.ShowCursor(sdl.ENABLE)
	for {
		menu.done, menu.look, menu.sure, menu.stick = false, false, false, {}
		if !host.hold({event = menu_event, frame = menu_frame}) {break}
		if !menu.vulkan || menu.cfg.scale == menu.running.scale {break}
		if host.output_scale(menu.cfg.scale) {
			menu.running.scale = menu.cfg.scale
			break
		}
		// Not enough memory: nothing changed, so say so over the same picture.
		menu.problem = fmt.aprintf("Not enough graphics memory for %dx: still at %dx.", menu.cfg.scale, menu.running.scale)
		menu.cfg.scale = menu.running.scale
		if menu.cfg.scale == menu.before.scale {menu.cfg.dirty -= {.Scale}}
	}
	menu.problem = ""
	gs.overlay = {}
	sdl.ShowCursor(display_fullscreen() ? sdl.DISABLE : sdl.ENABLE)
	menu_quit()
	menu.key, menu.touch = true, true // until they are let go
}

// ------------------------------------------------------------ the page

// When what r is set to now reaches the running game.
menu_applies :: proc(m: ^Menu_State, r: Option_Row) -> Applies {
	// The renderer sets aside what FSR 3 needs as it starts, or not at all.
	if r == .Upscaler && m.cfg.upscaler == .Fsr3 && !m.fsr3 {return .Next_Start}
	return option_applies(r, m.vulkan, m.captions)
}

// The options chosen that the running game does not have yet.
menu_waiting :: proc(m: ^Menu_State, when_: Applies) -> (out: bit_set[Config_Option]) {
	differs := config_differs(m.cfg, m.running)
	for r in Option_Row {
		if r == .Preset {continue} // the two rows after it have its settings
		if menu_applies(m, r) == when_ {out += option_settings(r) & differs}
	}
	return
}

// The upscaler the running game is to use now: the one it has while FSR 3 waits.
menu_upscaler :: proc(m: ^Menu_State) -> Upscaler {
	return menu_applies(m, .Upscaler) == .Now ? m.cfg.upscaler : m.running.upscaler
}

// Rows, help and marks for what is chosen now. The strings live in the temp
// allocator.
menu_page :: proc(m: ^Menu_State) {
	waits := menu_waiting(m, .Next_Start)
	for r in Option_Row {
		m.rows[r] = {label = option_label(r), value = option_value(&m.opts, r), marked = waits & option_settings(r) != {}}
	}
	m.rows[RESUME] = {label = "Back to the game", button = true}
	m.rows[QUIT] = {label = m.sure ? "Quit game: press again" : "Quit game", button = true}
	p := &m.page
	p.rows, p.alpha = m.rows[:], ALPHA
	p.mark = waits != {} ? "* Used the next time you start the game" : ""
	p.keys = "Arrows/D-pad: choose  Esc/B: back  Hold Tab/Y: see the picture"
	p.status, p.warn = m.problem, m.problem != ""
	if !p.warn {p.status = menu_status(gs.output, m.vulkan)}
	switch p.sel {
	case RESUME: p.help = "Save these options and go on."
	case QUIT: p.help = "Save these options and exit. What the game has not saved to its memory card is lost."
	case:
		r := Option_Row(p.sel)
		note := ""
		switch menu_applies(m, r) {
		case .Now:
			if r == .Subtitles {note = " Changes from the next line on."}
		case .On_Close: note = " Changes when you go back to the game."
		case .Next_Start: note = " Changes the next time you start the game."
		}
		p.help = fmt.tprintf("%s%s", option_help(&m.opts, r), note)
	}
}

// The picture's size and how it reaches the window.
menu_status :: proc(o: gs.Output, vulkan: bool) -> string {
	if o.from.x == 0 || o.from.y == 0 {return "Paused"}
	how := vulkan ? "linear" : "software renderer"
	#partial switch o.by {
	case .Fsr1: how = "FSR 1"
	case .Fsr3: how = "FSR 3"
	}
	return fmt.tprintf("Paused. Picture: %dx%d, shown at %dx%d (%s)", o.from.x, o.from.y, o.to.x, o.to.y, how)
}

// What a press does. An option is only changed here: the caller applies it.
menu_press :: proc(m: ^Menu_State, a: Ui_Action) -> Menu_Event {
	sure := m.sure
	if a != .None {m.sure, m.problem = false, ""}
	p := &m.page
	switch a {
	case .None:
	case .Up, .Down: ui_move(p, a)
	case .Left, .Right:
		if p.sel < RESUME {
			option_change(&m.opts, Option_Row(p.sel), a == .Left ? -1 : 1)
			return .Changed
		}
	case .Accept:
		switch p.sel {
		case RESUME: return .Resume
		case QUIT:
			if sure {return .Quit}
			m.sure = true
		case:
			option_change(&m.opts, Option_Row(p.sel), 1)
			return .Changed
		}
	case .Back, .Start: return .Resume
	}
	return .None
}

// ------------------------------------------------------------ during the hold

// Give the running game what it can take now.
@(private = "file")
menu_apply :: proc() {
	c, run := &menu.cfg, &menu.running
	upscaler := menu_upscaler(&menu.state)
	if menu.vulkan && (upscaler != run.upscaler || c.sharpness != run.sharpness) {
		by := [Upscaler]gs.Upscaler{.Linear = .Linear, .Fsr1 = .Fsr1, .Fsr3 = .Fsr3}
		if !host.output_scaling(by[upscaler], c.sharpness) && upscaler == .Fsr3 {
			menu.problem = "FSR 3 does not work on this graphics card."
		}
		run.upscaler, run.sharpness = upscaler, c.sharpness
	}
	if c.fullscreen != run.fullscreen {
		if display_switch(c.fullscreen) {
			run.fullscreen = c.fullscreen
			sdl.ShowCursor(sdl.ENABLE)
		} else {
			c.fullscreen = run.fullscreen
			menu.problem = "Windows did not switch the display."
		}
	}
	if menu.captions && c.subtitles != run.subtitles {
		loc_subtitles_set(c.subtitles)
		run.subtitles = c.subtitles
	}
	run.launcher = c.launcher // only read before the game starts
}

@(private = "file")
menu_event :: proc(ev: ^sdl.Event) {
	#partial switch ev.type {
	case .KEYDOWN:
		if ev.key.repeat == 0 && ev.key.keysym.scancode == .F11 {
			display_f11()
			sdl.ShowCursor(sdl.ENABLE)
			menu.cfg.fullscreen, menu.running.fullscreen = display_fullscreen(), display_fullscreen()
			return
		}
		if ev.key.keysym.scancode == .TAB {menu.look = true}
	case .KEYUP:
		if ev.key.keysym.scancode == .TAB {menu.look = false}
	case .CONTROLLERBUTTONDOWN:
		#partial switch sdl.GameControllerButton(ev.cbutton.button) {
		case .Y: menu.look = true
		case .TOUCHPAD: menu.done = true
		}
	case .CONTROLLERBUTTONUP:
		if sdl.GameControllerButton(ev.cbutton.button) == .Y {menu.look = false}
	case .WINDOWEVENT:
		if ev.window.event == .FOCUS_LOST {menu.look = false} // its release goes elsewhere
	}
	x, y := -1, -1
	if ev.type == .MOUSEMOTION {x, y = menu_point(ev.motion.x, ev.motion.y)}
	if ev.type == .MOUSEBUTTONDOWN {x, y = menu_point(ev.button.x, ev.button.y)}
	switch menu_press(&menu.state, ui_action(ev, &menu.stick, &menu.page, x, y)) {
	case .None:
	case .Changed: menu_apply()
	case .Resume: menu.done = true
	case .Quit:
		// As closing the window does; menu_quit saves.
		quit := sdl.Event{type = .QUIT}
		sdl.PushEvent(&quit)
	}
}

// A point of the window on the page; -1, -1 off it.
@(private = "file")
menu_point :: proc(x, y: i32) -> (int, int) {
	return menu_page_point({x, y}, menu.at, menu.size)
}

menu_page_point :: proc(p, at, size: [2]i32) -> (int, int) {
	if size.x <= 0 || size.y <= 0 {return -1, -1}
	d := p - at
	if d.x < 0 || d.y < 0 || d.x >= size.x || d.y >= size.y {return -1, -1}
	return int(d.x) * UI_W / int(size.x), int(d.y) * UI_H / int(size.y)
}

// Where the page goes in a window of w x h pixels: the largest whole multiple
// that fits, so its small letters stay sharp, or shrunk into a smaller window.
menu_place :: proc(w, h: i32) -> (at, size: [2]i32) {
	n := min(w / UI_W, h / UI_H)
	if n >= 1 {
		size = {UI_W, UI_H} * n
	} else {
		size = {w, w * UI_H / UI_W}
		if size.y > h {size = {h * UI_W / UI_H, h}}
	}
	return ({w, h} - size) / 2, size
}

@(private = "file")
menu_frame :: proc(w, h: i32) -> bool {
	free_all(context.temp_allocator)
	if menu.done {return false}
	menu_page(&menu.state)
	menu.at, menu.size = menu_place(w, h)
	if menu.look {
		ui_draw_strip(menu.px, &menu.page)
	} else {
		ui_draw(menu.px, &menu.page)
	}
	gs.overlay = {
		px    = menu.px,
		w     = UI_W,
		h     = UI_H,
		x     = menu.at.x,
		y     = menu.at.y,
		dw    = menu.size.x,
		dh    = menu.size.y,
		shade = menu.look ? 0 : SHADE,
	}
	return true
}
