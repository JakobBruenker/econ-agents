#+feature dynamic-literals

package meta

import "base:runtime"
import "core:bytes"
import "core:fmt"
import "core:math/rand"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:unicode"

// names must be valid Odin identifiers and start with an ASCII character
macros := map[string]proc(
	contents: []byte,
	start, end: int,
	input: string,
) -> (
	new_contents: []byte,
	new_index: int,
	error: string,
) {


	// gui[{ui, relative({200, 300}), pane({350, 300}), margin(), row()}]
	"gui" = proc(
		contents: []byte,
		start, end: int,
		input: string,
	) -> (
		new_contents: []byte,
		new_index: int,
		error: string,
	) {
		if !(input[0] == '{') {
			error = "Expected '{' at start of gui"
			return
		}
		if !(input[len(input) - 1] == '}') {
			error = "Expected '}' at end of gui"
			return
		}

		items := split_outside_brackets(input[1:len(input) - 1], ',')

		get_next_id :: proc() -> int {
			@(static) id: int
			id += 1
			return id
		}

		builder: strings.Builder
		last_name := items[0]
		for item in items[1:] {
			name := fmt.tprintf("__gui_macro_%v", get_next_id())

			arg_index := strings.index(item, "(") + 1
			if arg_index == -1 {
				error = fmt.tprintf("Expected '(' in gui item: %v", item)
				return
			}

			fmt.sbprintf(
				&builder,
				"%v := gui.%v&%v, %v; ",
				name,
				item[:arg_index],
				last_name,
				item[arg_index:],
			)
			last_name = name
		}

		start_of_line := find_start_of_line(contents, start)
		new_contents = bytes.concatenate(
			{
				contents[:start_of_line],
				transmute([]byte)strings.to_string(builder),
				contents[start_of_line:start],
				transmute([]byte)last_name,
				contents[end + 1:],
			},
		)

		return new_contents, start, ""
	},
	// anon_struct[{a, b, c}]
	"anon_struct" = proc(
		contents: []byte,
		start, end: int,
		input: string,
	) -> (
		new_contents: []byte,
		new_index: int,
		error: string,
	) {
		if !(input[0] == '{') {
			error = "Expected '{' at start of anon_struct"
			return
		}
		if !(input[len(input) - 1] == '}') {
			error = "Expected '}' at end of anon_struct"
			return
		}
		trimmed_input := strings.trim(input[1:len(input) - 1], " ")
		vars: []string = trimmed_input == "" ? {} : strings.split(trimmed_input, ",")
		struct_builder: strings.Builder
		fmt.sbprint(&struct_builder, "(struct {")
		for &var in vars {
			var = strings.trim(var, " ")
			if len(var) == 0 {
				if len(vars) <= 1 do break
				else {
					error = "Empty variable in anon_struct"
					return
				}
			}
			field_name := var[0] == '&' ? var[1:] : var
			if !(is_identifier(field_name)) {
				error = fmt.tprintf("Not a valid identifier: %v", field_name)
				return
			}
			fmt.sbprintf(&struct_builder, "%v: type_of(%v),", field_name, var)
		}
		fmt.sbprint(&struct_builder, "}) {")
		for var in vars {
			fmt.sbprintf(&struct_builder, "%v,", var)
		}
		fmt.sbprint(&struct_builder, "};")
		for &var in vars {
			fmt.sbprintf(&struct_builder, " #assert(size_of(%v) <= 16, \"use &%v\");", var, var)
		}
		output := strings.to_string(struct_builder)
		start_of_line := find_start_of_line(contents, start)
		// Find end of containing scope
		if end_of_scope, ok := find_outside_brackets(contents[end + 1:], '}').?; !ok {
			error = "Unmatched brackets in file"
			return
		} else {
			end_of_scope = end + 1 + end_of_scope
			new_contents = bytes.concatenate(
			{
				contents[0:start_of_line],
				// We need to wrap things in extra blocks because constants can't access non-constants on the same level
				{'{'},
				contents[start_of_line:start],
				transmute([]byte)output,
				{'{'},
				contents[end + 1:end_of_scope],
				{'}', '}'},
				contents[end_of_scope:],
			},
			)
			return new_contents, start, ""
		}
	},
}

is_identifier :: proc(name: string) -> bool {
	if len(name) == 0 do return false
	for c in name do if unicode.is_symbol(c) || unicode.is_space(c) do return false
	return true
}

max_macro_length: int
@(init)
init_max_macro_length :: proc() {
	for name, _ in macros {
		if len(name) > max_macro_length {
			max_macro_length = len(name)
		}
	}
}

// TODO use Ascii_Set
Uppercase :: bit_set['A' ..= 'Z']
Lowercase :: bit_set['a' ..= 'z']

INITIAL_UPPERCASE: Uppercase
INITIAL_LOWERCASE: Lowercase
INITIAL_UNDERSCORE: bool

@(init)
init_bitsets :: proc() {
	for name, _ in macros {
		if len(name) == 0 {
			continue
		}
		first := rune(name[0])
		INITIAL_UPPERCASE = INITIAL_UPPERCASE | {first}
		INITIAL_LOWERCASE = INITIAL_LOWERCASE | {first}
		if first == '_' do INITIAL_UNDERSCORE = true
	}
}

OPENERS, CLOSERS: strings.Ascii_Set
@(init)
init_openers_closers :: proc() {
	if openers, ok := strings.ascii_set_make("({[\"'"); ok {
		OPENERS = openers
	} else {
		panic("Failed to make openers ascii set")
	}
	if closers, ok := strings.ascii_set_make(")}]\"'"); ok {
		CLOSERS = closers
	} else {
		panic("Failed to make closers ascii set")
	}
}

matching_closer :: proc(opener: byte) -> byte {
	switch opener {
	case '(':
		return ')'
	case '{':
		return '}'
	case '[':
		return ']'
	case '"':
		return '"'
	case '\'':
		return '\''
	case:
		panic(fmt.tprintf("No matching closer for %v", opener))
	}
}

// finds the end char as long as its not within nested openers/closers
find_outside_brackets :: proc(chars: []byte, char_to_find: byte) -> Maybe(int) {
	bracket_stack: [dynamic]byte; defer delete(bracket_stack)
	for current_index := 0; current_index < len(chars); current_index += 1 {
		for !strings.ascii_set_contains(OPENERS, chars[current_index]) {
			if chars[current_index] == char_to_find do return current_index
			current_index += 1
			if current_index >= len(chars) do return nil
		}
		append(&bracket_stack, chars[current_index])
		for len(bracket_stack) > 0 {
			current_index += 1
			if current_index >= len(chars) do return nil
			char := chars[current_index]
			if strings.ascii_set_contains(CLOSERS, char) {
				// We need to check for cases where opener and closer are the same character (e.g. ")
				if strings.ascii_set_contains(OPENERS, char) &&
				   bracket_stack[len(bracket_stack) - 1] != char {
					append(&bracket_stack, char)
				} else {
					opener, ok := pop_safe(&bracket_stack)
					if !ok || char != matching_closer(opener) do return nil
				}
			} else if strings.ascii_set_contains(OPENERS, char) {
				append(&bracket_stack, char)
			}
		}
	}
	return nil
}

// "foo, (bar, baz), quux" -> ["foo", "(bar, baz)", "quux"]
split_outside_brackets :: proc(
	input: string,
	char: byte,
	allocator := context.allocator,
) -> [dynamic]string {
	items: [dynamic]string
	current_index: int
	for current_index = 0; current_index < len(input); current_index += 1 {
		if separator_index, ok := find_outside_brackets(
			   transmute([]byte)input[current_index:],
			   ',',
		   ).?; ok {
			append(&items, strings.trim(input[current_index:current_index + separator_index], " "))
			current_index += separator_index + 1
		} else {
			break
		}
	}
	append(&items, strings.trim(input[current_index:], " "))
	return items
}

find_start_of_line :: proc(contents: []byte, current: int) -> int {
	for current_index := current - 1; current_index > 0; current_index -= 1 {
		if contents[current_index] == '\n' {
			return current_index + 1
		}
	}
	return 0
}

main :: proc() {
	if len(os.args) != 3 {
		fmt.eprint("Usage:", filepath.base(os.args[0]), "<path-to-source-directory> <output-dir>")
		os.exit(1)
	}
	source_dir := os.args[1]
	output_dir := os.args[2]
	if err_msg, ok := go(source_dir, output_dir); !ok {
		fmt.eprintln("Error:", err_msg)
		os.exit(1)
	}
}

go :: proc(source_dir, output_dir: string) -> (string, bool) {
	source_dir_abs, _ := filepath.abs(source_dir)
	output_dir_abs, _ := filepath.abs(output_dir)
	temp_output_dir := fmt.tprintf("%v_%v", output_dir_abs, rand.uint128())
	// no-op on happy path
	defer if err := remove_directory_recursive(temp_output_dir);
	   err != nil && err != .PATH_NOT_FOUND {
		fmt.eprintfln("Failed to clean up temporary output directory %v: %v", temp_output_dir, err)
	}

	Process_File_Error :: struct {
		step:  enum {
			Relative,
			Read,
			Process,
			Write,
			MkDir,
		},
		file:  string,
		error: union {
			filepath.Relative_Error,
			os.Error,
			string,
		},
	}

	Process_File_Data :: struct {
		source: string,
		output: string,
		error:  Maybe(Process_File_Error),
	}

	process_file :: proc(
		info: os.File_Info,
		in_err: os.Error,
		user_data: rawptr,
	) -> (
		walk_error: os.Error,
		skip_dir: bool,
	) {
		process_file_data := cast(^Process_File_Data)user_data
		arena := runtime.arena_temp_begin(&runtime.global_default_temp_allocator_data.arena)
		defer runtime.arena_temp_end(arena)
		context.temp_allocator = arena.arena.backing_allocator
		context.allocator = context.temp_allocator

		source_dir := process_file_data.source
		output_dir := process_file_data.output
		error := &process_file_data.error
		if in_err != nil || error^ != nil do return in_err, false
		relative, rel_err := filepath.rel(source_dir, info.fullpath)
		if rel_err != nil {
			error^ = Process_File_Error{.Relative, info.fullpath, rel_err}
			return nil, true
		}
		if info.is_dir {
			// I don't think these actually show up but who knows
			if info.name == "." || info.name == ".." do return nil, true
			path := filepath.join({output_dir, relative})
			if err := os.make_directory(path); err != nil && err != .Exist {
				error^ = Process_File_Error{.MkDir, info.fullpath, err}
				return nil, true
			}
			return nil, false
		} else {
			contents, read_err := os.read_entire_file_or_err(info.fullpath)
			if read_err != nil {
				error^ = Process_File_Error{.Read, info.fullpath, read_err}
				return nil, true
			}
			if filepath.ext(info.name) == ".odin" {
				for current_index := 0; current_index < len(contents); current_index += 1 {
					char := rune(contents[current_index])
					if char in INITIAL_UPPERCASE || char in INITIAL_LOWERCASE || char == '_' {
						candidate := string(
							contents[current_index:min(
								current_index + max_macro_length,
								len(contents),
							)],
						)
						for name, macro in macros {
							if name == candidate[0:min(len(candidate), len(name))] {
								start := current_index + len(name)
								if start < len(contents) && contents[start] == '[' {
									if end, ok := find_outside_brackets(
										   contents[start + 1:],
										   ']',
									   ).?; ok {
										end = end + start + 1
										contents_, current_index_, err := macro(
											contents,
											current_index,
											end,
											string(contents[start + 1:end]),
										)
										contents = contents_
										current_index = current_index_
										if err != "" {
											error^ = Process_File_Error {
												.Process,
												info.fullpath,
												err,
											}
											return nil, true
										}
									}
								}
								break
							}
						}
					}
				}
			}
			if ok := os.write_entire_file(filepath.join({output_dir, relative}), contents); !ok {
				error^ = Process_File_Error{.Write, info.fullpath, nil}
				return nil, true
			}
			return nil, false
		}
	}
	data := Process_File_Data{source_dir_abs, temp_output_dir, nil}
	if err := filepath.walk(source_dir_abs, process_file, rawptr(&data)); err != nil {
		return fmt.tprint("Failed to walk source directory:", err), false
	}
	if error, ok := data.error.?; ok {
		return fmt.tprintf(
				"Failed to process %v (step: %v): %v",
				error.file,
				error.step,
				error.error,
			),
			false
	}

	// Would be nice to make this atomic, but doesn't seem trivial (at least in a cross-platform way)
	if err := remove_directory_recursive(output_dir_abs); err != nil && err != .PATH_NOT_FOUND {
		fmt.eprintln("Failed to remove existing output directory:", err)
	}
	if err := os.rename(temp_output_dir, output_dir_abs); err != nil {
		return fmt.tprint("Failed to rename output directory:", err), false
	}
	return "", true
}

remove_directory_recursive :: proc(directory: string) -> os.Error {
	remove_file_record_dir :: proc(
		info: os.File_Info,
		in_err: os.Error,
		user_data: rawptr,
	) -> (
		walk_error: os.Error,
		skip_dir: bool,
	) {
		dirs := (cast(^[dynamic]string)user_data)
		if info.is_dir {
			// I don't think these actually show up but who knows
			if info.is_dir && (info.name == "." || info.name == "..") do return nil, true
			append(dirs, info.fullpath)
		} else {
			if err := os.remove(info.fullpath); err != nil && err != .PATH_NOT_FOUND {
				fmt.eprintln("Failed to remove existing file:", err)
			}
		}
		return nil, false
	}
	dirs := make([dynamic]string, 0, 0, context.temp_allocator)
	error := filepath.walk(directory, remove_file_record_dir, rawptr(&dirs))
	#reverse for dir in dirs {
		if err := os.remove(dir); err != nil && err != .Not_Exist {
			fmt.eprintfln("Failed to remove directory %v: %v", dir, err)
		}
	}
	return error
}
