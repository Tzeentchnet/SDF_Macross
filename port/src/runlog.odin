// What a run writes to its log (stderr, which SDF_Macross.exe also copies to
// <data>/logs/game-<time>.log), so a player's log alone shows what ran and
// how well:
//
//   game:             the build, and the disc image's name
//   pc:               Windows, processor, memory, power and graphics drivers
//   settings:         each option and where its value comes from
//   graphics:         the device drawing, its driver, V-Sync, the frame limiter
//   display:          the window and the monitor it is on
//   setting changed:  edits in the options window and in the game's menu, and F11
//   slow frame:       a frame over SLOW_MS and what took the time
//   perf:             frame times, each minute and for the whole run at exit
//
// Nothing here changes how the game runs, and nothing is sent anywhere.
package main

import "core:c"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import sysinfo "core:sys/info"
import win "core:sys/windows"
import "core:time"
import "ps:core"
import cpu "ps:ps2/cpu"
import host "ps:ps2/host"
import vu "ps:ps2/vu"
import sdl "vendor:sdl2"
import vk "vendor:vulkan"

FRAME_MS :: 1001.0 / 60 // NTSC's 59.94 Hz, the pace the runtime keeps
SLOW_MS :: 100.0
SLOW_LISTED :: 10 // slow frames described a minute; the rest are only counted
PERIOD :: time.Minute
// Frame times over which a frame counts as late, in ms: a vblank and a half
// (one the player can see), three vblanks, and SLOW_MS.
LATE_MS :: [3]f64{25, 50, SLOW_MS}

// ------------------------------------------------------------ frame times

// Frame times counted in steps of HIST_STEP ms, so a run of any length keeps
// its percentiles in the same space; the last step holds all longer ones.
HIST_STEP :: 0.1
HIST_N :: 2000

Hist :: struct {
	steps:      [HIST_N + 1]u32,
	count:      int,
	sum, worst: f64,
}

hist_add :: proc(h: ^Hist, ms: f64) {
	h.steps[clamp(int(ms / HIST_STEP), 0, HIST_N)] += 1
	h.count += 1
	h.sum += ms
	h.worst = max(h.worst, ms)
}

hist_mean :: proc(h: ^Hist) -> f64 {
	return h.count == 0 ? 0 : h.sum / f64(h.count)
}

// The time p (0..1) of the frames took at most, to the step above it.
hist_at :: proc(h: ^Hist, p: f64) -> f64 {
	if h.count == 0 {return 0}
	want := max(int(p * f64(h.count) + 0.999999), 1)
	seen := 0
	for n, i in h.steps[:HIST_N] {
		seen += int(n)
		if seen >= want {return min(f64(i + 1) * HIST_STEP, h.worst)}
	}
	return h.worst
}

// Seen during a frame, each a likely reason for a slow one.
Note :: enum {
	Moved,
	Resized,
	Minimized,
	Restored,
	Unfocused,
	Controller,
	Swapchain,
	Fullscreen,
}

// One frame, from one vblank's end to the next, in ms.
Frame :: struct {
	wall:     f64,
	pace:     f64, // slept, keeping to 59.94 Hz
	section:  [cpu.Prof]f64, // the runtime's sections, nested ones taken out
	game:     f64, // the rest: the game's own code
	ran:      f64, // the processor time the game's thread got; < 0 unknown
	asleep:   f64, // while the PC was suspended
	notes:    bit_set[Note],
	vu1:      u64, // times the VU1 interpreter took over from compiled code
	interp:   u64, // calls the EE interpreter ran
}

SECTION_NAMES :: [cpu.Prof]string {
	.VU0     = "VU0 microcode",
	.VU1     = "VU1 graphics microcode",
	.VIF     = "VIF transfers",
	.GIF     = "drawing commands",
	.IPU     = "video decoding",
	.MIX     = "audio mixing",
	.IOP     = "sound and device modules",
	.PRESENT = "showing the picture",
	.EVENTS  = "window and controller events",
	.DISC    = "reading the disc image",
	.CARD    = "writing the memory card",
	.GST     = "waiting for the graphics thread",
	.GPU     = "waiting for the graphics card",
}

// Sections that wait by nature, so waiting in them needs no other cause.
WAITING :: bit_set[cpu.Prof]{.PRESENT, .EVENTS, .DISC, .CARD, .GST, .GPU}

NOTE_NAMES :: [Note]string {
	.Moved      = "window moved",
	.Resized    = "window resized",
	.Minimized  = "window minimized",
	.Restored   = "window restored",
	.Unfocused  = "window lost focus",
	.Controller = "controller connected or disconnected",
	.Swapchain  = "swapchain recreated",
	.Fullscreen = "fullscreen switched",
}

@(private = "file")
Cost :: struct {
	name: string,
	ms:   f64,
}

// f's costs, the largest first; the pacing sleep is not one.
@(private = "file")
frame_costs :: proc(f: ^Frame, out: ^[len(cpu.Prof) + 1]Cost) -> []Cost {
	names := SECTION_NAMES
	out[0] = {"game code", f.game}
	for p, i in cpu.Prof {out[i + 1] = {names[p], f.section[p]}}
	for i in 1 ..< len(out) {
		for j := i; j > 0 && out[j].ms > out[j - 1].ms; j -= 1 {out[j], out[j - 1] = out[j - 1], out[j]}
	}
	return out[:]
}

// The part of f's pacing sleep that was meant: it is never longer than a
// frame, so the rest is the PC waking the game late.
@(private = "file")
frame_pace :: proc(f: ^Frame) -> f64 {
	return min(f.pace, FRAME_MS)
}

// What made f slow: its largest cost, unless the PC slept or the game's
// thread was kept from running through most of it; then the other costs of
// 5 ms or more, and what else happened.
frame_cause :: proc(b: ^strings.Builder, f: ^Frame) {
	buf: [len(cpu.Prof) + 1]Cost
	costs := frame_costs(f, &buf)
	waited := frame_pace(f)
	for p in WAITING {waited += f.section[p]}
	held := f.ran < 0 ? 0 : max(f.wall - f.ran - waited - f.asleep, 0)
	switch {
	case f.asleep > f.wall / 2:
		fmt.sbprintf(b, "the PC was asleep %.1f s", f.asleep / 1000)
	case held > f.wall / 2:
		fmt.sbprintf(b, "the PC kept the game waiting %.1f ms (another program, a driver or paging)", held)
		// The cost it was held in has that time too: name it, not count it.
		if f.pace - frame_pace(f) > held / 2 {
			strings.write_string(b, " as it was due to start the frame")
		} else if costs[0].ms > held / 2 {
			fmt.sbprintf(b, " during %s", costs[0].name)
			costs = costs[1:]
		}
	case:
		fmt.sbprintf(b, "%s %.1f ms", costs[0].name, costs[0].ms)
		costs = costs[1:]
	}
	listed := 0
	for cost in costs {
		if cost.ms < 5 || listed == 3 {break}
		fmt.sbprintf(b, "%s %s %.1f ms", listed == 0 ? "; also" : ",", cost.name, cost.ms)
		listed += 1
	}
	first := true
	note :: proc(b: ^strings.Builder, first: ^bool, format: string, args: ..any) {
		strings.write_string(b, first^ ? " [" : "; ")
		fmt.sbprintf(b, format, ..args)
		first^ = false
	}
	names := NOTE_NAMES
	for n in f.notes {note(b, &first, "%s", names[n])}
	if f.vu1 > 0 {note(b, &first, "VU1 microcode with no compiled version ran %d times", f.vu1)}
	if f.interp > 0 {note(b, &first, "%d calls to game code that is not compiled", f.interp)}
	if !first {strings.write_byte(b, ']')}
}

// The frames of one summary.
Span :: struct {
	start:       time.Duration,
	frames, work: Hist, // work: a frame less its pacing sleep
	late:        [len(LATE_MS)]int,
	listed:      int,
	cost:        Frame, // summed
}

Perf :: struct {
	minute, run: Span,
}

@(private = "file")
span_add :: proc(s: ^Span, f: ^Frame) {
	hist_add(&s.frames, f.wall)
	hist_add(&s.work, max(f.wall - frame_pace(f), 0))
	limits := LATE_MS
	for ms, i in limits {if f.wall > ms {s.late[i] += 1}}
	s.cost.game += f.game
	for p in cpu.Prof {s.cost.section[p] += f.section[p]}
}

// Count a frame that ended at `at` into the run, and write to b what the
// log should now say: the frame if it was slow, and the minute if it is up.
perf_add :: proc(p: ^Perf, f: ^Frame, at: time.Duration, b: ^strings.Builder) {
	span_add(&p.minute, f)
	span_add(&p.run, f)
	if f.wall > SLOW_MS && p.minute.listed < SLOW_LISTED {
		p.minute.listed += 1
		fmt.sbprintf(b, "slow frame: %.1f ms at %s: ", f.wall, clock(at))
		frame_cause(b, f)
		strings.write_byte(b, '\n')
	}
	if at - p.minute.start >= PERIOD {perf_minute(p, at, b)}
}

// The minute so far, and start the next.
@(private = "file")
perf_minute :: proc(p: ^Perf, at: time.Duration, b: ^strings.Builder) {
	if p.minute.frames.count > 0 {
		fmt.sbprintf(b, "perf: %s to %s: ", clock(p.minute.start), clock(at))
		span_write(&p.minute, at, b)
		if n := p.minute.late[len(LATE_MS) - 1]; n > p.minute.listed {
			fmt.sbprintf(b, "perf: %d more slow frames not listed\n", n - p.minute.listed)
		}
	}
	p.minute = {start = at}
}

// At exit: the last part of a minute, then the whole run.
perf_end :: proc(p: ^Perf, at: time.Duration, b: ^strings.Builder) {
	if p.run.frames.count == 0 {
		strings.write_string(b, "perf: the game ended before its first frame\n")
		return
	}
	perf_minute(p, at, b)
	fmt.sbprintf(b, "perf: whole run, %s: ", clock(at))
	span_write(&p.run, at, b)
}

@(private = "file")
span_write :: proc(s: ^Span, at: time.Duration, b: ^strings.Builder) {
	secs := max(time.duration_seconds(at - s.start), 0.001)
	fmt.sbprintf(b, "%.1f fps; frame ms mean %.1f, median %.1f, 99%% %.1f, worst %.1f; work ms mean %.1f, 99%% %.1f",
		f64(s.frames.count) / secs, hist_mean(&s.frames), hist_at(&s.frames, 0.5), hist_at(&s.frames, 0.99), s.frames.worst,
		hist_mean(&s.work), hist_at(&s.work, 0.99))
	buf: [len(cpu.Prof) + 1]Cost
	for cost, i in frame_costs(&s.cost, &buf)[:3] {
		fmt.sbprintf(b, "%s %s %.1f", i == 0 ? " (most:" : ",", cost.name, cost.ms / f64(s.frames.count))
	}
	strings.write_string(b, "); late frames")
	limits := LATE_MS
	for ms, i in limits {fmt.sbprintf(b, "%s %d over %.0f ms", i == 0 ? "" : ",", s.late[i], ms)}
	strings.write_byte(b, '\n')
}

// Play time as m:ss, or h:mm:ss from an hour on (temp allocator).
clock :: proc(d: time.Duration) -> string {
	s := int(time.duration_seconds(d))
	if s >= 3600 {return fmt.tprintf("%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)}
	return fmt.tprintf("%d:%02d", s / 60, s % 60)
}

// ------------------------------------------------------------ the running game

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	QueryThreadCycleTime :: proc(thread: win.HANDLE, cycles: ^u64) -> win.BOOL ---
	QueryUnbiasedInterruptTime :: proc(time_100ns: ^u64) -> win.BOOL ---
}

foreign import gdi32 "system:Gdi32.lib"
@(default_calling_convention = "system")
foreign gdi32 {
	CreateDCW :: proc(driver, device, port: win.LPCWSTR, mode: rawptr) -> win.HDC ---
}

// The counters a frame is the difference of.
@(private = "file")
Sample :: struct {
	tick:     time.Tick,
	tsc, top: u64,
	section:  [cpu.Prof]u64,
	pace:     time.Duration,
	ran:      u64, // cycles, at the TSC's rate
	awake:    u64, // 100 ns, not counting suspend
	vu1:      u64,
	interp:   u64,
	swaps:    int,
}

@(private = "file")
live: struct {
	on:    bool,
	start: time.Tick,
	last:  Sample,
	perf:  Perf,
	notes: u32, // a bit_set[Note]; events may come from another thread
}

@(private = "file")
sample :: proc() -> (s: Sample) {
	s = {
		tick    = time.tick_now(),
		tsc     = cpu.prof_now(),
		top     = cpu.prof_top,
		section = cpu.prof_self,
		pace    = host.stats_pace,
		vu1     = vu.vu_missed[1],
		interp  = cpu.interp_calls,
		swaps   = core.vkc.swap_made,
	}
	if !QueryThreadCycleTime(win.GetCurrentThread(), &s.ran) {s.ran = 0}
	if !QueryUnbiasedInterruptTime(&s.awake) {s.awake = 0}
	return
}

@(private = "file")
frame_between :: proc(a, b: ^Sample) -> (f: Frame) {
	f.wall = time.duration_milliseconds(time.tick_diff(a.tick, b.tick))
	f.pace = time.duration_milliseconds(b.pace - a.pace)
	per_cycle := b.tsc > a.tsc ? f.wall / f64(b.tsc - a.tsc) : 0
	for p in cpu.Prof {f.section[p] = f64(b.section[p] - a.section[p]) * per_cycle}
	f.game = max(f.wall - f.pace - f64(b.top - a.top) * per_cycle, 0)
	f.ran = a.ran == 0 || b.ran < a.ran ? -1 : f64(b.ran - a.ran) * per_cycle
	// The awake clock moves in steps of up to 16 ms: only a longer gap is one.
	if a.awake != 0 && b.awake >= a.awake {
		if gap := f.wall - f64(b.awake - a.awake) / 10000; gap > 1000 {f.asleep = gap}
	}
	f.vu1, f.interp = b.vu1 - a.vu1, b.interp - a.interp
	if b.swaps != a.swaps {f.notes += {.Swapchain}}
	return
}

runlog_note :: proc "contextless" (n: Note) {
	sync.atomic_or(&live.notes, transmute(u32)bit_set[Note; u32]{n})
}

@(private = "file")
event_watch :: proc "c" (_: rawptr, ev: ^sdl.Event) -> c.int {
	#partial switch ev.type {
	case .WINDOWEVENT:
		#partial switch ev.window.event {
		case .MOVED: runlog_note(.Moved)
		case .SIZE_CHANGED: runlog_note(.Resized)
		case .MINIMIZED: runlog_note(.Minimized)
		case .RESTORED: runlog_note(.Restored)
		case .FOCUS_LOST: runlog_note(.Unfocused)
		}
	case .CONTROLLERDEVICEADDED, .CONTROLLERDEVICEREMOVED: runlog_note(.Controller)
	}
	return 1
}

// Time played, as the log's other lines give it.
runlog_clock :: proc() -> string {
	return clock(live.on ? time.tick_since(live.start) : 0)
}

// Run at each vblank, after the host's frame (ps2.Boot.vblank).
runlog_vblank :: proc() {
	now := sample()
	if !live.on {
		live.on, live.start = true, now.tick
		sdl.AddEventWatch(event_watch, nil)
		log_display()
		live.last = sample()
		return
	}
	f := frame_between(&live.last, &now)
	f.notes += transmute(bit_set[Note])u8(sync.atomic_exchange(&live.notes, 0))
	b := strings.builder_make(context.temp_allocator)
	perf_add(&live.perf, &f, time.tick_diff(live.start, now.tick), &b)
	live.last = now
	if strings.builder_len(b) > 0 {fmt.eprint(strings.to_string(b))}
}

// The game was held for `held`, under its menu: no part of the time played, or
// of any frame. Run before that vblank's runlog_vblank.
runlog_resume :: proc(held: time.Duration) {
	if !live.on {return}
	live.start = time.tick_add(live.start, held)
	live.last = sample()
	sync.atomic_store(&live.notes, 0)
}

// Run as the game quits (ps2.Boot.quit).
runlog_quit :: proc() {
	b := strings.builder_make(context.temp_allocator)
	perf_end(&live.perf, live.on ? time.tick_since(live.start) : 0, &b)
	fmt.eprint(strings.to_string(b))
}

// ------------------------------------------------------------ what is running

@(private = "file")
GIB :: 1024 * 1024 * 1024

// Before the runtime starts, so a run that fails to start has it too.
log_header :: proc(l: Local, cfg: Config) {
	stamp := "not stamped by setup"
	stamp_path, _ := filepath.join({l.root, ".build", "build.stamp"}, context.temp_allocator)
	if text, err := os.read_entire_file(stamp_path, context.temp_allocator); err == nil {
		if s := strings.trim_space(string(text)); len(s) >= 12 {stamp = s[:12]}
	}
	built := "at an unknown time"
	if exe, err := os.get_executable_path(context.temp_allocator); err == nil {
		if info, serr := os.stat(exe, context.temp_allocator); serr == nil {
			y, mo, d := time.date(info.modification_time)
			h, mi, _ := time.clock(info.modification_time)
			built = fmt.tprintf("%04d-%02d-%02d %02d:%02d UTC", y, int(mo), d, h, mi)
		}
	}
	fmt.eprintfln("game: build %s, made %s%s; ps-recomp %s; Odin %s", stamp, built,
		ODIN_OPTIMIZATION_MODE == .Speed ? "" : " (not optimized: build.ps1 -Fast)", core.COMMIT[:min(len(core.COMMIT), 12)], ODIN_VERSION)
	fmt.eprintfln("game: disc image %s", filepath.base(l.image))
	log_pc()
	log_settings(cfg)
}

@(private = "file")
log_pc :: proc() {
	if v, ok := sysinfo.os_version(context.temp_allocator); ok {
		// Not v.full: it names some editions wrongly.
		name := v.kernel.major == 10 && v.kernel.minor >= 22000 ? 11 : v.kernel.major
		fmt.eprintfln("pc: Windows %d %s, build %d.%d", name, v.release, v.kernel.minor, v.kernel.patch)
	}
	cores, threads, _ := sysinfo.cpu_core_count()
	fmt.eprintfln("pc: %s, %d cores, %d threads", strings.trim_space(sysinfo.cpu_name()), cores, threads)
	if total, free, _, _, ok := sysinfo.ram_stats(); ok {
		fmt.eprintfln("pc: %.1f GiB memory, %.1f free", f64(total) / GIB, f64(free) / GIB)
	}
	power: win.SYSTEM_POWER_STATUS
	if win.GetSystemPowerStatus(&power) && power.ACLineStatus == .Offline {
		fmt.eprintfln("pc: running on battery, %d%%", power.BatteryLifePercent)
	}
	// The cards Windows has running. (sysinfo.iterate_gpus reads every driver
	// ever installed, and misses NVIDIA's.)
	seen := make([dynamic]string, context.temp_allocator)
	next: for i in 0 ..< u32(64) {
		d: win.DISPLAY_DEVICEW
		d.cb = size_of(d)
		if !win.EnumDisplayDevicesW(nil, i, &d, 0) {break}
		name, _ := win.wstring_to_utf8(cstring16(&d.DeviceString[0]), -1, context.temp_allocator)
		for other in seen {if other == name {continue next}} // one entry an output
		append(&seen, name)
		fmt.eprintfln("pc: graphics card %s, Windows driver %s", name, display_driver(&d))
	}
}

// The driver version in a display device's registry key.
@(private = "file")
display_driver :: proc(d: ^win.DISPLAY_DEVICEW) -> string {
	key, _ := win.wstring_to_utf8(cstring16(&d.DeviceKey[0]), -1, context.temp_allocator)
	ROOT :: `\Registry\Machine\`
	if len(key) <= len(ROOT) || !strings.equal_fold(key[:len(ROOT)], ROOT) {return "unknown"}
	text: [64]u16
	size := u32(size_of(text))
	if win.RegGetValueW(win.HKEY_LOCAL_MACHINE, win.utf8_to_wstring(key[len(ROOT):], context.temp_allocator),
		"DriverVersion", win.RRF_RT_REG_SZ, nil, &text[0], &size) != 0 {return "unknown"}
	version, _ := win.wstring_to_utf8(cstring16(&text[0]), -1, context.temp_allocator)
	return version
}

// An option's value as the log names it.
config_value :: proc(c: Config, option: Config_Option) -> string {
	on :: proc(b: bool) -> string {return b ? "on" : "off"}
	switch option {
	case .Sw: return on(c.software)
	case .Scale: return fmt.tprintf("%dx", c.scale)
	case .Upscaler: return c.upscaler == .Fsr1 ? "fsr1" : "linear"
	case .Sharpness: return fmt.tprintf("%d%%", c.sharpness)
	case .Aspect: return aspect_name(c.aspect)
	case .Loc: return c.loc == "" ? "none" : c.loc
	case .Lang: return c.lang == "" ? "none" : c.lang
	case .System_English: return on(c.system_english)
	case .Subtitles: return on(c.subtitles)
	case .Fullscreen: return on(c.fullscreen)
	case .Launcher: return on(c.launcher)
	}
	return ""
}

@(private = "file")
SOURCE_NAMES :: [Config_Source]string {
	.Default     = "default",
	.Global      = "ps-recomp's settings",
	.Repository  = "shipped",
	.Local       = "saved",
	.Environment = "set for this run",
}

@(private = "file")
log_settings :: proc(cfg: Config) {
	b := strings.builder_make(context.temp_allocator)
	names, sources := CONFIG_JSON_NAMES, SOURCE_NAMES
	for option in Config_Option {
		fmt.sbprintf(&b, "%s %s %s (%s)", option == min(Config_Option) ? "settings:" : ",", names[option],
			config_value(cfg, option), sources[cfg.source[option]])
	}
	fmt.eprintln(strings.to_string(b))
	// Other runtime settings change how the game runs too. Names only: some
	// hold paths.
	strings.builder_reset(&b)
	own := CONFIG_NAMES
	vars, _ := os.environ(context.temp_allocator)
	next: for v in vars {
		name, _, _ := strings.partition(v, "=")
		if !strings.has_prefix(name, core.ENV_PREFIX) {continue}
		for n in own {if name[len(core.ENV_PREFIX):] == n {continue next}}
		fmt.sbprintf(&b, "%s %s", strings.builder_len(b) == 0 ? "settings: also set:" : ",", name)
	}
	if strings.builder_len(b) > 0 {fmt.eprintln(strings.to_string(b))}
}

// A line for each option that differs between two configurations.
config_changes :: proc(b: ^strings.Builder, before, after: Config, how: string) {
	names := CONFIG_JSON_NAMES
	for option in Config_Option {
		was, now := config_value(before, option), config_value(after, option)
		if was != now {fmt.sbprintf(b, "setting changed: %s %s -> %s (%s)\n", names[option], was, now, how)}
	}
}

// Once the runtime has its window and graphics device.
log_graphics :: proc() {
	if core.vkc.device == nil {
		fmt.eprintln("graphics: software renderer")
		if !core.headless {fmt.eprintln("graphics: V-Sync off (the software renderer has none)")}
	} else {
		driver := vk.PhysicalDeviceDriverProperties {
			sType = .PHYSICAL_DEVICE_DRIVER_PROPERTIES,
		}
		props := vk.PhysicalDeviceProperties2 {
			sType = .PHYSICAL_DEVICE_PROPERTIES_2,
			pNext = &driver,
		}
		vk.GetPhysicalDeviceProperties2(core.vkc.phys, &props)
		api := props.properties.apiVersion
		memory: vk.DeviceSize
		for heap in core.vkc.mem_props.memoryHeaps[:core.vkc.mem_props.memoryHeapCount] {
			if .DEVICE_LOCAL in heap.flags {memory = max(memory, heap.size)}
		}
		fmt.eprintfln("graphics: Vulkan on %s, %.1f GiB, driver %s %s, Vulkan %d.%d.%d", cstring(&props.properties.deviceName[0]),
			f64(memory) / GIB, cstring(&driver.driverName[0]), cstring(&driver.driverInfo[0]),
			api >> 22 & 0x7f, api >> 12 & 0x3ff, api & 0xfff)
		if core.vkc.swap_made > 0 {fmt.eprintfln("graphics: V-Sync %s", vsync_name(core.vkc.swap_mode))}
	}
	if core.headless {
		fmt.eprintln("graphics: no window; frame limiter off")
	} else {
		fmt.eprintln("graphics: frame limiter 59.94 fps (the console's rate; no option changes it)")
	}
}

// There is no V-Sync option: the runtime takes the first of these the
// driver offers.
vsync_name :: proc(mode: vk.PresentModeKHR) -> string {
	#partial switch mode {
	case .MAILBOX: return "on without waiting (MAILBOX: each refresh shows the newest frame)"
	case .IMMEDIATE: return "off (IMMEDIATE: frames show at once and may tear)"
	case .FIFO: return "on (FIFO: the game waits for the display)"
	}
	return fmt.tprintf("%v", mode)
}

// The window and its monitor, at the start and after F11.
log_display :: proc() {
	if core.headless {return}
	w := display_window()
	if w == nil {return}
	width, height: c.int
	sdl.GetWindowSize(w, &width, &height)
	full := .FULLSCREEN in sdl.GetWindowFlags(w)
	index := sdl.GetWindowDisplayIndex(w)
	mode: sdl.DisplayMode
	if sdl.GetCurrentDisplayMode(index, &mode) != 0 {mode = {}}
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "display: %s %dx%d on monitor %d of %d, %dx%d at %d Hz", full ? "fullscreen" : "window", width, height,
		index + 1, sdl.GetNumVideoDisplays(), mode.w, mode.h, mode.refresh_rate)
	if hwnd := window_handle(w); hwnd != nil {
		if pw, ph := monitor_pixels(hwnd); pw > 0 && (pw != mode.w || ph != mode.h) {
			// display_dpi_aware had no effect: a scaling override in the
			// program's properties.
			fmt.sbprintf(&b, "; Windows enlarges and blurs the picture (%dx%d, %.0f%%)", pw, ph, 100 * f64(pw) / f64(max(mode.w, 1)))
		} else {
			fmt.sbprintf(&b, ", %d%% scaling", (win.GetDpiForWindow(hwnd) * 100 + 48) / 96)
		}
	}
	fmt.eprintln(strings.to_string(b))
}

@(private = "file")
window_handle :: proc(w: ^sdl.Window) -> win.HWND {
	wm: sdl.SysWMinfo
	sdl.GetVersion(&wm.version)
	if !sdl.GetWindowWMInfo(w, &wm) {return nil}
	return win.HWND(wm.info.win.window)
}

// The size in its own pixels of the monitor the window is on; 0 when unknown.
@(private = "file")
monitor_pixels :: proc(hwnd: win.HWND) -> (width, height: c.int) {
	monitor: win.MONITORINFOEXW
	monitor.cbSize = size_of(monitor)
	if !win.GetMonitorInfoW(win.MonitorFromWindow(hwnd, .MONITOR_DEFAULTTONEAREST), &monitor) {return}
	dc := CreateDCW(nil, cstring16(&monitor.szDevice[0]), nil, nil)
	if dc == nil {return}
	defer win.DeleteDC(dc)
	DESKTOPVERTRES, DESKTOPHORZRES :: 117, 118
	return win.GetDeviceCaps(dc, DESKTOPHORZRES), win.GetDeviceCaps(dc, DESKTOPVERTRES)
}
