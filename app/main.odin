// SDF_Macross.exe: the one program players start. It ships at the top of
// the release; the game itself, port/macross-recomp.exe, is recompiled from
// the player's disc by tools/setup.ps1, which this program runs.
//
//   SDF_Macross --prepare --game <disc.iso> [--data <dir>] [--force]
//       build (or check) the game from the disc, without a window; exits
//       with setup's code. Already-built games are not rebuilt unless --force.
//   SDF_Macross [--game <disc.iso>] [game options...]
//       play: builds first if the game is not built yet, then starts
//       port/macross-recomp.exe with the same options. A bare .iso path (a
//       disc image dropped on the program) is taken as --game <path>.
//
// Setup compiles the VU1 microcode stored in the executable ahead of time
// (tools/vu1_static.py). Anything that misses, the game records while
// playing in <data>/vu1-capture.bin (MACROSS_VU_CAPTURE=miss); setup
// compiles that capture in too, and a start finding it grown since the
// last build rebuilds first.
//
// Everything setup and the game print is also written to
// <data>/logs/{setup,game}-<time>.log; the newest LOG_KEEP of each are kept.
// Each log starts with this program's version and ends with how the run
// ended; what the game says of the PC, the settings and its frame times in
// between is port/src/runlog.odin's.
// <data> is --data, else RECOMPLAUNCHER_DATA, else local.tsv's, else
// .local/runtime. Under RecompLauncher's Big Picture mode the game starts
// fullscreen unless the fullscreen option is given explicitly.
package main

import "core:crypto/hash"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import win "core:sys/windows"

TITLE :: "SDF Macross"
// Set by tools/package.ps1: the release, and the commit it is from.
VERSION :: #config(VERSION, "development build")
SOURCE_COMMIT :: #config(SOURCE_COMMIT, "")
LOG_KEEP :: 5

main :: proc() {
	exe_dir, err := os.get_executable_directory(context.allocator)
	if err != nil {
		fail(fmt.tprint("Cannot find this program's folder:", err))
	}
	root := exe_dir
	game := join(root, "port", "macross-recomp.exe")
	setup := join(root, "tools", "setup.ps1")

	prepare, force := false, false
	image, data := "", ""
	forward := make([dynamic]string)
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		a := args[i]
		switch {
		case a == "--prepare":
			prepare = true
		case a == "--force":
			force = true
		case a == "--data" || a == "--game":
			if i + 1 >= len(args) {fail(fmt.tprintf("%s needs a path", a))}
			i += 1
			if a == "--data" {data = args[i]} else {image = args[i]}
		case strings.has_prefix(a, "--game="):
			image = a[len("--game="):]
		case strings.has_prefix(a, "--data="):
			data = a[len("--data="):]
		case !strings.has_prefix(a, "-") && strings.has_suffix(strings.to_lower(a, context.temp_allocator), ".iso") && os.is_file(a):
			image = a
		case:
			append(&forward, a)
		}
	}
	if image != "" {
		abs, aerr := filepath.abs(image)
		if aerr != nil {fail(fmt.tprintf("Cannot resolve the disc image path %q: %v", image, aerr))}
		image = abs
	}
	local_image, local_data := read_local(root)
	if data == "" {data = os.get_env("RECOMPLAUNCHER_DATA", context.allocator)}
	if data == "" {data = local_data}
	if data == "" {data = join(root, ".local", "runtime")}
	logs := join(data, "logs")

	// The VU1 microprograms the game uploads at run time are not in its
	// executable: each one runs in the interpreter (slow: missions drop to
	// about 25 FPS) until a capture of it is compiled into the game. Play
	// records the ones without native code here, and setup compiles them.
	capture := join(data, VU1_CAPTURE)
	capture_size := file_size(capture)
	grown := capture_size > 0 && capture_size != built_capture_size(data)

	// A release unzipped over an older one, or updated by RecompLauncher,
	// keeps the old game: build again when it was built from other inputs.
	outdated := build_outdated(root)
	if outdated && !prepare && os.is_file(game) {
		fmt.eprintln("This release builds the game differently: rebuilding it (about a minute and a half).")
	}

	if prepare || !os.is_file(game) || grown || outdated {
		if image == "" {image = local_image}
		if image == "" {
			fail("The game isn't built yet. Drop your disc image (.iso) of Chou Jikuu Yousai Macross (SLPM-65405) on SDF_Macross.exe, or run:\n\nSDF_Macross.exe --game <disc.iso>")
		}
		if grown && !prepare && os.is_file(game) {
			fmt.eprintln("New graphics code was recorded last time: rebuilding the game so it runs at full speed (about a minute).")
		}
		code := run_setup(setup, image, data, logs, force, capture_size > 0 ? capture : "")
		if code != 0 && capture_size > 0 {
			// A capture the recompiler cannot take must never keep the
			// game from building: build without it.
			fmt.eprintln("Building with the recorded graphics code failed; building without it.")
			code = run_setup(setup, image, data, logs, force, "")
		}
		// Either way this capture has been tried: do not rebuild for it
		// again until it grows.
		if code == 0 && capture_size > 0 {write_built_capture_size(data, capture_size)}
		if prepare {os.exit(code)}
		if code != 0 && !os.is_file(game) {
			fail(fmt.tprintf("Building the game failed (code %d). The log is in %s", code, logs))
		}
		if code != 0 {fmt.eprintfln("Rebuilding failed (code %d); playing the previous build. The log is in %s", code, logs)}
	}

	// Record the VU1 programs that have no native code. Miss mode runs
	// compiled programs as usual and appends only new ones, so capturing
	// costs nothing. A player who names a capture file, or turns capturing
	// off with MACROSS_VU_CAPTURE=0, keeps that choice.
	if _, named := os.lookup_env("MACROSS_VU1_CAPTURE", context.temp_allocator); !named {
		mode, has_mode := os.lookup_env("MACROSS_VU_CAPTURE", context.temp_allocator)
		if !has_mode || mode == "miss" {
			_ = os.make_directory_all(data)
			_ = os.set_env("MACROSS_VU_CAPTURE", "miss")
			_ = os.set_env("MACROSS_VU1_CAPTURE", capture)
		}
	}

	// RecompLauncher's Big Picture mode: fullscreen, unless an explicit
	// option (environment or --set FULLSCREEN=...) already decides it.
	if os.get_env("RECOMPLAUNCHER_MODE", context.temp_allocator) == "bigpicture" {
		if _, set := os.lookup_env("MACROSS_FULLSCREEN", context.temp_allocator); !set {
			_ = os.set_env("MACROSS_FULLSCREEN", "1")
		}
	}
	command := make([dynamic]string)
	append(&command, game)
	if image != "" {append(&command, "--game", image)}
	append(&command, ..forward[:])
	os.exit(run_logged(command[:], logs, "game"))
}

// Run tools/setup.ps1 for image, compiling the VU1 capture at capture
// unless it is ""; returns setup's exit code.
run_setup :: proc(setup, image, data, logs: string, force: bool, capture: string) -> int {
	command := make([dynamic]string)
	append(&command, "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive",
		"-ExecutionPolicy", "Bypass", "-File", setup, "-Image", image, "-Data", data)
	if capture != "" {append(&command, "-Vu1Capture", capture)}
	if force {append(&command, "-Force")}
	// Started from PowerShell 7, PSModulePath names its modules, which
	// Windows PowerShell cannot load (Get-FileHash goes missing). Unset,
	// Windows PowerShell uses its own defaults.
	saved_module_path, had_module_path := os.lookup_env("PSModulePath", context.allocator)
	os.unset_env("PSModulePath")
	code := run_logged(command[:], logs, "setup")
	if had_module_path {_ = os.set_env("PSModulePath", saved_module_path)}
	return code
}

// The capture file in the data directory, and the file holding its size
// when the game was last built from it. Captures only ever grow, so a new
// size means new programs to compile.
VU1_CAPTURE :: "vu1-capture.bin"
VU1_CAPTURE_BUILT :: "vu1-capture.built"

// path's size in bytes; 0 when it is missing.
file_size :: proc(path: string) -> i64 {
	fi, err := os.stat(path, context.temp_allocator)
	if err != nil {return 0}
	return fi.size
}

built_capture_size :: proc(data: string) -> i64 {
	text, err := os.read_entire_file(join(data, VU1_CAPTURE_BUILT), context.temp_allocator)
	if err != nil {return -1}
	n, ok := strconv.parse_i64(strings.trim_space(string(text)))
	return ok ? n : -1
}

write_built_capture_size :: proc(data: string, size: i64) {
	_ = os.write_entire_file(join(data, VU1_CAPTURE_BUILT), transmute([]u8)fmt.tprintf("%d\n", size))
}

// Whether the game was built by another release: setup writes
// .build/build.inputs, a "<path>\t<SHA-256>" line for each file of the
// release it builds from (its build fingerprint covers these and more);
// true when that file is missing or a file's hash no longer matches.
build_outdated :: proc(root: string) -> bool {
	text, err := os.read_entire_file(join(root, ".build", "build.inputs"), context.temp_allocator)
	if err != nil {return true}
	rest := string(text)
	lines := 0
	for line in strings.split_lines_iterator(&rest) {
		path, _, want := strings.partition(strings.trim_right(line, "\r"), "\t")
		if path == "" {continue}
		lines += 1
		data, rerr := os.read_entire_file(join(root, path), context.temp_allocator)
		if rerr != nil {return true}
		digest := hash.hash_bytes(.SHA256, data, context.temp_allocator)
		got := strings.builder_make(context.temp_allocator)
		for b in digest {fmt.sbprintf(&got, "%02x", b)}
		if !strings.equal_fold(strings.to_string(got), want) {return true}
	}
	return lines == 0
}

join :: proc(parts: ..string) -> string {
	p, _ := filepath.join(parts)
	return p
}

// local.tsv's disc image and data directory, written by setup; "" if none.
read_local :: proc(root: string) -> (image, data: string) {
	text, err := os.read_entire_file(join(root, "local.tsv"), context.allocator)
	if err != nil {return}
	rest := string(text)
	for line in strings.split_lines_iterator(&rest) {
		key, _, value := strings.partition(strings.trim_right(line, "\r"), "\t")
		switch key {
		case "image": image = value
		case "data": data = value
		}
	}
	return
}

// Run command with its stdout and stderr copied to ours and to a new log in
// dir; returns its exit code. The log is best effort: without one the
// command still runs.
run_logged :: proc(command: []string, dir, prefix: string) -> int {
	log := open_log(dir, prefix)
	defer if log != nil {os.close(log)}
	start := time.tick_now()
	log_line(log, fmt.tprintf("app: SDF_Macross %s%s%s, %s started %s UTC", VERSION, SOURCE_COMMIT == "" ? "" : " ", SOURCE_COMMIT,
		prefix, utc_now()))
	r, w, perr := os.pipe()
	if perr != nil {fail(fmt.tprint("Cannot make a pipe:", perr))}
	p, serr := os.process_start({command = command, stdout = w, stderr = w, stdin = os.stdin})
	os.close(w)
	if serr != nil {
		os.close(r)
		fail(fmt.tprintf("Cannot start %s: %v", command[0], serr))
	}
	buf: [16 * 1024]u8
	for {
		n, rerr := os.read(r, buf[:])
		if n > 0 {
			_, _ = os.write(os.stdout, buf[:n])
			if log != nil {_, _ = os.write(log, buf[:n])}
		}
		if rerr != nil || n <= 0 {break}
	}
	os.close(r)
	state, werr := os.process_wait(p)
	if werr != nil {
		fmt.eprintln("Cannot wait for", command[0], werr)
		return 1
	}
	log_line(log, fmt.tprintf("app: %s ended %s UTC after %.0f s: %s", prefix, utc_now(),
		time.duration_seconds(time.tick_since(start)), exit_meaning(state.exit_code)))
	return state.exit_code
}

// A line for the log alone: RecompLauncher shows the player the last lines
// setup prints, which must stay setup's own.
log_line :: proc(log: ^os.File, line: string) {
	if log != nil {_, _ = os.write_string(log, fmt.tprintf("%s\n", line))}
}

// The time now as "2026-12-04 15:50:07".
utc_now :: proc() -> string {
	now := time.now()
	y, mo, d := time.date(now)
	h, mi, s := time.clock(now)
	return fmt.tprintf("%04d-%02d-%02d %02d:%02d:%02d", y, int(mo), d, h, mi, s)
}

// An exit code in words. Windows ends a crashed program with the
// exception's code, 0xC0000000 and up.
exit_meaning :: proc(code: int) -> string {
	c := u32(code)
	switch c {
	case 0: return "exit code 0 (normal)"
	case 0xC0000005: return "crashed, 0xC0000005 (access violation)"
	case 0xC00000FD: return "crashed, 0xC00000FD (stack overflow)"
	case 0xC000013A: return "closed with its console window or Ctrl+C, 0xC000013A"
	case 0xC0000135: return "could not start, 0xC0000135 (a DLL is missing)"
	}
	if c >= 0xC0000000 {return fmt.tprintf("crashed, 0x%08X", c)}
	return fmt.tprintf("exit code %d (failed)", code)
}

// A new <dir>/<prefix>-<UTC time>.log, after removing all but the newest
// LOG_KEEP-1 older ones; nil when it cannot be made.
open_log :: proc(dir, prefix: string) -> ^os.File {
	if err := os.make_directory_all(dir); err != nil && !os.is_dir(dir) {return nil}
	if entries, err := os.read_all_directory_by_path(dir, context.temp_allocator); err == nil {
		old := make([dynamic]string, context.temp_allocator)
		for e in entries {
			if strings.has_prefix(e.name, prefix) && strings.has_prefix(e.name[len(prefix):], "-") && strings.has_suffix(e.name, ".log") {
				append(&old, e.fullpath)
			}
		}
		slice.sort(old[:])
		for len(old) > LOG_KEEP - 1 {
			_ = os.remove(old[0])
			ordered_remove(&old, 0)
		}
	}
	y, mo, d := time.date(time.now())
	h, mi, s := time.clock(time.now())
	path := join(dir, fmt.tprintf("%s-%04d%02d%02d-%02d%02d%02d.log", prefix, y, int(mo), d, h, mi, s))
	f, err := os.open(path, {.Write, .Create, .Trunc})
	if err != nil {return nil}
	return f
}

// Say why on stderr and in a message box (a double-clicked program's console
// closes at once), then exit 1.
fail :: proc(message: string) -> ! {
	fmt.eprintln(message)
	if os.get_env("RECOMPLAUNCHER", context.temp_allocator) != "1" {
		win.MessageBoxW(nil, win.utf8_to_wstring(message), win.utf8_to_wstring(TITLE), win.MB_OK | win.MB_ICONERROR)
	}
	os.exit(1)
}
