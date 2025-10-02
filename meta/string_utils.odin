package meta

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:unicode"

OPENERS, CLOSERS: strings.Ascii_Set
@(init)
init_openers_closers :: proc "contextless" () {
	context = runtime.default_context()
	if openers, ok := strings.ascii_set_make("({[\""); ok {
		OPENERS = openers
	} else {
		panic("Failed to make openers ascii set")
	}
	if closers, ok := strings.ascii_set_make(")}]\""); ok {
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
			// Skip openers/closers that are char literals
			if chars[current_index - 1] == '\'' &&
			   current_index + 1 < len(chars) &&
			   chars[current_index + 1] == '\'' {
				current_index += 1
				continue
			}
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

is_identifier :: proc(name: string) -> bool {
	if len(name) == 0 do return false
	for c in name do if unicode.is_symbol(c) || unicode.is_space(c) do return false
	return true
}
