package reagence_chem

import "core:fmt"
import "core:unicode/utf8"

Smiles_Error :: distinct string

// Parse a single digit at the given index
parse_digit :: proc(runes: []rune, idx: int) -> (digit: int, new_idx: int, ok: bool) {
	if idx >= len(runes) || runes[idx] < '0' || runes[idx] > '9' {
		return 0, idx, false
	}
	return int(runes[idx] - '0'), idx + 1, true
}

// Parse an element symbol at the given index
// Returns the element, whether it's aromatic, the new index, and whether parsing succeeded
parse_element :: proc(
	runes: []rune,
	idx: int,
) -> (
	elem: Element,
	is_aromatic: bool,
	new_idx: int,
	ok: bool,
) {
	if idx >= len(runes) {
		return {}, false, idx, false
	}

	c := runes[idx]

	// Handle single-letter elements (uppercase = aliphatic, lowercase = aromatic)
	switch c {
	case 'H':
		return Element.H, false, idx + 1, true
	case 'h':
		return Element.H, true, idx + 1, true
	case 'C':
		return Element.C, false, idx + 1, true
	case 'c':
		return Element.C, true, idx + 1, true
	case 'N':
		return Element.N, false, idx + 1, true
	case 'n':
		return Element.N, true, idx + 1, true
	case 'O':
		return Element.O, false, idx + 1, true
	case 'o':
		return Element.O, true, idx + 1, true
	case 'F':
		return Element.F, false, idx + 1, true
	case 'f':
		return Element.F, true, idx + 1, true
	case 'P':
		return Element.P, false, idx + 1, true
	case 'p':
		return Element.P, true, idx + 1, true
	case 'S':
		return Element.S, false, idx + 1, true
	case 's':
		return Element.S, true, idx + 1, true
	}

	return {}, false, idx, false
}

// Parse a ring index at the given index (handles both single digit and %nn notation)
parse_ring_index :: proc(runes: []rune, idx: int) -> (ring: int, new_idx: int, ok: bool) {
	if idx >= len(runes) {
		return 0, idx, false
	}

	c := runes[idx]

	// Handle %nn notation (two-digit ring indices)
	if c == '%' {
		d1, i1, ok1 := parse_digit(runes, idx + 1)
		if !ok1 {
			return 0, idx, false
		}
		d2, i2, ok2 := parse_digit(runes, i1)
		if !ok2 {
			return 0, idx, false
		}
		return d1 * 10 + d2, i2, true
	}

	// Handle single digit ring indices
	return parse_digit(runes, idx)
}

// Parse a bracket atom [...] at the given index
// Returns element, hydrogen count, charge, new index, and success
parse_bracket_atom :: proc(
	runes: []rune,
	idx: int,
) -> (
	elem: Element,
	hydrogens: int,
	charge: int,
	new_idx: int,
	ok: bool,
) {
	if idx >= len(runes) || runes[idx] != '[' {
		return {}, 0, 0, idx, false
	}

	// Skip opening bracket
	i := idx + 1

	// Parse element symbol (aromatic flag ignored in brackets)
	elem, _, i, ok = parse_element(runes, i)
	if !ok {
		return {}, 0, 0, idx, false
	}

	hydrogens = 0
	charge = 0

	// Parse optional H and hydrogen count (e.g., H, H2, H3)
	if i < len(runes) && runes[i] == 'H' {
		i += 1
		// Check if there's a digit after H
		if d, i_new, ok_d := parse_digit(runes, i); ok_d {
			hydrogens = d
			i = i_new
		} else {
			hydrogens = 1 // Just H means 1 hydrogen
		}
	}

	// Parse optional charge (e.g., +, -, +2, -3)
	if i < len(runes) && (runes[i] == '+' || runes[i] == '-') {
		sign := runes[i] == '+' ? 1 : -1
		i += 1

		// Check if there's a digit after +/-
		if d, i_new, ok_d := parse_digit(runes, i); ok_d {
			charge = sign * d
			i = i_new
		} else {
			charge = sign // Just + or - means charge of 1 or -1
		}
	}

	if i >= len(runes) || runes[i] != ']' {
		return {}, 0, 0, idx, false
	}

	// Skip closing bracket
	return elem, hydrogens, charge, i + 1, true
}

// NB: The passed in allocator is used for the returned slices; context.temp_allocator is used for internal arrays/maps
// Does not support isotopes or chirality, and aromaticity does not fully follow spec (I haven't read the spec)
parse_smiles :: proc(
	input: string,
	allocator := context.allocator,
) -> (
	result: Noncanonical_Morgan_Table,
	err: Smiles_Error,
) {
	context.allocator = allocator
	runes := utf8.string_to_runes(input)
	defer delete(runes)

	from_arr := make([dynamic]Maybe(int))
	element_arr := make([dynamic]Element)
	hydrogens_arr := make([dynamic]int)
	ring_closure_arr := make([dynamic]struct {
			from: int,
			to:   int,
		})
	data := anon_struct[{&from_arr, &element_arr, &hydrogens_arr, &ring_closure_arr, &result}]
	Data :: type_of(data)
	// TODO possibly a cleaner albeit ever so slightly less efficient way to handle this would be to put those arrays
	// in the temp allocator, and then copy them before returning with the regular allocator
	// Then we don't have to worry about cleaning up on every error return
	cleanup :: proc(data: Data) {
		delete(data.from_arr^)
		delete(data.element_arr^)
		delete(data.hydrogens_arr^)
		delete(data.ring_closure_arr^)
	}

	// Track bond orders and aromatic flags for computing implicit hydrogens
	bond_order_arr := make([dynamic]f32, allocator = context.temp_allocator)
	is_aromatic_arr := make([dynamic]bool, allocator = context.temp_allocator)
	explicit_h_arr := make([dynamic]bool, allocator = context.temp_allocator) // true if from bracket atom

	total_charge := 0

	// Stack for tracking branch points (atom indices)
	branch_stack := make([dynamic]int, allocator = context.temp_allocator)

	// Map for tracking open ring closures (ring_index -> atom_index)
	open_rings := make(map[int]int, allocator = context.temp_allocator)

	current_atom: Maybe(int) = nil // Index of the current atom
	parent_atom: Maybe(int) = nil // Index of the parent atom for the next atom
	next_bond_order: f32 = 1.0 // Bond order for the next bond (default single)

	i := 0
	for i < len(runes) {
		c := runes[i]

		switch c {
		case '(':
			// Push current atom onto branch stack
			if atom, ok := current_atom.?; ok do append(&branch_stack, atom)
			i += 1

		case ')':
			// Pop from branch stack
			if len(branch_stack) == 0 {
				cleanup(data)
				err = Smiles_Error("Unmatched closing parenthesis")
				return
			}
			parent_atom = pop(&branch_stack)
			current_atom = parent_atom
			i += 1

		case '[':
			// Parse bracket atom
			elem, h_count, charge, new_i, is_bracket := parse_bracket_atom(runes, i)
			if !is_bracket {
				cleanup(data)
				err = Smiles_Error("Failed to parse bracket atom")
				return
			}

			// Add atom to molecule
			cur_atom := len(element_arr)
			current_atom = cur_atom
			append(&from_arr, parent_atom)
			append(&element_arr, elem)
			append(&hydrogens_arr, h_count)
			append(&bond_order_arr, 0)
			append(&is_aromatic_arr, false) // Bracket atoms are not aromatic
			append(&explicit_h_arr, true) // Explicit hydrogen count from brackets
			total_charge += charge

			// Add bond to parent (if any)
			if parent, ok := parent_atom.?; ok {
				bond_value := next_bond_order
				// If both atoms are aromatic and no explicit bond order, use 1.5
				if next_bond_order == 1.0 && is_aromatic_arr[cur_atom] && is_aromatic_arr[parent] {
					bond_value = 1.5
				}
				bond_order_arr[parent] += bond_value
				bond_order_arr[cur_atom] += bond_value
			}

			parent_atom = cur_atom
			next_bond_order = 1.0 // Reset to default
			i = new_i

		case '-':
			// Single bond
			next_bond_order = 1.0
			i += 1

		case '=':
			// Double bond
			next_bond_order = 2.0
			i += 1

		case '#':
			// Triple bond
			next_bond_order = 3.0
			i += 1

		case ':':
			// Aromatic bond
			next_bond_order = 1.5
			i += 1

		case '0' ..= '9', '%':
			// Parse ring closure
			ring_idx, new_i, is_ring := parse_ring_index(runes, i)
			if !is_ring {
				cleanup(data)
				err = Smiles_Error("Failed to parse ring index")
				return
			}

			assert(current_atom != nil, "Ring closure without current atom")
			if cur_atom, ok := current_atom.?; ok {
				if ring_atom, exists := open_rings[ring_idx]; exists {
					// Close the ring - add bond between ring_atom and current_atom
					bond_value := next_bond_order
					// If both atoms are aromatic and no explicit bond order, use 1.5
					if next_bond_order == 1.0 &&
					   is_aromatic_arr[cur_atom] &&
					   is_aromatic_arr[ring_atom] {
						bond_value = 1.5
					}
					bond_order_arr[ring_atom] += bond_value
					bond_order_arr[cur_atom] += bond_value

					// Add ring closure (smaller index first for lexicographic sorting)
					if ring_atom < cur_atom {
						append(&ring_closure_arr, struct {
							from: int,
							to:   int,
						}{ring_atom, cur_atom})
					} else {
						append(&ring_closure_arr, struct {
							from: int,
							to:   int,
						}{cur_atom, ring_atom})
					}
					delete_key(&open_rings, ring_idx)
				} else {
					// Open the ring
					open_rings[ring_idx] = cur_atom
				}
				next_bond_order = 1.0 // Reset to default
				i = new_i
			}

		case:
			// Try to parse an element
			elem, is_aromatic, new_i, is_element := parse_element(runes, i)
			if !is_element {
				cleanup(data)
				err = Smiles_Error(fmt.tprintf("Invalid character in SMILES: %v", c))
				return
			}

			// Add atom to molecule
			cur_atom := len(element_arr)
			current_atom = cur_atom
			append(&from_arr, parent_atom)
			append(&element_arr, elem)
			append(&hydrogens_arr, 0) // Computed later
			append(&bond_order_arr, 0)
			append(&is_aromatic_arr, is_aromatic)
			append(&explicit_h_arr, false) // Implicit hydrogens

			// Add bond to parent (if any)
			if parent, ok := parent_atom.?; ok {
				bond_value := next_bond_order
				// If both atoms are aromatic and no explicit bond order, use 1.5
				if next_bond_order == 1.0 && is_aromatic_arr[cur_atom] && is_aromatic_arr[parent] {
					bond_value = 1.5
				}
				bond_order_arr[parent] += bond_value
				bond_order_arr[cur_atom] += bond_value
			}

			parent_atom = current_atom
			next_bond_order = 1.0 // Reset to default
			i = new_i
		}
	}

	// Check for unclosed rings
	if len(open_rings) > 0 {
		cleanup(data)
		err = Smiles_Error("Unclosed ring indices")
		return
	}

	// Check for unclosed branches
	if len(branch_stack) > 0 {
		cleanup(data)
		err = Smiles_Error("Unmatched opening parenthesis")
		return
	}

	// Compute implicit hydrogens for non-bracket atoms and validate bracket atoms
	for atom := 0; atom < len(element_arr); atom += 1 {
		elem := element_arr[atom]
		bond_order_sum := bond_order_arr[atom]

		if explicit_h_arr[atom] {
			// Bracket atom - validate explicit H count doesn't exceed valence
			total_bonds := bond_order_sum + f32(hydrogens_arr[atom])
			_, ok := next_valid_valence(elem, total_bonds)
			if !ok {
				cleanup(data)
				err = Smiles_Error(
					fmt.tprintf(
						"Atom %d (%v) with explicit H=%d exceeds maximum valence (total bonds: %.1f)",
						atom,
						elem,
						hydrogens_arr[atom],
						total_bonds,
					),
				)
				return
			}
			continue
		}

		// Find next valid valence
		valence, ok := next_valid_valence(elem, bond_order_sum)
		if !ok {
			// Bond order exceeds all valid valences - error
			cleanup(data)
			err = Smiles_Error(
				fmt.tprintf(
					"Atom %d (%v) exceeds maximum valence (bond order sum: %.1f)",
					atom,
					elem,
					bond_order_sum,
				),
			)
			return
		}

		// Implicit H = valence - bond_order_sum
		implicit_h := f32(valence) - bond_order_sum
		hydrogens_arr[atom] = int(implicit_h)
	}

	// Technically shrink is required for correctness, so the slice refers to all of the memory of the dynamic array
	shrink(&from_arr)
	shrink(&ring_closure_arr)
	shrink(&element_arr)
	shrink(&hydrogens_arr)
	result = Noncanonical_Morgan_Table {
		from         = from_arr[:],
		ring_closure = ring_closure_arr[:],
		element      = element_arr[:],
		hydrogens    = hydrogens_arr[:],
		total_charge = total_charge,
	}
	return
}
