package reagence

import win "core:sys/windows"

win32_panic :: proc(message: win.LPCWSTR) {
	win32_msg_box(message, win.L("Fatal Error"), win.MB_ICONERROR | win.MB_OK)
	win.ExitProcess(1)
}

win32_warning :: proc(message: win.LPCWSTR) {
	win32_msg_box(message, win.L("Warning"), win.MB_ICONWARNING | win.MB_OK)
}

win32_msg_box :: proc(message: win.LPCWSTR, title: win.LPCWSTR, flags: u32) {
	win.MessageBoxW(nil, message, title, flags)
}
