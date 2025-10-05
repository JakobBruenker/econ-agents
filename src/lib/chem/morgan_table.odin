package reagence_chem

import "base:runtime"

Atom_Index :: distinct int

// INVARIANTS:
// - len(from) == len(element) == len(hydrogens)
// - no duplicates in ring_closure (where (a,b) == (b,a))
// PERF: Could use multipointers and a single length field
Noncanonical_Morgan_Table :: struct {
	from:          /*#atoms*/[]Maybe(Atom_Index),
	ring_closure:  /*#cycles*/[]struct {
		from: Atom_Index,
		to:   Atom_Index,
	},
	element:       /*#atoms*/[]Element,
	hydrogens:     /*#atoms*/[]int,
	total_charge: int,
}

// INVARIANTS:
// - Produced via canonicalize_morgan_table()
// - In particular, ring closures are sorted lexicographically
Morgan_Table :: distinct Noncanonical_Morgan_Table

// PERF: When caching, we can have one loop for all atoms and a bunch of bins (see all_neighbors)
// TODO do we even need this given all_neighbors?
neighbors :: proc(
	table: Noncanonical_Morgan_Table,
	atom: Atom_Index,
	allocator := context.allocator,
) -> []Atom_Index {
	result := make([dynamic]Atom_Index)

	// Add child atoms (atoms that have this atom as parent)
	for other_atom, i in table.from {
		if other_atom == atom do append(&result, Atom_Index(i))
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

// Returns a #atom slice of neighbors for each atom
all_neighbors :: proc(
	table: Noncanonical_Morgan_Table,
	allocator := context.allocator,
) -> [][]Atom_Index {
	context.allocator = allocator
	temp_result := make(
		[][dynamic]Atom_Index,
		len(table.element),
		allocator = context.temp_allocator,
	)

	for other_atom, i in table.from {
		if atom, ok := other_atom.?; ok {
			append(&temp_result[atom], Atom_Index(i))
			append(&temp_result[Atom_Index(i)], atom)
		}
	}

	for closure in table.ring_closure {
		append(&temp_result[closure.from], closure.to)
		append(&temp_result[closure.to], closure.from)
	}

	for i in 0 ..< len(temp_result) do shrink(&temp_result[i])

	result := make([][]Atom_Index, len(table.element), allocator = allocator)
	for neighbors, i in temp_result {
		result[i] = neighbors[:]
		// all atoms in a molecule have neighbors
		assert(len(result) <= 1 || len(result[i]) > 0)
	}
	return result[:]
}

// PERF: When caching, we can have one loop for all atoms and a bunch of bins
degree :: proc(table: Noncanonical_Morgan_Table, atom: Atom_Index) -> int {
	result := 0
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
	result := 0
	for _, parent in table.from {
		if parent >= 0 do result += 1
	}
	result += len(table.ring_closure)
	return result
}
