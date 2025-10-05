package reagence_lib

import "core:fmt"
import "core:log"
import "core:math"
import "core:time"

import "../common"
import "./gui"

Game_State :: struct {
	ui: gui.UI_State,
}

@(export)
render: common.Render : proc(
	api: ^common.Render_Api,
	screen_size: common.Pixel_Dimensions,
	memory: ^common.Game_Memory,
	input: common.Input,
	frame_stats: common.Frame_Stats,
) {
	assert(size_of(Game_State) <= memory.permanent_storage_size)

	game_state := cast(^Game_State)memory.permanent_storage
	if !memory.is_initialized {
		game_state^ = Game_State {
			ui = {scale = 2.0},
		}
		memory.is_initialized = true
	}

	fps_text := fmt.tprintf(
		"FPS: % 6.2f, ms: % 6.2f (FPS: % 8.2f, ms: % 6.2f)",
		1 / time.duration_seconds(frame_stats.last_frame_duration),
		time.duration_milliseconds(frame_stats.last_frame_duration),
		1 / time.duration_seconds(frame_stats.last_work_duration),
		time.duration_milliseconds(frame_stats.last_work_duration),
	)

	ui := gui.UI {
		input = input,
		render_api = api,
		styling = {padding = {5, 3}, spacing = 8, font_size = 16},
		prev_state = &game_state.ui,
		state = &{active = game_state.ui.active, hot = nil, scale = game_state.ui.scale},
	}
	defer game_state.ui = ui.state^

	{
		// TODO can we actually do this without macro?
		// I'm thinking something like
		// row := gui.build(&ui, {offset({50, 80}), pane({350, 250}), margin(), row()})
		// where each element returns both a proc that you need to pass the ui into, and whatever else you need to pass in idk
		row := gui[{ui, offset({50, 80}), pane({350, 250}), row()}]
		num_columns := 4
		for i in 0 ..< num_columns {
			gui[{row, spacer()}]
			column := gui[{row, column()}]
			for j in 0 ..< 4 {
				index := j * num_columns + i
				if index != 7 {
					gui[{column, spacer()}]
					if clicks := gui[{column, button(fmt.tprintf("Button %v", index + 1))}];
					   clicks > 0 {
						log.infof("Button %v pressed %v times", index + 1, clicks)
					}
				}
			}
			gui[{column, spacer()}]
		}
		gui[{row, spacer()}]
		api->draw_circle(ui.state.scale, {200, 200}, 50, {255, 0, 0, 255})
		@(static) angle: f32 = 0
		angle += 0.02
		end_pos := common.Screen_Pos {
			200 + common.Pixel_Unit(50 * math.cos(angle)),
			200 + common.Pixel_Unit(50 * math.sin(angle)),
		}
		api->draw_line(ui.state.scale, {200, 200}, end_pos, 5, {0, 0, 255, 255})
	}

	api->draw_text(
		ui.state.scale,
		ui.styling.font_size,
		{fps_text, .Monospace},
		{5, 5},
		{50, 50, 50, 255},
	)
}


// XXX
import "chem"

main :: proc() {
	fmt.println(chem.parse_smiles("C1=CC=CC=C1"))
	fmt.println(chem.parse_smiles("c1ccccc1"))
	benzene, _ := chem.parse_smiles("c1ccccc1")
	fmt.println(chem.all_neighbors(benzene))
}
