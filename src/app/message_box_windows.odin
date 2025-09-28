package reagence

import "core:c/libc"
import "core:log"
import win "core:sys/windows"

win32_panic :: proc(message: win.LPCWSTR, location := #caller_location) {
	if msg, err := win.wstring_to_utf8_alloc(
		message,
		int(libc.wcslen(message)),
		allocator = context.temp_allocator,
	); err == .None {
		log.fatal(msg, location = location)
	}
	win32_msg_box(message, win.L("Fatal Error"), win.MB_ICONERROR | win.MB_OK)
	win.ExitProcess(1)
}

win32_msg_box :: proc(message: win.LPCWSTR, title: win.LPCWSTR, flags: u32) {
	win.MessageBoxW(nil, message, title, flags)
}
