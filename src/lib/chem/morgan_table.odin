package reagence_chem

// INVARIANTS:
// - len(from) == len(element) == len(hydrogens)
Noncanonical_Morgan_Table :: struct {
	// - Indexed by: Atom
	// - Is index into: Atoms
	from:         []Maybe(int),
	// - Indexed by: Cycle
	ring_closure: []struct {
		// - Is index into: Atoms
		from: int,
		// - Is index into: Atoms
		to:   int,
	},
	// - Indexed by: Atom
	element:      []Element,
	// Implicit hydrogen count
	// - Indexed by: Atom
	hydrogens:    []int,
	total_charge: int,
}

// INVARIANTS:
// - Produced via canonicalize_morgan_table()
// - In particular, ring closures are sorted lexicographically
Morgan_Table :: distinct Noncanonical_Morgan_Table

// PERF: When caching, we can have one loop for all atoms and a bunch of bins
neighbors :: proc(
	table: Noncanonical_Morgan_Table,
	atom: int,
	allocator := context.allocator,
) -> []int {
	result := make([dynamic]int)

	// Add child atoms (atoms that have this atom as parent)
	for other_atom, i in table.from {
		if other_atom == atom do append(&result, i)
	}

	// Add parent atom if exists
	if parent, ok := table.from[atom].?; ok do append(&result, parent)

	// Add ring closure neighbors
	for closure in table.ring_closure {
		if closure.from == atom do append(&result, closure.to)
		if closure.to == atom do append(&result, closure.from)
	}

	shrink(&result)
	return result[:]
}

// PERF: When caching, we can have one loop for all atoms and a bunch of bins
degree :: proc(table: Noncanonical_Morgan_Table, atom: int) -> int {
	result: int
	for other_atom in table.from {
		if other_atom == atom do result += 1
	}
	if _, ok := table.from[atom].?; ok do result += 1
	for closure in table.ring_closure {
		if closure.from == atom do result += 1
		if closure.to == atom do result += 1
	}
	return result
}

edge_count :: proc(table: Noncanonical_Morgan_Table) -> int {
	result: int
	for _, parent in table.from {
		if parent >= 0 do result += 1
	}
	result += len(table.ring_closure)
	return result
}
