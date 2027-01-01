// The port's main package: ps2.boot boots the disc with the functions
// setup.ps1 generated into port/src/rec, plus this port's own layer:
//
//   launcher.odin  options window before the game (skip with --play)
//   menu.odin      the same options in a menu over the running game
//   options.odin   what both of them list; ui.odin draws it
//   config.odin    the player's options in <data>/settings.tsv
//   loc.odin       text from a localization mod's CSV, and subtitles
//   display.odin   the window's size and sharpness, fullscreen and F11
//   motion.odin    F7's pictures of the motion vectors, with MACROSS_MOTION=1
//   runlog.odin    what the log says about the PC, the settings and frame times
//
// Command line:
//   macross-recomp                       launcher (unless turned off), then the game
//   macross-recomp --play                the game with the saved options
//   macross-recomp --launcher            the launcher even if turned off
//   macross-recomp --export-strings F    write the disc's text table to F and exit
//   macross-recomp --game F              play disc image F instead of local.tsv's
//   macross-recomp --set NAME=VALUE      one option (config.odin) for this run only,
//                                        as its environment variable would set it
package main

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "ps:core"
import "ps:ps2"
import cpu "ps:ps2/cpu"
import "rec"

TITLE :: "Chou Jikuu Yousai Macross"

@(private = "file")
run: struct {
	cfg:    Config,
	mod:    Loc_Mod,
	tables: [dynamic]Loc_Table,
	fonts:  [dynamic]string,
	dirs:   [dynamic]string,
	image:  string,
	export: string,
	live:   bool, // the menu can switch subtitles in the running game
}

@(private = "file")
selected_mods :: proc(root, text_mod: string, system_english: bool) -> []Loc_Mod {
	out := make([dynamic]Loc_Mod)
	add :: proc(out: ^[dynamic]Loc_Mod, mods: []Loc_Mod) {
		for m in mods {
			present := false
			for existing in out^ {
				if existing.id == m.id {present = true; break}
			}
			if !present {append(out, m)}
		}
	}
	if text_mod != "" {add(&out, loc_mods(root, text_mod))}
	if system_english && text_mod != SYSTEM_MOD_ID {
		add(&out, loc_mods(root, SYSTEM_MOD_ID))
	}
	return out[:]
}

main :: proc() {
	display_dpi_aware()
	l := local_read()
	force_launcher, force_play := false, false
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--launcher": force_launcher = true
		case "--play": force_play = true
		case "--export-strings":
			if i + 1 >= len(args) {
				fmt.eprintln("--export-strings needs an output path")
				os.exit(2)
			}
			i += 1
			path, err := filepath.abs(args[i])
			if err != nil {
				fmt.eprintfln("cannot resolve export path %q: %v", args[i], err)
				os.exit(2)
			}
			run.export = path
		case "--game":
			if i + 1 >= len(args) {
				fmt.eprintln("--game needs a disc image path")
				os.exit(2)
			}
			i += 1
			path, err := filepath.abs(args[i])
			if err != nil {
				fmt.eprintfln("cannot resolve disc image path %q: %v", args[i], err)
				os.exit(2)
			}
			l.image = path
		case "--set":
			if i + 1 >= len(args) {
				fmt.eprintln("--set needs NAME=VALUE")
				os.exit(2)
			}
			i += 1
			name, eq, value := strings.partition(args[i], "=")
			known := false
			names := CONFIG_NAMES
			for option_name in names {
				if name == option_name {known = true; break}
			}
			if eq == "" || !known {
				fmt.eprintfln("--set: not an option: %q", args[i])
				os.exit(2)
			}
			if err := os.set_env(core.env_name(name), value); err != nil {
				fmt.eprintln("cannot set", core.env_name(name), err)
				os.exit(1)
			}
		case:
			fmt.eprintln("unknown argument:", args[i])
			fmt.eprintln("usage: macross-recomp [--launcher | --play | --export-strings <file.csv>] [--game <image>] [--set NAME=VALUE]...")
			os.exit(2)
		}
	}

	compat := core.env("COMPAT") == "1"
	if run.export != "" {
		// The export needs no window and no player options: boot headless
		// until the string bank loads.
		if err := os.set_env(core.env_name("HEADLESS"), "1"); err != nil {
			fmt.eprintln("cannot enable headless export:", err)
			os.exit(1)
		}
	}
	run.cfg = config_load(l, !compat)
	show_launcher := run.export == "" && !compat && core.env("HEADLESS") != "1" &&
		(force_launcher || (run.cfg.launcher && !force_play))
	mods: []Loc_Mod
	if show_launcher {
		mods = loc_mods(l.root)
	} else if run.export == "" {
		mods = selected_mods(l.root, run.cfg.loc, run.cfg.system_english)
	}
	if run.export == "" && show_launcher {
		before := run.cfg
		result := launcher_run(&run.cfg, mods)
		if !config_save(l, run.cfg) {os.exit(1)}
		changes := strings.builder_make(context.temp_allocator)
		config_changes(&changes, before, run.cfg, "options window")
		fmt.eprint(strings.to_string(changes))
		if result == .Quit {os.exit(0)}
		// In particular, an environment override still wins over an edit.
		run.cfg = config_load(l)
	}
	if run.export == "" {log_header(l, run.cfg)}
	if !compat && !config_apply(l, run.cfg) {os.exit(1)}
	if run.cfg.loc != "" && run.export == "" {
		found := false
		for m in mods {
			if m.id == run.cfg.loc {run.mod, found = m, true}
		}
		if found {
			chain, ok := loc_mod_chain(run.mod, mods)
			if !ok {os.exit(1)}
			if run.cfg.lang == "" && run.cfg.source[.Lang] == .Default && len(run.mod.languages) == 1 {
				run.cfg.lang = run.mod.languages[0]
			}
			if run.cfg.lang != "" {
				available := false
				available = loc_has_language(run.mod, run.cfg.lang)
				if !available {
					fmt.eprintfln("loc: mod %s has no language column %q", run.mod.id, run.cfg.lang)
					os.exit(1)
				}
			}
			for m in chain {
				if m.csv != "" && loc_has_language(m, run.cfg.lang) &&
				   !(m.id == SYSTEM_MOD_ID && run.cfg.system_english) {
					append(&run.tables, Loc_Table{path = m.csv, lang = run.cfg.lang, ascii_punct = m.ascii_punct})
				}
				append(&run.dirs, m.dir)
				if run.cfg.lang == "" {continue}
				lang_dir := loc_language_dir(m, run.cfg.lang, context.temp_allocator)
				info, err := os.stat(lang_dir, context.temp_allocator)
				if err != nil && err != .Not_Exist {
					fmt.eprintfln("loc: cannot inspect %s: %v", lang_dir, err)
					os.exit(1)
				}
				if err == nil {
					if info.type != .Directory {
						fmt.eprintln("loc: language assets path is not a directory:", lang_dir)
						os.exit(1)
					}
					append(&run.dirs, strings.clone(lang_dir))
					font, _ := filepath.join({lang_dir, "font.bin"}, context.temp_allocator)
					font_info, font_err := os.stat(font, context.temp_allocator)
					if font_err != nil && font_err != .Not_Exist {
						fmt.eprintfln("loc: cannot inspect %s: %v", font, font_err)
						os.exit(1)
					}
					if font_err == nil {
						if font_info.type != .Regular {
							fmt.eprintln("loc: runtime font pack is not a regular file:", font)
							os.exit(1)
						}
						append(&run.fonts, strings.clone(font))
					}
				}
			}
		}
		if !found {
			dir, _ := filepath.join({l.root, "localization"}, context.temp_allocator)
			fmt.eprintfln("loc: no localization mod '%s' in %s; using the disc's text", run.cfg.loc, dir)
		}
	}
	if run.cfg.system_english && run.export == "" && run.cfg.loc != SYSTEM_MOD_ID {
		found := false
		for m in mods {
			if m.id != SYSTEM_MOD_ID {continue}
			found = true
			if m.problem != "" {
				fmt.eprintfln("loc: mod %s is malformed: %s", m.id, m.problem)
				os.exit(1)
			}
			if m.csv == "" || !loc_has_language(m, "en") {
				fmt.eprintln("loc: en-system has no English string table")
				os.exit(1)
			}
			append(&run.tables, Loc_Table{path = m.csv, lang = "en", ascii_punct = m.ascii_punct})
			break
		}
		if !found {
			fmt.eprintln("loc: English system messages are enabled, but localization/en-system is not installed")
			os.exit(1)
		}
	}
	display_init(run.cfg.fullscreen)
	if run.export == "" && !compat {menu_init(l, run.cfg)}
	run.image = l.image

	// ps2.boot returns only on a failure.
	ps2.boot(
		{
			disc = l.image,
			title = TITLE,
			learned = learned(l, .Learned_Iop, .Learned_Iop, .Learned_Iop_Key),
			learned_ee = learned(l, .Learned_Ee, .Learned_Ee, .Learned_Ee_Key),
			cards = cards(l),
			setup = setup,
			hooks = hooks,
			vblank = vblank,
			quit = run.export == "" ? quit : nil,
		},
	)
	os.exit(1)
}

// Run at each vblank, on the thread that owns the window.
vblank :: proc() {
	display_vblank()
	motion_vblank()
	menu_vblank()
	if run.export == "" {runlog_vblank()}
}

// As the game quits, from its window or from the menu.
quit :: proc() {
	menu_quit()
	runlog_quit()
}

// Before the window opens and before the game reads the disc: the mods'
// replacement files.
setup :: proc() -> bool {
	motion_setup()
	if len(run.tables) > 0 || len(run.dirs) > 0 || run.cfg.subtitles || run.export != "" {
		if !loc_verify_revision() {return false}
		run.live = run.export == ""
	} else if core.env("COMPAT") != "1" {
		// Nothing asks for the text hooks: only the menu's subtitles would.
		run.live = loc_verify_revision(quiet = true)
	}
	if run.export == "" && !overlay_install(run.image, run.dirs[:]) {return false}
	return true
}

// Once the runtime is set up: the generated functions in place of the
// interpreter, then the port's replacements of game functions.
hooks :: proc() -> bool {
	if run.export == "" {
		log_graphics()
		cpu.prof_on = true // runlog.odin reads the runtime's section times
	}
	rec.register_all()
	subtitles := run.cfg.subtitles && run.export == ""
	return loc_install(run.tables[:], run.fonts[:], subtitles, run.export, run.live)
}
