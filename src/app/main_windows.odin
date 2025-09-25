package reagence

import "base:intrinsics"
import "base:runtime"
import "core:log"
import win "core:sys/windows"
import "core:time"

import "../common"

@(private = "file")
global_running, global_paused: bool

// TODO consider using core:time
@(private = "file")
PERF_COUNT_FREQUENCY: win.LARGE_INTEGER
@(init, private = "file")
win32_init_perf_count_frequency :: proc() {win.QueryPerformanceFrequency(&PERF_COUNT_FREQUENCY)}

win32_get_file_last_write_time :: proc(path: win.LPCWSTR) -> (last_write_time: win.FILETIME) {
	data: win.WIN32_FILE_ATTRIBUTE_DATA
	if win.GetFileAttributesExW(path, win.GetFileExInfoStandard, &data) do last_write_time = data.ftLastWriteTime
	return last_write_time
}

update_and_render_stub: common.Update_And_Render : proc(memory: ^common.Game_Memory) {
	log.warn("update_and_render_stub called")
}

Win32_Game_Code :: struct {
	game_code_dll:       win.HMODULE,
	dll_last_write_time: win.FILETIME,
	update_and_render:   common.Update_And_Render,
	is_valid:            bool,
}

LIB_PATH :: "../lib/"
REAGENCE_ORIG_DLL_NAME :: LIB_PATH + "reagence_lib.dll"
REAGENCE_COPY_DLL_NAME :: LIB_PATH + "reagence_lib_copy.dll"

@(private = "file")
win32_load_game_code :: proc(orig_dll_path, copy_dll_path: win.LPCWSTR) -> Win32_Game_Code {
	copy_dll_name := win.L(REAGENCE_COPY_DLL_NAME)
	last_write_time := win32_get_file_last_write_time(orig_dll_path)
	is_valid := false
	game_code_dll: win.HMODULE
	update_and_render: common.Update_And_Render
	if win.CopyFileW(orig_dll_path, copy_dll_path, false) {
		game_code_dll = win.LoadLibraryW(copy_dll_name)
		update_and_render = cast(common.Update_And_Render)win.GetProcAddress(
			game_code_dll,
			"update_and_render",
		)
		is_valid = update_and_render != nil
	}
	if !is_valid {
		update_and_render = update_and_render_stub
	}
	return {game_code_dll, last_write_time, update_and_render, is_valid}
}

@(private = "file")
win32_unload_game_code :: proc(game: ^Win32_Game_Code) {
	if game.game_code_dll != nil do win.FreeLibrary(game.game_code_dll)
	game^ = {
		update_and_render = update_and_render_stub,
	}
}

Win32_State :: struct {
	game_memory_block_size: u64,
	game_memory_block:      rawptr,
	exe_dir:                [win.MAX_PATH]u16,
	exe_dir_length:         int,
}

win32_get_wall_clock :: proc() -> win.LARGE_INTEGER {
	time: win.LARGE_INTEGER
	win.QueryPerformanceCounter(&time)
	return time
}

win32_seconds_elapsed :: proc(start, end: win.LARGE_INTEGER) -> f32 {
	return f32(end - start) / f32(PERF_COUNT_FREQUENCY)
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
	for i = 0; filename[i] != 0; i += 1 {
		buf[state.exe_dir_length + i] = filename[i]
	}
	total_length := state.exe_dir_length + i
	assert(total_length < len(buf))
	if total_length < len(buf) do buf[total_length] = 0
	buf[len(buf) - 1] = 0
	return win.LPCWSTR(raw_data(buf))
}

TMP_DIR :: "../tmp/"

platform_main :: proc() {
	desired_scheduler_ms: win.DWORD = 1
	sleep_is_granular := win.timeBeginPeriod(desired_scheduler_ms) == win.TIMERR_NOERROR
	defer win.timeEndPeriod(desired_scheduler_ms)

	// TODO get actual monitor refresh rate; it should be a multiple of our framerate
	monitor_refresh_rate :: 60
	target_fps :: monitor_refresh_rate
	target_seconds_per_frame := 1 / f32(target_fps)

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

	if memory.permanent_storage == nil do win32_panic(win.L("VirtualAlloc failed"))

	orig_dll_path_buf: [win.MAX_PATH]u16
	temp_dll_path_buf: [win.MAX_PATH]u16
	orig_dll_path := win32_get_exe_rel_file_path(
		&orig_dll_path_buf,
		&state,
		win.L(REAGENCE_ORIG_DLL_NAME),
	)
	copy_dll_path := win32_get_exe_rel_file_path(
		&temp_dll_path_buf,
		&state,
		win.L(REAGENCE_COPY_DLL_NAME),
	)
	game := win32_load_game_code(orig_dll_path, copy_dll_path)
	defer {
		win.FreeLibrary(game.game_code_dll)
		win.DeleteFileW(copy_dll_path)
	}
	if !game.is_valid do win32_panic(win.L("Could not load " + REAGENCE_ORIG_DLL_NAME))

	last_counter := win32_get_wall_clock()
	global_running = true
	for global_running {
		new_dll_write_time := win32_get_file_last_write_time(orig_dll_path)
		if win.CompareFileTime(&new_dll_write_time, &game.dll_last_write_time) != 0 {
			win32_unload_game_code(&game)
			game = win32_load_game_code(orig_dll_path, copy_dll_path)
		}

		game.update_and_render(&memory)

		work_counter := win32_get_wall_clock()
		work_seconds_elapsed := win32_seconds_elapsed(last_counter, work_counter)
		seconds_elapsed_for_frame := work_seconds_elapsed
		if seconds_elapsed_for_frame < target_seconds_per_frame {
			if sleep_is_granular {
				sleep_for :=
					time.Duration(
						(target_seconds_per_frame - seconds_elapsed_for_frame) * f32(time.Second),
					) -
					1 * time.Millisecond // safety margin
				time.accurate_sleep(sleep_for)
			}
			test_seconds_elapsed_for_frame := win32_seconds_elapsed(
				last_counter,
				win32_get_wall_clock(),
			)
			if test_seconds_elapsed_for_frame > target_seconds_per_frame {
				log.warnf(
					"Sleep overslept: %.02fms",
					1000.0 * (test_seconds_elapsed_for_frame - target_seconds_per_frame),
				)
			}
			for seconds_elapsed_for_frame < target_seconds_per_frame {
				seconds_elapsed_for_frame = win32_seconds_elapsed(
					last_counter,
					win32_get_wall_clock(),
				)
			}
		} else {
			log.warnf(
				"Work for frame took too long: %.02fms",
				1000.0 * (seconds_elapsed_for_frame - target_seconds_per_frame),
			)
		}

		end_counter := win32_get_wall_clock()
		frame_seconds := win32_seconds_elapsed(last_counter, end_counter)
		last_counter = end_counter

		fps := 1 / frame_seconds
		max_fps := 1 / work_seconds_elapsed
		log.debugf(
			"FPS: %.02f, ms: %.02f (achievable FPS: %.02f, ms: %.02f)",
			fps,
			1000.0 * frame_seconds,
			max_fps,
			1000.0 * work_seconds_elapsed,
		)
	}
}
