package reagence_gui

import "base:intrinsics"
import "core:hash/xxhash"
import "core:mem"

import "../../common"

// Hot: item focused/hovered
// Active: item being interacted with (e.g. mouse button held down on it)
UI_State :: struct {
	hot:    Maybe(UI_ID),
	active: Maybe(UI_ID),
	scale:  f32,
}

UI_ID :: distinct u64

id_from_parent_data_key :: proc(parent: Maybe(UI_ID), data: $T, key: int) -> UI_ID {
	data_bytes: []u8
	when T == string {
		data_bytes = raw_data(data)[:len(data)]
	} else when intrinsics.type_base_type(T) == [2]common.Pixel_Unit || T == common.Pixel_Unit {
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

rect_intersection :: proc(a, b: common.Rect) -> common.Rect {
	min_x := max(a.top_left.x, b.top_left.x)
	min_y := max(a.top_left.y, b.top_left.y)
	max_x := min(a.top_left.x + a.size.x, b.top_left.x + b.size.x)
	max_y := min(a.top_left.y + a.size.y, b.top_left.y + b.size.y)
	return {top_left = {min_x, min_y}, size = {max(0, max_x - min_x), max(0, max_y - min_y)}}
}

clip_rect_intersection :: proc(parent: Maybe(common.Rect), this: common.Rect) -> common.Rect {
	parent_rect, has_parent := parent.?
	if !has_parent do return this
	return rect_intersection(parent_rect, this)
}

in_rect :: proc(scale: f32, pos: common.Screen_Pos, rect: common.Rect) -> bool {
	scaled_rect := common.scale_rect(scale, rect)
	result :=
		pos.x >= scaled_rect.top_left.x &&
		pos.x < scaled_rect.top_left.x + scaled_rect.size.x &&
		pos.y >= scaled_rect.top_left.y &&
		pos.y < scaled_rect.top_left.y + scaled_rect.size.y
	return result
}

UI :: struct {
	id:               Maybe(UI_ID),
	parent:           Maybe(^UI),
	top_left:         common.Screen_Pos,
	next_elem_pos:    common.Screen_Pos,
	size:             common.Pixel_Dimensions,
	clip_rect:        Maybe(common.Rect),
	prev_state:       ^UI_State,
	state:            ^UI_State,
	input:            common.Input,
	styling:          Styling,
	render_api:       ^common.Render_Api,

	// PERF: Should we use switch instead of a vtable? (Could this be bad if mods try to add widgets?)
	increase_size_to: proc(ui: ^UI, size: common.Pixel_Dimensions),
	add:              proc(
		ui: ^UI,
		added_element_size: common.Pixel_Dimensions,
	) -> (
		top_left: common.Screen_Pos
	),
}

Styling :: struct {
	padding:   [2]common.Pixel_Unit,
	spacing:   [2]common.Pixel_Unit,
	font_size: common.Pixel_Unit,
}

gray :: proc(v: u8) -> common.Color {
	return {v, v, v, 255}
}

max_dims :: proc(a, b: common.Pixel_Dimensions) -> common.Pixel_Dimensions {
	return {max(a.x, b.x), max(a.y, b.y)}
}

offset :: proc(parent: ^UI, position: common.Screen_Pos, floating := true, key := 0) -> UI {
	id := id_from(parent.id, position, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = 0
	ui.top_left = ui.top_left + position
	ui.next_elem_pos = ui.top_left
	ui.clip_rect = floating ? nil : parent.clip_rect // TODO should we just always clip?
	if floating {
		ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
			ui.size = max_dims(ui.size, size)
		}
		ui.add = proc(ui: ^UI, added_element_size: common.Pixel_Dimensions) -> common.Screen_Pos {
			ui->increase_size_to(added_element_size)
			assert(ui.next_elem_pos == ui.top_left)
			return ui.top_left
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
		ui.add = proc(ui: ^UI, added_element_size: common.Pixel_Dimensions) -> common.Screen_Pos {
			ui->increase_size_to(added_element_size)
			assert(ui.next_elem_pos == ui.top_left)
			return ui.top_left
		}
	}
	return ui
}

row :: proc(parent: ^UI, key := 0) -> UI {
	id := id_from(parent.id, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = 0
	ui.top_left = parent->add(ui.size)
	ui.next_elem_pos = ui.top_left
	ui.clip_rect = parent.clip_rect
	ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui.size = max_dims(ui.size, size)
		ui.next_elem_pos.x = ui.top_left.x + ui.size.x
		if parent, ok := ui.parent.?; ok && parent.increase_size_to != nil {
			parent->increase_size_to(
				common.Pixel_Dimensions(ui.top_left - parent.top_left) + ui.size,
			)
		}
	}
	ui.add = proc(ui: ^UI, size: common.Pixel_Dimensions) -> common.Screen_Pos {
		next_pos := ui.next_elem_pos
		ui->increase_size_to({ui.next_elem_pos.x - ui.top_left.x + size.x, size.y})
		return next_pos
	}
	return ui
}

column :: proc(parent: ^UI, key := 0) -> UI {
	id := id_from(parent.id, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = 0
	ui.top_left = parent->add(ui.size)
	ui.next_elem_pos = ui.top_left
	ui.clip_rect = parent.clip_rect
	ui.increase_size_to = proc(ui: ^UI, size: common.Pixel_Dimensions) {
		ui.size = max_dims(ui.size, size)
		ui.next_elem_pos.y = ui.top_left.y + ui.size.y
		if parent, ok := ui.parent.?; ok && parent.increase_size_to != nil {
			parent->increase_size_to(
				common.Pixel_Dimensions(ui.top_left - parent.top_left) + ui.size,
			)
		}
	}
	ui.add = proc(ui: ^UI, size: common.Pixel_Dimensions) -> common.Screen_Pos {
		next_pos := ui.next_elem_pos
		ui->increase_size_to({size.x, ui.next_elem_pos.y - ui.top_left.y + size.y})
		return next_pos
	}
	return ui
}

pane :: proc(parent: ^UI, size: common.Pixel_Dimensions, draw_background := true, key := 0) -> UI {
	id := id_from(parent.id, size, key)

	ui := parent^
	ui.id = id
	ui.parent = parent
	ui.size = size
	ui.top_left = parent->add(size)
	ui.next_elem_pos = ui.top_left
	ui.increase_size_to = nil
	clip_rect := clip_rect_intersection(parent.clip_rect, {ui.top_left, ui.size})
	ui.clip_rect = clip_rect
	ui.add = proc(ui: ^UI, added_element_size: common.Pixel_Dimensions) -> common.Screen_Pos {
		return ui.top_left
	}

	if draw_background {
		ui.render_api->begin_clip(ui.state.scale, clip_rect); defer ui.render_api->end_clip()
		ui.render_api->draw_rect(ui.state.scale, {ui.top_left, ui.size}, gray(220))
		ui.render_api->draw_rect(ui.state.scale, {ui.top_left + 1, ui.size - 2}, gray(255))
	}

	return ui
}

spacer :: proc(ui: ^UI, spacing: Maybe(common.Pixel_Dimensions) = nil) {
	ui->add(spacing.? or_else common.Pixel_Dimensions(ui.styling.spacing))
}

// Returns how often this button was pressed during the previous frame
button :: proc(ui: ^UI, label: string, key := 0) -> uint {
	id := id_from(ui.id, label, key)

	times_pressed: uint = 0

	text := common.Text_With_Layout{label, .Proportional}
	text_size := ui.render_api->get_text_size(ui.state.scale, ui.styling.font_size, text)
	button_size := text_size + 2 * common.Pixel_Dimensions(ui.styling.padding)

	assert(ui.add != nil)
	top_left := ui.add != nil ? ui->add(button_size) : ui.top_left
	clip_rect := clip_rect_intersection(ui.clip_rect, {top_left, button_size})

	hot := ui.prev_state.hot == id
	active := ui.prev_state.active == id
	left_mouse := ui.input.mouse_buttons[.Left]
	left_mouse_went_down := left_mouse.ended_down && left_mouse.half_transitions > 0
	left_mouse_went_up := !left_mouse.ended_down && left_mouse.half_transitions > 0

	hovering := in_rect(ui.state.scale, ui.input.mouse_pos, clip_rect)

	if active {
		if left_mouse_went_up {
			if hot do times_pressed = (left_mouse.half_transitions + (left_mouse.ended_down ? 0 : 1)) / 2
			ui.state.active = nil
		}
	} else if hot {
		if left_mouse_went_down {
			if left_mouse.ended_down {
				ui.state.active = id
			} else if hovering && left_mouse.half_transitions > 1 {
				times_pressed = (left_mouse.half_transitions + 1) / 2
			}
		}
	}

	if hovering {
		ui.state.hot = id
	}

	ui.render_api->begin_clip(ui.state.scale, clip_rect); defer ui.render_api->end_clip()
	ui.render_api->draw_rect(ui.state.scale, {top_left, button_size}, gray(active ? 50 : 200))
	ui.render_api->draw_rect(
		ui.state.scale,
		{top_left + (active ? 2 : 0), button_size - 2},
		active ? gray(100) : hot ? gray(125) : gray(150),
	)
	ui.render_api->draw_text(
		ui.state.scale,
		ui.styling.font_size,
		text,
		top_left + common.Screen_Pos(ui.styling.padding) + (active ? 1 : 0),
		gray(0),
	)

	return times_pressed
}
