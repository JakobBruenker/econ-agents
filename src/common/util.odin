package reagence_common

import "base:runtime"
import "core:log"
import "core:mem"
import "core:strings"

main_context: runtime.Context
@(init)
init_main_context :: proc "contextless" () {
	context = runtime.default_context()

	context.allocator = mem.panic_allocator()

	context.assertion_failure_proc = proc(
		prefix, message: string,
		loc: runtime.Source_Code_Location,
	) -> ! {
		loc := loc
		loc.file_path = non_generated_file_path(loc.file_path, allocator = context.temp_allocator)
		runtime.default_assertion_failure_proc(prefix, message, loc)
	}

	// TODO use Multi_Logger to log to both console and file
	context.logger = log.create_console_logger(
		lowest = .Debug when ODIN_DEBUG else .Info,
		opt = {.Level, .Time, .Short_File_Path, .Line, .Terminal_Color},
		allocator = context.temp_allocator,
	)

	main_context = context
}

non_generated_file_path :: proc(file_path: string, allocator := context.allocator) -> string {
	normalized, _ := strings.replace(
		file_path,
		"/generated/",
		"/src/",
		n = 1,
		allocator = allocator,
	)
	return normalized
}
