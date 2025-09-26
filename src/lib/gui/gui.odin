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

id_from_parent_data_key :: proc(parent: Maybe(UI_ID), data: $T, key: int) -> UI_ID {
	data_bytes: []u8
	when T == string {
		data_bytes = raw_data(data)[:len(data)]
	} else when T == common.Screen_Pos || T == common.Pixel_Unit {
		data_bytes = mem.any_to_bytes(data)
	} else {
		#assert(false, "Unsupported type for UI ID generation")
	}
	data_hash := xxhash.XXH3_64_with_seed(data_bytes, u64(parent.? or_else 0))
	hash := xxhash.XXH3_64_with_seed(mem.any_to_bytes(key), data_hash)
	return UI_ID(hash)
}

id_from_parent_key :: proc(parent: Maybe(UI_ID), key: int) -> UI_ID {
	hash := xxhash.XXH3_64_with_seed(mem.any_to_bytes(key), u64(parent.? or_else 0))
	return UI_ID(hash)
}

id_from :: proc {
	id_from_parent_data_key,
	id_from_parent_key,
}

UI :: struct {
	id:               Maybe(UI_ID),
	parent:           Maybe(^UI),
	top_left:         common.Screen_Pos,
	next_elem_pos:    common.Screen_Pos,
	size:             common.Pixel_Dimensions,
	prev_state:       ^UI_State,
	state:            ^UI_State,
	input:            common.Input,
	styling:          Styling,
	render_api:       ^common.Render_Api,
	increase_size_to: proc(ui: ^UI, size: common.Pixel_Dimensions),
	after_add:        proc(ui: ^UI, added_element_size: common.Pixel_Dimensions),
}

Styling :: struct {
	padding: [2]common.Pixel_Unit,
	spacing: [2]common.Pixel_Unit,
}

gray :: proc(v: u8) -> common.Color {
	return {v, v, v, 255}
}

max_dims :: proc(a, b: common.Pixel_Dimensions) -> common.Pixel_Dimensions {
	return {max(a.x, b.x), max(a.y, b.y)}
}

// TODO these also need to call after_add, with their current size... which seems problematic because
// we're adding the layouts before we add their contents...
// Maybe we can somehow call the parent after_add as well?
// You can't just always add spacing though since e.g. with a column for the horizontal spacing you need to take the max
// But I guess if you keep a reference to your parent UI, you can update the parent UI's width/height whenever your own changes
// Basically inside after_add we need to call the parent's increase_size_to well.
relative :: proc(parent: ^UI, position: common.Screen_Pos, floating := false, key := 0) -> UI {
	id := id_from(parent.id, position, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.top_left = ui.top_left + position
	ui.next_elem_pos = ui.top_left
	ui.size = 0
	if floating {
		ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
			ui.size = max_dims(ui.size, size)
		}
		ui.after_add = proc(ui: ^UI, added_element_size: common.Pixel_Dimensions) {
			assert(ui.next_elem_pos == ui.top_left)
			ui->increase_size_to(added_element_size)
		}
	} else {
		ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
			ui.size = max_dims(ui.size, size)
			if parent, ok := ui.parent.?; ok && parent.increase_size_to != nil {
				parent->increase_size_to(
					common.Pixel_Dimensions(ui.top_left - parent.top_left) + ui.size,
				)
			}
		}
		ui.after_add = proc(ui: ^UI, added_element_size: common.Pixel_Dimensions) {
			assert(ui.next_elem_pos == ui.top_left)
			ui->increase_size_to(added_element_size)
		}
	}
	return ui
}

margin :: proc(parent: ^UI, key := 0) -> UI {
	return relative(parent, common.Screen_Pos(parent.styling.spacing), floating = true, key = key)
}

row :: proc(parent: ^UI, key := 0) -> UI {
	id := id_from(parent.id, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = 0
	ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui.size = max_dims(ui.size, size)
		ui.next_elem_pos.x = ui.top_left.x + ui.size.x + ui.styling.spacing.x
		if parent, ok := ui.parent.?; ok && parent.increase_size_to != nil {
			parent->increase_size_to(
				common.Pixel_Dimensions(ui.top_left - parent.top_left) + ui.size,
			)
		}
	}
	ui.after_add = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui->increase_size_to(common.Pixel_Dimensions(ui.next_elem_pos - ui.top_left) + size)
	}
	return ui
}

column :: proc(parent: ^UI, key := 0) -> UI {
	id := id_from(parent.id, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = 0
	ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui.size = max_dims(ui.size, size)
		ui.next_elem_pos.y = ui.top_left.y + ui.size.y + ui.styling.spacing.y
		if parent, ok := ui.parent.?; ok && parent.increase_size_to != nil {
			parent->increase_size_to(
				common.Pixel_Dimensions(ui.top_left - parent.top_left) + ui.size,
			)
		}
	}
	ui.after_add = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui->increase_size_to(common.Pixel_Dimensions(ui.next_elem_pos - ui.top_left) + size)
	}
	return ui
}

// Returns how often this button was pressed during the previous frame
button :: proc(ui: ^UI, label: string, key := 0) -> uint {
	id := id_from(ui.id, label, key)

	times_pressed: uint = 0

	text := common.Text_With_Layout{label, .Proportional}
	text_size := ui.render_api->get_text_size(text)
	button_size := text_size + 2 * common.Pixel_Dimensions(ui.styling.padding)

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
		ui.input.mouse_pos.x >= ui.next_elem_pos.x &&
		ui.input.mouse_pos.x < ui.next_elem_pos.x + button_size.x &&
		ui.input.mouse_pos.y >= ui.next_elem_pos.y &&
		ui.input.mouse_pos.y < ui.next_elem_pos.y + button_size.y
	if hovering {
		ui.state.hot = id
	}

	ui.render_api->draw_rect(ui.next_elem_pos, button_size, gray(active ? 50 : 200))
	ui.render_api->draw_rect(
		ui.next_elem_pos + (active ? 2 : 0),
		button_size - 2,
		active ? gray(100) : hot ? gray(125) : gray(150),
	)
	ui.render_api->draw_text(
		text,
		ui.next_elem_pos + common.Screen_Pos(ui.styling.padding) + (active ? 1 : 0),
		gray(0),
	)

	if ui.after_add != nil do ui->after_add(button_size)
	return times_pressed
}
