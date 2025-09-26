package reagence_lib

import "core:fmt"
import "core:log"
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
		_ = game_state
	}

	fps_text := fmt.tprintf(
		"FPS: % 6.2f, ms: % 6.2f (achievable FPS: % 8.2f, ms: % 6.2f)",
		1 / time.duration_seconds(frame_stats.last_frame_duration),
		time.duration_milliseconds(frame_stats.last_frame_duration),
		1 / time.duration_seconds(frame_stats.last_work_duration),
		time.duration_milliseconds(frame_stats.last_work_duration),
	)
	api->draw_text({fps_text, .Proportional}, {5, 5}, {50, 50, 50, 255})

	ui := gui.UI {
		input = input,
		render_api = api,
		prev_state = &game_state.ui,
		styling = {padding = 8, spacing = 8},
		state = &{active = game_state.ui.active, hot = nil},
	}
	defer game_state.ui = ui.state^

	{
		absolute := gui.absolute(&ui, {0, 0})
		column := gui.column(&absolute)
		if clicks := gui.button(&column, "Test Button 12345"); clicks > 0 {
			log.infof("%v Test Button Pressed", clicks)
		}
		if clicks := gui.button(&column, "Another Button"); clicks > 0 {
			log.infof("%v Another Button Pressed", clicks)
		}
	}
}
