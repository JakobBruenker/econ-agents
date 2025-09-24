package reagence_common

import "base:runtime"
import "core:strings"

assertion_failure_proc: runtime.Assertion_Failure_Proc : proc(
	prefix, message: string,
	loc: runtime.Source_Code_Location,
) -> ! {
	loc := loc
	loc.file_path, _ = strings.replace(
		loc.file_path,
		"/generated/",
		"/src/",
		n = 1,
		allocator = context.temp_allocator,
	)
	runtime.default_assertion_failure_proc(prefix, message, loc)
}
