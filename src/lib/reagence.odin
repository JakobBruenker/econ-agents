package reagence_lib

import "core:fmt"
import "core:log"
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

// TODO not good, the size of each UI is quadratic because the prefixes are repeated as you go deeper
Parent_Stack :: [dynamic]UI_ID

UI_ID :: struct {
	parents: Parent_Stack,
	data:    []byte,
	key:     int,
}

UI :: struct {
	parents:    Parent_Stack,
	prev_state: UI_State,
	state:      UI_State,
	input:      common.Input,
	render_api: ^common.Render_Api,
}

same_id :: proc(maybe_a: Maybe(UI_ID), maybe_b: Maybe(UI_ID)) -> bool {
	a, ok_a := maybe_a.?
	b, ok_b := maybe_b.?
	if !ok_a || !ok_b {
		return false
	}
	if a.key != b.key || len(a.data) != len(b.data) || len(a.parents) != len(b.parents) {
		return false
	}
	for i in 0 ..< len(a.data) {
		if a.data[i] != b.data[i] {
			return false
		}
	}
	for i in 0 ..< len(a.parents) {
		if same_id(a.parents[i], b.parents[i]) {
			return false
		}
	}
	return true
}

PADDING :: 8
BORDER_THICKNESS :: 4

id_from :: proc(parents: Parent_Stack, data: $T, key: int) -> UI_ID {
	return UI_ID{parents, raw_data(data)[:size_of(data)], key}
}

// Returns how often this button was pressed this frame
button :: proc(ui: ^UI, label: string, top_left: common.Screen_Pos, key := 0) -> uint {
	id := id_from(ui.parents, label, key)

	times_pressed: uint = 0

	text_size := ui.render_api->get_text_size(label)
	button_size := text_size + 2 * common.Pixel_Dimensions{PADDING, PADDING}

	hot := same_id(ui.prev_state.hot, id)
	active := same_id(ui.prev_state.active, id)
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

	ui.render_api->draw_rect(
		top_left,
		button_size,
		(hot || active) ? {150, 150, 150, 255} : {100, 100, 100, 255},
	)
	ui.render_api->draw_rect(
		top_left + {BORDER_THICKNESS, BORDER_THICKNESS},
		button_size - 2 * {BORDER_THICKNESS, BORDER_THICKNESS},
		active ? {100, 100, 100, 255} : hot ? {200, 200, 200, 255} : {150, 150, 150, 255},
	)
	ui.render_api->draw_text(
		label,
		top_left + {PADDING, PADDING} + (active ? 2 : 0),
		{0, 0, 0, 255},
	)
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
	api->draw_text(fps_text, {5, 5}, {50, 50, 50, 255})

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
	if clicks := button(&ui, "Another Button", {10, 100}, 1); clicks > 0 {
		log.infof("%v Another Button Pressed", clicks)
	}
}
