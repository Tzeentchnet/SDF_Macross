// The renderer's motion vectors, depth and HUD layer, groundwork for a
// temporal upscaler such as FSR 3 (docs/engine.md). Off, and free, unless
// MACROSS_MOTION=1 is set; then F7 goes through the pictures that show them.
package main

import "core:fmt"
import "ps:core"
import gs "ps:ps2/gs"
import sdl "vendor:sdl2"

@(private = "file")
motion_held: bool

// Before the renderer starts. The game draws its HUD, lock-on marks included,
// at this depth, and nothing else that can be seen: even the cockpit is well
// behind it.
motion_setup :: proc() {
	gs.motion_hud_z = 0x7fffffff
}

// Run at each vblank, on the thread that owns the window.
motion_vblank :: proc() {
	if core.headless || !gs.motion_on {return}
	down := sdl.GetKeyboardState(nil)[sdl.Scancode.F7] != 0
	if down && !motion_held {
		gs.motion_view = gs.Motion_View((u32(gs.motion_view) + 1) % len(gs.Motion_View))
		name := gs.motion_view_name[gs.motion_view]
		if w := display_window(); w != nil {
			sdl.SetWindowTitle(w, gs.motion_view == .Off ? TITLE : fmt.ctprintf("%s (%s)", TITLE, name))
		}
		fmt.eprintfln("motion: view %s (F7) at %s", name, runlog_clock())
	}
	motion_held = down
}
