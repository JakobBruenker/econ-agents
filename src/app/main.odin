package reagence

import "base:runtime"
import "core:log"
import "core:mem"

import "../common"

main :: proc() {
	context.allocator = mem.panic_allocator()

	context.assertion_failure_proc = proc(
		prefix, message: string,
		loc: runtime.Source_Code_Location,
	) -> ! {
		loc := loc
		loc.file_path = common.non_generated_file_path(
			loc.file_path,
			allocator = context.temp_allocator,
		)
		runtime.default_assertion_failure_proc(prefix, message, loc)
	}

	// TODO use Multi_Logger to log to both console and file
	context.logger = log.create_console_logger(
		lowest = .Debug when ODIN_DEBUG else .Info,
		opt = {.Level, .Time, .Short_File_Path, .Line, .Terminal_Color},
		allocator = context.temp_allocator,
	)

	platform_main()
}
