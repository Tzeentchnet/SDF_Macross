// Window handling the runtime leaves to ports: a sharp picture and a window
// of the right size on a scaled display, starting in borderless fullscreen,
// and F11 to toggle it while playing, as the game's menu can (menu.odin).
// (Alt+Enter is not used: Return is the keyboard's Start button.)
package main

import "core:fmt"
import win "core:sys/windows"
import "ps:core"
import cpu "ps:ps2/cpu"
import host "ps:ps2/host"
import sdl "vendor:sdl2"

@(private = "file")
display: struct {
	fullscreen: bool,
	applied:    bool,
	held:       bool,
}

display_init :: proc(fullscreen: bool) {
	display = {fullscreen = fullscreen}
	host.window_fit = display_fit
}

// Tell Windows that the port draws in the monitor's own pixels; it must come
// before any window. Otherwise, with display scaling on, Windows shows the
// port a smaller monitor and enlarges its picture, which blurs it. It fails,
// and changes nothing, where the player set a scaling override in the
// program's properties.
display_dpi_aware :: proc() {
	if !win.SetProcessDpiAwarenessContext(win.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) {
		// Windows 10 before version 1703.
		win.SetProcessDpiAwarenessContext(win.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE)
	}
}

// The size to open a window at whose size without display scaling is w x h.
// SDL centres new windows on the primary monitor.
display_fit :: proc(w, h: i32) -> (i32, i32) {
	monitor := win.MonitorFromPoint({}, .MONITOR_DEFAULTTOPRIMARY)
	info := win.MONITORINFO {
		cbSize = size_of(win.MONITORINFO),
	}
	dpi, dpi_y: win.UINT
	if !win.GetMonitorInfoW(monitor, &info) || win.GetDpiForMonitor(monitor, .MDT_EFFECTIVE_DPI, &dpi, &dpi_y) != 0 {return w, h}
	title := win.GetSystemMetricsForDpi(win.SM_CYCAPTION, dpi) + win.GetSystemMetricsForDpi(win.SM_CYSIZEFRAME, dpi) +
		win.GetSystemMetricsForDpi(win.SM_CXPADDEDBORDER, dpi)
	return window_size(w, h, dpi, info.rcMonitor, info.rcWork, title)
}

// w x h enlarged by the monitor's scaling (96 dpi is 100%), or as much as
// leaves a centred window clear of the taskbar and its title bar on screen,
// in the same shape.
window_size :: proc(w, h: i32, dpi: u32, monitor, work: win.RECT, title: i32) -> (i32, i32) {
	side := max(work.left - monitor.left, monitor.right - work.right, 0)
	above := max(work.top - monitor.top, 0) + title
	room_w := monitor.right - monitor.left - 2 * side
	room_h := monitor.bottom - monitor.top - 2 * max(above, monitor.bottom - work.bottom)
	if w <= 0 || h <= 0 || room_w <= 0 || room_h <= 0 {return w, h}
	scale := min(f64(dpi) / 96, f64(room_w) / f64(w), f64(room_h) / f64(h))
	return i32(f64(w) * scale + 0.5), i32(f64(h) * scale + 0.5)
}

// The game's window. The runtime keeps its handle private; it is the only
// window open once the launcher's has closed, so take the newest live id.
display_window :: proc() -> ^sdl.Window {
	if w := sdl.GetKeyboardFocus(); w != nil {return w}
	if w := sdl.GetMouseFocus(); w != nil {return w}
	for id := u32(16); id >= 1; id -= 1 {
		if w := sdl.GetWindowFromID(id); w != nil {return w}
	}
	return nil
}

@(private = "file")
display_set :: proc(on: bool) -> bool {
	w := display_window()
	if w == nil {return false}
	// Switching can take a good part of a second: its own time in the log.
	t := cpu.prof_start()
	defer cpu.prof_end(.EVENTS, t)
	if sdl.SetWindowFullscreen(w, on ? sdl.WINDOW_FULLSCREEN_DESKTOP : {}) != 0 {return false}
	sdl.ShowCursor(on ? sdl.DISABLE : sdl.ENABLE)
	runlog_note(.Fullscreen)
	return true
}

display_fullscreen :: proc() -> bool {
	return display.fullscreen
}

// Switch while playing; false when SDL cannot.
display_switch :: proc(on: bool) -> bool {
	if !display_set(on) {return false}
	display.fullscreen, display.applied = on, true
	return true
}

// F11: switch for this run, without saving it.
display_f11 :: proc() {
	if !display_switch(!display.fullscreen) {return}
	fmt.eprintfln("setting changed: fullscreen %s (F11, for this run) at %s",
		display.fullscreen ? "off -> on" : "on -> off", runlog_clock())
	log_display()
}

// Run at each vblank (ps2.Boot.vblank), on the thread that owns the window.
display_vblank :: proc() {
	if core.headless {return}
	if !display.applied {
		if !display.fullscreen || display_set(true) {display.applied = true}
	}
	keys := sdl.GetKeyboardState(nil)
	down := keys[sdl.Scancode.F11] != 0
	if down && !display.held {display_f11()}
	display.held = down
}
