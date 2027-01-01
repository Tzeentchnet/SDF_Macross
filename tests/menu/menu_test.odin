// The menu over the running game (port/src/menu.odin), without its window: the
// options it shares with the options window, what each press does, what waits
// for the next start, and that every text fits its page.
package menu_test

import "core:strings"
import "core:testing"
import sdl "vendor:sdl2"
import port "game:src"
import "ps:core"
import gs "ps:ps2/gs"

RESUME :: port.MENU_ROWS - 2
QUIT :: port.MENU_ROWS - 1

// Characters of a value before its right arrow, as draw_row cuts it.
VALUE_ROOM :: (port.UI_W - 60 - (port.UI_LEFT_ARROW_X + 14)) / core.FONT_GLYPH

@(private)
state :: proc(vulkan := true, captions := true, mods: []port.Loc_Mod = nil, upscaler := port.CONFIG_DEFAULT.upscaler) -> ^port.Menu_State {
	m := new(port.Menu_State, context.temp_allocator)
	m.cfg = port.CONFIG_DEFAULT
	m.cfg.upscaler = upscaler
	m.running = m.cfg
	m.fsr3 = upscaler == .Fsr3
	m.vulkan, m.captions = vulkan, captions
	m.opts = port.options_make(&m.cfg, mods)
	port.menu_page(m)
	return m
}

// Choose row and press a, as the menu does between two pictures.
@(private)
press :: proc(m: ^port.Menu_State, row: int, a: port.Ui_Action) -> port.Menu_Event {
	m.page.sel = row
	ev := port.menu_press(m, a)
	port.menu_page(m)
	return ev
}

@(private)
marked :: proc(m: ^port.Menu_State) -> (out: bit_set[port.Option_Row]) {
	for r in port.Option_Row {if m.rows[r].marked {out += {r}}}
	return
}

@(test)
presses :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	testing.expect_value(t, press(m, 0, .Up), port.Menu_Event.None)
	testing.expect_value(t, m.page.sel, QUIT)
	testing.expect_value(t, press(m, QUIT, .Down), port.Menu_Event.None)
	testing.expect_value(t, m.page.sel, 0)

	scale := int(port.Option_Row.Scale)
	testing.expect_value(t, press(m, scale, .Right), port.Menu_Event.Changed)
	testing.expect_value(t, press(m, scale, .Accept), port.Menu_Event.Changed)
	testing.expect_value(t, m.cfg.scale, 3)
	testing.expect_value(t, press(m, scale, .Left), port.Menu_Event.Changed)
	testing.expect_value(t, m.cfg.scale, 2)
	testing.expect_value(t, m.running.scale, 1) // the caller's to change

	// The two buttons have no value to change.
	for row in ([2]int{RESUME, QUIT}) {
		for a in ([2]port.Ui_Action{.Left, .Right}) {testing.expect_value(t, press(m, row, a), port.Menu_Event.None)}
	}
	testing.expect_value(t, press(m, RESUME, .Accept), port.Menu_Event.Resume)
	testing.expect_value(t, press(m, scale, .Back), port.Menu_Event.Resume)
	testing.expect_value(t, press(m, QUIT, .Start), port.Menu_Event.Resume)
}

// Every upscaler is on offer, and left undoes right, whatever the run began with.
@(test)
every_upscaler_can_be_chosen :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	row := int(port.Option_Row.Upscaler)
	for began in port.Upscaler {
		m := state(upscaler = began)
		seen: bit_set[port.Upscaler]
		for _ in port.Upscaler {
			from := m.cfg.upscaler
			press(m, row, .Right)
			seen += {m.cfg.upscaler}
			press(m, row, .Left)
			testing.expect_value(t, m.cfg.upscaler, from)
			press(m, row, .Accept)
		}
		testing.expect_value(t, seen, ~bit_set[port.Upscaler]{})
		testing.expect_value(t, m.cfg.upscaler, began)
	}
	m := state(upscaler = .Fsr3)
	press(m, int(port.Option_Row.Sharpness), .Left)
	press(m, int(port.Option_Row.Scale), .Right)
	testing.expect_value(t, m.cfg.upscaler, port.Upscaler.Fsr3)
	testing.expect(t, .Upscaler not_in m.cfg.dirty)
}

// The renderer must start with FSR 3: a run that did switches to it and back at
// once, and in any other it waits while the game keeps the upscaler it has.
@(test)
fsr3_waits_unless_the_run_began_with_it :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	row := int(port.Option_Row.Upscaler)
	choose :: proc(m: ^port.Menu_State, u: port.Upscaler) {
		for _ in port.Upscaler {
			if m.cfg.upscaler == u {return}
			press(m, int(port.Option_Row.Upscaler), .Right)
			m.running.upscaler = port.menu_upscaler(m) // as menu_apply does
		}
	}
	for began in port.Upscaler {
		m := state(upscaler = began)
		for has in ([?]port.Upscaler{.Linear, .Fsr1}) {
			choose(m, has)
			press(m, row, .None) // its help, when nothing had to change
			testing.expect_value(t, m.running.upscaler, has)
			testing.expect_value(t, marked(m), bit_set[port.Option_Row]{})
			testing.expect(t, !strings.contains(m.page.help, "next time"))
			if began != .Fsr3 && has == .Linear {
				// Left from linear goes to FSR 3 without passing FSR 1.
				press(m, row, .Left)
				testing.expect_value(t, m.cfg.upscaler, port.Upscaler.Fsr3)
				testing.expect_value(t, port.menu_upscaler(m), has)
				press(m, row, .Right)
			}
		}
		choose(m, .Fsr3)
		waits := began != .Fsr3
		testing.expect_value(t, m.running.upscaler, waits ? port.Upscaler.Fsr1 : port.Upscaler.Fsr3)
		testing.expect_value(t, marked(m), waits ? bit_set[port.Option_Row]{.Preset, .Upscaler} : {})
		testing.expect_value(t, m.page.mark != "", waits)
		testing.expect_value(t, strings.contains(m.page.help, "next time"), waits)
		testing.expect_value(t, port.menu_waiting(m, .Next_Start), waits ? bit_set[port.Config_Option]{.Upscaler} : {})
		// What does not wait still reaches the game.
		press(m, int(port.Option_Row.Sharpness), .Left)
		testing.expect_value(t, port.menu_waiting(m, .Now), bit_set[port.Config_Option]{.Sharpness})
		press(m, int(port.Option_Row.Scale), .Right)
		testing.expect_value(t, port.menu_waiting(m, .On_Close), bit_set[port.Config_Option]{.Scale})
	}
	// Software draws without any of it.
	m := state(vulkan = false, upscaler = .Fsr3)
	press(m, row, .Right)
	testing.expect_value(t, port.menu_upscaler(m), port.Upscaler.Fsr3)
	testing.expect(t, .Upscaler in marked(m))
}

@(test)
quit_needs_two_presses :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	testing.expect_value(t, press(m, QUIT, .Accept), port.Menu_Event.None)
	testing.expect_value(t, m.rows[QUIT].label, "Quit game: press again")
	testing.expect_value(t, press(m, QUIT, .None), port.Menu_Event.None) // the mouse moved, a key was let go
	testing.expect_value(t, press(m, QUIT, .Accept), port.Menu_Event.Quit)

	// Anything between the two asks again.
	for a in ([4]port.Ui_Action{.Up, .Down, .Left, .Right}) {
		m = state()
		press(m, QUIT, .Accept)
		press(m, QUIT, a)
		testing.expect_value(t, m.rows[QUIT].label, "Quit game")
		testing.expect_value(t, press(m, QUIT, .Accept), port.Menu_Event.None)
	}
}

@(test)
what_waits_is_marked :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	testing.expect_value(t, m.page.mark, "")
	// Taken now, or as the menu closes.
	press(m, int(port.Option_Row.Sharpness), .Left)
	press(m, int(port.Option_Row.Subtitles), .Right)
	press(m, int(port.Option_Row.Scale), .Right)
	testing.expect_value(t, marked(m), bit_set[port.Option_Row]{})
	testing.expect_value(t, port.menu_waiting(m, .Now), bit_set[port.Config_Option]{.Sharpness, .Subtitles})
	testing.expect_value(t, port.menu_waiting(m, .On_Close), bit_set[port.Config_Option]{.Scale})
	// At the next start, and no longer once set back.
	press(m, int(port.Option_Row.Renderer), .Right)
	press(m, int(port.Option_Row.Aspect), .Right)
	testing.expect_value(t, marked(m), bit_set[port.Option_Row]{.Renderer, .Aspect})
	testing.expect(t, m.page.mark != "")
	press(m, int(port.Option_Row.Renderer), .Left)
	press(m, int(port.Option_Row.Aspect), .Left)
	testing.expect_value(t, marked(m), bit_set[port.Option_Row]{})
	testing.expect_value(t, m.page.mark, "")

	// Software draws at one size and scales one way, and without the text
	// hooks nothing can switch the captions.
	m = state(vulkan = false, captions = false)
	press(m, int(port.Option_Row.Sharpness), .Left)
	press(m, int(port.Option_Row.Scale), .Right)
	press(m, int(port.Option_Row.Subtitles), .Right)
	testing.expect_value(t, marked(m), bit_set[port.Option_Row]{.Sharpness, .Preset, .Scale, .Subtitles})
}

@(test)
a_problem_is_shown_until_the_next_press :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	m.problem = "Not enough graphics memory for 8x: still at 1x."
	press(m, 0, .None)
	testing.expect_value(t, m.page.status, m.problem)
	testing.expect(t, m.page.warn)
	press(m, 0, .Down)
	testing.expect(t, !m.page.warn && strings.has_prefix(m.page.status, "Paused"))
}

@(test)
status_says_how_the_picture_is_shown :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	testing.expect_value(t, port.menu_status({}, true), "Paused")
	o := gs.Output{from = {640, 448}, to = {1920, 1440}, by = .Fsr1}
	testing.expect_value(t, port.menu_status(o, true), "Paused. Picture: 640x448, shown at 1920x1440 (FSR 1)")
	o.by = .Fsr3
	testing.expect_value(t, port.menu_status(o, true), "Paused. Picture: 640x448, shown at 1920x1440 (FSR 3)")
	o.by = .Linear
	testing.expect_value(t, port.menu_status(o, true), "Paused. Picture: 640x448, shown at 1920x1440 (linear)")
	testing.expect_value(t, port.menu_status(o, false), "Paused. Picture: 640x448, shown at 1920x1440 (software renderer)")
}

@(private)
fits :: proc(t: ^testing.T, what, s: string, room: int, loc := #caller_location) {
	testing.expectf(t, len(s) <= room, "%s: %d characters, room for %d: %q", what, len(s), room, s, loc = loc)
	for r in s {testing.expectf(t, r >= 32 && r < 127, "%s: the font has no %r: %q", what, r, s, loc = loc)}
}

@(private)
page_fits :: proc(t: ^testing.T, m: ^port.Menu_State, loc := #caller_location) {
	p := &m.page
	fits(t, "status", p.status, port.UI_LINE, loc)
	fits(t, "mark", p.mark, port.UI_LINE + 1, loc)
	fits(t, "keys", p.keys, port.UI_LINE, loc)
	fits(t, "help", p.help, 3 * port.UI_LINE, loc)
	testing.expectf(t, len(port.ui_wrap(p.help, port.UI_LINE)) <= 3, "help over three lines: %q", p.help, loc = loc)
	r := p.rows[p.sel]
	if r.button {return}
	fits(t, "label", r.label, (port.UI_LEFT_ARROW_X - port.UI_LEFT) / core.FONT_GLYPH, loc)
	fits(t, "value", r.value, VALUE_ROOM, loc)
	testing.expect(t, r.label != "" && r.value != "" && p.help != "", loc = loc)
}

// Every value of every option, in each case of when it applies, with the
// languages that ship.
@(test)
every_text_fits :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	mods := port.loc_mods(".")
	testing.expect(t, len(mods) > 0)
	for vulkan in ([2]bool{false, true}) {
		for captions in ([2]bool{false, true}) {
			m := state(vulkan, captions, mods)
			testing.expect(t, len(m.opts.choices) > 1)
			m.cfg.scale = 8 // the longest sizes
			for r in port.Option_Row {
				for _ in 0 ..< 12 {
					press(m, int(r), .Right)
					page_fits(t, m)
				}
				for _ in 0 ..< 12 {
					press(m, int(r), .Left)
					page_fits(t, m)
				}
			}
			for row in ([2]int{RESUME, QUIT}) {
				press(m, row, .None)
				page_fits(t, m)
			}
			press(m, QUIT, .Accept)
			page_fits(t, m)
		}
	}
	fits(t, "status", port.menu_status({{5120, 3584}, {7680, 4320}, .Linear}, false), port.UI_LINE)
	// The rows leave room for three lines of help above the keys.
	last := port.UI_H
	p := &state().page
	for port.ui_row_at(p, last) < 0 {last -= 1}
	testing.expect_value(t, port.ui_row_at(p, last), QUIT)
	testing.expect(t, last + 4 + 14 + 3 * 11 <= port.UI_H - 18)
}

@(test)
sharpness_steps :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	c := port.CONFIG_DEFAULT
	o := port.options_make(&c, nil)
	step :: proc(o: ^port.Options, from, dir: int) -> (int, bool) {
		o.cfg.sharpness, o.cfg.dirty = from, {}
		port.option_change(o, .Sharpness, dir)
		return o.cfg.sharpness, .Sharpness in o.cfg.dirty
	}
	Step :: struct {
		from, dir, to: int,
	}
	for s in ([?]Step{{90, 1, 100}, {90, -1, 80}, {100, 1, 100}, {0, -1, 0}, {93, 1, 100}, {93, -1, 90}, {5, -1, 0}, {5, 1, 10}}) {
		got, dirty := step(&o, s.from, s.dir)
		testing.expectf(t, got == s.to && dirty == (s.from != s.to), "%d by %d: %d, changed %v", s.from, s.dir, got, dirty)
	}
}

// The page keeps to whole multiples while one fits, centred.
@(test)
page_place_and_points :: proc(t: ^testing.T) {
	Place :: struct {
		w, h:     i32,
		at, size: [2]i32,
	}
	for c in ([?]Place {
		{640, 480, {0, 0}, {640, 480}},
		{1919, 1440, {319, 240}, {1280, 960}},
		{3440, 1440, {760, 0}, {1920, 1440}},
		{500, 360, {10, 0}, {480, 360}},
		{320, 900, {0, 330}, {320, 240}},
	}) {
		at, size := port.menu_place(c.w, c.h)
		testing.expectf(t, at == c.at && size == c.size, "%dx%d: at %v, size %v", c.w, c.h, at, size)
		x, y := port.menu_page_point(at, at, size)
		testing.expect(t, x == 0 && y == 0)
		x, y = port.menu_page_point(at + size - 1, at, size)
		testing.expect(t, x < port.UI_W && x >= port.UI_W - 2 && y < port.UI_H && y >= port.UI_H - 2)
		for p in ([2][2]i32{at - {1, 0}, at + size}) {
			x, y = port.menu_page_point(p, at, size)
			testing.expect(t, x == -1 && y == -1)
		}
	}
	x, y := port.menu_page_point({5, 5}, {0, 0}, {0, 0}) // before the first picture
	testing.expect(t, x == -1 && y == -1)
}

@(private)
action :: proc(ev: sdl.Event, stick: ^port.Ui_Stick, p: ^port.Ui_Page, x := -1, y := -1) -> port.Ui_Action {
	ev := ev
	return port.ui_action(&ev, stick, p, x, y)
}

@(test)
keys_and_stick :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	p := &state().page
	stick: port.Ui_Stick
	key :: proc(k: sdl.Keycode, repeat: u8 = 0) -> (ev: sdl.Event) {
		ev.type = .KEYDOWN
		ev.key.keysym.sym, ev.key.repeat = k, repeat
		return
	}
	testing.expect_value(t, action(key(.DOWN, 1), &stick, p), port.Ui_Action.Down) // held, it goes on
	testing.expect_value(t, action(key(.RETURN), &stick, p), port.Ui_Action.Accept)
	testing.expect_value(t, action(key(.RETURN, 1), &stick, p), port.Ui_Action.None)
	testing.expect_value(t, action(key(.ESCAPE), &stick, p), port.Ui_Action.Back)
	// The key that opened the menu is still down: its repeats do not close it.
	testing.expect_value(t, action(key(.ESCAPE, 1), &stick, p), port.Ui_Action.None)

	push :: proc(v: i16) -> (ev: sdl.Event) {
		ev.type = .CONTROLLERAXISMOTION
		ev.caxis.axis, ev.caxis.value = u8(sdl.GameControllerAxis.LEFTY), v
		return
	}
	testing.expect_value(t, action(push(9000), &stick, p), port.Ui_Action.None)
	testing.expect_value(t, action(push(20000), &stick, p), port.Ui_Action.Down)
	testing.expect_value(t, action(push(32000), &stick, p), port.Ui_Action.None) // the same push
	testing.expect_value(t, action(push(0), &stick, p), port.Ui_Action.None)
	testing.expect_value(t, action(push(-20000), &stick, p), port.Ui_Action.Up)
}

@(test)
mouse :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	p := &m.page
	stick: port.Ui_Stick
	row_middle :: proc(p: ^port.Ui_Page, row: int) -> int {
		first, last := -1, -1
		for y in 0 ..< port.UI_H {
			if port.ui_row_at(p, y) == row {
				if first < 0 {first = y}
				last = y
			}
		}
		return (first + last) / 2
	}
	move, click: sdl.Event
	move.type, click.type = .MOUSEMOTION, .MOUSEBUTTONDOWN
	click.button.button = sdl.BUTTON_LEFT
	for row in 0 ..< port.MENU_ROWS {
		y := row_middle(p, row)
		p.sel = (row + 1) % port.MENU_ROWS
		testing.expect_value(t, action(move, &stick, p, 200, y), port.Ui_Action.None)
		testing.expect_value(t, p.sel, row)
		testing.expect_value(t, action(click, &stick, p, 200, y), port.Ui_Action.Accept)
		want := row < RESUME ? port.Ui_Action.Left : .Accept // a button has no arrows
		testing.expect_value(t, action(click, &stick, p, port.UI_LEFT_ARROW_X, y), want)
		want = row < RESUME ? .Right : .Accept
		testing.expect_value(t, action(click, &stick, p, port.UI_RIGHT_ARROW_X, y), want)
	}
	// Off the page, or on none of its rows, nothing is chosen or pressed.
	p.sel = 3
	action(move, &stick, p)
	testing.expect_value(t, p.sel, 3)
	testing.expect_value(t, action(click, &stick, p), port.Ui_Action.None)
	testing.expect_value(t, action(click, &stick, p, 200, 5), port.Ui_Action.None)
}

@(test)
controller_combination :: proc(t: ^testing.T) {
	p: core.Net_Input
	p.buttons = {.Select, .Up}
	port.menu_pad(&p)
	testing.expect_value(t, p.buttons, core.Buttons{.Select, .Up}) // the game's own Select
	p.buttons = {.Select, .Start, .Up}
	port.menu_pad(&p)
	testing.expect_value(t, p.buttons, core.Buttons{.Up})
}

// While the picture is looked at, only the chosen row covers it.
@(test)
strip_leaves_the_picture_clear :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	m := state()
	px := make([]u32, port.UI_W * port.UI_H)
	port.ui_draw(px, &m.page)
	for v in px {
		if v >> 24 < 200 {
			testing.expectf(t, false, "a clear pixel %08x in the page", v)
			break
		}
	}
	port.ui_draw_strip(px, &m.page)
	top := port.UI_H
	for v, i in px {if v >> 24 != 0 {top = min(top, i / port.UI_W)}}
	testing.expect(t, top >= port.UI_H - 40 && top < port.UI_H - 10)
}
