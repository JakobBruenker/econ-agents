package reagence_lib

import "core:fmt"
import "core:hash/xxhash"
import "core:log"
import "core:mem"
import "core:time"

import "../common"

Game_State :: struct {
	ui: UI_State,
}

// Hot: item focused/hovered
// Active: item being interacted with (e.g. mouse button held down on it)
UI_State :: struct {
	hot:    Maybe(UI_ID),
	active: Maybe(UI_ID),
}

UI_ID :: distinct u64

id_from :: proc(parent: Maybe(UI_ID), data: $T, key: int) -> UI_ID {
	data_hash := xxhash.XXH3_64_with_seed(raw_data(data)[:len(data)], u64(parent.? or_else 0))
	hash := xxhash.XXH3_64_with_seed(mem.any_to_bytes(key), data_hash)
	return UI_ID(hash)
}

UI :: struct {
	parent:     Maybe(UI_ID),
	prev_state: UI_State,
	state:      UI_State,
	input:      common.Input,
	render_api: ^common.Render_Api,
}

PADDING :: 8
BORDER_THICKNESS :: 4

gray :: proc(v: u8) -> common.Color {
	return {v, v, v, 255}
}

// Returns how often this button was pressed this frame
button :: proc(ui: ^UI, label: string, top_left: common.Screen_Pos, key := 0) -> uint {
	id := id_from(ui.parent, label, key)

	times_pressed: uint = 0

	text := common.Text_With_Layout{label, .Proportional}
	text_size := ui.render_api->get_text_size(text)
	button_size := text_size + 2 * common.Pixel_Dimensions{PADDING, PADDING}

	hot := ui.prev_state.hot == id
	active := ui.prev_state.active == id
	left_mouse := ui.input.mouse_buttons[.Left]
	left_mouse_went_down := left_mouse.ended_down && left_mouse.half_transitions > 0
	left_mouse_went_up := !left_mouse.ended_down && left_mouse.half_transitions > 0

	if active {
		if left_mouse_went_up {
			if hot do times_pressed = (left_mouse.half_transitions + 1) / 2
			ui.state.active = nil
		}
	} else if hot {
		if left_mouse_went_down do ui.state.active = id
	}

	hovering :=
		ui.input.mouse_pos.x >= top_left.x &&
		ui.input.mouse_pos.x < top_left.x + button_size.x &&
		ui.input.mouse_pos.y >= top_left.y &&
		ui.input.mouse_pos.y < top_left.y + button_size.y
	if hovering {
		ui.state.hot = id
	}

	ui.render_api->draw_rect(top_left, button_size, gray(active ? 50 : 200))
	ui.render_api->draw_rect(
		top_left + (active ? 2 : 0),
		button_size - 2,
		active ? gray(100) : hot ? gray(125) : gray(150),
	)
	ui.render_api->draw_text(text, top_left + PADDING + (active ? 1 : 0), gray(0))
	return times_pressed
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

	ui := UI {
		input = input,
		render_api = api,
		prev_state = game_state.ui,
		state = {active = game_state.ui.active, hot = nil},
	}
	defer game_state.ui = ui.state

	if clicks := button(&ui, "Test Button", {10, 50}); clicks > 0 {
		log.infof("%v Test Button Pressed", clicks)
	}
	if clicks := button(&ui, "Another Button", {10, 100}); clicks > 0 {
		log.infof("%v Another Button Pressed", clicks)
	}
}
