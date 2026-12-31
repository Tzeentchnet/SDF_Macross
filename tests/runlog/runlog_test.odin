package runlog_test

import "core:strings"
import win "core:sys/windows"
import "core:testing"
import "core:time"
import vk "vendor:vulkan"
import port "game:src"

@(private)
cause :: proc(f: port.Frame) -> string {
	f := f
	b := strings.builder_make(context.temp_allocator)
	port.frame_cause(&b, &f)
	return strings.to_string(b)
}

@(private)
has :: proc(t: ^testing.T, text, want: string, loc := #caller_location) {
	testing.expectf(t, strings.contains(text, want), "%q is not in %q", want, text, loc = loc)
}

@(private)
lacks :: proc(t: ^testing.T, text, unwanted: string, loc := #caller_location) {
	testing.expectf(t, !strings.contains(text, unwanted), "%q is in %q", unwanted, text, loc = loc)
}

@(test)
percentiles :: proc(t: ^testing.T) {
	h := new(port.Hist, context.temp_allocator)
	testing.expect_value(t, port.hist_at(h, 0.99), 0.0)
	for _ in 0 ..< 98 {port.hist_add(h, 16.68)}
	port.hist_add(h, 40.04)
	port.hist_add(h, 5000) // past the last step
	testing.expect_value(t, h.count, 100)
	testing.expect_value(t, h.worst, 5000.0)
	near :: proc(a, b: f64) -> bool {return abs(a - b) < 0.11}
	testing.expect(t, near(port.hist_at(h, 0.5), 16.7))
	testing.expect(t, near(port.hist_at(h, 0.98), 16.7))
	testing.expect(t, near(port.hist_at(h, 0.99), 40.1))
	testing.expect_value(t, port.hist_at(h, 1), 5000.0)
	testing.expect(t, near(port.hist_mean(h), (98 * 16.68 + 40.04 + 5000) / 100))
}

@(test)
cause_is_the_largest_cost :: proc(t: ^testing.T) {
	f := port.Frame{wall = 143.2, game = 21, ran = 40}
	f.section[.DISC], f.section[.GPU], f.section[.MIX] = 96.1, 8.3, 0.4
	text := cause(f)
	testing.expectf(t, strings.has_prefix(text, "reading the disc image 96.1 ms; also game code 21.0 ms, waiting for the graphics card 8.3 ms"), "%q", text)
	lacks(t, text, "audio")
	lacks(t, text, "[")
}

@(test)
cause_names_a_stopped_thread_or_pc :: proc(t: ^testing.T) {
	// The game's code cannot take 200 ms on 9 ms of processor time.
	text := cause({wall = 210, game = 200, ran = 9})
	has(t, text, "kept the game waiting 201.0 ms")
	has(t, text, " during game code")
	lacks(t, text, "also")
	// Held in the pacing sleep, which is a frame long at most.
	f := port.Frame{wall = 317, pace = 313, ran = 3}
	f.section[.IOP] = 0.5
	text = cause(f)
	has(t, text, "kept the game waiting 297.3 ms")
	has(t, text, " as it was due to start the frame")
	lacks(t, text, "modules")
	// Waiting for the graphics card is waiting, but explained.
	f = port.Frame{wall = 210, game = 5, ran = 9}
	f.section[.GPU] = 198
	testing.expect(t, strings.has_prefix(cause(f), "waiting for the graphics card 198.0 ms"))
	// Without the thread's processor time, nothing is claimed of it.
	testing.expect(t, strings.has_prefix(cause({wall = 210, game = 200, ran = -1}), "game code 200.0 ms"))
	has(t, cause({wall = 3600_000, game = 3600_000, ran = 5, asleep = 3599_000}), "the PC was asleep 3599.0 s")
}

@(test)
cause_lists_what_happened :: proc(t: ^testing.T) {
	f := port.Frame{wall = 700, ran = 3, notes = {.Moved, .Swapchain}, vu1 = 12, interp = 3}
	f.section[.EVENTS] = 690
	text := cause(f)
	testing.expect(t, strings.has_prefix(text, "window and controller events 690.0 ms"))
	has(t, text, "[window moved; swapchain recreated; VU1 microcode with no compiled version ran 12 times; 3 calls to game code that is not compiled]")
}

@(private)
run_frames :: proc(p: ^port.Perf, at: ^time.Duration, n: int, ms: f64) -> string {
	b := strings.builder_make(context.temp_allocator)
	for _ in 0 ..< n {
		at^ += time.Duration(ms * f64(time.Millisecond))
		f := port.Frame{wall = ms, pace = max(16 - ms, 0), game = ms, ran = ms}
		port.perf_add(p, &f, at^, &b)
	}
	return strings.to_string(b)
}

@(test)
slow_frames_are_listed_ten_a_minute :: proc(t: ^testing.T) {
	p := new(port.Perf, context.temp_allocator)
	at: time.Duration
	first := run_frames(p, &at, 14, 150)
	testing.expect_value(t, strings.count(first, "slow frame:"), port.SLOW_LISTED)
	rest := run_frames(p, &at, 5800, 10)
	testing.expect_value(t, strings.count(rest, "slow frame:"), 0)
	testing.expect_value(t, strings.count(rest, "perf: 0:00 to 1:00:"), 1)
	has(t, rest, "14 over 100 ms")
	has(t, rest, "perf: 4 more slow frames not listed")
	// The next minute lists its own; exactly 100 ms is not slow.
	next := run_frames(p, &at, 1, 100)
	testing.expect_value(t, next, "")
	next = run_frames(p, &at, 1, 100.5)
	testing.expect_value(t, strings.count(next, "slow frame:"), 1)
	has(t, next, "game code 100.5 ms")
}

@(test)
a_summary_each_minute_and_at_exit :: proc(t: ^testing.T) {
	p := new(port.Perf, context.temp_allocator)
	at: time.Duration
	text := run_frames(p, &at, 100 * 150, 10) // two and a half minutes
	testing.expect_value(t, strings.count(text, "perf:"), 2)
	has(t, text, "perf: 1:00 to 2:00: 100.0 fps; frame ms mean 10.0, median 10.")
	lacks(t, text, "not listed")
	b := strings.builder_make(context.temp_allocator)
	port.perf_end(p, at, &b)
	end := strings.to_string(b)
	testing.expect_value(t, strings.count(end, "\n"), 2)
	has(t, end, "perf: 2:00 to 2:30: ")
	has(t, end, "perf: whole run, 2:30: 100.0 fps")

	// A run that never drew a frame says so.
	none := new(port.Perf, context.temp_allocator)
	b = strings.builder_make(context.temp_allocator)
	port.perf_end(none, 0, &b)
	has(t, strings.to_string(b), "ended before its first frame")
}

@(test)
one_long_frame_ends_only_one_period :: proc(t: ^testing.T) {
	p := new(port.Perf, context.temp_allocator)
	at: time.Duration
	text := run_frames(p, &at, 1, 200_000)
	testing.expect_value(t, strings.count(text, "perf:"), 1)
	has(t, text, "perf: 0:00 to 3:20:")
}

@(test)
clock_text :: proc(t: ^testing.T) {
	testing.expect_value(t, port.clock(0), "0:00")
	testing.expect_value(t, port.clock(59999 * time.Millisecond), "0:59")
	testing.expect_value(t, port.clock(192 * time.Second), "3:12")
	testing.expect_value(t, port.clock(time.Hour + 62 * time.Second), "1:01:02")
}

@(test)
changed_options_are_listed :: proc(t: ^testing.T) {
	before := port.CONFIG_DEFAULT
	after := before
	b := strings.builder_make(context.temp_allocator)
	port.config_changes(&b, before, after, "options window")
	testing.expect_value(t, strings.to_string(b), "")
	after.scale, after.sharpness, after.fullscreen, after.loc = 3, 50, true, "multilingual-mt"
	after.dirty = {.Scale, .Sharpness, .Fullscreen, .Loc, .Subtitles} // subtitles set back to what they were
	port.config_changes(&b, before, after, "options window")
	testing.expect_value(t, strings.to_string(b),
		"setting changed: scale 1x -> 3x (options window)\n" +
		"setting changed: sharpness 90% -> 50% (options window)\n" +
		"setting changed: loc none -> multilingual-mt (options window)\n" +
		"setting changed: fullscreen off -> on (options window)\n")
}

@(test)
vsync_text :: proc(t: ^testing.T) {
	has(t, port.vsync_name(.MAILBOX), "on without waiting")
	has(t, port.vsync_name(.IMMEDIATE), "off")
	has(t, port.vsync_name(.FIFO), "waits for the display")
	has(t, port.vsync_name(vk.PresentModeKHR.FIFO_RELAXED), "FIFO_RELAXED")
}

// The size a 640x480-shaped window opens at on a monitor with a taskbar.
@(private)
opens_at :: proc(width, height, taskbar, title: i32, dpi: u32) -> [2]i32 {
	monitor := win.RECT{0, 0, width, height}
	w, h := port.window_size(1280, 960, dpi, monitor, {0, 0, width, height - taskbar}, title)
	return {w, h}
}

@(test)
window_opens_at_the_monitors_scaling :: proc(t: ^testing.T) {
	testing.expect_value(t, opens_at(1920, 1080, 48, 31, 96), [2]i32{1280, 960}) // no scaling: as it always was
	testing.expect_value(t, opens_at(3840, 2160, 72, 46, 144), [2]i32{1920, 1440}) // 150%
	testing.expect_value(t, opens_at(3840, 2160, 96, 61, 192), [2]i32{2560, 1920}) // 200%
}

@(test)
window_stays_on_screen :: proc(t: ^testing.T) {
	// Where the scaled size does not fit, the largest that does, in the
	// same shape and clear of the taskbar.
	testing.expect_value(t, opens_at(3440, 1440, 72, 46, 144), [2]i32{1728, 1296})
	testing.expect_value(t, opens_at(1366, 768, 48, 31, 96), [2]i32{896, 672})
	// The taskbar at the side of a monitor left of the primary one.
	w, h := port.window_size(1706, 960, 144, {-1920, 0, 0, 1080}, {-1820, 0, 0, 1080}, 46)
	testing.expect_value(t, [2]i32{w, h}, [2]i32{1720, 968})
	// Nothing known about the monitor: the size asked for.
	w, h = port.window_size(1280, 960, 144, {}, {}, 46)
	testing.expect_value(t, [2]i32{w, h}, [2]i32{1280, 960})
}
