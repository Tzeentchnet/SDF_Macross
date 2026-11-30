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
// Everything setup and the game print is also written to
// <data>/logs/{setup,game}-<time>.log; the newest LOG_KEEP of each are kept.
// <data> is --data, else RECOMPLAUNCHER_DATA, else local.tsv's, else
// .local/runtime. Under RecompLauncher's Big Picture mode the game starts
// fullscreen unless the fullscreen option is given explicitly.
package main

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"
import win "core:sys/windows"

TITLE :: "SDF Macross"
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

	if prepare || !os.is_file(game) {
		if image == "" {image = local_image}
		if image == "" {
			fail("The game isn't built yet. Drop your disc image (.iso) of Chou Jikuu Yousai Macross (SLPM-65405) on SDF_Macross.exe, or run:\n\nSDF_Macross.exe --game <disc.iso>")
		}
		command := make([dynamic]string)
		append(&command, "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive",
			"-ExecutionPolicy", "Bypass", "-File", setup, "-Image", image, "-Data", data)
		if force {append(&command, "-Force")}
		// Started from PowerShell 7, PSModulePath names its modules, which
		// Windows PowerShell cannot load (Get-FileHash goes missing). Unset,
		// Windows PowerShell uses its own defaults.
		saved_module_path, had_module_path := os.lookup_env("PSModulePath", context.allocator)
		os.unset_env("PSModulePath")
		code := run_logged(command[:], logs, "setup")
		if had_module_path {_ = os.set_env("PSModulePath", saved_module_path)}
		if prepare || code != 0 {
			if code != 0 && !prepare {fail(fmt.tprintf("Building the game failed (code %d). The log is in %s", code, logs))}
			os.exit(code)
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
	return state.exit_code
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
