package reagence

import "base:runtime"
import "core:fmt"
import "core:mem"

import "../common"

main :: proc() {
	context.assertion_failure_proc = common.assertion_failure_proc
	context.allocator = mem.panic_allocator()

	context.logger = runtime.Logger {
		procedure = proc(
			data: rawptr,
			level: runtime.Logger_Level,
			text: string,
			options: runtime.Logger_Options,
			location := #caller_location,
		) {
			fmt.eprintfln("%s", text)
		},
		lowest_level = .Debug when true else .Info,
		options = {},
	}

	platform_main()
}
