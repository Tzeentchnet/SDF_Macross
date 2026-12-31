// The page of options that the options window (launcher.odin) and the menu in
// the game (menu.odin) both draw, in software with the framework's 8x8 font,
// and what the keyboard, controller and mouse do on it.
package main

import "core:strings"
import "ps:core"
import sdl "vendor:sdl2"

// The page's size; it is enlarged to the window.
UI_W :: 640
UI_H :: 480
UI_GLYPH :: 2 // scale of the large text: 16-pixel characters
UI_LEFT :: 40
@(private = "file") ROW_Y0 :: 92
@(private = "file") ROW_H :: 24
@(private = "file") VALUE_X :: 300
UI_LEFT_ARROW_X :: VALUE_X - 14
UI_RIGHT_ARROW_X :: UI_W - 52
@(private = "file") ARROW_HIT_PAD :: 8
UI_LINE :: (UI_W - 2 * UI_LEFT) / core.FONT_GLYPH // characters across the page

UI_BG :: 0x0b1020
UI_PANEL :: 0x141c34
UI_SEL :: 0x23407a
UI_TEXT :: 0xffd8e0f0
UI_DIM :: 0xff7f8aa8
UI_ACCENT :: 0xff5fb0ff
UI_WARN :: 0xffffc060

Ui_Row :: struct {
	label, value: string,
	button:       bool, // large, below the options, with no value
	marked:       bool, // see Ui_Page.mark
}

Ui_Page :: struct {
	status: string, // under the title
	warn:   bool, // status is a problem
	mark:   string, // what the star at a marked row means; "" when none is
	rows:   []Ui_Row,
	sel:    int,
	help:   string, // the selected row's
	keys:   string,
	alpha:  u32, // 0..255, how solid the page is
}

@(private = "file")
row_y :: proc(p: ^Ui_Page, i: int) -> int {
	return ROW_Y0 + i * ROW_H + (p.rows[i].button ? 10 : 0)
}

ui_fill :: proc(px: []u32, x, y, w, h: int, c: u32) {
	for yy in max(y, 0) ..< min(y + h, UI_H) {
		for xx in max(x, 0) ..< min(x + w, UI_W) {px[yy * UI_W + xx] = c}
	}
}

ui_text :: proc(px: []u32, x, y: int, s: string, c: u32, scale := UI_GLYPH, max_chars := 1000) {
	n := 0
	for r in s {
		if n >= max_chars {break}
		if r < 0x80 {
			core.font_glyph(px, UI_W, u8(r), x + n * core.FONT_GLYPH * scale, y, c, scale)
		}
		n += 1
	}
}

// Wrap s to lines of at most n characters at spaces.
ui_wrap :: proc(s: string, n: int) -> []string {
	lines := make([dynamic]string, context.temp_allocator)
	rest := s
	for len(rest) > n {
		cut := strings.last_index_byte(rest[:n + 1], ' ')
		if cut <= 0 {cut = n}
		append(&lines, rest[:cut])
		rest = strings.trim_left_space(rest[cut:])
	}
	if rest != "" {append(&lines, rest)}
	return lines[:]
}

@(private = "file")
draw_row :: proc(px: []u32, r: Ui_Row, y: int, selected: bool, alpha: u32) {
	if selected {ui_fill(px, UI_LEFT - 8, y - 4, UI_W - 2 * (UI_LEFT - 8), ROW_H, alpha << 24 | UI_SEL)}
	if r.button {
		ui_text(px, UI_LEFT, y, r.label, UI_ACCENT)
		return
	}
	y := y + 4 // small letters, in the middle of the row
	if r.marked {ui_text(px, UI_LEFT - core.FONT_GLYPH, y, "*", UI_ACCENT, 1)}
	ui_text(px, UI_LEFT, y, r.label, UI_TEXT, 1)
	if selected {ui_text(px, UI_LEFT_ARROW_X, y, "<", UI_ACCENT, 1)}
	ui_text(px, VALUE_X, y, r.value, UI_TEXT, 1, (UI_W - 60 - VALUE_X) / core.FONT_GLYPH)
	if selected {ui_text(px, UI_RIGHT_ARROW_X, y, ">", UI_ACCENT, 1)}
}

ui_draw :: proc(px: []u32, p: ^Ui_Page) {
	a := p.alpha << 24
	ui_fill(px, 0, 0, UI_W, UI_H, a | UI_BG)
	ui_text(px, UI_LEFT, 22, TITLE, UI_ACCENT, 2, 34)
	ui_text(px, UI_LEFT, 46, p.status, p.warn ? UI_WARN : UI_DIM, 1, UI_LINE)
	if p.mark != "" {ui_text(px, UI_LEFT - core.FONT_GLYPH, 64, p.mark, UI_ACCENT, 1, UI_LINE + 1)}
	bottom := row_y(p, len(p.rows) - 1) + ROW_H
	ui_fill(px, UI_LEFT - 12, ROW_Y0 - 8, UI_W - 2 * (UI_LEFT - 12), bottom - ROW_Y0 + 8, a | UI_PANEL)
	for r, i in p.rows {draw_row(px, r, row_y(p, i), i == p.sel, p.alpha)}
	for line, i in ui_wrap(p.help, UI_LINE) {
		if i >= 3 {break}
		ui_text(px, UI_LEFT, bottom + 14 + i * 11, line, UI_DIM, 1)
	}
	ui_text(px, UI_LEFT, UI_H - 18, p.keys, UI_DIM, 1, UI_LINE)
}

// Only the selected row, at the foot of the page, for a look at the picture.
ui_draw_strip :: proc(px: []u32, p: ^Ui_Page) {
	ui_fill(px, 0, 0, UI_W, UI_H, 0)
	draw_row(px, p.rows[p.sel], UI_H - ROW_H, true, p.alpha)
}

// The row at a point of the page, -1 none.
ui_row_at :: proc(p: ^Ui_Page, y: int) -> int {
	for _, i in p.rows {
		if top := row_y(p, i) - 4; y >= top && y < top + ROW_H {return i}
	}
	return -1
}

ui_arrow_direction :: proc(x: int) -> int {
	if x >= UI_LEFT_ARROW_X - ARROW_HIT_PAD &&
	   x < UI_LEFT_ARROW_X + core.FONT_GLYPH + ARROW_HIT_PAD {
		return -1
	}
	if x >= UI_RIGHT_ARROW_X - ARROW_HIT_PAD &&
	   x < UI_RIGHT_ARROW_X + core.FONT_GLYPH + ARROW_HIT_PAD {
		return 1
	}
	return 0
}

Ui_Action :: enum {
	None,
	Up,
	Down,
	Left,
	Right,
	Accept,
	Back,
	Start,
}

// Where the left stick was pushed, so one push is one step.
Ui_Stick :: struct {
	at: Ui_Action,
}

// What an event does on the page; the mouse, at (x, y) on it, also moves the
// selection.
ui_action :: proc(ev: ^sdl.Event, stick: ^Ui_Stick, p: ^Ui_Page, x, y: int) -> Ui_Action {
	#partial switch ev.type {
	case .KEYDOWN:
		#partial switch ev.key.keysym.sym {
		case .UP, .W: return .Up
		case .DOWN, .S: return .Down
		case .LEFT, .A: return .Left
		case .RIGHT, .D: return .Right
		case .RETURN, .KP_ENTER, .SPACE:
			if ev.key.repeat == 0 {return .Accept}
		case .ESCAPE:
			if ev.key.repeat == 0 {return .Back}
		case .F5: return .Start
		}
	case .CONTROLLERBUTTONDOWN:
		#partial switch sdl.GameControllerButton(ev.cbutton.button) {
		case .DPAD_UP: return .Up
		case .DPAD_DOWN: return .Down
		case .DPAD_LEFT: return .Left
		case .DPAD_RIGHT: return .Right
		case .A: return .Accept
		case .B, .BACK: return .Back
		case .START: return .Start
		}
	case .CONTROLLERAXISMOTION:
		if sdl.GameControllerAxis(ev.caxis.axis) == .LEFTY {
			at := Ui_Action.None
			if ev.caxis.value < -16000 {at = .Up}
			if ev.caxis.value > 16000 {at = .Down}
			defer stick.at = at
			if at != stick.at {return at}
		}
	case .MOUSEMOTION:
		if row := ui_row_at(p, y); row >= 0 {p.sel = row}
	case .MOUSEBUTTONDOWN:
		if ev.button.button == sdl.BUTTON_LEFT && ui_row_at(p, y) == p.sel {
			if !p.rows[p.sel].button {
				switch ui_arrow_direction(x) {
				case -1: return .Left
				case 1: return .Right
				}
			}
			return .Accept
		}
	case .MOUSEWHEEL:
		if ev.wheel.y != 0 {return ev.wheel.y > 0 ? .Up : .Down}
	}
	return .None
}

// The selection after Up or Down.
ui_move :: proc(p: ^Ui_Page, a: Ui_Action) {
	n := len(p.rows)
	#partial switch a {
	case .Up: p.sel = (p.sel + n - 1) % n
	case .Down: p.sel = (p.sel + 1) % n
	}
}
