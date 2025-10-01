package reagence_common

import "core:time"

Game_Memory :: struct {
	is_initialized:         bool,
	permanent_storage_size: u64,
	permanent_storage:      rawptr,
}

Frame_Stats :: struct {
	last_frame_duration: time.Duration,
	last_work_duration:  time.Duration,
}

Mouse_Button :: enum {
	Left,
	Right,
	Middle,
	Back,
	Forward,
}

Input :: struct {
	mouse_pos:     Screen_Pos,
	mouse_buttons: [Mouse_Button]struct {
		half_transitions: uint,
		ended_down:       bool,
	},
}

Pixel_Unit :: distinct f32

Screen_Pos :: distinct [2]Pixel_Unit
Pixel_Dimensions :: distinct [2]Pixel_Unit
Color :: distinct [4]u8 // RGBA

Rect :: struct {
	top_left: Screen_Pos,
	size:     Pixel_Dimensions,
}

scale_screen_pos :: proc(scale: f32, pos: Screen_Pos) -> Screen_Pos {
	return {Pixel_Unit(scale), Pixel_Unit(scale)} * pos
}

scale_pixel_dimensions :: proc(scale: f32, dim: Pixel_Dimensions) -> Pixel_Dimensions {
	return {Pixel_Unit(scale), Pixel_Unit(scale)} * dim
}

scale_rect :: proc(scale: f32, rect: Rect) -> Rect {
	return Rect {
		top_left = scale_screen_pos(scale, rect.top_left),
		size = scale_pixel_dimensions(scale, rect.size),
	}
}

Font_Spacing :: enum {
	Proportional,
	Monospace,
}

Text_With_Layout :: struct {
	text:    string,
	spacing: Font_Spacing,
}

Render_Api :: struct {
	_render_data:  rawptr,
	draw_text:     proc(
		this: ^Render_Api,
		scale: f32,
		font_size: Pixel_Unit,
		text_with_layout: Text_With_Layout,
		top_left: Screen_Pos,
		color: Color,
	),
	get_text_size: proc(
		this: ^Render_Api,
		scale: f32,
		font_size: Pixel_Unit,
		text_with_layout: Text_With_Layout,
	) -> Pixel_Dimensions,
	draw_rect:     proc(this: ^Render_Api, scale: f32, rect: Rect, color: Color),
	draw_circle:   proc(
		this: ^Render_Api,
		scale: f32,
		center: Screen_Pos,
		radius: Pixel_Unit,
		color: Color,
	),
	draw_line:     proc(
		this: ^Render_Api,
		scale: f32,
		start: Screen_Pos,
		end: Screen_Pos,
		thickness: Pixel_Unit,
		color: Color,
	),
	begin_clip:    proc(this: ^Render_Api, scale: f32, rect: Rect),
	end_clip:      proc(this: ^Render_Api),
}

Render :: #type proc(
	api: ^Render_Api,
	screen_size: Pixel_Dimensions,
	memory: ^Game_Memory,
	input: Input,
	frame_stats: Frame_Stats,
)
