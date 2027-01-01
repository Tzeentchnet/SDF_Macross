// The player's options as the options window (launcher.odin) and the menu in
// the game (menu.odin) both list them: names, values, help and changes. What
// each is saved as is config.odin's.
package main

import "core:fmt"

Option_Row :: enum {
	Text,
	System_Messages,
	Subtitles,
	Renderer,
	Preset,
	Scale,
	Upscaler,
	Sharpness,
	Aspect,
	Display,
	Launcher,
}

// When a change reaches a running game.
Applies :: enum {
	Now,
	On_Close, // as the menu closes: the game must draw a new picture
	Next_Start,
}

Text_Choice :: struct {
	label:     string,
	mod, lang: string,
	info:      string,
}

Options :: struct {
	cfg:     ^Config,
	choices: []Text_Choice,
	text:    int, // index into choices
	fsr3:    bool, // offer FSR 3: this run began with it, and only then can the renderer do it
}

SHARPNESS_STEP :: 10

options_make :: proc(cfg: ^Config, mods: []Loc_Mod) -> (o: Options) {
	o = {cfg = cfg, choices = text_choices(mods), fsr3 = cfg.upscaler == .Fsr3}
	options_sync(&o)
	return
}

// After cfg changed elsewhere: find its text language again.
options_sync :: proc(o: ^Options) {
	o.text = 0
	for ch, i in o.choices {
		if ch.mod == o.cfg.loc && ch.lang == o.cfg.lang {o.text = i}
	}
}

option_label :: proc(r: Option_Row) -> string {
	switch r {
	case .Text: return "Text language"
	case .System_Messages: return "English system messages"
	case .Subtitles: return "Radio subtitles"
	case .Renderer: return "Renderer"
	case .Preset: return "Render preset"
	case .Scale: return "Internal resolution"
	case .Upscaler: return "Output upscaler"
	case .Sharpness: return "FSR 1 sharpness"
	case .Aspect: return "Aspect ratio"
	case .Display: return "Display"
	case .Launcher: return "Show the options window"
	}
	return ""
}

option_value :: proc(o: ^Options, r: Option_Row) -> string {
	c := o.cfg
	switch r {
	case .Text: return o.choices[o.text].label
	case .System_Messages: return c.system_english ? "On" : "Off"
	case .Subtitles: return c.subtitles ? "On" : "Off"
	case .Renderer: return c.software ? "Software (compatibility)" : "Vulkan (recommended)"
	case .Preset: return render_preset_label(render_preset(c))
	case .Scale: return fmt.tprintf("%dx (%dx%d)", c.scale, 640 * c.scale, 448 * c.scale)
	case .Upscaler:
		switch c.upscaler {
		case .Linear: return "Linear"
		case .Fsr1: return "FSR 1 (EASU + RCAS)"
		case .Fsr3: return "FSR 3 (experimental)"
		}
	case .Sharpness: return fmt.tprintf("%d%%", c.sharpness)
	case .Aspect: return c.aspect == .Wide ? "16:9 (game's widescreen)" : "4:3 (original)"
	case .Display: return c.fullscreen ? "Fullscreen" : "Windowed"
	case .Launcher: return c.launcher ? "At every start" : "Only with --launcher"
	}
	return ""
}

option_help :: proc(o: ^Options, r: Option_Row) -> string {
	switch r {
	case .Text: return o.choices[o.text].info
	case .System_Messages: return "Override 47 supported executable messages with project-authored English."
	case .Subtitles: return "Show captions for supported radio lines the game only speaks."
	case .Renderer: return "Vulkan holds full speed on the animated main menu. Software is a slower compatibility fallback."
	case .Preset: return o.cfg.software ? "Saved for Vulkan; software ignores resolution and upscaling." : "Sets resolution and upscaler together. Other combinations appear as Custom."
	case .Scale: return o.cfg.software ? "Applies to the Vulkan renderer only." : "Higher is sharper but slower. Use 1x or 2x when full speed matters."
	case .Upscaler:
		if o.cfg.upscaler == .Fsr3 {return "Experimental: builds each picture from several frames. Slower, and FSR 1 takes over in menus and films."}
		return "Vulkan only. FSR 1 spatially upscales when the output is larger than the internal image."
	case .Sharpness:
		if o.cfg.upscaler == .Fsr3 {return "How far FSR 1 or FSR 3 sharpens the picture it enlarges. Linear output is never sharpened."}
		return "How far FSR 1 sharpens the picture it enlarges. Linear output is never sharpened."
	case .Aspect: return "16:9 turns on the game's own widescreen mode: a wider 3D view. Menus and HUD panels are stretched."
	case .Display: return "Borderless fullscreen. F11 switches too, for that run only."
	case .Launcher: return "Off starts the game directly. Run with --launcher to see the window again."
	}
	return ""
}

// The settings r shows, to tell whether two configurations differ in it.
option_settings :: proc(r: Option_Row) -> bit_set[Config_Option] {
	switch r {
	case .Text: return {.Loc, .Lang}
	case .System_Messages: return {.System_English}
	case .Subtitles: return {.Subtitles}
	case .Renderer: return {.Sw}
	case .Preset: return {.Scale, .Upscaler}
	case .Scale: return {.Scale}
	case .Upscaler: return {.Upscaler}
	case .Sharpness: return {.Sharpness}
	case .Aspect: return {.Aspect}
	case .Display: return {.Fullscreen}
	case .Launcher: return {.Launcher}
	}
	return {}
}

// The settings in which a and b differ.
config_differs :: proc(a, b: Config) -> (out: bit_set[Config_Option]) {
	for option in Config_Option {
		same: bool
		switch option {
		case .Sw: same = a.software == b.software
		case .Scale: same = a.scale == b.scale
		case .Upscaler: same = a.upscaler == b.upscaler
		case .Sharpness: same = a.sharpness == b.sharpness
		case .Aspect: same = a.aspect == b.aspect
		case .Loc: same = a.loc == b.loc
		case .Lang: same = a.lang == b.lang
		case .System_English: same = a.system_english == b.system_english
		case .Subtitles: same = a.subtitles == b.subtitles
		case .Fullscreen: same = a.fullscreen == b.fullscreen
		case .Launcher: same = a.launcher == b.launcher
		}
		if !same {out += {option}}
	}
	return
}

// When a change of r reaches a game drawn by Vulkan (else by software), whose
// captions can be switched (loc_subtitles_live).
option_applies :: proc(r: Option_Row, vulkan, captions: bool) -> Applies {
	switch r {
	case .Text, .System_Messages, .Renderer, .Aspect: return .Next_Start
	case .Subtitles: return captions ? .Now : .Next_Start
	case .Preset, .Scale: return vulkan ? .On_Close : .Next_Start
	case .Upscaler, .Sharpness: return vulkan ? .Now : .Next_Start
	case .Display, .Launcher: return .Now
	}
	return .Next_Start
}

// The next (dir 1) or previous (-1) value of r.
option_change :: proc(o: ^Options, r: Option_Row, dir: int) {
	c := o.cfg
	switch r {
	case .Text:
		n := len(o.choices)
		o.text = ((o.text + dir) % n + n) % n
		if c.loc != o.choices[o.text].mod || c.lang != o.choices[o.text].lang {
			c.loc, c.lang = o.choices[o.text].mod, o.choices[o.text].lang
			c.dirty += {.Loc, .Lang}
		}
	case .System_Messages:
		c.system_english = !c.system_english
		c.dirty += {.System_English}
	case .Subtitles:
		c.subtitles = !c.subtitles
		c.dirty += {.Subtitles}
	case .Renderer:
		c.software = !c.software
		c.dirty += {.Sw}
	case .Preset:
		change_render_preset(c, dir)
	case .Scale:
		next := clamp(c.scale + dir, 1, 8)
		if next != c.scale {c.scale = next; c.dirty += {.Scale}}
	case .Upscaler:
		n := o.fsr3 ? len(Upscaler) : len(Upscaler) - 1
		c.upscaler = Upscaler((int(c.upscaler) + dir + n) % n)
		c.dirty += {.Upscaler}
	case .Sharpness:
		// A value typed into the settings file may lie between two steps.
		next := dir > 0 ? c.sharpness / SHARPNESS_STEP * SHARPNESS_STEP + SHARPNESS_STEP :
			(c.sharpness + SHARPNESS_STEP - 1) / SHARPNESS_STEP * SHARPNESS_STEP - SHARPNESS_STEP
		next = clamp(next, 0, 100)
		if next != c.sharpness {c.sharpness = next; c.dirty += {.Sharpness}}
	case .Aspect:
		c.aspect = c.aspect == .Wide ? .Standard : .Wide
		c.dirty += {.Aspect}
	case .Display:
		c.fullscreen = !c.fullscreen
		c.dirty += {.Fullscreen}
	case .Launcher:
		c.launcher = !c.launcher
		c.dirty += {.Launcher}
	}
}

// ------------------------------------------------------------ text languages

launcher_text_mod :: proc(m: Loc_Mod) -> bool {
	return m.id != SYSTEM_MOD_ID
}

launcher_text_label :: proc(m: Loc_Mod, lang: string) -> string {
	if len(m.languages) > 1 && lang != "" {
		return fmt.aprintf("[%s] %s", lang, loc_language_name(m, lang))
	}
	return m.name
}

launcher_migrate_system_selection :: proc(c: ^Config) {
	if c.loc != SYSTEM_MOD_ID {return}
	c.loc, c.lang = "", ""
	c.system_english = true
	c.dirty += {.Loc, .Lang, .System_English}
}

@(private = "file")
text_choices :: proc(mods: []Loc_Mod) -> []Text_Choice {
	out := make([dynamic]Text_Choice)
	append(&out, Text_Choice{label = "Japanese (as on the disc)", info = "The game's own text. No localization mod is loaded."})
	for m in mods {
		if !launcher_text_mod(m) {continue}
		for lang in m.languages {
			info := m.description
			if m.author != "" {info = fmt.aprintf("%s%sBy %s.", info, info != "" ? " " : "", m.author)}
			if info == "" {
				info = lang != "" ? fmt.aprintf("localization/%s/strings.csv, column '%s'.", m.id, lang) : fmt.aprintf("localization/%s: replacement files only.", m.id)
			}
			label := launcher_text_label(m, lang)
			append(&out, Text_Choice{label = label, mod = m.id, lang = lang, info = info})
		}
	}
	return out[:]
}

// ------------------------------------------------------------ render presets

Render_Preset :: enum {
	Performance,
	Balanced,
	Quality,
	Custom,
}

render_preset :: proc(c: ^Config) -> Render_Preset {
	switch {
	case c.scale == 1 && c.upscaler == .Fsr1: return .Performance
	case c.scale == 2 && c.upscaler == .Fsr1: return .Balanced
	case c.scale == 3 && c.upscaler == .Linear: return .Quality
	}
	return .Custom
}

render_preset_label :: proc(preset: Render_Preset) -> string {
	switch preset {
	case .Performance: return "Performance (1x + FSR 1)"
	case .Balanced: return "Balanced (2x + FSR 1)"
	case .Quality: return "Quality (3x + Linear)"
	case .Custom: return "Custom"
	}
	return ""
}

@(private = "file")
set_render_preset :: proc(c: ^Config, preset: Render_Preset) {
	scale := 1
	upscaler := Upscaler.Fsr1
	switch preset {
	case .Performance:
	case .Balanced:
		scale = 2
	case .Quality:
		scale, upscaler = 3, .Linear
	case .Custom:
		return
	}
	c.scale, c.upscaler = scale, upscaler
	c.dirty += {.Scale, .Upscaler}
}

change_render_preset :: proc(c: ^Config, dir: int) {
	next := Render_Preset.Performance
	switch render_preset(c) {
	case .Performance: next = dir < 0 ? .Quality : .Balanced
	case .Balanced: next = dir < 0 ? .Performance : .Quality
	case .Quality: next = dir < 0 ? .Balanced : .Performance
	case .Custom: next = dir < 0 ? .Quality : .Performance
	}
	set_render_preset(c, next)
}
