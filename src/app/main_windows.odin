package reagence

import "base:intrinsics"
import "base:runtime"
import "core:c"
import "core:c/libc"
import "core:container/lru"
import "core:fmt"
import "core:log"
import "core:math"
import "core:strings"
import win "core:sys/windows"
import "core:time"

import "vendor:raylib"

import "../common"

@(private = "file")
global_running: bool

win32_get_file_last_write_time :: proc(path: win.LPCWSTR) -> (last_write_time: win.FILETIME) {
	data: win.WIN32_FILE_ATTRIBUTE_DATA
	if win.GetFileAttributesExW(path, win.GetFileExInfoStandard, &data) do last_write_time = data.ftLastWriteTime
	return last_write_time
}

render_stub: common.Render : proc(
	api: ^common.Render_Api,
	screen_size: common.Pixel_Dimensions,
	memory: ^common.Game_Memory,
	input: common.Input,
	frame_stats: common.Frame_Stats,
) {
	log.warn("render_stub called")
}

Win32_Game_Code :: struct {
	game_code_dll:       win.HMODULE,
	dll_last_write_time: win.FILETIME,
	render:              common.Render,
	is_valid:            bool,
}

LIB_PATH :: "../lib/"
REAGENCE_ORIG_DLL_NAME :: LIB_PATH + "reagence_lib.dll"
REAGENCE_COPY_DLL_NAME :: LIB_PATH + "reagence_lib_copy.dll"

@(private = "file")
win32_load_game_code :: proc(orig_dll_path, copy_dll_path: win.LPCWSTR) -> Win32_Game_Code {
	last_write_time := win32_get_file_last_write_time(orig_dll_path)
	is_valid := false
	game_code_dll: win.HMODULE
	render: common.Render
	if win.CopyFileW(orig_dll_path, copy_dll_path, false) {
		game_code_dll = win.LoadLibraryW(REAGENCE_COPY_DLL_NAME)
		render = cast(common.Render)win.GetProcAddress(game_code_dll, "render")
		is_valid = render != nil
	}
	if !is_valid {
		render = render_stub
	}
	return {game_code_dll, last_write_time, render, is_valid}
}

@(private = "file")
win32_unload_game_code :: proc(game: ^Win32_Game_Code) {
	if game.game_code_dll != nil do win.FreeLibrary(game.game_code_dll)
	game^ = {
		render = render_stub,
	}
}

Win32_State :: struct {
	game_memory_block_size: u64,
	game_memory_block:      rawptr,
	exe_dir:                [win.MAX_PATH]u16,
	exe_dir_length:         int,
}

win32_get_exe_dir :: proc(buf: ^[win.MAX_PATH]u16) -> (dir_length: int) {
	length := win.GetModuleFileNameW(hModule = nil, lpFilename = &buf[0], nSize = win.MAX_PATH)
	success := length != 0
	assert(success)
	if success {
		for index := int(length - 1); index >= 0; index -= 1 {
			c := buf[index]
			if c == u16('\\') {
				dir_length = index + 1
				buf[dir_length] = 0
				break
			}
		}
	} else {
		buf[0] = 0
	}

	return dir_length
}

// TODO use proper path handling (MAX_PATH is a lie)
win32_get_exe_rel_file_path :: proc(
	buf: ^[win.MAX_PATH]u16,
	state: ^Win32_State,
	filename: win.LPCWSTR,
) -> win.LPCWSTR {
	// TODO bounds checking
	for i in 0 ..< state.exe_dir_length {
		buf[i] = state.exe_dir[i]
	}
	i: int
	// TODO there's probably a better way to do this now
	raw_filename := cast([^]u16)(filename)
	for i = 0; raw_filename[i] != 0; i += 1 {
		buf[state.exe_dir_length + i] = raw_filename[i]
	}
	total_length := state.exe_dir_length + i
	assert(total_length < len(buf))
	if total_length < len(buf) do buf[total_length] = 0
	buf[len(buf) - 1] = 0
	return win.LPCWSTR(raw_data(buf))
}

Render_Data :: struct {
	font_caches: [common.Font_Spacing]lru.Cache(common.Pixel_Unit, raylib.Font),
}

to_base :: proc(a: $T) -> intrinsics.type_base_type(T) {
	return intrinsics.type_base_type(T)(a)
}

rect_vecs :: proc(scale: f32, rect: common.Rect) -> (position, size: raylib.Vector2) {
	scaled_rect := common.scale_rect(scale, rect)
	position = {to_base(scaled_rect.top_left.x), to_base(scaled_rect.top_left.y)}
	size = {to_base(scaled_rect.size.x), to_base(scaled_rect.size.y)}
	return
}

rect_ints :: proc(scale: f32, rect: common.Rect) -> (x, y, width, height: i32) {
	scaled_rect := common.scale_rect(scale, rect)
	x, y, width, height =
		i32(math.floor(to_base(scaled_rect.top_left.x))),
		i32(math.floor(to_base(scaled_rect.top_left.y))),
		i32(math.ceil(to_base(scaled_rect.size.x))),
		i32(math.ceil(to_base(scaled_rect.size.y)))
	return
}

get_font :: proc(
	render_data: ^Render_Data,
	font_spacing: common.Font_Spacing,
	size: common.Pixel_Unit,
) -> raylib.Font {
	font_cache := &render_data.font_caches[font_spacing]
	font, ok := lru.get(font_cache, size)
	if !ok {
		font = load_font(render_data^, font_spacing, size)
		lru.set(font_cache, size, font)
	}
	return font
}

FONT_SPACING :: 0.5

build_render_api :: proc(render_data: ^Render_Data) -> common.Render_Api {
	api := common.Render_Api {
		_render_data = render_data,
		draw_text = proc(
			this: ^common.Render_Api,
			scale: f32,
			font_size: common.Pixel_Unit,
			text_with_layout: common.Text_With_Layout,
			top_left: common.Screen_Pos,
			color: common.Color,
		) {
			render_data := cast(^Render_Data)(this._render_data)
			if font_size == 0 do return
			scaled_font_size := common.Pixel_Unit(scale) * font_size
			font := get_font(render_data, text_with_layout.spacing, scaled_font_size)
			raylib.DrawTextEx(
				font,
				strings.clone_to_cstring(text_with_layout.text),
				scale * raylib.Vector2{to_base(top_left.x), to_base(top_left.y)},
				to_base(scaled_font_size),
				scale * FONT_SPACING,
				raylib.Color(color),
			)
		},
		get_text_size = proc(
			this: ^common.Render_Api,
			scale: f32,
			font_size: common.Pixel_Unit,
			text_with_layout: common.Text_With_Layout,
		) -> common.Pixel_Dimensions {
			render_data := cast(^Render_Data)(this._render_data)
			scaled_font_size := common.Pixel_Unit(scale) * font_size
			font := get_font(render_data, text_with_layout.spacing, scaled_font_size)
			size := raylib.MeasureTextEx(
				font,
				strings.clone_to_cstring(text_with_layout.text),
				to_base(font_size),
				FONT_SPACING,
			)
			return {common.Pixel_Unit(size.x), common.Pixel_Unit(size.y)}
		},
		draw_rect = proc(
			_: ^common.Render_Api,
			scale: f32,
			rect: common.Rect,
			color: common.Color,
		) {
			raylib.DrawRectangleV(rect_vecs(scale, rect), raylib.Color(color))
		},
		draw_circle = proc(
			this: ^common.Render_Api,
			scale: f32,
			center: common.Screen_Pos,
			radius: common.Pixel_Unit,
			color: common.Color,
		) {
			raylib.DrawCircleV(
				scale * raylib.Vector2{to_base(center.x), to_base(center.y)},
				scale * to_base(radius),
				raylib.Color(color),
			)
		},
		draw_line = proc(
			this: ^common.Render_Api,
			scale: f32,
			start: common.Screen_Pos,
			end: common.Screen_Pos,
			thickness: common.Pixel_Unit,
			color: common.Color,
		) {
			raylib.DrawLineEx(
				scale * raylib.Vector2{to_base(start.x), to_base(start.y)},
				scale * raylib.Vector2{to_base(end.x), to_base(end.y)},
				scale * to_base(thickness),
				raylib.Color(color),
			)
		},
		begin_clip = proc(this: ^common.Render_Api, scale: f32, rect: common.Rect) {
			// TODO once we don't use raylib anymore, might want to use the stencil buffer instead, if that allows combining draw calls
			raylib.BeginScissorMode(rect_ints(scale, rect))
		},
		end_clip = proc(this: ^common.Render_Api) {
			raylib.EndScissorMode()
		},
	}
	return api
}

Timings :: struct {
	frame_start,
	dll_check_done,
	got_input,
	render_start,
	render_end,
	drawing_done,
	sleep_end: time.Tick,
}

show_timings :: proc(timings: Timings) -> string {
	return fmt.tprintf(
		"Timings (in ms):\n  DLL check: %.02f\n  Get input: %.02f\n  InitDrawing: %.02f\n  Render: %.02f\n  Drawing: %.02f\n  Sleep: %.02f\n",
		time.duration_milliseconds(time.tick_diff(timings.frame_start, timings.dll_check_done)),
		time.duration_milliseconds(time.tick_diff(timings.dll_check_done, timings.got_input)),
		time.duration_milliseconds(time.tick_diff(timings.got_input, timings.render_start)),
		time.duration_milliseconds(time.tick_diff(timings.render_start, timings.render_end)),
		time.duration_milliseconds(time.tick_diff(timings.render_end, timings.drawing_done)),
		time.duration_milliseconds(time.tick_diff(timings.drawing_done, timings.sleep_end)),
	)
}

load_font :: proc(
	render_data: Render_Data,
	spacing: common.Font_Spacing,
	font_size: common.Pixel_Unit,
) -> raylib.Font {
	DATA_DIR :: "data/"
	FONTS_DIR :: DATA_DIR + "fonts/"
	filepath: cstring
	switch spacing {
	case .Monospace:
		filepath = FONTS_DIR + "RobotoMono-Regular.ttf"
	case .Proportional:
		filepath = FONTS_DIR + "Roboto-Regular.ttf"
	}
	return raylib.LoadFontEx(filepath, i32(font_size), nil, 0)
}

platform_main :: proc() {
	desired_scheduler_ms: win.DWORD = 1
	sleep_is_granular := win.timeBeginPeriod(desired_scheduler_ms) == win.TIMERR_NOERROR
	defer win.timeEndPeriod(desired_scheduler_ms)

	// TODO get actual monitor refresh rate; it should be a multiple of our framerate
	monitor_refresh_rate_hz :: 60
	target_fps :: monitor_refresh_rate_hz
	target_duration_per_frame := time.Duration(math.round(f32(time.Second) / f32(target_fps)))

	when common.REAGENCE_INTERNAL {
		base_address: win.LPVOID = rawptr(uintptr(2 * runtime.Terabyte))
	} else {
		base_address: win.LPVOID = nil
	}

	memory := common.Game_Memory {
		is_initialized         = false,
		permanent_storage_size = 64 * runtime.Megabyte,
	}

	state := Win32_State {
		game_memory_block_size = memory.permanent_storage_size,
	}
	state.exe_dir_length = win32_get_exe_dir(&state.exe_dir)

	state.game_memory_block = win.VirtualAlloc(
		base_address,
		uint(state.game_memory_block_size),
		win.MEM_COMMIT | win.MEM_RESERVE,
		win.PAGE_READWRITE,
	)
	memory.permanent_storage = state.game_memory_block

	if memory.permanent_storage == nil do win32_panic("VirtualAlloc failed")

	orig_dll_path_buf: [win.MAX_PATH]u16
	temp_dll_path_buf: [win.MAX_PATH]u16
	orig_dll_path := win32_get_exe_rel_file_path(
		&orig_dll_path_buf,
		&state,
		REAGENCE_ORIG_DLL_NAME,
	)
	copy_dll_path := win32_get_exe_rel_file_path(
		&temp_dll_path_buf,
		&state,
		REAGENCE_COPY_DLL_NAME,
	)
	game := win32_load_game_code(orig_dll_path, copy_dll_path)
	defer {
		win.FreeLibrary(game.game_code_dll)
		win.DeleteFileW(copy_dll_path)
	}
	if !game.is_valid do win32_panic("Could not load " + REAGENCE_ORIG_DLL_NAME)

	raylib.SetTraceLogCallback(
		proc "c" (log_level: raylib.TraceLogLevel, text: cstring, args: ^c.va_list) {
			context = common.main_context
			log_level_map := [raylib.TraceLogLevel]Maybe(log.Level) {
				.ALL     = nil,
				.TRACE   = nil,
				.DEBUG   = .Debug,
				.INFO    = .Info,
				.WARNING = .Warning,
				.ERROR   = .Error,
				.FATAL   = .Fatal,
				.NONE    = nil,
			}
			// UNSAFE gcc requires using va_copy here. But that results in an LLVM error.
			#assert(ODIN_OS == .Windows) // not sure this is the correct check, might work if you use MSVC to cross-compile
			// If you're on Linux, check if this works reliably, otherwise just don't call SetTraceLogCallback.
			args_copy := args
			str_length := libc.vsnprintf(nil, 0, text, args_copy)
			if str_length < 0 do return
			buf := make([]u8, str_length + 1, allocator = context.temp_allocator)
			libc.vsnprintf(raw_data(buf), uint(str_length + 1), text, args)
			_ = log_level_map
			// TODO re-enable
			// if level, ok := log_level_map[log_level].?; ok do log.log(level, string(buf))
		},
	)

	// TODO MSAA does not use gamma correction correctly, leading to dark outlines
	raylib.SetConfigFlags({.MSAA_4X_HINT})
	window_width: i32 = 1280
	window_height: i32 = 720
	raylib.InitWindow(window_width, window_height, "Reagence")

	font_allocator := runtime.default_allocator()
	font_caches: [common.Font_Spacing]lru.Cache(common.Pixel_Unit, raylib.Font)
	for &font_cache in font_caches {
		font_cache = {
			on_remove = proc(key: common.Pixel_Unit, value: raylib.Font, user_data: rawptr) {
				raylib.UnloadFont(value)
			},
		}
		lru.init(&font_cache, 50, font_allocator, font_allocator)
	}
	render_api := build_render_api(&Render_Data{font_caches})

	last_work_duration, last_frame_duration: time.Duration

	frame_start_tick := time.tick_now()
	last_input := common.Input{}
	global_running = true
	for global_running && !raylib.WindowShouldClose() {
		arena := runtime.arena_temp_begin(&runtime.global_default_temp_allocator_data.arena)
		// TODO Do we want a custom proc that doesn't deallocate agressively?
		// that would be something that calls arena_temp_ignore internally
		// But I'm not sure if runtime's arena support resetting blocks without freeing them even in principle
		// Note that some other arenas in the stdlib have arena_reset
		// TODO we could consider using a scratch allocator as temp_allocator and the default temp_allocator as allocator
		// This would mean that the arena doesn't have to grow as much to keep very local things in memory
		defer runtime.arena_temp_end(arena)
		context.temp_allocator = arena.arena.backing_allocator
		context.allocator = context.temp_allocator

		timings: Timings
		timings.frame_start = frame_start_tick

		new_dll_write_time := win32_get_file_last_write_time(orig_dll_path)
		if win.CompareFileTime(&new_dll_write_time, &game.dll_last_write_time) != 0 {
			win32_unload_game_code(&game)
			game = win32_load_game_code(orig_dll_path, copy_dll_path)
		}

		timings.dll_check_done = time.tick_now()

		mouse_pos := raylib.GetMousePosition()
		input := common.Input {
			mouse_pos = {
				common.Pixel_Unit(math.round(mouse_pos.x)),
				common.Pixel_Unit(math.round(mouse_pos.y)),
			},
		}
		// TODO it's still possible to miss clicks if the framerate is too low
		// TODO quick touchpad clicks are registered as one long click
		for &button, i in input.mouse_buttons {
			ended_down := raylib.IsMouseButtonDown(raylib.MouseButton(i))
			pressed := raylib.IsMouseButtonPressed(raylib.MouseButton(i))
			released := raylib.IsMouseButtonReleased(raylib.MouseButton(i))
			button = {
				ended_down = raylib.IsMouseButtonDown(raylib.MouseButton(i)),
			}
			if last_input.mouse_buttons[i].ended_down == ended_down {
				button.half_transitions = pressed || released ? 2 : 0
			} else {
				button.half_transitions = pressed && released ? 3 : 1
			}
		}
		defer last_input = input

		timings.got_input = time.tick_now()

		{
			raylib.BeginDrawing(); defer raylib.EndDrawing()
			raylib.ClearBackground(raylib.RAYWHITE)

			timings.render_start = time.tick_now()

			game.render(
				&render_api,
				common.Pixel_Dimensions {
					common.Pixel_Unit(raylib.GetScreenWidth()),
					common.Pixel_Unit(raylib.GetScreenHeight()),
				},
				&memory,
				input,
				common.Frame_Stats {
					last_frame_duration = last_frame_duration,
					last_work_duration = last_work_duration,
				},
			)

			timings.render_end = time.tick_now()
		}

		timings.drawing_done = time.tick_now()

		last_work_duration = time.tick_diff(frame_start_tick, timings.drawing_done)
		elapsed_duration := last_work_duration
		warn_about_timings := false
		if elapsed_duration < target_duration_per_frame {
			if sleep_is_granular {
				sleep_for := target_duration_per_frame - elapsed_duration - 1 * time.Millisecond // safety margin
				time.accurate_sleep(sleep_for)
			}
			when ODIN_DEBUG {
				test_duration_for_frame := time.tick_since(frame_start_tick)
				// This usually happens when the windows is not in focus
				// TODO do we have to do something about this to ensure the physics loop doesn't fall behind? (esp multiplayer)
				if test_duration_for_frame > target_duration_per_frame {
					log.warnf(
						"Overslept: %.02fms",
						1000.0 * (test_duration_for_frame - target_duration_per_frame),
					)
				}
			}
			// PERF should we use cpu_relax() (PAUSE instruction) in this loop?
			for elapsed_duration < target_duration_per_frame do elapsed_duration = time.tick_since(frame_start_tick)
		} else {
			// TODO This happens fairly frequently and seeingly randomly. Most of the time is taken up by raylib's drawing, up to 60ms.
			// Obviously it shouldn't happen.
			warn_about_timings = true
		}

		timings.sleep_end = time.tick_now()

		frame_end_tick := time.tick_now()

		when ODIN_DEBUG {
			if warn_about_timings {
				log.warnf(
					"Work for frame took too long: %.02fms over target (%0.2fms) \n%s",
					time.duration_milliseconds(last_work_duration - target_duration_per_frame),
					time.duration_milliseconds(target_duration_per_frame),
					show_timings(timings),
				)
			}
		}

		last_frame_duration = time.tick_diff(frame_start_tick, frame_end_tick)
		frame_start_tick = frame_end_tick
	}
}
