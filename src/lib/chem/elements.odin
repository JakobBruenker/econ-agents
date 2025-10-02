package reagence_chem

Element :: enum u8 {
	H = 1,
	C = 12,
	N = 14,
	O = 16,
	F = 19,
	P = 31,
	S = 32,
}

// Get valid valence values for an element (from SMILES spec)
element_valences :: proc(elem: Element) -> []int {
	switch elem {
	case .H:
		@(static, rodata)
		result := []int{1}
		return result
	case .C:
		@(static, rodata)
		result := []int{4}
		return result
	case .N:
		@(static, rodata)
		result := []int{3, 5}
		return result
	case .O:
		@(static, rodata)
		result := []int{2}
		return result
	case .F:
		@(static, rodata)
		result := []int{1}
		return result
	case .P:
		@(static, rodata)
		result := []int{3, 5}
		return result
	case .S:
		@(static, rodata)
		result := []int{2, 4, 6}
		return result
	}
	return {}
}

// Find the smallest valid valence that is >= bond_order_sum
// Returns the valence value and whether one was found
// Note: Allows bond_order_sum up to 0.5 over the max valence to handle aromatic systems like C60
next_valid_valence :: proc(elem: Element, bond_order_sum: f32) -> (valence: int, ok: bool) {
	valences := element_valences(elem)
	for v in valences {
		if f32(v) + 0.5 >= bond_order_sum {
			return v, true
		}
	}
	return 0, false
}
