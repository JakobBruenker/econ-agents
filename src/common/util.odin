package reagence_common

import "core:strings"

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
