package reagence_lib

import "core:fmt"
import "core:time"

import "../common"

Game_State :: struct {}

@(export)
render: common.Render : proc(
	api: ^common.Render_Api,
	memory: ^common.Game_Memory,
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
	api->draw_text(fps_text, {5, 5}, {50, 50, 50, 255})

	api->draw_rect({100, 50}, {300, 150}, {255, 0, 0, 255})
}
