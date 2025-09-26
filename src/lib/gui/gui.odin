package reagence_gui

import "core:hash/xxhash"
import "core:mem"

import "../../common"


// Hot: item focused/hovered
// Active: item being interacted with (e.g. mouse button held down on it)
UI_State :: struct {
	hot:    Maybe(UI_ID),
	active: Maybe(UI_ID),
}

UI_ID :: distinct u64

id_from :: proc(parent: Maybe(UI_ID), data: $T, key: int) -> UI_ID {
	data_bytes: []u8
	when T == string {
		data_bytes = raw_data(data)[:len(data)]
	} else when T == common.Screen_Pos {
		data_bytes = mem.any_to_bytes(data)
	} else {
		#assert(false, "Unsupported type for UI ID generation")
	}
	data_hash := xxhash.XXH3_64_with_seed(data_bytes, u64(parent.? or_else 0))
	hash := xxhash.XXH3_64_with_seed(mem.any_to_bytes(key), data_hash)
	return UI_ID(hash)
}

UI :: struct {
	parent:     Maybe(UI_ID),
	top_left:   common.Screen_Pos,
	prev_state: ^UI_State,
	state:      ^UI_State,
	input:      common.Input,
	render_api: ^common.Render_Api,
}

PADDING :: 8
BORDER_THICKNESS :: 4

gray :: proc(v: u8) -> common.Color {
	return {v, v, v, 255}
}

absolute :: proc(ui: UI, position: common.Screen_Pos, key := 0) -> UI {
	id := id_from(ui.parent, position, key)

	ui := ui
	ui.parent = id
	ui.top_left = ui.top_left + position
	return ui
}

// Returns how often this button was pressed during the previous frame
button :: proc(ui: UI, label: string, key := 0) -> uint {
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
		ui.input.mouse_pos.x >= ui.top_left.x &&
		ui.input.mouse_pos.x < ui.top_left.x + button_size.x &&
		ui.input.mouse_pos.y >= ui.top_left.y &&
		ui.input.mouse_pos.y < ui.top_left.y + button_size.y
	if hovering {
		ui.state.hot = id
	}

	ui.render_api->draw_rect(ui.top_left, button_size, gray(active ? 50 : 200))
	ui.render_api->draw_rect(
		ui.top_left + (active ? 2 : 0),
		button_size - 2,
		active ? gray(100) : hot ? gray(125) : gray(150),
	)
	ui.render_api->draw_text(text, ui.top_left + PADDING + (active ? 1 : 0), gray(0))
	return times_pressed
}
