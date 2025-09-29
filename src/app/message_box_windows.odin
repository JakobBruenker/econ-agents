package reagence

import "base:runtime"
import "core:log"
import win "core:sys/windows"

win32_panic :: proc(message: win.LPCWSTR, location := #caller_location) {
	log.fatal(runtime.cstring16_to_string16(message), location = location)
	win32_msg_box(message, "Fatal Error", win.MB_ICONERROR | win.MB_OK)
	win.ExitProcess(1)
}

win32_msg_box :: proc(message: win.LPCWSTR, title: win.LPCWSTR, flags: u32) {
	win.MessageBoxW(nil, message, title, flags)
}
