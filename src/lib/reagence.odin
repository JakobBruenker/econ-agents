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

	ui := gui.UI {
		input = input,
		render_api = api,
		prev_state = &game_state.ui,
		styling = {padding = 5, spacing = 8},
		state = &{active = game_state.ui.active, hot = nil},
	}
	defer game_state.ui = ui.state^

	{
		group := gui.relative(&ui, {200, 300})
		pane := gui.pane(&group, {350, 300})
		stuff := gui.margin(&pane)
		row := gui.row(&stuff)
		// TODO: make this possible
		// row := gui.row(ref[gui.margin(ref[gui.pane(ref[gui.relative(&ui, {200, 300})], {350, 300})])])
		// or maybe
		// row := gui.row(ref[gui.margin(ref[gui.pane({250, 300}, ref[gui.relative({200, 300}, &ui)])])])
		// though maybe I think the stuff with just one arg is important so maybe
		// group := gui.relative(&ui, {200, 300})
		// pane := gui.pane(&group, {350, 300})
		// row := gui.row(ref[gui.margin(pane)])
		// or maybe
		// row := gui[{ui, relative({200, 300}), pane({350, 300}), margin(), row()}]
		for i in 0 ..< 3 {
			column := gui.column(&row)
			for j in 0 ..< 4 {
				if j * 3 + i != 7 {
					if clicks := gui.button(&column, fmt.tprintf("Button %v", j * 3 + i + 1));
					   clicks > 0 {
						log.infof("Button %v pressed %v times", j * 3 + i + 1, clicks)
					}
				}
			}
		}
	}

	api->draw_text({fps_text, .Monospace}, {5, 5}, {50, 50, 50, 255})
}
